-- [[ mcpmace ]]
--!optimize 2
local Mace = {}
local aerial, native, geometry, units, shield, utils, options, scope, target
local pending, paused, spent = nil, false, false
local focus, focusOwner, sourceAt, other, otherAt, observedAt = nil, nil, -math.huge, nil, nil, 0
local serial, result, message = 0, nil, "Pronto"
Mace.__config = {
  schema = {
    MCAutoMace = "boolean",
    MCMaceCone = "rate",
    MCMaceSwapLead = "rate",
    MCMaceHitMargin = "rate",
    MCMaceShieldGap = "rate",
    MCMaceAimSpeed = "rate",
    MCMaceAimMode = "text",
    MCMaceHead = "boolean",
  },
  defaults = {
    MCAutoMace = false,
    MCMaceCone = 35,
    MCMaceSwapLead = 0.18,
    MCMaceHitMargin = 0.1,
    MCMaceShieldGap = 0.07,
    MCMaceAimSpeed = 900,
    MCMaceAimMode = "auto",
    MCMaceHead = true,
  },
  constraints = {
    MCMaceCone = { min = 5, max = 75 },
    MCMaceSwapLead = { min = 0.05, max = 0.5 },
    MCMaceHitMargin = { min = 0, max = 0.5 },
    MCMaceShieldGap = { min = 1 / 15, max = 0.3 },
    MCMaceAimSpeed = { min = 90, max = 1800 },
    MCMaceAimMode = { choices = { "assist", "auto" } },
  },
}
local function get(key) return utils.getConfigValue(key) end
local function finish(snap, hit, launched, reason)
  serial += 1
  result = { serial = serial, hit = hit == true, launched = launched == true, target = pending and pending.target, at = snap and snap.now or os.clock() }
  result.reason = reason
  message = reason or (hit and "Acertou" or "Errou — reinicie")
  if not hit or not launched then
    paused = true
  end
  if not hit and snap then
    target.abandon(snap)
  end
  if hit and pending and snap then
    target.remember(snap, pending.target)
  end
  pending, spent = nil, true
  shield.reset()
  aerial.release()
end
function Mace.setup(deps)
  aerial, native, geometry, units, shield, utils, options = deps.Aerial, deps.Native, deps.Geometry, deps.Units, deps.Shield, deps.Utils, deps.Options
  target = deps.Target
  scope = deps.Lifetime.scope()
  scope.add(options.observe({ "MCAutoMace" }, function()
    if not pending or not pending.forced then
      Mace.reset(false)
    end
  end))
  return true
end
function Mace.reset(pause)
  pending, spent, paused = nil, false, pause == true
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
function Mace.observe(snap)
  if snap.now < observedAt then
    return
  end
  observedAt = snap.now + 0.08
  if focusOwner ~= snap.character then
    focusOwner, focus, sourceAt = snap.character, nil, -math.huge
  end
  if get("MCMaceRecent") ~= true then
    focus, other, otherAt = nil, nil, nil
    return
  end
  local recent = target.recent(snap, get("MCMaceMemory"))
  if recent and (recent.recentAt or 0) > sourceAt then
    focus, sourceAt = recent, recent.recentAt or snap.now
  end
  local current = focus and aerial.target(snap, focus.player, 512)
  if not current or current.character ~= focus.character then
    focus, other, otherAt = nil, nil, nil
    return
  end
  if geometry.grounded(snap) and (current.distance > 16 or snap.now - sourceAt > get("MCMaceMemory")) then
    focus, other, otherAt = nil, nil, nil
    return
  end
  focus = current
  local point, visible = snap.camera:WorldToViewportPoint(current.root.Position)
  local chosen = aerial.choose(snap, 80, 25)
  if get("MCMaceRetarget") and chosen and chosen.character ~= current.character and (not visible or point.Z <= 0) then
    if other ~= chosen.character then
      other, otherAt = chosen.character, snap.now
    elseif snap.now - otherAt >= get("MCMaceSwitchDelay") then
      focus, other, otherAt = chosen, nil, nil
    end
  else
    other, otherAt = nil, nil
  end
end
function Mace.feedback(kind, blocked)
  if kind == "HitConfirm" and pending and pending.phase == "confirm" then
    pending.confirmed = blocked ~= true
    pending.blocked = blocked == true
  end
