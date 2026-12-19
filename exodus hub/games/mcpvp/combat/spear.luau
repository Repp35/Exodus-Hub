-- [[ spear ]]
--!optimize 2

-- state
local Spear = {}
local native, geometry, inventory, itemUse, utils, scene, units, prediction
local action, followup, manualProbe, autoCharacter
local samples = {}
local calibration, nextAuto = {}, 0

-- setup
function Spear.setup(api, context)
  native = api.import("games/mcpvp/native/native")
  geometry = api.import("games/mcpvp/world/geometry")
  inventory = api.import("games/mcpvp/inventory/inventory")
  itemUse = api.import("games/mcpvp/inventory/item_use")
  utils = context.utils
  scene = api.import("games/mcpvp/world/scene")
  units, prediction = api.import("games/mcpvp/world/units"), api.import("games/mcpvp/world/prediction")
  calibration, nextAuto, manualProbe, autoCharacter = {}, 0, nil, nil
  table.clear(samples)
  return true
end
local function horizontal(vector)
  local flat = vector * Vector3.new(1, 0, 1)
  return flat.Magnitude > 0.001 and flat.Unit or nil
end
local function direction(snap)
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
function Spear.reset(manual)
  followup, manualProbe = nil, nil
  if not action then
    return
  end
  itemUse.cancelAction(action, os.clock(), "reset")
  local snap = not manual and native.snapshot() or nil
  if snap and snap.character == action.character and snap.selection == action.selection then
    native.restore(snap, action.previous, true, action.selection)
  end
  action = nil
end
function Spear.teardown()
  Spear.reset()
  table.clear(calibration)
  nextAuto, autoCharacter = 0, nil
  table.clear(samples)
end
function Spear.busy()
  return action ~= nil
end
function Spear.active()
  return action ~= nil
end
function Spear.state()
  return action and action.phase or "idle"
end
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

-- calibration
local FLAT = Vector3.new(1, 0, 1)
local STEP = 0.05
local function rank(tool)
  return tonumber(tool and tool:GetAttribute("Lunge")) or 0
end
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
    autoCharacter = nil
    table.clear(samples)
    return
  end
  if autoCharacter ~= snap.character then
    autoCharacter = snap.character
    table.clear(samples)
  end
  for character in pairs(samples) do
    if not character.Parent then
      samples[character] = nil
    end
  end
end

-- planning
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
  local strength = measured and measured.horizontal or units.toWorld(rank(tool) * 0.458) / STEP
  local margin = measured and 0.05 or 0.15
  return {
    low = strength * (1 - margin),
    high = strength * (1 + margin),
    vertical = measured and measured.vertical or 0,
    delay = measured and measured.delay or 0.1,
  }
end
local function basePath(snap)
  local position, velocity = snap.root.Position, snap.root.AssemblyLinearVelocity
  local control = snap.humanoid.MoveDirection * FLAT * (snap.character:GetAttribute("Sprinting") == true and 1.63072 or 1.2544)
  local path = { { position = position } }
  for tick = 1, 30 do
    velocity += control
    position += velocity * STEP
    path[tick + 1] = { position = position }
    velocity = Vector3.new(velocity.X * 0.91, (velocity.Y - 5.12) * 0.98, velocity.Z * 0.91)
  end
  return path
end

-- trajectory
local function trajectory(snap, path, model)
  local delayTicks = math.ceil(model.delay / STEP)
  local fall = tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0
  local points = { { position = path[1].position, travel = 0, fall = fall, descending = snap.root.AssemblyLinearVelocity.Y < 0 } }
  for tick = 1, #path - 1 do
    local ticks = math.max(0, tick - delayTicks)
    local vertical = STEP * (1 - 0.98 ^ ticks) / (1 - 0.98)
    local position = path[tick + 1].position + Vector3.new(0, model.vertical * vertical, 0)
    local dy = position.Y - points[tick].position.Y
    fall += math.max(0, -dy)
    points[tick + 1] = { position = position, travel = STEP * (1 - 0.91 ^ ticks) / (1 - 0.91), fall = fall, descending = dy < 0, impulseTicks = ticks }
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
  local future, target = table.clone(snap), table.clone(value)
  future.eye = geometry.eye({ Position = position }, snap.character)
  target.root = { Position = rootPosition, CFrame = value.root.CFrame, Parent = value.root.Parent }
  return geometry.maceDirection(future, target, mace) ~= nil
