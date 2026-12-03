-- [[ mcpmace ]]
--!optimize 2
local Mace = {}
local native, geometry, target, inventory, units, utils
local action, owner, spent = nil, nil, false
local windTool, windCount, windCharacter, windSelection
local cycle, spear
local windAction, visualAim, windVisual
function Mace.setup(deps)
  native, geometry, target, inventory, units, utils = deps.Native, deps.Geometry, deps.Target, deps.Inventory, deps.Units, deps.Utils
  cycle, spear = deps.Cycle, deps.Spear
  return true
end
local function enabled() return utils.getConfigValue("MCAutoMace") == true end
local function windSwapEnabled() return utils.getConfigValue("MCMaceWindSwap") == true end
local function clear(snap)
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
  if geometry.swordMode(snap) then
    return nil
  end -- held melee weapons retain their own input mode
  if geometry.stats(snap.tool).type == "spear" then
    return spear.mace(snap)
  end
  if snap.tool and geometry.stats(snap.tool).type == "mace" then
    return snap.tool
  end
  local preferred = windMace(snap)
  if preferred then
    return preferred
  end
  local slots = inventory.slots() or {}
  for slot = 1, 9 do
    local tool = slots[slot]
    if tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 and geometry.stats(tool).type == "mace" then
      return tool
    end
  end
  return nil
end
function Mace.releaseAttack()
  action, visualAim, windVisual = nil, nil, nil
  native.clearAim("mace")
end
function Mace.releaseAim()
  visualAim, windVisual = nil, nil
  native.clearAim("mace")
end
local function observeFall(snap)
  if owner ~= snap.character then
    owner, spent = snap.character, false
  elseif spent and not geometry.inWeb(snap) then
    local velocity = snap.root.AssemblyLinearVelocity.Y
    -- A web's zero velocity/fall-distance reset is not another fall.
    if geometry.grounded(snap) and math.abs(velocity) < 0.1 or velocity > 0.1 and (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) <= 0 then
      spent = false
    end
  end
end
function Mace.canUse(snap)
  observeFall(snap)
  return enabled()
    and not inventory.manual()
    and weapon(snap) ~= nil
    and not geometry.grounded(snap)
    and snap.root.AssemblyLinearVelocity.Y < 0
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
  if snap.tool and snap.tool:GetAttribute("ClassItem") == "Pearl" then
    windAction.previous = weapon(snap) or snap.tool
  end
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
  if current.phase == "restore" and snap.tool ~= nil and snap.tool ~= current.tool then
    windAction = nil
    return true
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
  if geometry.grounded(snap) or snap.root.AssemblyLinearVelocity.Y >= 0 then
    spent = false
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
local function opportunity(snap)
  if not Mace.canUse(snap) or spent or native.blocked(snap) then
    return nil
  end
  local tool = weapon(snap)
  local value = target.mace(snap, tool, true)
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
    return target.mace(snap, action.tool, true) ~= nil
  end
  if opportunity(snap) then
    return true
  end
  local swing = tonumber(snap.character:GetAttribute("LocalAttackSwing")) or -math.huge
  return snap.now - swing >= 0.2 and target.mace(snap, weapon(snap), true) ~= nil
end
function Mace.confirmHit(snap, blocked, value, operation)
  if action and action.phase == "recover" and snap and action.character == snap.character and action.selection == snap.selection then
    -- Early native clicks may still be awaiting feedback when the legal-contact
    -- retry is submitted. Accept feedback from this approach, not a previous one.
    if operation and operation.at < (action.startedAt or action.at) then
      return false
    end
    if value and action.chosen.character ~= value.character then
      return false
    end
    action.confirmed = not blocked
    action.rejected = blocked == true
    return true
  end
  return false
end
function Mace.prepare(snap)
  observeFall(snap)
  if action and snap.now - action.at >= 3 then
    clear(snap)
    return false
  end
  if not Mace.canUse(snap) then
    clear(snap)
    return false
  end
  if action and action.selection ~= snap.selection then
    clear(snap)
    return false
  end
  if action and action.phase == "recover" then
    if action.confirmed then
      clear(snap)
      return false
    end
    -- Only wait for hit feedback; a missed swing is not a successful smash.
    if snap.now - action.at < 1 / 15 then
      return true
    end
    clear(snap)
    return false
  end
  if spent then
    clear(snap)
    return false
  end
  if native.blocked(snap) then
    return action ~= nil
  end
  if action then
    local nextTarget = target.mace(snap, action.tool, true)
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
      startedAt = snap.now,
      phase = "equip",
      swing = snap.character:GetAttribute("LocalAttackSwing"),
    }
  end
  if geometry.gliding(snap) then
    action.phase = "glide"
    if not action.glideStopAt and native.stopGlide(snap) then
      action.glideStopAt = snap.now
    end
    return true
  end
  action.phase = "fall"
  return true
end
function Mace.strike(snap)
  -- Contact can become valid between PreSimulation and PostSimulation.
  if not action and Mace.canUse(snap) and not spent then
    Mace.prepare(snap)
  end
  if
    not action
    or action.phase ~= "fall"
    or action.character ~= snap.character
    or action.selection ~= snap.selection
    or not Mace.canUse(snap)
    or spent
    or geometry.gliding(snap)
  then
    return
  end
  local chosen = target.mace(snap, action.tool, true)
  if geometry.blocking((chosen or action.chosen).character) and native.find(snap, "axe", true) then
    return
  end
  local direction = chosen and geometry.maceDirection(snap, chosen, action.tool)
  local sent, operation
  -- Revalidate contact after the glide stops, then swap immediately before the click.
  if direction and native.equip(snap, action.tool) and snap.tool == action.tool then
    direction = geometry.maceDirection(snap, chosen, action.tool)
  else
    return
  end
  if direction then
    sent, operation = native.smash(snap, chosen, direction)
  end
  if operation then
    spent = true
    local engaged = target.engage(snap, chosen, "mace")
    if engaged then
      chosen = engaged
    end
    action.operation = operation
    action.chosen, action.phase, action.at = chosen, "recover", snap.now
    action.swing = snap.character:GetAttribute("LocalAttackSwing")
    -- Native.face owns the visible hit pose; the submitted ray remains exact.
    return true, operation
  end
end
function Mace.focus(snap)
  if not Mace.canUse(snap) or spent or native.blocked(snap) then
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
    "releaseAim",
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
    Spear = "mcpspear",
  },
  requiresMethods = {
    Cycle = { "create", "step", "cancel" },
    Spear = { "mace" },
    Native = {
      "snapshot",
      "stopGlide",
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
    },
    Geometry = { "inWeb", "grounded", "gliding", "maceKind", "stats", "melee", "windCharge", "maceDirection", "point", "swordMode", "blocking" },
    Target = { "mace", "engage" },
    Inventory = { "manual", "slots" },
    Units = { "toWorld" },
    Utils = { "getConfigValue" },
  },
}
return Mace
