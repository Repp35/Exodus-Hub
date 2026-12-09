-- [[ native training arenas and state ]]
--!optimize 2

local Training = {}
local lifetime
local function child(parent, name) return parent and parent:FindFirstChild(name) end
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
local function vector(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end
local function validRemote(value) return value and (value:IsA("RemoteEvent") or value:IsA("UnreliableRemoteEvent")) and value.Parent ~= nil end
function Training.setup(deps)
  lifetime = deps.Lifetime
  return true
end
function Training.create(deps)
  local api, records, areas, observers = {}, {}, {}, {}
  local utils, world, players, registry = deps.utils, deps.world, deps.players, deps.registry
  local storage = utils.getReplicatedStorage()
  local collection = game:GetService("CollectionService")
  local scope = lifetime.scope()
  local sourceModule, source, dataModule, data
  local searchAt, round = 0, 0
  local remotes, event, stateRemote, remoteScope
  local cleanup = { Disconnect = scope.destroy }
  utils.trackGlobal(cleanup)
  scope.add(function() utils.untrackGlobal(cleanup) end)
  scope.add(function()
    for entry in pairs(observers) do
      entry.Connected = false
    end
    table.clear(observers)
    table.clear(records)
    table.clear(areas)
  end)
  local function shared()
    local module = child(child(storage, "Training"), "TrainingShared")
    if module ~= sourceModule then
      sourceModule, source, searchAt = module, nil, 0
    end
    if module and not source then
      local ok, result = pcall(require, module)
      if ok and type(result) == "table" then
        source = result
      end
    end
    return source
  end
  local function recordFor(model)
    if typeof(model) ~= "Instance" or not model:IsDescendantOf(world) then
      return nil
    end
    local zone = child(child(model, "Areas"), "Zone")
    if not model or not model.Parent or not zone or not zone:IsA("BasePart") then
      return nil
    end
    local record = records[model]
    if not record or record.area.Zone ~= zone then
      round += 1
      record = { area = { Model = model, Zone = zone }, round = round, sequence = 0, floor = -math.huge }
      records[model] = record
    end
    return record
  end
  local function discover()
    local time = os.clock()
    local native = shared()
    if time < searchAt then
      return
    end
    searchAt, areas = time + 0.5, {}
    local seen = {}
    local function add(model)
      if seen[model] then
        return
      end
      local record = recordFor(model)
      if record and model:IsDescendantOf(world) then
        seen[model] = true
        areas[#areas + 1] = record
      end
    end
    if type(collection.GetTagged) == "function" then
      for _, model in ipairs(collection:GetTagged(native and native.Tag or "TrainingArea")) do
        add(model)
      end
    end
    local legacy = child(world, "Training")
    if legacy then
      add(legacy)
    end
    for model in pairs(records) do
      if not seen[model] then
        records[model] = nil
      end
    end
  end
  local function getLives(player)
    local sharedRoot, ts = child(storage, "Shared"), child(storage, "TS")
    local module = child(ts, "GameData") or child(child(sharedRoot, "Core"), "GameData")
    if module ~= dataModule then
      dataModule, data = module, nil
    end
    if module and not data then
      local ok, result = pcall(require, module)
      if ok and type(result) == "table" then
        data = result.GameData
      end
    end
    if data and type(data.GetFallback) == "function" then
      local ok, value = pcall(data.GetFallback, data, player, "Lives", 0)
      if ok and finite(value) then
        return value
      end
    end
    return player:GetAttribute("Lives")
  end
  function api.getArea()
    local player = players.LocalPlayer
    local _, _, _, root = registry.getParts(player and player.UserId)
    if not player or not root then
      return nil
    end
    local lives = getLives(player)
    if finite(lives) and lives > 0 then
      return nil
    end
    discover()
    for _, record in ipairs(areas) do
      local area = record.area
      if area.Model.Parent and area.Zone.Parent then
        local point, half = area.Zone.CFrame:PointToObjectSpace(root.Position), area.Zone.Size / 2
        if math.abs(point.X) <= half.X and math.abs(point.Y) <= half.Y and math.abs(point.Z) <= half.Z then
          return area.Model
        end
      end
    end
    return nil
  end
  local function current()
    local area = api.getArea()
    return area and records[area]
  end
  local function notify(record)
    if not record or api.getArea() ~= record.area.Model then
      return
    end
    deps.changed()
    for entry, callback in pairs(table.clone(observers)) do
      if entry.Connected then
        local ok, detail = pcall(callback)
        if not ok then
          utils.recordError("Training.onState", detail)
        end
      end
    end
  end
  function api.observe(callback)
    assert(type(callback) == "function", "training callback required")
    local entry = { Connected = true }
    function entry:Disconnect()
      self.Connected = false
      observers[self] = nil
    end
    observers[entry] = callback
    return entry
  end
  local function reset(record, despawned)
    if not record then
      return
    end
    round += 1
    record.floor = math.max(record.floor, record.serverTime or -math.huge)
    record.round, record.state, record.serverTime, record.parryAt, record.despawned = round, nil, nil, nil, despawned
  end
  local function receiveEvent(kind, first, second)
    local areaPacket = typeof(first) == "Instance"
    local record
    if areaPacket then
      record = recordFor(first)
    else
      record = current()
    end
    local playerId = areaPacket and second or first
    if kind == "BallSpawn" then
      reset(record, false)
    elseif kind == "BallDespawn" or kind == "Kill" then
      reset(record, true)
    elseif kind == "Parry" and record and players.LocalPlayer and playerId == players.LocalPlayer.UserId then
      record.parryAt = world:GetServerTimeNow()
    else
      return
    end
    notify(record)
  end
  local function receiveState(first, ...)
    local record, position, velocity, serverTime, goal, target, speed
    if typeof(first) == "Instance" then
      record = recordFor(first)
      position, velocity, serverTime, goal, target, speed = ...
    else
      record = current()
      position = first
      velocity, serverTime, goal, target, speed = ...
    end
    if not record or not vector(position) or not vector(velocity) or not finite(serverTime) then
      return
    end
    local age = world:GetServerTimeNow() - serverTime
    if age < -0.02 or age > 0.6 or serverTime <= record.floor or (record.serverTime and serverTime <= record.serverTime) then
      return
    end
    speed = speed == nil and velocity.Magnitude or speed
    if not finite(speed) or speed < 0 or speed > 1000 then
      return
    end
    if record.despawned then
      reset(record, false)
    end
    record.serverTime, record.sequence = serverTime, (record.sequence + 1) % 65536
    record.state = {
      area = record.area.Model,
      position = position,
      velocity = velocity,
      serverTime = serverTime,
      goal = goal,
      target = target,
      speed = speed,
      receivedAt = os.clock(),
      sequence = record.sequence,
      round = record.round,
    }
    notify(record)
  end
  function api.bind()
    local nextRemotes = child(child(storage, "Training"), "Remotes")
    local nextEvent, nextState = child(nextRemotes, "Event"), child(nextRemotes, "BallState")
    nextEvent = validRemote(nextEvent) and nextEvent or nil
    nextState = validRemote(nextState) and nextState or nil
    if remotes == nextRemotes and event == nextEvent and stateRemote == nextState and remoteScope then
      return
    end
    if remoteScope then
      remoteScope.destroy()
    end
    remoteScope = scope.child()
    remotes, event, stateRemote = nextRemotes, nextEvent, nextState
    for _, record in pairs(records) do
      reset(record, false)
    end
    if event then
      remoteScope.connect(event.OnClientEvent, receiveEvent)
    end
    if stateRemote then
      remoteScope.connect(stateRemote.OnClientEvent, receiveState)
    end
  end
  function api.getState()
    local record = current()
    return record and record.state
  end
  function api.getParryAt()
    local record = current()
    return record and record.parryAt
  end
  function api.getBall(sample)
    local client = child(world, "TrainingClient") or child(child(world, "Training"), "TrainingClient")
    if not sample or not client then
      return nil
    end
    local expected = sample.position + sample.velocity * math.clamp(world:GetServerTimeNow() - sample.serverTime, 0, 0.25)
    local region = child(child(sample.area, "Areas"), "BallBounds") or child(child(sample.area, "Areas"), "Zone")
    if not region or not region:IsA("BasePart") then
      return nil
    end
    local half = region.Size / 2 + Vector3.new(3, 3, 3)
    local selected, distance
    for _, ball in ipairs(client:GetChildren()) do
      if ball.Name == "TrainingBall" and ball:IsA("BasePart") and ball.Transparency < 1 then
        local point = region.CFrame:PointToObjectSpace(ball.Position)
        if math.abs(point.X) > half.X or math.abs(point.Y) > half.Y or math.abs(point.Z) > half.Z then
          continue
        end
        local delta = ball.Position - expected
        local squared = delta:Dot(delta)
        if not distance or squared < distance then
          selected, distance = ball, squared
        end
      end
    end
    return selected
  end
  function api.fireParry()
    if not api.getArea() then
      return false, "fora da arena de treino"
    end
    local endpoint, camera = child(child(child(storage, "Training"), "Remotes"), "Block"), world.CurrentCamera
    if not endpoint or not endpoint:IsA("RemoteEvent") or not camera then
      return false, "bloqueio de treino indisponível"
    end
    endpoint:FireServer(camera.CFrame.Position, camera.CFrame.LookVector)
    return true
  end
  function api.getWindow(speed)
    local native = shared()
    if native and type(native.GetBlockWindow) == "function" then
      local ok, value = pcall(native.GetBlockWindow, speed)
      if ok and finite(value) and value > 0 then
        return value
      end
    end
    return 0.85 - 0.65 * math.clamp((speed - 16) / 584, 0, 1)
  end
  function api.destroy() scope.destroy() end
  return api
end
Training.__contract = {
  provides = { "setup", "create" },
  requires = { Lifetime = "lifetime" },
  requiresMethods = { Lifetime = { "scope" } },
}

return Training
