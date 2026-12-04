-- [[ mcpspear ]]
--!optimize 2
local Spear = {}
local native, geometry, inventory, actions, utils, scene
local action, followup, manualProbe
local calibration, nextAuto, autoOwner, autoUsed = {}, 0, nil, false
Spear.__config = {
  schema = { MCSpearReturnMace = "boolean", MCSpearMaceKind = "text", MCSpearAdjust = "boolean", MCSpearAuto = "boolean" },
  defaults = { MCSpearReturnMace = true, MCSpearMaceKind = "Anterior", MCSpearAdjust = true, MCSpearAuto = false },
  constraints = { MCSpearMaceKind = { choices = { "Anterior", "Wind Burst", "Breach" } } },
}
function Spear.setup(deps)
  native, geometry, inventory, actions, utils, scene = deps.Native, deps.Geometry, deps.Inventory, deps.Actions, deps.Utils, deps.World
  calibration, nextAuto, autoOwner, autoUsed, manualProbe = {}, 0, nil, false, nil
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
  if not current.submitted then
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
  local deferred = current.submitted and current.returnTool and geometry.stats(current.returnTool).type == "mace"
  local held = deferred and current.tool or current.returnTool
  if native.restore(snap, held, true, current.selection) then
    followup = deferred and current or nil
    if current.submitted and held then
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
  autoOwner, autoUsed, nextAuto = nil, false, 0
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
-- The server's impulse strength is not present in the client dump. Use
-- only confirmed ApplyImpulse measurements, never an invented multiplier.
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
  local delay = math.clamp(os.clock() - probe.at, 0, 0.5)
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
local function eligible(snap)
  local c = snap.character
  return c:GetAttribute("ArmorChest") ~= "Elytra"
    and not geometry.gliding(snap)
    and not geometry.grounded(snap)
    and not geometry.inWeb(snap)
    and not snap.root.Anchored
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and not c:GetAttribute("LocalInWater")
    and not c:GetAttribute("InWater")
    and not c:GetAttribute("InLava")
    and not inventory.manual()
    and not native.blocked(snap)
end
local function predict(snap, tool, base, rawAim)
  if not base or not tool or not eligible(snap) then
    return nil
  end
  local impulse = calibration[rank(tool)]
  if not impulse then
    return nil
  end
  local maceTool = returnTool(snap, { submitted = true, previous = snap.tool, tool = tool })
  if not maceTool or geometry.stats(maceTool).type ~= "mace" then
    return nil
  end
  local reach = geometry.worldReach(maceTool)
  local own, ownVelocity = snap.root.Position, snap.root.AssemblyLinearVelocity
  local control = snap.humanoid.MoveDirection * FLAT * (snap.character:GetAttribute("Sprinting") == true and 1.63072 or 1.2544)
  local maxTime = 1.5
  local maxGap = reach + (ownVelocity.Magnitude + impulse.horizontal) * maxTime + 40
  local cameraAim = typeof(rawAim) == "Vector3" and rawAim.Magnitude > 0.001 and rawAim.Unit or native.realAim(snap)
  local chosen, score
  for _, character in ipairs(scene.characters(snap)) do
    if character == snap.character then
      continue
    end
    local root = character:FindFirstChild("HumanoidRootPart")
    local human = character:FindFirstChildOfClass("Humanoid")
    if not root or not human or human.Health <= 0 then
      continue
    end
    local delta = root.Position - own
    local distance = delta.Magnitude
    if distance > maxGap or not geometry.allowed(character) or character:FindFirstChildOfClass("ForceField") then
      continue
    end
    local value = { character = character, root = root, humanoid = human }
    -- Never spend a lunge when any legal mace contact is already available.
    if distance <= reach + 6 and geometry.maceDirection(snap, value, maceTool) then
      return nil
    end
    local toward = root.Position - snap.eye
    local dot = toward.Magnitude > 0.001 and cameraAim:Dot(toward.Unit) or -1
    local flat = horizontal(delta)
    if dot >= 0.87 and flat and base:Dot(flat) >= 0.87 then
      local priority = dot * 2 - distance / math.max(1, maxGap)
      if not score or priority > score then
        chosen, score = value, priority
      end
    end
  end
  if not chosen then
    return nil
  end
  -- Advance the opponent and our unboosted motion once, then solve the
  -- horizontal impulse needed at each possible descending contact tick.
  local theirPosition, theirVelocity = chosen.root.Position, chosen.root.AssemblyLinearVelocity
  local theirGround = chosen.character:GetAttribute("VoxelGrounded") == true
  local ownPosition = own
  local velocity = ownVelocity
  local delayTicks = math.ceil(impulse.delay / STEP)
  local fall = velocity.Y > 0 and 0 or (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0)
  local impulseTravel, attenuation = 0, 1
  local basePath = { own }
  local travelPath = { 0 }
  local ray, checked = nil, 0
  for tick = 1, math.floor(maxTime / STEP) do
    if tick == delayTicks + 1 then
      velocity += Vector3.new(0, impulse.vertical, 0)
    end
    velocity += control
    local step = velocity * STEP
    ownPosition += step
    if step.Y > 0 then
      fall = 0
    else
      fall -= step.Y
    end
    if tick > delayTicks then
      impulseTravel += STEP * impulse.horizontal * attenuation
      attenuation *= 0.91
    end
    velocity = Vector3.new(velocity.X * 0.91, (velocity.Y - 5.12) * 0.98, velocity.Z * 0.91)
    basePath[tick + 1], travelPath[tick + 1] = ownPosition, impulseTravel
    theirPosition += theirVelocity * STEP
    if not theirGround then
      theirVelocity = Vector3.new(theirVelocity.X * 0.91, (theirVelocity.Y - 5.12) * 0.98, theirVelocity.Z * 0.91)
    end
    if velocity.Y >= 0 or fall < 5.6 or tick <= delayTicks + 1 then
      continue
    end
    local desired = horizontal(theirPosition - ownPosition)
    if not desired or base:Dot(desired) < 0.866 then
      continue
    end
    -- Keep the user's heading when it is already a valid trajectory.
    for _, heading in ipairs({ base, desired }) do
      local destination = ownPosition + heading * impulseTravel
      local gap = theirPosition - destination
      if gap.Magnitude > reach + 3 or destination.Y < theirPosition.Y - 2 then
        continue
      end
      local future, opponent = table.clone(snap), table.clone(chosen)
      future.eye = geometry.eye({ Position = destination }, snap.character)
      opponent.root = { Position = theirPosition, CFrame = chosen.root.CFrame, Parent = chosen.root.Parent }
      if not geometry.maceDirection(future, opponent, maceTool) then
        continue
      end
      -- Bound expensive path checks, and use the dump's native body dimensions.
      checked += 1
      if checked > 3 then
        return nil
      end
      ray = ray or scene.ray(snap, "landing")
      local blocked = false
      for index = 1, tick do
        local before = basePath[index] + heading * travelPath[index]
        local after = basePath[index + 1] + heading * travelPath[index + 1]
        local movement = after - before
        if movement.Magnitude > 0.001 and workspace:Blockcast(CFrame.new(before + Vector3.new(0, -1.12, 0)), Vector3.new(1.92, 5.76, 1.92), movement, ray) then
          blocked = true
          break
        end
      end
      if not blocked then
        return heading
      end
    end
  end
  return nil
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
  if autoOwner ~= snap.character or geometry.grounded(snap) then
    autoOwner, autoUsed = snap.character, false
  end
  if autoUsed or action or snap.now < nextAuto or occupied() then
    return false
  end
  nextAuto = snap.now + 0.05
  if not utils.getConfigValue("MCAutoMace") or not utils.getConfigValue("MCSpearReturnMace") or not eligible(snap) or native.charge(snap) < 1 then
    return false
  end
  local kind = geometry.stats(snap.tool).type
  if kind ~= "mace" and kind ~= "spear" and not geometry.windCharge(snap.tool) then
    return false
  end
  local tool, base = spear(snap), direction(snap)
  local corrected = predict(snap, tool, base, native.realAim(snap))
  if not corrected then
    return false
  end
  local sent = Spear.request(snap, corrected)
  if sent then
    autoUsed = true
  end
  return sent
