-- [[ mcpmace ]]
--!optimize 2
local Mace = {}
local aerial, native, geometry, units, shield, utils, options, scope, target
local pending, paused, spent = nil, false, false
local focus, focusOwner, sourceAt, other, otherAt, observedAt = nil, nil, -math.huge, nil, nil, 0
local serial, result, message = 0, nil, "Pronto"
local manualHit, motion
Mace.__config = {
  schema = {
    MCAutoMace = "boolean",
    MCMaceCone = "rate",
    MCMaceChaseMargin = "rate",
    MCMaceSwapLead = "rate",
    MCMaceShieldGap = "rate",
    MCMaceAimSpeed = "rate",
    MCMaceAimMode = "text",
    MCMaceHead = "boolean",
  },
  defaults = {
    MCAutoMace = true,
    MCMaceCone = 35,
    MCMaceChaseMargin = 20,
    MCMaceSwapLead = 0.18,
    MCMaceShieldGap = 0.07,
    MCMaceAimSpeed = 900,
    MCMaceAimMode = "auto",
    MCMaceHead = true,
  },
  legacy = { "MCMaceHitMargin" },
  constraints = {
    MCMaceCone = { min = 5, max = 75 },
    MCMaceChaseMargin = { min = 4, max = 64 },
    MCMaceSwapLead = { min = 0.05, max = 0.5 },
    MCMaceShieldGap = { min = 1 / 15, max = 0.3 },
    MCMaceAimSpeed = { min = 90, max = 1800 },
    MCMaceAimMode = { choices = { "assist", "auto" } },
  },
}
local function get(key) return utils.getConfigValue(key) end
local function releasePending(snap, keepWeapon)
  local action = pending
  pending = nil
  if not action then
    return
  end
  shield.reset()
  aerial.release()
  if not keepWeapon and snap and snap.character == action.character and action.previous then
    local held = snap.character:FindFirstChildOfClass("Tool")
    if
      held == action.tool or held and (held:GetAttribute("ClassItem") == "SwapChestplate" or action.shieldAttempted and geometry.stats(held).type == "axe")
    then
      native.restore(snap, action.previous, true)
    end
  end
end
local function finish(snap, hit, launched, reason)
  serial += 1
  result = { serial = serial, hit = hit == true, launched = launched == true, target = pending and pending.target, at = snap and snap.now or os.clock() }
  result.attackAt = pending and pending.attackAt
  result.reason = reason
  message = reason or (hit and "Acertou" or "Errou — reinicie")
  if not hit and snap then
    target.abandon(snap)
  end
  if hit and pending and snap then
    target.remember(snap, pending.target)
  end
  releasePending(snap, hit and pending and pending.requested)
  spent = not launched
end
function Mace.setup(deps)
  aerial, native, geometry, units, shield, utils, options = deps.Aerial, deps.Native, deps.Geometry, deps.Units, deps.Shield, deps.Utils, deps.Options
  target = deps.Target
  scope = deps.Lifetime.scope()
  scope.add(options.observe({ "MCAutoMace" }, function()
    if not pending or not pending.requested then
      Mace.reset(false)
    end
  end))
  return true
end
function Mace.reset(pause)
  if pending then
    releasePending(native.snapshot())
  end
  spent, paused, manualHit, motion = false, pause == true, nil, nil
  focus, focusOwner, sourceAt, other, otherAt, observedAt = nil, nil, -math.huge, nil, nil, 0
  message = pause and "Parado" or "Pronto"
  shield.reset()
  aerial.release()
end
function Mace.resume()
  paused, spent, message = false, false, "Pronto"
end
function Mace.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  Mace.reset(true)
end
function Mace.busy() return pending ~= nil end
function Mace.confirming() return pending ~= nil and pending.phase == "confirm" end
function Mace.suspended() return paused end
function Mace.outcome() return result end
function Mace.status() return message end
local function velocity(snap)
  local reported = snap.root.AssemblyLinearVelocity
  if reported.Magnitude > 0.1 then
    return reported
  end
  return motion and motion.character == snap.character and snap.now - motion.at < 0.12 and motion.velocity or reported
