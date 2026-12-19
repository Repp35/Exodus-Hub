-- [[ auto_parry ]]
--!optimize 2

-- state
local AutoParry = {}
local spam
local abilityAPI, matchState, nativeAccess
local utils
local gameInfo
local geometry
local cooldown
local sendMethod
local deadlineScope, deadlineToken, deadlineAt, wakeHandler
local ids, constants, players, ballInfo
local trainingConnection, trainingRemote
local trainingLockoutUntil, trainingAttemptUntil
local nextTrainingAt = 0
local epoch = 0
local getTrainingGeometry, getTrainingLatency, getAutoParryTiming, getTrainingCooldownState, recordTrainingDeflectAttempt, getProtectionState, bindTraining

-- config
local config = {
  TRAINING_RETRY = 0.5,
}

-- deadline
local function cancelDeadline()
  if deadlineScope and deadlineToken then
    deadlineScope.remove(deadlineToken)
  end
  deadlineToken, deadlineAt = nil, nil
end
local function scheduleDeadline(at)
  if not wakeHandler or not deadlineScope or at == math.huge then
    return
  end
  if deadlineAt and math.abs(deadlineAt - at) <= 0.001 then
    return
  end
  cancelDeadline()
  deadlineAt = at
  deadlineToken = deadlineScope.delay(math.max(0, at - os.clock()), function()
    deadlineToken, deadlineAt = nil, nil
    if wakeHandler then
      wakeHandler()
    end
  end)
end
function AutoParry.setWakeHandler(callback)
  wakeHandler = callback
  if not callback then
    cancelDeadline()
  end
end

-- state
local state = { generation = 0, cycle = 0, bound = false, connections = {}, phase = "detached", reason = "initial" }
local evaluating = false
local sending = false
local errorAt = -math.huge
local POLICY
local calls, firstCall, lastCall = {}, 1, 0

-- tracking
local function finite(v)
  return type(v) == "number" and v == v and math.abs(v) < math.huge
end
local function vector(v)
  return typeof(v) == "Vector3" and finite(v.X) and finite(v.Y) and finite(v.Z)
end
local function clock()
  return os.clock()
end
local function phase(reason)
  if reason ~= "outside_window" then
    cancelDeadline()
  end
  state.phase, state.reason = state.bound and "waiting" or "detached", reason
