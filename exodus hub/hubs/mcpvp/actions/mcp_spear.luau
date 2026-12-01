-- [[ mcpspear ]]
--!optimize 2
local Spear = {}
local native, geometry, target, inventory, actions, utils
local action, followup
Spear.__config = {
  schema = { MCSpearReturnMace = "boolean", MCSpearMaceKind = "text" },
  defaults = { MCSpearReturnMace = true, MCSpearMaceKind = "Anterior" },
  constraints = { MCSpearMaceKind = { choices = { "Anterior", "Wind Burst", "Breach" } } },
}
function Spear.setup(deps)
  native, geometry, target, inventory, actions, utils = deps.Native, deps.Geometry, deps.Target, deps.Inventory, deps.Actions, deps.Utils
  return true
end
local function horizontal(vector)
  local flat = vector * Vector3.new(1, 0, 1)
  return flat.Magnitude > 0.001 and flat.Unit or nil
end
local function direction(snap)
  local value = target.current(snap)
  local toward = value and horizontal(value.root.Position - snap.root.Position)
  return toward or horizontal(native.realAim(snap)) or horizontal(snap.root.CFrame.LookVector)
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
  followup = nil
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
function Spear.teardown() Spear.reset() end
function Spear.busy() return action ~= nil end
function Spear.active() return action ~= nil and action.phase ~= "queued" end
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
function Spear.request(snap)
  local tool, aim = spear(snap), direction(snap)
  if action or not tool or not aim or native.blocked(snap) or inventory.manual() then
    return false
  end
  action = actions.create(snap, "spear_lunge", { tool = tool, previous = snap.tool, direction = aim, phase = "queued", equipDeadline = snap.now + 4 })
  return true
end
function Spear.feedback(kind, impulse, character)
  if
    kind ~= "ApplyImpulse"
    or not action
    or action.phase ~= "confirm"
    or typeof(impulse) ~= "Vector3"
    or character ~= nil and character ~= action.character
  then
    return
  end
  local flat = horizontal(impulse)
  if flat and flat:Dot(action.direction) >= 0.98 then
    action.impulse = true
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
  current.phase = "equip"
  if snap.now >= current.equipDeadline or not current.tool.Parent then
    actions.cancel(current, snap.now, "equip_timeout")
    return restore(snap)
  end
  if native.blocked(snap) or not native.equip(snap, current.tool) or native.charge(snap) < 1 then
    return true
  end
  current.direction = direction(snap) or current.direction
  actions.submit(current, snap, 2)
  current.phase = "confirm"
  local _, attempted = native.lunge(snap, current.direction)
  if attempted then
    current.submitted = true
  else
    current.status, current.requestAt, current.deadline, current.phase = "prepared", nil, nil, "equip"
  end
  return true
end
Spear.__contract = {
  provides = { "setup", "teardown", "reset", "busy", "active", "state", "mace", "request", "feedback", "step" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Target = "mcptarget", Inventory = "mcpinventory", Actions = "mcpaction", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "restore", "keep", "realAim", "blocked", "equip", "charge", "lunge" },
    Geometry = { "stats", "maceKind" },
    Target = { "current" },
    Inventory = { "slots", "manual" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Spear
