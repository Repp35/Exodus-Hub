-- [[ mcpcombo ]]
--!optimize 2
local Combo = {}
local aerial, mace, native, geometry, units, target, utils
local cycle, message, cleanup = nil, "Pronto", nil
-- Fixed combo cadence, measured from the swing, not added after confirmation.
local RESTART_DELAY, EQUIP_SETTLE, GLIDE_RETRY, LOS_GRACE = 0.375, 0.1, 0.15, 0.15
local FIRST_FLIGHT_MIN, FIRST_CLIMB_MAX = 0.125, 0.3
local paused, seen, observed = false, 0, nil
local FLAT, UP = Vector3.new(1, 0, 1), Vector3.yAxis
Combo.__config = {
  schema = {
    MCMaceContinue = "boolean",
    MCMaceMaxErrors = "rate",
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
  legacy = { "MCMaceAutoCombo", "MCMaceTempo" },
  constraints = {
    MCMaceMaxErrors = { min = 1, max = 10 },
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
  if cycle then
    if snap and snap.character == cycle.character and cycle.moving then
      snap.humanoid:Move(Vector3.zero, false)
    end
    cleanup = { character = cycle.character, previous = cycle.previous, at = snap and snap.now or os.clock() }
    mace.reset(pause == true)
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
function Combo.restoreArmour(snap)
  if not cleanup or cycle then
    return false
  end
  if cleanup.character ~= snap.character then
    cleanup = nil
    return false
  end
  local chest = snap.character:GetAttribute("ArmorChest")
  if (tonumber(chest) or 0) > 0 and not aerial.gliding(snap) then
    local held = snap.character:FindFirstChildOfClass("Tool")
    if
      held
      and (held:GetAttribute("ClassItem") == "SwapChestplate" or geometry.stats(held).type == "mace")
      and cleanup.previous
      and held ~= cleanup.previous
    then
      if not native.restore(snap, cleanup.previous, true) then
        return true
      end
    end
    if cleanup.requested or snap.now - cleanup.at >= 0.35 then
      cleanup = nil
    end
    return false
  end
  if native.blocked(snap) then
    return true
  end
  if not aerial.hasArmour(snap, false) then
    message = "Peitoral indisponível na hotbar"
    cleanup = nil
    return false
  end
  cleanup.requested = true
  aerial.armour(snap, false)
  return true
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
local function above(snap, value) return value and value.root and value.root.Parent and snap.root.Position.Y >= value.root.Position.Y + units.toWorld(1.5) end
local function opponent(snap)
  local value = cycle and aerial.target(snap, cycle.target.player, math.huge)
  return value and value.character == cycle.target.character and value or nil
end
local function retry(snap, reason)
  if not cycle or not cycle.rocketCombo then
    stop(reason or "Errou — reinicie")
    return
  end
  if snap.now - (cycle.retryAt or -math.huge) < 0.2 then
    return
  end
  cycle.retryAt = snap.now
  cycle.airborne = not geometry.grounded(snap)
  cycle.firstFlightAt = nil
  cycle.strikePass = nil
  cycle.errors += 1
  if cycle.errors >= get("MCMaceMaxErrors") then
    stop("Limite de erros — clique para reiniciar")
    return
  end
  aerial.release()
  mace.reset(false)
  mace.lock(snap, cycle.target)
  mace.resume()
  local high = above(snap, cycle.target)
  cycle.boosted, cycle.forceBoost, cycle.rocketDirection = nil, not high, high and "down" or "up"
  cycle.rocketRequired = true
  cycle.climbFrom, cycle.rocketRequest, cycle.jumpAt = nil, nil, nil
  cycle.restartAt, cycle.redirectRebound = nil, nil
  cycle.approachGap, cycle.approachAt = nil, nil
  cycle.upDeadline = snap.now + 2.5
  if cycle.moving then
    snap.humanoid:Move(Vector3.zero, false)
    cycle.moving = nil
  end
  transition(snap, aerial.gliding(snap) and "rocket" or "approach-equip", reason or "Tentando novamente")
end
function Combo.start(snap, mode, preferred, attack)
  if cycle then
    return false, "Use Parar PvP antes de iniciar outro combo."
  end
  if mode ~= "rocket" then
    return false
  end
  if native.blocked(snap) or paused then
    return false, "Aguarde a ação atual."
  end
  local value = aerial.acquire(snap, get("MCMaceChaseMargin") + 3, preferred)
  if not value or not aerial.feasible(snap, value) then
    return false, "Nenhum oponente acessível."
  end
  mace.lock(snap, value)
  local outcome = mace.outcome()
  cleanup = nil
  cycle = {
    previous = native.weapon(snap, value),
    character = snap.character,
    mode = mode,
    rocketCombo = mode == "rocket",
    rocketDirection = mode == "rocket" and "up" or nil,
    target = value,
    attack = attack == true,
    continuation = false,
    airborne = not geometry.grounded(snap),
    firstFlightAt = aerial.gliding(snap) and snap.now or nil,
    lunges = 0,
    errors = 0,
    outcome = outcome and outcome.serial or 0,
    phase = aerial.gliding(snap) and "travel" or mode == "rocket" and "equip" or "air",
    at = snap.now,
    upDeadline = snap.now + 2.5,
  }
  if mode == "rocket" and get("MCMaceElytra") then
    if above(snap, value) then
      cycle.rocketDirection = "down"
      transition(snap, aerial.gliding(snap) and "travel" or "approach-equip", "Aproximando do alvo")
    elseif aerial.gliding(snap) then
      transition(snap, "climb", "Ganhando altura")
    else
      transition(snap, "equip", "Preparando subida")
    end
  end
  return true
end
function Combo.launching() return cycle ~= nil and cycle.phase ~= "air" end
function Combo.attackTarget() return cycle and cycle.attack and cycle.target or nil end
function Combo.signal(snap, mode, preferred)
  if mode == "rocket" and (get("MCMaceLance") or get("MCMaceElytra") or get("MCMaceApproachRocket")) then
    return Combo.start(snap, mode, preferred, true)
  end
  return false
end
function Combo.observe(snap)
  if cycle and cycle.continuation and not get("MCMaceContinue") then
    Combo.reset("Continuação desligada")
  end
  local outcome = mace.outcome()
  if outcome and outcome.serial > seen then
    seen = outcome.serial
  end
  local current = {
    character = snap.character,
    rocket = snap.character:GetAttribute("RocketBoostSerial"),
  }
  local previous = observed
  observed = current
  if cycle or paused or not previous or previous.character ~= snap.character then
    return
  end
  if current.rocket ~= nil and current.rocket ~= previous.rocket then
    Combo.signal(snap, "rocket")
  end
end
local function aimPoint(snap, lead)
  local point = aerial.point(cycle.target, lead or 0, false)
  local delta = point - snap.eye
  return point, delta.Magnitude > 0.001 and delta.Unit or snap.camera.CFrame.LookVector
end
local function aimOpponent(snap, value)
  local tool = aerial.mace(snap, false)
  local direction = tool and geometry.direction(snap, value, tool)
  if not direction then
    local delta = aerial.point(value, 0, false) - snap.eye
    if delta.Magnitude < 0.001 then
      return false
    end
    direction = delta.Unit
  end
  return aerial.aim(snap, direction, 1 / 15, 3600)
end
local function climb(snap)
  if cycle.rocketCombo or cycle.rocketDirection == "up" then
    return UP
  end
  local flat = (cycle.target.root.Position - snap.root.Position) * FLAT
  flat = flat.Magnitude > 0.001 and flat.Unit or Vector3.new(0, 0, -1)
  local pitch = math.rad(get("MCMaceClimbPitch"))
  return flat * math.cos(pitch) + UP * math.sin(pitch)
end
local function aligned(snap, direction) return native.realAim(snap):Dot(direction) >= math.cos(math.rad(2)) end
local function use(snap, kind, direction)
  local tool = native.find(snap, kind, true)
  if not tool then
    return false
  end
  if kind == "FireworkRocket" then
    if not aerial.gliding(snap) then
      return false
    end
    aerial.aim(snap, direction, 1 / 15, 3600)
    return native.use(snap, tool, direction)
  end
  return aligned(snap, direction) and native.use(snap, tool, direction)
end
local function fly(snap, retrying)
  if get("MCMaceElytra") and aerial.hasArmour(snap, true) then
    cycle.forceBoost = not above(snap, cycle.target)
    cycle.rocketDirection = cycle.forceBoost and "up" or "down"
    if cycle.forceBoost then
      if not geometry.rocketClear(snap) then
        stop("Foguete bloqueado pelo teto")
        return
      end
      cycle.upDeadline = snap.now + 2.5
    elseif aerial.gliding(snap) then
      transition(snap, "travel", "Aproximando do alvo")
      return
    else
      transition(snap, "face", "Mirando no alvo")
      return
    end
    if cycle.forceBoost and not native.find(snap, "FireworkRocket", true) then
      if not above(snap, cycle.target) then
        retry(snap, "Sem foguete para recuperar altura")
        return
      end
      cycle.forceBoost = false
    end
    transition(snap, "equip", "Equipando elytra")
  else
    retry(snap, "Sem elytra para aproximar")
  end
end
function Combo.step(snap)
  if not cycle then
    return
  end
  if cycle.character ~= snap.character then
    stop("Combo encerrado")
    return
  end
  -- A grounded frame only counts as a miss after this attempt has left the ground.
  -- Do not count the initial preparation or every grounded frame as a new miss.
  if geometry.grounded(snap) then
    if cycle.airborne then
      retry(snap, "Pousou — golpe perdido")
      return
    end
  else
    cycle.airborne = true
    if not cycle.continuation and not cycle.firstFlightAt and aerial.gliding(snap) then
      cycle.firstFlightAt = snap.now
    end
  end
  -- Consume confirmed hits before any transient movement or visibility checks.
  if mace.confirming() then
    return
  end
  local outcome = mace.outcome()
  if outcome and outcome.serial > cycle.outcome then
    cycle.outcome = outcome.serial
    if outcome.reason == "Oponente derrotado" then
      Combo.reset("Oponente derrotado")
      return
    end
    if not outcome.hit then
      cycle.lunges, cycle.boosted = 0, nil
      retry(snap, "Golpe não confirmado — tentando novamente")
      return
    end
    if not get("MCMaceContinue") then
      Combo.reset("Concluído")
      return
    end
    mace.resume()
    cycle.errors = 0
    cycle.strikePass = nil
    cycle.attack, cycle.continuation = true, true
    cycle.lunges, cycle.boosted = 0, nil
    cycle.forceBoost, cycle.rocketDirection = nil, "down"
    cycle.climbFrom, cycle.jumpAt, cycle.rocketRequest = nil, nil, nil
    cycle.approachGap, cycle.approachAt = nil, nil
    cycle.restartAt = (outcome.attackAt or outcome.at or snap.now) + RESTART_DELAY
    cycle.rocketRequired = true
    cycle.lostAt = nil
    cycle.redirectRebound = true
    if outcome.target and outcome.target.character == cycle.target.character then
      mace.lock(snap, outcome.target)
    end
    cycle.upDeadline = snap.now + 2.5
    if cycle.moving then
      snap.humanoid:Move(Vector3.zero, false)
      cycle.moving = nil
    end
    aerial.release()
    transition(snap, "recover", "Reiniciando após acerto")
  end
  local value = opponent(snap)
  if not mace.confirming() then
    local limit = get("MCMaceChaseMargin") + 3
    local phase = cycle.phase
    local descending = not geometry.grounded(snap)
      and snap.root.AssemblyLinearVelocity.Y < 0
      and (phase == "face" or phase == "approach-equip" or phase == "approach-open" or phase == "travel" or phase == "cut" or phase == "air")
    local valid = value
      and aerial.feasible(snap, value)
      and aerial.horizontal(snap, value) <= limit
      and (not descending or snap.root.Position.Y > value.root.Position.Y or cycle.strikePass or cycle.rocketRequired or cycle.continuation)
    if not valid then
      aerial.release()
      if value and value.humanoid.Health > 0 and aerial.horizontal(snap, value) <= limit then
        cycle.lostAt = cycle.lostAt or snap.now
        if snap.now - cycle.lostAt < LOS_GRACE then
          return
        end
      end
      local nearest = aerial.acquire(snap, limit)
      if nearest then
        if nearest.character ~= cycle.target.character then
          mace.lock(snap, nearest)
          cycle.approachGap, cycle.approachAt = nil, snap.now
        end
        cycle.lostAt = nil
        value = nearest
      else
        mace.reset(false)
        stop("Nenhum alvo acessível")
        return
      end
    else
      cycle.lostAt = nil
    end
  end
  if not value then
    if cycle.target and cycle.target.humanoid and cycle.target.humanoid.Health <= 0 then
      Combo.reset("Oponente derrotado")
    else
      retry(snap, "Alvo temporariamente perdido")
    end
    return
  end
  cycle.target = value
  if aerial.horizontal(snap, value) > get("MCMaceChaseMargin") + 3 then
    stop("Alvo fora do alcance")
    return
  end
  local phase, elapsed = cycle.phase, snap.now - cycle.at
  local initialFlightReady = cycle.continuation or cycle.firstFlightAt ~= nil and snap.now - cycle.firstFlightAt >= FIRST_FLIGHT_MIN
  if phase == "air" and mace.committed(snap) then
    return
  end
  local upward = phase == "climb" or cycle.rocketDirection == "up" and (phase == "equip" or phase == "open" or phase == "rocket" or phase == "rocket-confirm")
  if (upward or phase == "rocket") and not geometry.rocketClear(snap) then
    if not upward then
      cycle.boosted = true
      transition(snap, "travel", "Aproximando sem foguete")
    else
      stop("Foguete bloqueado pelo teto")
    end
    return
  end
  if upward and snap.now > (cycle.upDeadline or cycle.at + 2.5) then
    stop("Subida não confirmou")
    return
  end
  if phase ~= "air" and phase ~= "travel" and phase ~= "climb" and phase ~= "rocket-confirm" and elapsed > 3 then
    retry(snap, "Ação não confirmou — reinicie")
    return
  end
  if phase == "recover" then
    if snap.now < (cycle.restartAt or cycle.at + RESTART_DELAY) then
      return
    end
    cycle.rocketDirection, cycle.forceBoost = "down", nil
    if get("MCMaceElytra") and aerial.hasArmour(snap, true) then
      if aerial.gliding(snap) then
        transition(snap, "approach-open", "Redirecionando elytra")
      else
        transition(snap, "approach-equip", "Equipando elytra após acerto")
        aerial.armour(snap, true)
      end
    else
      cycle.redirectRebound = nil
      transition(snap, "air", "Continuando sem elytra")
    end
  elseif phase == "equip" then
    if aerial.armour(snap, true) then
      transition(snap, "open", "Abrindo elytra")
      cycle.jumpAt = nil
    end
  elseif phase == "open" then
    if aerial.gliding(snap) then
      local rocket = cycle.rocketCombo or cycle.forceBoost
      transition(
        snap,
        rocket and "rocket" or "travel",
        rocket and (cycle.rocketDirection == "down" and "Descendo no alvo" or "Recuperando altura") or "Aproximando"
      )
    elseif elapsed >= EQUIP_SETTLE and (not cycle.jumpAt or snap.now - cycle.jumpAt >= GLIDE_RETRY) then
      if native.jump(snap, true) then
        cycle.jumpAt = snap.now
      end
    end
  elseif phase == "rocket" then
    if not aerial.gliding(snap) then
      cycle.rocketRequired = true
      transition(snap, "approach-equip", "Reabrindo elytra")
      return
    end
    if cycle.rocketDirection == "up" and above(snap, value) then
      cycle.rocketDirection, cycle.forceBoost = "down", nil
      if not cycle.rocketRequired then
        transition(snap, "travel", "Aproximando do alvo")
        return
      end
    end
    local _, direction = aimPoint(snap, 0)
    if cycle.rocketDirection == "up" then
      direction = climb(snap)
    end
    local previous = snap.character:GetAttribute("RocketBoostSerial")
    if use(snap, "FireworkRocket", direction) then
      cycle.climbFrom = cycle.rocketDirection == "up" and snap.root.Position.Y or nil
      cycle.rocketRequest = previous
      transition(snap, "rocket-confirm", "Confirmando foguete")
    end
  elseif phase == "rocket-confirm" then
    local serial = snap.character:GetAttribute("RocketBoostSerial")
    if serial ~= cycle.rocketRequest and serial ~= nil then
      cycle.boosted, cycle.forceBoost = true, nil
      cycle.rocketRequired = nil
      cycle.approachGap, cycle.approachAt = nil, snap.now
      transition(snap, cycle.rocketDirection == "up" and "climb" or "travel", cycle.rocketDirection == "up" and "Ganhando altura" or "Descendo no alvo")
    elseif elapsed > 0.8 then
      retry(snap, "Foguete não confirmou")
    end
  elseif phase == "climb" then
    local first = not cycle.continuation
    local climbLimit = first and FIRST_CLIMB_MAX or 1.2
    if above(snap, value) and (not first or elapsed >= FIRST_FLIGHT_MIN) then
      cycle.rocketDirection, cycle.climbFrom = "down", nil
      cycle.boosted = nil
      cycle.rocketRequired = true
      transition(snap, "rise-cut", "Encerrando subida")
      aimOpponent(snap, value)
    elseif elapsed >= climbLimit then
      stop("Altura insuficiente")
    end
  elseif phase == "rise-cut" then
    -- Keep aiming at the opponent throughout the armor swap.
    aimOpponent(snap, value)
    if aerial.armour(snap, false) and not aerial.gliding(snap) then
      transition(snap, "face", "Mirando no alvo")
    end
  elseif phase == "face" then
    if aimOpponent(snap, value) then
      local tool = aerial.mace(snap, false)
      local reach = tool and geometry.stats(tool).reach or 3
      local reachable = aerial.intercept(snap, value)
      local redirect = cycle.redirectRebound and snap.root.AssemblyLinearVelocity.Y > 0 and get("MCMaceElytra") and aerial.hasArmour(snap, true)
      if
        initialFlightReady
        and not cycle.rocketRequired
        and not redirect
        and (aerial.distance(snap, value) <= reach + 1 or reachable)
        and snap.root.Position.Y > value.root.Position.Y
      then
        cycle.redirectRebound = nil
        if tool then
          native.equip(snap, tool)
        end
        transition(snap, "air", "Alinhando golpe")
      else
        transition(snap, "approach-equip", "Equipando elytra para aproximar")
      end
    end
  elseif phase == "approach-equip" then
    if aerial.armour(snap, true) then
      cycle.jumpAt = nil
      transition(snap, "approach-open", "Abrindo elytra para aproximar")
    end
  elseif phase == "approach-open" then
    if aerial.gliding(snap) then
      cycle.boosted = nil
      cycle.approachGap = aerial.distance(snap, value)
      cycle.approachAt = snap.now
      local redirect = cycle.redirectRebound or cycle.rocketRequired
      cycle.redirectRebound = nil
      if redirect and geometry.rocketClear(snap) and native.find(snap, "FireworkRocket", true) then
        cycle.rocketDirection = above(snap, value) and "down" or (cycle.forceBoost and "up" or "down")
        cycle.rocketRequired = true
        transition(snap, "rocket", "Redirecionando impulso ao alvo")
      else
        transition(snap, "travel", "Voando até o alvo")
      end
    elseif elapsed >= EQUIP_SETTLE and (not cycle.jumpAt or snap.now - cycle.jumpAt >= GLIDE_RETRY) then
      if native.jump(snap, true) then
        cycle.jumpAt = snap.now
      end
    end
  elseif phase == "cut" then
    aimOpponent(snap, value)
    if aerial.armour(snap, false) and not aerial.gliding(snap) then
      local tool = aerial.mace(snap, false)
      if tool and native.equip(snap, tool) then
        cycle.strikePass = true
        transition(snap, "air", "Alinhando aproximação")
        mace.prepare(snap, value)
        mace.strike(snap)
      end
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
      -- No airborne attempt yet: prepare the flight without registering a miss.
      transition(snap, "approach-equip", "Preparando decolagem")
      return
    end
    local point = aerial.point(value, 0.1, true)
    local flat = (point - snap.root.Position) * FLAT
    if flat.Magnitude > 0.05 and not aerial.gliding(snap) then
      snap.humanoid:Move(flat.Unit, false)
      cycle.moving = true
    end
    if
      not cycle.strikePass
      and snap.root.Position.Y <= value.root.Position.Y
      and (cycle.rocketCombo or get("MCMaceElytra") and aerial.hasArmour(snap, true) and native.find(snap, "FireworkRocket", true))
    then
      if cycle.moving then
        snap.humanoid:Move(Vector3.zero, false)
        cycle.moving = nil
      end
      cycle.rocketDirection = "up"
      fly(snap, true)
      return
    end
    if phase == "air" then
      if cycle.strikePass then
        -- Once armor is restored, finish this descent before considering another flight.
        if snap.root.Position.Y > value.root.Position.Y then
          return
        end
        cycle.strikePass = nil
        retry(snap, "Janela de golpe perdida — tentando novamente")
        return
      end
      if cycle.rocketRequired then
        transition(snap, "approach-equip", "Preparando novo foguete")
        return
      end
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
    elseif phase == "travel" then
      if cycle.rocketRequired then
        transition(snap, aerial.gliding(snap) and "rocket" or "approach-equip", "Preparando novo foguete")
        return
      end
      local tool = aerial.mace(snap, false)
      local reach = tool and geometry.stats(tool).reach or 3
      local delta = aerial.point(value, 0, false) - snap.eye
      local relative = snap.root.AssemblyLinearVelocity - value.root.AssemblyLinearVelocity
      local closing = delta.Magnitude > 0.001 and math.max(0, units.toBlocks(relative:Dot(delta.Unit))) or 0
      -- Use the 4–5 block pre-swap pattern, with bounded compensation for rapid closing.
      local lead = math.max(EQUIP_SETTLE, get("MCMaceSwapLead"))
      local window = reach + math.clamp(closing * lead, 1.5, 4)
      if
        initialFlightReady
        and aerial.distance(snap, value) <= window
        and snap.root.Position.Y > value.root.Position.Y
        and snap.root.AssemblyLinearVelocity.Y < 0
      then
        transition(snap, "cut", "Trocando para o peitoral")
        aimOpponent(snap, value)
        aerial.armour(snap, false)
      else
        local gap = aerial.distance(snap, value)
        if not cycle.approachGap or gap < cycle.approachGap - 0.2 then
          cycle.approachGap, cycle.approachAt = gap, snap.now
        end
        local idle = snap.now - (cycle.approachAt or cycle.at)
        if get("MCMaceApproachRocket") and not cycle.boosted and idle > 0.25 and gap > 6 then
          cycle.rocketDirection = "down"
          transition(snap, "rocket", "Usando foguete no alvo")
        elseif idle > 1.5 and snap.root.AssemblyLinearVelocity.Y <= 0 then
          retry(snap, "Aproximação sem progresso")
        end
      end
    end
  end
end
function Combo.aim(snap, dt)
  if not cycle or cycle.character ~= snap.character then
    aerial.release()
    return
  end
  if native.blocked(snap) then
    return
  end
  local value = opponent(snap)
  if not value or not aerial.feasible(snap, value) or aerial.horizontal(snap, value) > get("MCMaceChaseMargin") + 3 then
    aerial.release()
    return
  end
  local phase, direction, point = cycle.phase
  if
    geometry.grounded(snap)
    and phase ~= "equip"
    and phase ~= "open"
    and phase ~= "rocket"
    and phase ~= "recover"
    and phase ~= "approach-equip"
    and phase ~= "approach-open"
    and phase ~= "rocket-confirm"
  then
    aerial.release()
    return
  end
  if phase == "rise-cut" or phase == "face" or phase == "cut" or phase == "air" then
    aimOpponent(snap, value)
    return
  end
  if phase == "recover" and snap.now < (cycle.restartAt or cycle.at + RESTART_DELAY) then
    aerial.release()
    return
  end
  local upward = phase == "climb" or cycle.rocketDirection == "up" and (phase == "rocket" or phase == "rocket-confirm" or phase == "open" or phase == "equip")
  if (upward or phase == "rocket") and not geometry.rocketClear(snap) then
    aerial.release()
    return
  end
  if upward and snap.now > (cycle.upDeadline or cycle.at + 2.5) then
    aerial.release()
    return
  end
  if phase == "climb" or cycle.rocketDirection == "up" and (phase == "rocket" or phase == "rocket-confirm" or phase == "open" or phase == "equip") then
    direction = climb(snap)
  else
    point, direction = aimPoint(snap, 0)
    if phase == "rocket" or phase == "rocket-confirm" then
      -- The camera and actual firework input must agree on exactly the same vector.
      point = nil
    end
    if not aerial.feasible(snap, value) or aerial.horizontal(snap, value) > get("MCMaceChaseMargin") + 3 then
      aerial.release()
      return
    end
  end
  local speed = get("MCMaceAimSpeed")
  aerial.aim(snap, direction, dt, speed, point)
end
Combo.__contract = {
  provides = {
    "setup",
    "reset",
    "restoreArmour",
    "resume",
    "busy",
    "active",
    "status",
    "start",
    "attackTarget",
    "launching",
    "signal",
    "observe",
    "step",
    "aim",
  },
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
    Aerial = {
      "choose",
      "mace",
      "feasible",
      "hasArmour",
      "point",
      "distance",
      "horizontal",
      "nearest",
      "acquire",
      "release",
      "target",
      "armour",
      "gliding",
      "intercept",
      "aim",
    },
    Mace = { "busy", "confirming", "reset", "resume", "outcome", "status", "selected", "lock", "committed", "prepare", "strike" },
    Native = { "snapshot", "blocked", "find", "realAim", "jump", "use", "equip", "charge", "attack", "weapon", "restore" },
    Geometry = { "grounded", "stats", "rocketClear", "direction" },
    Units = { "toBlocks", "toWorld", "offset", "distance" },
    Target = { "recent", "abandon" },
    Utils = { "getConfigValue" },
  },
}
return Combo
