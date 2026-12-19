-- [[ deflect_cooldown ]]
--!optimize 2

-- state
local DeflectCooldown = {}
local abilityAPI, nativeAccess
local utils
local gameInfo
local native, ids, constants
local cooldownConnection
local parriedConnection
local nativeParriedConnection
local nativeParriedSignal
local missConnection, missRemote
local cooldown
local signalAt
local heldAt
local deflectAttempt
local observedAbility
local blockingSince
local previousBlocking
local cooldownEpisode
local cooldownSignal
local parriedSignal
local epoch = 0
local changed
local evaluationDepth, evaluated = 0, false
local nextParriedAt = 0

-- config
local config = {
  COOLDOWN_RETRY = 0.5,
  HELD_COOLDOWN_INTERVAL = 0.05,
}

-- signals
local function finite(value)
  return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
function DeflectCooldown.observeDeflect(callback)
  return changed.connect(callback)
end
local function notify()
  evaluated = false
  changed.emit(DeflectCooldown.getDeflectCooldownState())
end
function DeflectCooldown.beginEvaluation()
  if evaluationDepth == 0 then
    evaluated = false
  end
  evaluationDepth += 1
end
function DeflectCooldown.endEvaluation()
  evaluationDepth = math.max(0, evaluationDepth - 1)
end
local function disconnect(connection)
  if not connection then
    return
  end
  if utils then
    utils.untrackGlobal(connection)
  end
  connection:Disconnect()
end
local function generatedRemote(id)
  return native.getRemote("generated", id)
end
local function confirmParry(native)
  if not cooldown or not utils then
    return
  end
  local now = os.clock()
  if native and cooldown.lastNativeParriedAt and now - cooldown.lastNativeParriedAt < constants.parry.MIN_INTERVAL then
    return
  end
  if native then
    cooldown.lastNativeParriedAt = now
  end
  cooldown.serverMissAt = nil
  cooldown.lastParriedAt = now
  cooldown.confirmationVersion = (cooldown.confirmationVersion or 0) + 1
  cooldown.active, cooldown.rawActive, cooldown.endsAt, cooldown.lastEventAt = false, false, nil, now
  if deflectAttempt then
    deflectAttempt.missed, deflectAttempt.confirmed = false, true
  end
  notify()
end

-- server
function DeflectCooldown.getDeflectServerEvents()
  local first, second = generatedRemote(ids.COOLDOWN_REMOTE), generatedRemote(ids.PARRIED_REMOTE)
  if not first and not second then
    return nil
  end
  return { cooldown = first and first.OnClientEvent or nil, parried = second and second.OnClientEvent or nil }
end
function DeflectCooldown.decodeDeflectServerEvent(abilityId, eventId, value)
  if abilityId ~= ids.DEFLECT then
    return nil
  end
  if eventId == ids.COOLDOWN_EVENT and finite(value) then
    return value > 0 and "started" or "reset", math.max(value, 0)
  end
  if eventId == ids.COOLDOWN_STOP then
    return "stopped", 0
  end
  return nil
end
function DeflectCooldown.getHeldDeflectServerCooldown()
  local ability = abilityAPI.getDeflectAbility()
  if not ability then
    return nil
  end
  local duration, received = ability.HeldServerCooldown, ability.HeldServerCooldownAt
  if finite(duration) and duration > 0 and finite(received) then
    return duration, received
  end
  return nil
end
function DeflectCooldown.recordDeflectAttempt(pressedAt)
  evaluated = false
  if not finite(pressedAt) or pressedAt <= 0 then
    return
  end
  local ability = gameInfo and abilityAPI.getDeflectAbility()
  if ability ~= observedAbility then
    observedAbility, deflectAttempt, blockingSince, previousBlocking = ability, nil, nil, nil
  end
  if deflectAttempt and pressedAt <= deflectAttempt.pressedAt then
    return
  end
  local remaining = ability and ability.DeflectCooldown
  deflectAttempt = {
    pressedAt = pressedAt,
    missed = false,
    initialDeflectCooldown = finite(remaining) and remaining > 0 and remaining or nil,
    acceptedAt = abilityAPI.getLastAcceptedDeflectAt(),
  }
end

