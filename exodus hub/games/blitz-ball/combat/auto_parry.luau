-- [[ auto_parry ]]
--!optimize 2

-- state
local AutoParry = {}

-- prediction
local function createPrediction(T, Flight, Rules, AbilityFlight, root, uid)
  -- validation
  local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
  end
  local function vec(x)
    return typeof(x) == "Vector3"
  end

  -- predicting
  local function predict(s, me, t, horizon)
    if not vec(s.p) or not vec(s.d) or not finite(s.s) or not vec(s.aim) then
      return false
    end
    if s.serveAt and t < s.serveAt then
      return false
    end
    local kind = s.ability and s.ability.Kind
    if kind then
      return false
    end
    local pos, direction, speed, sim = s.p, s.d, s.s, s.t
    local center = me.Position
    local isClash = (s.clash or 0) > 0
    local other = root(s.other)
    local otherAim = other and other.Position or s.otherAim
    local reach, contactRadius
    if isClash and vec(otherAim) then
      local separation = (center - otherAim).Magnitude
      reach = Rules.clashReach(separation)
      contactRadius = Rules.clashContactRadius(separation)
    end
    local contact = s.contact
    if finite(contact) then
      local predicted = contact <= t + horizon and t - contact <= T.LateWindow
      return predicted, predicted and contact or nil
    end
    if isClash and s.clashTrailing == uid then
      return false
    end
    local finish = t + horizon
    if finish <= s.t then
      return false
    end
    local duration = math.max(0, finish - s.t)
    local maxTravel = (math.max(speed, 0) + (finite(s.backBoost) and math.abs(s.backBoost) or T.CurveBackBoost) + T.Acceleration * duration) * duration
    local maxReach = math.max(T.BodyRadius + T.BallRadius + (reach or T.DeflectReach), contactRadius or 0)
    if (pos - center).Magnitude > maxReach + maxTravel + (me.AssemblyLinearVelocity.Magnitude * duration) then
      return false
    end
    local previousAim = s.aim
    local bend = vec(s.bend) and s.bend or Vector3.zero
    local release = s.abilityRelease or 0
    local fastCatchUsed, tornadoApproach = s.fastCatchUsed, s.tornadoApproach
    local launched = s.launched or s.t
    while sim < finish do
      local dt = math.min(T.Step, finish - sim)
      if dt <= 0 then
        break
      end
      local when = sim + dt
      local aim = center
      local age = when - launched
      local steer = Rules.steerPoint(aim, bend, age, (aim - pos).Magnitude)
      local turn, boost = Rules.launchMotion(age, s.cameraLaunch, s.backBoost)
      local newPos, newDir, newSpeed = Flight.step(pos, direction, speed, steer, dt, s.speedLimit, aim, turn, boost)
      if contactRadius then
        newPos = Flight.clashTravel(pos, newPos, aim, contactRadius, age, dt)
      end
      local entry
      if tornadoApproach or (not fastCatchUsed and not isClash and newSpeed >= T.FastReturnDeflectSpeed) then
        entry = AbilityFlight.deflectEntry(pos, newPos, previousAim, aim)
        if entry then
          newPos = entry
          release = math.max(release, when + (tornadoApproach and T.TornadoDeflectGrace or T.FastReturnDeflectGrace))
          tornadoApproach, fastCatchUsed = false, true
        end
      end
      if not entry and when < release then
        newPos = AbilityFlight.limitApproach(pos, newPos, aim, T.BodyRadius + T.BallRadius, release - sim, dt)
      end
      local f
      if when >= release then
        f = Flight.legContactFraction(pos, newPos, previousAim, aim, contactRadius, age, dt)
      end
      if f ~= nil then
        local hitAt = sim + f * dt
        if hitAt >= t - T.LateWindow and hitAt <= t + horizon then
          return true, hitAt
        end
      end
      pos, direction, speed, sim, previousAim = newPos, newDir, newSpeed, when, aim
      if when >= t and when <= finish and Flight.canDeflect(pos, direction, speed, aim, when, nil, reach) then
        return true, when
      end
    end
    return false
  end
  return predict
end

