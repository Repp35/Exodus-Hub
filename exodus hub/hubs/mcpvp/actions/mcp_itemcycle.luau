-- [[ mcpitemcycle ]]
--!optimize 2
-- Shared equip -> submit once -> confirm -> restore machine for consumables.
local Cycle = {}
local native, inventory, actions, utils
local visual
local function clearVisual()
  local current = visual
  visual = nil
  if current and current.applied and workspace.CurrentCamera == current.camera then
    local rotation = current.camera.CFrame.Rotation
    -- Restore only a pose still owned by this animation, not a new camera
    -- view, another controller, or the user's latest camera movement.
    if rotation.LookVector:Dot(current.applied.LookVector) > 0.9999 and rotation.UpVector:Dot(current.applied.UpVector) > 0.9999 then
      current.camera.CFrame = CFrame.new(current.camera.CFrame.Position) * current.original
    end
  end
end
function Cycle.clearAim() clearVisual() end
function Cycle.teardown() clearVisual() end
local function lookDown(action, snap)
  clearVisual()
  local original, direction = snap.camera.CFrame.Rotation, Vector3.new(0, -1, 0)
  local axis = original.LookVector:Cross(direction)
  if axis.Magnitude < 1e-6 then
    axis = original.UpVector
  end
  local angle = math.acos(math.clamp(original.LookVector:Dot(direction), -1, 1))
  visual = {
    action = action,
    camera = snap.camera,
    character = snap.character,
    mode = snap.player and snap.player:GetAttribute("CameraViewMode"),
    original = original,
    down = CFrame.fromAxisAngle(axis.Unit, angle) * original,
    elapsed = 0,
    deadline = snap.now + 0.4,
  }
end
function Cycle.renderAim(snap, dt)
  local current = visual
  if not current then
    return false
  end
  if
    current.character ~= snap.character
    or current.camera ~= snap.camera
    or current.action.selection ~= snap.selection
    or (snap.player and snap.player:GetAttribute("CameraViewMode")) ~= current.mode
  then
    visual = nil
    return false
  end
  if snap.now >= current.deadline then
    clearVisual()
    return false
  end
  current.elapsed += math.clamp(dt or 1 / 60, 0, 0.05)
  local elapsed = current.elapsed
  local returning = elapsed >= 0.08
  local alpha = math.clamp(returning and (elapsed - 0.08) / 0.1 or elapsed / 0.08, 0, 1)
  local eased = alpha * alpha * (3 - 2 * alpha)
  local rotation = returning and current.down:Lerp(current.original, eased) or current.original:Lerp(current.down, eased)
  snap.camera.CFrame = CFrame.new(snap.camera.CFrame.Position) * rotation
  current.applied = rotation
  if returning and alpha >= 1 then
    clearVisual()
  end
  return true
end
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
  if visual and visual.action == action then
    clearVisual()
  end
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
  if action.stored then
    if not native.equipStoredPotion(snap, action.tool) then
      actions.cancel(action, snap.now, "stored_item_unavailable")
      return Cycle.restore(action, snap)
    end
  elseif not native.equip(snap, action.tool) then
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
    if action.effect then
      lookDown(action, snap)
    end
    action.phase = "confirm"
  else
    actions.cancel(action, snap.now, "use_unavailable")
    return Cycle.restore(action, snap)
  end
  return false
end
Cycle.__contract = {
  provides = { "setup", "teardown", "create", "step", "restore", "cancel", "renderAim", "clearAim" },
  requires = { Native = "mcpnative", Inventory = "mcpinventory", Actions = "mcpaction", Utils = "utils" },
  requiresMethods = {
    Native = { "holdUse", "restore", "useState", "equip", "equipStoredPotion", "blocked", "beginUse", "appleDuration" },
    Inventory = { "manual", "close" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "recordError" },
  },
}
return Cycle
