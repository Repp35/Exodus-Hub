-- [[ mcpmace ]]
--!optimize 2
local Mace = {}
local native, geometry, target, inventory, units, utils, aim
local action, owner, spent, retryAt = nil, nil, false, 0
local windTool, windCount, windCharacter, windSelection
local windAction
function Mace.setup(deps)
  native, geometry, target, inventory, units, utils, aim = deps.Native, deps.Geometry, deps.Target, deps.Inventory, deps.Units, deps.Utils, deps.Aim
  return true
end
local function enabled() return utils.getConfigValue("MCAutoMace") == true end
local function windSwapEnabled() return utils.getConfigValue("MCMaceWindSwap") == true end
local function clear(snap)
  if action and action.phase == "armor" then
    inventory.cancelChest()
  end
  if action and snap and action.character == snap.character then
    native.restore(snap, action.previous, false, action.selection)
  end
  action = nil
end
function Mace.reset()
  local snap = native.snapshot()
  if windAction and snap and windAction.character == snap.character then
    native.restore(snap, windAction.previous, true, windAction.selection)
  end
  windAction = nil
  clear(snap)
  owner, spent, retryAt = nil, false, 0
  if not snap or not geometry.windCharge(snap.tool) then
    windTool, windCount, windCharacter, windSelection = nil, nil, nil, nil
  end
end
function Mace.busy() return action ~= nil end
function Mace.state() return action and action.phase or "idle" end
function Mace.canUse(snap) return enabled() and not inventory.manual() and (not native.manualItem(snap) or geometry.maceKind(snap.tool) == "wind") end
local function windMace(snap)
  local slots = inventory.slots() or {}
  for slot = 1, 9 do
    local tool = slots[slot]
    if tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 and geometry.maceKind(tool) == "wind" then
      return tool
    end
  end
  return nil
end
function Mace.throwWind(snap)
  if windAction or action or inventory.manual() or native.blocked(snap) then
    return false
  end
  local tool = native.find(snap, "WindCharge", true)
  if not tool then
    return false
  end
  windAction = { character = snap.character, selection = snap.selection, previous = snap.tool, tool = tool, at = snap.now, phase = "equip" }
  return true
end
function Mace.windBusy() return windAction ~= nil end
function Mace.windStep(snap)
  local current = windAction
  if not current then
    return false
  end
  if current.character ~= snap.character or current.selection ~= snap.selection or inventory.manual() then
    windAction = nil
    return false
  end
  if current.phase == "confirm" then
    local count = tonumber(current.tool:GetAttribute("Count"))
    if count and count < current.count or not current.tool.Parent then
      current.phase = "restore"
    elseif snap.now - current.requestAt >= 3 then
      current.failed, current.phase = true, "restore"
    end
  end
  if current.phase == "restore" then
    local mace = not current.failed and windSwapEnabled() and windMace(snap)
    if mace then
      if snap.tool == mace then
        native.keep(mace)
        windAction = nil
      else
        native.equip(snap, mace)
      end
    elseif native.restore(snap, current.previous, true, current.selection) then
      windAction = nil
    end
    return true
  end
  if current.phase == "confirm" then
    return true
  end
  if snap.now - current.at > 1 then
    native.restore(snap, current.previous, true, current.selection)
    windAction = nil
    return false
  end
  if snap.tool ~= current.tool then
    if native.equip(snap, current.tool) then
      current.equippedAt = snap.now
    end
    return true
  end
  if current.equippedAt and snap.now <= current.equippedAt then
    return true
  end
  current.count = tonumber(current.tool:GetAttribute("Count")) or 0
  if native.use(snap, current.tool, Vector3.new(0, -1, 0)) then
    current.phase, current.requestAt = "confirm", snap.now
  end
  return true
