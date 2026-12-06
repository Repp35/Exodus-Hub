-- [[ mcpspear ]]
--!optimize 2
local Spear = {}
local native, geometry, inventory, actions, utils, scene, units, target
local action, followup, manualProbe, autoCharacter, autoTarget
local calibration, nextAuto = {}, 0
local windCooldown, windAt, riseAt, windFlight
Spear.__config = {
  schema = { MCSpearReturnMace = "boolean", MCSpearMaceKind = "text", MCSpearAdjust = "boolean", MCSpearAuto = "boolean" },
  defaults = { MCSpearReturnMace = true, MCSpearMaceKind = "Anterior", MCSpearAdjust = true, MCSpearAuto = false },
  constraints = { MCSpearMaceKind = { choices = { "Anterior", "Wind Burst", "Breach" } } },
}
function Spear.setup(deps)
  native, geometry, inventory, actions, utils, scene = deps.Native, deps.Geometry, deps.Inventory, deps.Actions, deps.Utils, deps.World
  units, target = deps.Units, deps.Target
  calibration, nextAuto, manualProbe, autoCharacter, autoTarget = {}, 0, nil, nil, nil
  windCooldown, windAt, riseAt, windFlight = nil, nil, nil, false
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
  if not contact then
    autoTarget, windAt, riseAt, windFlight = nil, nil, nil, false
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
-- Native movement advances in 50 ms ticks. Plan the impulse from current
-- positions/velocities and ask whether a falling Mace hit exists on arrival.
local FLAT = Vector3.new(1, 0, 1)
local STEP = 0.05
local function rank(tool) return tonumber(tool and tool:GetAttribute("Lunge")) or 0 end
local function observeImpulse(probe, impulse)
  local strength = (impulse * FLAT).Magnitude
  if strength < 1 or strength > 512 or math.abs(impulse.Y) > 256 or rank(probe.tool) <= 0 then
    return
  end
  local previous = calibration[rank(probe.tool)]
  local delay = math.clamp(os.clock() - (probe.sentAt or probe.at), 0, 0.5)
  calibration[rank(probe.tool)] = {
    horizontal = previous and (previous.horizontal + strength) * 0.5 or strength,
    vertical = previous and (previous.vertical + impulse.Y) * 0.5 or impulse.Y,
    delay = previous and previous.delay * 0.75 + delay * 0.25 or delay,
  }
end
local WIND_LIFT_WINDOW = 1.5
function Spear.noteWind(snap, usedAt)
  if utils.getConfigValue("MCSpearAuto") and snap.now - usedAt <= WIND_LIFT_WINDOW and not windFlight then
    windAt = math.max(windAt or usedAt, usedAt)
  end
end
function Spear.observe(snap)
  local enabled = utils.getConfigValue("MCSpearAuto")
  local cooldown = tonumber(snap.player:GetAttribute("ItemCooldown_WindCharge")) or 0
  if autoCharacter ~= snap.character or not enabled then
    autoCharacter, autoTarget = snap.character, nil
    windCooldown, windAt, riseAt, windFlight = cooldown, nil, nil, false
  elseif windCooldown and cooldown > windCooldown then
    -- Native throws also publish their Wind Charge cooldown.
    Spear.noteWind(snap, snap.now - 2 * STEP)
  end
  windCooldown = cooldown
  if not enabled then
    return
  end
  if geometry.grounded(snap) then
    if windFlight then
      windAt, windFlight, autoTarget, followup = nil, false, nil, nil
    end
    riseAt = nil
  elseif snap.root.AssemblyLinearVelocity.Y > units.toWorld(1) then
    riseAt = snap.now
  end
  if windAt and snap.now - windAt > WIND_LIFT_WINDOW then
    windAt = nil
  elseif windAt and riseAt and riseAt >= windAt then
    windAt, windFlight = nil, true
  end
end
local function eligible(snap)
  if
    not windFlight
    or inventory.manual()
    or native.blocked(snap)
    or geometry.grounded(snap)
    or snap.root.Anchored
    or snap.humanoid.Sit
    or snap.humanoid.PlatformStand
    or geometry.gliding(snap)
    or geometry.inWeb(snap)
  then
    return false
  end
  if snap.root.AssemblyLinearVelocity.Y > 0 then
    return true
  end
  if snap.spearSupport == nil then
    local feet = snap.root.Position + units.offset(0, -1.21, 0)
    local hit = workspace:Blockcast(CFrame.new(feet), units.offset(0.55, 0.04, 0.55), units.offset(0, -0.12, 0), scene.ray(snap, "landing"))
    snap.spearSupport = hit ~= nil and hit.Normal.Y > 0.65
  end
  return not snap.spearSupport
