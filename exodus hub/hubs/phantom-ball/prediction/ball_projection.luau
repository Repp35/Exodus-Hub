-- [[ Projection ]]
--!optimize 2

local Projection = {}
local native, observer, registry, abilities, latency, profiler, world, players
local parryProjectionCache
local constants
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
local function finiteVector(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end
local function playerRoot(id)
  local _, _, _, root = registry.getParts(id)
  return root
end
local function projectedSnapshot(value, position, velocity, speed, age, derived)
  local predicted = table.clone(value)
  predicted.visualPosition, predicted.visualVelocity = value.position, value.velocity
  predicted.position, predicted.velocity, predicted.speed = position, velocity, speed
  predicted.predictedVelocity, predicted.predicted, predicted.predictionAge, predicted.predictionSource = derived, true, age, "replicator_simulation"
  value.parrySnapshot, value.parrySampled = predicted, true
  return predicted
end
function Projection.getParrySnapshot(value, localTarget, needVelocity, minimumServerTime)
  if value and localTarget == true and value.mode ~= "training" and (not value.targeted or value.targetUncertain) then
    value = table.clone(value)
    value.targeted, value.targetUncertain, value.targetId = true, false, players.LocalPlayer.UserId
    value.parrySampled, value.parrySnapshot = nil, nil
  end
  if
    not value
    or value.mode == "training"
    or not value.targeted
    or value.ballCanMove == false
    or (value.teleported and localTarget ~= true)
    or value.locked
    or value.targetUncertain
  then
    return value
  end
  if finite(minimumServerTime) and finite(value.serverTime) and value.serverTime < minimumServerTime then
    return value
  end
  if value.parrySampled and (needVelocity == false or not value.parrySnapshot or value.parrySnapshot.predictedVelocity ~= false) then
    return value.parrySnapshot or value
  end
  local provider = native.getBallReplicator()
  if not provider or type(provider.SimulateFrom) ~= "function" or not world then
    return value
  end
  local history = provider.history
  local latest = type(history) == "table" and history[#history]
  local sync = observer.getSyncData(provider)
  local sample, sampleKey
  if type(latest) == "table" and provider.lastSeq == value.syncSequence and latest.targetId == value.targetId then
    sample, sampleKey = latest, latest
  elseif sync and finite(sync.ServerTime) and finiteVector(sync.RealPosition) and finiteVector(sync.ForcedDirection) then
    sampleKey = sync
    sample = {
      position = sync.RealPosition,
      direction = sync.ForcedDirection,
      speed = sync.Speed,
      accel = finite(sync.Accel) and sync.Accel or 0,
      maxSpeed = sync.MaxSpeed or sync.Speed,
      serverTime = sync.ServerTime,
      targetId = sync.TargetPlayerID,
      locked = sync.Locked,
      grace = sync.Grace,
      oldGrace = sync.OldGrace,
      possessed = (sync.PossessorId or 0) ~= 0,
      curveTime = sync.CurveTime or 1,
      curveTimeMax = sync.CurveTimeMax or 1,
      curveAxis = sync.CurveAxis,
      bouncesLeft = sync.BouncesLeft or 0,
      flightTime = sync.FlightTime,
      noSpeedFeel = sync.NoSpeedFeel,
    }

  end
  if not sample or sample.targetId ~= value.targetId or not finite(sample.serverTime) or not finiteVector(sample.position) then
    return value
  end
  local serverNow = world:GetServerTimeNow()
  local age = serverNow - sample.serverTime
  if not finite(age) or age < -constants.ball.FUTURE_TOLERANCE or age > constants.ball.PROJECTION_AGE then
    return value
  end
  local target = playerRoot(value.targetId)
  if not target then
    return value
  end
  local now, own = os.clock(), target.Position
  local radius = abilities.getPlayerDeflectRange(players.LocalPlayer.UserId) or constants.defense.RANGE_BASE
  if localTarget == true then
    local delta = sample.position - own
    local outer = radius + constants.ball.MAX_VALID_SPEED * (math.max(age, 0) + 0.5 * constants.defense.WINDOW_SLOW + latency.getAveragePing())
    if delta:Dot(delta) > outer * outer then
      return nil
    end
  end
  local cache = parryProjectionCache
  if
    cache
    and cache.provider == provider
    and cache.ball == value.ball
    and cache.sample == sampleKey
    and cache.serverTime == sample.serverTime
    and cache.sequence == value.syncSequence
    and cache.own == own
    and now >= cache.at
    and now - cache.at <= 0.001
    and (needVelocity == false or cache.derived)
  then
    return projectedSnapshot(value, cache.position, cache.velocity, sample.speed, cache.age, cache.derived)
  end
  local dt = 1 / 240
  local measured = profiler.begin("game.native_simulation")
  profiler.count("game.native_simulations")
  local ok, position = pcall(provider.SimulateFrom, provider, sample, math.max(age, 0), target.Position)
  if not ok or not finiteVector(position) then
    profiler.finish("game.native_simulation", measured)
    return value
  end
  local velocity = value.velocity
  local derived = false
  local delta = position - own
  if needVelocity ~= false or delta:Dot(delta) > radius * radius then
    profiler.count("game.native_simulations")
    local nextOk, nextPosition = pcall(provider.SimulateFrom, provider, sample, math.max(age, 0) + dt, target.Position)
    if not nextOk or not finiteVector(nextPosition) then
      profiler.finish("game.native_simulation", measured)
      return value
    end
    velocity, derived = (nextPosition - position) / dt, true
  end
  profiler.finish("game.native_simulation", measured)
  cache = cache or {}
  cache.provider, cache.ball, cache.sample, cache.serverTime, cache.sequence = provider, value.ball, sampleKey, sample.serverTime, value.syncSequence
  cache.own, cache.at, cache.position, cache.velocity, cache.age, cache.derived = own, now, position, velocity, math.max(age, 0), derived
  parryProjectionCache = cache
  return projectedSnapshot(value, position, velocity, sample.speed, math.max(age, 0), derived)
end
function Projection.teardown()
  native, observer, registry, abilities, latency, profiler, world, players, parryProjectionCache = nil, nil, nil, nil, nil, nil, nil, nil, nil
end
function Projection.setup(deps)
  Projection.teardown()
  native, observer, registry, abilities, latency, profiler = deps.Native, deps.BallObserver, deps.PlayerRegistry, deps.Abilities, deps.Latency, deps.Profiler
  constants = deps.Rules.constants
  world, players = deps.Utils.getWorkspace(), deps.Utils.getPlayers()
  return true
end

Projection.__contract = {
  provides = { "setup", "teardown", "getParrySnapshot" },
  requires = {
    Native = "nativeapi",
    BallObserver = "ballobserver",
    PlayerRegistry = "playerregistry",
    Abilities = "abilities",
    Latency = "networklatency",
    Profiler = "profiler",
    Utils = "utils",
    Rules = "rules",
  },
  requiresData = { Rules = { "constants" } },
  requiresMethods = {
    Native = { "getBallReplicator" },
    BallObserver = { "getSyncData" },
    PlayerRegistry = { "getParts" },
    Abilities = { "getPlayerDeflectRange" },
    Latency = { "getAveragePing" },
    Profiler = { "begin", "finish", "count" },
    Utils = { "getWorkspace", "getPlayers" },
  },
  access = { references = { "getParrySnapshot" } },
}

return Projection