end
function Mace.observe(snap, automaticAim)
  local position, reported = snap.root.Position, snap.root.AssemblyLinearVelocity
  local teleport = snap.character:GetAttribute("PearlTeleportAt")
  local epoch = snap.character:GetAttribute("MovementCorrectionEpoch")
  if not motion or motion.character ~= snap.character or motion.teleport ~= teleport or motion.epoch ~= epoch then
    motion = { character = snap.character, position = position, at = snap.now, velocity = reported, teleport = teleport, epoch = epoch }
  else
    local elapsed = snap.now - motion.at
    local offset = position - motion.position
    if elapsed >= 0.01 and (offset.Magnitude > 0.001 or reported.Magnitude > 0.1 or elapsed > 0.1) then
      local observed = offset / elapsed
      motion.velocity = reported.Magnitude > 0.1 and reported or observed.Magnitude < units.toWorld(160) and observed or Vector3.zero
      motion.position, motion.at = position, snap.now
    end
  end
  if manualHit then
    if manualHit.character ~= snap.character or snap.now - manualHit.at > 0.8 then
      manualHit = nil
    else
      serial += 1
      result = {
        serial = serial,
        hit = true,
        launched = units.toBlocks(velocity(snap).Y) > 1,
        target = manualHit.target,
        at = snap.now,
        attackAt = manualHit.attackAt,
      }
      if manualHit.target then
        target.remember(snap, manualHit.target)
      end
      spent = false
      manualHit = nil
    end
  end
  if snap.now < observedAt then
    return
  end
  observedAt = snap.now + 0.08
  if focusOwner ~= snap.character then
    focusOwner, focus, sourceAt = snap.character, nil, -math.huge
  end
  local current = pending and aerial.target(snap, pending.target.player, math.huge) or focus and aerial.target(snap, focus.player, math.huge)
  if current and not aerial.feasible(snap, current) then
    current = nil
  end
  if not automaticAim and not pending and not geometry.grounded(snap) and velocity(snap).Y < 0 then
    local limit = get("MCMaceChaseMargin") + 3
    if current and current.root.Position.Y < snap.root.Position.Y and aerial.horizontal(snap, current) <= limit then
      focus = current
    else
      focus = aerial.nearest(snap, limit)
    end
    other, otherAt = nil, nil
    return
  end
  local recent = get("MCMaceRecent") and target.recent(snap, get("MCMaceMemory")) or nil
  if not current then
    current = recent and aerial.target(snap, recent.player, math.huge) or nil
    if not aerial.feasible(snap, current) then
      current = aerial.choose(snap, math.huge, get("MCMaceCone"))
    end
    other, otherAt = nil, nil
  elseif not automaticAim and geometry.grounded(snap) and aerial.horizontal(snap, current) > get("MCMaceChaseMargin") then
    local nearer = aerial.choose(snap, math.huge, get("MCMaceCone"))
    if nearer and aerial.horizontal(snap, nearer) < aerial.horizontal(snap, current) then
      current = nearer
    end
  end
  if not current then
    focus = nil
    return
  end
  focus = current
  local point, visible = snap.camera:WorldToViewportPoint(current.root.Position)
  local chosen = aerial.choose(snap, math.huge, 25, nil, nil, true)
  if not automaticAim and not pending and get("MCMaceRetarget") and chosen and chosen.character ~= current.character and (not visible or point.Z <= 0) then
    if other ~= chosen.character then
      other, otherAt = chosen.character, snap.now
    elseif snap.now - otherAt >= get("MCMaceSwitchDelay") then
      focus, other, otherAt = chosen, nil, nil
    end
  else
    other, otherAt = nil, nil
  end
end
function Mace.selected(snap)
  local selected = pending and pending.target or focus
  local value = selected and aerial.target(snap, selected.player, math.huge) or nil
  return aerial.feasible(snap, value) and value or nil
end
function Mace.lock(snap, value)
  if value then
    if pending and pending.phase ~= "confirm" and pending.target.character ~= value.character then
      releasePending(snap)
    end
    focus, focusOwner, other, otherAt = value, snap.character, nil, nil
  end