end
local function maceTool(snap, tool)
  local chosen = returnTool(snap, { submitted = true, previous = snap.tool, tool = tool })
  if chosen and geometry.stats(chosen).type == "mace" then
    return chosen
  end
  local slots = inventory.slots() or {}
  for slot = 1, 36 do
    local item = slots[slot]
    if item and item.Parent and geometry.stats(item).type == "mace" then
      return item
    end
  end
  return nil
end
local function impulseModel(tool)
  local measured = calibration[rank(tool)]
  return {
    horizontal = measured and measured.horizontal or units.toWorld(rank(tool) * 0.458) / STEP,
    vertical = measured and measured.vertical or 0,
    delay = measured and measured.delay or 0.1,
  }
end
local function travel(time, delay, drag)
  local elapsed = math.max(0, time - delay)
  local ticks = math.floor(elapsed / STEP)
  return STEP * (1 - drag ^ ticks) / (1 - drag) + (elapsed - ticks * STEP) * drag ^ ticks
end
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
local function trajectory(snap, path, model)
  local fall = tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0
  local points = { { position = path[1].position, travel = 0, fall = fall }, lift = model.vertical > 0 }
  for tick = 1, #path - 1 do
    local time = tick * STEP
    local forward = travel(time, model.delay, 0.91) * model.horizontal
    local vertical = model.vertical ~= 0 and travel(time, model.delay, 0.98) * model.vertical or 0
    local position = path[tick + 1].position + Vector3.new(0, vertical, 0)
    fall += math.max(0, points[tick].position.Y - position.Y)
    points[tick + 1] = { position = position, travel = forward, fall = fall }
  end
  return points
end
local function onScreen(snap, value)
  local root = value.root.Position
  if (root - snap.camera.CFrame.Position):Dot(snap.camera.CFrame.LookVector) <= 0 then
    return false
  end
  for _, offset in ipairs({ Vector3.zero, units.offset(0, 0.6, 0), units.offset(0, -1, 0) }) do
    local point, inside = snap.camera:WorldToViewportPoint(root + offset)
    if inside and point.Z > 0 then
      return true
    end
  end
  return false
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
  then
    local human = current.target:FindFirstChildOfClass("Humanoid")
    return human and human.Health > 0 and current.target or nil
  end
  return nil
end
local function targetPath(value, ray)
  local position, velocity = value.root.Position, value.root.AssemblyLinearVelocity
  -- Remote players need not replicate the local VoxelGrounded attribute.
  -- One support probe distinguishes standing/running from an airborne fall.
  local grounded = value.character:GetAttribute("VoxelGrounded") == true
  if not grounded and math.abs(velocity.Y) < units.toWorld(0.5) then
    local feet = position + units.offset(0, -1.21, 0)
    local hit = workspace:Blockcast(CFrame.new(feet), units.offset(0.55, 0.04, 0.55), units.offset(0, -0.2, 0), ray)
    grounded = hit ~= nil and hit.Normal.Y > 0.65
  end
  local floorRoot
  if not grounded then
    local floor = workspace:Raycast(position, units.offset(0, -256, 0), ray)
    floorRoot = floor and floor.Position.Y + units.toWorld(1.25) or nil
  end
  value.floorY = grounded and position.Y or floorRoot
  local flat = velocity * FLAT
  return function(time)
    local vertical = 0
    if not grounded then
      local duration = travel(time, 0, 0.98)
      vertical = units.toWorld(-78.4) * time + (velocity.Y + units.toWorld(78.4)) * duration
      if floorRoot then
        vertical = math.max(vertical, floorRoot - position.Y)
      end
    end
    return position + flat * time + Vector3.new(0, vertical, 0)
  end