end
local function firstPass(points, predicted, aim, strength)
  local approaching = false
  for tick = 1, #points - 1 do
    local before, after = points[tick], points[tick + 1]
    local own0 = before.position + aim * (before.travel * strength)
    local own1 = after.position + aim * (after.travel * strength)
    local relative = (predicted[tick] - own0) * FLAT
    local change = (predicted[tick + 1] - own1) * FLAT - relative
    local length2 = change:Dot(change)
    if length2 <= 1e-8 then
      continue
    end
    local closest = -relative:Dot(change) / length2
    if closest > 0 then
      approaching = true
    end
    if approaching and closest <= 1 then
      local fraction = math.clamp(closest, 0, 1)
      local travel = before.travel + (after.travel - before.travel) * fraction
      local fall = before.fall + (after.fall - before.fall) * fraction
      local own = own0:Lerp(own1, fraction)
      local target = predicted[tick]:Lerp(predicted[tick + 1], fraction)
      return {
        tick = tick,
        fraction = fraction,
        travel = travel,
        fall = fall,
        descending = own1.Y < own0.Y,
        own = own,
        target = target,
        gap = ((target - own) * FLAT).Magnitude,
      }
    end
  end
  return nil
end
local function validPass(snap, chosen, mace, pass)
  return pass ~= nil
    and pass.travel > 0
    and pass.descending
    and pass.fall >= units.toWorld(1.75)
    and pass.own.Y >= pass.target.Y
    and contact(snap, chosen, mace, pass.own, pass.target)
end

-- plan
local function automaticPlan(snap, tool)
  local mace = maceTool(snap, tool)
  if not mace then
    return nil
  end
  local ray, path = scene.ray(snap, "landing"), basePath(snap)
  local unboosted = trajectory(snap, path, { delay = 0, vertical = 0 })
  local chosen, nearest
  for _, character in ipairs(scene.characters(snap)) do
    if character == snap.character or not geometry.allowed(character) or character:FindFirstChildOfClass("ForceField") then
      continue
    end
    local root, human = character:FindFirstChild("HumanoidRootPart"), character:FindFirstChildOfClass("Humanoid")
    if not root or not human or human.Health <= 0 then
      continue
    end
    samples[character] = prediction.sample(root, character, snap.now, samples[character])
    local distance = (root.Position - snap.root.Position).Magnitude
    if not nearest or distance < nearest then
      chosen, nearest = { character = character, root = root, humanoid = human }, distance
    end
  end
  if not chosen then
    return nil
  end
  local actor = prediction.actor(chosen.root, chosen.character, samples[chosen.character], 0, ray, true)
  local predicted = {}
  for tick = 0, #path - 1 do
    local position = units.toWorld(actor.predict(tick * STEP))
    predicted[tick + 1] = position
    local point = unboosted[tick + 1]
    if
      point.descending
      and point.fall >= units.toWorld(1.75)
      and position.Y <= point.position.Y
      and contact(snap, chosen, mace, point.position, position)
      and clearPath(unboosted, Vector3.zero, 0, tick, ray)
    then
      return nil
    end
  end
  local model = impulseModel(tool)
  local points = trajectory(snap, path, model)
  local center = (model.low + model.high) * 0.5
  local best, bestGap
  for tick = 1, #points - 1 do
    local point, target = points[tick + 1], predicted[tick + 1]
    if not point.descending or point.fall < units.toWorld(1.75) or point.travel <= 0 or point.position.Y < target.Y then
      continue
    end
    local delta = (target - point.position) * FLAT
    local aim = horizontal(delta)
    if not aim or math.abs(delta.Magnitude - point.travel * center) > geometry.worldReach(mace) then
      continue
    end
    local middle = firstPass(points, predicted, aim, center)
    local low = firstPass(points, predicted, aim, model.low)
    local high = firstPass(points, predicted, aim, model.high)
    if not validPass(snap, chosen, mace, middle) or not validPass(snap, chosen, mace, low) or not validPass(snap, chosen, mace, high) then
      continue
    end
    local gap = math.max(low.gap, high.gap, middle.gap)
    if bestGap and gap >= bestGap then
      continue
    end
    if
      clearPath(points, aim, center, middle.tick, ray, middle.fraction)
      and clearPath(points, aim, model.low, low.tick, ray, low.fraction)
      and clearPath(points, aim, model.high, high.tick, ray, high.fraction)
    then
      best, bestGap = aim, gap
    end
  end
  if best then
    return best, chosen.character, 0
  end
  return nil