end
function Spear.request(snap, automaticAim)
  local tool, aim = spear(snap), direction(snap)
  if tool and aim then
    if automaticAim then
      if not eligible(snap) then
        return false
      end
      aim = automaticAim
    elseif utils.getConfigValue("MCSpearAdjust") then
      aim = predict(snap, tool, aim, native.realAim(snap)) or aim
    end
  end
  if action or not tool or not aim or inventory.manual() or native.blocked(snap) or native.charge(snap) < 1 then
    return false
  end
  action = actions.create(snap, "spear_lunge", { tool = tool, previous = snap.tool, direction = aim, phase = "equip" })
  if not native.equip(snap, tool) then
    actions.cancel(action, snap.now, "equip_unavailable")
    restore(snap)
    return false
  end
  actions.submit(action, snap, 2)
  action.phase = "confirm"
  local sent = native.lunge(snap, aim)
  if not sent then
    actions.cancel(action, snap.now, "lunge_unavailable")
    restore(snap)
    return false
  end
  action.submitted = true
  return true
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
    or os.clock() - current.at > (current == action and 2 or 0.75)
    or flat:Dot(current.direction) < 0.98
  then
    return
  end
  if os.clock() - current.at <= 0.75 then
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
  if current.phase == "confirm" then
    local result = actions.resolve(current, snap, current.impulse)
    if result == nil then
      return true
    end
    current.confirmed = result
    return restore(snap)
  end
  if current.phase == "restore" then
    return restore(snap)
  end
  return restore(snap)
end
Spear.__contract = {
  provides = { "setup", "teardown", "reset", "busy", "active", "state", "mace", "request", "feedback", "step", "adjust", "noteManual", "autoStep" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Inventory = "mcpinventory", Actions = "mcpaction", Utils = "utils", World = "mcpworld" },
  requiresMethods = {
    Native = { "snapshot", "restore", "keep", "realAim", "blocked", "equip", "charge", "lunge" },
    Geometry = { "stats", "maceKind", "gliding", "grounded", "inWeb", "worldReach", "allowed", "maceDirection", "eye", "windCharge" },
    World = { "characters", "ray" },
    Inventory = { "slots", "manual" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Spear