end
local function track(c)
  state.connections[#state.connections + 1] = c
  utils.trackCharacter(c)
end
local function resetFlight(reason)
  cancelDeadline()
  state.previousTargeted, state.previousFlight, state.previousStamp, state.departureFloor = nil, nil, nil, nil
  state.cycle += 1
  state.fired, state.shot, state.target, state.known = false, nil, -1, false
  state.timing, state.lastOwnPress, state.returnInterval, state.returnAt = nil, nil, nil, nil
  state.factor, state.factorAt, state.wasSpamActive, state.lastOwnAt = nil, nil, false, nil
  state.episodeAt, state.consumedParry, state.trackerEpoch = clock(), -math.huge, nil
  if state.tracker then
    state.tracker.reset()
  end
  phase(reason)
end
local function live()
  return state.bound
    and state.character.Parent ~= nil
    and state.root.Parent ~= nil
    and state.humanoid.Health > 0
    and utils.isActive()
    and utils.getConfigValue("AutoParry") ~= false
end
local function rate(now, record)
  while firstCall <= lastCall and calls[firstCall] <= now - 1 + 0.000001 do
    calls[firstCall] = nil
    firstCall += 1
  end
  if firstCall > lastCall then
    firstCall, lastCall = 1, 0
  elseif firstCall > 128 then
    local count = lastCall - firstCall + 1
    table.move(calls, firstCall, lastCall, 1)
    for index = count + 1, lastCall do
      calls[index] = nil
    end
    firstCall, lastCall = 1, count
  end
  if record then
    lastCall += 1
    calls[lastCall] = now
  end
  state.cps = lastCall - firstCall + 1
  if record then
    state.maxCps = math.max(state.maxCps or 0, state.cps)
  end
  return state.cps
end

-- observation
local function observe(value, now)
  local mode = value.mode == "training" and "training" or "match"
  if state.ball ~= value.ball or state.mode ~= mode or (mode == "training" and state.round ~= value.trainingRound) then
    resetFlight("new_ball")
    state.ball, state.mode, state.round = value.ball, mode, value.trainingRound
  end
  local report = value.targetSignals
  local targeted = value.targeted == true and value.targetUncertain ~= true
  if report and report.known then
    targeted = report.targeted == true
  end
  local raw = value.motion
  local stamp = raw and raw.serverTime or value.serverTime
  local flight = raw and raw.flightTime
  local sequence = raw and raw.seq or value.syncSequence
  local returned = targeted
    and state.previousTargeted == true
    and raw
    and raw.targetId == state.player.UserId
    and finite(stamp)
    and finite(state.previousStamp)
    and stamp > state.previousStamp
    and finite(flight)
    and finite(state.previousFlight)
    and flight < state.previousFlight - 0.0001
  if state.previousTargeted == true and not targeted then
    state.departureFloor = math.max(state.departureFloor or -math.huge, state.previousStamp or -math.huge)
  end
  if targeted and (state.previousTargeted ~= true or returned) then
    state.cycle += 1
    state.fired, state.shot, state.episodeAt = false, nil, now
  end
  if finite(stamp) and (not state.previousStamp or stamp >= state.previousStamp) then
    state.previousStamp, state.previousFlight, state.previousSequence = stamp, flight, sequence
  end
  state.previousTargeted = targeted
  state.known, state.target = targeted, targeted and state.player.UserId or value.targetId
  if targeted and finite(stamp) and stamp <= (state.departureFloor or -math.huge) then
    state.known = false
  end
  return state.known
end

-- timing
local function timing(value, now, explicitFactor, own)
  if not value or not state.root then
    return nil
  end
  own = own or state.root.Position
  local ping, raw, count = nativeAccess.getAveragePing()
  state.ping, state.pingRaw, state.pingSamples = ping, raw, count
  if not finite(ping) or ping < 0 then
    return nil
  end
  local configured = tonumber(utils.getConfigValue("AutoParryWindowFactor"))
  local base = finite(explicitFactor) and explicitFactor or (finite(configured) and configured or POLICY.DEFAULT_FACTOR)
  base = math.clamp(base, 0, POLICY.MAX_FACTOR)
  local result =
    getAutoParryTiming(value, own, { factor = base, ping = ping, frameLead = state.frameTime or 1 / 60, rootVelocity = state.root.AssemblyLinearVelocity })
  if not result then
    return nil
  end
  return result
end
local function cooldownState(mode)
  return mode == "training" and getTrainingCooldownState() or cooldown.getDeflectCooldownState()
end
local function ready(cd, mode)
  if not cd then
    return false
  end
  if mode == "training" then
    return cd.blocking == false
  end
  return (cd.source == "local" or cd.source == "server") and cd.blocking == false
end
local function usable(value, match)
  return gameInfo.isSnapshotValid(value)
    and not value.locked
    and value.ballCanMove ~= false
    and not value.frozen
    and (value.mode == "training" or (match or gameInfo.getGameContext()).inMatch)
end

-- recovery
local function recover(value, cd, now)
  local shot = state.shot
  if not state.fired or not shot then
    return
  end
  local training = state.mode == "training"
  local confirmed = training and value.trainingParryAt or cd.lastParriedAt
  local a = not training and abilityAPI.getDeflectAbility()
  local pending = a and tonumber(a.PendingPredictUntil) or 0
  local predicted = a and tonumber(a.PredictedResetUntil) or 0
  if cd.blocking == false and now >= math.max(shot.expires or math.huge, pending or 0, predicted or 0) and (not finite(confirmed) or confirmed < shot.at) then
    state.fired, state.shot = false, nil
    return
  end
  if cd.miss == true and cd.blocking == false and finite(cd.pressAt) and cd.pressAt >= shot.at - 0.001 then
    state.fired, state.shot = false, nil
    return
  end
  if not finite(confirmed) or confirmed <= state.consumedParry or (training and confirmed == shot.trainingConfirmation) then
    return
  end
  if (not training and confirmed < shot.at) or (training and confirmed < shot.serverTime) then
    return
  end
  if (training and value.targetId ~= state.player.UserId) or (not training and (not state.known or state.target ~= state.player.UserId)) then
    return
  end
  local version = value.syncVersion or value.syncSequence
  if not finite(version) or not finite(shot.version) or version == shot.version then
    return
  end
  local floor = training and confirmed - nativeAccess.getAveragePing()
    or utils.getWorkspace():GetServerTimeNow() - math.max(0, now - confirmed) - nativeAccess.getAveragePing()
  if not finite(value.serverTime) or value.serverTime <= shot.serverTime or value.serverTime < math.max(shot.serverTime, floor) then
    return
  end
  local predicted = gameInfo.getParrySnapshot(now, true, true, state.tracker.floor)
  if not predicted or predicted.ball ~= state.ball or not vector(predicted.velocity) then
    return
  end
  local delta = predicted.position - state.root.Position
  local incoming = delta:Dot(predicted.velocity - state.root.AssemblyLinearVelocity) < 0
  if not incoming and delta:Dot(delta) <= 8.5 * 8.5 and vector(value.syncDirection) and vector(value.realPosition) then
    incoming = (value.realPosition - state.root.Position):Dot(value.syncDirection) < 0
  end
  if not incoming then
    return
  end
  state.consumedParry = confirmed
  state.tracker.rearm(math.max(shot.serverTime, floor))
  state.fired, state.shot = false, nil
  observe(value, now)
  state.confirmedReturns = (state.confirmedReturns or 0) + 1
  phase("confirmed_return")
end
local function manualStamp(now)
  local stamp = abilityAPI.getLastAcceptedDeflectAt()
  return finite(stamp) and stamp > state.episodeAt and stamp <= now and stamp ~= state.lastOwnPress and stamp or nil
end

-- dispatch
local function dispatch(value, now)
  if sending or state.fired then
    return false
  end
  local interval = state.mode == "training" and POLICY.TRAINING_INTERVAL or POLICY.NATIVE_INTERVAL
  local accepted = state.mode ~= "training" and abilityAPI.getLastAcceptedDeflectAt()
  if now - (state.lastAttemptAt or -math.huge) < interval or (finite(accepted) and now - accepted < interval) then
    return false
  end
  local limit = utils.getWorkspace():GetAttribute("CPS_LIMIT")
  if state.mode == "training" and rate(now) >= (finite(limit) and limit or 16) then
    return false
  end
  local generation, cycle, ball, mode = state.generation, state.cycle, state.ball, state.mode
  local function guard()
    if generation ~= state.generation or cycle ~= state.cycle or state.fired or not live() then
      return false
    end
    if mode ~= "training" and spam.isSpamActive() then
      return false
    end
    local time = clock()
    local observed = gameInfo.getSnapshotAt(time)
    if not usable(observed) or observed.ball ~= ball then
      return false
    end
    observe(observed, time)
    if cycle ~= state.cycle or not state.known or state.target ~= state.player.UserId then
      return false
    end
    local current = gameInfo.getParrySnapshot(time, true, false, state.tracker.floor)
    if not usable(current) or current.ball ~= ball or (current.mode == "training" and "training" or "match") ~= mode then
      return false
    end
    local cd = cooldownState(mode)
    if not ready(cd, mode) then
      return false
    end
    if mode ~= "training" and manualStamp(clock()) then
      return false
    end
    local t = timing(current, clock())
    return t ~= nil and t.ready
  end
  sending, state.lastAttemptAt = true, now
  local ok, sent, detail = pcall(sendMethod.fireCheckedParry, guard)
  sending = false
  if not utils or not utils.isActive() then
    return false
  end
  if not ok then
    if now - errorAt >= 1 then
      errorAt = now
      utils.recordError("AutoParry", tostring(sent))
    end
    phase("dispatch_error")
    return false
  end
  if sent ~= true then
    if generation == state.generation and cycle == state.cycle then
      phase(detail or "dispatch_declined")
    end
    return false
  end
  state.acceptedCalls = (state.acceptedCalls or 0) + 1
  rate(now, true)
  if generation ~= state.generation or cycle ~= state.cycle then
    return true
  end
  local nativeStamp = abilityAPI.getLastAcceptedDeflectAt()
  state.fired, state.lastFireAt, state.lastOwnPress = true, now, nativeStamp
  state.shot = {
    at = now,
    expires = now + (state.timing and state.timing.deflectWindow or 0.85) + 0.15 + nativeAccess.getAveragePing() * 2 + math.max(
      (state.frameTime or 1 / 60) * 2,
      0.035
    ),
    serverTime = finite(value.serverTime) and value.serverTime or -math.huge,
    version = value.syncVersion or value.syncSequence,
    trainingConfirmation = value.trainingParryAt,
  }
  state.lastClickAt = now
  if mode == "training" then
    recordTrainingDeflectAttempt(now)
  else
    cooldown.recordDeflectAttempt(nativeStamp or now)
  end
  phase("awaiting_return")
  return true
end

-- ticking
local function tick()
  if not live() then
    phase("inactive")
    return false
  end
  local match = gameInfo.getGameContext()
  if match.inMatch == false and match.training == false then
    phase("snapshot_unavailable")
    return false
  end
  local now = clock()
  local value = gameInfo.getSnapshotAt(now)
  if not usable(value, match) then
    phase("snapshot_unavailable")
    return false
  end
  observe(value, now)
  state.clash = state.mode ~= "training" and matchState.isNativeClash()
  if state.mode ~= "training" and spam.isSpamActive() then
    state.wasSpamActive = true
    phase("spam_active")
    return false
  end
  if state.wasSpamActive then
    state.lastOwnPress, state.wasSpamActive = abilityAPI.getLastAcceptedDeflectAt(), false
  end
  if state.mode ~= "training" and getProtectionState().blocked then
    phase("native_protection")
    return false
  end
  local cd = cooldownState(state.mode)
  if not cd then
    phase("cooldown_unknown")
    return false
  end
  recover(value, cd, now)
  if not state.known or state.target ~= state.player.UserId then
    phase("not_target")
    return false
  end
  if state.fired then
    phase("awaiting_return")
    return false
  end
  local manual = state.mode ~= "training" and manualStamp(now)
  if manual then
    state.fired, state.lastFireAt, state.lastOwnPress = true, manual, manual
    state.shot = {
      at = manual,
      expires = manual + (state.timing and state.timing.deflectWindow or 0.85) + 0.15 + nativeAccess.getAveragePing() * 2,
      serverTime = value.serverTime or -math.huge,
      version = value.syncVersion or value.syncSequence,
      trainingConfirmation = value.trainingParryAt,
    }
    cooldown.recordDeflectAttempt(manual)
    phase("manual_deflect")
    return false
  end
  if not ready(cd, state.mode) then
    phase("deflect_cooldown")
    return false
  end
  value = gameInfo.getParrySnapshot(now, true, false, state.tracker.floor)
  if not usable(value, match) then
    phase("snapshot_changed")
    return false
  end
  local t = timing(value, now)
  if not t then
    phase("timing_unavailable")
    return false
  end
  state.timing, state.factor, state.factorAt, state.timingAt = t, t.windowFactor, now, now
  if not t.ready then
    scheduleDeadline(now + t.timeToTrigger)
    phase("outside_window")
    return false
  end
  cancelDeadline()
  return dispatch(value, now)
end

-- evaluation
local function evaluate()
  if evaluating or sending then
    return false
  end
  evaluating = true
  local ok, result = pcall(tick)
  evaluating = false
  if not ok then
    local now = clock()
    if utils and now - errorAt >= 1 then
      errorAt = now
      utils.recordError("AutoParry", tostring(result))
    end
    phase("evaluation_error")
    return false
  end
  return result == true
end
function AutoParry.step(dt)
  if utils then
    bindTraining(os.clock())
  end
  if finite(dt) and dt > 0 then
    state.frameTime = math.clamp(dt, 1 / 240, 0.12)
    state.visualFrame = (state.visualFrame or 0) + 1
  end
  return evaluate()
end
function AutoParry.isDeadlineDue()
  local t = state.timing
  return live()
    and state.reason == "outside_window"
    and not spam.isSpamActive()
    and t ~= nil
    and finite(t.timeToTrigger)
    and clock() >= (state.timingAt or clock()) + t.timeToTrigger
end

-- tracker
local function createParryTracker()
  local tracker = { epoch = 0, floor = -math.huge }
  local sources = {
    ["sync.TargetPlayerID"] = 1,
    ["sync.HighlightTargetPlayerID"] = 2,
    ["replicator.IsLocalTarget"] = 3,
    ["workspace.GameBallTarget"] = 4,
    ["ball.targetColor"] = 5,
    ["character.PlayerBallHighlight"] = 6,
  }
  local slots = {}
  for index = 1, 6 do
    slots[index] = {}
  end
  local serial, cutoff, episode, strong = 0, -math.huge, nil, false
  function tracker.reset()
    serial, cutoff, episode, strong = 0, -math.huge, nil, false
    tracker.floor = -math.huge
    tracker.epoch += 1
    for _, slot in ipairs(slots) do
      table.clear(slot)
    end
  end
  function tracker.rearm(floor)
    serial += 1
    cutoff, episode, strong = serial, nil, false
    tracker.floor = math.max(tracker.floor, floor or -math.huge)
    for index = 1, 3 do
      table.clear(slots[index])
    end
  end

  -- observation
  function tracker.observe(report, now, frame, ping)
    if type(report) ~= "table" then
      return
    end
    tracker.training = report.training == true
    for _, signal in ipairs(report.signals or {}) do
      local index = sources[signal.name]
      if index then
        local slot, weak = slots[index], index >= 5
        local available = signal.available and not (index == 3 and report.apProviderSuppressed)
        local value = available and signal.targeted
        local at = index <= 3 and report.receivedAt or now
        local serverTime = index <= 3 and report.serverTime or (report.serverNow and report.serverNow - (ping or 0) - 0.02)
        if
          not available
          or type(value) ~= "boolean"
          or not finite(at)
          or (
            index <= 3
            and (
              not finite(serverTime)
              or serverTime < tracker.floor
              or (finite(report.serverNow) and (report.serverNow - serverTime < -0.02 or report.serverNow - serverTime > (report.training and 0.6 or 0.25)))
            )
          )
        then
          slot.pending, slot.at = nil, -math.huge
        else
          local accepted = true
          if weak then
            if slot.pending ~= value then
              serial += 1
              slot.pending, slot.frame, slot.count, slot.pendingOrder = value, frame, 1, serial
              accepted = false
            else
              if slot.frame ~= frame then
                slot.frame, slot.count = frame, (slot.count or 0) + 1
              end
              accepted = (slot.count or 0) >= 2
            end
          end
          if accepted then
            slot.at = at
            if value ~= slot.value then
              local old, oldEntry = slot.value, slot.entry
              serial += 1
              slot.value, slot.entry = value, weak and value and slot.pendingOrder or serial
              slot.serverTime = serverTime
              if value == false and old == true and episode and oldEntry >= episode and not (weak and strong) then
                cutoff, episode, strong = serial, nil, false
                tracker.floor = math.max(tracker.floor, serverTime or -math.huge)
              end
            end
          end
        end
      end
    end
  end
  function tracker.resolve(now)
    local oldest, selected
    for index, slot in ipairs(slots) do
      local lifetime = index == 4 and math.huge or (index >= 5 and 0.1 or (tracker.training and 0.6 or 0.25))
      if slot.value == true and slot.entry >= cutoff and slot.at and now >= slot.at and now - slot.at <= lifetime then
        if index < 5 then
          strong = true
        end
        if not oldest or slot.entry < oldest then
          oldest, selected = slot.entry, index
        end
      end
    end
    if not selected then
      return false, tracker.epoch
    end
    if not episode then
      episode = oldest
      tracker.epoch += 1
      tracker.floor = math.max(tracker.floor, slots[selected].serverTime or -math.huge)
    end
    return true, tracker.epoch
  end
  tracker.reset()
  return tracker
end

-- training
local function getTrainingMissCooldown()
  local source = nativeAccess.load("Training", "TrainingShared")
  local duration = source and source.MissCooldown
  return finite(duration) and duration > 0 and duration or constants.training.MISS_COOLDOWN
end
function recordTrainingDeflectAttempt(time)
  if finite(time) then
    trainingAttemptUntil = time + getTrainingMissCooldown()
  end
end
function getTrainingCooldownState()
  local now = os.clock()
  local endsAt = math.max(trainingAttemptUntil or 0, trainingLockoutUntil or 0)
  return {
    known = trainingAttemptUntil ~= nil or trainingLockoutUntil ~= nil,
    blocking = now < endsAt,
    remaining = math.max(0, endsAt - now),
    endsAt = endsAt > 0 and endsAt or nil,
  }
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
function bindTraining(now)
  if now < nextTrainingAt then
    return
  end
  nextTrainingAt = now + config.TRAINING_RETRY
  local event = nativeAccess.getRemote("training", "Event")
  if not event or not event:IsA("RemoteEvent") then
    event = nil
  end
  if trainingConnection and (trainingConnection.Connected == false or trainingRemote ~= event) then
    disconnect(trainingConnection)
    trainingConnection, trainingRemote = nil, nil
  end
  if trainingConnection then
    return
  end
  if not event then
    return
  end
  trainingRemote = event
  local owner = epoch
  trainingConnection = event.OnClientEvent:Connect(function(kind, value, playerId)
    if owner ~= epoch or trainingRemote ~= event or not utils then
      return
    end
    local player = utils.getLocalPlayer()
    local areaPacket = typeof(value) == "Instance"
    if areaPacket and not gameInfo.isCurrentTrainingArea(value) then
      return
    end
    local ownerId = areaPacket and playerId or value
    if kind == "BallSpawn" or ((kind == "Parry" or kind == "Kill") and player and ownerId == player.UserId) then
      trainingLockoutUntil, trainingAttemptUntil = nil, nil
    elseif kind == "Lockout" then
      local duration = finite(value) and value >= 0 and value or getTrainingMissCooldown()
      trainingLockoutUntil = os.clock() + duration
    end
  end)
  utils.trackGlobal(trainingConnection)
end

-- protection
local protectionScope, protectionBoundScope, protectionEndpoints
local protectionActive, protectionHooked = {}, {}
local protectionRootScope, protectionCachedRoot, protectionHookScope
local protectionRootChildren = {}
local PROTECTION_IDS = { 4, 19, 25 }
local protectionBoundAt, protectionCharacter = 0, nil
local players
local function updateProtection(id, event, remaining)
  if id ~= 4 and id ~= 19 and id ~= 25 then
    return
  end
  if event == ids.COOLDOWN_EVENT and finite(remaining) then
    if remaining <= 0 then
      protectionActive[id] = nil
    elseif id ~= 4 or not (protectionActive[id] and protectionActive[id].confirmed) then
      protectionActive[id] = { untilAt = os.clock() + (id == 19 and 5 or id == 25 and 0.85 or 0.25) }
    end
  elseif event == 1.853637948345756e76 then
    protectionActive[id] = nil
  end
end
local function bindProtection()
  local now, player = os.clock(), utils.getLocalPlayer()
  if protectionCharacter ~= player.Character then
    if protectionHookScope then
      protectionHookScope.destroy()
    end
    protectionHookScope = protectionScope.child()
    table.clear(protectionHooked)
    protectionActive, protectionBoundAt = {}, 0
    protectionCharacter = player.Character
  end
  if now < protectionBoundAt then
    return
  end
  protectionBoundAt = now + 0.2
  local nextEndpoints = {
    nativeAccess.getRemote("generated", ids.COOLDOWN_REMOTE),
    nativeAccess.getRemote("generated", 5.2881199306010444e76),
    nativeAccess.getRemote("generated", 3.5970522122095045e76),
  }
  if
    not protectionEndpoints
    or protectionEndpoints[1] ~= nextEndpoints[1]
    or protectionEndpoints[2] ~= nextEndpoints[2]
    or protectionEndpoints[3] ~= nextEndpoints[3]
  then
    if protectionBoundScope then
      protectionBoundScope.destroy()
    end
    protectionBoundScope, protectionEndpoints = protectionScope.child(), nextEndpoints
    if protectionEndpoints[1] then
      protectionBoundScope.connect(protectionEndpoints[1].OnClientEvent, updateProtection)
    end
    if protectionEndpoints[2] then
      protectionBoundScope.connect(protectionEndpoints[2].OnClientEvent, function(owner)
        if owner == player.UserId then
          protectionActive[4] = { untilAt = os.clock() + 15, confirmed = true }
        end
      end)
    end
    if protectionEndpoints[3] then
      protectionBoundScope.connect(protectionEndpoints[3].OnClientEvent, function(owner)
        if owner == player.UserId then
          protectionActive[4] = nil
        end
      end)
    end
  end
  if not protectionHookScope then
    protectionHookScope = protectionScope.child()
  end
  local list = abilityAPI.getAbilityList()
  for _, id in ipairs(PROTECTION_IDS) do
    local object = list and list[id]
    local method = id == 4 and "ClientImmunity" or "ActivateAndBlock"
    if object and not protectionHooked[object] and type(object[method]) == "function" then
      local original = object[method]
      local wrapper = function(self, ...)
        if self:IsOwnerAlive() and self:IsAvailable(false) then
          local ping = player:GetNetworkPing()
          protectionActive[id] = { untilAt = os.clock() + math.max(0, ping) * 2 + 0.285 }
        end
        return original(self, ...)
      end
      object[method], protectionHooked[object] = wrapper, true
      protectionHookScope.add(function()
        if object[method] == wrapper then
          object[method] = original
        end
      end)
    end
  end
end
local function immunityRoot(player)
  local _, _, _, root = players.getParts(player.UserId)
  if root ~= protectionCachedRoot then
    if protectionRootScope then
      protectionRootScope.destroy()
    end
    protectionCachedRoot, protectionRootChildren = root, root and root:GetChildren() or {}
    protectionRootScope = protectionScope.child()
    if root then
      protectionRootScope.connect(root.ChildAdded, function(child)
        protectionRootChildren[#protectionRootChildren + 1] = child
      end)
      protectionRootScope.connect(root.ChildRemoved, function(child)
        local index = table.find(protectionRootChildren, child)
        if index then
          table.remove(protectionRootChildren, index)
        end
      end)
    end
  end
  return protectionRootChildren
end
function getProtectionState()
  bindProtection()
  local player, now = utils.getLocalPlayer(), os.clock()
  local source = nativeAccess.load("Core", "GameData", "GameData")
  local automatic = source and type(source.GetFallback) == "function" and source:GetFallback(player, "AutoParry", false) or player:GetAttribute("AutoParry")
  local result = { blocked = automatic == true, reason = automatic == true and "native_auto_parry" or nil }
  for id, value in pairs(protectionActive) do
    if now >= value.untilAt then
      protectionActive[id] = nil
    else
      result.blocked, result.reason = true, result.reason or tostring(id)
    end
  end
  for _, node in ipairs(immunityRoot(player)) do
    if node:GetAttribute("ImmunityVFX") == true and not node:GetAttribute("FadingOut") then
      result.blocked, result.reason = true, "immunity"
      break
    end
  end
  return result
end

-- timing
local EMPTY_OPTIONS = {}
local function validBallSpeed(value)
  return finite(value) and value >= 0 and value <= 1000
end
local function getAutoParryWindow(speed, playerId)
  return geometry.getDeflectWindow(speed, false, playerId)
end
local function getAutoParryGeometry(speed, factor, frameLead, latencyOverride, playerId)
  if not validBallSpeed(speed) then
    return nil
  end
  local window = getAutoParryWindow(speed, playerId)
  if not finite(window) or window <= 0 then
    return nil
  end
  local range = playerId and geometry.getPlayerDeflectRange(playerId) or geometry.getDeflectRange()
  range = finite(range) and range > 0 and range or constants.defense.RANGE_BASE
  local ping = finite(latencyOverride) and math.max(0, latencyOverride) or nativeAccess.getAveragePing()
  ping = finite(ping) and math.max(0, ping) or 0
  factor = finite(factor) and math.clamp(factor, 0, constants.parry.MAX_FACTOR) or constants.parry.DEFAULT_FACTOR
  local frame = finite(frameLead) and math.clamp(frameLead, 0, 0.15) or 0
  local jitter = nativeAccess.getJitter()
  local uncertainty = math.min(frame * 0.5, 0.025) + math.min(jitter * 2, 0.05)
  local speedRadius = math.clamp(1 + math.floor(speed / constants.parry.SPEED_DIVISOR), 1, 300)
  local speedLead = math.max(0, (speedRadius - range) / math.max(speed, 1))
  local early = math.min(math.max(0, window - uncertainty), math.max(0, window * factor, speedLead))
  local lead = ping + early
  return {
    fullRadius = range + speed * lead,
    pureRadius = constants.defense.RANGE_BASE,
    noWindowParryRadius = range,
    resilienceBonus = range - constants.defense.RANGE_BASE,
    pingRadius = speed * ping,
    deflectWindow = window,
    effectiveWindow = lead,
    leadTime = lead,
    serverLeadTime = window + ping,
    windowFactor = factor,
    triggerPadding = 0,
    earlyWindow = early,
    speedLead = speedLead,
    uncertainty = uncertainty,
    networkLead = ping + frame,
    uplinkLead = ping,
    frameLead = frame,
    autoParry = true,
    killRadius = constants.defense.KILL_RADIUS,
  }
end

-- timing
function getAutoParryTiming(value, own, options)
  options = type(options) == "table" and options or EMPTY_OPTIONS
  if type(value) ~= "table" or not vector(own) or not vector(value.position) then
    return nil
  end
  local speed = value.syncSpeed or value.speed
  if not validBallSpeed(speed) or speed < constants.ball.MIN_SPEED then
    return nil
  end
  local ping = finite(options.ping) and math.max(0, options.ping) or nativeAccess.getAveragePing()
  local factor = finite(options.factor) and math.clamp(options.factor, 0, constants.parry.MAX_FACTOR) or constants.parry.DEFAULT_FACTOR
  local training = value.mode == "training"
  local result
  if training then
    local window = gameInfo.getTrainingWindow(speed)
    if not finite(window) or window <= 0 then
      return nil
    end
    local frame = finite(options.frameLead) and math.clamp(options.frameLead, 0, 0.15) or 0
    result = {
      noWindowParryRadius = constants.defense.RANGE_BASE,
      deflectWindow = window,
      windowFactor = factor,
      effectiveWindow = window * factor + ping + frame,
      uplinkLead = ping,
      frameLead = frame,
      training = true,
    }
  else
    result = getAutoParryGeometry(speed, factor, options.frameLead, ping, options.playerId)
  end
  if not result then
    return nil
  end
  local delta = value.position - own
  local distance, closing = delta.Magnitude, speed
  local ownVelocity = vector(options.rootVelocity) and options.rootVelocity or Vector3.zero
  if vector(value.velocity) then
    closing = distance > 0.001 and -(value.velocity - ownVelocity):Dot(delta) / distance or speed
  end
  if not finite(closing) then
    return nil
  end
  local radius, lead = result.noWindowParryRadius, result.effectiveWindow
  if not training and (not value.motion or value.motion.targetId ~= value.targetId or value.targetUncertain) then
    return nil
  end
  if training then
    local frame = finite(options.frameLead) and options.frameLead or 1 / 60
    local uncertainty = math.min(frame, 0.05) + math.min(nativeAccess.getJitter() * 2, 0.05)
    lead = ping + math.max(0, result.deflectWindow - uncertainty)
    result.effectiveWindow = lead
  end
  local horizon = math.max(0.06, lead + math.max((options.frameLead or 1 / 60) * 2, 0.035))
  local entry, killTime = ballInfo.getImpactTimes(value, own, ownVelocity, radius, constants.defense.KILL_RADIUS, horizon)
  entry = finite(entry) and entry or math.huge
  result.speed, result.distance, result.closingSpeed = speed, distance, closing
  result.fullRadius = radius + math.max(0, closing) * lead
  result.triggerDistance, result.timeToRange = result.fullRadius, entry
  result.timeToTrigger, result.ready = math.max(0, entry - lead), entry <= lead
  result.approaching = closing > 0
  result.killRadius = constants.defense.KILL_RADIUS
  result.timeToKill = killTime or math.huge
  return result
end
local function getParryTiming(value, own, options)
  options = type(options) == "table" and options or EMPTY_OPTIONS
  if options.profile == "autoParry" then
    return getAutoParryTiming(value, own, options)
  end
  if type(value) ~= "table" or not vector(value.position) or not vector(own) or not vector(value.velocity) then
    return nil
  end
  local speed = value.syncSpeed ~= nil and value.syncSpeed or value.speed
  if not validBallSpeed(speed) or speed < (value.mode == "training" and 1 or 16) then
    return nil
  end
  local ping = finite(options.ping) and math.max(0, options.ping) or nativeAccess.getAveragePing()
  local factor = finite(options.factor) and math.max(0, options.factor) or 1
  local training = value.mode == "training"
  local window = finite(options.window) and math.max(0, options.window) or nil
  local g = training and getTrainingGeometry(speed, factor, window)
    or geometry.getDeflectGeometry(speed, window or geometry.getDeflectWindow(speed, false), factor, false, ping, { latencyFactor = 1 })
  if not g then
    return nil
  end
  local frame = finite(options.frameLead) and math.max(0, options.frameLead) or 0
  local lead = g.effectiveWindow + frame + (training and getTrainingLatency(ping) or 0)
  if finite(options.maxWindowLead) then
    lead = math.min(lead, ping + math.max(0, options.maxWindowLead))
  end
  local distance, closing, _, entry = ballInfo.getTrajectory(value.position, value.velocity, own, speed, g, nil, options.rootVelocity)
  local killRadius = ballInfo.getKillRadius()
  local danger = ballInfo.getDanger(value.position, value.velocity, own, speed, killRadius, 0, options.rootVelocity)
  local timing = table.clone(g)
  timing.speed, timing.velocity, timing.distance, timing.closingSpeed = speed, value.velocity, distance, closing
  local _, cap, step = geometry.getDeflectRangeParameters()
  timing.resilience = {
    size = g.resilienceBonus,
    cap = cap,
    perParry = step,
    stack = math.floor(g.resilienceBonus / step + 0.5),
    maxStack = math.ceil(cap / step),
    source = "DeflectRange",
  }
  timing.fullRadius = g.noWindowParryRadius + (g.triggerPadding or 0) + math.max(0, closing) * lead
  timing.parryRadius, timing.triggerDistance, timing.effectiveWindow = timing.fullRadius, timing.fullRadius, lead
  timing.timeToRange, timing.predictionTimeToRange, timing.tti = entry, entry, entry
  timing.timeToTrigger = math.max(0, entry - lead)
  timing.timeToKill, timing.killRadius = danger and danger.entryTime or math.huge, killRadius
  timing.ready = entry == 0 or (closing > 0 and entry <= lead)
  timing.approaching, timing.targeted = closing > 0, value.targeted == true
  timing.distanceToParryRadius, timing.adaptiveWindowFactor = distance - timing.fullRadius, factor
  timing.defenseRadius, timing.radiusGateLead = geometry.getGuaranteedRadius(g, speed, ping), g.deflectWindow
  timing.predictionSource, timing.training = value.predictionSource or "visual_fallback", training
  return timing
end

-- training
function getTrainingGeometry(speed, factor, windowOverride)
  speed = finite(speed) and math.max(speed, constants.ball.MIN_SPEED) or constants.ball.MIN_SPEED
  local span = constants.ball.MAX_SPEED - constants.ball.MIN_SPEED
  local progress = span > 0 and math.clamp((speed - constants.ball.MIN_SPEED) / span, 0, 1) or 1
  local blockWindow = constants.defense.WINDOW_SLOW + (constants.defense.WINDOW_FAST - constants.defense.WINDOW_SLOW) * progress
  local deflectDistance = constants.defense.RANGE_BASE
  if finite(windowOverride) and windowOverride >= 0 then
    blockWindow = windowOverride
  end
  factor = finite(factor) and math.max(0, factor) or constants.parry.DEFAULT_FACTOR
  local effectiveWindow = blockWindow * factor
  return {
    fullRadius = deflectDistance + speed * effectiveWindow + 2,
    pureRadius = deflectDistance,
    noWindowParryRadius = deflectDistance,
    resilienceBonus = 0,
    pingRadius = 0,
    deflectWindow = blockWindow,
    effectiveWindow = effectiveWindow,
    leadTime = blockWindow,
    windowFactor = factor,
    triggerPadding = 2,
    training = true,
  }
end
local function isBallWithinDeflectRadius(factor)
  local snapshot = gameInfo.getSnapshotAt()
  if not gameInfo.isSnapshotValid(snapshot) or snapshot.teleported then
    return false
  end
  local player = utils.getLocalPlayer()
  local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
  if not root or not root.Parent then
    return false
  end
  local speed = tonumber(snapshot.syncSpeed)
  if not finite(speed) or speed <= 0 then
    speed = snapshot.speed
  end
  if not finite(speed) or speed <= 0 then
    return false
  end
  local geometry = geometry.getDeflectGeometry(speed, nil, factor, false)
  return geometry ~= nil and (snapshot.position - root.Position).Magnitude <= geometry.fullRadius
end
local function withAutoParryFactor(value, factor, closingSpeed, ping)
  local result = table.clone(value)
  result.windowFactor = math.clamp(factor, 0, constants.parry.MAX_FACTOR)
  result.effectiveWindow = (value.uplinkLead or ping or 0) + value.deflectWindow * result.windowFactor + (value.frameLead or 0)
  result.leadTime = result.effectiveWindow
  result.fullRadius = value.noWindowParryRadius + math.max(0, closingSpeed) * result.effectiveWindow
  result.triggerDistance = result.fullRadius
  if finite(value.timeToRange) then
    result.timeToTrigger = math.max(0, value.timeToRange - result.effectiveWindow)
  end
  if finite(value.distance) then
    result.ready = value.distance <= value.noWindowParryRadius or (closingSpeed > 0 and value.distance <= result.fullRadius)
  end
  return result
end
local function getTrainingTrigger(value, closingSpeed, ping, frameAllowance, retryFactor)
  if finite(retryFactor) then
    return value.noWindowParryRadius + math.max(0, closingSpeed) * value.deflectWindow * retryFactor
  end
  local latency = finite(ping) and math.clamp(ping, 0, 0.25) or 0
  local lead = math.min(value.deflectWindow * 0.8, value.effectiveWindow + latency + (1 / 60) + frameAllowance)
  return value.noWindowParryRadius + 2 + math.max(0, closingSpeed) * lead
end
function getTrainingLatency(ping)
  return finite(ping) and math.clamp(ping, 0, 0.25) or 0
end
function AutoParry.getTiming(value, own, options)
  return getParryTiming(value, own, options)
end

-- lifecycle
function AutoParry.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  AutoParry.teardown()
  spam = deps.Spam
  abilityAPI, matchState, nativeAccess = deps.AbilityInfo, deps.MatchState, deps.NativeAccess
  utils, gameInfo, geometry, cooldown, sendMethod = deps.Utils, deps.GameInfo, deps.DeflectGeometry, deps.DeflectCooldown, deps.SendMethod
  constants = deps.GameRules.constants
  ids, players, ballInfo = constants.ids, deps.Players, deps.BallInfo
  protectionScope = deps.Lifetime.scope()
  nextTrainingAt = 0
  trainingLockoutUntil, trainingAttemptUntil = nil, nil
  bindTraining(os.clock())
  POLICY = {
    DEFAULT_FACTOR = constants.parry.DEFAULT_FACTOR,
    MAX_FACTOR = constants.parry.MAX_FACTOR,
    NATIVE_INTERVAL = constants.parry.MIN_INTERVAL,
    TRAINING_INTERVAL = constants.parry.TRAINING_INTERVAL,
    MAX_SAMPLE_AGE = constants.ball.PROJECTION_AGE,
  }
  deadlineScope = deps.Lifetime.scope()
  state.tracker = createParryTracker()
  deadlineScope.add(utils.observeConfig(function(changes)
    if changes.AutoParry ~= nil then
      resetFlight("option_changed")
    end
  end))
  state.acceptedCalls, state.clashCalls, state.confirmedReturns = 0, 0, 0
  return true
end
function AutoParry.bindCharacter(character)
  AutoParry.detachCharacter()
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  if not root or not humanoid or not character.Parent or humanoid.Health <= 0 then
    return nil, "personagem incompleto"
  end
  state.character, state.root, state.humanoid, state.player, state.bound = character, root, humanoid, utils.getLocalPlayer(), true
  state.ball, state.mode, state.round, state.visualFrame = nil, nil, nil, 0
  state.frameTime, state.lastAttemptAt, state.lastSyncAt, state.syncInterval = 1 / 60, -math.huge, nil, nil
  resetFlight("character_bound")
  local generation = state.generation
  track(character.AncestryChanged:Connect(function(_, parent)
    if not parent and generation == state.generation then
      AutoParry.detachCharacter()
    end
  end))
  track(humanoid.Died:Connect(function()
    if generation == state.generation then
      AutoParry.detachCharacter()
    end
  end))
  return true
end
function AutoParry.detachCharacter()
  state.generation += 1
  state.bound = false
  for _, c in ipairs(state.connections) do
    if utils then
      utils.untrackCharacter(c)
    end
    c:Disconnect()
  end
  table.clear(state.connections)
  state.character, state.root, state.humanoid, state.player, state.ball = nil, nil, nil, nil, nil
  resetFlight("detached")
end
function AutoParry.resetState()
  AutoParry.detachCharacter()
end
function AutoParry.teardown()
  epoch += 1
  if protectionScope then
    protectionScope.destroy()
  end
  protectionScope, protectionBoundScope, protectionEndpoints, protectionCharacter = nil, nil, nil, nil
  protectionActive, protectionHooked, protectionBoundAt = {}, {}, 0
  players, protectionRootScope, protectionCachedRoot, protectionHookScope, protectionRootChildren = nil, nil, nil, nil, {}
  disconnect(trainingConnection)
  trainingConnection, trainingRemote = nil, nil
  trainingLockoutUntil, trainingAttemptUntil = nil, nil
  ids, constants, ballInfo = nil, nil, nil
  cancelDeadline()
  if deadlineScope then
    deadlineScope.destroy()
  end
  deadlineScope, wakeHandler = nil, nil
  AutoParry.detachCharacter()
  state.tracker = nil
  utils, gameInfo, geometry, cooldown, sendMethod, spam = nil, nil, nil, nil, nil, nil
  table.clear(calls)
  firstCall, lastCall, state.cps, state.maxCps = 1, 0, 0, 0
  abilityAPI, matchState, nativeAccess = nil, nil, nil
end
function AutoParry.onBallSync(data)
  if not state.bound or type(data) ~= "table" then
    return true
  end
  if data.Source ~= "target" and data.Source ~= "clash" then
    local now = clock()
    if data.Teleported then
      resetFlight("teleport")
    end
    if state.lastSyncAt and now > state.lastSyncAt then
      state.syncInterval = now - state.lastSyncAt
    end
    state.lastSyncAt = now
  end
  if (evaluating or sending) and live() then
    local now = clock()
    local value = gameInfo.getSnapshotAt(now)
    if usable(value) then
      observe(value, now)
    end
  end
  evaluate()
  return true
end

-- firing
function AutoParry.fire()
  return evaluate()
end
function AutoParry.tryRedirectReturn()
  return evaluate()
end
function AutoParry.beginFierce()
  if not state.bound then
    return nil
  end
  return { generation = state.generation, cycle = state.cycle, startedAt = clock() }
end
function AutoParry.cancelFierce(token)
  return token ~= nil and token.generation == state.generation
end

-- status
local function internalTiming(value, time, root, factor)
  if not value then
    return state.timing
  end
  return timing(value, finite(time) and time or clock(), factor, root)
end
function AutoParry.getTargetStatus()
  return {
    armed = not state.fired,
    firedForTarget = state.fired == true,
    lastTargeted = state.target == (state.player and state.player.UserId),
    targeted = state.known == true and state.target == (state.player and state.player.UserId),
    targetId = state.target,
    targetKnown = state.known == true,
    approaching = state.timing and state.timing.approaching or false,
    cooldown = cooldown and cooldownState(state.mode),
  }
end
function AutoParry.getPressureDetector()
  return {
    enabled = utils ~= nil and live() or false,
    ball = state.ball,
    targetId = state.target,
    cycle = state.cycle,
    firedForTarget = state.fired == true,
    attemptAt = state.lastFireAt,
    frameTime = state.frameTime or 1 / 60,
    syncInterval = state.syncInterval,
    ping = state.ping or 0,
    retryAt = 0,
  }
end
function AutoParry.getDefenseState(value)
  local result = AutoParry.getPressureDetector()
  result.armed, result.fired, result.reason, result.lastRequestAt = not state.fired, state.fired == true, state.reason, state.lastFireAt
  local cd = cooldown and cooldownState(state.mode)
  result.blocking, result.lastParriedAt = cd and cd.blocking == true, cd and cd.lastParriedAt
  return result
end
function AutoParry.getPressure()
  return { latestReturnTime = state.returnInterval, samples = state.lastClickAt and 1 or 0, cps = state.cps or 0 }
end
function AutoParry.getStatus()
  rate(clock())
  local t = internalTiming()
  return {
    available = t ~= nil,
    schema = utils and utils.apiVersion(),
    api = {
      name = "AutoParry",
      version = 16,
      endpoints = { "getStatus", "getTargetStatus" },
    },
    lifecycle = {
      phase = state.phase,
      reason = state.reason,
      bound = state.bound,
      alive = state.bound and state.humanoid.Health > 0,
      generation = state.generation,
    },
    target = AutoParry.getTargetStatus(),
    mode = state.mode,
    ping = {
      oneWay = state.ping or 0,
      raw = state.pingRaw,
      samples = state.pingSamples or 0,
    },
    cps = state.cps or 0,
    maxObservedCps = state.maxCps or 0,
    nativeClash = state.clash == true,
    acceptedClientCalls = state.acceptedCalls or 0,
    nativeClashCalls = state.clashCalls or 0,
    confirmedReturns = state.confirmedReturns or 0,
    pressure = AutoParry.getPressure(),
    cycle = {
      fired = state.fired == true,
      armed = not state.fired,
      lastFireAt = state.lastFireAt,
    },
    training = {
      active = state.mode == "training",
    },
    timestamp = clock(),
  }
end

-- module
return AutoParry
