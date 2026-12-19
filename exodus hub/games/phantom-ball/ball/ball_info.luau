-- [[ ball_info ]]
--!optimize 2
--!native

-- state
local BallInfo = {}
local native, world, constants, helpers, checkedAt
local current = {}
local abs, min, max, clamp, floor, sqrt = math.abs, math.min, math.max, math.clamp, math.floor, math.sqrt
local INF, ZERO = math.huge, Vector3.zero

-- config
local config = {
  step = 1 / 128,
}

-- loading
local function finite(n)
  return type(n) == "number" and n == n and abs(n) < INF
end
local function vector(v)
  return typeof(v) == "Vector3" and finite(v.X) and finite(v.Y) and finite(v.Z)
end
local function getHelpers()
  if helpers then
    return helpers
  end
  local now = os.clock()
  if now < checkedAt then
    return nil
  end
  checkedAt = now + 0.25
  local vectors = native.load("Core", "Vector3Utils", "Vector3Utils")
  local feel = native.load("BallReplicator", "BallSpeedFeel")
  local bounds = native.load("BallReplicator", "BallBounds")
  local bounce = native.load("BallReplicator", "BallBounce")
  local gameBall = native.getDefenseSource()
  if not vectors or not feel or not bounds or not bounce or not gameBall or type(gameBall.GetKillDistance) ~= "function" then
    return nil
  end
  if
    type(vectors.SteerDirection) ~= "function"
    or type(vectors.LimitDescent) ~= "function"
    or type(feel.Multiplier) ~= "function"
    or type(bounds.Clamp) ~= "function"
    or type(bounce.Move) ~= "function"
    or type(bounce.CurveTime) ~= "function"
  then
    return nil
  end
  local kill = gameBall:GetKillDistance()
  helpers = {
    kill = kill,
    kill2 = kill * kill,
    feel = feel.Multiplier,
    bounds = bounds.Clamp,
    bounce = bounce.Move,
    curve = bounce.CurveTime,
    steer = function(...)
      return vectors:SteerDirection(...)
    end,
    descent = function(...)
      return vectors:LimitDescent(...)
    end,
  }
  return helpers
end

-- simulation
local function contact(a, b, radiusSq)
  local c = a:Dot(a) - radiusSq
  if c <= 0 then
    return 0
  end
  local delta = b - a
  local aa, ab = delta:Dot(delta), a:Dot(delta)
  if aa < 1e-12 or ab >= 0 then
    return
  end
  local discriminant = ab * ab - aa * c
  if discriminant < 0 then
    return
  end
  local t = (-ab - sqrt(discriminant)) / aa
  if t >= 0 and t <= 1 then
    return t
  end
end
local function copyMotion(to, from)
  to.p, to.d, to.speed, to.accel, to.cap = from.p, from.d, from.speed, from.accel, from.cap
  to.curve, to.curveMax, to.axis, to.flight = from.curve, from.curveMax, from.axis, from.flight
  to.bounces, to.grace, to.oldGrace, to.possessed, to.feel = from.bounces, from.grace, from.oldGrace, from.possessed, from.feel