end
function Mace.observe(snap)
  if not snap then
    return
  end
  local count = windTool and tonumber(windTool:GetAttribute("Count"))
  local used = windCharacter == snap.character
    and windSelection == snap.selection
    and windCount
    and (count and count < windCount or not windTool.Parent)
    and (snap.tool == windTool or snap.tool == nil and (not windTool.Parent or count and count <= 0))
  if geometry.windCharge(snap.tool) then
    windTool, windCount, windCharacter, windSelection = snap.tool, tonumber(snap.tool:GetAttribute("Count")), snap.character, snap.selection
  else
    windTool, windCount, windCharacter, windSelection = nil, nil, nil, nil
  end
  if not used or not windSwapEnabled() or inventory.manual() then
    return false
  end
  local mace = windMace(snap)
  if mace and native.equip(snap, mace) then
    native.keep(mace)
    return true
  end
  return false
end
local function falling(snap)
  return not geometry.grounded(snap)
    and snap.root.AssemblyLinearVelocity.Y < 0
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
end
local function opportunity(snap)
  if not Mace.canUse(snap) or spent or snap.now < retryAt or native.blocked(snap) or not falling(snap) then
    return nil
  end
  local elytra = snap.character:GetAttribute("ArmorChest") == "Elytra"
  if elytra then
    if utils.getConfigValue("MCMaceChest") ~= true or not inventory.chestplate() then
      return nil
    end
  elseif not geometry.maceReady(snap) then
    return nil
  end
  local tool = windMace(snap)
  local value = tool and target.mace(snap, tool)
  return value, tool
end
function Mace.inRange(snap) return action ~= nil or opportunity(snap) ~= nil end
-- Protect the current smash, not the whole time spent airborne.
function Mace.totemBlocked(snap)
  if action then
    return action.phase == "armor" or action.phase == "equip" or action.phase == "fall"
  end
  if opportunity(snap) then
    return true
  end
  if not falling(snap) or not geometry.maceKind(snap.tool) or not geometry.maceReady(snap) then
    return false
  end
  local swing = tonumber(snap.character:GetAttribute("LocalAttackSwing")) or -math.huge
  if snap.now - swing < 0.2 then
    return false
  end
  local chosen = target.mace(snap, snap.tool)
  return chosen ~= nil and geometry.maceDirection(snap, chosen, snap.tool) ~= nil
end
function Mace.prepare(snap)
  if owner ~= snap.character then
    clear(snap)
    owner, spent = snap.character, false
  end
  if geometry.grounded(snap) or (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) < units.toWorld(1) then
    spent = false
  end
  if not Mace.canUse(snap) or native.blocked(snap) then
    clear(snap)
    return false
  end
  if action then
    if action.phase == "fall" and geometry.maceReady(snap) then
      local nextTarget = target.mace(snap, action.tool)
      if nextTarget and geometry.maceDirection(snap, nextTarget, action.tool) then
        action.chosen = target.engage(snap, nextTarget) or action.chosen
      end
    end
    if action.selection ~= snap.selection or not target.isCurrent(snap, action.chosen) then
      clear(snap)
      return false
    end
    if action.phase == "recover" then
      if snap.now - action.at >= 0.05 then
        action.phase = "wait"
      end
      return action ~= nil
    end
    if action.phase == "wait" then
      if geometry.grounded(snap) then
        clear(snap)
        return false
      end
      if not spent and geometry.maceReady(snap) then
        action.phase, action.at, action.swing = "fall", snap.now, snap.character:GetAttribute("LocalAttackSwing")
      end
      return true
    end
    if snap.tool == action.tool and snap.character:GetAttribute("LocalAttackSwing") ~= action.swing then
      spent, action.phase, action.at = true, "recover", snap.now
      target.attacked(snap, action.chosen)
      return true
    end
    if snap.now - action.at > 1 or not falling(snap) then
      clear(snap)
      retryAt = snap.now + 0.2
      return false
    end
  else
    local value, tool = opportunity(snap)
    if not value then
      return false
    end
    value = target.engage(snap, value)
    if not value then
      return false
    end
    aim.reset()
    action = {
      character = snap.character,
      chosen = value,
      tool = tool,
      previous = snap.tool,
      selection = snap.selection,
      at = snap.now,
      phase = "armor",
      swing = snap.character:GetAttribute("LocalAttackSwing"),
    }
  end
  if snap.character:GetAttribute("ArmorChest") == "Elytra" or action.phase == "armor" then
    if snap.character:GetAttribute("ArmorChest") == "Elytra" and utils.getConfigValue("MCMaceChest") ~= true then
      clear(snap)
      return false
    end
    if snap.character:GetAttribute("ArmorChest") == "Elytra" or action.armorRequested then
      action.armorRequested = true
      local ready = inventory.equipChest(snap)
      if ready == false then
        clear(snap)
        retryAt = snap.now + 1
        return false
      end
      if not ready then
        return true
      end
    end
    action.phase = "equip"
  end
  if snap.character:GetAttribute("Gliding") == true or snap.player:GetAttribute("LocalGliding") == true then
    return true
  end
  if snap.tool ~= action.tool then
    if native.equip(snap, action.tool) then
      action.equippedAt = snap.now
    end
    return true
  end
  action.phase = "fall"
  return true
