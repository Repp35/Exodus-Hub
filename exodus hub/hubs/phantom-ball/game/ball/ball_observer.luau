-- [[ ball discovery, synchronization and subscription lifetime ]]
--!optimize 2

local Observer = {}
local utils, native, lifetime, world, config, sync
local scope, visualScope, transportScope, maintenanceScope
local ball, ballData, searchAt, attributeAt
local listeners, endpoints, connections = {}, {}, {}
local listenerSnapshot
local function emit(data)
  if not listenerSnapshot then
    listenerSnapshot = table.clone(listeners)
  end
  for entry, callback in pairs(listenerSnapshot) do
    if entry.Connected then
      local ok, detail = pcall(callback, data)
      if not ok then
        utils.recordError("BallObserver", detail)
      end
    end
  end
end
function Observer.observeChange(callback)
  assert(type(callback) == "function", "ball observer callback required")
  local entry = { Connected = true }
  function entry:Disconnect()
    self.Connected = false
    listeners[self] = nil
    listenerSnapshot = nil
  end
  listeners[entry] = callback
  listenerSnapshot = nil
  return entry
end
local function watchBall(value)
  if visualScope then
    visualScope.destroy()
  end
  visualScope = scope.child()
  ball = value
  if ball then
    for _, property in ipairs({ "Color", "Transparency", "LocalTransparencyModifier" }) do
      visualScope.connect(ball:GetPropertyChangedSignal(property), function() emit({ Source = "target" }) end)
    end
  end
  emit()
end
function Observer.getBall()
  if ball and ball.Parent then
    return ball
  end
  if not world or os.clock() < searchAt then
    return nil
  end
  searchAt = os.clock() + config.SEARCH_INTERVAL
  local value = world:FindFirstChild("GameBall") or world:FindFirstChild("GameBall", true)
  if value and value:IsA("BasePart") then
    watchBall(value)
    return value
  end
  return nil
end
function Observer.getBallFrozen()
  if not ballData or not ballData.Parent then
    ballData = world:FindFirstChild("BallData")
  end
  if not ballData then
    return nil
  end
  return ballData:GetAttribute("Frozen") == true
end
function Observer.getTargetAttributeAt() return attributeAt end
function Observer.getBallTargetAttribute() return world:GetAttribute("GameBallTarget") end
function Observer.getSyncData(provider) return sync and sync.getData(provider) end
function Observer.getSyncSequence(current, provider)
  if not sync then
    return nil
  end
  provider = provider == nil and native.getBallReplicator() or provider
  return sync.getSequence(current or sync.getData(provider), provider)
end
function Observer.getSyncVersion() return sync and sync.getVersion() or 0 end
function Observer.getReceivedAt() return sync and sync.getReceivedAt() or 0 end
function Observer.applySync(value) return sync.applySync(value) end
function Observer.applyPacket(value) return sync.applyPacket(value) end
function Observer.decodeBallPacket(value) return sync.decodeBallPacket(value) end
local function disconnectTransport()
  if transportScope then
    transportScope.destroy()
  end
  transportScope = nil
  table.clear(endpoints)
  table.clear(connections)
