-- [[ mcpmace ]]
--!optimize 2
local Mace = {}
local native, geometry, target, inventory, units, utils
local action, owner, spent = nil, nil, false
local windTool, windCount, windCharacter, windSelection
local cycle
local windAction, visualAim, windVisual
local landing
local comboTarget, comboTool
function Mace.setComboTarget(value, tool)
  comboTarget, comboTool = value, tool
end
local function choose(snap, tool, immediate, horizon)
  if comboTarget then
    if not immediate or geometry.maceDirection(snap, comboTarget, tool) then
      return comboTarget
    end
    return nil
  end
  return target.mace(snap, tool, immediate, horizon)
end
function Mace.setup(deps)
  native, geometry, target, inventory, units, utils = deps.Native, deps.Geometry, deps.Target, deps.Inventory, deps.Units, deps.Utils
  cycle = deps.Cycle
  return true
end
local function enabled() return comboTarget ~= nil or utils.getConfigValue("MCAutoMace") == true end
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
  comboTarget, comboTool = nil, nil
  landing = nil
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
function Mace.busy() return action ~= nil or landing ~= nil end
function Mace.state() return action and action.phase or landing and "glide" or "idle" end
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
  if comboTool and comboTool.Parent then
    return comboTool
  end
  if geometry.swordMode(snap) then
    return nil
  end -- a held sword/axe always owns its mode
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
  spent = false
  native.clearAim("mace")
end
function Mace.releaseAim()
  visualAim, windVisual = nil, nil
  native.clearAim("mace")
end
function Mace.canUse(snap)
  return enabled()
    and not inventory.manual()
    and weapon(snap) ~= nil
    and snap.character:GetAttribute("Gliding") ~= true
    and snap.player:GetAttribute("LocalGliding") ~= true
    and not geometry.grounded(snap)
    and snap.root.AssemblyLinearVelocity.Y < 0
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
end
function Mace.prepareLanding(snap)
  if comboTarget then
    return false
  end
  if
    landing
    and (
      not enabled()
      or landing.character ~= snap.character
      or landing.selection ~= snap.selection
      or snap.now >= landing.deadline
      or geometry.grounded(snap)
      or inventory.manual()
    )
  then
    landing = nil
  end
  if landing then
    if snap.character:GetAttribute("Gliding") == true or snap.player:GetAttribute("LocalGliding") == true then
      return true
    end
    if not native.equip(snap, landing.tool) then
      return true
    end
    native.keep(landing.tool)
    if snap.root.AssemblyLinearVelocity.Y >= 0 then
      return true
    end
    landing = nil
    return false
  end
  if
    not enabled()
    or inventory.manual()
    or native.blocked(snap)
    or geometry.grounded(snap)
    or snap.humanoid.Sit
    or snap.humanoid.PlatformStand
    or snap.character:GetAttribute("Gliding") ~= true and snap.player:GetAttribute("LocalGliding") ~= true
  then
    return false
  end
  local tool = snap.tool and geometry.stats(snap.tool).type == "mace" and snap.tool or windMace(snap) or native.find(snap, "mace", true)
  if not tool then
    return false
  end
  local ok, ping = pcall(snap.player.GetNetworkPing, snap.player)
  local horizon = math.clamp(ok and type(ping) == "number" and ping * 2 + 0.1 or 0.2, 0.1, 0.35)
  local chosen = choose(snap, tool, false, horizon)
  if not chosen then
    return false
  end
  local gap = chosen.root.Position - snap.root.Position
  local closing = snap.root.AssemblyLinearVelocity - chosen.root.AssemblyLinearVelocity
  if gap:Dot(closing) <= 0 and not geometry.maceDirection(snap, chosen, tool) then
    return false
  end
  if not native.stopGlide(snap) then
    return false
  end
  landing = { character = snap.character, selection = snap.selection, tool = tool, deadline = snap.now + 1.5 }
  return true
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
  local tool = weapon(snap)
  local value = choose(snap, tool, false)
  return value, tool
end
function Mace.inRange(snap) return action ~= nil or opportunity(snap) ~= nil end
function Mace.totemBlocked(snap)
  if landing then
    return true
  end
  if not Mace.canUse(snap) then
    return false
  end
  if action and action.selection == snap.selection then
    if action.phase == "recover" then
      return false
    end
    return falling(snap) and choose(snap, action.tool, false) ~= nil
  end
  if opportunity(snap) then
    return true
  end
  if not falling(snap) or not geometry.maceReady(snap) then
    return false
  end
  local swing = tonumber(snap.character:GetAttribute("LocalAttackSwing")) or -math.huge
  return snap.now - swing >= 0.2 and choose(snap, weapon(snap), true) ~= nil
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
  if geometry.grounded(snap) or snap.root.AssemblyLinearVelocity.Y >= 0 then
    spent = false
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
    local nextTarget = choose(snap, action.tool, false)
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
  if not action and Mace.canUse(snap) and geometry.maceReady(snap) and not spent then
    Mace.prepare(snap)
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
  local chosen = choose(snap, action.tool, true)
  if geometry.blocking((chosen or action.chosen).character) and native.find(snap, "axe") then
    return
  end
  local direction, lead
  if chosen then
    direction = geometry.maceDirection(snap, chosen, action.tool)
  elseif action.chosen then
    -- Native performAttack accepts a mace click before smash eligibility. Only
    -- anticipate an approaching contact inside its 15 Hz submission window.
    for _, seconds in ipairs({ 1 / 60, 1 / 30, 0.05, 1 / 15 }) do
      direction = geometry.maceDirection(snap, action.chosen, action.tool, seconds)
      if direction then
        chosen, lead = action.chosen, seconds
        break
      end
    end
  end
  local sent, operation
  if direction then
    sent, operation = native.smash(snap, chosen, direction, lead)
  end
  if sent then
    action.operation = operation
    action.chosen, action.phase, action.at = chosen, "recover", snap.now
    action.swing = snap.character:GetAttribute("LocalAttackSwing")
    -- Native.face owns the visible hit pose; the submitted ray remains exact.
    return true, operation
  end
end
function Mace.focus(snap)
  if not Mace.canUse(snap) or not geometry.maceReady(snap) or native.blocked(snap) or spent then
    return nil
  end
  local chosen = choose(snap, weapon(snap), true)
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
    "setComboTarget",
    "setup",
    "reset",
    "busy",
    "state",
    "canUse",
    "prepareLanding",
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
  },
  requiresMethods = {
    Cycle = { "create", "step", "cancel" },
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
    Geometry = { "maceKind", "stats", "melee", "windCharge", "grounded", "maceReady", "maceDirection", "point", "swordMode", "blocking" },
    Target = { "mace" },
    Inventory = { "manual", "slots" },
    Units = { "toWorld" },
    Utils = { "getConfigValue" },
  },
}
return Mace
