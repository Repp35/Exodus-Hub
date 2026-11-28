-- [[ mcpcombo ]]
--!optimize 2
local Combo = {}
local aerial, mace, native, geometry, units, target, utils
local cycle, message = nil, "Pronto"
local FLAT, UP = Vector3.new(1, 0, 1), Vector3.yAxis
Combo.__config = {
  schema = {
    MCMaceAutoCombo = "boolean",
    MCMaceContinue = "boolean",
    MCMaceTempo = "rate",
    MCMaceLance = "boolean",
    MCMaceElytra = "boolean",
    MCMaceLunges = "rate",
    MCMaceClimbPitch = "rate",
    MCMaceApproachRocket = "boolean",
    MCMaceRecent = "boolean",
    MCMaceMemory = "rate",
    MCMaceRetarget = "boolean",
    MCMaceStatus = "boolean",
    MCMaceSwitchDelay = "rate",
  },
  defaults = {
    MCMaceAutoCombo = false,
    MCMaceContinue = true,
    MCMaceTempo = 1,
    MCMaceLance = true,
    MCMaceElytra = true,
    MCMaceLunges = 2,
    MCMaceClimbPitch = 60,
    MCMaceApproachRocket = true,
    MCMaceRecent = true,
    MCMaceMemory = 5,
    MCMaceRetarget = true,
    MCMaceStatus = true,
    MCMaceSwitchDelay = 1.2,
  },
  constraints = {
    MCMaceTempo = { min = 0.5, max = 2 },
    MCMaceLunges = { min = 1, max = 2 },
    MCMaceClimbPitch = { min = 20, max = 85 },
    MCMaceMemory = { min = 0.5, max = 5 },
    MCMaceSwitchDelay = { min = 0.3, max = 3 },
  },
}
local function get(key) return utils.getConfigValue(key) end
local function transition(snap, phase, text)
  cycle.phase, cycle.at = phase, snap.now
  message = text
end
function Combo.setup(deps)
  aerial, mace, native, geometry, units, target, utils = deps.Aerial, deps.Mace, deps.Native, deps.Geometry, deps.Units, deps.Target, deps.Utils
  return true
end
function Combo.reset(reason)
  local snap = native.snapshot()
  if cycle and cycle.moving and snap and snap.character == cycle.character then
    snap.humanoid:Move(Vector3.zero, false)
  end
  cycle = nil
  message = reason or "Parado"
  aerial.release()
end
local function stop(reason)
  local snap = native.snapshot()
  if snap then
    target.abandon(snap)
  end
  Combo.reset(reason or "Errou — reinicie")
  mace.reset(true)
end
function Combo.busy() return cycle ~= nil end
function Combo.active(mode) return cycle ~= nil and cycle.mode == mode end
function Combo.status()
  local status = mace.status()
  if mace.busy() or status:find("reinicie", 1, true) then
    return status
  end
  return message
end
local function opponent(snap)
  local value = cycle and aerial.target(snap, cycle.target.player, math.huge)
  if value and value.character ~= cycle.target.character then
    value = nil
  end
  if value and get("MCMaceRetarget") then
    local point, visible = snap.camera:WorldToViewportPoint(value.root.Position)
    local other = aerial.choose(snap, math.huge, 30, nil, nil, true)
    local far = geometry.grounded(snap) and value.distance > 16
    if other and other.character ~= value.character and (far or not visible or point.Z <= 0) then
      if cycle.other ~= other.character then
        cycle.other, cycle.otherAt = other.character, snap.now
      elseif snap.now - cycle.otherAt >= get("MCMaceSwitchDelay") and not mace.busy() then
        value, cycle.other = other, nil
      end
    else
      cycle.other, cycle.otherAt = nil, nil
    end
  end
  if not value then
    value = aerial.choose(snap, math.huge, 60)
  end
  return value