end
function Mace.feedback(kind, value, target, serial, magnitude)
  if (kind == "ApplyImpulse" or kind == "ApplyKnockback") and typeof(value) == "Vector3" then
    local snap = native.snapshot()
    if
      snap
      and (target == nil or target == snap.character)
      and pending
      and pending.phase == "confirm"
      and kind == "ApplyImpulse"
      and value.Y > 0
      and (tonumber(pending.tool:GetAttribute("WindBurst")) or 0) > 0
    then
      pending.impulse = true
      pending.impulseAt = snap.now
      pending.impulseVector = value
    end
    return
  end
  if kind ~= "HitConfirm" then
    return
  end
  if pending and pending.phase == "confirm" then
    if not value then
      pending.confirmed = true
    end
    return
  end
  -- VoxelCombatClient also performs native touch/gamepad mace swings.
  -- Its HitConfirm second argument suppresses the hit indicator; the third
  -- chooses the indicator color, so neither identifies an opponent.
  if value then
    return
  end
  local snap = native.snapshot()
  if not snap or not snap.tool or geometry.stats(snap.tool).type ~= "mace" or (tonumber(snap.tool:GetAttribute("Density")) or 0) <= 0 then
    return
  end
  local swing = tonumber(snap.character:GetAttribute("LocalAttackSwing"))
  if not swing or snap.now - swing > 1.2 or swing > snap.now then
    return
  end
  if result and result.attackAt and math.abs(result.attackAt - swing) < 0.15 then
    return
  end
  if pending and pending.phase == "prepare" and snap.tool == pending.tool and swing >= pending.at - 0.05 then
    pending.attackAt, pending.phase, pending.confirmed = swing, "confirm", true
  elseif not pending and focus and focus.character and focus.humanoid.Health > 0 then
    manualHit = { character = snap.character, at = snap.now, attackAt = swing, target = focus }
  end
end
local function falling(snap)
  return not geometry.grounded(snap)
    and units.toBlocks(velocity(snap).Y) < -1 / 32
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
end
local function strikeWindow(snap, value, tool, requested)
  if not value or not tool or not falling(snap) or snap.root.Position.Y <= value.root.Position.Y or not aerial.feasible(snap, value) then
    return false
  end
  local fall = units.toBlocks(tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0)
  -- Ordinary sword critical jumps must not reserve the mace attack.
  if not requested and fall < 1.75 then
    return false
  end
  local reach = geometry.stats(tool).reach or 3
  local gap = aerial.distance(snap, value)
  if gap <= reach and geometry.direction(snap, value, tool) then
    return true
  end
  local reachable, time = aerial.intercept(snap, value)
  local lead = math.clamp(get("MCMaceSwapLead"), 0.05, 0.5)
  local window = math.clamp(units.toBlocks(velocity(snap)).Magnitude * lead, 0.25, 8)
  if not requested then
    return gap <= reach + window and reachable and time <= lead or gap <= reach + 1 and aerial.horizontal(snap, value) <= reach
  end
  return gap <= reach + math.max(1.5, window) and (reachable or aerial.gliding(snap) or gap <= reach + 1.5)
end
function Mace.committed(snap)
  if not pending or pending.character ~= snap.character then
    return false
  end
  if pending.phase == "confirm" then
    return true
  end
  local value = aerial.target(snap, pending.target.player, math.huge)
  return value ~= nil and value.character == pending.target.character and strikeWindow(snap, value, pending.tool, pending.requested)