end
local function clearPath(points, aim, last, fraction, ray, budget)
  local stride = math.max(1, math.ceil(last / 10))
  local size, offset = units.offset(0.6, 1.8, 0.6), units.offset(0, -0.35, 0)
  local function position(index) return points[index].position + aim * points[index].travel end
  local function blocked(a, b, padding)
    if (b - a).Magnitude <= 0.001 then
      return false
    end
    if budget.queries <= 0 then
      return true
    end
    budget.queries -= 1
    return workspace:Blockcast(CFrame.new(a + offset), size + padding * 2, b - a, ray) ~= nil
  end
  for first = 1, last, stride do
    local finish = math.min(last, first + stride - 1)
    local a, b = position(first), position(finish + 1)
    local width = finish - first + 1
    if finish == last then
      b = position(finish):Lerp(b, fraction)
      width = finish - first + fraction
    end
    local padding = Vector3.zero
    for tick = first, finish - 1 do
      local delta = position(tick + 1) - a:Lerp(b, (tick - first + 1) / math.max(1e-8, width))
      padding = padding:Max(Vector3.new(math.abs(delta.X), math.abs(delta.Y), math.abs(delta.Z)))
    end
    if blocked(a, b, padding) then
      for tick = first, finish do
        local before, after = position(tick), position(tick + 1)
        if tick == last then
          after = before:Lerp(after, fraction)
        end
        if blocked(before, after, Vector3.zero) then
          return false
        end
      end
    end
  end
  return true
end
local function crossesTarget(value, points, aim, untilTick)
  local origin, velocity = value.root.Position, value.root.AssemblyLinearVelocity
  for index = 1, untilTick do
    local point = points[index]
    local opponent = origin + velocity * ((index - 1) * STEP)
    if (opponent - point.position):Dot(aim) <= point.travel then
      return true
    end
  end
  return false
end
local function arrival(snap, value, mace, points, base, ray, budget, boosted)
  local reach = geometry.worldReach(mace)
  local eye = geometry.eye({ Position = Vector3.zero }, snap.character)
  local low, high = Vector3.new(-1.28, -4.32, -1.28), Vector3.new(1.28, 2.62 - (value.character:GetAttribute("Sneaking") and 0.96 or 0), 1.28)
  for tick = 1, #points - 1 do
    local before, after = points[tick], points[tick + 1]
    if after.position.Y >= before.position.Y or after.fall < units.toWorld(1.75) or boosted and after.travel <= 0 then
      continue
    end
    local cache = value.positions
    local target0, target1 = cache[tick], cache[tick + 1]
    if not target0 then
      target0 = value.predict((tick - 1) * STEP)
      cache[tick] = target0
    end
    if not target1 then
      target1 = value.predict(tick * STEP)
      cache[tick + 1] = target1
    end
    local height0, height1 = before.position.Y + eye.Y - target0.Y, after.position.Y + eye.Y - target1.Y
    if math.min(height0, height1) > high.Y + reach then
      continue
    end
    if math.max(height0, height1) < low.Y - reach then
      if not points.lift and value.floorY and target1.Y <= value.floorY + 0.001 then
        break
      end
      continue
    end
    local aim = boosted and horizontal(target1 - after.position) or Vector3.zero
    if not aim or boosted and aim:Dot(base) <= 0 then
      continue
    end
    local own0, own1 = before.position + aim * before.travel, after.position + aim * after.travel
    local relative = own0 + eye - target0 - Vector3.new(0, -0.85, 0)
    local change = own1 - own0 - (target1 - target0)
    -- Allow the Mace phase one native movement tick before crossing the
    -- opponent's leading edge. Fast approaches need more space.
    local approachClearance = units.toWorld(0.4) + math.max(0, change:Dot(aim))
    local closest = change:Dot(change) > 1e-8 and math.clamp(-relative:Dot(change) / change:Dot(change), 0, 1) or 1
    for _, fraction in ipairs({ closest, 1, 0.5, 0 }) do
      local time = (tick - 1 + fraction) * STEP
      if boosted and time < 1 / 15 then
        continue
      end
      if before.fall + (after.fall - before.fall) * fraction < units.toWorld(1.75) then
        continue
      end
      local position, opponent = own0:Lerp(own1, fraction), target0:Lerp(target1, fraction)
      -- The attack moment must be on the fall toward this opponent.
      if boosted and (position.Y < opponent.Y or own1.Y - own0.Y > target1.Y - target0.Y or (opponent - position):Dot(aim) < approachClearance) then
        continue
      end
      local delta = position + eye - opponent
      local gap = delta - delta:Max(low):Min(high)
      if gap:Dot(gap) > reach * reach then
        continue
      end
      if budget.queries <= 0 then
        return nil
      end
      if boosted and crossesTarget(value, points, aim, tick) then
        continue
      end
      budget.queries -= 1
      local future, other = table.clone(snap), table.clone(value)
      future.eye = position + eye
      other.root = { Position = opponent, CFrame = value.root.CFrame, Parent = value.root.Parent }
      if geometry.maceDirection(future, other, mace) and clearPath(points, aim, tick, fraction, ray, budget) then
        return aim, time
      end
    end
  end
  return nil