end

-- predict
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
    local position, prediction = own, velocity
    local opponent, theirMotion = chosen.root.Position, chosen.root.AssemblyLinearVelocity
    local travel, attenuation, bestGap = 0, 1, math.huge
    local delayTicks = math.ceil(impulse.delay / STEP)
    for tick = 1, 30 do
      if tick == delayTicks + 1 then
        prediction += Vector3.new(0, impulse.vertical, 0)
      end
      position += prediction * STEP
      prediction = Vector3.new(prediction.X * 0.91, (prediction.Y - 5.12) * 0.98, prediction.Z * 0.91)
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

-- automatic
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
  local corrected, chosen, wait = predict(snap, tool, base, native.realAim(snap), true)
  if not corrected or wait == nil or wait > 0 then
    return false
  end
  return Spear.request(snap, corrected, chosen)
end

-- dispatch
local function dispatch(snap)
  local current = action
  if snap.now >= current.equipDeadline or not current.tool.Parent or current.automatic and (not utils.getConfigValue("MCSpearAuto") or not eligible(snap)) then
    itemUse.cancelAction(current, snap.now, "lunge_unavailable")
    current.confirmed = false
    if current.automatic then
      nextAuto = snap.now + 0.15
    end
    return restore(snap)
  end
  if current.automatic then
    local remaining = native.commandDelay(snap, "spear")
    if remaining == nil or remaining > 0 then
      itemUse.cancelAction(current, snap.now, "lunge_not_ready")
      current.confirmed = false
      return restore(snap)
    end
  end
  if not native.equip(snap, current.tool) then
    if current.automatic then
      itemUse.cancelAction(current, snap.now, "equip_failed")
      current.confirmed, nextAuto = false, snap.now + 0.15
      return restore(snap)
    end
    return true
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
      itemUse.cancelAction(current, snap.now, "lunge_not_ready_after_equip")
      current.confirmed, nextAuto = false, snap.now + 0.15
      return restore(snap)
    end
    return true
  end
  current.phase, current.sentAt = "confirm", snap.now
  if not native.lunge(snap, current.direction) then
    if current.automatic then
      itemUse.cancelAction(current, snap.now, "lunge_rejected")
      current.confirmed, nextAuto = false, snap.now + 0.15
      return restore(snap)
    end
    current.phase, current.sentAt = "equip", nil
    return true
  end
  itemUse.submitAction(current, snap, 2)
  current.submitted = true
  return true
end

-- request
function Spear.request(snap, automaticAim, automaticTarget)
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
  action = itemUse.createAction(snap, "spear_lunge", {
    tool = tool,
    previous = snap.tool,
    direction = aim,
    phase = "equip",
    automatic = automaticAim ~= nil,
    target = automaticTarget,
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

-- step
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
    local result = itemUse.resolveAction(current, snap, current.impulse)
    if result == nil then
      return true
    end
    current.confirmed = result
    if current.automatic and not result then
      nextAuto = snap.now + 0.15
    end
    return restore(snap)
  end
  if current.phase == "restore" then
    return restore(snap)
  end
  return restore(snap)
end

-- module
return Spear
