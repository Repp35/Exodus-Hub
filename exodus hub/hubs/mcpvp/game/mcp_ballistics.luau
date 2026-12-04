-- [[ mcpballistics ]]
--!native
--!optimize 2
local Ballistics = {}
local units, scene
local STEP = 0.05
local AXES = { "X", "Y", "Z" }
function Ballistics.setup(deps)
  units, scene = deps.Units, deps.World
  return true
end
-- Exact sums for move -> drag -> gravity, including the fractional final tick.
local function coefficients(time, drag)
  local n = math.floor(time / STEP)
  local fraction = time - n * STEP
  if math.abs(1 - drag) < 1e-7 then
    return n * STEP + fraction, STEP * STEP * n * (n - 1) / 2 + fraction * STEP * n
  end
  local power = drag ^ n
  local sum = (1 - power) / (1 - drag)
  return STEP * sum + fraction * power, STEP / (1 - drag) * (STEP * (n - sum) + fraction * (1 - power))
end
local function safeFloor(hit, destination, params)
  if scene.inWeb(hit.Position + units.offset(0, 1.25 + 3 / 64, 0)) then
    return false
  end
  if hit.Normal.Y < 0.65 or hit.Material == Enum.Material.Water or (units.toBlocks(hit.Position) - destination).Magnitude > 15 / 32 then
    return false
  end
  local block = hit.Instance:GetAttribute("BlockKey")
  if block == "lava" or block == "water" then
    return false
  end
  local feet = units.toBlocks(hit.Position) + Vector3.new(0, 3 / 64, 0)
  for _, offset in ipairs({ Vector3.zero, Vector3.new(13 / 64, 0, 0), Vector3.new(-13 / 64, 0, 0), Vector3.new(0, 0, 13 / 64), Vector3.new(0, 0, -13 / 64) }) do
    if workspace:Raycast(units.toWorld(feet + offset), units.offset(0, 2, 0), params) then
      return false
    end
    local floor = workspace:Raycast(units.toWorld(feet + offset), units.offset(0, -0.25, 0), params)
    if not floor or floor.Normal.Y < 0.65 or floor.Material == Enum.Material.Water then
      return false
    end
    local key = floor.Instance:GetAttribute("BlockKey")
    if key == "lava" or key == "water" then
      return false
    end
  end
  return true
end
local function clear(origin, velocity, gravity, drag, duration, destination, params, exitFrom)
  local position = origin
  for tick = 1, math.ceil((duration + STEP) / STEP) do
    local offset = velocity * STEP
    local hit = workspace:Raycast(units.toWorld(position), units.toWorld(offset), params)
    local web = scene.webHit(units.toWorld(position), units.toWorld(offset), exitFrom)
    if web and (not hit or web <= hit.Distance) then
      return false
    end
    if hit then
      if not safeFloor(hit, destination, params) then
        return false
      end
      local at = (tick - 1) * STEP + STEP * hit.Distance / math.max(0.001, units.toWorld(offset.Magnitude))
      return true, units.toBlocks(hit.Position), at
    end
    position += offset
    velocity = velocity * drag - Vector3.new(0, gravity * STEP, 0)
  end
  return false
end
-- Positions are blocks; speed is blocks/s and gravity is blocks/s^2.
function Ballistics.solve(origin, destination, speed, gravity, params, maxFlight, drag, inherited, exitFrom)
  drag, maxFlight = drag or 0.99, maxFlight or 6
  if speed <= 0 or gravity <= 0 or drag <= 0 or drag > 1 or maxFlight <= STEP then
    return nil
  end
  inherited = inherited or Vector3.zero
  local delta = destination - origin
  local function required(time)
    local travel, drop = coefficients(time, drag)
    local velocity = (delta + Vector3.new(0, gravity * drop, 0)) / travel - inherited
    return velocity:Dot(velocity) - speed * speed, velocity
  end
  local low, lowError = 0.001, required(0.001)
  for tick = 1, math.ceil(maxFlight / STEP) do
    local high = math.min(tick * STEP, maxFlight)
    local highError = required(high)
    if lowError * highError <= 0 then
      local left, right, error = low, high, lowError
      for _ = 1, 20 do
        local mid = (left + right) * 0.5
        local value = required(mid)
        if error * value <= 0 then
          right = mid
        else
          left, error = mid, value
        end
      end
      local duration = (left + right) * 0.5
      local _, velocity = required(duration)
      local direction = velocity.Unit
      local valid, landing, impactTime = clear(origin, direction * speed + inherited, gravity, drag, duration, destination, params, exitFrom)
      if valid and impactTime <= maxFlight then
        -- Existing callers can keep using the first two returns. The third
        -- contains the actual collision point, not just the requested destination.
        return direction, impactTime, landing
      end
    end
    low, lowError = high, highError
  end
  return nil
