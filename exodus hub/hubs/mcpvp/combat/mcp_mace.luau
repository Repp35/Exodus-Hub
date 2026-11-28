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
local function combatTarget(snap) return target.current(snap) or target.recent(snap, get("MCMaceMemory")) end
local function finish(snap, hit, launched, reason)
  serial += 1
  result = { serial = serial, hit = hit == true, launched = launched == true, target = pending and pending.target, at = snap and snap.now or os.clock() }
  result.reason = reason
  message = reason or (hit and "Acertou" or "Errou — reinicie")
  if not hit and snap then
    target.abandon(snap)
  end
  if hit and pending and snap then
    target.remember(snap, pending.target)
  end
  pending, spent = nil, not launched
  shield.reset()
  aerial.release()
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
  pending, spent, paused, manualHit, motion = nil, false, pause == true, nil, nil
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
      result = { serial = serial, hit = true, launched = units.toBlocks(velocity(snap).Y) > 1, target = manualHit.target, at = snap.now }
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
  local evidence = combatTarget(snap)
  if not pending and not automaticAim and not evidence then
    focus, other, otherAt = nil, nil, nil
    return
  end
  local current = pending and aerial.target(snap, pending.target.player, math.huge) or focus and aerial.target(snap, focus.player, math.huge)
  local recent = evidence and aerial.target(snap, evidence.player, math.huge) or nil
  if not current then
    current = recent
    other, otherAt = nil, nil
  elseif
    not automaticAim
    and not pending
    and (not recent or current.character ~= recent.character or aerial.horizontal(snap, current) > get("MCMaceChaseMargin"))
  then
    current = recent
  end
  if not current then
    focus = nil
    return
  end
  focus = current
  local point, visible = snap.camera:WorldToViewportPoint(current.root.Position)
  local chosen = aerial.choose(snap, get("MCMaceChaseMargin") + 3, 25, nil, nil, true)
  if
    not automaticAim
    and not pending
    and get("MCMaceRetarget")
    and chosen
    and recent
    and chosen.character == recent.character
    and chosen.character ~= current.character
    and (not visible or point.Z <= 0)
  then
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
  return selected and aerial.target(snap, selected.player, math.huge) or nil
end
function Mace.lock(snap, value)
  if value then
    focus, focusOwner, other, otherAt = value, snap.character, nil, nil
  end
end
function Mace.feedback(kind, value, target, serial, magnitude)
  if (kind == "ApplyImpulse" or kind == "ApplyKnockback") and typeof(value) == "Vector3" then
    local snap = native.snapshot()
    if snap and (target == nil or target == snap.character) and pending then
      pending.impulse = true
      pending.impulseAt = snap.now
      pending.impulseVector = value
    end
    return
  end
  if kind == "HitConfirm" and pending then
    -- Feedback may arrive on the same frame as the attack. Keep it latched
    -- until the confirm phase consumes it instead of requiring a timing race.
    pending.confirmed = value ~= true
    pending.blocked = value == true
  elseif kind == "HitConfirm" and not value and not pending then
    local snap = native.snapshot()
    if snap and not geometry.grounded(snap) and snap.tool and (tonumber(snap.tool:GetAttribute("Density")) or 0) > 0 then
      local value = combatTarget(snap)
      if value and value.distance <= 12 then
        manualHit = { character = snap.character, at = snap.now, target = value }
      end
    end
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
function Mace.committed(snap)
  if not pending or pending.character ~= snap.character or geometry.grounded(snap) then
    return false
  end
  if pending.phase == "confirm" or pending.shieldAt then
    return true
  end
  local value = pending.target
  local reach = geometry.stats(pending.tool).reach or 3
  local gap = aerial.distance(snap, value)
  local window = math.clamp(units.toBlocks(velocity(snap)).Magnitude * get("MCMaceSwapLead"), 1, 8)
  return falling(snap)
    and snap.eye.Y > value.root.Position.Y
    and gap <= reach + window
    and (gap <= reach + 1 or aerial.gliding(snap) or aerial.intercept(snap, value))
