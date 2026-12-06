-- [[ mcpspear ]]
--!optimize 2
local Spear = {}
local native, geometry, inventory, actions, utils, scene, units, motion, target
local action, followup, manualProbe, autoCharacter, autoTarget
local samples = {}
local calibration, nextAuto = {}, 0
Spear.__config = {
  schema = { MCSpearReturnMace = "boolean", MCSpearMaceKind = "text", MCSpearAdjust = "boolean", MCSpearAuto = "boolean" },
  defaults = { MCSpearReturnMace = true, MCSpearMaceKind = "Anterior", MCSpearAdjust = true, MCSpearAuto = false },
  constraints = { MCSpearMaceKind = { choices = { "Anterior", "Wind Burst", "Breach" } } },
}
function Spear.setup(deps)
  native, geometry, inventory, actions, utils, scene = deps.Native, deps.Geometry, deps.Inventory, deps.Actions, deps.Utils, deps.World
  units, motion, target = deps.Units, deps.Motion, deps.Target
  calibration, nextAuto, manualProbe, autoCharacter, autoTarget = {}, 0, nil, nil, nil
  table.clear(samples)
  return true
end
local function horizontal(vector)
  local flat = vector * Vector3.new(1, 0, 1)
  return flat.Magnitude > 0.001 and flat.Unit or nil
end
local function direction(snap)
  -- Preserve the camera's heading even while looking straight up/down.
  return horizontal(native.realAim(snap)) or horizontal(Vector3.new(0, 1, 0):Cross(snap.camera.CFrame.RightVector)) or horizontal(snap.root.CFrame.LookVector)
end
local function spear(snap)
  local slots = inventory.slots()
  for slot = 1, 9 do
    local tool = slots and slots[slot]
    if tool and tool.Parent and geometry.stats(tool).type == "spear" and (tonumber(tool:GetAttribute("Lunge")) or 0) > 0 then
      return tool
    end
  end
  return nil
end
local function returnTool(snap, current)
  if not current.submitted or current.confirmed == false then
    return current.previous
  end
  if not utils.getConfigValue("MCSpearReturnMace") then
    return current.tool
  end
  local mode = utils.getConfigValue("MCSpearMaceKind")
  if mode == "Anterior" and current.previous and current.previous.Parent and geometry.stats(current.previous).type == "mace" then
    return current.previous
  end
  local slots, fallback = inventory.slots(), nil
  for slot = 1, 9 do
    local tool = slots and slots[slot]
    if tool and tool.Parent and geometry.stats(tool).type == "mace" then
      fallback = fallback or tool
      if mode == "Wind Burst" and geometry.maceKind(tool) == "wind" or mode == "Breach" and geometry.maceKind(tool) == "breach" then
        return tool
      end
    end
  end
  return mode == "Anterior" and fallback or current.previous
end
local function restore(snap)
  local current = action
  current.phase, current.restoreAt = "restore", current.restoreAt or snap.now
  current.returnTool = current.returnTool or returnTool(snap, current)
  -- Keep the spear charged during travel. Auto Mace owns the contact-time swap.
  local deferred = current.confirmed == true and current.returnTool and geometry.stats(current.returnTool).type == "mace"
  local held = deferred and current.tool or current.returnTool
  if native.restore(snap, held, true, current.selection) then
    followup = deferred and current or nil
    if current.confirmed == true and held then
      native.keep(held)
    end
    action = nil
    return false
  end
  if snap.now - current.restoreAt >= 1.5 then
    utils.recordError("mcpvp.spear.restore", "Arma após impulso não confirmada")
    action = nil
    return false
  end
  return true
end
function Spear.reset(manual, contact)
  followup, manualProbe = contact and (action or followup) or nil, nil
  if manual and not contact then
    autoTarget = nil
  end
  if not action then
    return
  end
  actions.cancel(action, os.clock(), "reset")
  local snap = not manual and native.snapshot() or nil
  if snap and snap.character == action.character and snap.selection == action.selection then
    native.restore(snap, action.previous, true, action.selection)
  end
  action = nil
end
function Spear.teardown()
  Spear.reset()
  table.clear(calibration)
  nextAuto, autoCharacter, autoTarget = 0, nil, nil
  table.clear(samples)