end
local function step(q, dt, goal, h)
  local old = q.p
  local offset = goal - old
  local distance = offset.Magnitude
  local toward, free = distance > 0.01 and offset / distance or q.d, q.possessed and not q.grace
  local feelDistance = distance
  if free then
    feelDistance = nil
  end
  local travel = q.speed * h.feel(feelDistance, h.kill, q.flight, q.speed, q.feel) * dt
  local p
  if free then
    p = old + q.d * travel
  elseif q.grace then
    p = q.oldGrace and old:Lerp(goal, min(dt * 6, 1)) or (distance <= travel and goal or old + toward * travel)
  else
    local direction, axis = h.steer(q.d, toward, q.curveMax > 0 and clamp(q.curve / q.curveMax, 0, 1) or 1, q.axis)
    q.axis, direction = axis, h.descent(direction, toward)
    if q.bounces > 0 then
      local bounced
      p, bounced = h.bounce(old, direction, travel, goal, h.kill)
      if bounced then
        q.bounces, q.d, q.axis, q.curve = q.bounces - 1, bounced, nil, 0
        q.curveMax = h.curve(p, goal, q.speed)
      end
    else
      p = old + direction * travel
    end
  end
  if p.Y < 0 then
    p = Vector3.new(p.X, 0, p.Z)
  end
  p = h.bounds(p, goal)
  if not q.grace then
    local delta = p - old
    local norm = delta:Dot(delta)
    local nearest = norm > 1e-12 and old + delta * clamp((goal - old):Dot(delta) / norm, 0, 1) or old
    local separation = nearest - goal
    if separation:Dot(separation) <= h.kill2 then
      p = nearest
    end
  end
  q.p, q.speed, q.curve, q.flight = p, clamp(q.speed + q.accel * dt, 0, q.cap), min(q.curve + dt, q.curveMax), q.flight + dt
  return old, p
end

-- prediction
local function predict(f, age, own, velocity, radius, horizon, h, secondaryRadius)
  local s = f.sample
  age, horizon = clamp(age, 0, 1), clamp(horizon, 0, 1)
  local radiusSq = radius * radius
  if s.training then
    local p = s.position + s.velocity * age - own
    local hit = contact(p, p + (s.velocity - velocity) * horizon, radiusSq)
    local second = secondaryRadius and contact(p, p + (s.velocity - velocity) * horizon, secondaryRadius * secondaryRadius)
    return hit and hit * horizon, s.position + s.velocity * age, s.velocity, second and second * horizon
  end
  local cache = f.cache
  if not cache then
    cache = { first = { state = {} }, second = { state = {} }, work = {} }
    f.cache = cache
  end
  local q, count, index = cache.work, floor(age / config.step), 0
  local entry = cache.first
  if entry.sample ~= s or entry.root ~= own or entry.helpers ~= h then
    entry = cache.second
    cache.first, cache.second = entry, cache.first
  end
  local reusable = entry.sample == s and entry.root == own and entry.helpers == h and entry.count <= count
  if reusable then
    copyMotion(q, entry.state)
    index = entry.count
  else
    q.p, q.d, q.speed, q.accel, q.cap =
      s.position, s.direction.Magnitude > 0.01 and s.direction.Unit or Vector3.new(0, 0, 1), s.speed, s.accel, max(s.maxSpeed, s.speed)
    q.curve, q.curveMax, q.axis, q.flight = s.curveTime, s.curveTimeMax, s.curveAxis, s.flightTime or INF
    q.bounces, q.grace, q.oldGrace, q.possessed, q.feel = s.grace and 0 or s.bouncesLeft or 0, s.grace, s.oldGrace, s.possessed, not s.noSpeedFeel
  end
  while index < count do
    step(q, config.step, own, h)
    index = index + 1
  end
  if not reusable or entry.count ~= count then
    copyMotion(entry.state, q)
    entry.sample, entry.root, entry.helpers, entry.count = s, own, h, count
  end
  local remainder = age - count * config.step
  if remainder > 0.0001 then
    step(q, remainder, own, h)
  end
  local delta = q.p - own
  local distanceSq = delta:Dot(delta)
  local primary = distanceSq <= radiusSq and 0 or nil
  local secondarySq = secondaryRadius and secondaryRadius * secondaryRadius
  local secondary = secondarySq and distanceSq <= secondarySq and 0 or nil
  if primary and (not secondarySq or secondary) then
    return primary, q.p, q.d * q.speed, secondary
  end
  local t, startRoot = 0, own
  while t < horizon - 0.000001 do
    local dt = min(config.step, horizon - t)
    local endRoot = own + velocity * min(t + dt, 0.12)
    local a, b = step(q, dt, endRoot, h)
    local from, to = a - startRoot, b - endRoot
    if not primary then
      local hit = contact(from, to, radiusSq)
      if hit then
        primary = t + dt * hit
      end
    end
    if secondarySq and not secondary then
      local hit = contact(from, to, secondarySq)
      if hit then
        secondary = t + dt * hit
      end
    end
    if primary and (not secondarySq or secondary) then
      return primary, q.p, q.d * q.speed, secondary
    end
    t, startRoot = t + dt, endRoot
  end
  return primary, q.p, q.d * q.speed, secondary