end
function Mace.strike(snap)
  if
    not action
    or action.phase ~= "fall"
    or action.character ~= snap.character
    or action.selection ~= snap.selection
    or not Mace.canUse(snap)
    or snap.tool ~= action.tool
    or not geometry.maceReady(snap)
    or action.equippedAt and snap.now <= action.equippedAt
  then
    return
  end
  if not target.isCurrent(snap, action.chosen) then
    clear(snap)
    return
  end
  local direction = geometry.maceDirection(snap, action.chosen, action.tool)
  if not direction or not geometry.aimed(snap, action.chosen) then
    return
  end
  if direction and native.smash(snap, action.chosen, direction) then
    spent, action.phase, action.at = true, "recover", snap.now
    target.attacked(snap, action.chosen)
  end
end
function Mace.focus(snap)
  if windAction or inventory.manual() or not falling(snap) then
    return nil
  end
  local holding = geometry.maceKind(snap.tool) == "wind"
  if not (holding and (enabled() or utils.getConfigValue("MCAimLock")) or Mace.canUse(snap)) then
    return nil
  end
  local tool = holding and snap.tool or windMace(snap)
  local chosen = tool and target.mace(snap, tool)
  if not chosen then
    return nil
  end
  local _, point = geometry.maceDirection(snap, chosen, tool)
  point = point or geometry.point(chosen.character, chosen.root)
  local value = table.clone(chosen)
  value.mace, value.point = true, point
  return value
end
function Mace.aim(snap, dt)
  local focus = Mace.focus(snap)
  if not focus then
    return false
  end
  if utils.getConfigValue("MCAimLock") then
    aim.step(snap, focus, dt)
  else
    local delta = focus.point - snap.camera.CFrame.Position
    if delta.Magnitude > 0.001 then
      aim.turn(snap, delta.Unit, dt, true)
    end
  end
  return true
end
Mace.__contract = {
  provides = { "setup", "reset", "busy", "state", "canUse", "observe", "throwWind", "windBusy", "windStep", "inRange", "totemBlocked", "prepare", "strike", "focus", "aim" },
  requires = {
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Target = "mcptarget",
    Inventory = "mcpinventory",
    Units = "mcpunits",
    Utils = "utils",
    Aim = "mcpaim",
  },
  requiresMethods = {
    Native = { "snapshot", "restore", "manualItem", "keep", "blocked", "find", "equip", "use", "smash" },
    Geometry = { "maceKind", "windCharge", "grounded", "maceReady", "maceDirection", "aimed", "point", "visible" },
    Target = { "mace", "engage", "isCurrent", "attacked" },
    Inventory = { "manual", "slots", "chestplate", "equipChest", "cancelChest" },
    Units = { "toWorld" },
    Utils = { "getConfigValue" },
    Aim = { "step", "turn", "reset" },
  },
}
return Mace