end
function Combo.start(snap, mode)
  if cycle then
    return false, "Use Parar PvP antes de iniciar outro combo."
  end
  if mode ~= "wind" and mode ~= "rocket" and mode ~= "pearl" then
    return false
  end
  if native.blocked(snap) or mace.busy() then
    return false, "Aguarde a ação atual."
  end
  if not aerial.mace(snap, true) then
    return false, "Coloque a mace de Density com Wind Burst na hotbar."
  end
  if not aerial.hasArmour(snap, false) then
    return false, "Coloque o peitoral na hotbar."
  end
  local value = get("MCMaceRecent") and target.recent(snap, get("MCMaceMemory")) or nil
  value = value and aerial.target(snap, value.player, math.huge) or aerial.choose(snap, math.huge, 60)
  if not value then
    return false, "Nenhum oponente disponível."
  end
  mace.resume()
  local outcome = mace.outcome()
  cycle = {
    character = snap.character,
    mode = mode,
    target = value,
    lunges = 0,
    outcome = outcome and outcome.serial or 0,
    phase = "air",
    at = snap.now,
  }
  if mode == "rocket" then
    transition(snap, "climb", "Ganhando altura")
  elseif mode == "pearl" and get("MCMaceElytra") and aerial.hasArmour(snap, true) then
    transition(snap, "equip", "Equipando elytra")
  end
  return true
end
local function aimPoint(snap, lead)
  local point = aerial.point(cycle.target, lead or 0.08, true)
  return point, (point - snap.eye).Unit
end
local function climb(snap)
  local flat = (cycle.target.root.Position - snap.root.Position) * FLAT
  flat = flat.Magnitude > 0.001 and flat.Unit or Vector3.new(0, 0, -1)
  local pitch = math.rad(get("MCMaceClimbPitch"))
  return flat * math.cos(pitch) + UP * math.sin(pitch)
end
local function aligned(snap, direction) return native.realAim(snap):Dot(direction) >= math.cos(math.rad(2)) end
local function use(snap, kind, direction)
  local tool = native.find(snap, kind, true)
  return tool and aligned(snap, direction) and native.use(snap, tool, direction)
end
local function fly(snap)
  if get("MCMaceElytra") and aerial.hasArmour(snap, true) then
    transition(snap, "equip", "Equipando elytra")
  else
    stop("Sem aproximação possível — reinicie")
  end
