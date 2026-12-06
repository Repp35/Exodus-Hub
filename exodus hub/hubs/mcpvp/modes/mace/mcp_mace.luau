-- [[ mcpmace ]]
--!optimize 2
local Mace = {}
local native, geometry, target, inventory, units, utils
local action, owner, spent = nil, nil, false
local ascent, lastHeight
local cycle, spear
local windAction, visualAim, windVisual
-- Source: SrcDump__Kit_PVP_FFA_1, VoxelCombatClient__LocalScript_0176.lua:1495
-- rejects LocalFallDistance < 5.6000000000000005; VoxelWeapons.Block = 3.2.
-- This is the client-known smash threshold (1.75 blocks), not server validation.
-- Gate the equip as well as the click so ordinary sword critical jumps stay sword attacks.
local MIN_SMASH_FALL_BLOCKS = 1.75
local ATTACK_INTERVAL = 1 / 15
Mace.__config = {
  schema = { MCMaceCombo = "boolean" },
  defaults = { MCMaceCombo = true },
}
function Mace.setup(deps)
  native, geometry, target, inventory, units, utils = deps.Native, deps.Geometry, deps.Target, deps.Inventory, deps.Units, deps.Utils
  cycle, spear = deps.Cycle, deps.Spear
  return true
end
local function enabled() return utils.getConfigValue("MCAutoMace") == true end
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
end
function Mace.interrupt()
  finishWindAim()
  if windAction and windAction.phase ~= "landing" then
    cycle.cancel(windAction, nil, "manual_override")
    windAction = nil
  end
  visualAim = nil
  clear(nil)
end
function Mace.busy() return action ~= nil end
function Mace.state() return action and action.phase or "idle" end
local function windMace(snap)
  local slots = inventory.slots() or {}
  for slot = 1, 36 do
    local tool = slots[slot]
    if tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 and geometry.maceKind(tool) == "wind" then
      return tool
    end
  end
  return nil
end
local function weapon(snap)
  if geometry.stats(snap.tool).type == "spear" then
    local preferred = spear.mace(snap)
    if preferred then
      return preferred
    end
  end
  if snap.tool and geometry.stats(snap.tool).type == "mace" then
    return snap.tool
  end
  local preferred = windMace(snap)
  if preferred then
    return preferred
  end
  local slots = inventory.slots() or {}
  for slot = 1, 36 do
    local tool = slots[slot]
    if tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 and geometry.stats(tool).type == "mace" then
      return tool
    end
  end
  return nil
