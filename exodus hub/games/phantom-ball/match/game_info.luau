-- [[ game_info ]]
--!optimize 2

-- state
local GameInfo = {}
local utils, world, playersService, players, native, matchState, ballInfo, geometry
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
    sync = GameInfo.getSyncData(provider or false)
  end
  if currentBall == nil then
    currentBall = GameInfo.getBall()
  end
  local receivedAt = GameInfo.getReceivedAt()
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
    attributeAt = GameInfo.getTargetAttributeAt(),
    provider = provider,
    serverNow = world:GetServerTimeNow(),
    sequence = GameInfo.getSyncSequence(sync, provider),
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
  local currentBall = GameInfo.getBall()
  if not currentBall then
    snapshotBuilder.missing = (evaluationDepth > 0)
    return nil
  end
  local provider = native.getBallReplicator()
  local position, velocity, sync = currentBall.Position, currentBall.AssemblyLinearVelocity, GameInfo.getSyncData(provider or false)
  local targetReport = resolveTarget(time, provider, sync, currentBall)
  local syncReceivedAt = GameInfo.getReceivedAt()
  local syncFresh = syncReceivedAt > 0 and time >= syncReceivedAt and time - syncReceivedAt <= config.PACKET_AGE
  if not syncFresh then
    sync = nil
    syncReceivedAt = nil
  end
  local target = targetReport.targetId
  local frozen = GameInfo.getBallFrozen() == true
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
    syncSequence = GameInfo.getSyncSequence(sync, provider),
    syncVersion = GameInfo.getSyncVersion(),
    highlightTargetId = sync and sync.HighlightTargetPlayerID,
  }
  local _, _, _, targetRoot = players.getParts(target)
  if targetRoot and syncFresh and sync and sync.TargetPlayerID == target then
    local projected, projectedVelocity = ballInfo.project(result, targetRoot.Position)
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

-- sync
local ballConfig
local getReplicator, invalidateSnapshotCache, serverNow, reportError
local lastSync, packet, packetAt, syncReceivedAt = nil, nil, 0, 0
local receivedSequence
local version, lastServerTime = 0, nil
local nativeEntry
local MOTION_FIELDS = { "Accel", "CurveTime", "CurveTimeMax", "FlightTime", "BouncesLeft" }
local syncScope, visualScope, transportScope, maintenanceScope
local ball, ballData, searchAt, attributeAt
local changed
local endpoints, connections = {}, {}

-- watching
local function emit(data)
  changed.emit(data)
end
function GameInfo.observeChange(callback)
  return changed.connect(callback)
end
local function watchBall(value)
  if visualScope then
    visualScope.destroy()
  end
  visualScope = syncScope.child()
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
function GameInfo.getBall()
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
function GameInfo.getBallFrozen()
  if not ballData or not ballData.Parent then
    ballData = world:FindFirstChild("BallData")
  end
  if not ballData then
    return nil
  end
  return ballData:GetAttribute("Frozen") == true
end
function GameInfo.getTargetAttributeAt()
  return attributeAt
