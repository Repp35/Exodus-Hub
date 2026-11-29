-- [[ mcpmace ]]
--!optimize 2
local Mace = {}
local native, geometry, target, inventory, units, utils
local action, owner, spent = nil, nil, false
local windTool, windCount, windCharacter, windSelection
local cycle
local windAction, visualAim, windVisual
function Mace.setup(deps)
  native, geometry, target, inventory, units, utils = deps.Native, deps.Geometry, deps.Target, deps.Inventory, deps.Units, deps.Utils
  cycle = deps.Cycle
  return true
end
local function enabled() return utils.getConfigValue("MCAutoMace") == true end
local function windSwapEnabled() return utils.getConfigValue("MCMaceWindSwap") == true end
local function clear(snap)
  if action and action.phase == "armor" then
    inventory.cancelChest()
  end
  if action and snap and action.character == snap.character then
    native.restore(snap, action.previous, true, action.selection)
  end
  action = nil
end
local function finishWindAim()
  local current = windVisual
  windVisual = nil
  if current and workspace.CurrentCamera == current.camera then
    local camera = current.camera
    camera.CFrame = CFrame.new(camera.CFrame.Position) * current.original
  end
end
function Mace.reset(manual)
  finishWindAim()
  local snap = not manual and native.snapshot() or nil
  cycle.cancel(windAction, snap, "reset")
  windAction, visualAim = nil, nil
  clear(snap)
  owner, spent = nil, false
  if not snap or not geometry.windCharge(snap.tool) then
    windTool, windCount, windCharacter, windSelection = nil, nil, nil, nil
  end
end
function Mace.busy() return action ~= nil end
function Mace.state() return action and action.phase or "idle" end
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
local function weapon(snap)
  if geometry.melee(snap.tool) then
    return nil
  end -- a held sword/axe always owns its mode
  if snap.tool and geometry.stats(snap.tool).type == "mace" and geometry.maceKind(snap.tool) == "breach" then
    return snap.tool
  end
  if snap.tool and geometry.maceKind(snap.tool) == "wind" then
    return snap.tool
  end
  return windMace(snap)
end
local function groundBreach(snap) return geometry.maceKind(snap.tool) == "breach" and geometry.grounded(snap) end
function Mace.releaseAttack()
  if action and action.phase == "armor" then
    inventory.cancelChest()
  end
  action, visualAim, windVisual = nil, nil, nil
  spent = false
  native.clearAim("mace")
end
function Mace.canUse(snap)
  return enabled()
    and not inventory.manual()
    and weapon(snap) ~= nil
    and (snap.root.AssemblyLinearVelocity.Y < 0 or groundBreach(snap))
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
end
function Mace.throwWind(snap)
  if windAction or action or inventory.manual() or native.blocked(snap) then
    return false
  end
  local tool = native.find(snap, "WindCharge", true)
  if not tool then
    return false
  end
  windAction = cycle.create(snap, "wind", tool)
  return true
end
function Mace.windBusy() return windAction ~= nil end
function Mace.windStep(snap)
  local current = windAction
  if not current then
    return false
  end
  if current.phase == "confirm" then
    local result = native.useState(snap, current)
    if result ~= nil then
      current.confirmed = result
      -- Restoration can choose a Wind Burst mace only after observed consumption.
      if result and windSwapEnabled() then
        current.previous = windMace(snap) or current.previous
        current.keep = geometry.maceKind(current.previous) == "wind"
      end
      current.phase, current.restoreAt = "restore", snap.now
    end
  end
  local before = current.phase
  local done = cycle.step(current, snap, Vector3.new(0, -1, 0), true)
  if done then
    if current.confirmed and current.keep and snap.tool == current.previous then
      native.keep(current.previous)
    end
    if not current.confirmed then
      finishWindAim()
    end
    windAction = nil
  elseif before == "equip" and current.phase == "confirm" then
    local original = snap.camera.CFrame.Rotation
    local direction = Vector3.new(0, -1, 0)
    local axis = original.LookVector:Cross(direction)
    local angle = math.acos(math.clamp(original.LookVector:Dot(direction), -1, 1))
    if axis.Magnitude < 1e-6 then
      axis = original.UpVector
    end
    windVisual = {
      camera = snap.camera,
      character = snap.character,
      original = original,
      down = CFrame.fromAxisAngle(axis.Unit, angle) * original,
      phase = "down",
      elapsed = 0,
      deadline = snap.now + 0.5,
    }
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
  return snap.root.AssemblyLinearVelocity.Y < 0
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
end
local function opportunity(snap)
  if not Mace.canUse(snap) or spent or native.blocked(snap) or not falling(snap) then
    return nil
  end
  if snap.character:GetAttribute("ArmorChest") == "Elytra" and (utils.getConfigValue("MCMaceChest") ~= true or not inventory.chestplate()) then
    return nil
  end
  local tool = weapon(snap)
  local value = target.mace(snap, tool)
  return value, tool