end
local function automaticPlan(snap, tool, onlyCharacter)
  local mace, base = tool and maceTool(snap, tool), direction(snap)
  if not mace or not base then
    return nil
  end
  local ray, candidates = scene.ray(snap, "landing"), {}
  local confirmed = target.confirmed(snap, "mace")
  local cameraAim = native.realAim(snap)
  for _, character in ipairs(scene.characters(snap)) do
    if character == snap.character or onlyCharacter and character ~= onlyCharacter then
      continue
    end
    local root, human = character:FindFirstChild("HumanoidRootPart"), character:FindFirstChildOfClass("Humanoid")
    if not root or not human or human.Health <= 0 or character:FindFirstChildOfClass("ForceField") or not geometry.allowed(character) then
      continue
    end
    local value = { character = character, root = root, humanoid = human }
    if not onScreen(snap, value) then
      continue
    end
    value.priority = confirmed and confirmed.character == character and 0 or autoTarget == character and 1 or geometry.aimed(snap, value) and 2 or 3
    local delta = root.Position - snap.eye
    value.alignment = delta.Magnitude > 0.001 and cameraAim:Dot(delta.Unit) or 1
    value.distance = delta.Magnitude
    candidates[#candidates + 1] = value
  end
  if #candidates == 0 then
    return nil
  end
  table.sort(candidates, function(a, b)
    if a.priority ~= b.priority then
      return a.priority < b.priority
    end
    if a.alignment ~= b.alignment then
      return a.alignment > b.alignment
    end
    return a.distance < b.distance
  end)
  local reach = geometry.worldReach(mace)
  -- Measured in the horizontal plane: height alone does not make a nearby
  -- target a good lunge candidate. Leave at least two Mace reaches.
  local minimumGap = reach * 2
  local path = basePath(snap)
  local walking = trajectory(snap, path, { horizontal = 0, vertical = 0, delay = 0 })
  local boosted = trajectory(snap, path, impulseModel(tool))
  for _, value in ipairs(candidates) do
    if value.distance <= reach + units.toWorld(2) and geometry.maceDirection(snap, value, mace) then
      return nil
    end
    value.predict = targetPath(value, ray)
    value.positions = {}
    -- Keep the current flight whenever it already gives the Mace a hit.
    if arrival(snap, value, mace, walking, base, ray, { queries = 32 }, false) then
      return nil
    end
    local horizontalGap = ((value.root.Position - snap.root.Position) * FLAT).Magnitude
    if horizontalGap < minimumGap then
      continue
    end
    local aim, time = arrival(snap, value, mace, boosted, base, ray, { queries = 32 }, true)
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
  if not utils.getConfigValue("MCSpearAuto") or not windFlight then
    return false
  end
  if action or snap.now < nextAuto or occupied() then
    return false
  end
  nextAuto = snap.now + 0.05
  local tool, base = spear(snap), direction(snap)
  if not tool or not base then
    return false
  end
  local remaining = native.commandDelay(snap, "spear")
  if remaining == nil or remaining > 0 or not eligible(snap) then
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
    "noteWind",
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
    Target = "mcptarget",
  },
  requiresMethods = {
    Native = { "snapshot", "restore", "keep", "realAim", "blocked", "equip", "lunge", "charge", "commandDelay" },
    Geometry = { "stats", "maceKind", "grounded", "worldReach", "allowed", "maceDirection", "gliding", "inWeb", "eye", "visible", "aimed" },
    World = { "characters", "ray" },
    Units = { "toWorld", "offset" },
    Target = { "confirmed" },
    Inventory = { "slots", "manual" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Spear