-- deflect
function DeflectCooldown.getDeflectCooldownState()
  if not cooldown or not utils or not gameInfo then
    return nil
  end
  if evaluationDepth > 0 and evaluated then
    return cooldown
  end
  local time = os.clock()
  if cooldownConnection and cooldownConnection.Connected == false then
    disconnect(cooldownConnection)
    cooldownConnection = nil
    cooldown.rawActive, cooldown.endsAt, cooldown.serverKnown, signalAt = false, nil, false, 0
  end
  if parriedConnection and parriedConnection.Connected == false then
    disconnect(parriedConnection)
    parriedConnection = nil
  end

  -- refreshing
  if time >= signalAt then
    signalAt = time + config.COOLDOWN_RETRY
    local endpoint = native.getRemote("game", "BallMiss")
    if endpoint ~= missRemote or (missConnection and missConnection.Connected == false) then
      disconnect(missConnection)
      missConnection, missRemote = nil, endpoint
    end
    if endpoint and not missConnection then
      local owner = epoch
      missConnection = endpoint.OnClientEvent:Connect(function()
        if owner ~= epoch or not cooldown then
          return
        end
        cooldown.serverMissAt = os.clock()
        if deflectAttempt then
          deflectAttempt.missed = true
        end
        notify()
      end)
      utils.trackGlobal(missConnection)
    end
    local signals = DeflectCooldown.getDeflectServerEvents()
    local signal = signals and signals.cooldown
    if cooldownSignal ~= signal then
      disconnect(cooldownConnection)
      cooldownConnection, cooldownSignal = nil, signal
      cooldown.rawActive, cooldown.endsAt, cooldown.serverKnown = false, nil, false
    end
    if signal and not cooldownConnection then
      local owner = epoch
      cooldownConnection = signals.cooldown:Connect(function(abilityId, eventId, value)
        if owner ~= epoch or cooldownSignal ~= signal or not cooldown then
          return
        end
        local kind, duration = DeflectCooldown.decodeDeflectServerEvent(abilityId, eventId, value)
        if not kind then
          return
        end
        cooldown.known, cooldown.serverKnown, cooldown.lastEventAt = true, true, os.clock()
        cooldown.rawActive = kind == "started"
        if kind == "started" then
          cooldown.lastStartedAt = cooldown.lastEventAt
        end
        cooldown.endsAt = cooldown.rawActive and cooldown.lastEventAt + duration or nil
        notify()
      end)
      utils.trackGlobal(cooldownConnection)
    end
  end

  -- parried
  if time >= nextParriedAt then
    nextParriedAt = time + config.COOLDOWN_RETRY
    local native = abilityAPI.getParrySignal()
    if nativeParriedSignal ~= native or (nativeParriedConnection and nativeParriedConnection.Connected == false) then
      disconnect(nativeParriedConnection)
      nativeParriedConnection, nativeParriedSignal = nil, native
    end
    if native and not nativeParriedConnection then
      local owner = epoch
      nativeParriedConnection = native:Connect(function(kind, ownerId)
        local player = utils and utils.getLocalPlayer()
        if owner == epoch and nativeParriedSignal == native and kind == "parry" and player and ownerId == player.UserId then
          confirmParry(true)
        end
      end)
      utils.trackGlobal(nativeParriedConnection)
    end
    local signals = DeflectCooldown.getDeflectServerEvents()
    local signal = signals and signals.parried
    if parriedSignal ~= signal then
      disconnect(parriedConnection)
      parriedConnection, parriedSignal = nil, signal
    end
    if signal and not parriedConnection then
      local owner = epoch
      parriedConnection = signals.parried:Connect(function()
        if owner ~= epoch or parriedSignal ~= signal or not cooldown then
          return
        end
        if nativeParriedConnection and nativeParriedConnection.Connected ~= false then
          cooldown.active, cooldown.rawActive, cooldown.endsAt, cooldown.lastEventAt = false, false, nil, os.clock()
          notify()
        else
          confirmParry(false)
        end
      end)
      utils.trackGlobal(parriedConnection)
    end
  end
  if not cooldown.rawActive and time >= heldAt then
    heldAt = time + config.HELD_COOLDOWN_INTERVAL
    local duration, received = DeflectCooldown.getHeldDeflectServerCooldown()
    if duration and received and received <= time and time < received + duration and received > cooldown.lastEventAt + 0.01 then
      cooldown.known, cooldown.serverKnown, cooldown.rawActive, cooldown.lastEventAt, cooldown.endsAt = true, true, true, received, received + duration
      cooldown.lastStartedAt = received
    end
  end
  if cooldown.rawActive and finite(cooldown.endsAt) and time >= cooldown.endsAt then
    cooldown.rawActive, cooldown.endsAt = false, nil
  end

  -- sources
  local ability = abilityAPI.getDeflectAbility()
  if ability ~= observedAbility then
    observedAbility, deflectAttempt, blockingSince, previousBlocking = ability, nil, nil, nil
  end
  local localKnown = ability ~= nil and finite(ability.DeflectCooldown)
  local localRemaining = localKnown and math.max(0, ability.DeflectCooldown) or nil
  local held, heldStamp = ability and ability.HeldServerCooldown, ability and ability.HeldServerCooldownAt
  if localKnown and finite(held) and finite(heldStamp) then
    localRemaining = math.max(localRemaining, held - math.max(0, time - heldStamp))
  end
  local serverRemaining = cooldown.rawActive and finite(cooldown.endsAt) and math.max(0, cooldown.endsAt - time) or 0
  if localKnown then
    cooldown.known = true
  end
  local serverKnown = cooldown.serverKnown and cooldownConnection ~= nil and cooldownConnection.Connected ~= false
  if localKnown then
    cooldown.remaining, cooldown.source = localRemaining, "local"
  elseif serverKnown then
    cooldown.remaining, cooldown.source = serverRemaining, "server"
  else
    cooldown.remaining, cooldown.source = nil, "unknown"
  end
  cooldown.active = nil
  if cooldown.remaining ~= nil then
    cooldown.active = cooldown.remaining > 0
  end
  cooldown.blocking = cooldown.active
  cooldown.predictedReset = ability and finite(ability.PredictedResetUntil) and time < ability.PredictedResetUntil or false
  local acceptedAt = abilityAPI.getLastAcceptedDeflectAt()
  if
    finite(acceptedAt)
    and acceptedAt > 0
    and acceptedAt <= time
    and (not deflectAttempt or acceptedAt > math.max(deflectAttempt.pressedAt, deflectAttempt.nativePressAt or 0) + 0.000001)
  then
    DeflectCooldown.recordDeflectAttempt(acceptedAt)
  end
  local pendingAt = ability and ability.PendingPressAt
  local pendingUntil = ability and ability.PendingPredictUntil
  if finite(pendingAt) and pendingAt > 0 and pendingAt <= time then
    if deflectAttempt and pendingAt >= deflectAttempt.pressedAt and pendingAt - deflectAttempt.pressedAt <= 0.01 then
      deflectAttempt.nativePressAt = pendingAt
    else
      DeflectCooldown.recordDeflectAttempt(pendingAt)
    end
  end
  if deflectAttempt and finite(pendingAt) and finite(pendingUntil) and math.abs(pendingAt - deflectAttempt.pressedAt) <= 0.01 and pendingUntil >= pendingAt then
    deflectAttempt.windowEndsAt = pendingUntil
  end
  if cooldown.blocking then
    if previousBlocking ~= true then
      blockingSince = time
      cooldownEpisode = (cooldownEpisode or 0) + 1
      if deflectAttempt then
        deflectAttempt.initialDeflectCooldown = localRemaining
      end
    end
  elseif cooldown.blocking == false then
    if previousBlocking == true then
      cooldown.lastClearedAt = time
    end
    blockingSince = nil
  else
    blockingSince = nil
  end
  previousBlocking = cooldown.blocking
  cooldown.blockingSince, cooldown.episode = blockingSince, cooldownEpisode

  -- attempt
  local attempt = deflectAttempt
  local parried = attempt and (attempt.confirmed == true or (finite(cooldown.lastParriedAt) and cooldown.lastParriedAt >= attempt.pressedAt)) or false
  local windowEndsAt = attempt and attempt.windowEndsAt
  local pendingOpen = finite(windowEndsAt) and time < windowEndsAt
  local acceptedAttempt = attempt and finite(attempt.acceptedAt) and math.abs(attempt.acceptedAt - attempt.pressedAt) <= 0.01
  local localBlocked = localKnown and localRemaining > 0
  local episodeAttempt = attempt
    and finite(blockingSince)
    and finite(attempt.pressedAt)
    and attempt.pressedAt <= time
    and attempt.pressedAt >= blockingSince - 0.5
  local threshold = nil
  local missActive = false
  if localBlocked and episodeAttempt and acceptedAttempt and not parried and not pendingOpen and not cooldown.predictedReset then
    local duration = finite(attempt.initialDeflectCooldown) and attempt.initialDeflectCooldown or localRemaining
    threshold = math.clamp(duration * 0.65, 0.08, 0.22)
    missActive = time - math.max(blockingSince, attempt.pressedAt) >= threshold
    if missActive then
      attempt.missed = true
    end
  end
  if parried and attempt then
    attempt.missed = false
  end
  cooldown.pressAt = attempt and attempt.pressedAt or nil
  cooldown.missDeadline = pendingOpen and windowEndsAt or nil
  cooldown.windowEndsAt, cooldown.windowExpired = windowEndsAt, finite(windowEndsAt) and time >= windowEndsAt
  local ping = missActive and nativeAccess.getAveragePing() or 0
  cooldown.missConfirmed = missActive and finite(windowEndsAt) and time >= windowEndsAt + math.max(0, ping or 0) and not cooldown.predictedReset and not parried
  local serverMiss = attempt and finite(cooldown.serverMissAt) and cooldown.serverMissAt >= attempt.pressedAt and not parried
  if serverMiss then
    cooldown.missConfirmed = true
  end
  cooldown.pending = pendingOpen
  cooldown.acceptedAt = attempt and attempt.acceptedAt or nil
  cooldown.missThreshold = threshold
  cooldown.miss = not parried and (localBlocked and missActive or (not localBlocked and attempt and attempt.missed == true)) or false
  if serverMiss then
    cooldown.miss = true
  end
  cooldown.outcome = parried and "parried" or (cooldown.miss and "miss" or "pending")
  if parried then
    cooldown.phase = "reverted"
  elseif localBlocked and missActive then
    cooldown.phase = "miss_cooldown"
  elseif localBlocked then
    cooldown.phase = "cooldown_pending"
  elseif cooldown.miss then
    cooldown.phase = "miss_finished"
  elseif cooldown.blocking == false then
    cooldown.phase = "ready"
  else
    cooldown.phase = "unknown"
  end
  cooldown.localRemaining = localRemaining
  cooldown.serverRemaining = serverRemaining
  evaluated = evaluationDepth > 0
  return cooldown