end
function Spear.busy() return action ~= nil end
function Spear.active() return action ~= nil end
function Spear.state() return action and action.phase or "idle" end
function Spear.mace(snap)
  if geometry.stats(snap.tool).type ~= "spear" or not utils.getConfigValue("MCSpearReturnMace") then
    return nil
  end
  if followup and (followup.character ~= snap.character or followup.selection ~= snap.selection or followup.tool ~= snap.tool) then
    followup = nil
  end
  local tool = returnTool(snap, followup or { submitted = true, tool = snap.tool })
  return tool and tool.Parent and geometry.stats(tool).type == "mace" and tool or nil
end
-- VoxelAirMovement uses a 50 ms tick: horizontal drag .91, vertical
-- (vy - 5.12) * .98, with a 1.2544 stud/s air-control increment.
-- The server impulse formula is absent from the dump. Initial planning is
-- approximate; ApplyImpulse feedback supplies its actual strength and delay.
local FLAT = Vector3.new(1, 0, 1)
local STEP = 0.05
local function rank(tool) return tonumber(tool and tool:GetAttribute("Lunge")) or 0 end
local function observeImpulse(probe, impulse)
  local strength = (impulse * FLAT).Magnitude
  if strength < 1 or strength > 512 or math.abs(impulse.Y) > 256 then
    return
  end
  local key = rank(probe.tool)
  if key <= 0 then
    return
  end
  local delay = math.clamp(os.clock() - (probe.sentAt or probe.at), 0, 0.5)
  local previous = calibration[key]
  if previous and math.abs(previous.horizontal - strength) <= math.max(2, strength * 0.15) then
    calibration[key] = {
      horizontal = (previous.horizontal + strength) * 0.5,
      vertical = (previous.vertical + impulse.Y) * 0.5,
      delay = math.max(delay, previous.delay * 0.75 + delay * 0.25),
    }
  else
    calibration[key] = { horizontal = strength, vertical = impulse.Y, delay = delay }
  end
end
local function footCast(snap, distance)
  -- VoxelBlockCollision: the root is 1.25 blocks above the feet. A wide
  -- physical cast also catches support when VoxelGrounded is one tick late.
  local feet = snap.root.Position + units.offset(0, -1.21, 0)
  return workspace:Blockcast(CFrame.new(feet), units.offset(0.55, 0.04, 0.55), Vector3.new(0, -distance, 0), scene.ray(snap, "landing"))
end
local function supported(snap)
  if geometry.grounded(snap) then
    return true
  end
  local hit = footCast(snap, units.toWorld(0.12))
  return hit ~= nil and hit.Normal.Y > 0.65
end
function Spear.observe(snap)
  if not utils.getConfigValue("MCSpearAuto") then
    autoCharacter, autoTarget = nil, nil
    table.clear(samples)
    return
  end
  if autoCharacter ~= snap.character then
    autoCharacter, autoTarget = snap.character, nil
    table.clear(samples)
  end
  for _, character in ipairs(scene.characters(snap)) do
    local root = character ~= snap.character and character:FindFirstChild("HumanoidRootPart")
    if root then
      samples[character] = motion.sample(root, character, snap.now, samples[character])
    end
  end
  if supported(snap) or inventory.manual() then
    autoTarget, followup = nil, nil
  end
  for character in pairs(samples) do
    if not character.Parent then
      samples[character] = nil
    end
  end
end
local function eligible(snap)
  return not inventory.manual()
    and not native.blocked(snap)
    and not supported(snap)
    and not snap.root.Anchored
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and not geometry.gliding(snap)
    and not geometry.inWeb(snap)
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
end
local function maceTool(snap, tool)
  local chosen = returnTool(snap, { submitted = true, previous = snap.tool, tool = tool })
  if chosen and geometry.stats(chosen).type == "mace" then
    return chosen
  end
  local slots = inventory.slots()
  for slot = 1, 9 do
    local item = slots and slots[slot]
    if item and item.Parent and geometry.stats(item).type == "mace" then
      return item
    end
  end
  return nil