end
function Mace.inRange(snap) return action ~= nil or opportunity(snap) ~= nil end
function Mace.totemBlocked(snap)
  if not Mace.canUse(snap) then
    return false
  end
  if action and action.selection == snap.selection then
    if action.phase == "recover" then
      return false
    end
    return falling(snap) and target.mace(snap, action.tool) ~= nil
  end
  if opportunity(snap) then
    return true
  end
  if not falling(snap) or not geometry.maceReady(snap) then
    return false
  end
  local swing = tonumber(snap.character:GetAttribute("LocalAttackSwing")) or -math.huge
  return snap.now - swing >= 0.2 and target.mace(snap, weapon(snap), true) ~= nil
end
function Mace.confirmHit(snap, blocked, value)
  if action and action.phase == "recover" and snap and action.character == snap.character and action.selection == snap.selection then
    if value and action.chosen.character ~= value.character then
      return false
    end
    action.confirmed = not blocked
    action.rejected = blocked == true
    spent = action.confirmed
    return true
  end
  return false
end
function Mace.prepare(snap)
  if owner ~= snap.character then
    clear(snap)
    owner, spent = snap.character, false
  end
  if
    geometry.grounded(snap)
    or snap.root.AssemblyLinearVelocity.Y >= 0
    or (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) <= units.toWorld(1.5)
  then
    spent = false
  end
  if Mace.canUse(snap) and groundBreach(snap) then
    local chosen = target.mace(snap, snap.tool, true)
    if not chosen then
      clear(snap)
      return false
    end
    if not action or not action.ground then
      clear(snap)
      action = { character = snap.character, selection = snap.selection, tool = snap.tool, previous = snap.tool, at = snap.now, ground = true }
    end
    action.chosen, action.phase = chosen, "ground"
    return true
  end
  if action and action.ground then
    clear(snap)
  end
  if action and snap.now - action.at >= 3 then
    clear(snap)
    return false
  end
  if not Mace.canUse(snap) or not falling(snap) then
    clear(snap)
    return false
  end
  if action and action.selection ~= snap.selection then
    clear(snap)
    return false
  end
  if action and action.phase == "recover" then
    if action.confirmed or not geometry.maceReady(snap) then
      clear(snap)
      return false
    end
    -- Only wait for hit feedback; a missed swing is not a successful smash.
    if snap.now - action.at < 1 / 15 then
      return true
    end
    action.rejected = nil
    action.phase, action.swing = "fall", snap.character:GetAttribute("LocalAttackSwing")
  end
  if spent then
    clear(snap)
    return false
  end
  if native.blocked(snap) then
    return action ~= nil
  end
  if action then
    local nextTarget = target.mace(snap, action.tool)
    if not nextTarget then
      clear(snap)
      return false
    end
    action.chosen = nextTarget
    -- A swing animation is not proof of an attack from this mode.
  else
    local value, tool = opportunity(snap)
    if not value then
      return false
    end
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
        return false
      elseif ready == nil then
        return true
      end
    end
    action.phase = "equip"
  end
  if snap.character:GetAttribute("Gliding") == true or snap.player:GetAttribute("LocalGliding") == true then
    return true
  end
  if snap.tool ~= action.tool then
    if not native.equip(snap, action.tool) then
      return true
    end
  end
  action.phase = "fall"
  return true
end
function Mace.strike(snap)
  -- Contact can become valid between PreSimulation and PostSimulation.
  if not action and Mace.canUse(snap) and (groundBreach(snap) or geometry.maceReady(snap)) and not spent then
    Mace.prepare(snap)
  end
  if action and action.ground then
    if action.selection ~= snap.selection or not Mace.canUse(snap) or not groundBreach(snap) or snap.tool ~= action.tool then
      return
    end
    local chosen = target.mace(snap, action.tool, true)
    local direction = chosen and geometry.maceDirection(snap, chosen, action.tool)
    if direction and native.maceAttack(snap, chosen, direction) then
      action.chosen, action.at = chosen, snap.now
    end
    return
  end
  if
    not action
    or action.phase ~= "fall"
    or action.character ~= snap.character
    or action.selection ~= snap.selection
    or not Mace.canUse(snap)
    or snap.tool ~= action.tool
    or not geometry.maceReady(snap)
  then
    return
  end
  local chosen = target.mace(snap, action.tool, true)
  if not chosen then
    return
  end
  local direction = geometry.maceDirection(snap, chosen, action.tool)
  if direction and native.smash(snap, chosen, direction) then
    action.chosen, action.phase, action.at = chosen, "recover", snap.now
    action.swing = snap.character:GetAttribute("LocalAttackSwing")
    -- Native.face owns the visible hit pose; the submitted ray remains exact.
  end