end
local function syncRemote(name) return native.getRemote("game", name) or native.getRemote("game", name, "UnreliableRemoteEvent") end
function Observer.bindBallSync(handler)
  if type(handler) ~= "function" or not scope or not scope.alive then
    return false
  end
  local nativeReady = sync.bindNative(handler)
  local reliable, snapshot = syncRemote("BallSyncData"), syncRemote("BallSnapshot")
  local same = endpoints.reliable == reliable and endpoints.snapshot == snapshot and endpoints.handler == handler
  if same then
    for _, connection in ipairs(connections) do
      if connection.Connected == false then
        same = false
        break
      end
    end
  end
  if not same then
    disconnectTransport()
    transportScope = scope.child()
    endpoints.reliable, endpoints.snapshot, endpoints.handler = reliable, snapshot, handler
    for _, endpoint in pairs({ reliable, snapshot }) do
      connections[#connections + 1] = transportScope.connect(endpoint.OnClientEvent, handler)
    end
  end
  return nativeReady or #connections > 0
end
function Observer.stopMaintenance()
  if maintenanceScope then
    maintenanceScope.destroy()
    maintenanceScope = nil
  end
  disconnectTransport()
  if sync then
    sync.destroy()
  end
end
function Observer.startMaintenance(options)
  if type(options) ~= "table" or type(options.isActive) ~= "function" or type(options.onBallSync) ~= "function" then
    return false
  end
  if maintenanceScope then
    maintenanceScope.destroy()
  end
  local owner = scope.child()
  maintenanceScope = owner
  local function step()
    if not owner.alive or not options.isActive() then
      return
    end
    if options.onMaintenance then
      options.onMaintenance()
    end
    local linked = Observer.bindBallSync(options.onBallSync)
    owner.delay(linked and config.SYNC_CONNECTED_INTERVAL or config.SYNC_RETRY_INTERVAL, step)
  end
  owner.defer(step)
  return true
end
function Observer.teardown()
  Observer.stopMaintenance()
  if scope then
    scope.destroy()
  end
  scope, visualScope, ball, ballData, searchAt, attributeAt, sync = nil, nil, nil, nil, nil, nil, nil
  utils, native, lifetime, world, config = nil, nil, nil, nil, nil
end
function Observer.setup(deps)
  Observer.teardown()
  utils, native, lifetime, config = deps.Utils, deps.Native, deps.Lifetime, deps.Rules.constants.ball
  world, searchAt, attributeAt = utils.getWorkspace(), 0, 0
  scope = lifetime.scope()
  local cleanup = { Disconnect = scope.destroy }
  utils.trackGlobal(cleanup)
  scope.add(function() utils.untrackGlobal(cleanup) end)
  scope.add(function()
    for entry in pairs(listeners) do
      entry.Connected = false
    end
    table.clear(listeners)
    listenerSnapshot = nil
  end)
  sync = deps.BallSync.create({
    getReplicator = native.getBallReplicator,
    invalidateSnapshotCache = emit,
    packetAge = config.PACKET_AGE,
    serverNow = function() return world:GetServerTimeNow() end,
    report = function(detail) utils.recordError("BallSync.native", detail) end,
  })
  scope.add(sync.destroy)
  for _, name in ipairs({ "LastParryAt", "LastParryBy", "LastParryTarget", "ClashStartedAt", "ClashHits" }) do
    scope.connect(world:GetAttributeChangedSignal(name), function() emit({ Source = "clash" }) end)
  end
  scope.connect(world:GetAttributeChangedSignal("GameBallTarget"), function()
    attributeAt = os.clock()
    emit({ Source = "target", TargetPlayerID = world:GetAttribute("GameBallTarget") })
  end)
  scope.connect(world.DescendantAdded or world.ChildAdded, function(item)
    if item.Name == "GameBall" and item:IsA("BasePart") and ball ~= item then
      watchBall(item)
    end
  end)
  scope.connect(world.DescendantRemoving or world.ChildRemoved, function(item)
    if item == ball then
      watchBall(nil)
      searchAt = 0
    end
  end)
  Observer.getBall()
  return true
end
Observer.__contract = {
  provides = {
    "setup",
    "teardown",
    "observeChange",
    "getBall",
    "getBallFrozen",
    "getTargetAttributeAt",
    "getBallTargetAttribute",
    "getSyncData",
    "getSyncSequence",
    "getSyncVersion",
    "getReceivedAt",
    "applySync",
    "applyPacket",
    "decodeBallPacket",
    "bindBallSync",
    "startMaintenance",
    "stopMaintenance",
  },
  requires = { Utils = "utils", Native = "nativeapi", Lifetime = "lifetime", BallSync = "ballsync", Rules = "rules" },
  requiresMethods = {
    Utils = { "getWorkspace", "trackGlobal", "untrackGlobal", "recordError" },
    Native = { "getBallReplicator", "getRemote" },
    Lifetime = { "scope" },
    BallSync = { "create" },
  },
  requiresData = { Rules = { "constants" } },
  access = { references = { "getSyncData" } },
}

return Observer