end
function Mace.prepare(snap, requested)
  if pending and pending.character ~= snap.character then
    Mace.reset(false)
  end
  if pending and pending.phase ~= "confirm" and (pending.requested and not requested or not pending.requested and get("MCAutoMace") ~= true) then
    releasePending(snap)
  end
  if not Mace.confirming() and falling(snap) then
    local limit = get("MCMaceChaseMargin") + 3
    local selected = requested or pending and pending.target or focus
    local chosen = selected and aerial.target(snap, selected.player, math.huge) or nil
    if
      not chosen
      or chosen.character ~= selected.character
      or not aerial.feasible(snap, chosen)
      or aerial.horizontal(snap, chosen) > limit
      or chosen.root.Position.Y >= snap.root.Position.Y
    then
      chosen = not requested and aerial.nearest(snap, limit) or nil
    end
    if pending and (not chosen or pending.target.character ~= chosen.character) then
      releasePending(snap)
    end
    if not requested then
      focus = chosen
    end
  end
  if not pending then
    if geometry.grounded(snap) or velocity(snap).Y > 0 then
      spent = false
    end
    if paused or spent or not requested and get("MCAutoMace") ~= true or native.blocked(snap) or not falling(snap) then
      return false
    end
    local mace = aerial.mace(snap, false)
    if not mace then
      return false
    end
    local reach = geometry.stats(mace).reach or 3
    local selected = requested or focus or aerial.nearest(snap, reach + get("MCMaceChaseMargin"))
    local value = selected and aerial.target(snap, selected.player, math.huge) or nil
    if not requested and not strikeWindow(snap, value, mace, false) then
      local nearest = aerial.nearest(snap, reach + get("MCMaceChaseMargin"))
      if strikeWindow(snap, nearest, mace, false) then
        value = nearest
      end
    end
    if
      not value
      or not aerial.feasible(snap, value)
      or snap.root.Position.Y <= value.root.Position.Y
      or aerial.horizontal(snap, value) > reach + get("MCMaceChaseMargin")
      or not strikeWindow(snap, value, mace, requested ~= nil)
    then
      return false
    end
    Mace.lock(snap, value)
    pending = {
      character = snap.character,
      target = value,
      tool = mace,
      previous = geometry.melee(snap.tool) and snap.tool or native.weapon(snap, value),
      at = snap.now,
      phase = "prepare",
      requested = requested ~= nil,
      wasAbove = snap.root.Position.Y > value.root.Position.Y,
    }
    message = "Preparando golpe"
  end
  local value = aerial.target(snap, pending.target.player, math.huge)
  if not value or value.character ~= pending.target.character then
    if pending.phase == "confirm" and pending.target.humanoid.Health <= 0 then
      finish(snap, true, false, "Oponente derrotado")
      return true
    end
    finish(snap, false, false, "Alvo perdido — reinicie")
    return true
  end
  if pending.phase == "confirm" then
    pending.launched = pending.launched or units.toBlocks(velocity(snap).Y) > 1
    local healthHit = pending.health and value.humanoid.Health < pending.health
    if pending.confirmed or healthHit or pending.impulse then
      finish(snap, true, pending.launched)
    elseif snap.now - pending.attackAt > 1.2 then
      finish(snap, false, false)
    end
    return true
  end
  pending.target = value
  if not aerial.feasible(snap, value) then
    releasePending(snap)
    focus = nil
    message = "Alvo coberto"
    return false
  end
  if geometry.grounded(snap) then
    finish(snap, false, false)
    return true
  end
  local gap = aerial.distance(snap, value)
  local reach = geometry.stats(pending.tool).reach or 3
  if pending.wasAbove and snap.root.Position.Y <= value.root.Position.Y then
    finish(snap, false, false, "Janela perdida — reinicie")
    return true
  end
  pending.wasAbove = pending.wasAbove or snap.root.Position.Y > value.root.Position.Y
  if not Mace.committed(snap) then
    if pending.requested and falling(snap) and snap.root.Position.Y > value.root.Position.Y then
      message = "Aguardando queda válida"
      return true
    end
    releasePending(snap)
    message = "Aguardando queda válida"
    return false
  end
  local swapping = aerial.gliding(snap) or snap.character:GetAttribute("ArmorChest") == "Elytra"
  if swapping and (not aerial.armour(snap, false) or aerial.gliding(snap)) then
    message = "Trocando peitoral"
    return true
  end
  -- Keep the mace selected throughout the descent; shield breaking can briefly borrow the hotbar.
  native.equip(snap, pending.tool)
  local breaking = shield.prepare(snap, value, pending.tool)
  if shield.busy() then
    pending.shieldAt = pending.shieldAt or shield.attackAt()
    pending.shieldAttempted = true
  end
  -- Reliable native attacks keep axe -> mace ordering. Don't wait a network round trip
  -- to prepare the second input; the mace hit itself still needs server confirmation.
  local follow = shield.canFollow(snap, value, get("MCMaceShieldGap"))
  if breaking and not follow then
    message = "Quebrando escudo"
    return true
  end
  native.equip(snap, pending.tool)
  message = "Alinhando golpe"
  return true