end
local function falling(snap) return not geometry.grounded(snap) and units.toBlocks(snap.root.AssemblyLinearVelocity.Y) < -1 / 32 end
function Mace.prepare(snap, preferred, forced)
  if pending and pending.character ~= snap.character then
    Mace.reset(false)
  end
  if not pending then
    if geometry.grounded(snap) or snap.root.AssemblyLinearVelocity.Y > 0 then
      spent = false
    end
    if paused or spent or not forced and get("MCAutoMace") ~= true or native.blocked(snap) or not falling(snap) then
      return false
    end
    local mace = aerial.mace(snap, forced)
    if not mace then
      return false
    end
    local speed = units.toBlocks(snap.root.AssemblyLinearVelocity).Magnitude
    local reach = geometry.stats(mace).reach or 3
    local lead = get("MCMaceSwapLead")
    local flight = aerial.gliding(snap) or snap.character:GetAttribute("ArmorChest") == "Elytra"
    local window = flight and math.min(8, speed * lead + 1) or math.min(1, speed * 0.05)
    local selected = preferred or focus
    local value = aerial.choose(snap, reach + window + 2, get("MCMaceCone"), selected, reach + window)
    if not value or flight and not aerial.hasArmour(snap, false) then
      return false
    end
    local fall = units.toBlocks(tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0)
    if fall < 1.5 and not flight then
      return false
    end
    pending = {
      character = snap.character,
      target = value,
      tool = mace,
      at = snap.now,
      phase = "prepare",
      forced = forced == true,
      lastGap = aerial.distance(snap, value),
    }
    message = "Preparando golpe"
  end
  local value = aerial.target(snap, pending.target.player, 80)
  if not value or value.character ~= pending.target.character then
    if pending.phase == "confirm" and pending.target.humanoid.Health <= 0 then
      finish(snap, true, false, "Oponente derrotado")
      return true
    end
    finish(snap, false, false, "Alvo perdido — reinicie")
    return true
  end
  pending.target = value
  if pending.phase == "confirm" then
    local rise = units.toBlocks(snap.root.AssemblyLinearVelocity.Y) > 1
    local healthHit = pending.health and value.humanoid.Health < pending.health
    if not pending.blocked and rise and (pending.confirmed or healthHit) then
      finish(snap, true, true)
    elseif pending.blocked or snap.now - pending.attackAt > 0.8 or geometry.grounded(snap) then
      finish(snap, pending.confirmed or healthHit, false)
    end
    return true
  end
  if geometry.grounded(snap) or not falling(snap) or snap.now - pending.at > 1.5 then
    finish(snap, false, false)
    return true
  end
  local gap = aerial.distance(snap, value)
  local reach = geometry.stats(pending.tool).reach or 3
  if gap > reach + 0.5 and gap > pending.lastGap + 0.25 and snap.now - pending.at > 0.15 then
    finish(snap, false, false, "Janela perdida — reinicie")
    return true
  end
  pending.lastGap = gap
  local swapping = aerial.gliding(snap) or snap.character:GetAttribute("ArmorChest") == "Elytra"
  if swapping and (not aerial.armour(snap, false) or aerial.gliding(snap)) then
    message = "Trocando peitoral"
    return true
  end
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
  if shield.needed(snap, value) and not follow and (pending.shieldAttempted or not native.find(snap, "axe", true)) then
    -- Never spend the smash into an intact blocking shield after a failed break.
    finish(snap, false, false, "Escudo não abriu — reinicie")
    return true
  end
  if shield.needed(snap, value) and not follow then
    message = "Aguardando alcance do machado"
    return true
  end
  native.equip(snap, pending.tool)
  message = "Alinhando golpe"
  return true
end
function Mace.aim(snap, dt)
  if not pending or pending.character ~= snap.character or pending.phase == "confirm" then
    return false
  end
  local value = pending.target
  local point = aerial.point(value, 0, get("MCMaceHead"))
  local direction = point - snap.eye
  if direction.Magnitude < 0.001 then
    return false
  end
  if get("MCMaceAimMode") == "assist" and native.realAim(snap):Dot(direction.Unit) < math.cos(math.rad(25)) then
    return false
  end
  return aerial.aim(snap, direction.Unit, dt, get("MCMaceAimSpeed") * get("MCMaceTempo"), point)
end
function Mace.strike(snap)
  if not pending or pending.phase ~= "prepare" or pending.character ~= snap.character or native.blocked(snap) then
    return
  end
  local value, tool = pending.target, pending.tool
  local follow = shield.canFollow(snap, value, get("MCMaceShieldGap"))
  if (shield.busy() or shield.needed(snap, value)) and not follow or snap.tool ~= tool or not geometry.falling(snap) then
    return
  end
  if pending.shieldAt and snap.now - pending.shieldAt < get("MCMaceShieldGap") then
    return
  end
  local fall = units.toBlocks(tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0)
  local direction = native.realAim(snap)
  local hit = geometry.hit(snap, value, tool, direction)
  if fall <= 1.5 or not hit or hit > (geometry.stats(tool).reach or 3) - get("MCMaceHitMargin") then
    return
  end
  pending.health = value.humanoid.Health
  if native.attack(snap, value, direction, 1 / 15) then
    pending.phase, pending.attackAt = "confirm", snap.now
    message = "Confirmando golpe"
  end
end
Mace.__contract = {
  provides = { "setup", "reset", "resume", "teardown", "busy", "suspended", "outcome", "status", "feedback", "prepare", "aim", "strike", "observe" },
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
    Aerial = { "mace", "target", "distance", "choose", "point", "hasArmour", "armour", "gliding", "release", "aim" },
    Native = { "blocked", "realAim", "equip", "attack", "find" },
    Geometry = { "grounded", "stats", "falling", "hit" },
    Units = { "toBlocks" },
    Shield = { "reset", "prepare", "needed", "busy", "attackAt", "canFollow" },
    Utils = { "getConfigValue" },
    Options = { "observe" },
    Lifetime = { "scope" },
    Target = { "recent", "remember", "abandon" },
  },
}
return Mace