end
local function impulseModel(tool)
  local measured = calibration[rank(tool)]
  -- The shared .458/level coefficient is only an initial estimate of the
  -- server impulse. Replace it with observed ApplyImpulse strength/delay.
  local strength = measured and measured.horizontal or units.toWorld(rank(tool) * 0.458) / STEP
  local margin = measured and 0.05 or 0.15
  return {
    low = strength * (1 - margin),
    high = strength * (1 + margin),
    vertical = measured and measured.vertical or 0,
    delay = measured and measured.delay or 0.1,
  }
end
-- Replan every decision tick across six seconds of possible flight. This is
-- a prediction horizon, never a distance limit or an attempt budget.
local function basePath(snap)
  local position, velocity = snap.root.Position, snap.root.AssemblyLinearVelocity
  local control = snap.humanoid.MoveDirection * FLAT * (snap.character:GetAttribute("Sprinting") == true and 1.63072 or 1.2544)
  local path = { { position = position } }
  for tick = 1, 120 do
    velocity += control
    position += velocity * STEP
    path[tick + 1] = { position = position }
    velocity = Vector3.new(velocity.X * 0.91, (velocity.Y - 5.12) * 0.98, velocity.Z * 0.91)
  end
  return path
end
local function impulseTravel(time, delay, drag)
  local elapsed = math.max(0, time - delay)
  local ticks = math.floor(elapsed / STEP)
  return STEP * (1 - drag ^ ticks) / (1 - drag) + (elapsed - ticks * STEP) * drag ^ ticks
end
local function trajectory(snap, path, model, cooldown, extraLaunches)
  local fall = tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0
  local points = { { position = path[1].position, travel = 0, fall = fall }, cooldown = cooldown, lastLaunch = cooldown and extraLaunches * cooldown or 0 }
  for tick = 1, #path - 1 do
    local time = tick * STEP
    local travel, rise = 0, 0
    local launches = cooldown and math.min(extraLaunches, math.max(0, math.floor((time - model.delay) / cooldown))) or 0
    for launch = 0, launches do
      local delay = model.delay + launch * (cooldown or 0)
      travel += impulseTravel(time, delay, 0.91)
      rise += model.vertical * impulseTravel(time, delay, 0.98)
    end
    local position = path[tick + 1].position + Vector3.new(0, rise, 0)
    fall += math.max(0, points[tick].position.Y - position.Y)
    points[tick + 1] = { position = position, travel = travel, fall = fall }
  end
  return points
end
local function clearPath(points, direction, strength, last, ray, fraction)
  for tick = 1, last do
    local before = points[tick].position + direction * (points[tick].travel * strength)
    local after = points[tick + 1].position + direction * (points[tick + 1].travel * strength)
    if tick == last and fraction then
      after = before:Lerp(after, fraction)
    end
    local movement = after - before
    if movement.Magnitude > 0.001 and workspace:Blockcast(CFrame.new(before + units.offset(0, -0.35, 0)), units.offset(0.6, 1.8, 0.6), movement, ray) then
      return false
    end
  end
  return true
end
local function contact(snap, value, mace, position, rootPosition)
  if (rootPosition - position).Magnitude > geometry.worldReach(mace) + units.toWorld(2) then
    return false
  end
  local future, other = table.clone(snap), table.clone(value)
  future.eye = geometry.eye({ Position = position }, snap.character)
  other.root = { Position = rootPosition, CFrame = value.root.CFrame, Parent = value.root.Parent }
  return geometry.maceDirection(future, other, mace) ~= nil