end
function Mace.focus(snap)
  if not Mace.canUse(snap) or not geometry.maceReady(snap) or native.blocked(snap) or spent then
    return nil
  end
  local chosen = target.mace(snap, weapon(snap), true)
  if not chosen then
    return nil
  end
  local direction, point = geometry.maceDirection(snap, chosen, weapon(snap))
  if not direction then
    return nil
  end
  local value = table.clone(chosen)
  value.mace, value.point, value.direction = true, point, direction
  return value
end
-- A submitted ray owns a short visual rotation, independent of sword aim.
function Mace.aim(snap, direction)
  if not direction or direction.Magnitude < 0.001 then
    return false
  end
  visualAim = { character = snap.character, selection = snap.selection, direction = direction.Unit, untilAt = snap.now + 0.35 }
  return true
end
function Mace.renderAim(snap, dt)
  if native.renderAim(snap, dt, "mace") then
    windVisual, visualAim = nil, nil -- the actual hit pose supersedes the wind-use pose
    return true
  end
  if windVisual then
    local wind = windVisual
    if wind.camera ~= snap.camera or wind.character ~= snap.character or snap.now >= wind.deadline then
      finishWindAim()
      return true
    end
    wind.elapsed += math.clamp(dt or 1 / 60, 0, 0.05)
    local returning = wind.phase == "return"
    local alpha = math.clamp(wind.elapsed / (returning and 0.1 or 0.08), 0, 1)
    local eased = alpha * alpha * (3 - 2 * alpha)
    local rotation = returning and wind.down:Lerp(wind.original, eased) or wind.original:Lerp(wind.down, eased)
    -- Restore only rotation, never rewind camera position after the wind launch.
    snap.camera.CFrame = CFrame.new(snap.camera.CFrame.Position) * rotation
    if alpha >= 1 then
      if returning then
        finishWindAim()
      else
        wind.phase, wind.elapsed = "return", 0
      end
    end
    return true
  end
  local current = visualAim
  if not current then
    return false
  end
  if current.character ~= snap.character or current.selection ~= snap.selection or snap.now > current.untilAt then
    visualAim = nil
    return false
  end
  local frame, desired = snap.camera.CFrame, current.direction
  local angle = math.acos(math.clamp(frame.LookVector:Dot(desired), -1, 1))
  local step = math.min(angle, math.rad(1080) * math.clamp(dt or 1 / 60, 0, 1 / 30))
  if angle <= 1e-5 then
    visualAim = nil
    return true
  end
  local axis = frame.LookVector:Cross(desired)
  if axis.Magnitude < 1e-6 then
    axis = frame.UpVector
  end
  -- Keep the camera position unchanged; rotate at a bounded rate to the exact ray.
  snap.camera.CFrame = CFrame.new(frame.Position) * CFrame.fromAxisAngle(axis.Unit, step) * frame.Rotation
  if step >= angle - 1e-5 then
    visualAim = nil
  end
  return true
end
Mace.__contract = {
  provides = {
    "setup",
    "reset",
    "busy",
    "state",
    "canUse",
    "releaseAttack",
    "observe",
    "throwWind",
    "windBusy",
    "windStep",
    "inRange",
    "totemBlocked",
    "prepare",
    "strike",
    "focus",
    "aim",
    "renderAim",
    "confirmHit",
  },
  requires = {
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Target = "mcptarget",
    Inventory = "mcpinventory",
    Units = "mcpunits",
    Utils = "utils",
    Cycle = "mcpitemcycle",
  },
  requiresMethods = {
    Cycle = { "create", "step", "cancel" },
    Native = {
      "snapshot",
      "restore",
      "manualItem",
      "keep",
      "blocked",
      "find",
      "equip",
      "beginUse",
      "useState",
      "smash",
      "attackPending",
      "renderAim",
      "clearAim",
      "maceAttack",
    },
    Geometry = { "maceKind", "stats", "melee", "windCharge", "grounded", "maceReady", "maceDirection", "point" },
    Target = { "mace" },
    Inventory = { "manual", "slots", "chestplate", "equipChest", "cancelChest" },
    Units = { "toWorld" },
    Utils = { "getConfigValue" },
  },
}
return Mace