end

-- lifecycle
function DeflectCooldown.step()
  if not utils then
    return
  end
  DeflectCooldown.getDeflectCooldownState()
end
function DeflectCooldown.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  if type(deps) ~= "table" or type(deps.Utils) ~= "table" or type(deps.GameInfo) ~= "table" then
    return false, "dependências ausentes: Utils ou GameInfo"
  end
  DeflectCooldown.teardown()
  abilityAPI, nativeAccess = deps.AbilityInfo, deps.NativeAccess
  utils, gameInfo, native, constants = deps.Utils, deps.GameInfo, deps.NativeAccess, deps.GameRules.constants
  ids = constants.ids
  changed = deps.Events.create("Cooldown.observer", utils.recordError)
  cooldown = { known = false, active = false, rawActive = false, lastEventAt = -math.huge, lastParriedAt = -math.huge }
  signalAt, heldAt = 0, 0
  deflectAttempt, observedAbility, blockingSince, previousBlocking, cooldownEpisode = nil, nil, nil, nil, 0
  nextParriedAt = 0
  local service = utils.getRunService()
  if not service or not service.Heartbeat then
    return false, "Heartbeat indisponível"
  end
  DeflectCooldown.getDeflectCooldownState()
  return true
end
function DeflectCooldown.teardown()
  disconnect(missConnection)
  missConnection, missRemote = nil, nil
  epoch += 1
  if changed then
    changed.clear()
  end
  changed, evaluationDepth, evaluated = nil, 0, false
  disconnect(nativeParriedConnection)
  nativeParriedConnection, nativeParriedSignal = nil, nil
  disconnect(cooldownConnection)
  disconnect(parriedConnection)
  cooldownConnection, parriedConnection = nil, nil
  cooldownSignal, parriedSignal = nil, nil
  cooldown, deflectAttempt, observedAbility, blockingSince, previousBlocking, cooldownEpisode = nil, nil, nil, nil, nil, nil
  utils, gameInfo = nil, nil
  abilityAPI, nativeAccess, native, ids, constants = nil, nil, nil, nil, nil
end

-- module
return DeflectCooldown
