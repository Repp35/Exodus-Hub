-- [[ game_info ]]
--!optimize 2

-- state
local GameInfo = {}
local utils, world, playersService, players, native, matchState, ballSync, physics, geometry
local lifetime, events, constants, config, ids
local scope, watcherScope, trainingScope, trainingChanged, collection
local trainingRecords, trainingAreas = {}, {}
local trainingSearchAt, trainingRound = 0, 0
local trainingRemotes, trainingEvent, trainingStateRemote, trainingRemoteScope
local snapshotBuilder = { cachedAt = -math.huge }
local sampledBall, sampledPosition, sampledAt, measuredVelocity, movedAt
local evaluationDepth = 0
local targetCache, targetCacheAt
local getTrainingArea, getTrainingState, getTrainingBall, getTrainingParryAt, bindTraining
local resolveTargetSignals, trainingTargetSignals, getSnapshotValue, invalidateSnapshot

-- targeting
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function finiteVector(value)
  return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end
local function validBallSpeed(value)
  return finite(value) and value >= 0 and value <= config.MAX_VALID_SPEED
end
local function invalidate()
  invalidateSnapshot()
  targetCache, targetCacheAt = nil, -math.huge
end
local function inTrainingArea()
  return utils ~= nil and getTrainingArea() ~= nil
end
local function snapshot(time)
  return utils and getSnapshotValue(time) or nil
end
local function resolveTarget(time, provider, sync, currentBall)
  time = finite(time) and time or utils.now()
  if targetCache and time >= targetCacheAt and (evaluationDepth > 0 or time - targetCacheAt < config.SNAPSHOT_CACHE_INTERVAL) then
    return targetCache
  end
  if provider == nil then
    provider = native.getBallReplicator()
  end
  if sync == nil then
    sync = ballSync.getSyncData(provider or false)
  end
  if currentBall == nil then
    currentBall = ballSync.getBall()
  end
  local receivedAt = ballSync.getReceivedAt()
  local matchStatus = world:GetAttribute("MatchStatus")
  local report = resolveTargetSignals({
    player = playersService.LocalPlayer,
    players = playersService,
    playerList = players.getPlayers(),
    world = world,
    ball = currentBall,
    sync = sync,
    syncFresh = receivedAt > 0 and time >= receivedAt and time - receivedAt <= config.PACKET_AGE,
    receivedAt = receivedAt,
    attributeAt = ballSync.getTargetAttributeAt(),
    provider = provider,
    serverNow = world:GetServerTimeNow(),
    sequence = ballSync.getSyncSequence(sync, provider),
    maxAge = config.PACKET_AGE,
    active = not finite(matchStatus) or matchStatus == 6,
  })
  targetCache, targetCacheAt = report, time
  return report
end

-- training
local function child(parent, name)
  return parent and parent:FindFirstChild(name)
end
local function vector(value)
  return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end
local function validRemote(value)
  return value and (value:IsA("RemoteEvent") or value:IsA("UnreliableRemoteEvent")) and value.Parent ~= nil
end
local function shared()
  return native.load("Training", "TrainingShared")
end
local function recordFor(model)
  if typeof(model) ~= "Instance" or not model:IsDescendantOf(world) then
    return nil
  end
  local zone = child(child(model, "Areas"), "Zone")
  if not model or not model.Parent or not zone or not zone:IsA("BasePart") then
    return nil
  end
  local record = trainingRecords[model]
  if not record or record.area.Zone ~= zone then
    trainingRound += 1
    record = { area = { Model = model, Zone = zone }, round = trainingRound, sequence = 0, floor = -math.huge }
    trainingRecords[model] = record
  end
  return record
end

