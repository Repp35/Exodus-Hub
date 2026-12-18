--!optimize 2
local BlitzPrediction = {}
function BlitzPrediction.setup() return true end
function BlitzPrediction.create(T, Flight, Rules, AbilityFlight, root, uid)
  local function finite(x) return type(x) == "number" and x == x and math.abs(x) < math.huge end
  local function vec(x) return typeof(x) == "Vector3" end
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
    end -- Native predictDeflect waits for scripted flight release.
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
    -- Do not treat an old snapshot as a current contact before simulating its age.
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
      -- RallyClient advances every received snapshot toward the current root, not extrapolated player motion.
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
      if when >= t and when >= release and when <= finish and Flight.canDeflect(pos, direction, speed, aim, when, nil, reach) then
        return true, when
      end
    end
    return false
  end
  return predict
end
BlitzPrediction.__contract = { provides = { "setup", "create" }, requires = {} }
return BlitzPrediction