end
-- Validate the actual submitted arc, including manual throws and late map changes.
function Ballistics.trace(origin, direction, speed, gravity, drag, inherited, params, maxFlight, exitFrom)
  local position, velocity = origin, direction * speed + (inherited or Vector3.zero)
  for tick = 1, math.ceil(maxFlight / STEP) do
    local offset = velocity * STEP
    local hit = workspace:Raycast(units.toWorld(position), units.toWorld(offset), params)
    local web = scene.webHit(units.toWorld(position), units.toWorld(offset), exitFrom)
    if web and (not hit or web <= hit.Distance) then
      return nil
    end
    if hit then
      local landing = units.toBlocks(hit.Position)
      if scene.inWeb(hit.Position + units.offset(0, 1.25 + 3 / 64, 0)) then
        return nil
      end
      return {
        direction = direction,
        origin = origin,
        landing = landing,
        duration = (tick - 1) * STEP + STEP * hit.Distance / math.max(0.001, units.toWorld(offset.Magnitude)),
        floor = safeFloor(hit, landing, params),
      }
    end
    position += offset
    velocity = velocity * drag - Vector3.new(0, gravity * STEP, 0)
  end
  return { direction = direction, origin = origin, duration = maxFlight }
end
local function boxFraction(origin, delta, low, high)
  local near, far = 0, 1
  for _, axis in ipairs(AXES) do
    if math.abs(delta[axis]) < 1e-8 then
      if origin[axis] < low[axis] or origin[axis] > high[axis] then
        return nil
      end
    else
      local first, last = (low[axis] - origin[axis]) / delta[axis], (high[axis] - origin[axis]) / delta[axis]
      if first > last then
        first, last = last, first
      end
      near, far = math.max(near, first), math.min(far, last)
      if near > far then
        return nil
      end
    end
  end
  return near
end
local function actorHit(position, offset, actor, time, step, margin)
  local before, after = actor.predict(time), actor.predict(time + step)
  local crouch = actor.crouch and 0.3 or 0
  margin = margin or 0
  return boxFraction(
    position - before,
    offset - (after - before),
    Vector3.new(-0.3 + margin, -1.25 + margin, -0.3 + margin),
    Vector3.new(0.3 - margin, 0.71875 - crouch - margin, 0.3 - margin)
  )
