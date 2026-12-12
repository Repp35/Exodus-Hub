-- [[ deflectgeometry ]]
--!optimize 2
--!native

-- code
local Geometry = {}
local abilityAPI, nativeAPI, latencyAPI
local gameInfo
local rules, constants, trajectory, physics
local players
local world
local CONFIG = {
  AUTO_PARRY_TRIGGER_PADDING = 0,
  TRAINING_TRIGGER_PADDING = 2,
  TRAINING_MAX_PING = 0.25,
  TRAINING_MAX_LEAD_FACTOR = 0.8,
  FRAME_BASE = 1 / 60,
}

local EMPTY_OPTIONS = {}
local function finite(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end
local function vector(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end
local function validBallSpeed(value) return finite(value) and value >= 0 and value <= 1000 end
local function projectParts(range, speed, window, factor, latency, extraRange, latencyFactor, padding)
  speed = finite(speed) and math.max(0, speed) or 0
  range = finite(range) and range or 0
  extraRange = finite(extraRange) and extraRange or 0
  window = finite(window) and math.max(0, window) or 0
  factor = finite(factor) and math.max(0, factor) or 1
  latency = finite(latency) and math.max(0, latency) or 0
  latencyFactor = finite(latencyFactor) and math.max(0, latencyFactor) or 1
  padding = finite(padding) and padding or 0
  local windowRadius, pingRadius = speed * window * factor, speed * latency * latencyFactor
  return range + extraRange + windowRadius + pingRadius + padding, windowRadius, pingRadius, window * factor + latency * latencyFactor
end
function Geometry.setup(deps)

  abilityAPI, nativeAPI, latencyAPI = deps.Abilities, deps.NativeAPI, deps.Latency
  if type(deps) ~= "table" or type(deps.GameInfo) ~= "table" or type(deps.Utils) ~= "table" then
    return false, "GameInfo ou Utils ausente"
  end
  local nextPlayers, nextWorld = deps.Utils.getPlayers(), deps.Utils.getWorkspace()
  if not nextPlayers or not nextWorld then
    return false, "Players ou Workspace ausente"
  end
  gameInfo, players, world = deps.GameInfo, nextPlayers, nextWorld
  rules, constants, trajectory, physics = deps.Rules, deps.Rules.constants, deps.Trajectory, deps.Physics
  CONFIG.WINDOW_BASE, CONFIG.WINDOW_SPREAD = constants.defense.WINDOW_SLOW, constants.defense.WINDOW_SLOW - constants.defense.WINDOW_FAST
  CONFIG.RANGE_BASE, CONFIG.RANGE_BONUS_SPAN, CONFIG.RANGE_BONUS_STEP =
    constants.defense.RANGE_BASE, constants.defense.RANGE_MAX - constants.defense.RANGE_BASE, constants.defense.RANGE_STEP
  CONFIG.TRAINING_BASE_SPEED, CONFIG.TRAINING_MAX_SPEED = constants.ball.MIN_SPEED, constants.ball.MAX_SPEED
  CONFIG.TRAINING_DEFLECT_DISTANCE = constants.defense.RANGE_BASE
  CONFIG.TRAINING_WINDOW_SLOW, CONFIG.TRAINING_WINDOW_FAST = constants.defense.WINDOW_SLOW, constants.defense.WINDOW_FAST
  CONFIG.TRAINING_WINDOW_FACTOR = constants.parry.DEFAULT_FACTOR
  return true
end
function Geometry.getDeflectRangeParameters() return CONFIG.RANGE_BASE, CONFIG.RANGE_BONUS_SPAN, CONFIG.RANGE_BONUS_STEP end
function Geometry.getDeflectRange()
  local player = players.LocalPlayer
  return player and abilityAPI.getPlayerDeflectRange(player.UserId) or nil
end
function Geometry.getPlayerDeflectRange(id) return abilityAPI.getPlayerDeflectRange(id) end
function Geometry.getPlayerRawRadius(id, speed, includePing)
  local range = Geometry.getPlayerDeflectRange(id)
  if not range then
    return nil
  end
  local latency = includePing and latencyAPI.getAveragePing() or 0
  if not finite(latency) or latency < 0 then
    latency = 0
  end
  return range + (finite(speed) and math.max(0, speed) * latency or 0)
end
function Geometry.getDeflectWindow(speed, includeResilience, playerId, knownLocalClash)
  local low, high = nativeAPI.getBallSpeedLimits()
  local gameBall = nativeAPI.getDefenseSource()
  if not finite(speed) then
    local sync = gameInfo.getSyncData()
    if sync and finite(sync.Speed) then
      speed = sync.Speed
    end
  end
  if not finite(speed) or high <= low then
    return nil
  end
  local window = rules.getWindow(speed, low, high, constants.defense.WINDOW_SLOW, constants.defense.WINDOW_FAST)
  local player = playerId and players:GetPlayerByUserId(playerId) or players.LocalPlayer
  local inClash = false
  if playerId == nil and type(knownLocalClash) == "boolean" then
    inClash = gameBall ~= nil and player ~= nil and knownLocalClash
  elseif gameBall and player and type(gameBall.IsInClash) == "function" then
    inClash = gameBall:IsInClash(player) == true
  end
  if inClash and type(gameBall.GetClashMinWindow) == "function" then
    local minimum = gameBall:GetClashMinWindow(speed)
    if finite(minimum) then
      window = math.max(window, minimum)
    end
  end
  if inClash and type(gameBall.ApplyClashPressure) == "function" then
    window = gameBall:ApplyClashPressure(window, player)
  elseif inClash and type(gameBall.GetClashWindowScale) == "function" then
    local scale = gameBall:GetClashWindowScale()
    if finite(scale) and scale > 0 then
      window *= scale
    end
  end
  return window
end
function Geometry.getDefensePhysics()
  local gameBall = nativeAPI.getDefenseSource()
  local player = players.LocalPlayer
  local ping = latencyAPI.getAveragePing()
  if not finite(ping) or ping < 0 then
    ping = 0
  end
  local grace, cap = ping + 0.075, 0.35
  local press = player and player:GetAttribute("PressDelay")
  if finite(press) then
    grace = math.max(grace, press + 0.05)
    cap = math.clamp(press + 0.05, 0.35, 0.45)
  end
  grace = math.clamp(grace, 0.075, cap)
  local inClash = gameBall and player and type(gameBall.IsInClash) == "function" and gameBall:IsInClash(player) == true
  if inClash and type(gameBall.ApplyClashPressureGrace) == "function" then
    grace = gameBall:ApplyClashPressureGrace(grace, player)
  end
  local kill = gameBall and type(gameBall.GetKillDistance) == "function" and gameBall:GetKillDistance() or 4
  return {
    killRadius = kill,
    grace = grace,
    ping = ping,
    uplink = ping,
    serverNow = world:GetServerTimeNow(),
    inClash = inClash == true,
    clashKnown = gameBall ~= nil and player ~= nil and type(gameBall.IsInClash) == "function",
  }
end
function Geometry.getDeflectGeometry(speed, window, factor, _scaleBase, latencyOverride, options)
  if not validBallSpeed(speed) then
    return nil
  end
  options = type(options) == "table" and options or EMPTY_OPTIONS
  local includeResilience = options.resilience ~= false
  local range = includeResilience and Geometry.getDeflectRange() or CONFIG.RANGE_BASE
  if not finite(range) or range <= 0 then
    range = CONFIG.RANGE_BASE
  end
  if window == "ap" then
    window = Geometry.getAutoParryWindow(speed)
  elseif not finite(window) then
    window = Geometry.getDeflectWindow(speed, includeResilience)
    if finite(window) then
      local minimum = finite(options.minimumWindow) and math.max(0, options.minimumWindow) or 0
      window = math.max(window, minimum)
    end
  end
  if finite(window) then
    window = window * (finite(options.windowScale) and math.max(0, options.windowScale) or 1)
    window += finite(options.windowOffset) and options.windowOffset or 0
    if options.speedWindowBonus == true then
      local low, high = nativeAPI.getBallSpeedLimits()
      if finite(low) and finite(high) and high > low then
        window += CONFIG.WINDOW_SPREAD * 0.20 * math.clamp((speed - low) / (high - low), 0, 1)
      end
    end
  end
  if not finite(window) or window < 0 then
    return nil
  end
  local latency = options.ping == false and 0 or (finite(latencyOverride) and latencyOverride or latencyAPI.getAveragePing())
  if not finite(latency) or latency < 0 then
    latency = 0
  end
  factor = finite(factor) and math.max(0, factor) or 1
  local base = range
  local pingFactor = finite(options.latencyFactor) and math.max(0, options.latencyFactor) or factor
  local full, windowRadius, pingRadius, effectiveWindow = projectParts(base, speed, window, factor, latency, nil, pingFactor)
  return {
    fullRadius = full,
    baseRadius = CONFIG.RANGE_BASE,
    windowRadius = windowRadius,
    latencyRadius = pingRadius,
    pureRadius = CONFIG.RANGE_BASE,
    noWindowParryRadius = range,
    resilienceBonus = range - CONFIG.RANGE_BASE,
    pingRadius = pingRadius,
    deflectWindow = window,
    effectiveWindow = effectiveWindow,
    leadTime = window + latency,
    windowFactor = factor,
  }
end
function Geometry.getAutoParryWindow(speed, playerId) return Geometry.getDeflectWindow(speed, false, playerId) end
function Geometry.getAutoParryGeometry(speed, factor, frameLead, latencyOverride, playerId)
  if not validBallSpeed(speed) then
    return nil
  end
  local window = Geometry.getAutoParryWindow(speed, playerId)
  if not finite(window) or window <= 0 then
    return nil
  end
  local range = playerId and Geometry.getPlayerDeflectRange(playerId) or Geometry.getDeflectRange()
  range = finite(range) and range > 0 and range or CONFIG.RANGE_BASE
  local ping = finite(latencyOverride) and math.max(0, latencyOverride) or latencyAPI.getAveragePing()
  ping = finite(ping) and math.max(0, ping) or 0
  factor = finite(factor) and math.clamp(factor, 0, constants.parry.MAX_FACTOR) or constants.parry.DEFAULT_FACTOR
  local frame = finite(frameLead) and math.clamp(frameLead, 0, 0.15) or 0
  local jitter = latencyAPI.getJitter()
  local uncertainty = math.min(frame * 0.5, 0.025) + math.min(jitter * 2, 0.05)
  local speedRadius = math.clamp(1 + math.floor(speed / constants.parry.SPEED_DIVISOR), 1, 300)
  local speedLead = math.max(0, (speedRadius - range) / math.max(speed, 1))
  local early = math.min(math.max(0, window - uncertainty), math.max(0, window * factor, speedLead))
  local lead = ping + early
  return {
    fullRadius = range + speed * lead,
    pureRadius = CONFIG.RANGE_BASE,
    noWindowParryRadius = range,
    resilienceBonus = range - CONFIG.RANGE_BASE,
    pingRadius = speed * ping,
    deflectWindow = window,
    effectiveWindow = lead,
    leadTime = lead,
    serverLeadTime = window + ping,
    windowFactor = factor,
    triggerPadding = 0,
    earlyWindow = early,
    speedLead = speedLead,
    uncertainty = uncertainty,
    networkLead = ping + frame,
    uplinkLead = ping,
    frameLead = frame,
    autoParry = true,
    killRadius = constants.defense.KILL_RADIUS,
  }
end
function Geometry.getAutoParryTiming(value, own, options)
  options = type(options) == "table" and options or EMPTY_OPTIONS
  if type(value) ~= "table" or not vector(own) or not vector(value.position) then
    return nil
  end
  local speed = value.syncSpeed or value.speed
  if not validBallSpeed(speed) or speed < constants.ball.MIN_SPEED then
    return nil
  end
  local ping = finite(options.ping) and math.max(0, options.ping) or latencyAPI.getAveragePing()
  local factor = finite(options.factor) and math.clamp(options.factor, 0, constants.parry.MAX_FACTOR) or constants.parry.DEFAULT_FACTOR
  local training = value.mode == "training"
  local result
  if training then
    local window = gameInfo.getTrainingWindow(speed)
    if not finite(window) or window <= 0 then
      return nil
    end
    local frame = finite(options.frameLead) and math.clamp(options.frameLead, 0, 0.15) or 0
    result = {
      noWindowParryRadius = CONFIG.RANGE_BASE,
      deflectWindow = window,
      windowFactor = factor,
      effectiveWindow = window * factor + ping + frame,
      uplinkLead = ping,
      frameLead = frame,
      training = true,
    }
  else
    result = Geometry.getAutoParryGeometry(speed, factor, options.frameLead, ping, options.playerId)
  end
  if not result then
    return nil
  end
  local delta = value.position - own
  local distance, closing = delta.Magnitude, speed
  local ownVelocity = vector(options.rootVelocity) and options.rootVelocity or Vector3.zero
  if vector(value.velocity) then
    closing = distance > 0.001 and -(value.velocity - ownVelocity):Dot(delta) / distance or speed
  end
  if not finite(closing) then
    return nil
  end
  local radius, lead = result.noWindowParryRadius, result.effectiveWindow
  if not training and (not value.motion or value.motion.targetId ~= value.targetId or value.targetUncertain) then
    return nil
  end
  if training then
    local frame = finite(options.frameLead) and options.frameLead or 1 / 60
    local uncertainty = math.min(frame, 0.05) + math.min(latencyAPI.getJitter() * 2, 0.05)
    lead = ping + math.max(0, result.deflectWindow - uncertainty)
    result.effectiveWindow = lead
  end
  local horizon = math.max(0.06, lead + math.max((options.frameLead or 1 / 60) * 2, 0.035))
  local entry, killTime = physics.getImpactTimes(value, own, ownVelocity, radius, constants.defense.KILL_RADIUS, horizon)
  entry = finite(entry) and entry or math.huge
  result.speed, result.distance, result.closingSpeed = speed, distance, closing
  result.fullRadius = radius + math.max(0, closing) * lead
  result.triggerDistance, result.timeToRange = result.fullRadius, entry
  result.timeToTrigger, result.ready = math.max(0, entry - lead), entry <= lead
  result.approaching = closing > 0
  result.killRadius = constants.defense.KILL_RADIUS
  result.timeToKill = killTime or math.huge
  return result
end
function Geometry.getParryTiming(value, own, options)
  options = type(options) == "table" and options or EMPTY_OPTIONS
  if options.profile == "autoParry" then
    return Geometry.getAutoParryTiming(value, own, options)
  end
  if type(value) ~= "table" or not vector(value.position) or not vector(own) or not vector(value.velocity) then
    return nil
  end
  local speed = value.syncSpeed ~= nil and value.syncSpeed or value.speed
  if not validBallSpeed(speed) or speed < (value.mode == "training" and 1 or 16) then
    return nil
  end
  local ping = finite(options.ping) and math.max(0, options.ping) or latencyAPI.getAveragePing()
  local factor = finite(options.factor) and math.max(0, options.factor) or 1
  local training = value.mode == "training"
  local window = finite(options.window) and math.max(0, options.window) or nil
  local g = training and Geometry.getTrainingGeometry(speed, factor, window)
    or Geometry.getDeflectGeometry(speed, window or Geometry.getDeflectWindow(speed, false), factor, false, ping, { latencyFactor = 1 })
  if not g then
    return nil
  end
  local frame = finite(options.frameLead) and math.max(0, options.frameLead) or 0
  local lead = g.effectiveWindow + frame + (training and Geometry.getTrainingLatency(ping) or 0)
  if finite(options.maxWindowLead) then
    lead = math.min(lead, ping + math.max(0, options.maxWindowLead))
  end
  local distance, closing, _, entry = Geometry.getTrajectory(value.position, value.velocity, own, speed, g, nil, options.rootVelocity)
  local killRadius = Geometry.getKillRadius()
  local danger = Geometry.getDanger(value.position, value.velocity, own, speed, killRadius, 0, options.rootVelocity)
  local timing = table.clone(g)
  timing.speed, timing.velocity, timing.distance, timing.closingSpeed = speed, value.velocity, distance, closing
  local _, cap, step = Geometry.getDeflectRangeParameters()
  timing.resilience = {
    size = g.resilienceBonus,
    cap = cap,
    perParry = step,
    stack = math.floor(g.resilienceBonus / step + 0.5),
    maxStack = math.ceil(cap / step),
    source = "DeflectRange",
  }
  timing.fullRadius = g.noWindowParryRadius + (g.triggerPadding or 0) + math.max(0, closing) * lead
  timing.parryRadius, timing.triggerDistance, timing.effectiveWindow = timing.fullRadius, timing.fullRadius, lead
  timing.timeToRange, timing.predictionTimeToRange, timing.tti = entry, entry, entry
  timing.timeToTrigger = math.max(0, entry - lead)
  timing.timeToKill, timing.killRadius = danger and danger.entryTime or math.huge, killRadius
  timing.ready = entry == 0 or (closing > 0 and entry <= lead)
  timing.approaching, timing.targeted = closing > 0, value.targeted == true
  timing.distanceToParryRadius, timing.adaptiveWindowFactor = distance - timing.fullRadius, factor
  timing.defenseRadius, timing.radiusGateLead = Geometry.getGuaranteedRadius(g, speed, ping), g.deflectWindow
  timing.predictionSource, timing.training = value.predictionSource or "visual_fallback", training
  return timing
end
function Geometry.getProjectedDeflectRadius(geometry, closingSpeed)
  if type(geometry) ~= "table" or not finite(geometry.noWindowParryRadius) or not finite(geometry.effectiveWindow) or not finite(closingSpeed) then
    return nil
  end
  return geometry.noWindowParryRadius + math.max(0, closingSpeed) * geometry.effectiveWindow
end
function Geometry.getTrainingGeometry(speed, factor, windowOverride)
  speed = finite(speed) and math.max(speed, CONFIG.TRAINING_BASE_SPEED) or CONFIG.TRAINING_BASE_SPEED
  local span = CONFIG.TRAINING_MAX_SPEED - CONFIG.TRAINING_BASE_SPEED
  local progress = span > 0 and math.clamp((speed - CONFIG.TRAINING_BASE_SPEED) / span, 0, 1) or 1
  local blockWindow = CONFIG.TRAINING_WINDOW_SLOW + (CONFIG.TRAINING_WINDOW_FAST - CONFIG.TRAINING_WINDOW_SLOW) * progress
  local deflectDistance = CONFIG.TRAINING_DEFLECT_DISTANCE
  if finite(windowOverride) and windowOverride >= 0 then
    blockWindow = windowOverride
  end
  factor = finite(factor) and math.max(0, factor) or CONFIG.TRAINING_WINDOW_FACTOR
  local effectiveWindow = blockWindow * factor
  return {
    fullRadius = deflectDistance + speed * effectiveWindow + CONFIG.TRAINING_TRIGGER_PADDING,
    pureRadius = deflectDistance,
    noWindowParryRadius = deflectDistance,
    resilienceBonus = 0,
    pingRadius = 0,
    deflectWindow = blockWindow,
    effectiveWindow = effectiveWindow,
    leadTime = blockWindow,
    windowFactor = factor,
    triggerPadding = CONFIG.TRAINING_TRIGGER_PADDING,
    training = true,
  }
end
function Geometry.isBallWithinDeflectRadius(factor)
  local snapshot = gameInfo.getSnapshotAt()
  if not gameInfo.isSnapshotValid(snapshot) or snapshot.teleported then
    return false
  end
  local player = players.LocalPlayer
  local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
  if not root or not root.Parent then
    return false
  end
  local speed = tonumber(snapshot.syncSpeed)
  if not finite(speed) or speed <= 0 then
    speed = snapshot.speed
  end
  if not finite(speed) or speed <= 0 then
    return false
  end
  local geometry = Geometry.getDeflectGeometry(speed, nil, factor, false)
  return geometry ~= nil and (snapshot.position - root.Position).Magnitude <= geometry.fullRadius
end
function Geometry.resolve(speed, options)
  options = type(options) == "table" and options or EMPTY_OPTIONS
  if options.profile == "training" then
    return Geometry.getTrainingGeometry(speed, options.factor)
  end
  if options.profile == "autoParry" then
    return Geometry.getAutoParryGeometry(speed, options.factor, options.frameLead, options.latency)
  end
  return Geometry.getDeflectGeometry(speed, options.window, options.factor, false, options.latency, options)
end
function Geometry.getRadius(speed, options)
  local result = Geometry.resolve(speed, options)
  if not result then
    return nil
  end
  local component = type(options) == "table" and options.component or "full"
  if component == "base" then
    return result.pureRadius
  end
  if component == "raw" then
    return result.noWindowParryRadius
  end
  if component == "resilience" then
    return result.resilienceBonus
  end
  if component == "ping" then
    return result.pingRadius
  end
  if component == "window" then
    return result.fullRadius - result.noWindowParryRadius - result.pingRadius - (result.triggerPadding or 0)
  end
  if component == "full" then
    return result.fullRadius
  end
  return nil
end
function Geometry.getGuaranteedRadius(value, speed, ping) return value.noWindowParryRadius + math.max(0, speed) * math.max(0, ping) end
function Geometry.withAutoParryFactor(value, factor, closingSpeed, ping)
  local result = table.clone(value)
  result.windowFactor = math.clamp(factor, 0, constants.parry.MAX_FACTOR)
  result.effectiveWindow = (value.uplinkLead or ping or 0) + value.deflectWindow * result.windowFactor + (value.frameLead or 0)
  result.leadTime = result.effectiveWindow
  result.fullRadius = value.noWindowParryRadius + math.max(0, closingSpeed) * result.effectiveWindow
  result.triggerDistance = result.fullRadius
  if finite(value.timeToRange) then
    result.timeToTrigger = math.max(0, value.timeToRange - result.effectiveWindow)
  end
  if finite(value.distance) then
    result.ready = value.distance <= value.noWindowParryRadius or (closingSpeed > 0 and value.distance <= result.fullRadius)
  end
  return result
end
function Geometry.getTrainingTrigger(value, closingSpeed, ping, frameAllowance, retryFactor)
  if finite(retryFactor) then
    return value.noWindowParryRadius + math.max(0, closingSpeed) * value.deflectWindow * retryFactor
  end
  local latency = finite(ping) and math.clamp(ping, 0, CONFIG.TRAINING_MAX_PING) or 0
  local lead = math.min(value.deflectWindow * CONFIG.TRAINING_MAX_LEAD_FACTOR, value.effectiveWindow + latency + CONFIG.FRAME_BASE + frameAllowance)
  return value.noWindowParryRadius + CONFIG.TRAINING_TRIGGER_PADDING + math.max(0, closingSpeed) * lead
end
function Geometry.getTrajectory(...) return trajectory.getTrajectory(...) end
function Geometry.getDanger(...) return trajectory.getDanger(...) end
function Geometry.getTrainingLatency(ping) return finite(ping) and math.clamp(ping, 0, CONFIG.TRAINING_MAX_PING) or 0 end
function Geometry.getProjectedTriggerRadius(value, closingSpeed) return Geometry.getProjectedDeflectRadius(value, closingSpeed) + (value.triggerPadding or 0) end
function Geometry.addLatencyRadius(range, speed, latency) return range + math.max(0, speed) * math.max(0, latency) end
function Geometry.withSpeedWindowBonus(value, speed, low, high, factor)
  local result = table.clone(value)
  if finite(low) and finite(high) and high > low then
    local bonus = CONFIG.WINDOW_SPREAD * 0.20 * math.clamp((speed - low) / (high - low), 0, 1)
    result.deflectWindow += bonus
    result.effectiveWindow += bonus * factor
    result.fullRadius += speed * bonus * factor
    result.leadTime += bonus
  end
  return result
end
function Geometry.projectRadius(...)
  local fullRadius = projectParts(...)
  return fullRadius
end
function Geometry.compose(parts)
  if type(parts) ~= "table" then
    return nil
  end
  local full, windowRadius, pingRadius, effectiveWindow =
    projectParts(parts.range, parts.speed, parts.window, parts.factor, parts.latency, parts.extraRange, parts.latencyFactor, parts.padding)
  return { fullRadius = full, windowRadius = windowRadius, pingRadius = pingRadius, effectiveWindow = effectiveWindow }
end
function Geometry.getWindow(speed, options)
  local value = Geometry.resolve(speed, options)
  if not value then
    return nil
  end
  if type(options) == "table" and options.raw == true then
    return value.deflectWindow
  end
  return value.deflectWindow * value.windowFactor
end
function Geometry.getKillRadius(value)
  if type(value) == "table" then
    return finite(value.killRadius) and value.killRadius or constants.defense.KILL_RADIUS
  end
  local source = nativeAPI.getDefenseSource()
  local radius = source and type(source.GetKillDistance) == "function" and source:GetKillDistance()
  return finite(radius) and radius or constants.defense.KILL_RADIUS
end
Geometry.__contract = {
  access = { default = "internal.read" },
  requires = {
    Latency = "networklatency",
    NativeAPI = "nativeapi",
    Abilities = "abilities",
    GameInfo = "gameinfo",
    Utils = "utils",
    Rules = "rules",
    Trajectory = "trajectory",
    Physics = "ballphysics",
  },
  requiresData = { Rules = { "constants" } },
  requiresMethods = {
    Physics = { "getImpactTimes" },
    Latency = { "getAveragePing", "getJitter" },
    NativeAPI = { "getBallSpeedLimits", "getDefenseSource" },
    Abilities = { "getPlayerDeflectRange" },
    Rules = { "getWindow" },
    Trajectory = { "getTrajectory", "getDanger" },
    GameInfo = { "getSnapshotAt", "getSyncData", "getTrainingWindow", "isSnapshotValid" },
    Utils = { "getPlayers", "getWorkspace" },
  },
  provides = {
    "setup",
    "getDeflectRangeParameters",
    "getDeflectRange",
    "getPlayerDeflectRange",
    "getPlayerRawRadius",
    "getDeflectWindow",
    "getDefensePhysics",
    "getDeflectGeometry",
    "getAutoParryGeometry",
    "getAutoParryWindow",
    "getAutoParryTiming",
    "getParryTiming",
    "getProjectedDeflectRadius",
    "getTrainingGeometry",
    "isBallWithinDeflectRadius",
    "resolve",
    "getRadius",
    "getGuaranteedRadius",
    "withAutoParryFactor",
    "getTrainingTrigger",
    "getTrajectory",
    "getDanger",
    "getTrainingLatency",
    "getProjectedTriggerRadius",
    "addLatencyRadius",
    "withSpeedWindowBonus",
    "projectRadius",
    "compose",
    "getWindow",
    "getKillRadius",
  },
}

return Geometry