end
local function prepare(value)
  local s = value and value.motion
  if type(s) ~= "table" or not vector(s.position) or not finite(s.serverTime) or not finite(s.speed) then
    return nil
  end
  local age = world:GetServerTimeNow() - s.serverTime
  if age < -constants.ball.FUTURE_TOLERANCE or age > constants.ball.PACKET_AGE then
    return nil
  end
  if not s.training and (not vector(s.direction) or not finite(s.accel) or not finite(s.maxSpeed) or not finite(s.curveTime) or not finite(s.curveTimeMax)) then
    return nil
  end
  if s.training and not vector(s.velocity) then
    return nil
  end
  if
    not current.sample
    or current.sample.seq ~= s.seq
    or current.sample.serverTime ~= s.serverTime
    or current.sample.training ~= s.training
    or current.area ~= value.trainingArea
    or current.ball ~= value.ball
  then
    current.sample, current.area, current.ball = s, value.trainingArea, value.ball
  end
  return current, math.max(0, age)
end

-- impact
function BallInfo.getTimeToImpact(value, own, velocity, radius, horizon)
  if not vector(own) or not vector(velocity) or not finite(radius) or radius <= 0 or not finite(horizon) then
    return nil
  end
  local f, age = prepare(value)
  if not f then
    return nil
  end
  local h = f.sample.training and true or getHelpers()
  if not h then
    return nil
  end
  return predict(f, age, own, velocity, radius, horizon, h)
end
function BallInfo.getImpactTimes(value, own, velocity, radius, secondaryRadius, horizon)
  if
    not vector(own)
    or not vector(velocity)
    or not finite(radius)
    or radius <= 0
    or not finite(secondaryRadius)
    or secondaryRadius <= 0
    or not finite(horizon)
  then
    return nil
  end
  local f, age = prepare(value)
  if not f then
    return nil
  end
  local h = f.sample.training and true or getHelpers()
  if not h then
    return nil
  end
  local first, _, _, second = predict(f, age, own, velocity, radius, horizon, h, secondaryRadius)
  return first, second
end
function BallInfo.project(value, own)
  if not vector(own) then
    return nil
  end
  local f, age = prepare(value)
  if not f then
    return nil
  end
  local h = f.sample.training and true or getHelpers()
  if not h then
    return nil
  end
  local _, position, velocity = predict(f, age, own, ZERO, 0, 0, h)
  if not f.sample.training and vector(position) then
    local _, nextPosition = step(f.cache.work, config.step, own, h)
    velocity = (nextPosition - position) / config.step
  end
  return position, velocity
end

-- trajectory
local function validBallSpeed(value)
  return finite(value) and value >= 0 and value <= 1000
end
function BallInfo.getTrajectory(position, velocity, rootPosition, nominalSpeed, geometry, rangeOverride, rootVelocity)
  local delta = rootPosition - position
  local distance = delta.Magnitude
  local ballVelocity = velocity
  if finite(nominalSpeed) and nominalSpeed > 0 and ballVelocity.Magnitude > nominalSpeed * 1.1 then
    ballVelocity = ballVelocity.Unit * nominalSpeed * 1.1
  end
  if typeof(rootVelocity) ~= "Vector3" or not finite(rootVelocity.X) or not finite(rootVelocity.Y) or not finite(rootVelocity.Z) then
    rootVelocity = Vector3.zero
  end
  local relative = ballVelocity - rootVelocity
  local closing = distance > 0 and relative:Dot(delta) / distance or 0
  if not finite(closing) then
    closing = 0
  end
  local padding = finite(geometry.triggerPadding) and math.max(0, geometry.triggerPadding) or 0
  local range = rangeOverride or (geometry.noWindowParryRadius + padding)
  local threshold = range + math.max(0, closing) * geometry.effectiveWindow
  local entry = math.huge
  local c = delta:Dot(delta) - range * range
  if c <= 0 then
    entry = 0
  else
    local a = relative:Dot(relative)
    local b = delta:Dot(relative)
    if a > 0.000001 and b > 0 then
      local discriminant = b * b - a * c
      if discriminant >= 0 then
        entry = c / (b + math.sqrt(discriminant))
      end
    end
  end
  return distance, closing, threshold, entry
