-- [[ mcpitemcycle ]]
--!optimize 2
-- Shared equip -> submit once -> confirm -> restore machine for consumables.
local Cycle = {}
local native, inventory, actions, utils
function Cycle.setup(deps)
  native, inventory, actions, utils = deps.Native, deps.Inventory, deps.Actions, deps.Utils
  return true
end
function Cycle.create(snap, kind, tool, fields)
  local action = actions.create(snap, kind, fields)
  action.tool, action.previous, action.phase = tool, snap.tool, "equip"
  action.equipDeadline = snap.now + 1.5
  return action
end
function Cycle.cancel(action, snap, reason)
  if not action then
    return
  end
  if action.hold then
    native.holdUse(nil, false)
  end
  actions.cancel(action, snap and snap.now or os.clock(), reason)
  if snap and action.character == snap.character and action.selection == snap.selection then
    native.restore(snap, action.previous, true, action.selection)
  end
  action.phase = "done"
end
function Cycle.restore(action, snap)
  if action.phase ~= "restore" then
    action.phase, action.restoreAt = "restore", snap.now
  end
  if action.hold then
    native.holdUse(nil, false)
  end
  if action.character ~= snap.character or not action.exclusive and (inventory.manual() or action.selection ~= snap.selection) then
    actions.cancel(action, snap.now, "manual_override")
    action.phase = "done"
    return true
  end
  if inventory.close() and native.restore(snap, action.previous, true, action.selection) then
    action.phase = "done"
    return true
  end
  if snap.now - action.restoreAt >= 3 then
    inventory.close(true)
    utils.recordError("mcpvp." .. action.kind .. ".restore", "Item anterior não confirmado")
    action.phase = "done"
    return true
  end
  return false
end
function Cycle.step(action, snap, direction, allowed)
  if action.phase == "done" then
    return true
  end
  if action.character ~= snap.character or not action.exclusive and (action.selection ~= snap.selection or inventory.manual()) then
    Cycle.cancel(action, snap, "manual_override")
    return true
  end
  if action.phase == "confirm" then
    local result = native.useState(snap, action, action.effect)
    if result == nil then
      return false
    end
    action.confirmed = result
    action.phase, action.restoreAt = "restore", snap.now
  end
  if action.phase == "restore" then
    return Cycle.restore(action, snap)
  end
  if allowed == false or snap.now >= action.equipDeadline or not action.tool.Parent then
    actions.cancel(action, snap.now, "equip_cancelled")
    return Cycle.restore(action, snap)
  end
  if not inventory.close() or native.blocked(snap) then
    return false
  end
  if not native.equip(snap, action.tool) then
    return false
  end
  -- Native.equip confirms the actual held Tool; no arbitrary one-frame delay.
  if action.hold then
    action.count = tonumber(action.tool:GetAttribute("Count")) or 1
    if not actions.submit(action, snap, native.appleDuration(action.tool) + 2) then
      return false
    end
    action.phase = "confirm"
    if not native.holdUse(snap, true) then
      actions.resolve(action, snap, false, "input_rejected")
    end
  elseif native.beginUse(snap, action, direction, action.effect) then
    action.phase = "confirm"
  else
    actions.cancel(action, snap.now, "use_unavailable")
    return Cycle.restore(action, snap)
  end
  return false
end
Cycle.__contract = {
  provides = { "setup", "create", "step", "restore", "cancel" },
  requires = { Native = "mcpnative", Inventory = "mcpinventory", Actions = "mcpaction", Utils = "utils" },
  requiresMethods = {
    Native = { "holdUse", "restore", "useState", "equip", "blocked", "beginUse", "appleDuration" },
    Inventory = { "manual", "close" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "recordError" },
  },
}
return Cycle
