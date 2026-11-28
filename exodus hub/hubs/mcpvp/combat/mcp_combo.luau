-- [[ mcpcombo ]]
--!optimize 2
local Combo = {}
local aerial, mace, native, geometry, units, target, utils
local cycle, message = nil, "Pronto"
local paused, seen, observed = false, 0, nil
local FLAT, UP = Vector3.new(1, 0, 1), Vector3.yAxis
Combo.__config = {
  schema = {
    MCMaceContinue = "boolean",
    MCMaceMaxErrors = "rate",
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
    MCMaceContinue = true,
    MCMaceMaxErrors = 3,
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
  legacy = { "MCMaceAutoCombo" },
  constraints = {
    MCMaceMaxErrors = { min = 1, max = 10 },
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
function Combo.reset(reason, pause)
  local snap = native.snapshot()
  if cycle and cycle.moving and snap and snap.character == cycle.character then
    snap.humanoid:Move(Vector3.zero, false)
  end
  cycle, paused, observed = nil, pause == true, nil
  local outcome = mace.outcome()
  seen = outcome and outcome.serial or 0
  message = reason or "Parado"
  aerial.release()
end
local function stop(reason)
  local snap = native.snapshot()
  if snap then
    target.abandon(snap)
  end
  Combo.reset(reason or "Errou — reinicie", true)
end
function Combo.resume() paused = false end
function Combo.busy() return cycle ~= nil end
function Combo.active(mode) return cycle ~= nil and cycle.mode == mode end
function Combo.status()
  local status = mace.status()
  if mace.busy() then
    return status
  end
  if not cycle and message == "Parado" and status:find("reinicie", 1, true) then
    return status
  end
  return message
end
local function opponent(snap)
  local value = cycle and aerial.target(snap, cycle.target.player, math.huge)
  return value and value.character == cycle.target.character and value or nil
end
function Combo.start(snap, mode, preferred, attack)
  if cycle then
    return false, "Use Parar PvP antes de iniciar outro combo."
  end
  if mode ~= "wind" and mode ~= "rocket" and mode ~= "pearl" and mode ~= "air" then
    return false
  end
  if native.blocked(snap) or paused or geometry.grounded(snap) then
    return false, "Aguarde a ação atual."
  end
  local value = preferred or mace.selected(snap) or get("MCMaceRecent") and target.recent(snap, get("MCMaceMemory")) or nil
  value = value and aerial.target(snap, value.player, math.huge) or aerial.choose(snap, math.huge, 60)
  if not value or not aerial.feasible(snap, value) then
    return false, "Nenhum oponente acessível."
  end
  mace.lock(snap, value)
  local outcome = mace.outcome()
  cycle = {
    character = snap.character,
    mode = mode,
    rocketCombo = mode == "rocket",
    target = value,
    attack = attack == true,
    continuation = attack == true and preferred ~= nil,
    lunges = 0,
    errors = 0,
    outcome = outcome and outcome.serial or 0,
    phase = aerial.gliding(snap) and "travel" or "air",
    at = snap.now,
  }
  if mode == "rocket" and get("MCMaceElytra") then
    transition(snap, "climb", "Ganhando altura")
  elseif mode == "pearl" and get("MCMaceElytra") and aerial.hasArmour(snap, true) then
    transition(snap, "equip", "Equipando elytra")
  end
  return true
end
function Combo.launching()
  return cycle ~= nil and (cycle.phase == "recover" or cycle.phase == "equip" or cycle.phase == "open" or cycle.phase == "rocket" or cycle.phase == "climb")
end
function Combo.attackTarget() return cycle and cycle.attack and cycle.target or nil end
function Combo.signal(snap, mode)
  if get("MCMaceLance") or get("MCMaceElytra") or get("MCMaceApproachRocket") then
    return Combo.start(snap, mode, nil, true)
  end
  return false
end
function Combo.observe(snap)
  if cycle and geometry.grounded(snap) then
    stop("Pousou — reinicie")
  end
  if cycle and cycle.continuation and not get("MCMaceContinue") then
    Combo.reset("Continuação desligada")
  end
  local outcome = mace.outcome()
  if outcome and outcome.serial > seen then
    seen = outcome.serial
    if not cycle and outcome.hit and get("MCMaceContinue") and not paused then
      Combo.start(snap, "air", outcome.target, true)
    end
  end
  local current = {
    character = snap.character,
    rocket = snap.character:GetAttribute("RocketBoostSerial"),
    pearl = snap.character:GetAttribute("PearlTeleportAt"),
    gliding = aerial.gliding(snap),
    rising = units.toBlocks(snap.root.AssemblyLinearVelocity.Y) > 1,
  }
  local previous = observed
  observed = current
  if cycle or paused or geometry.grounded(snap) or not previous or previous.character ~= snap.character then
    return
  end
  local kind = snap.tool and snap.tool:GetAttribute("ClassItem")
  if current.rocket ~= previous.rocket and current.rocket then
    Combo.signal(snap, "rocket")
  elseif current.pearl ~= previous.pearl and current.pearl then
    Combo.signal(snap, "pearl")
  elseif current.gliding and not previous.gliding then
    Combo.signal(snap, "air")
  elseif current.rising and not previous.rising and (kind == "WindCharge" or kind == "Pearl") then
    Combo.signal(snap, "wind")
  end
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
local function fly(snap, retry)
  if get("MCMaceElytra") and aerial.hasArmour(snap, true) then
    cycle.forceBoost = retry == true or snap.eye.Y < cycle.target.root.Position.Y + units.toWorld(3)
    if cycle.forceBoost and not native.find(snap, "FireworkRocket", true) then
      if snap.eye.Y < cycle.target.root.Position.Y + units.toWorld(3) then
        stop("Sem foguete para recuperar altura — reinicie")
        return
      end
      cycle.forceBoost = false
    end
    transition(snap, "equip", "Equipando elytra")
  else
    stop("Sem aproximação possível — reinicie")
  end
end
function Combo.step(snap)
  if not cycle then
    return
  end
  if cycle.character ~= snap.character or geometry.grounded(snap) then
    stop("Combo encerrado")
    return
  end
  local value = opponent(snap)
  if not value then
    stop("Alvo perdido — reinicie")
    return
  end
  if not aerial.feasible(snap, value) then
    stop("Alvo coberto — reinicie")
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
    if outcome.hit and not get("MCMaceContinue") then
      Combo.reset("Concluído")
      return
    end
    if not outcome.hit then
      cycle.errors += 1
      if cycle.errors >= get("MCMaceMaxErrors") then
        stop("Limite de erros — clique para reiniciar")
        return
      end
      cycle.lunges, cycle.boosted = 0, nil
      fly(snap, true)
      return
    end
    cycle.attack, cycle.continuation = true, true
    cycle.lunges, cycle.boosted = 0, nil
    if cycle.rocketCombo then
      cycle.riseY = snap.root.Position.Y
      transition(snap, "recover", "Preparando próximo foguete")
    else
      transition(snap, "air", "Continuando combo")
    end
  end
  if mace.committed(snap) then
    return
  end
  local phase, elapsed = cycle.phase, snap.now - cycle.at
  local pace = get("MCMaceTempo")
  if phase ~= "air" and phase ~= "travel" and elapsed > 3 then
    stop("Ação não confirmou — reinicie")
    return
  end
  if phase == "recover" then
    if snap.root.Position.Y - cycle.riseY >= units.toWorld(1) or elapsed >= 0.15 then
      fly(snap, true)
    end
  elseif phase == "equip" then
    if aerial.armour(snap, true) then
      transition(snap, "open", "Abrindo elytra")
      cycle.jumpAt = nil
    end
  elseif phase == "open" then
    if aerial.gliding(snap) then
      transition(snap, cycle.forceBoost and "rocket" or "travel", cycle.forceBoost and "Recuperando altura" or "Aproximando")
    elseif not cycle.jumpAt or snap.now - cycle.jumpAt >= 0.15 then
      native.jump(snap)
      cycle.jumpAt = snap.now
    end
  elseif phase == "rocket" then
    if use(snap, "FireworkRocket", climb(snap)) then
      cycle.boosted, cycle.forceBoost = true, nil
      transition(snap, "climb", "Ganhando altura")
    end
  elseif phase == "climb" then
    if elapsed >= 0.25 / pace and snap.eye.Y > value.root.Position.Y + units.toWorld(2) then
      transition(snap, "travel", "Planando até o alvo")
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
    if geometry.grounded(snap) then
      stop("Pousou sem acertar — reinicie")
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
      local horizontal = units.toBlocks(flat).Magnitude
      local relative = units.toBlocks(value.root.AssemblyLinearVelocity - snap.root.AssemblyLinearVelocity) * FLAT
      local retreating = flat.Magnitude > 0.001 and relative:Dot(flat.Unit) > 1
      if horizontal > 6 or horizontal > 3 and retreating then
        reachable = false
      end
      if reachable then
        cycle.at = snap.now
      elseif get("MCMaceLance") and cycle.lunges < get("MCMaceLunges") and native.find(snap, "spear", true) then
        transition(snap, "lunge", "Preparando lança")
      else
        fly(snap)
      end
    elseif get("MCMaceApproachRocket") and not cycle.boosted and elapsed > 0.1 / pace and value.distance > 8 then
      transition(snap, "rocket", "Subindo com foguete")
    end
  end
end
function Combo.aim(snap, dt)
  if not cycle then
    return
  end
  if geometry.grounded(snap) then
    stop("Pousou — reinicie")
    return
  end
  local phase, direction, point = cycle.phase
  if phase == "climb" or phase == "rocket" or cycle.forceBoost and (phase == "open" or phase == "equip") then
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
  provides = { "setup", "reset", "resume", "busy", "active", "status", "start", "attackTarget", "launching", "signal", "observe", "step", "aim" },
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
    Aerial = { "choose", "mace", "feasible", "hasArmour", "point", "release", "target", "armour", "gliding", "intercept", "aim" },
    Mace = { "busy", "outcome", "status", "selected", "lock", "committed" },
    Native = { "snapshot", "blocked", "find", "realAim", "jump", "use", "equip", "charge", "attack" },
    Geometry = { "grounded" },
    Units = { "toBlocks", "toWorld", "offset", "distance" },
    Target = { "recent", "abandon" },
    Utils = { "getConfigValue" },
  },
}
return Combo