end
local AXES = { "X", "Y", "Z" }
-- Squared distance from a moving eye to a moving body box is piecewise
-- quadratic. Split at box boundaries and test each interval's minimum;
-- this catches brief contacts between ticks, including after an overshoot.
local function contactFractions(relative, change, low, high, first)
  local cuts = { first, 1 }
  for _, axis in ipairs(AXES) do
    if math.abs(change[axis]) > 1e-8 then
      for _, bound in ipairs({ low[axis], high[axis] }) do
        local fraction = (bound - relative[axis]) / change[axis]
        if fraction > first and fraction < 1 then
          cuts[#cuts + 1] = fraction
        end
      end
    end
  end
  table.sort(cuts)
  local fractions = { first, 1 }
  for index = 1, #cuts - 1 do
    local a, b = cuts[index], cuts[index + 1]
    local mid = (a + b) * 0.5
    local point = relative + change * mid
    local mask = Vector3.new(
      (point.X < low.X or point.X > high.X) and 1 or 0,
      (point.Y < low.Y or point.Y > high.Y) and 1 or 0,
      (point.Z < low.Z or point.Z > high.Z) and 1 or 0
    )
    local offset, slope = point - point:Max(low):Min(high), change * mask
    local length2 = slope:Dot(slope)
    fractions[#fractions + 1] = length2 > 1e-8 and math.clamp(mid - offset:Dot(slope) / length2, a, b) or mid
    fractions[#fractions + 1] = b
  end
  table.sort(fractions)
  return fractions
end
local function contactWindow(snap, value, mace, points, predicted, aim, strength, ray, boosted)
  local reach = geometry.worldReach(mace)
  local broad = reach + units.toWorld(2)
  local eye = geometry.eye({ Position = Vector3.zero }, snap.character)
  local low = Vector3.new(-1.28, -4.32, -1.28)
  local high = Vector3.new(1.28, 2.62 - (value.character:GetAttribute("Sneaking") and 0.96 or 0), 1.28)
  for tick = 1, #points - 1 do
    local before, after = points[tick], points[tick + 1]
    if after.position.Y >= before.position.Y or after.fall < units.toWorld(1.75) or boosted and after.travel <= 0 then
      continue
    end
    local own0 = before.position + aim * (before.travel * strength)
    local own1 = after.position + aim * (after.travel * strength)
    local relative = own0 + eye - predicted[tick]
    local change = own1 - own0 - (predicted[tick + 1] - predicted[tick])
    local length2 = change:Dot(change)
    local fraction = length2 > 1e-8 and math.clamp(-relative:Dot(change) / length2, 0, 1) or 0
    if (relative + change * fraction).Magnitude > broad then
      continue
    end
    local first = math.clamp((units.toWorld(1.75) - before.fall) / math.max(1e-8, after.fall - before.fall), 0, 1)
    if boosted then
      first = math.max(first, math.clamp((1 / 15 - (tick - 1) * STEP) / STEP, 0, 1))
    end
    local fractions = contactFractions(relative, change, low, high, first)
    if boosted and points.cooldown then
      local start = (tick - 1) * STEP
      local launch = math.min(points.lastLaunch, math.floor((start + STEP) / points.cooldown) * points.cooldown)
      local ready = (launch + 1 / 15 - start) / STEP
      if ready >= first and ready <= 1 then
        fractions[#fractions + 1] = ready
        table.sort(fractions)
      end
    end
    for _, at in ipairs(fractions) do
      local time = (tick - 1 + at) * STEP
      local launch = points.cooldown and math.min(points.lastLaunch, math.floor(time / points.cooldown) * points.cooldown) or 0
      if boosted and time - launch < 1 / 15 - 1e-6 then
        continue
      end
      local position = own0:Lerp(own1, at)
      local other = predicted[tick]:Lerp(predicted[tick + 1], at)
      if contact(snap, value, mace, position, other) then
        if not clearPath(points, aim, strength, tick, ray, at) then
          return nil
        end
        return { time = (tick - 1 + at) * STEP, gap = ((other - position) * FLAT).Magnitude }
      end
    end
  end
  return nil
end
local function onScreen(snap, value)
  local root = value.root.Position
  local toward = root - snap.camera.CFrame.Position
  if toward:Dot(snap.camera.CFrame.LookVector) <= 0 then
    return false
  end
  local visible = false
  for _, offset in ipairs({ Vector3.zero, units.offset(0, 0.6, 0), units.offset(0, -1, 0) }) do
    local point, inside = snap.camera:WorldToViewportPoint(root + offset)
    if inside and point.Z > 0 and geometry.visible(snap, root + offset, value.character, snap.camera.CFrame.Position) then
      visible = true
      break
    end
  end
  return visible
end
function Spear.target(snap)
  local current = action or followup
  if
    current
    and current.automatic
    and current.character == snap.character
    and current.selection == snap.selection
    and snap.now <= (current.targetUntil or 0)
    and current.target
    and current.target.Parent
    and geometry.allowed(current.target)
    and not current.target:FindFirstChildOfClass("ForceField")
  then
    local human = current.target:FindFirstChildOfClass("Humanoid")
    return human and human.Health > 0 and current.target or nil
  end
  return nil
end
local function planFor(snap, value, mace, points, predicted, model, ray, base)
  local center = (model.low + model.high) * 0.5
  local reach = geometry.worldReach(mace) + units.toWorld(2)
  local headings, best, bestTime, bestScore = {}, nil, nil, -math.huge
  for tick = 1, #points - 1 do
    local point, other = points[tick + 1], predicted[tick + 1]
    if point.travel <= 0 or point.fall < units.toWorld(1.75) or point.position.Y >= points[tick].position.Y then
      continue
    end
    local delta = (other - point.position) * FLAT
    if math.abs(delta.Magnitude - point.travel * center) > reach then
      continue
    end
    local aim = horizontal(delta)
    if not aim or aim:Dot(base) <= 0 then
      continue
    end
    local duplicate = false
    for _, heading in ipairs(headings) do
      if aim:Dot(heading) > 0.99999 then
        duplicate = true
        break
      end
    end
    if duplicate then
      continue
    end
    headings[#headings + 1] = aim
    local middle = contactWindow(snap, value, mace, points, predicted, aim, center, ray, true)
    if not middle then
      continue
    end
    -- Calibration uncertainty ranks opportunities; it must not veto a legal
    -- nominal contact just because every possible strength cannot be perfect.
    local low = contactWindow(snap, value, mace, points, predicted, aim, model.low, ray, true)
    local high = contactWindow(snap, value, mace, points, predicted, aim, model.high, ray, true)
    local robustness = (low and 1 or 0) + (high and 1 or 0)
    local score = robustness * 10 - middle.gap / reach - middle.time * 0.05
    if score > bestScore then
      best, bestTime, bestScore = aim, middle.time, score
    end
    if robustness == 2 and middle.gap < geometry.worldReach(mace) * 0.25 then
      break
    end
  end
  return best, bestTime
end
local function automaticPlan(snap, tool, onlyCharacter)
  local mace = tool and maceTool(snap, tool)
  local base = direction(snap)
  if not mace or not base then
    return nil
  end
  local ray, path = scene.ray(snap, "landing"), basePath(snap)
  local model = impulseModel(tool)
  local points = trajectory(snap, path, model)
  local chains = {}
  local function launchPlan(value)
    local aim, time = planFor(snap, value, mace, points, value.predicted, model, ray, base)
    if aim then
      return aim, time
    end
    -- Keep the spear selected between lunges. Its native weapon speed gives
    -- the next charge time; later pulses are allowed only on a clear airborne
    -- trajectory that ends in a legal descending Mace contact.
    local cooldown = math.max(1 / 15, 1 / math.max(0.05, geometry.stats(tool).speed or 1 / 1.05))
    local available = math.max(0, math.floor(((#path - 1) * STEP - model.delay) / cooldown))
    for extra = 1, available do
      chains[extra] = chains[extra] or trajectory(snap, path, model, cooldown, extra)
      local correction, arrival = planFor(snap, value, mace, chains[extra], value.predicted, model, ray, base)
      if correction then
        return correction, arrival
      end
    end
    return nil
  end
  local unboosted = trajectory(snap, path, { delay = 0, vertical = 0 })
  local confirmed = target.confirmed(snap, "mace")
  local candidates = {}
  for _, character in ipairs(scene.characters(snap)) do
    if character == snap.character or not geometry.allowed(character) or character:FindFirstChildOfClass("ForceField") then
      continue
    end
    local root, human = character:FindFirstChild("HumanoidRootPart"), character:FindFirstChildOfClass("Humanoid")
    if not root or not human or human.Health <= 0 then
      continue
    end
    local value = { character = character, root = root, humanoid = human }
    local sample = samples[character]
    local stationary = character:GetAttribute("VoxelGrounded") == true
      and root.AssemblyLinearVelocity.Magnitude < 0.05
      and (not sample or sample.control.Magnitude < 0.05)
    local actor
    value.predicted = setmetatable({}, {
      __index = function(cache, index)
        if not stationary and not actor then
          actor = motion.actor(root, character, sample, 0, ray, true)
        end
        local position = stationary and root.Position or units.toWorld(actor.predict((index - 1) * STEP))
        cache[index] = position
        return position
      end,
    })
    value.visible = onScreen(snap, value)
    value.priority = confirmed and confirmed.character == character and 0 or character == autoTarget and 1 or geometry.aimed(snap, value) and 2 or 3
    local toward = root.Position - snap.eye
    value.alignment = toward.Magnitude > 0.001 and native.realAim(snap):Dot(toward.Unit) or 1
    value.distance = (root.Position - snap.root.Position).Magnitude
    candidates[#candidates + 1] = value
  end
  table.sort(candidates, function(a, b)
    if a.priority ~= b.priority then
      return a.priority < b.priority
    end
    if a.alignment ~= b.alignment then
      return a.alignment > b.alignment
    end
    if a.distance ~= b.distance then
      return a.distance < b.distance
    end
    return a.character.Name < b.character.Name
  end)
  -- The confirmed Mace opponent outranks anybody underneath. Preserve a
  -- natural hit on somebody else only if this priority opponent is unreachable.
  local priority = candidates[1]
  if priority and priority.priority == 0 and priority.visible and (not onlyCharacter or onlyCharacter == priority.character) then
    if contactWindow(snap, priority, mace, unboosted, priority.predicted, Vector3.zero, 0, ray, false) then
      return nil
    end
    local aim, time = launchPlan(priority)
    if aim then
      return aim, priority.character, 0, time
    end
  end
  for _, value in ipairs(candidates) do
    if contactWindow(snap, value, mace, unboosted, value.predicted, Vector3.zero, 0, ray, false) then
      return nil
    end
  end
  for _, value in ipairs(candidates) do
    if not value.visible or value.priority == 0 or onlyCharacter and value.character ~= onlyCharacter then
      continue
    end
    local aim, time = launchPlan(value)
    if aim then
      return aim, value.character, 0, time
    end
  end
  return nil
end
local function predict(snap, tool, base, rawAim, automatic)
  if not base or not tool then
    return nil
  end
  if automatic then
    return automaticPlan(snap, tool)
  end
  local own = snap.root.Position
  local cameraAim = typeof(rawAim) == "Vector3" and rawAim.Magnitude > 0.001 and rawAim.Unit or native.realAim(snap)
  local chosen, score
  local ray = scene.ray(snap, "landing")
  for _, character in ipairs(scene.characters(snap)) do
    if character == snap.character or not geometry.allowed(character) or character:FindFirstChildOfClass("ForceField") then
      continue
    end
    local root = character:FindFirstChild("HumanoidRootPart")
    local human = character:FindFirstChildOfClass("Humanoid")
    if not root or not human or human.Health <= 0 then
      continue
    end
    local delta = root.Position - own
    local value = { character = character, root = root, humanoid = human }
    local toward = root.Position - snap.eye
    local dot = toward.Magnitude > 0.001 and cameraAim:Dot(toward.Unit) or -1
    local flat = horizontal(delta)
    if dot < 0.8 or not flat or base:Dot(flat) < 0.7 then
      continue
    end
    local obstruction = toward.Magnitude > 0.001 and workspace:Raycast(snap.eye, toward, ray)
    if obstruction and obstruction.Distance < toward.Magnitude - 2 then
      continue
    end
    local priority = dot - math.min(delta.Magnitude, 1000) * 0.00001
    if not score or priority > score then
      chosen, score = value, priority
    end
  end
  if not chosen then
    return nil
  end
  local velocity = snap.root.AssemblyLinearVelocity
  local delta = chosen.root.Position - own
  local impulse = calibration[rank(tool)]
  local lead = 0.15
  if impulse then
    -- Refine from measured feedback when available; never require calibration.
    local position, motion = own, velocity
    local opponent, theirMotion = chosen.root.Position, chosen.root.AssemblyLinearVelocity
    local travel, attenuation, bestGap = 0, 1, math.huge
    local delayTicks = math.ceil(impulse.delay / STEP)
    for tick = 1, 30 do
      if tick == delayTicks + 1 then
        motion += Vector3.new(0, impulse.vertical, 0)
      end
      position += motion * STEP
      motion = Vector3.new(motion.X * 0.91, (motion.Y - 5.12) * 0.98, motion.Z * 0.91)
      if tick > delayTicks then
        travel += STEP * impulse.horizontal * attenuation
        attenuation *= 0.91
      end
      opponent += theirMotion * STEP
      if chosen.character:GetAttribute("VoxelGrounded") ~= true then
        theirMotion = Vector3.new(theirMotion.X * 0.91, (theirMotion.Y - 5.12) * 0.98, theirMotion.Z * 0.91)
      end
      local gap = math.abs(((opponent - position) * FLAT).Magnitude - travel) + math.abs(opponent.Y - position.Y)
      if tick > delayTicks and gap < bestGap then
        bestGap, lead = gap, tick * STEP
      end
    end
  end
  -- Correct the lateral drift as well as the opponent's movement. This also
  -- gives the very first lunge an aim correction, before any feedback exists.
  local predicted = delta + (chosen.root.AssemblyLinearVelocity - velocity) * FLAT * lead
  local corrected = horizontal(predicted)
  return corrected and base:Dot(corrected) >= 0.5 and corrected or horizontal(delta)
end
function Spear.adjust(snap, original)
  if not utils.getConfigValue("MCSpearAdjust") or geometry.stats(snap.tool).type ~= "spear" then
    return nil
  end
  local base = typeof(original) == "Vector3" and horizontal(original) or direction(snap)
  return predict(snap, snap.tool, base, original)
end
function Spear.noteManual(snap, original)
  if geometry.stats(snap.tool).type ~= "spear" or rank(snap.tool) <= 0 then
    return
  end
  local base = typeof(original) == "Vector3" and horizontal(original) or direction(snap)
  if base then
    manualProbe = { character = snap.character, tool = snap.tool, direction = base, at = snap.now }
  end
end
function Spear.autoStep(snap, occupied)
  if not utils.getConfigValue("MCSpearAuto") then
    return false
  end
  if action or snap.now < nextAuto or occupied() then
    return false
  end
  nextAuto = snap.now + 0.05
  if not eligible(snap) then
    return false
  end
  local tool, base = spear(snap), direction(snap)
  local remaining = native.commandDelay(snap, "spear")
  if remaining == nil or remaining > 0 then
    return false
  end
  local corrected, chosen, wait, duration = predict(snap, tool, base, native.realAim(snap), true)
  -- Planning must finish before touching the hotbar. A future launch is
  -- not a request to equip; the next auto step will evaluate it again.
  if not corrected or wait == nil or wait > 0 then
    return false
  end
  return Spear.request(snap, corrected, chosen, duration)
end
local function dispatch(snap)
  local current = action
  if snap.now >= current.equipDeadline or not current.tool.Parent or current.automatic and (not utils.getConfigValue("MCSpearAuto") or not eligible(snap)) then
    actions.cancel(current, snap.now, "lunge_unavailable")
    current.confirmed = false
    if current.automatic then
      nextAuto = snap.now + STEP
    end
    return restore(snap)
  end
  if current.automatic then
    local remaining = native.commandDelay(snap, "spear")
    if remaining == nil or remaining > 0 then
      actions.cancel(current, snap.now, "lunge_not_ready")
      current.confirmed = false
      return restore(snap)
    end
  end
  if not native.equip(snap, current.tool) then
    if current.automatic then
      actions.cancel(current, snap.now, "equip_failed")
      current.confirmed, nextAuto = false, snap.now + STEP
      return restore(snap)
    end
    return true
  end
  -- Keep the immediate swap-grace dispatch cheap. If equipment took longer,
  -- refresh this same target's trajectory before spending the real charge.
  if current.automatic and snap.now - current.createdAt > STEP then
    local corrected, _, _, duration = automaticPlan(snap, current.tool, current.target)
    if not corrected then
      actions.cancel(current, snap.now, "trajectory_changed")
      current.confirmed = false
      return restore(snap)
    end
    current.direction, current.targetUntil = corrected, snap.now + (duration or 0) + STEP * 2
  end
  if not current.automatic then
    if snap.now < (current.nextPlan or 0) then
      return true
    end
    current.nextPlan = snap.now + STEP
    if utils.getConfigValue("MCSpearAdjust") then
      current.direction = predict(snap, current.tool, direction(snap), native.realAim(snap)) or current.direction
    end
  end
  if native.charge(snap) < 1 then
    if current.automatic then
      actions.cancel(current, snap.now, "lunge_not_ready_after_equip")
      current.confirmed, nextAuto = false, snap.now + STEP
      return restore(snap)
    end
    return true
  end
  -- Try immediately after equipping, including the game's native swap grace.
  -- Both entry points use this same native lunge. A rejected automatic
  -- click restores the prior item instead of leaving a spear selected.
  current.phase, current.sentAt = "confirm", snap.now
  if not native.lunge(snap, current.direction) then
    if current.automatic then
      actions.cancel(current, snap.now, "lunge_rejected")
      current.confirmed, nextAuto = false, snap.now + STEP
      return restore(snap)
    end
    current.phase, current.sentAt = "equip", nil
    return true
  end
  actions.submit(current, snap, 2)
  current.submitted = true
  if current.automatic then
    autoTarget = current.target
  end
  return true
end
function Spear.request(snap, automaticAim, automaticTarget, duration)
  local tool, aim = spear(snap), direction(snap)
  if action or not tool or not aim or inventory.manual() then
    return false
  end
  if automaticAim then
    if not eligible(snap) then
      return false
    end
    aim = automaticAim
  elseif utils.getConfigValue("MCSpearAdjust") then
    aim = predict(snap, tool, aim, native.realAim(snap)) or aim
  end
  action = actions.create(snap, "spear_lunge", {
    tool = tool,
    previous = snap.tool,
    direction = aim,
    phase = "equip",
    automatic = automaticAim ~= nil,
    target = automaticTarget,
    createdAt = snap.now,
    targetUntil = snap.now + (duration or 0) + STEP * 2,
    -- VoxelWeapons gives the diamond spear a 1.05 s cooldown. If selection
    -- missed the 50 ms swap grace, keep this request alive for its real charge.
    equipDeadline = snap.now + math.max(automaticAim and 2 or 1.5, 1 / math.max(0.05, geometry.stats(tool).speed or 1) + 0.2),
  })
  dispatch(snap)
  return action ~= nil
end
function Spear.feedback(kind, impulse, character)
  if kind ~= "ApplyImpulse" or typeof(impulse) ~= "Vector3" then
    return
  end
  local flat = horizontal(impulse)
  if not flat then
    return
  end
  local current = action and action.phase == "confirm" and action or manualProbe
  if
    not current
    or character ~= nil and character ~= current.character
    or os.clock() - (current.sentAt or current.at) > (current == action and 2 or 0.75)
    or flat:Dot(current.direction) < 0.98
  then
    return
  end
  if os.clock() - (current.sentAt or current.at) <= 0.75 then
    observeImpulse(current, impulse)
  end
  if current == action then
    action.impulse = true
  else
    manualProbe = nil
  end
end
function Spear.step(snap)
  local current = action
  if not current then
    return false
  end
  if current.character ~= snap.character or current.selection ~= snap.selection or inventory.manual() then
    Spear.reset(true)
    return false
  end
  if current.phase == "equip" then
    return dispatch(snap)
  end
  if current.phase == "confirm" then
    local result = actions.resolve(current, snap, current.impulse)
    if result == nil then
      return true
    end
    current.confirmed = result
    if current.automatic and not result then
      nextAuto = snap.now + STEP
    end
    return restore(snap)
  end
  if current.phase == "restore" then
    return restore(snap)
  end
  return restore(snap)
end
Spear.__contract = {
  provides = {
    "setup",
    "teardown",
    "reset",
    "busy",
    "active",
    "state",
    "mace",
    "request",
    "feedback",
    "step",
    "adjust",
    "noteManual",
    "autoStep",
    "observe",
    "target",
  },
  requires = {
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Inventory = "mcpinventory",
    Actions = "mcpaction",
    Utils = "utils",
    World = "mcpworld",
    Units = "mcpunits",
    Motion = "mcpmotion",
    Target = "mcptarget",
  },
  requiresMethods = {
    Native = { "snapshot", "restore", "keep", "realAim", "blocked", "equip", "lunge", "charge", "commandDelay" },
    Geometry = { "stats", "maceKind", "grounded", "worldReach", "allowed", "maceDirection", "gliding", "inWeb", "eye", "visible", "aimed" },
    World = { "characters", "ray" },
    Units = { "toWorld", "offset" },
    Motion = { "actor", "sample" },
    Target = { "confirmed" },
    Inventory = { "slots", "manual" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Spear
