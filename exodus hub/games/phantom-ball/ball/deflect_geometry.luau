-- [[ deflect_geometry ]]
--!optimize 2
--!native

-- state
local Geometry = {}
local nativeAPI, players, playersService
local gameInfo
local constants, ballInfo
local world
local EMPTY_OPTIONS = {}

-- config
local config = {
  AUTO_PARRY_TRIGGER_PADDING = 0,
  TRAINING_TRIGGER_PADDING = 2,
  TRAINING_MAX_PING = 0.25,
  TRAINING_MAX_LEAD_FACTOR = 0.8,
  FRAME_BASE = 1 / 60,
}

-- projection
local function finite(value)
  return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
local function vector(value)
  return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end
local function validBallSpeed(value)
  return finite(value) and value >= 0 and value <= 1000
end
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

-- setup
function Geometry.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  nativeAPI, players = deps.NativeAccess, deps.Players
  if type(deps) ~= "table" or type(deps.GameInfo) ~= "table" or type(deps.Utils) ~= "table" then
    return false, "GameInfo ou Utils ausente"
  end
  local nextPlayers, nextWorld = deps.Utils.getPlayers(), deps.Utils.getWorkspace()
  if not nextPlayers or not nextWorld then
    return false, "Players ou Workspace ausente"
  end
  gameInfo, playersService, world = deps.GameInfo, nextPlayers, nextWorld
  constants, ballInfo = deps.GameRules.constants, deps.BallInfo
  config.WINDOW_BASE, config.WINDOW_SPREAD = constants.defense.WINDOW_SLOW, constants.defense.WINDOW_SLOW - constants.defense.WINDOW_FAST
  config.RANGE_BASE, config.RANGE_BONUS_SPAN, config.RANGE_BONUS_STEP =
    constants.defense.RANGE_BASE, constants.defense.RANGE_MAX - constants.defense.RANGE_BASE, constants.defense.RANGE_STEP
  config.TRAINING_BASE_SPEED, config.TRAINING_MAX_SPEED = constants.ball.MIN_SPEED, constants.ball.MAX_SPEED
  config.TRAINING_DEFLECT_DISTANCE = constants.defense.RANGE_BASE
  config.TRAINING_WINDOW_SLOW, config.TRAINING_WINDOW_FAST = constants.defense.WINDOW_SLOW, constants.defense.WINDOW_FAST
  config.TRAINING_WINDOW_FACTOR = constants.parry.DEFAULT_FACTOR
  return true
end

-- range
function Geometry.getDeflectRangeParameters()
  return config.RANGE_BASE, config.RANGE_BONUS_SPAN, config.RANGE_BONUS_STEP
end
function Geometry.getDeflectRange()
  local player = playersService.LocalPlayer
  return player and Geometry.getPlayerDeflectRange(player.UserId) or nil
end
local function rawDeflectRange(player)
  if not player then
    return nil
  end
  local range = player:GetAttribute("DeflectRange")
  return finite(range) and math.clamp(range, constants.defense.RANGE_BASE, constants.defense.RANGE_MAX) or constants.defense.RANGE_BASE
end
function Geometry.getPlayerRawDeflectRange(id)
  return rawDeflectRange(players.getParts(id))
end
function Geometry.getPlayerDeflectRange(id)
  local player = players.getParts(id)
  local range = rawDeflectRange(player)
  if not range then
    return nil
  end
  if range <= constants.defense.RANGE_BASE then
    return range
  end
  local deflectSource = nativeAPI.load("Abilities", "DeflectAbility")
  if deflectSource and type(deflectSource.IsCloseRally) == "function" then
    local ok, close = pcall(deflectSource.IsCloseRally, player, range)
    if ok then
      return close and constants.defense.RANGE_BASE or range
    end
  end
  local source = nativeAPI.getDefenseSource()
  if source and type(source.IsInClash) == "function" and source:IsInClash(player) then
    local by, target = world:GetAttribute("LastParryBy"), world:GetAttribute("LastParryTarget")
    local partner = by == id and target or by
    local _, _, _, own = players.getParts(id)
    local _, _, _, other = players.getParts(partner)
    local kill = type(source.GetKillDistance) == "function" and source:GetKillDistance() or constants.defense.KILL_RADIUS
    if own and other and (own.Position - other.Position).Magnitude <= math.max(20, range + kill + 4) then
      return constants.defense.RANGE_BASE
    end
  end
  return range