end
local function opener(snap, value, final)
  local slots, items, seen = inventory.slots() or {}, {}, {}
  local function add(item)
    if item and item.Parent and not seen[item] then
      items[#items + 1], seen[item] = item, true
    end
  end
  for slot = 1, 36 do
    add(slots[slot])
  end
  -- The native slot cache can omit a reserve tool. Inspect actual owned
  -- tools as well, instead of silently running Wind-only in that case.
  for _, parent in ipairs({ snap.character, snap.player:FindFirstChild("Backpack") }) do
    for _, item in ipairs(parent and parent:GetChildren() or {}) do
      if item:IsA("Tool") then
        add(item)
      end
    end
  end
  if geometry.shieldBlocks(snap, value) then
    for _, item in ipairs(items) do
      if item and item.Parent and geometry.stats(item).type == "axe" and geometry.direction(snap, value, item) then
        return item, windMace(snap) or final, "shield"
      end
    end
    return nil
  end
  if utils.getConfigValue("MCMaceCombo") ~= true then
    return nil
  end
  local breach, wind
  for _, item in ipairs(items) do
    if item and item.Parent and (tonumber(item:GetAttribute("Count")) or 1) > 0 and geometry.stats(item).type == "mace" then
      if (tonumber(item:GetAttribute("Breach")) or 0) > 0 then
        breach = breach or item
      end
      if (tonumber(item:GetAttribute("WindBurst")) or 0) > 0 then
        wind = wind or item
      end
    end
  end
  if not breach or not wind or breach == wind then
    return nil
  end
  -- Queue the real Breach first. A speculative landing/second-hit forecast
  -- must never silently replace the enabled combo with one Wind strike.
  return breach, wind, "mace"
end
local function recoverFirst(snap)
  action.operation, action.phase = action.firstOperation, "recover"
  action.firstOperation = nil
  spent, ascent = true, nil
  return true
end
local function firstSucceeded()
  if not action or not action.firstOperation then
    return false
  end
  local status = action.firstOperation.status
  if status == "confirmed" then
    action.firstSucceeded = true
  elseif status == "pending" and action.firstHealth and action.chosen.humanoid.Health < action.firstHealth then
    -- Health replication can precede HitConfirm. Keep its pending operation
    -- in the native feedback queue so that late feedback cannot confirm Wind.
    action.firstSucceeded = true
  end
  return action.firstSucceeded == true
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
  local height = snap.root.Position.Y
  if owner ~= snap.character then
    owner, spent, ascent, lastHeight = snap.character, false, nil, height
    return
  end
  local previousHeight = lastHeight
  lastHeight = height
  if not spent then
    return
  end
  if geometry.inWeb(snap) or geometry.grounded(snap) or snap.humanoid.Sit or snap.humanoid.PlatformStand then
    ascent = nil
    return
  end
  local velocity = snap.root.AssemblyLinearVelocity.Y
  local margin = units.toWorld(1 / 32)
  if velocity > margin or previousHeight and height > previousHeight + margin then
    ascent = ascent or { base = previousHeight or height, peak = height }
    ascent.peak = math.max(ascent.peak, height)
  elseif velocity < -margin and ascent and ascent.peak - ascent.base >= margin and ascent.peak - height >= margin then
    -- Only an observed rise followed by descent starts another attempt.
    spent, ascent = false, nil
  end
end
function Mace.noteAttack(snap)
  observeFall(snap)
  if native.blocked(snap) or geometry.stats(snap.tool).type ~= "mace" or geometry.grounded(snap) or snap.root.AssemblyLinearVelocity.Y >= 0 then
    return false
  end
  spent, ascent = true, nil
  return true
end
function Mace.canUse(snap)
  observeFall(snap)
  local followupReady = action and action.firstOperation ~= nil and action.operation == nil
  return enabled()
    and (not spent or followupReady)
    and not inventory.manual()
    and (followupReady and action.tool.Parent ~= nil or not followupReady and weapon(snap) ~= nil)
    and not geometry.grounded(snap)
    and snap.root.AssemblyLinearVelocity.Y < 0
    and (followupReady or (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) >= units.toWorld(MIN_SMASH_FALL_BLOCKS))
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
end
function Mace.throwWind(snap, deadline)
  if windAction or action or inventory.manual() or native.blocked(snap) then
    return false
  end
  local tool = native.find(snap, "WindCharge", true)
  if not tool or not native.canUse(snap, tool) then
    return false
  end
  local window = math.min(0.4, math.max(0, (deadline or snap.now + 0.4) - snap.now))
  local landing = geometry.windLanding(snap, window)
  if landing == nil then
    return false
  end
  windAction = cycle.create(snap, "wind", tool)
  -- Wind is a selected item, not a temporary path back to a mace.
  windAction.previous = tool
  windAction.equipDeadline = snap.now + window
  if landing > 0 then
    windAction.phase, windAction.landDeadline = "landing", snap.now + window
  end
  Mace.windStep(snap)
  return true
end
function Mace.windBusy() return windAction ~= nil end
function Mace.windWaiting() return windAction ~= nil and windAction.phase == "landing" end
function Mace.windStep(snap)
  local current = windAction
  if not current then
    return false
  end
  if current.phase == "landing" then
    if
      snap.now >= current.landDeadline
      or current.character ~= snap.character
      or current.selection ~= snap.selection
      or inventory.manual()
      or (current.tool.Parent ~= snap.character and current.tool.Parent ~= snap.player:FindFirstChild("Backpack"))
      or (tonumber(current.tool:GetAttribute("Count")) or 1) <= 0
    then
      cycle.cancel(current, nil, "landing_cancelled")
      windAction = nil
      return false
    end
    if geometry.windLanding(snap, 0) ~= 0 then
      if snap.now >= (current.recheckAt or 0) then
        current.recheckAt = snap.now + 0.05
        if geometry.windLanding(snap, current.landDeadline - snap.now) == nil then
          cycle.cancel(current, nil, "landing_lost")
          windAction = nil
        end
      end
      return false
    end
    current.phase = "equip"
  end
  if current.phase == "confirm" then
    local result = native.useState(snap, current)
    if result ~= nil then
      current.confirmed = result
      current.phase, current.restoreAt = "restore", snap.now
    end
  end
  if current.phase == "restore" and snap.tool ~= nil and snap.tool ~= current.tool then
    windAction = nil
    return true
  end
  local before = current.phase
  if current.phase == "restore" and (not current.tool.Parent or (tonumber(current.tool:GetAttribute("Count")) or 1) <= 0) then
    current.previous = nil
  end
  local done = cycle.step(current, snap, Vector3.new(0, -1, 0), true)
  if done then
    if current.confirmed and current.selection == snap.selection and snap.tool == current.previous then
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
  observeFall(snap)
  return false
end
local function opportunity(snap)
  if not Mace.canUse(snap) or spent and not (action and action.firstOperation) or native.blocked(snap) then
    return nil
  end
  local tool = weapon(snap)
  local cached = snap.maceOpportunity
  if cached and cached.tool == tool and cached.position == snap.root.Position then
    return cached.value, tool
  end
  local value = target.mace(snap, tool, true)
  snap.maceOpportunity = { tool = tool, value = value, position = snap.root.Position }
  return value, tool
end
function Mace.inRange(snap) return action ~= nil or opportunity(snap) ~= nil end
function Mace.totemBlocked(snap)
  if action and action.phase == "recover" and action.character == snap.character and action.selection == snap.selection then
    return true
  end
  if not Mace.canUse(snap) then
    return false
  end
  if action and action.selection == snap.selection then
    return target.mace(snap, action.tool, true) ~= nil
  end
  if opportunity(snap) then
    return true
  end
  local swing = tonumber(snap.character:GetAttribute("LocalAttackSwing")) or -math.huge
  return snap.now - swing >= 0.2 and target.mace(snap, weapon(snap), true) ~= nil
end
function Mace.confirmHit(snap, blocked, value, operation)
  if action and snap and action.character == snap.character and action.selection == snap.selection then
    if operation and operation == action.firstOperation then
      if action.firstKind == "mace" and not blocked and operation.status == "confirmed" and Mace.prepare(snap) then
        Mace.strike(snap)
      end
      return true
    end
    if action.phase ~= "recover" then
      return false
    end
    -- Only feedback attributed to this submitted click can confirm the smash.
    if operation ~= action.operation then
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
  if not enabled() or inventory.manual() or action and (action.character ~= snap.character or action.selection ~= snap.selection) then
    clear(snap)
    return false
  end
  if action and action.firstOperation then
    native.attackPending(snap)
    local succeeded = action.firstKind == "mace" and firstSucceeded()
    -- Equipping the confirmed follow-up does not require another falling
    -- frame, contact ray or cooldown. Only the next strike has those gates.
    if succeeded and not native.blocked(snap) and snap.tool ~= action.tool then
      native.equipCombat(snap, action.tool)
    end
    if
      utils.getConfigValue("MCMaceCombo") ~= true and action.firstKind == "mace"
      or geometry.grounded(snap)
      or not action.tool.Parent
      or not action.chosen.character.Parent
      or not action.chosen.root.Parent
      or snap.humanoid.Sit
      or snap.humanoid.PlatformStand
    then
      return recoverFirst(snap)
    end
    if native.blocked(snap) then
      return true
    end
    local readyToSwap
    if action.firstKind == "mace" then
      local status = action.firstOperation.status
      if not succeeded and status == "pending" then
        return true
      end
      if not succeeded then
        return recoverFirst(snap)
      end
      readyToSwap = true
    else
      readyToSwap = snap.now >= action.firstAt + ATTACK_INTERVAL - 1 / 60
    end
    if readyToSwap and snap.tool ~= action.tool then
      native.equipCombat(snap, action.tool)
    end
    action.phase = "fall"
    return true
  end
  if action and action.phase == "recover" then
    -- Landing or leaving reach does not acknowledge the submitted click.
    native.attackPending(snap)
    if action.operation.status == "pending" then
      return true
    end
    clear(snap)
    return false
  end
  if not Mace.canUse(snap) or action and snap.now - action.startedAt >= 3 then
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
    local nextTarget = action.chosen
    local held = action.firstTool or action.tool
    if not nextTarget or not nextTarget.character.Parent or nextTarget.humanoid.Health <= 0 or not geometry.maceDirection(snap, nextTarget, held) then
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
    local first, final, kind = opener(snap, value, tool)
    action = {
      firstTool = first,
      firstKind = kind,
      character = snap.character,
      chosen = value,
      tool = final or tool,
      previous = snap.tool,
      selection = snap.selection,
      at = snap.now,
      startedAt = snap.now,
      phase = "equip",
      swing = snap.character:GetAttribute("LocalAttackSwing"),
    }
  end
  -- A legal contact claims the mace before glide shutdown or native input.
  action.phase = "equip"
  local held = action.firstTool or action.tool
  if not native.equipCombat(snap, held) or snap.character:FindFirstChildOfClass("Tool") ~= held then
    return true
  end
  snap.tool = held
  if windAction and not windAction.requestAt and windAction.phase ~= "landing" then
    -- A queued wind must not run after the contact that took its place.
    cycle.cancel(windAction, nil, "mace_contact")
    windAction = nil
  end
  if geometry.gliding(snap) then
    -- Stop flight without waiting for a server acknowledgement to click.
    -- performAttack itself has no glide gate; only the native auto helper does.
    if not action.glideStopAt and native.stopGlide(snap) then
      action.glideStopAt = snap.now
    end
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
    or spent and not action.firstOperation
  then
    return
  end
  local chosen = action.chosen
  if not chosen or not geometry.allowed(chosen.character) or chosen.humanoid.Health <= 0 then
    return
  end
  -- Send the opener once. The two-mace combo uses the hit confirmation to
  -- unlock Wind, and the native attack function owns the input cooldown.
  if action.firstTool then
    if action.firstKind == "mace" and utils.getConfigValue("MCMaceCombo") ~= true then
      action.firstTool = nil
    elseif action.firstKind == "shield" and not geometry.shieldBlocks(snap, chosen) then
      action.firstTool = nil
    else
      local tool = action.firstTool
      local direction = action.firstKind == "shield" and geometry.direction(snap, chosen, tool) or geometry.maceDirection(snap, chosen, tool)
      if not direction or not native.equipCombat(snap, tool) then
        return
      end
      local sent, first
      local healthBefore = chosen.humanoid.Health
      if action.firstKind == "shield" then
        sent, first = native.breakShield(snap, chosen)
      else
        sent, first = native.smash(snap, chosen, direction)
      end
      if first then
        action.firstOperation, action.firstAt, action.firstTool = first, first.requestAt or snap.now, nil
        action.firstHealth = healthBefore
        action.chosen = target.engage(snap, chosen, "mace") or chosen
        spent, ascent = true, nil
      end
      return
    end
  end
  if action.firstOperation then
    if action.firstKind == "mace" then
      if not firstSucceeded() then
        return
      end
    elseif snap.now - action.firstAt < ATTACK_INTERVAL then
      return
    end
  end
  local direction = geometry.maceDirection(snap, chosen, action.tool)
  local sent, operation
  if direction and native.equipCombat(snap, action.tool) and snap.tool == action.tool then
    direction = geometry.maceDirection(snap, chosen, action.tool)
  else
    return
  end
  if direction then
    sent, operation = native.smash(snap, chosen, direction)
  end
  if operation then
    -- Submission spends this fall even when feedback rejects or times out.
    spent, ascent = true, nil
    local engaged = target.engage(snap, chosen, "mace")
    if engaged then
      chosen = engaged
    end
    action.operation, action.firstOperation = operation, nil
    action.chosen, action.phase, action.at = chosen, "recover", snap.now
    action.swing = snap.character:GetAttribute("LocalAttackSwing")
    -- Native.face owns the visible hit pose; the submitted ray remains exact.
    return true, operation
  end
end
function Mace.focus(snap)
  if not Mace.canUse(snap) or spent and not (action and action.firstOperation) or native.blocked(snap) then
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
    "noteAttack",
    "throwWind",
    "windBusy",
    "windWaiting",
    "interrupt",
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
      "canUse",
      "equip",
      "equipCombat",
      "charge",
      "breakShield",
      "beginUse",
      "useState",
      "smash",
      "attackPending",
      "renderAim",
      "clearAim",
    },
    Geometry = {
      "inWeb",
      "grounded",
      "gliding",
      "maceKind",
      "stats",
      "melee",
      "windCharge",
      "windLanding",
      "maceDirection",
      "point",
      "swordMode",
      "blocking",
      "direction",
      "shieldBlocks",
      "allowed",
      "eye",
    },
    Target = { "mace", "engage" },
    Inventory = { "manual", "slots" },
    Units = { "toWorld" },
    Utils = { "getConfigValue" },
  },
}
return Mace
