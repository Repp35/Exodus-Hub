-- [[ ball_sync ]]
--!optimize 2

-- state
local BallSync = {}
local utils, native, lifetime, world, ballConfig, constants
local getReplicator, invalidateSnapshotCache, serverNow, reportError
local lastSync, packet, packetAt, syncReceivedAt = nil, nil, 0, 0
local receivedSequence
local version, lastServerTime = 0, nil
local nativeEntry
local MOTION_FIELDS = { "Accel", "CurveTime", "CurveTimeMax", "FlightTime", "BouncesLeft" }
local scope, visualScope, transportScope, maintenanceScope
local ball, ballData, searchAt, attributeAt
local changed
local endpoints, connections = {}, {}

-- watching
local function emit(data)
  changed.emit(data)
end
function BallSync.observeChange(callback)
  return changed.connect(callback)
end
local function watchBall(value)
  if visualScope then
    visualScope.destroy()
  end
  visualScope = scope.child()
  ball = value
  if ball then
    for _, property in ipairs({ "Color", "Transparency", "LocalTransparencyModifier" }) do
      visualScope.connect(ball:GetPropertyChangedSignal(property), function()
        emit({ Source = "target" })
      end)
    end
  end
  emit()
end

-- ball
function BallSync.getBall()
  if ball and ball.Parent then
    return ball
  end
  if not world or os.clock() < searchAt then
    return nil
  end
  searchAt = os.clock() + ballConfig.SEARCH_INTERVAL
  local value = world:FindFirstChild("GameBall") or world:FindFirstChild("GameBall", true)
  if value and value:IsA("BasePart") then
    watchBall(value)
    return value
  end
  return nil
end
function BallSync.getBallFrozen()
  if not ballData or not ballData.Parent then
    ballData = world:FindFirstChild("BallData")
  end
  if not ballData then
    return nil
  end
  return ballData:GetAttribute("Frozen") == true
end
function BallSync.getTargetAttributeAt()
  return attributeAt
end
function BallSync.getBallTargetAttribute()
  return world:GetAttribute("GameBallTarget")
end

-- validation
local function finite(value)
  return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
local function validBallSpeed(value)
  return finite(value) and value >= 0 and value <= constants.ball.MAX_VALID_SPEED
end
local function finiteVector(value)
  return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end
local function readSyncData(provider)
  if provider == nil then
    provider = getReplicator()
  end
  if packet and os.clock() - packetAt > ballConfig.PACKET_AGE then
    packet = nil
  end
  if packet then
    local sequence = provider and provider.hasState == true and provider.lastSeq
    if type(sequence) ~= "number" or (packet.Sequence ~= sequence and (packet.Sequence - sequence) % 65536 < 32768) then
      return packet
    end
    packet = nil
  end
  local sequence = provider and provider.hasState == true and provider.lastSeq
  if lastSync and receivedSequence and (not finite(sequence) or receivedSequence == sequence or (receivedSequence - sequence) % 65536 < 32768) then
    return lastSync
  end
  local data = provider and provider.hasState == true and provider.syncData or lastSync
  if type(data) ~= "table" then
    data = provider and provider.syncData
  end
  return type(data) == "table" and data or nil
end
local function readSyncSequence(current, provider)
  if packet and current == packet then
    return packet.Sequence
  end
  local sequence = provider and provider.hasState == true and provider.lastSeq or nil
  if not finite(sequence) then
    return receivedSequence
  end
  if receivedSequence and (receivedSequence - sequence) % 65536 < 32768 then
    return receivedSequence
  end
  return sequence
end
local function valid(value)
  if type(value) ~= "table" then
    return false
  end
  local now = serverNow and serverNow()
  if
    value.ServerTime ~= nil
    and (
      not finite(value.ServerTime)
      or (finite(now) and (now - value.ServerTime < -constants.ball.FUTURE_TOLERANCE or now - value.ServerTime > ballConfig.PACKET_AGE))
    )
  then
    return false
  end
  for _, key in ipairs(MOTION_FIELDS) do
    local v = value[key]
    if v ~= nil and (not finite(v) or (key ~= "Accel" and v < 0)) then
      return false
    end
  end
  if value.ForcedDirection ~= nil and not finiteVector(value.ForcedDirection) then
    return false
  end
  if value.CurveAxis ~= nil and not finiteVector(value.CurveAxis) then
    return false
  end
  if value.TargetPlayerID ~= nil and (not finite(value.TargetPlayerID) or value.TargetPlayerID % 1 ~= 0) then
    return false
  end
  return true