end
function Geometry.getPlayerRawRadius(id, speed, includePing)
  local range = Geometry.getPlayerDeflectRange(id)
  if not range then
    return nil
  end
  local latency = includePing and nativeAPI.getAveragePing() or 0
  if not finite(latency) or latency < 0 then
    latency = 0
  end
  return range + (finite(speed) and math.max(0, speed) * latency or 0)
end

-- window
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
  local window = Geometry.windowForSpeed(speed, low, high, constants.defense.WINDOW_SLOW, constants.defense.WINDOW_FAST)
  local player = playerId and playersService:GetPlayerByUserId(playerId) or playersService.LocalPlayer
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
  local player = playersService.LocalPlayer
  local ping = nativeAPI.getAveragePing()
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

-- geometry
function Geometry.getDeflectGeometry(speed, window, factor, _scaleBase, latencyOverride, options)
  if not validBallSpeed(speed) then
    return nil
  end
  options = type(options) == "table" and options or EMPTY_OPTIONS
  local includeResilience = options.resilience ~= false
  local range = includeResilience and Geometry.getDeflectRange() or config.RANGE_BASE
  if not finite(range) or range <= 0 then
    range = config.RANGE_BASE
  end
  if not finite(window) then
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
        window += config.WINDOW_SPREAD * 0.20 * math.clamp((speed - low) / (high - low), 0, 1)
      end
    end
  end
  if not finite(window) or window < 0 then
    return nil
  end
  local latency = options.ping == false and 0 or (finite(latencyOverride) and latencyOverride or nativeAPI.getAveragePing())
  if not finite(latency) or latency < 0 then
    latency = 0
  end
  factor = finite(factor) and math.max(0, factor) or 1
  local base = range
  local pingFactor = finite(options.latencyFactor) and math.max(0, options.latencyFactor) or factor
  local full, windowRadius, pingRadius, effectiveWindow = projectParts(base, speed, window, factor, latency, nil, pingFactor)
  return {
    fullRadius = full,
    baseRadius = config.RANGE_BASE,
    windowRadius = windowRadius,
    latencyRadius = pingRadius,
    pureRadius = config.RANGE_BASE,
    noWindowParryRadius = range,
    resilienceBonus = range - config.RANGE_BASE,
    pingRadius = pingRadius,
    deflectWindow = window,
    effectiveWindow = effectiveWindow,
    leadTime = window + latency,
    windowFactor = factor,
  }
end

-- parry
function Geometry.getProjectedDeflectRadius(geometry, closingSpeed)
  if type(geometry) ~= "table" or not finite(geometry.noWindowParryRadius) or not finite(geometry.effectiveWindow) or not finite(closingSpeed) then
    return nil
  end
  return geometry.noWindowParryRadius + math.max(0, closingSpeed) * geometry.effectiveWindow
end

-- radius
function Geometry.resolve(speed, options)
  options = type(options) == "table" and options or EMPTY_OPTIONS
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
function Geometry.getGuaranteedRadius(value, speed, ping)
  return value.noWindowParryRadius + math.max(0, speed) * math.max(0, ping)
end

-- helpers
function Geometry.windowForSpeed(speed, low, high, slow, fast)
  if type(speed) ~= "number" or speed ~= speed or high <= low then
    return nil
  end
  return slow + (fast - slow) * math.clamp((speed - low) / (high - low), 0, 1)
end
function Geometry.getProjectedTriggerRadius(value, closingSpeed)
  return Geometry.getProjectedDeflectRadius(value, closingSpeed) + (value.triggerPadding or 0)
end
function Geometry.addLatencyRadius(range, speed, latency)
  return range + math.max(0, speed) * math.max(0, latency)
end
function Geometry.withSpeedWindowBonus(value, speed, low, high, factor)
  local result = table.clone(value)
  if finite(low) and finite(high) and high > low then
    local bonus = config.WINDOW_SPREAD * 0.20 * math.clamp((speed - low) / (high - low), 0, 1)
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

-- module
return Geometry