end
function Mace.prepare(snap, requested)
  if pending and pending.character ~= snap.character then
    Mace.reset(false)
  end
  if pending and pending.requested and not requested then
    Mace.reset(false)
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
    local selected = requested or combatTarget(snap)
    local value = selected and aerial.target(snap, selected.player, math.huge)
    if not value or not aerial.feasible(snap, value) or aerial.horizontal(snap, value) > reach + get("MCMaceChaseMargin") then
      return false
    end
    Mace.lock(snap, value)
    pending = {
      character = snap.character,
      target = value,
      tool = mace,
      at = snap.now,
      phase = "prepare",
      requested = requested ~= nil,
      wasAbove = snap.eye.Y > value.root.Position.Y,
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
    if not pending.blocked and (pending.confirmed or healthHit or pending.impulse) then
      finish(snap, true, pending.launched)
    elseif pending.blocked or snap.now - pending.attackAt > 1.2 or geometry.grounded(snap) then
      finish(snap, pending.confirmed or healthHit, false)
    end
    return true
  end
  pending.target = value
  if
    geometry.grounded(snap)
    or snap.now - pending.at > 8
    or aerial.horizontal(snap, value) > (geometry.stats(pending.tool).reach or 3) + get("MCMaceChaseMargin")
  then
    finish(snap, false, false, "Aproximação encerrada — reinicie")
    return true
  end
  if not requested and not pending.requested then
    local evidence = combatTarget(snap)
    if not evidence or evidence.character ~= value.character then
      finish(snap, false, false, "Combate encerrado")
      return true
    end
  end
  if not aerial.feasible(snap, value) then
    aerial.release()
    pending.hiddenAt = pending.hiddenAt or snap.now
    if snap.now - pending.hiddenAt > 0.5 then
      finish(snap, false, false, "Alvo perdido — reinicie")
    else
      message = "Aguardando linha de ataque"
    end
    return true
  end
  pending.hiddenAt = nil
  local gap = aerial.distance(snap, value)
  local reach = geometry.stats(pending.tool).reach or 3
  if pending.wasAbove and snap.eye.Y < value.root.Position.Y and gap > reach then
    finish(snap, false, false, "Janela perdida — reinicie")
    return true
  end
  pending.wasAbove = pending.wasAbove or snap.eye.Y > value.root.Position.Y
  if not Mace.committed(snap) then
    if not requested and not aerial.gliding(snap) and snap.character:GetAttribute("ArmorChest") ~= "Elytra" then
      native.equip(snap, pending.tool)
    end
    message = "Acompanhando alvo"
    return true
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
  if not pending or pending.character ~= snap.character or pending.phase == "confirm" or native.blocked(snap) or geometry.grounded(snap) then
    aerial.release()
    return false
  end
  local value = aerial.target(snap, pending.target.player, math.huge)
  local reach = geometry.stats(pending.tool).reach or 3
  if
    not value
    or value.character ~= pending.target.character
    or not aerial.feasible(snap, value)
    or aerial.distance(snap, value) > reach + get("MCMaceChaseMargin")
  then
    aerial.release()
    return false
  end
  if not pending.requested then
    local evidence = combatTarget(snap)
    if not evidence or evidence.character ~= value.character then
      aerial.release()
      return false
    end
  end
  local point = aerial.point(value, 0, get("MCMaceHead"))
  local direction = point - snap.eye
  if direction.Magnitude < 0.001 then
    return false
  end
  local reachable = geometry.direction(snap, value, pending.tool)
  if reachable and not geometry.hit(snap, value, pending.tool, direction.Unit) then
    direction = reachable
    point = snap.eye + direction * (value.root.Position - snap.eye).Magnitude
  end
  local committed = Mace.committed(snap)
  if not committed and snap.camera.CFrame.LookVector:Dot(direction.Unit) < math.cos(math.rad(15)) then
    aerial.release()
    return false
  end
  local speed = get("MCMaceAimSpeed") * get("MCMaceTempo")
  return aerial.aim(snap, direction.Unit, dt, committed and speed or math.min(speed, 30), point)
end
function Mace.strike(snap)
  if not pending or pending.phase ~= "prepare" or pending.character ~= snap.character or native.blocked(snap) then
    return
  end
  if not Mace.committed(snap) then
    return
  end
  local value, tool = pending.target, pending.tool
  local follow = shield.canFollow(snap, value, get("MCMaceShieldGap"))
  if shield.busy() and not follow or not falling(snap) or aerial.gliding(snap) or snap.character:GetAttribute("ArmorChest") == "Elytra" then
    return
  end
  if pending.shieldAt and snap.now - pending.shieldAt < get("MCMaceShieldGap") then
    return
  end
  local fall = units.toBlocks(tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0)
  local direction = native.realAim(snap)
  local hit = geometry.hit(snap, value, tool, direction)
  if fall <= 1.5 or not hit then
    return
  end
  if not native.equip(snap, tool) then
    return
  end
  pending.health = value.humanoid.Health
  if native.attack(snap, value, direction, 1 / 15) then
    pending.phase, pending.attackAt = "confirm", snap.now
    message = "Confirmando golpe"
  end
end
Mace.__contract = {
  provides = {
    "setup",
    "reset",
    "resume",
    "teardown",
    "busy",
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
    Aerial = { "mace", "target", "feasible", "horizontal", "distance", "choose", "point", "hasArmour", "armour", "gliding", "release", "aim", "intercept" },
    Native = { "snapshot", "blocked", "realAim", "equip", "attack", "find" },
    Geometry = { "grounded", "stats", "falling", "hit", "direction" },
    Units = { "toBlocks", "toWorld" },
    Shield = { "reset", "prepare", "needed", "busy", "attackAt", "canFollow" },
    Utils = { "getConfigValue" },
    Options = { "observe" },
    Lifetime = { "scope" },
    Target = { "current", "recent", "remember", "abandon" },
  },
}
return Mace
