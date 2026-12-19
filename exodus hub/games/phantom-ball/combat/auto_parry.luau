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
local sender
local deadlineScope, deadlineToken, deadlineAt, wakeHandler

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
  local result = geometry.getAutoParryTiming(
    value,
    own,
    { factor = base, ping = ping, frameLead = state.frameTime or 1 / 60, rootVelocity = state.root.AssemblyLinearVelocity }
  )
  if not result then
    return nil
  end
  return result
end
local function cooldownState(mode)
  return mode == "training" and cooldown.getTrainingCooldownState() or cooldown.getDeflectCooldownState()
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
  local ok, sent, detail = pcall(sender.fireCheckedParry, guard)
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
    cooldown.recordTrainingDeflectAttempt(now)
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
  if state.mode ~= "training" and cooldown.getProtectionState().blocked then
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

-- lifecycle
function AutoParry.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  AutoParry.teardown()
  spam = deps.Spam
  abilityAPI, matchState, nativeAccess = deps.AbilityInfo, deps.MatchState, deps.NativeAccess
  utils, gameInfo, geometry, cooldown, sender = deps.Utils, deps.GameInfo, deps.DeflectGeometry, deps.DeflectCooldown, deps.Sender
  local constants = deps.GameRules.constants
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
  cancelDeadline()
  if deadlineScope then
    deadlineScope.destroy()
  end
  deadlineScope, wakeHandler = nil, nil
  AutoParry.detachCharacter()
  state.tracker = nil
  utils, gameInfo, geometry, cooldown, sender, spam = nil, nil, nil, nil, nil, nil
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