end

-- packet
function BallSync.applyPacket(value)
  if not valid(value) then
    return false
  end
  if value.Speed ~= nil and not validBallSpeed(value.Speed) then
    return false
  end
  if value.MaxSpeed ~= nil and not validBallSpeed(value.MaxSpeed) then
    return false
  end
  if value.RealPosition ~= nil and not finiteVector(value.RealPosition) then
    return false
  end
  if value.ServerTime ~= nil and (not finite(value.ServerTime) or (lastServerTime and value.ServerTime < lastServerTime)) then
    return false
  end
  local sequence = value.Sequence
  if not finite(sequence) or sequence < 0 or sequence >= 65536 or sequence % 1 ~= 0 then
    return false
  end
  if receivedSequence ~= nil then
    local delta = (sequence - receivedSequence) % 65536
    if delta == 0 or delta >= 32768 then
      return false
    end
  end
  local provider = getReplicator()
  local previous = provider and provider.hasState == true and provider.lastSeq
  if finite(previous) and (sequence - previous) % 65536 >= 32768 then
    return false
  end
  packet, packetAt = table.clone(value), os.clock()
  syncReceivedAt = packetAt
  receivedSequence, lastSync = sequence, packet
  lastServerTime = value.ServerTime or lastServerTime
  version += 1
  invalidateSnapshotCache()
  return true
end

-- decoding
local function decodeBallPacketFallback(value)
  if typeof(value) ~= "buffer" or buffer.len(value) < 92 then
    return nil
  end
  local flags = buffer.readu8(value, 0)
  local serverTime = buffer.readf64(value, 3)
  local x, y, z = buffer.readf32(value, 11), buffer.readf32(value, 15), buffer.readf32(value, 19)
  local dx, dy, dz = buffer.readf32(value, 23), buffer.readf32(value, 27), buffer.readf32(value, 31)
  local speed, accel, maximum = buffer.readf32(value, 35), buffer.readf32(value, 39), buffer.readf32(value, 43)
  local curve, curveMax = buffer.readf32(value, 47), buffer.readf32(value, 51)
  local target, highlight, possessor = buffer.readf64(value, 55), buffer.readf64(value, 63), buffer.readf64(value, 83)
  if
    not finite(serverTime)
    or not finite(x)
    or not finite(y)
    or not finite(z)
    or not finite(dx)
    or not finite(dy)
    or not finite(dz)
    or not validBallSpeed(speed)
    or not finite(accel)
    or not validBallSpeed(maximum)
    or not finite(curve)
    or curve < 0
    or not finite(curveMax)
    or curveMax < 0
    or not finite(target)
    or not finite(highlight)
    or not finite(possessor)
  then
    return nil
  end
  return {
    seq = buffer.readu16(value, 1),
    serverTime = serverTime,
    position = Vector3.new(x, y, z),
    direction = Vector3.new(dx, dy, dz),
    speed = speed,
    accel = accel,
    maxSpeed = maximum,
    targetId = target,
    highlightId = highlight,
    possessorId = possessor,
    teleported = bit32.btest(flags, 1),
    locked = bit32.btest(flags, 2),
    grace = bit32.btest(flags, 4),
    oldGrace = bit32.btest(flags, 8),
    possessed = bit32.btest(flags, 32),
    forceDirection = bit32.btest(flags, 16),
    curveTime = curve,
    curveTimeMax = curveMax,
    curveAxis = Vector3.new(buffer.readf32(value, 71), buffer.readf32(value, 75), buffer.readf32(value, 79)),
    bouncesLeft = buffer.readu8(value, 91),
    flightTime = buffer.len(value) >= 96 and buffer.readf32(value, 92) or nil,
    noSpeedFeel = bit32.btest(flags, 128),
  }
end

-- native
local function nativePacket(sample)
  return {
    Sequence = sample.seq,
    ServerTime = sample.serverTime,
    RealPosition = sample.position,
    ForcedDirection = sample.direction,
    Speed = sample.speed,
    TargetPlayerID = sample.targetId,
    HighlightTargetPlayerID = sample.highlightId,
    MaxSpeed = sample.maxSpeed,
    Accel = sample.accel,
    Teleported = sample.teleported,
    Locked = sample.locked,
    Grace = sample.grace,
    OldGrace = sample.oldGrace,
    PossessorId = sample.possessed and (sample.possessorId or 1) or 0,
    CurveTime = sample.curveTime,
    CurveTimeMax = sample.curveTimeMax,
    CurveAxis = sample.curveAxis,
    BouncesLeft = sample.bouncesLeft,
    FlightTime = sample.flightTime,
    NoSpeedFeel = sample.noSpeedFeel,
  }
