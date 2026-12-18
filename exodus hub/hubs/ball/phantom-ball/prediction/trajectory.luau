-- [[ relative motion and danger geometry ]]
--!optimize 2
--!native
local Trajectory = {}
function Trajectory.setup() return true end
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
local function vector(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end
local function validBallSpeed(value) return finite(value) and value >= 0 and value <= 1000 end
function Trajectory.getTrajectory(position, velocity, rootPosition, nominalSpeed, geometry, rangeOverride, rootVelocity)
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
function Trajectory.getDanger(position, velocity, targetPosition, speed, range, responseTime, targetVelocity)
  if not vector(position) or not vector(velocity) or not vector(targetPosition) or not validBallSpeed(speed) then
    return nil
  end
  if not finite(range) or range <= 0 or not finite(responseTime) or responseTime < 0 then
    return nil
  end
  local g = { noWindowParryRadius = range, effectiveWindow = responseTime }
  local distance, closing, _, entry = Trajectory.getTrajectory(position, velocity, targetPosition, speed, g, range, targetVelocity)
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
Trajectory.__contract = { provides = { "setup", "getTrajectory", "getDanger" }, requires = {}, access = { default = "internal.read" } }
return Trajectory