end

-- danger
function BallInfo.getDanger(position, velocity, targetPosition, speed, range, responseTime, targetVelocity)
  if not vector(position) or not vector(velocity) or not vector(targetPosition) or not validBallSpeed(speed) then
    return nil
  end
  if not finite(range) or range <= 0 or not finite(responseTime) or responseTime < 0 then
    return nil
  end
  local g = { noWindowParryRadius = range, effectiveWindow = responseTime }
  local distance, closing, _, entry = BallInfo.getTrajectory(position, velocity, targetPosition, speed, g, range, targetVelocity)
  local ballVelocity = velocity
  if speed > 0 and ballVelocity.Magnitude > speed * 1.1 then
    ballVelocity = ballVelocity.Unit * speed * 1.1
  end
  local relative = ballVelocity - (vector(targetVelocity) and targetVelocity or Vector3.zero)
  local delta = targetPosition - position
  local squaredSpeed = relative:Dot(relative)
  local closestAt = squaredSpeed > 0.000001 and math.max(0, delta:Dot(relative) / squaredSpeed) or 0
  local closestDistance = (delta - relative * closestAt).Magnitude
  local alignment = distance > 0 and squaredSpeed > 0.000001 and math.clamp(closing / math.sqrt(squaredSpeed), -1, 1) or 0
  local score = entry == 0 and 100 or (finite(entry) and responseTime > 0 and 100 * math.clamp(1 - entry / (2 * responseTime), 0, 1) or 0)
  return {
    score = score,
    ready = entry == 0 or (closing > 0 and entry <= responseTime),
    distance = distance,
    closingSpeed = closing,
    entryTime = entry,
    responseTime = responseTime,
    alignment = alignment,
    closestDistance = closestDistance,
    closestAt = closestAt,
    range = range,
  }
end

-- travel
function BallInfo.getTravelTime(position, velocity, rootPosition, rootVelocity, acceleration)
  local delta = rootPosition - position
  local distance = delta.Magnitude
  local remaining = math.max(0, distance - BallInfo.getKillRadius())
  local closing = distance > 0 and (velocity - rootVelocity):Dot(delta) / distance or 0
  if remaining == 0 then
    return 0
  elseif finite(closing) and closing > 0 then
    local accel = finite(acceleration) and math.max(0, acceleration) or 0
    return accel > 0.0001 and 2 * remaining / (closing + math.sqrt(closing * closing + 2 * accel * remaining)) or remaining / closing
  end
  return nil
end
function BallInfo.getKillRadius(value)
  if type(value) == "table" then
    return finite(value.killRadius) and value.killRadius or constants.defense.KILL_RADIUS
  end
  local source = native.getDefenseSource()
  local radius = source and type(source.GetKillDistance) == "function" and source:GetKillDistance()
  return finite(radius) and radius or constants.defense.KILL_RADIUS
end

-- lifecycle
function BallInfo.teardown()
  native, world, constants, helpers, checkedAt = nil, nil, nil, nil, nil
  current = {}
end
function BallInfo.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  BallInfo.teardown()
  native, world, constants, checkedAt = deps.NativeAccess, deps.Utils.getWorkspace(), deps.GameRules.constants, 0
  return true
end

-- module
return BallInfo