end
function Combo.step(snap)
  if not cycle then
    return
  end
  if not get("MCMaceAutoCombo") then
    Combo.reset("Combo desligado")
    mace.reset(false)
    return
  end
  if cycle.character ~= snap.character then
    stop("Combo encerrado")
    return
  end
  local value = opponent(snap)
  if not value then
    stop("Alvo perdido — reinicie")
    return
  end
  cycle.target = value
  local outcome = mace.outcome()
  if outcome and outcome.serial > cycle.outcome then
    cycle.outcome = outcome.serial
    if outcome.reason == "Oponente derrotado" then
      Combo.reset("Oponente derrotado")
      return
    end
    if not outcome.hit or not outcome.launched then
      stop("Errou — reinicie")
      return
    end
    if not get("MCMaceContinue") then
      Combo.reset("Concluído")
      return
    end
    cycle.lunges, cycle.boosted = 0, nil
    transition(snap, "air", "Continuando combo")
  end
  if mace.busy() then
    mace.prepare(snap, value, true)
    return
  end
  local phase, elapsed = cycle.phase, snap.now - cycle.at
  local pace = get("MCMaceTempo")
  if elapsed > 3 then
    stop("Ação não confirmou — reinicie")
    return
  end
  if phase == "equip" then
    if aerial.armour(snap, true) then
      transition(snap, "open", "Abrindo elytra")
      cycle.jumpAt = nil
    end
  elseif phase == "open" then
    if aerial.gliding(snap) then
      transition(snap, "travel", "Aproximando")
    elseif not cycle.jumpAt or snap.now - cycle.jumpAt >= 0.15 then
      native.jump(snap)
      cycle.jumpAt = snap.now
    end
  elseif phase == "climb" then
    if elapsed >= 0.25 / pace then
      transition(snap, "cut", "Trocando peitoral")
    end
  elseif phase == "cut" then
    if aerial.armour(snap, false) and not aerial.gliding(snap) then
      transition(snap, "air", "Alinhando aproximação")
    end
  elseif phase == "lunge" then
    local spear = native.find(snap, "spear", true)
    if not spear or (tonumber(spear:GetAttribute("Lunge")) or 0) <= 0 then
      cycle.lunges = get("MCMaceLunges")
      transition(snap, "air", "Recalculando aproximação")
    elseif native.equip(snap, spear) then
      local _, direction = aimPoint(snap)
      if aligned(snap, direction) and native.charge(snap) >= 0.98 and native.attack(snap, nil, direction, 1 / 15) then
        cycle.beforeLunge, cycle.lungeDirection = snap.root.AssemblyLinearVelocity, direction
        cycle.lunges += 1
        transition(snap, "lunge-wait", "Impulsionando com lança")
      elseif elapsed > 1.4 then
        cycle.lunges = get("MCMaceLunges")
        fly(snap)
      end
    end
  elseif phase == "lunge-wait" then
    local impulse = units.toBlocks(snap.root.AssemblyLinearVelocity - cycle.beforeLunge):Dot(cycle.lungeDirection)
    if impulse > 1 or elapsed > 0.5 then
      transition(snap, "air", "Recalculando aproximação")
    end
  elseif phase == "air" or phase == "travel" then
    if elapsed > 0.3 and geometry.grounded(snap) then
      stop("Pousou sem acertar — reinicie")
      return
    end
    if mace.prepare(snap, value, true) then
      return
    end
    local point = aerial.point(value, 0.1, true)
    local flat = (point - snap.root.Position) * FLAT
    if flat.Magnitude > 0.05 and not aerial.gliding(snap) then
      snap.humanoid:Move(flat.Unit, false)
      cycle.moving = true
    end
    if phase == "air" then
      local reachable = aerial.intercept(snap, value)
      if reachable then
        local tool = aerial.mace(snap, true)
        if tool then
          native.equip(snap, tool)
        end
        -- Re-evaluate throughout the same fall instead of starting a fresh launch.
        cycle.at = snap.now
      elseif get("MCMaceLance") and cycle.lunges < get("MCMaceLunges") and native.find(snap, "spear", true) then
        transition(snap, "lunge", "Preparando lança")
      else
        fly(snap)
      end
    elseif get("MCMaceApproachRocket") and not cycle.boosted and elapsed > 0.1 / pace and value.distance > 8 then
      local _, direction = aimPoint(snap, 0.12)
      if use(snap, "FireworkRocket", direction) then
        cycle.boosted = true
      end
    end
  end
end
function Combo.aim(snap, dt)
  if not cycle then
    return
  end
  if mace.busy() then
    mace.aim(snap, dt)
    return
  end
  local phase, direction, point = cycle.phase
  if phase == "climb" then
    direction = climb(snap)
  else
    point, direction = aimPoint(snap, phase == "travel" and 0.12 or 0.05)
    if get("MCMaceAimMode") == "assist" and (phase == "air" or phase == "travel") and native.realAim(snap):Dot(direction) < math.cos(math.rad(25)) then
      return
    end
  end
  aerial.aim(snap, direction, dt, get("MCMaceAimSpeed") * get("MCMaceTempo"), point)
end
Combo.__contract = {
  provides = { "setup", "reset", "busy", "active", "status", "start", "step", "aim" },
  requires = {
    Aerial = "mcpaerial",
    Mace = "mcpmace",
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Units = "mcpunits",
    Target = "mcptarget",
    Utils = "utils",
  },
  requiresMethods = {
    Aerial = { "choose", "mace", "hasArmour", "point", "release", "target", "armour", "gliding", "intercept", "aim" },
    Mace = { "reset", "resume", "busy", "outcome", "status", "prepare", "aim" },
    Native = { "snapshot", "blocked", "find", "realAim", "jump", "use", "equip", "charge", "attack" },
    Geometry = { "grounded" },
    Units = { "toBlocks", "toWorld", "offset", "distance" },
    Target = { "recent", "abandon" },
    Utils = { "getConfigValue" },
  },
}
return Combo