end
local function hitsPlayer(origin, velocity, gravity, drag, duration, target, others, params, ownPosition, policy)
  if policy and policy.groundAim and velocity.Y >= 0 then
    return nil
  end
  local position, time, contact = origin, 0, nil
  for _ = 1, math.ceil((duration + 0.5) / STEP) do
    local offset = velocity * STEP
    local hit = workspace:Raycast(units.toWorld(position), units.toWorld(offset), params)
    local web = scene.webHit(units.toWorld(position), units.toWorld(offset))
    if web and (not hit or web <= hit.Distance) then
      return nil
    end
    local fraction = actorHit(position, offset, target, time, STEP, 0.06)
    local solid = hit and hit.Distance / units.toWorld(offset.Magnitude) or math.huge
    for _, other in ipairs(others) do
      local earlier = actorHit(position, offset, other, time, STEP)
      if earlier and earlier < solid then
        return nil
      end
    end
    if not contact and fraction and fraction < solid then
      contact = time + STEP * fraction
    end
    if hit then
      if not contact and not (policy and (policy.groundAim or policy.floorAim or policy.wallBackstop)) then
        return nil
      end
      local impact, impactTime = units.toBlocks(hit.Position), time + STEP * solid
      local expected = target.predict(impactTime)
      local gap = impact - expected
      local radius = policy and policy.groundAim and 0.65 or policy and policy.landingRadius or 1.25
      local height = -(gap.Y + 1.25)
      local validHeight = math.abs(height) <= 0.5
      if policy and policy.groundAim then
        validHeight = height >= -0.1 and height <= 2
      end
      local landing = impact
      local safe = safeFloor(hit, impact, params)
      if not safe and policy and policy.wallBackstop and math.abs(hit.Normal.Y) < 0.65 then
        -- A wall is a backstop only if there is room and supported ground on our side.
        local beside = impact + hit.Normal * 0.35 + Vector3.new(0, 0.1, 0)
        local floor = workspace:Raycast(units.toWorld(beside), units.offset(0, -2.5, 0), params)
        if floor then
          landing = units.toBlocks(floor.Position)
          safe = safeFloor(floor, landing, params)
          validHeight = math.abs(gap.Y) <= 1.5 and (landing - expected).Magnitude <= 3
        end
      end
      -- The dump's projectile visuals ignore characters. Also prove that continuing
      -- past the body cannot send the pearl to a distant terrain impact.
      if (gap * Vector3.new(1, 0, 1)).Magnitude > radius or not validHeight or (impact - ownPosition).Magnitude < 3 or not safe then
        return nil
      end
      return contact or impactTime, landing, impactTime
    end
    position += offset
    velocity = velocity * drag - Vector3.new(0, gravity * STEP, 0)
    time += STEP
  end
  return nil
end
-- Automatic use validates only the straight direction, never solves an intercept.
function Ballistics.direct(origin, position, speed, gravity, drag, inherited, params, ownPosition, actor)
  local delta = position - Vector3.new(0, 1.25, 0) - origin
  if delta.Magnitude < 0.01 then
    return nil
  end
  local direction, duration = delta.Unit, delta.Magnitude / speed
  if direction.Y > 0 or (direction * speed + inherited).Unit.Y > 0 then
    return nil
  end
  actor = actor or { predict = function() return position end }
  local policy = { floorAim = true, landingRadius = 1.25 }
  local function verify(actual)
    local contact, point, at = hitsPlayer(origin, actual * speed + inherited, gravity, drag, duration, actor, {}, params, ownPosition, policy)
    return contact and { landing = point, duration = at } or nil
  end
  local result = verify(direction)
  return result and { direction = direction, origin = origin, landing = result.landing, duration = result.duration, verify = verify } or nil
end
-- Prove body contact and then simulate the same shot with the target absent.
-- A miss must land where the opponent remains inside the weapon's damage reach.
function Ballistics.opponent(origin, aimPoint, target, others, speed, gravity, drag, inherited, params, maxMissDistance, maxFlight, canReach, maxContactTime)
  local delta = aimPoint - origin
  if delta.Magnitude < 0.01 or maxMissDistance <= 0 then
    return nil
  end
  inherited = inherited or Vector3.zero
  local direction = delta.Unit
  local velocity, position, time, contact = direction * speed + inherited, origin, 0, nil
  for _ = 1, math.ceil(maxFlight / STEP) do
    local offset = velocity * STEP
    local hit = workspace:Raycast(units.toWorld(position), units.toWorld(offset), params)
    local web = scene.webHit(units.toWorld(position), units.toWorld(offset))
    if web and (not hit or web <= hit.Distance) then
      return nil
    end
    local solid = hit and hit.Distance / math.max(1e-8, units.toWorld(offset.Magnitude)) or math.huge
    local fraction = actorHit(position, offset, target, time, STEP, 0.06)
    for _, other in ipairs(others) do
      local earlier = actorHit(position, offset, other, time, STEP)
      if earlier and earlier < solid and (not fraction or earlier < fraction) then
        return nil
      end
    end
    if not contact and fraction and fraction < solid then
      contact = time + STEP * fraction
    end
    if hit then
      local impact = units.toBlocks(hit.Position)
      local at = time + STEP * solid
      local expected = target.predict(at)
      local gap = impact - expected
      if
        not contact
        or (gap * Vector3.new(1, 0, 1)).Magnitude > maxMissDistance + 0.3
        or not safeFloor(hit, impact, params)
        or not canReach(impact, expected)
      then
        return nil
      end
      return { direction = direction, duration = at, contact = contact, landing = impact, origin = origin }
    end
    position += offset
    velocity = velocity * drag - Vector3.new(0, gravity * STEP, 0)
    time += STEP
    if not contact and time > (maxContactTime or maxFlight) then
      return nil
    end
    if contact and ((position - target.predict(time)) * Vector3.new(1, 0, 1)).Magnitude > maxMissDistance + 0.3 then
      return nil
    end
  end
  return nil
