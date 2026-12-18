-- [[ Phantom Ball state facade and snapshot composition ]]
--!optimize 2

local GameInfo = {}
local utils, world, players, registry, native, abilities, motion, matchState, latency, observer, inventory, projection, config, ids
local scope, watcherScope, training, targeting, snapshotBuilder
local evaluationDepth = 0
local targetCache, targetCacheAt
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
local function finiteVector(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end
local function validBallSpeed(value) return finite(value) and value >= 0 and value <= config.MAX_VALID_SPEED end
local function invalidate()
  if snapshotBuilder then
    snapshotBuilder.invalidate()
  end
  targetCache, targetCacheAt = nil, -math.huge
end
local function inTrainingArea() return training ~= nil and training.getArea() ~= nil end
local function snapshot(time) return snapshotBuilder and snapshotBuilder.get(time) or nil end
local function resolveTarget(time, provider, sync, currentBall)
  time = finite(time) and time or utils.now()
  if targetCache and time >= targetCacheAt and (evaluationDepth > 0 or time - targetCacheAt < config.SNAPSHOT_CACHE_INTERVAL) then
    return targetCache
  end
  if provider == nil then
    provider = native.getBallReplicator()
  end
  if sync == nil then
    sync = observer.getSyncData(provider or false)
  end
  if currentBall == nil then
    currentBall = observer.getBall()
  end
  local receivedAt = observer.getReceivedAt()
  local matchStatus = world:GetAttribute("MatchStatus")
  local report = targeting.resolve({
    player = players.LocalPlayer,
    players = players,
    playerList = registry.getPlayers(),
    world = world,
    ball = currentBall,
    sync = sync,
    syncFresh = receivedAt > 0 and time >= receivedAt and time - receivedAt <= config.PACKET_AGE,
    receivedAt = receivedAt,
    attributeAt = observer.getTargetAttributeAt(),
    provider = provider,
    serverNow = world:GetServerTimeNow(),
    sequence = observer.getSyncSequence(sync, provider),
    maxAge = config.PACKET_AGE,
    active = not finite(matchStatus) or matchStatus == 6,
  })
  targetCache, targetCacheAt = report, time
  return report
end
function GameInfo.teardown()
  if observer then
    observer.stopMaintenance()
  end
  if scope then
    scope.destroy()
  end
  scope, watcherScope, training, targeting, snapshotBuilder, targetCache = nil, nil, nil, nil, nil, nil
  evaluationDepth, targetCacheAt, ids = 0, -math.huge, nil
  utils, world, players, registry, native, abilities, motion, matchState, latency, observer, inventory, projection, config =
    nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
end
function GameInfo.setup(deps)
  GameInfo.teardown()
  utils, registry, native, abilities = deps.Utils, deps.PlayerRegistry, deps.Native, deps.Abilities
  motion, matchState, latency, observer, inventory, projection = deps.Motion, deps.MatchState, deps.Latency, deps.Observer, deps.Inventory, deps.Projection
  config, ids = deps.Rules.constants.ball, deps.Rules.constants.ids
  world, players = utils.getWorkspace(), utils.getPlayers()
  scope = deps.Lifetime.scope()
  local cleanup = { Disconnect = scope.destroy }
  utils.trackGlobal(cleanup)
  scope.add(function() utils.untrackGlobal(cleanup) end)
  training = deps.Training.create({ utils = utils, registry = registry, world = world, players = players, changed = invalidate })
  scope.add(training.destroy)
  targeting = deps.Targeting.create({})
  scope.add(observer.observeChange(invalidate))
  snapshotBuilder = deps.Snapshots.create({
    utils = utils,
    world = world,
    players = players,
    config = config,
    getPlayerParts = registry.getParts,
    getTrainingState = training.getState,
    getTrainingBall = training.getBall,
    getTrainingParryAt = training.getParryAt,
    getTrainingSignals = targeting.training,
    inTrainingArea = inTrainingArea,
    inEvaluation = function() return evaluationDepth > 0 end,
    getBall = observer.getBall,
    getReplicator = native.getBallReplicator,
    syncData = observer.getSyncData,
    resolveTarget = resolveTarget,
    syncSequence = observer.getSyncSequence,
    getBallFrozen = observer.getBallFrozen,
    getReceivedAt = observer.getReceivedAt,
    getVersion = observer.getSyncVersion,
  })
  return true
end
function GameInfo.isTrainingArea() return inTrainingArea() end
function GameInfo.isCurrentTrainingArea(area) return area ~= nil and training ~= nil and training.getArea() == area end
function GameInfo.fireTrainingParry()
  if not training then
    return false, "treino indisponível"
  end
  return training.fireParry()
end
function GameInfo.observeTraining(callback) return training.observe(callback) end
function GameInfo.getTrainingWindow(speed) return training and training.getWindow(speed) end
function GameInfo.getGameContext() return matchState.getGameContext(inTrainingArea()) end
function GameInfo.bindBallSync(handler)
  if training then
    training.bind()
  end
  return observer.bindBallSync(handler)
end
function GameInfo.installBallWatcher(track, callback)
  if type(track) ~= "function" then
    return false, "trackConnection invalido"
  end
  if watcherScope then
    watcherScope.destroy()
  end
  watcherScope = scope.child()
  local connection = observer.observeChange(function(data)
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
    if training then
      training.bind()
    end
  end
  return observer.startMaintenance(settings)
end
function GameInfo.stopMaintenance()
  if observer then
    observer.stopMaintenance()
  end
end
function GameInfo.getBallPosition(value) return value.Position end
function GameInfo.getBallVelocity(value) return value.AssemblyLinearVelocity end
function GameInfo.getRootPosition(root) return root.Position end
function GameInfo.getPlayers() return registry.getPlayers() end
function GameInfo.getPlayerParts(id) return registry.getParts(id) end
function GameInfo.getSyncData() return observer.getSyncData() end
function GameInfo.getSyncSequence() return observer.getSyncSequence() end
function GameInfo.getSnapshot(_, time) return snapshot(time) end
function GameInfo.getSnapshotAt(time) return snapshot(time) end
function GameInfo.getParrySnapshot(time, localTarget, needVelocity, minimumServerTime)
  return projection.getParrySnapshot(snapshot(time), localTarget, needVelocity, minimumServerTime)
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
function GameInfo.endEvaluation() evaluationDepth = math.max(0, evaluationDepth - 1) end
function GameInfo.getParryTargetStatus(time)
  targetCache, targetCacheAt = nil, -math.huge
  return resolveTarget(time)
end
function GameInfo.getTargetSignals(time)
  if inTrainingArea() then
    local state = training.getState()
    local id = state and state.goal
    local valid = finite(id) and id > 0
    return table.freeze({
      mode = "training",
      targetId = valid and id or -1,
      targeted = valid and players.LocalPlayer ~= nil and id == players.LocalPlayer.UserId,
      known = valid,
      signals = table.freeze({}),
    })
  end
  return resolveTarget(time)
end
function GameInfo.getTargetId()
  if inTrainingArea() then
    local state = training.getState()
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
  local floor = world:GetServerTimeNow() - elapsed - GameInfo.getAveragePing()
  return value.serverTime >= floor - 0.000001
end
function GameInfo.getHaunterEvent() return native.getRemote("generated", ids.HAUNTER_REMOTE) end
function GameInfo.getManifestRemote() return native.getRemote("generated", ids.MANIFEST_REMOTE) end
function GameInfo.getDarkSealEventId() return ids.DARK_EVENT end
function GameInfo.getStatus()
  if not snapshotBuilder then
    return { available = false }
  end
  local now = utils.now()
  local value = snapshot(now)
  return {
    schema = utils.apiVersion(),
    clash = GameInfo.getClashStatus(),
    generatedAt = now,
    available = value ~= nil,
    targetId = value and value.targetId or -1,
    targeted = value and value.targeted or false,
    targeting = GameInfo.getTargetSignals(now),
    speed = value and value.speed or 0,
  }
end
function GameInfo.areAbilitiesEnabled(...) return abilities.areAbilitiesEnabled(...) end
function GameInfo.getNativeButtonAnimations(...) return abilities.getNativeButtonAnimations(...) end
function GameInfo.getAbilityAvailability(...) return abilities.getAbilityAvailability(...) end
function GameInfo.observeAbilityMode(...) return abilities.observeAbilityMode(...) end
function GameInfo.getParrySignal(...) return abilities.getParrySignal(...) end
function GameInfo.getLastAcceptedDeflectAt(...) return abilities.getLastAcceptedDeflectAt(...) end
function GameInfo.getDeflectAbility(...) return abilities.getDeflectAbility(...) end
function GameInfo.getPlayerDeflectRange(...) return abilities.getPlayerDeflectRange(...) end
function GameInfo.getDeflectCallStamp(...) return abilities.getDeflectCallStamp(...) end
function GameInfo.getLastDeflectPressAt(...) return abilities.getLastDeflectPressAt(...) end
function GameInfo.getMinimumSpamInterval(...) return abilities.getMinimumSpamInterval(...) end
function GameInfo.getAutoSpamDelay(...) return abilities.getAutoSpamDelay(...) end
function GameInfo.getDashAbility(...) return abilities.getDashAbility(...) end
function GameInfo.getDeflectAnimationCatalog(...) return abilities.getDeflectAnimationCatalog(...) end
function GameInfo.getDeflectAttemptAnimationIds(...) return abilities.getDeflectAttemptAnimationIds(...) end
function GameInfo.getFierceDeflectAbility(...) return abilities.getFierceDeflectAbility(...) end
function GameInfo.getDarkSealAbility(...) return abilities.getDarkSealAbility(...) end
function GameInfo.getPlayerMotion(...) return motion.getPlayerMotion(...) end
function GameInfo.getDeflectTargetPrediction(...) return motion.getDeflectTargetPrediction(...) end
function GameInfo.getPlayerDistance(...) return motion.getPlayerDistance(...) end
function GameInfo.getLocalDashState(...) return motion.getLocalDashState(...) end
function GameInfo.getPlayerDashKind(...) return motion.getPlayerDashKind(...) end
function GameInfo.isPlayerDashing(...) return motion.isPlayerDashing(...) end
function GameInfo.isNativeClash(...) return matchState.isNativeClash(...) end
function GameInfo.getClashStatus(...) return matchState.getClashStatus(...) end
function GameInfo.IsInClash(...) return matchState.IsInClash(...) end
function GameInfo.getExodusClashContext(...) return matchState.getExodusClashContext(...) end
function GameInfo.getNativeClashContext(...) return matchState.getNativeClashContext(...) end
function GameInfo.getClashContext(...) return matchState.getClashContext(...) end
function GameInfo.getBallSpeedLimits(...) return native.getBallSpeedLimits(...) end
function GameInfo.getDefenseSource(...) return native.getDefenseSource(...) end
function GameInfo.usesSharedLayout(...) return native.usesSharedLayout(...) end
function GameInfo.getLocalPing(...) return latency.getLocalPing(...) end
function GameInfo.getAveragePing(...) return latency.getAveragePing(...) end
function GameInfo.getBall(...) return observer.getBall(...) end
function GameInfo.getBallFrozen(...) return observer.getBallFrozen(...) end
function GameInfo.getBallTargetAttribute(...) return observer.getBallTargetAttribute(...) end
function GameInfo.getSyncVersion(...) return observer.getSyncVersion(...) end
function GameInfo.applyPacket(...) return observer.applyPacket(...) end
function GameInfo.decodeBallPacket(...) return observer.decodeBallPacket(...) end
function GameInfo.applySync(...) return observer.applySync(...) end
function GameInfo.createCrateNetwork(...) return inventory.createCrateNetwork(...) end
function GameInfo.spinCrate(...) return inventory.spinCrate(...) end

GameInfo.__contract = {
  access = {
    references = {
      "getDeflectAbility",
      "getDashAbility",
      "getFierceDeflectAbility",
      "getDarkSealAbility",
      "getDefenseSource",
      "getPlayers",
      "getSnapshot",
      "getSnapshotAt",
      "getParrySnapshot",
      "getDefenseSnapshot",
      "getTargetSignals",
      "getParryTargetStatus",
    },
    default = "game.write",
    methods = {
      fireTrainingParry = "combat.execute",
      createCrateNetwork = "game.inventory",
      spinCrate = "game.inventory",
    },
  },
  requires = {
    Utils = "utils",
    PlayerRegistry = "playerregistry",
    Native = "nativeapi",
    Abilities = "abilities",
    Motion = "playermotion",
    MatchState = "matchstate",
    Latency = "networklatency",
    Observer = "ballobserver",
    Inventory = "inventoryactions",
    Projection = "ballprojection",
    Rules = "rules",
    Lifetime = "lifetime",
    Training = "training",
    Targeting = "targeting",
    Snapshots = "snapshots",
  },
  requiresMethods = {
    Abilities = {
      "areAbilitiesEnabled",
      "getNativeButtonAnimations",
      "getAbilityAvailability",
      "observeAbilityMode",
      "getParrySignal",
      "getLastAcceptedDeflectAt",
      "getDeflectAbility",
      "getPlayerDeflectRange",
      "getDeflectCallStamp",
      "getLastDeflectPressAt",
      "getMinimumSpamInterval",
      "getAutoSpamDelay",
      "getDashAbility",
      "getDeflectAnimationCatalog",
      "getDeflectAttemptAnimationIds",
      "getFierceDeflectAbility",
      "getDarkSealAbility",
    },
    Motion = { "getPlayerMotion", "getDeflectTargetPrediction", "getPlayerDistance", "getLocalDashState", "getPlayerDashKind", "isPlayerDashing" },
    MatchState = { "isNativeClash", "getClashStatus", "IsInClash", "getExodusClashContext", "getNativeClashContext", "getClashContext", "getGameContext" },
    Native = { "getBallSpeedLimits", "getDefenseSource", "usesSharedLayout", "getRemote", "getBallReplicator" },
    Latency = { "getLocalPing", "getAveragePing" },
    Observer = {
      "getBall",
      "getBallFrozen",
      "getBallTargetAttribute",
      "getSyncVersion",
      "applyPacket",
      "decodeBallPacket",
      "applySync",
      "getSyncData",
      "getSyncSequence",
      "getReceivedAt",
      "getTargetAttributeAt",
      "observeChange",
      "bindBallSync",
      "startMaintenance",
      "stopMaintenance",
    },
    Inventory = { "createCrateNetwork", "spinCrate" },
    Utils = { "now", "apiVersion", "isFiniteNumber", "getPlayers", "getWorkspace", "getReplicatedStorage", "trackGlobal", "untrackGlobal", "recordError" },
    PlayerRegistry = { "getParts", "getPlayers" },
    Projection = { "getParrySnapshot" },
    Lifetime = { "scope" },
    Training = { "create" },
    Targeting = { "create" },
    Snapshots = { "create" },
  },
  requiresData = { Rules = { "constants" } },
  provides = {
    "getParrySignal",
    "getTrainingWindow",
    "isNativeClash",
    "getLastAcceptedDeflectAt",
    "getSyncVersion",
    "teardown",
    "beginEvaluation",
    "endEvaluation",
    "getPlayers",
    "getPlayerParts",
    "getDefenseSource",
    "usesSharedLayout",
    "setup",
    "applyPacket",
    "isTrainingArea",
    "isCurrentTrainingArea",
    "getGameContext",
    "observeTraining",
    "fireTrainingParry",
    "getBall",
    "getBallPosition",
    "getBallVelocity",
    "getRootPosition",
    "getLocalPing",
    "getAveragePing",
    "areAbilitiesEnabled",
    "getAbilityAvailability",
    "getNativeButtonAnimations",
    "observeAbilityMode",
    "getPlayerDistance",
    "getPlayerMotion",
    "getDeflectTargetPrediction",
    "getHaunterEvent",
    "getBallFrozen",
    "getDeflectAbility",
    "getPlayerDeflectRange",
    "getLastDeflectPressAt",
    "getDeflectCallStamp",
    "getAutoSpamDelay",
    "getMinimumSpamInterval",
    "getDashAbility",
    "getLocalDashState",
    "isPlayerDashing",
    "getPlayerDashKind",
    "getFierceDeflectAbility",
    "getDarkSealAbility",
    "getDarkSealEventId",
    "createCrateNetwork",
    "spinCrate",
    "getBallSpeedLimits",
    "getManifestRemote",
    "getClashContext",
    "getNativeClashContext",
    "getClashStatus",
    "IsInClash",
    "getExodusClashContext",
    "getStatus",
    "getSnapshot",
    "getSnapshotAt",
    "getParrySnapshot",
    "getDefenseSnapshot",
    "isSnapshotAfterDeflect",
    "isSnapshotValid",
    "getSyncData",
    "getSyncSequence",
    "decodeBallPacket",
    "getTargetId",
    "getTargetSignals",
    "getParryTargetStatus",
    "getDeflectAttemptAnimationIds",
    "getDeflectAnimationCatalog",
    "getBallTargetAttribute",
    "applySync",
    "installBallWatcher",
    "bindBallSync",
    "startMaintenance",
    "stopMaintenance",
  },
}

return GameInfo