end
function BallSync.decodeBallPacket(value)
  local ok, provider = pcall(getReplicator)
  local decoded
  if ok and provider and type(provider.Decode) == "function" then
    local success, result = pcall(provider.Decode, provider, value)
    if success then
      decoded = result
    else
      decoded = decodeBallPacketFallback(value)
    end
  else
    decoded = decodeBallPacketFallback(value)
  end
  if type(decoded) ~= "table" then
    decoded = decodeBallPacketFallback(value)
  end
  if type(decoded) ~= "table" then
    return nil
  end
  if not finiteVector(decoded.position) or not finiteVector(decoded.direction) or not validBallSpeed(decoded.speed) then
    return nil
  end
  if decoded.maxSpeed ~= nil and not validBallSpeed(decoded.maxSpeed) then
    return nil
  end
  local result = nativePacket(decoded)
  result.TeleportSequence, result.ForceDirection = decoded.seq, decoded.forceDirection
  result.PossessorId = decoded.possessed and decoded.possessorId or 0
  return result
end

-- applying
function BallSync.applySync(value)
  local explicit = value ~= nil
  if type(value) == "table" and type(value.syncData) == "table" then
    value = value.syncData
  end
  local provider = getReplicator()
  if type(value) ~= "table" then
    value = provider and provider.syncData
  end
  if type(value) ~= "table" then
    return nil
  end
  if not valid(value) then
    return nil
  end
  if value.Speed ~= nil and not validBallSpeed(value.Speed) then
    return nil
  end
  if value.MaxSpeed ~= nil and not validBallSpeed(value.MaxSpeed) then
    return nil
  end
  if value.RealPosition ~= nil and not finiteVector(value.RealPosition) then
    return nil
  end
  if value.Sequence ~= nil and not finite(value.Sequence) then
    return nil
  end
  if value.ServerTime ~= nil and (not finite(value.ServerTime) or (lastServerTime and value.ServerTime < lastServerTime)) then
    return nil
  end
  local sequence = value.Sequence or (provider and provider.hasState == true and provider.lastSeq)
  if finite(sequence) then
    if sequence < 0 or sequence >= 65536 or sequence % 1 ~= 0 then
      return nil
    end
    if receivedSequence ~= nil then
      local delta = (sequence - receivedSequence) % 65536
      if delta >= 32768 then
        return nil
      end
      if delta == 0 then
        return nil
      end
    end
    receivedSequence = sequence
  elseif not explicit then
    return readSyncData(provider)
  end
  lastSync, packet, syncReceivedAt = table.clone(value), nil, os.clock()
  if finite(sequence) then
    lastSync.Sequence = sequence
  end
  lastServerTime = value.ServerTime or lastServerTime
  version += 1
  invalidateSnapshotCache()
  return lastSync
end

-- binding
local function detachNative()
  local entry = nativeEntry
  nativeEntry = nil
  if not entry then
    return
  end
  entry.active, entry.handler, entry.serverNow, entry.report = false, nil, nil, nil
  if entry.provider.ApplySnapshot == entry.wrapper then
    entry.provider.ApplySnapshot = entry.original
  end