-- discovery
local function discover()
  local time = os.clock()
  if time < trainingSearchAt then
    return
  end
  local sharedSource = shared()
  trainingSearchAt, trainingAreas = time + 0.5, {}
  local seen = {}
  local function add(model)
    if seen[model] then
      return
    end
    local record = recordFor(model)
    if record and model:IsDescendantOf(world) then
      seen[model] = true
      trainingAreas[#trainingAreas + 1] = record
    end
  end
  if type(collection.GetTagged) == "function" then
    for _, model in ipairs(collection:GetTagged(sharedSource and sharedSource.Tag or "TrainingArea")) do
      add(model)
    end
  end
  local legacy = child(world, "Training")
  if legacy then
    add(legacy)
  end
  for model in pairs(trainingRecords) do
    if not seen[model] then
      trainingRecords[model] = nil
    end
  end
end
local function getLives(player)
  local data = native.load("Core", "GameData", "GameData")
  if data and type(data.GetFallback) == "function" then
    local ok, value = pcall(data.GetFallback, data, player, "Lives", 0)
    if ok and finite(value) then
      return value
    end
  end
  return player:GetAttribute("Lives")
end
function getTrainingArea()
  local player = playersService.LocalPlayer
  local _, _, _, root = players.getParts(player and player.UserId)
  if not player or not root then
    return nil
  end
  local lives = getLives(player)
  if finite(lives) and lives > 0 then
    return nil
  end
  discover()
  for _, record in ipairs(trainingAreas) do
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
  local area = getTrainingArea()
  return area and trainingRecords[area]
end
local function notify(record)
  if not record or getTrainingArea() ~= record.area.Model then
    return
  end
  invalidate()
  trainingChanged.emit()
end
function GameInfo.observeTraining(callback)
  return trainingChanged.connect(callback)
end
local function reset(record, despawned)
  if not record then
    return
  end
  trainingRound += 1
  record.floor = math.max(record.floor, record.serverTime or -math.huge)
  record.round, record.state, record.serverTime, record.parryAt, record.despawned = trainingRound, nil, nil, nil, despawned
end

-- events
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
  elseif kind == "Parry" and record and playersService.LocalPlayer and playerId == playersService.LocalPlayer.UserId then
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
function bindTraining()
  local nextEvent = native.getRemote("training", "Event")
  local nextState = native.getRemote("training", "BallState") or native.getRemote("training", "BallState", "UnreliableRemoteEvent")
  local nextRemotes = nextEvent and nextEvent.Parent or (nextState and nextState.Parent)
  nextEvent = validRemote(nextEvent) and nextEvent or nil
  nextState = validRemote(nextState) and nextState or nil
  if trainingRemotes == nextRemotes and trainingEvent == nextEvent and trainingStateRemote == nextState and trainingRemoteScope then
    return
  end
  if trainingRemoteScope then
    trainingRemoteScope.destroy()
  end
  trainingRemoteScope = trainingScope.child()
  trainingRemotes, trainingEvent, trainingStateRemote = nextRemotes, nextEvent, nextState
  for _, record in pairs(trainingRecords) do
    reset(record, false)
  end
  if trainingEvent then
    trainingRemoteScope.connect(trainingEvent.OnClientEvent, receiveEvent)
  end
  if trainingStateRemote then
    trainingRemoteScope.connect(trainingStateRemote.OnClientEvent, receiveState)
  end
end
function getTrainingState()
  local record = current()
  return record and record.state
end
function getTrainingParryAt()
  local record = current()
  return record and record.parryAt
end
function getTrainingBall(sample)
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
function GameInfo.getTrainingWindow(speed)
  local sharedSource = shared()
  if sharedSource and type(sharedSource.GetBlockWindow) == "function" then
    local ok, value = pcall(sharedSource.GetBlockWindow, speed)
    if ok and finite(value) and value > 0 then
      return value
    end
  end
  local defense, ball = constants.defense, constants.ball
  return geometry.windowForSpeed(speed, ball.MIN_SPEED, ball.MAX_SPEED, defense.WINDOW_SLOW, defense.WINDOW_FAST)
end
local RED = Color3.fromRGB(202, 56, 30)
local NORMAL = Color3.fromRGB(153, 153, 153)

-- publishing
local function same(a, b)
  return math.abs(a.R - b.R) < 0.005 and math.abs(a.G - b.G) < 0.005 and math.abs(a.B - b.B) < 0.005
end
local function publish(report)
  for _, signal in ipairs(report.signals) do
    table.freeze(signal)
  end
  table.freeze(report.signals)
  if report.positive then
    table.freeze(report.positive)
  end
  if report.highlightedPlayerIds then
    table.freeze(report.highlightedPlayerIds)
  end
  return table.freeze(report)
end
function resolveTargetSignals(context)
  local me = context.player and context.player.UserId
  local report = { mode = "match", targeted = false, known = false, targetId = -1, conflict = false, positive = {}, signals = {}, highlightedPlayerIds = {} }
  local function add(name, family, value, reason)
    local signal = { name = name, family = family, available = false, state = "unavailable", reason = reason }
    report.signals[#report.signals + 1] = signal
    if finite(value) and value % 1 == 0 then
      signal.targetId, signal.targeted = value, value > 0 and value == me
    elseif type(value) == "boolean" then
      signal.targeted = value
      if value then
        signal.targetId = me
      end
    else
      return
    end
    signal.available, signal.state, report.known = true, signal.targeted and "yes" or "no", true
    if signal.targeted then
      report.targeted = true
      report.positive[#report.positive + 1] = name
    end
  end
  report.serverNow, report.receivedAt, report.attributeAt = context.serverNow, context.receivedAt, context.attributeAt
  report.serverTime = context.sync and context.sync.ServerTime

  -- signals
  local sync, provider = context.sync, context.provider
  local fresh = context.syncFresh == true
  if context.active == false then
    add("replicator.IsLocalTarget", "network", nil, "round_inactive")
    add("workspace.GameBallTarget", "attribute", nil, "round_inactive")
    add("ball.targetColor", "visual", nil, "round_inactive")
    add("sync.TargetPlayerID", "network", nil, "round_inactive")
    add("sync.HighlightTargetPlayerID", "network", nil, "round_inactive")
    add("character.PlayerBallHighlight", "visual", nil, "round_inactive")
    report.source, report.apProviderSuppressed = "round_inactive", fresh and sync and (sync.TargetPlayerID == me or sync.HighlightTargetPlayerID == me) or false
    return publish(report)
  end
  local history = provider and provider.history
  local latest = type(history) == "table" and history[#history]
  local providerFresh = provider and provider.hasState == true
  if providerFresh and finite(context.sequence) and finite(provider.lastSeq) then
    local delta = (context.sequence - provider.lastSeq) % 65536
    if delta > 0 and delta < 32768 then
      providerFresh = false
    end
  end
  if providerFresh then
    if latest and finite(latest.serverTime) and finite(context.serverNow) then
      local age = context.serverNow - latest.serverTime
      providerFresh = age >= -0.02 and age <= context.maxAge
    else
      providerFresh = fresh
    end
  end
  report.apProviderSuppressed = fresh and sync and (sync.TargetPlayerID == me or sync.HighlightTargetPlayerID == me) or false
  local providerTarget, providerError
  if providerFresh and type(provider.IsLocalTarget) == "function" then
    local ok, value = pcall(provider.IsLocalTarget, provider)
    if ok then
      providerTarget = value
    else
      providerError = "read_failed"
    end
  end
  add("replicator.IsLocalTarget", "network", providerTarget, providerError)
  local rawAttribute = context.world:GetAttribute("GameBallTarget")
  add("workspace.GameBallTarget", "attribute", rawAttribute)
  local ball, ballTarget = context.ball, nil
  if ball and ball:IsA("BasePart") and ball.Transparency ~= 1 and ball.LocalTransparencyModifier ~= 1 then
    local color, normal = ball.Color, ball:GetAttribute("SkinNormalColor")
    if typeof(normal) ~= "Color3" or not same(normal, RED) then
      if same(color, RED) then
        ballTarget = true
      elseif same(color, typeof(normal) == "Color3" and normal or NORMAL) then
        ballTarget = false
      end
    end
  end
  add("ball.targetColor", "visual", ballTarget)
  add("sync.TargetPlayerID", "network", fresh and sync and sync.TargetPlayerID or nil)
  add("sync.HighlightTargetPlayerID", "network", fresh and sync and sync.HighlightTargetPlayerID or nil)
  local character = context.player and context.player.Character
  local mark = character and character:FindFirstChild("PlayerBallHighlight")
  local highlightedLocal
  if mark and mark:IsA("Highlight") and mark.Parent == character then
    highlightedLocal = mark.Enabled == true
  end
  add("character.PlayerBallHighlight", "visual", highlightedLocal)
  local function validId(id)
    return finite(id) and id > 0 and id % 1 == 0 and id or nil
  end

  -- verdict
  local packet = fresh and sync and validId(sync.TargetPlayerID) or nil
  local attribute = validId(rawAttribute)
  report.conflict = packet ~= nil and attribute ~= nil and packet ~= attribute
  local highlighted, multiple
  for _, player in ipairs(context.playerList or (context.players and context.players:GetPlayers()) or {}) do
    local character = player.Character
    local mark = character and character:FindFirstChild("PlayerBallHighlight")
    if mark and mark:IsA("Highlight") and mark.Enabled then
      if highlighted then
        multiple = true
      end
      highlighted = player.UserId
      report.highlightedPlayerIds[#report.highlightedPlayerIds + 1] = player.UserId
    end
  end
  if finite(rawAttribute) and rawAttribute % 1 == 0 then
    report.targetId, report.targeted, report.known, report.source = rawAttribute, rawAttribute == me, true, "workspace.GameBallTarget"
    return publish(report)
  end
  if type(ballTarget) == "boolean" then
    report.targeted, report.known, report.source = ballTarget, true, "ball.targetColor"
    report.targetId = ballTarget and me or (packet and packet ~= me and packet or -1)
    return publish(report)
  end
  if packet then
    report.targetId, report.targeted, report.known, report.source = packet, packet == me, true, "sync.target"
    return publish(report)
  end
  local redBall = ballTarget == true
  report.targeted = not multiple and highlighted == me and redBall
  report.known = not multiple and highlighted ~= nil and (highlighted ~= me or redBall)
  report.targetId = report.known and highlighted or -1
  report.source = report.known and "visual.highlight_and_ball" or "unavailable"
  return publish(report)
end
function trainingTargetSignals(ball, goal, me, serverTime, receivedAt, serverNow)
  local signals = { { name = "sync.TargetPlayerID", available = finite(goal) and goal >= 0, targeted = goal == me } }
  local visible = ball and ball.Parent and ball.Transparency < 1 and ball.LocalTransparencyModifier < 1
  if visible then
    local normal, red = ball:GetAttribute("SkinNormalColor"), RED
    if typeof(normal) ~= "Color3" or not same(normal, red) then
      local own, other = same(ball.Color, red), same(ball.Color, typeof(normal) == "Color3" and normal or NORMAL)
      signals[#signals + 1] = { name = "ball.targetColor", available = own or other, targeted = own }
    end
    if not finite(goal) or goal < 0 then
      local trails = ball:FindFirstChild("Trails")
      local trail = trails and trails:FindFirstChild("BallTrail")
      local target, ordinary = trails and trails:FindFirstChild("BallTrailTarget"), trails and trails:FindFirstChild("BallTrail2")
      local function equal(a, b)
        if typeof(a) ~= "ColorSequence" or typeof(b) ~= "ColorSequence" then
          return false
        end
        local left, right = a.Keypoints, b.Keypoints
        if #left ~= #right then
          return false
        end
        for index, point in ipairs(left) do
          if math.abs(point.Time - right[index].Time) > 0.001 or not same(point.Value, right[index].Value) then
            return false
          end
        end
        return true
      end
      if trail and trail.Enabled and target and ordinary and not equal(target.Color, ordinary.Color) then
        local own, other = equal(trail.Color, target.Color), equal(trail.Color, ordinary.Color)
        signals[#signals + 1] = { name = "character.PlayerBallHighlight", available = own or other, targeted = own }
      end
    end
  end
  return publish({ signals = signals, serverTime = serverTime, receivedAt = receivedAt, serverNow = serverNow, training = true })
end
local function publishSnapshot(result, time)
  if result.motion then
    table.freeze(result.motion)
  end
  snapshotBuilder.cached, snapshotBuilder.cachedAt, snapshotBuilder.missing = table.freeze(result), time, false
  return snapshotBuilder.cached
end

-- sampling
function getSnapshotValue(time)
  time = finite(time) and time or utils.now()
  if (evaluationDepth > 0) and snapshotBuilder.missing then
    return nil
  end
  if
    snapshotBuilder.cached
    and snapshotBuilder.cached.ball
    and snapshotBuilder.cached.ball.Parent
    and time >= snapshotBuilder.cachedAt
    and ((evaluationDepth > 0) or time - snapshotBuilder.cachedAt < config.SNAPSHOT_CACHE_INTERVAL)
  then
    return snapshotBuilder.cached
  end
  if inTrainingArea() then
    local sample = getTrainingState()
    local model = getTrainingBall(sample)
    if not sample or time < sample.receivedAt or time - sample.receivedAt > 0.6 or not model or not model:IsA("BasePart") or not model.Parent then
      snapshotBuilder.missing = (evaluationDepth > 0)
      return nil
    end
    local age = math.clamp(world:GetServerTimeNow() - sample.serverTime, 0, 0.25)
    local target = finite(sample.goal) and sample.goal > 0 and sample.goal or -1
    local result = {
      schema = 3,
      motion = {
        training = true,
        position = sample.position,
        velocity = sample.velocity,
        speed = sample.speed,
        serverTime = sample.serverTime,
        seq = sample.sequence,
      },
      trainingArea = sample.area,
      mode = "training",
      ball = model,
      position = sample.position + sample.velocity * age,
      velocity = sample.velocity,
      speed = sample.velocity.Magnitude,
      syncSpeed = sample.speed,
      targetId = target,
      targeted = playersService.LocalPlayer ~= nil and target == playersService.LocalPlayer.UserId,
      targetUncertain = false,
      teleported = false,
      locked = false,
      grace = false,
      syncAt = sample.receivedAt,
      serverTime = sample.serverTime,
      syncSequence = sample.sequence,
      trainingRound = sample.round,
      trainingParryAt = getTrainingParryAt(),
      targetSignals = trainingTargetSignals(
        model,
        sample.goal,
        playersService.LocalPlayer.UserId,
        sample.serverTime,
        sample.receivedAt,
        world:GetServerTimeNow()
      ),
    }
    return publishSnapshot(result, time)
  end

  -- ball
  local currentBall = ballSync.getBall()
  if not currentBall then
    snapshotBuilder.missing = (evaluationDepth > 0)
    return nil
  end
  local provider = native.getBallReplicator()
  local position, velocity, sync = currentBall.Position, currentBall.AssemblyLinearVelocity, ballSync.getSyncData(provider or false)
  local targetReport = resolveTarget(time, provider, sync, currentBall)
  local syncReceivedAt = ballSync.getReceivedAt()
  local syncFresh = syncReceivedAt > 0 and time >= syncReceivedAt and time - syncReceivedAt <= config.PACKET_AGE
  if not syncFresh then
    sync = nil
    syncReceivedAt = nil
  end
  local target = targetReport.targetId
  local frozen = ballSync.getBallFrozen() == true
  if sampledBall ~= currentBall or (sync and sync.Teleported == true) then
    sampledBall, sampledPosition, sampledAt, measuredVelocity, movedAt = currentBall, position, time, Vector3.zero, nil
  elseif sampledPosition and sampledAt and time - sampledAt >= config.SAMPLE_INTERVAL then
    local elapsed = time - sampledAt
    local displacement = position - sampledPosition
    if displacement.Magnitude > 0.001 then
      local measured, expected = displacement / elapsed, sync and tonumber(sync.Speed)
      if elapsed <= config.SAMPLE_MAX_GAP and (not expected or expected <= 0 or measured.Magnitude <= expected * 2.5 + 30) then
        measuredVelocity, movedAt = measured, time
      else
        measuredVelocity, movedAt = Vector3.zero, nil
      end
    elseif movedAt and time - movedAt > 0.1 then
      measuredVelocity = Vector3.zero
    end
    sampledPosition, sampledAt = position, time
  end
  if typeof(velocity) ~= "Vector3" or velocity.Magnitude < 0.1 then
    velocity = measuredVelocity or Vector3.zero
  end

  -- result
  local result = {
    schema = 3,
    motion = sync and {
      position = sync.RealPosition,
      direction = sync.ForcedDirection,
      speed = sync.Speed,
      accel = sync.Accel,
      maxSpeed = sync.MaxSpeed,
      serverTime = sync.ServerTime,
      seq = sync.Sequence,
      targetId = sync.TargetPlayerID,
      curveTime = sync.CurveTime,
      curveTimeMax = sync.CurveTimeMax,
      curveAxis = sync.CurveAxis,
      flightTime = sync.FlightTime,
      bouncesLeft = sync.BouncesLeft,
      grace = sync.Grace,
      oldGrace = sync.OldGrace,
      possessed = (sync.PossessorId or 0) ~= 0,
      noSpeedFeel = sync.NoSpeedFeel,
    } or nil,
    flightTime = sync and sync.FlightTime,
    generatedAt = time,
    valid = true,
    ball = currentBall,
    ballValid = true,
    position = position,
    velocity = velocity,
    speed = velocity.Magnitude,
    syncSpeed = sync and sync.Speed or nil,
    realPosition = sync and sync.RealPosition or nil,
    syncDirection = sync and sync.ForcedDirection or nil,
    syncAcceleration = sync and sync.Accel or nil,
    syncMaxSpeed = sync and sync.MaxSpeed or nil,
    targetId = target,
    targeted = playersService.LocalPlayer ~= nil and target == playersService.LocalPlayer.UserId,
    targetSource = targetReport.source or "unavailable",
    targetSignals = targetReport,
    exchangeTargetId = sync and sync.TargetPlayerID or -1,
    targetUncertain = not targetReport.known,
    teleported = sync and sync.Teleported == true or false,
    locked = sync and sync.Locked == true or false,
    ballCanMove = not frozen and not (sync and sync.Locked == true),
    frozen = frozen,
    grace = sync and sync.Grace == true or false,
    oldGrace = sync and sync.OldGrace == true or false,
    syncAt = syncReceivedAt,
    serverTime = sync and sync.ServerTime or nil,
    syncSequence = ballSync.getSyncSequence(sync, provider),
    syncVersion = ballSync.getSyncVersion(),
    highlightTargetId = sync and sync.HighlightTargetPlayerID,
  }
  local _, _, _, targetRoot = players.getParts(target)
  if targetRoot and syncFresh and sync and sync.TargetPlayerID == target then
    local projected, projectedVelocity = physics.project(result, targetRoot.Position)
    if typeof(projected) == "Vector3" and typeof(projectedVelocity) == "Vector3" then
      result.visualPosition, result.visualVelocity = result.position, result.velocity
      result.position, result.velocity, result.speed = projected, projectedVelocity, projectedVelocity.Magnitude
      result.predictionSource, result.predicted = "shared_native_simulation", true
    end
  end
  return publishSnapshot(result, time)
end
function invalidateSnapshot()
  snapshotBuilder.cached, snapshotBuilder.cachedAt, snapshotBuilder.missing = nil, -math.huge, false
end

-- lifecycle
function GameInfo.teardown()
  if ballSync then
    ballSync.stopMaintenance()
  end
  if scope then
    scope.destroy()
  end
  scope, watcherScope, trainingScope, trainingChanged, collection, targetCache = nil, nil, nil, nil, nil, nil
  evaluationDepth, targetCacheAt, ids = 0, -math.huge, nil
  utils, world, playersService, players, native, matchState, ballSync, physics, geometry = nil, nil, nil, nil, nil, nil, nil, nil, nil
  lifetime, events, constants, config = nil, nil, nil, nil
end
function GameInfo.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  GameInfo.teardown()
  utils, players, native, matchState = deps.Utils, deps.Players, deps.NativeAccess, deps.MatchState
  ballSync, physics, geometry = deps.BallSync, deps.Physics, deps.DeflectGeometry
  lifetime, events, constants = deps.Lifetime, deps.Events, deps.GameRules.constants
  config, ids = constants.ball, constants.ids
  world, playersService = utils.getWorkspace(), utils.getPlayers()
  scope = lifetime.scope()
  local cleanup = { Disconnect = scope.destroy }
  utils.trackGlobal(cleanup)
  scope.add(function()
    utils.untrackGlobal(cleanup)
  end)
  trainingChanged = events.create("Training.onState", utils.recordError)
  collection = game:GetService("CollectionService")
  trainingScope = lifetime.scope()
  trainingRecords, trainingAreas = {}, {}
  trainingSearchAt, trainingRound = 0, 0
  trainingRemotes, trainingEvent, trainingStateRemote, trainingRemoteScope = nil, nil, nil, nil
  local trainingCleanup = { Disconnect = trainingScope.destroy }
  utils.trackGlobal(trainingCleanup)
  trainingScope.add(function()
    utils.untrackGlobal(trainingCleanup)
  end)
  trainingScope.add(function()
    trainingChanged.clear()
    table.clear(trainingRecords)
    table.clear(trainingAreas)
  end)
  scope.add(function()
    trainingScope.destroy()
  end)
  snapshotBuilder = { cachedAt = -math.huge }
  sampledBall, sampledPosition, sampledAt, measuredVelocity, movedAt = nil, nil, nil, nil, nil
  scope.add(ballSync.observeChange(invalidate))
  return true
end

-- context
function GameInfo.isTrainingArea()
  return inTrainingArea()
end
function GameInfo.isCurrentTrainingArea(area)
  return area ~= nil and getTrainingArea() == area
end
function GameInfo.getGameContext()
  return matchState.getGameContext(inTrainingArea())
end
function GameInfo.bindBallSync(handler)
  bindTraining()
  return ballSync.bindBallSync(handler)
end
function GameInfo.installBallWatcher(track, callback)
  if type(track) ~= "function" then
    return false, "trackConnection invalido"
  end
  if watcherScope then
    watcherScope.destroy()
  end
  watcherScope = scope.child()
  local connection = ballSync.observeChange(function(data)
    if data and type(callback) == "function" then
      invalidate()
      callback(data)
    end
  end)
  track(connection)
  watcherScope.add(connection, function()
    utils.untrackGlobal(connection)
    connection:Disconnect()
  end)
  return true
end
function GameInfo.startMaintenance(options)
  local settings = table.clone(options)
  settings.onMaintenance = function()
    bindTraining()
  end
  return ballSync.startMaintenance(settings)
end
function GameInfo.stopMaintenance()
  if ballSync then
    ballSync.stopMaintenance()
  end
end

-- snapshot
function GameInfo.getSyncData()
  return ballSync.getSyncData()
end
function GameInfo.getSnapshotAt(time)
  return snapshot(time)
end
function GameInfo.getParrySnapshot(time, localTarget, needVelocity, minimumServerTime)
  local value = snapshot(time)
  if value and type(minimumServerTime) == "number" and type(value.serverTime) == "number" and value.serverTime < minimumServerTime then
    return nil
  end
  return value
end
function GameInfo.beginEvaluation(reuseFresh)
  if evaluationDepth == 0 then
    local now = reuseFresh and utils.now()
    local cachedAt = snapshotBuilder and snapshotBuilder.cachedAt
    if not now or not cachedAt or now < cachedAt or now - cachedAt >= config.SNAPSHOT_CACHE_INTERVAL then
      invalidate()
    end
  end
  evaluationDepth += 1
end
function GameInfo.endEvaluation()
  evaluationDepth = math.max(0, evaluationDepth - 1)
end

-- verdict
function GameInfo.getParryTargetStatus(time)
  targetCache, targetCacheAt = nil, -math.huge
  return resolveTarget(time)
end
function GameInfo.getTargetSignals(time)
  if inTrainingArea() then
    local state = getTrainingState()
    local id = state and state.goal
    local valid = finite(id) and id > 0
    return table.freeze({
      mode = "training",
      targetId = valid and id or -1,
      targeted = valid and playersService.LocalPlayer ~= nil and id == playersService.LocalPlayer.UserId,
      known = valid,
      signals = table.freeze({}),
    })
  end
  return resolveTarget(time)
end
function GameInfo.getTargetId()
  if inTrainingArea() then
    local state = getTrainingState()
    return state and state.goal or -1
  end
  return resolveTarget().targetId
end
function GameInfo.isSnapshotValid(value)
  return type(value) == "table"
    and typeof(value.ball) == "Instance"
    and value.ball:IsA("BasePart")
    and value.ball.Parent ~= nil
    and finiteVector(value.position)
    and finiteVector(value.velocity)
    and validBallSpeed(value.speed)
    and (value.syncSpeed == nil or validBallSpeed(value.syncSpeed))
    and finite(value.targetId)
    and type(value.targeted) == "boolean"
end
function GameInfo.getDefenseSnapshot(time, predict)
  time = finite(time) and time or os.clock()
  local value = predict == false and snapshot(time) or GameInfo.getParrySnapshot(time)
  if not GameInfo.isSnapshotValid(value) then
    return nil, "snapshot_unavailable"
  end
  if value.teleported or value.locked or value.resetting or value.ballCanMove == false or value.frozen then
    return nil, "ball_unavailable"
  end
  if value.targetUncertain or value.targetId <= 0 or value.targetId % 1 ~= 0 then
    return nil, "target_unknown"
  end
  if finite(value.syncAt) and (time < value.syncAt or time - value.syncAt > config.PACKET_AGE) then
    return nil, "snapshot_stale"
  end
  if value.syncAt ~= nil and not finite(value.syncAt) then
    return nil, "snapshot_invalid"
  end
  if value.mode ~= "training" and not GameInfo.getGameContext().inMatch then
    return nil, "not_in_match"
  end
  return value
end
function GameInfo.isSnapshotAfterDeflect(value, confirmedAt)
  if type(value) ~= "table" or not finite(value.serverTime) or not finite(confirmedAt) then
    return false
  end
  local elapsed = os.clock() - confirmedAt
  if elapsed < 0 then
    return false
  end
  local floor = world:GetServerTimeNow() - elapsed - native.getAveragePing()
  return value.serverTime >= floor - 0.000001
end
function GameInfo.getDarkSealEventId()
  return ids.DARK_EVENT
end
function GameInfo.getStatus()
  if not utils then
    return { available = false }
  end
  local now = utils.now()
  local value = snapshot(now)
  return {
    schema = utils.apiVersion(),
    clash = matchState.getClashStatus(),
    generatedAt = now,
    available = value ~= nil,
    targetId = value and value.targetId or -1,
    targeted = value and value.targeted or false,
    targeting = GameInfo.getTargetSignals(now),
    speed = value and value.speed or 0,
  }
end

-- module
return GameInfo