end
function Mace.aim(snap, dt)
  if not pending or pending.phase == "confirm" then
    aerial.release()
    return false
  end
  if native.blocked(snap) then
    return false
  end
  if not pending.requested and not Mace.committed(snap) then
    aerial.release()
    return false
  end
  local value = aerial.target(snap, pending.target.player, math.huge)
  if not value or value.character ~= pending.target.character or not aerial.feasible(snap, value) then
    aerial.release()
    return false
  end
  local reach = geometry.stats(pending.tool).reach or 3
  local window = math.min(12, units.toBlocks(velocity(snap)).Magnitude * get("MCMaceSwapLead") + 1)
  if aerial.distance(snap, value) > reach + window then
    aerial.release()
    return false
  end
  local point = aerial.point(value, 0, get("MCMaceHead"))
  local direction = point - snap.eye
  if direction.Magnitude < 0.001 then
    return false
  end
  local reachable = geometry.direction(snap, value, pending.tool)
  if reachable then
    -- Exact legal hitbox direction takes priority over passive aim assistance.
    return aerial.aim(snap, reachable, 1 / 15, 3600)
  end
  local speed = get("MCMaceAimSpeed")
  -- During a committed descent the mace owns its aim, even in assist mode.
  -- Sword aiming remains independent outside this window.
  return aerial.aim(snap, direction.Unit, dt, speed, point)
end
function Mace.strike(snap)
  if not pending or pending.phase ~= "prepare" or pending.character ~= snap.character or native.blocked(snap) then
    return
  end
  local value = aerial.target(snap, pending.target.player, math.huge)
  local tool = pending.tool
  if not value or value.character ~= pending.target.character or not aerial.feasible(snap, value) or snap.root.Position.Y <= value.root.Position.Y then
    aerial.release()
    return
  end
  local follow = shield.canFollow(snap, value, get("MCMaceShieldGap"))
  if shield.busy() and not follow or not falling(snap) or aerial.gliding(snap) or snap.character:GetAttribute("ArmorChest") == "Elytra" then
    return
  end
  if pending.shieldAt and snap.now - pending.shieldAt < get("MCMaceShieldGap") then
    return
  end
  if (tonumber(snap.character:GetAttribute("ArmorChest")) or 0) <= 0 then
    return
  end
  local fall = units.toBlocks(tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0)
  -- VoxelCombatClient native auto-smash requires 5.6 studs (1.75 blocks).
  if fall < 1.75 or not Mace.committed(snap) then
    return
  end
  local direction = geometry.direction(snap, value, tool)
  if not direction or not native.equip(snap, tool) then
    return
  end
  aerial.aim(snap, direction, 1 / 15, 3600)
  if not geometry.hit(snap, value, tool, direction) then
    return
  end
  -- Arm confirmation before dispatch: feedback can arrive during the native call.
  local action = pending
  action.health, action.phase, action.attackAt = value.humanoid.Health, "confirm", snap.now
  action.confirmed, action.blocked, action.impulse = nil, nil, nil
  if native.attack(snap, value, direction, 1 / 15) or action.confirmed or action.impulse then
    message = "Confirmando golpe"
  elseif pending == action then
    action.phase, action.attackAt = "prepare", nil
  end
end
Mace.__contract = {
  provides = {
    "setup",
    "reset",
    "resume",
    "teardown",
    "busy",
    "confirming",
    "suspended",
    "outcome",
    "status",
    "selected",
    "lock",
    "committed",
    "feedback",
    "prepare",
    "aim",
    "strike",
    "observe",
  },
  requires = {
    Aerial = "mcpaerial",
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Units = "mcpunits",
    Shield = "mcpshield",
    Utils = "utils",
    Options = "options",
    Lifetime = "lifetime",
    Target = "mcptarget",
  },
  requiresMethods = {
    Aerial = {
      "mace",
      "target",
      "feasible",
      "horizontal",
      "distance",
      "choose",
      "nearest",
      "point",
      "hasArmour",
      "armour",
      "gliding",
      "release",
      "aim",
      "intercept",
    },
    Native = { "snapshot", "blocked", "realAim", "equip", "attack", "find", "restore", "weapon" },
    Geometry = { "grounded", "stats", "falling", "hit", "direction", "melee" },
    Units = { "toBlocks", "toWorld" },
    Shield = { "reset", "prepare", "needed", "busy", "attackAt", "canFollow" },
    Utils = { "getConfigValue" },
    Options = { "observe" },
    Lifetime = { "scope" },
    Target = { "recent", "remember", "abandon" },
  },
}
return Mace