end
-- Close pursuit targets the floor below predicted feet; distant pursuit intercepts the body.
function Ballistics.intercept(origin, target, others, speed, gravity, drag, inherited, params, maxFlight, ownPosition, near, canAim, policy)
  local aimOffset = policy and policy.wallBackstop and Vector3.new(0, 0.1, 0) or Vector3.new(0, -1.05, 0)
  local outsideView = false
  local function required(time)
    local travel, drop = coefficients(time, drag)
    local destination = target.predict(time) + aimOffset
    if policy and (policy.groundAim or policy.floorAim) then
      local feet = target.predict(time) - Vector3.new(0, 1.25, 0)
      local floor = workspace:Raycast(units.toWorld(feet + Vector3.new(0, 1 / 32, 0)), units.offset(0, -2 - 1 / 32, 0), params)
      if not floor then
        return math.huge, Vector3.zero
      end
      destination = units.toBlocks(floor.Position) - Vector3.new(0, 1 / 64, 0)
    end
    local velocity = (destination - origin + Vector3.new(0, gravity * drop, 0)) / travel - inherited
    return velocity:Dot(velocity) - speed * speed, velocity
  end
  local low, previous = 0.001, required(0.001)
  for tick = 1, math.ceil(maxFlight / STEP) do
    local high = tick * STEP
    local error = required(high)
    if previous * error <= 0 then
      local left, right, sign = low, high, previous
      for _ = 1, 18 do
        local mid = (left + right) / 2
        local value = required(mid)
        if sign * value <= 0 then
          right = mid
        else
          left, sign = mid, value
        end
      end
      local duration = (left + right) / 2
      local _, velocity = required(duration)
      local direction = velocity.Unit
      local launchVelocity = direction * speed + inherited
      local highShot = policy and (direction.Y > policy.lowPitch or launchVelocity.Unit.Y > policy.lowPitch)
      -- Enforce the distance cap on both the requested direction and inherited launch velocity.
      if
        policy and policy.maxPitch and (direction.Y > policy.maxPitch or launchVelocity.Unit.Y > policy.maxPitch)
        or policy and policy.groundAim and direction.Y >= 0
        or highShot and not policy.allowHigh
      then
        low, previous = high, error
        continue
      end
      local contact, impact, impactTime = hitsPlayer(origin, launchVelocity, gravity, drag, duration, target, others, params, ownPosition, policy)
      if contact then
        if not canAim or canAim(direction) then
          return {
            direction = direction,
            duration = impactTime,
            landing = impact,
            origin = origin,
            high = highShot == true,
            verify = function(actualDirection)
              if policy and policy.maxPitch and actualDirection.Y > policy.maxPitch or policy and policy.groundAim and actualDirection.Y >= 0 then
                return nil
              end
              local body, point, at =
                hitsPlayer(origin, actualDirection * speed + inherited, gravity, drag, duration, target, others, params, ownPosition, policy)
              return body and { landing = point, duration = at } or nil
            end,
          }
        end
        outsideView = true
      end
    end
    low, previous = high, error
  end
  return nil, outsideView and "view" or nil
end
Ballistics.__contract = {
  provides = { "setup", "solve", "intercept", "direct", "opponent", "trace" },
  requires = { Units = "mcpunits", World = "mcpworld" },
  requiresMethods = { Units = { "toBlocks", "toWorld", "offset" }, World = { "inWeb", "webHit" } },
}
return Ballistics
