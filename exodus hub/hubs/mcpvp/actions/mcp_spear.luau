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
local function eligible(snap)
  -- The lunge is horizontal and works on ascent, at the apex and on descent.
  -- Armor and unmeasured impulse strength must not disable it.
  return not geometry.grounded(snap) and not inventory.manual() and not native.blocked(snap)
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
local function predict(snap, tool, base, rawAim, automatic)
  if not base or not tool then
    return nil
  end
  local mace = maceTool(snap, tool)
  if automatic and not mace then
    return nil
  end
  local reach = mace and geometry.worldReach(mace) or geometry.worldReach(tool)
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
    if automatic and mace then
      -- Preserve a target below us for the smash instead of lunging past it.
      local below = delta.Y < 0 and (delta * FLAT).Magnitude <= reach + 3
      if below or geometry.maceDirection(snap, value, mace) then
        return nil
      end
    end
    local toward = root.Position - snap.eye
    local dot = toward.Magnitude > 0.001 and cameraAim:Dot(toward.Unit) or -1
    local flat = horizontal(delta)
    if dot < 0.8 or not flat or base:Dot(flat) < 0.7 or automatic and (delta * FLAT).Magnitude <= reach then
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
  if autoOwner ~= snap.character or geometry.grounded(snap) then
    autoOwner, autoUsed = snap.character, false
  end
  if autoUsed or action or snap.now < nextAuto or occupied() then
    return false
  end
  nextAuto = snap.now + 0.05
  if not eligible(snap) then
    return false
  end
  local tool, base = spear(snap), direction(snap)
  local corrected = predict(snap, tool, base, native.realAim(snap), true)
  if not corrected then
    return false
  end
  local sent = Spear.request(snap, corrected)
  if sent then
    autoUsed = true
  end
  return sent
end
local function dispatch(snap)
  local current = action
  if snap.now >= current.equipDeadline or not current.tool.Parent or current.automatic and geometry.grounded(snap) then
    actions.cancel(current, snap.now, "lunge_unavailable")
    current.confirmed = false
    if current.automatic then
      autoUsed = false
      nextAuto = snap.now + 0.15
    end
    return restore(snap)
  end
  if not native.equip(snap, current.tool) then
    return true
  end
  if current.automatic or utils.getConfigValue("MCSpearAdjust") then
    local corrected = predict(snap, current.tool, direction(snap), native.realAim(snap), current.automatic)
    if current.automatic and not corrected then
      actions.cancel(current, snap.now, "target_unavailable")
      current.confirmed, autoUsed = false, false
      return restore(snap)
    end
    current.direction = corrected or current.direction
  end
  -- Try immediately after equipping, including the game's native swap grace.
  -- A native cooldown rejection keeps this one request alive, not a lost click.
  current.phase, current.sentAt = "confirm", snap.now
  if not native.lunge(snap, current.direction) then
    current.phase, current.sentAt = "equip", nil
    return true
  end
  actions.submit(current, snap, 2)
  current.submitted = true
  return true
end
function Spear.request(snap, automaticAim)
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
    equipDeadline = snap.now + 1.5,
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
      autoUsed = false
      nextAuto = snap.now + 0.15
    end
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
    Native = { "snapshot", "restore", "keep", "realAim", "blocked", "equip", "lunge" },
    Geometry = { "stats", "maceKind", "grounded", "worldReach", "allowed", "maceDirection" },
    World = { "characters", "ray" },
    Inventory = { "slots", "manual" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Spear