end
function GameInfo.getBallTargetAttribute()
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
function GameInfo.applyPacket(value)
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
function GameInfo.decodeBallPacket(value)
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
function GameInfo.applySync(value)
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
function GameInfo.bindNative(handler)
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
function GameInfo.refreshNative(provider)
  if provider == nil then
    provider = getReplicator()
  end
  local history = provider and provider.history
  local latest = type(history) == "table" and history[#history]
  if type(latest) == "table" and (latest.seq ~= receivedSequence or latest.serverTime ~= lastServerTime) then
    GameInfo.applySync(nativePacket(latest))
  end
end
function GameInfo.getSyncData(provider)
  if not getReplicator then
    return nil
  end
  if provider == nil then
    provider = getReplicator()
  end
  GameInfo.refreshNative(provider or false)
  return readSyncData(provider or false)
end
function GameInfo.getSyncSequence(current, provider)
  if not native then
    return nil
  end
  provider = provider == nil and native.getBallReplicator() or provider
  return readSyncSequence(current or GameInfo.getSyncData(provider), provider)
end
function GameInfo.getSyncVersion()
  return version or 0
end
function GameInfo.getReceivedAt()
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
local function bindBallSyncTransport(handler)
  if type(handler) ~= "function" or not scope or not scope.alive then
    return false
  end
  local nativeReady = GameInfo.bindNative(handler)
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
    transportScope = syncScope.child()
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
function GameInfo.stopMaintenance()
  if maintenanceScope then
    maintenanceScope.destroy()
    maintenanceScope = nil
  end
  disconnectTransport()
  detachNative()
end

-- maintenance
function GameInfo.startMaintenance(options)
  if type(options) ~= "table" or type(options.isActive) ~= "function" or type(options.onBallSync) ~= "function" then
    return false
  end
  options = table.clone(options)
  options.onMaintenance = function()
    bindTraining()
  end
  if maintenanceScope then
    maintenanceScope.destroy()
  end
  local owner = syncScope.child()
  maintenanceScope = owner
  local function step()
    if not owner.alive or not options.isActive() then
      return
    end
    if options.onMaintenance then
      options.onMaintenance()
    end
    local bound = GameInfo.bindBallSync(options.onBallSync)
    owner.delay(bound and ballConfig.SYNC_CONNECTED_INTERVAL or ballConfig.SYNC_RETRY_INTERVAL, step)
  end
  owner.defer(step)
  return true
end

-- lifecycle
function GameInfo.teardown()
  GameInfo.stopMaintenance()
  if syncScope then
    syncScope.destroy()
  end
  syncScope, visualScope, ball, ballData, searchAt, attributeAt = nil, nil, nil, nil, nil, nil
  if scope then
    scope.destroy()
  end
  scope, watcherScope, trainingScope, trainingChanged, collection, targetCache = nil, nil, nil, nil, nil, nil
  evaluationDepth, targetCacheAt, ids = 0, -math.huge, nil
  utils, world, playersService, players, native, matchState, ballInfo, geometry = nil, nil, nil, nil, nil, nil, nil, nil
  lifetime, events, constants, config, ballConfig = nil, nil, nil, nil, nil
end
function GameInfo.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  GameInfo.teardown()
  utils, players, native, matchState = deps.Utils, deps.Players, deps.NativeAccess, deps.MatchState
  ballInfo, geometry = deps.BallInfo, deps.DeflectGeometry
  lifetime, events, constants = deps.Lifetime, deps.Events, deps.GameRules.constants
  config, ids, ballConfig = constants.ball, constants.ids, constants.ball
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
  syncScope = lifetime.scope()
  changed = events.create("BallObserver", utils.recordError)
  local syncCleanup = { Disconnect = syncScope.destroy }
  utils.trackGlobal(syncCleanup)
  syncScope.add(function()
    utils.untrackGlobal(syncCleanup)
  end)
  syncScope.add(changed.clear)
  getReplicator, invalidateSnapshotCache = native.getBallReplicator, emit
  serverNow = function()
    return world:GetServerTimeNow()
  end
  reportError = function(detail)
    utils.recordError("GameInfo.sync", detail)
  end
  lastSync, packet, packetAt, syncReceivedAt = nil, nil, 0, 0
  receivedSequence, version, lastServerTime, nativeEntry = nil, 0, nil, nil
  syncScope.add(detachNative)
  for _, name in ipairs({ "LastParryAt", "LastParryBy", "LastParryTarget", "ClashStartedAt", "ClashHits" }) do
    syncScope.connect(world:GetAttributeChangedSignal(name), function()
      emit({ Source = "clash" })
    end)
  end
  syncScope.connect(world:GetAttributeChangedSignal("GameBallTarget"), function()
    attributeAt = os.clock()
    emit({ Source = "target", TargetPlayerID = world:GetAttribute("GameBallTarget") })
  end)
  syncScope.connect(world.DescendantAdded or world.ChildAdded, function(item)
    if item.Name == "GameBall" and item:IsA("BasePart") and ball ~= item then
      watchBall(item)
    end
  end)
  syncScope.connect(world.DescendantRemoving or world.ChildRemoved, function(item)
    if item == ball then
      watchBall(nil)
      searchAt = 0
    end
  end)
  searchAt, attributeAt = 0, 0
  scope.add(GameInfo.observeChange(invalidate))
  GameInfo.getBall()
  return true
end

-- context
function GameInfo.bindBallSync(handler)
  bindTraining()
  return bindBallSyncTransport(handler)
end
function GameInfo.isTrainingArea()
  return inTrainingArea()
end
function GameInfo.isCurrentTrainingArea(area)
  return area ~= nil and getTrainingArea() == area
end
function GameInfo.getGameContext()
  return matchState.getGameContext(inTrainingArea())
end
function GameInfo.installBallWatcher(track, callback)
  if type(track) ~= "function" then
    return false, "trackConnection invalido"
  end
  if watcherScope then
    watcherScope.destroy()
  end
  watcherScope = scope.child()
  local connection = GameInfo.observeChange(function(data)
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

-- snapshot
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