end
function BallSync.bindNative(handler)
  local provider = getReplicator()
  if nativeEntry and nativeEntry.provider == provider and provider.ApplySnapshot == nativeEntry.wrapper then
    nativeEntry.handler = handler
    return true
  end
  detachNative()
  if not provider or type(provider.ApplySnapshot) ~= "function" then
    return false
  end
  local entry = { provider = provider, original = provider.ApplySnapshot, active = true, handler = handler, serverNow = serverNow, report = reportError }
  local function freshNative(sample)
    if type(sample) ~= "table" or not finite(sample.serverTime) then
      return false
    end
    local now = entry.serverNow and entry.serverNow()
    return finite(now) and now - sample.serverTime >= -constants.ball.FUTURE_TOLERANCE and now - sample.serverTime <= ballConfig.PACKET_AGE
  end
  local function receive(sample, ...)
    if
      entry.active
      and entry.handler
      and freshNative(sample)
      and finite(sample.serverTime)
      and finiteVector(sample.position)
      and validBallSpeed(sample.speed)
      and (sample.direction == nil or finiteVector(sample.direction))
    then
      local packet = nativePacket(sample)
      local ok, detail = pcall(entry.handler, packet)
      if not ok and entry.report then
        entry.report(detail)
      end
    end
    return ...
  end
  entry.wrapper = function(self, sample, ...)
    return receive(sample, entry.original(self, sample, ...))
  end
  provider.ApplySnapshot = entry.wrapper
  nativeEntry = entry
  local history = provider.history
  local latest = type(history) == "table" and history[#history]
  if latest then
    receive(latest)
  end
  return true
end
function BallSync.refreshNative(provider)
  if provider == nil then
    provider = getReplicator()
  end
  local history = provider and provider.history
  local latest = type(history) == "table" and history[#history]
  if type(latest) == "table" and (latest.seq ~= receivedSequence or latest.serverTime ~= lastServerTime) then
    BallSync.applySync(nativePacket(latest))
  end
end
function BallSync.getSyncData(provider)
  if not getReplicator then
    return nil
  end
  if provider == nil then
    provider = getReplicator()
  end
  BallSync.refreshNative(provider or false)
  return readSyncData(provider or false)
end
function BallSync.getSyncSequence(current, provider)
  if not native then
    return nil
  end
  provider = provider == nil and native.getBallReplicator() or provider
  return readSyncSequence(current or BallSync.getSyncData(provider), provider)
end
function BallSync.getSyncVersion()
  return version or 0
end
function BallSync.getReceivedAt()
  return syncReceivedAt or 0
end

-- transport
local function disconnectTransport()
  if transportScope then
    transportScope.destroy()
  end
  transportScope = nil
  table.clear(endpoints)
  table.clear(connections)
end
local function syncRemote(name)
  return native.getRemote("game", name) or native.getRemote("game", name, "UnreliableRemoteEvent")
end
function BallSync.bindBallSync(handler)
  if type(handler) ~= "function" or not scope or not scope.alive then
    return false
  end
  local nativeReady = BallSync.bindNative(handler)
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
    if reliable then
      connections[#connections + 1] = transportScope.connect(reliable.OnClientEvent, handler)
    end
    if snapshot and snapshot ~= reliable then
      connections[#connections + 1] = transportScope.connect(snapshot.OnClientEvent, handler)
    end
  end
  return nativeReady or #connections > 0
end

-- maintenance
function BallSync.stopMaintenance()
  if maintenanceScope then
    maintenanceScope.destroy()
    maintenanceScope = nil
  end
  disconnectTransport()
  detachNative()
end
function BallSync.startMaintenance(options)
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
    local linked = BallSync.bindBallSync(options.onBallSync)
    owner.delay(linked and ballConfig.SYNC_CONNECTED_INTERVAL or ballConfig.SYNC_RETRY_INTERVAL, step)
  end
  owner.defer(step)
  return true
end

-- lifecycle
function BallSync.teardown()
  BallSync.stopMaintenance()
  if scope then
    scope.destroy()
  end
  scope, visualScope, ball, ballData, searchAt, attributeAt = nil, nil, nil, nil, nil, nil
  utils, native, lifetime, world, ballConfig, constants = nil, nil, nil, nil, nil, nil
end
function BallSync.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  BallSync.teardown()
  utils, native, lifetime, constants = deps.Utils, deps.NativeAccess, deps.Lifetime, deps.GameRules.constants
  ballConfig = constants.ball
  world, searchAt, attributeAt = utils.getWorkspace(), 0, 0
  scope = lifetime.scope()
  changed = deps.Events.create("BallObserver", utils.recordError)
  local cleanup = { Disconnect = scope.destroy }
  utils.trackGlobal(cleanup)
  scope.add(function()
    utils.untrackGlobal(cleanup)
  end)
  scope.add(changed.clear)
  getReplicator, invalidateSnapshotCache = native.getBallReplicator, emit
  serverNow = function()
    return world:GetServerTimeNow()
  end
  reportError = function(detail)
    utils.recordError("BallSync.native", detail)
  end
  lastSync, packet, packetAt, syncReceivedAt = nil, nil, 0, 0
  receivedSequence, version, lastServerTime, nativeEntry = nil, 0, nil, nil
  scope.add(detachNative)
  for _, name in ipairs({ "LastParryAt", "LastParryBy", "LastParryTarget", "ClashStartedAt", "ClashHits" }) do
    scope.connect(world:GetAttributeChangedSignal(name), function()
      emit({ Source = "clash" })
    end)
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
  BallSync.getBall()
  return true
end

-- module
return BallSync