-- create
function AutoParry.create(player, uid, T, Flight, Rules, AbilityFlight, root, input)
  local predict = createPrediction(T, Flight, Rules, AbilityFlight, root, uid)
  local attempted, armUntil, nextReady = nil, 0, 0
  local closingSpeed, pingLead, nextPingSample = 0, 0, 0

  -- timing
  local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
  end
  local function legKey(s)
    return tostring(s.r) .. ":" .. tostring(s.l) .. ":" .. tostring(s.recovery)
  end
  local function earlyLead(t)
    local window = finite(T.DeflectDuration) and math.max(0, T.DeflectDuration) or 0
    if window <= 0 then
      return 0
    end
    local frame = finite(T.Step) and math.max(T.Step, 1 / 240) or 1 / 60
    local inputGap = finite(T.InputMinGap) and math.max(0, T.InputMinGap) or 0
    local ceiling = math.max(0, window - math.max(frame * 2, inputGap))
    local approach = math.clamp(closingSpeed / 500, 0, 1)
    local base = math.min(window * (0.50 + 0.18 * approach), ceiling)
    if t >= nextPingSample then
      nextPingSample = t + 0.2
      local ok, roundTrip = pcall(function()
        return player:GetNetworkPing()
      end)
      pingLead = ok and finite(roundTrip) and math.clamp(roundTrip * 0.5, 0, tonumber(T.MaxRewind) or 0.15) or 0
    end
    return math.min(ceiling, base + pingLead + math.min(tonumber(T.SnapshotPeriod) or 0, frame * 4) * 0.5)
  end

  -- tracking
  local controller = {}
  function controller.reset()
    attempted, armUntil, nextReady = nil, 0, 0
    closingSpeed, pingLead, nextPingSample = 0, 0, 0
  end
  function controller.onSnapshot(old, s)
    if old and old.r == s.r and old.l == s.l and typeof(old.p) == "Vector3" and typeof(s.p) == "Vector3" and finite(s.t) and finite(old.t) and s.t > old.t then
      local character = player.Character
      local me = character and character:FindFirstChild("HumanoidRootPart")
      if me then
        local center = me.Position
        local sample = ((old.p - center).Magnitude - (s.p - center).Magnitude) / (s.t - old.t)
        if finite(sample) then
          closingSpeed = math.max(0, sample, closingSpeed * 0.6)
        end
      end
    end
    if old and s.r ~= old.r then
      attempted, armUntil, nextReady, closingSpeed = nil, 0, 0, 0
      input.resetPress()
    elseif old and (s.l ~= old.l or s.recovery ~= old.recovery or s.target ~= old.target) then
      attempted, armUntil, closingSpeed = nil, 0, 0
      nextReady = finite(s.targetReady) and s.targetReady or 0
    end
    if not s.active then
      attempted, armUntil, nextReady, closingSpeed = nil, 0, 0, 0
    end
  end
  function controller.onResult(reason, result, readyAt, snapshot)
    if finite(readyAt) then
      nextReady = math.max(nextReady, readyAt)
    end
    if reason == "Too early" or reason == "Window missed" or reason == "Too late" or reason == "Cooldown" then
      if not attempted or attempted == legKey(result) then
        attempted, armUntil = nil, 0
      end
    elseif reason == "Returned" then
      if attempted and attempted ~= legKey(snapshot) then
        attempted, armUntil = nil, 0
      end
    end
  end

  -- firing
  function controller.step(t, s, me, clash, press, enabled)
    if not enabled or s.target ~= uid or s.clashTrailing == uid or not finite(s.s) then
      return
    end
    local key = legKey(s)
    if attempted == key and t < armUntil then
      return
    end
    local parryGap = clash and (T.ClashTapGap + 0.0001) or T.InputMinGap
    if t - input.lastPress() < parryGap then
      return
    end
    local cooldown = clash and 0 or (player:GetAttribute("BlockCooldownEndsAt") or 0)
    local ready = math.max(nextReady, s.targetReady or 0, cooldown, player:GetAttribute("BlockMissCooldownEndsAt") or 0)
    if t + (clash and T.ClashInputBuffer or T.DeflectInputBuffer) < ready then
      return
    end
    if not clash and (t < (player:GetAttribute("BlitzReturnUntil") or 0) or t < (player:GetAttribute("BlitzDrumArmedUntil") or 0)) then
      return
    end
    if typeof(s.p) == "Vector3" and typeof(s.d) == "Vector3" then
      local toward = me.Position - s.p
      if toward.Magnitude > 0.01 then
        local radial = s.d:Dot(toward.Unit) * s.s
        if finite(radial) then
          closingSpeed = math.max(0, radial, closingSpeed)
        end
      end
    end
    local horizon = earlyLead(t)
    local predicted, eligibleAt = predict(s, me, t, horizon)
    local tti = finite(eligibleAt) and eligibleAt - t or nil
    local lateWindow = finite(T.LateWindow) and T.LateWindow or 0
    if predicted and finite(tti) and tti >= -lateWindow and tti <= horizon + 1e-4 and press(t, parryGap, "AP") then
      attempted, armUntil = key, math.max(t, ready) + T.DeflectDuration
    end
  end
  return controller
end

-- module
return AutoParry
