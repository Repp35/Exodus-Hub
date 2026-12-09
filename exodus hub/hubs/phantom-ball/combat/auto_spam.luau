-- [[ auto spam ]]
--!optimize 2

-- module
local inputState
local AutoSpam = {}
local motionAPI
local labGates
local utils
local gameInfo
local clashStatsModule
local players
local localPlayer
local current
local generation = 0
local lastActivationReason
local lastActivationAt
local lastStopReason
local lastStopAt

-- configuration
local CONFIG = { PACKET_CACHE_AGE = 0.2, DISTANCE = 30 }

-- helpers
local function finite(x) return type(x) == "number" and x == x and x > -math.huge and x < math.huge end
local function vector(x) return typeof(x) == "Vector3" and finite(x.X) and finite(x.Y) and finite(x.Z) end
local function userId(x) return finite(x) and x > 0 and x % 1 == 0 and x or nil end
local function now() return utils.now() end
local function playerIsAlive(id)
  local _, _, humanoid = gameInfo.getPlayerParts(id)
  return humanoid ~= nil and finite(humanoid.Health) and humanoid.Health > 0
end
local function listen(state, signal, callback, pool)
  local connection = signal:Connect(callback)
  state.connections[connection] = true
  if pool then
    pool[connection] = true
  end
  utils.trackCharacter(connection)
  return connection
end
local function disconnectPool(state, pool)
  for connection in pairs(pool) do
    utils.untrackCharacter(connection)
    connection:Disconnect()
    state.connections[connection] = nil
  end
  table.clear(pool)
end
local function clearObservation(state)
  state.target, state.lastSwitchAt, state.intervalMs, state.candidate = nil, nil, nil, nil
  state.packetSnapshot, state.packetAt, state.receivedSequence = nil, nil, nil
end
local function deactivate(state, reason, time)
  if not state.active then
    return false
  end
  time = time or now()
  state.active, state.phase, state.reason = false, "idle", reason
  if reason == "opponent_left_or_died" then
    clashStatsModule.freeze(state.partner, state)
  end
  state.partner, state.candidate = nil, nil
  lastStopReason, lastStopAt = reason, time
  labGates.stop(time)
  inputState.setAutoSpamActive(false)
  utils.recordTransition("AutoSpam", "active", "idle", reason)
  return true
end
local function sequenceOrder(state, incoming)
  if incoming == nil then
    return "none"
  end
  if not finite(incoming) or incoming < 0 or incoming >= 65536 or incoming % 1 ~= 0 then
    return "invalid"
  end
  if state.sequence == nil then
    return "new"
  end
  local delta = (incoming - state.sequence) % 65536
  return delta == 0 and "same" or (delta < 32768 and "new" or "old")
end
local function targetOf(s) return s and userId(s.exchangeTargetId) or nil end
local function selectSnapshot(state, s, time)
  local cached = state.packetSnapshot
  if not s or not cached or s.ball ~= cached.ball or time < state.packetAt or time - state.packetAt > CONFIG.PACKET_CACHE_AGE then
    return s
  end
  if s.teleported or s.resetting or s.locked or s.frozen or s.ballValid == false or s.valid == false or s.ballCanMove == false or s.mode == "training" then
    return s
  end
  if sequenceOrder(state, s.syncSequence) == "old" then
    return cached
  end
  return s
end
local function observeTarget(state, s, time)
  local target = targetOf(s)
  if not target or state.target == target then
    return
  end
  state.target = target
  if state.lastSwitchAt and time >= state.lastSwitchAt then
    state.intervalMs = (time - state.lastSwitchAt) * 1000
  end
  state.lastSwitchAt = time
end
local function lifecycleStopReason(state)
  if not utils.isActive() then
    return "hub_inactive"
  end
  if utils.getConfigValue("AutoSpam") ~= true then
    return "disabled"
  end
  if utils.getWorkspace():GetAttribute("MatchStatus") ~= 6 then
    return "match_ended"
  end
  if not state.character.Parent or not state.root.Parent or not playerIsAlive(localPlayer.UserId) then
    return "player_died"
  end
  if state.partner and not playerIsAlive(state.partner) then
    return "opponent_left_or_died"
  end
end
local function inRange(state, position)
  if not vector(position) or not vector(state.root.Position) then
    return false
  end
  local delta = position - state.root.Position
  return delta:Dot(delta) <= CONFIG.DISTANCE * CONFIG.DISTANCE
end
local function partnerInRange(state, id)
  return userId(id) ~= nil and id ~= localPlayer.UserId and playerIsAlive(id) and inRange(state, motionAPI.getPlayerMotion(id))
end
local function ballAvailable(s)
  return s ~= nil and s.mode ~= "training" and s.ball ~= nil and s.ball.Parent ~= nil and s.valid ~= false and s.ballValid ~= false and vector(s.position)
end
local function observeCandidate(state, s)
  if state.active then
    return
  end
  if not ballAvailable(s) then
    state.candidate = nil
    return
  end
  if state.candidate and partnerInRange(state, state.candidate) then
    return
  end
  state.candidate = nil
  if partnerInRange(state, s.highlightTargetId) then
    state.candidate = s.highlightTargetId
    return
  end
  local report = s.targetSignals
  for _, id in ipairs(report and report.highlightedPlayerIds or {}) do
    if partnerInRange(state, id) then
      state.candidate = id
      return
    end
  end
end
local function activationGate(state, s)
  if not ballAvailable(s) then
    return nil, "ball_unavailable"
  end
  if not state.candidate then
    return nil, "waiting_for_opponent"
  end
  local report = s.targetSignals
  local targeted = s.targeted == true and s.targetUncertain ~= true
  if report and report.known then
    targeted = report.targeted == true
  end
  if not targeted then
    return nil, "not_targeted"
  end
  if not inRange(state, s.position) then
    return nil, "ball_out_of_range"
  end
  return state.candidate, "proximity"
end
local function deactivationGate(state, s, partner)
  if not ballAvailable(s) then
    return "ball_unavailable"
  end
  if s.ball ~= state.ball then
    return "ball_changed"
  end
  if not inRange(state, s.position) then
    return "ball_out_of_range"
  end
  if not partnerInRange(state, partner or state.partner) then
    return "opponent_out_of_range"
  end
end
local function activate(state, partner, reason, time)
  state.active, state.phase, state.reason, state.partner = true, "clashing", reason, partner
  state.candidate = nil
  state.lastSendBlockReason, state.lastSendBlockAt = nil, nil
  lastActivationReason, lastActivationAt = reason, time
  clashStatsModule.begin(partner, time)
  labGates.begin(time)
  utils.recordTransition("AutoSpam", "idle", "active", reason)
  inputState.setAutoSpamActive(true)
end
local function observeStats(state, s, time, packet)
  if not s or not gameInfo.isSnapshotValid(s) then
    return
  end
  local stats = clashStatsModule.get()
  if stats and stats.frozen and not state.active then
    clashStatsModule.waitForNextClash()
  end
  clashStatsModule.observe(state, s, time, packet == true)
end
local function evaluate(state, s, time, packet)
  if current ~= state then
    return
  end
  table.clear(state.gates)
  local changed = s and s.ball ~= state.ball
  if changed then
    deactivate(state, "ball_changed", time)
    state.ball, state.sequence = s.ball, nil
    clearObservation(state)
  end
  labGates.observe(s, state.root, time, state.frameInterval)
  local stop = lifecycleStopReason(state)
  if stop then
    deactivate(state, stop, time)
    state.candidate = nil
    state.gates.lifecycle = stop
    observeStats(state, s, time, packet)
    return
  end
  local order = sequenceOrder(state, s and s.syncSequence)
  if order == "old" or order == "invalid" then
    return
  end
  if order == "new" then
    state.sequence = s.syncSequence
  end
  if packet and s then
    -- Received snapshots are privately cloned by onBallSync before evaluation.
    state.packetSnapshot, state.packetAt = s, time
  end
  observeTarget(state, s, time)
  if state.active then
    local reason = deactivationGate(state, s) or labGates.getStopReason(s, state.root, state.partner, time)
    state.gates.deactivation = reason or "holding"
    if reason then
      deactivate(state, reason, time)
    end
  elseif not changed then
    observeCandidate(state, s)
    local partner, reason = activationGate(state, s)
    state.gates.proximityActivation = reason
    local allowed, blocked, evaluation = labGates.canActivate(s, state.root, time)
    if allowed then
      local labPartner, labReason = labGates.getActivation(s, state.root, time, evaluation)
      state.gates.labActivation = labReason
      partner, reason = labPartner or partner, labPartner and labReason or reason
      if partner then
        local stopReason = deactivationGate(state, s, partner) or labGates.getStopReason(s, state.root, partner, time, evaluation)
        state.gates.admission = stopReason or "ready"
        if stopReason then
          partner = nil
        end
      end
      if partner then
        activate(state, partner, reason, time)
      end
    end
    state.gates.activation = blocked or reason
  end
  observeStats(state, s, time, packet)
end
local function watchPlayer(state, player)
  if state.sensors[player.UserId] then
    return
  end
  local sensor = { player = player, characterConnections = {}, playerConnections = {}, lives = player:GetAttribute("Lives") }
  state.sensors[player.UserId] = sensor
  local world = utils.getWorkspace()
  local function death()
    if current ~= state or world:GetAttribute("MatchStatus") ~= 6 or sensor.reported or not sensor.participated then
      return
    end
    sensor.reported = true
    clashStatsModule.freeze(player.UserId, state)
    if player == localPlayer or state.partner == player.UserId then
      deactivate(state, player == localPlayer and "player_died" or "opponent_left_or_died", now())
    end
  end
  local function updateLives()
    local lives = player:GetAttribute("Lives")
    if world:GetAttribute("MatchStatus") == 6 and finite(lives) and lives > 0 and player:GetAttribute("Playing") ~= false then
      sensor.participated = true
    end
    if finite(sensor.lives) and sensor.lives > 0 and finite(lives) and lives <= 0 then
      death()
    end
    sensor.lives = lives
  end
  local function watchCharacter(character)
    disconnectPool(state, sensor.characterConnections)
    sensor.character, sensor.humanoid, sensor.reported = character, nil, false
    local function watchHumanoid(humanoid)
      if current ~= state or player.Character ~= character or not humanoid:IsA("Humanoid") or sensor.humanoid == humanoid then
        return
      end
      sensor.humanoid = humanoid
      listen(state, humanoid.Died, death, sensor.characterConnections)
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid then
      watchHumanoid(humanoid)
    end
    listen(state, character.ChildAdded, watchHumanoid, sensor.characterConnections)
    updateLives()
  end
  listen(state, player:GetAttributeChangedSignal("Lives"), updateLives, sensor.playerConnections)
  listen(state, player:GetAttributeChangedSignal("Playing"), updateLives, sensor.playerConnections)
  listen(state, player.CharacterAdded, watchCharacter, sensor.playerConnections)
  if player.Character then
    watchCharacter(player.Character)
  else
    updateLives()
  end
end
local function detach(reason)
  local state = current
  if not state then
    return
  end
  local stats = clashStatsModule.get()
  if stats and not stats.frozen then
    clashStatsModule.finish(reason, now())
  end
  deactivate(state, reason, now())
  current = nil
  generation += 1
  disconnectPool(state, state.connections)
  labGates.reset()
end
function AutoSpam.setup(deps)
  if type(deps) ~= "table" or not deps.Utils or not deps.GameInfo or not deps.ClashStats or not deps.InputState or not deps.Motion or not deps.LabGates then
    return false, "dependências ausentes"
  end
  if current then
    detach("setup")
  end
  motionAPI, inputState, labGates = deps.Motion, deps.InputState, deps.LabGates
  utils, gameInfo, clashStatsModule = deps.Utils, deps.GameInfo, deps.ClashStats
  players, localPlayer = utils.getPlayers(), utils.getLocalPlayer()
  if not players or not localPlayer then
    return false, "serviços indisponíveis"
  end
  inputState.setAutoSpamActive(false)
  return true
end
function AutoSpam.bindCharacter(character)
  detach("rebind")
  local root = character and character:FindFirstChild("HumanoidRootPart")
  if not root or not root:IsA("BasePart") then
    return nil, "HumanoidRootPart indisponível"
  end
  local state = {
    character = character,
    root = root,
    connections = {},
    sensors = {},
    active = false,
    phase = "idle",
    reason = "waiting",
    gates = {},
  }

  current = state
  labGates.reset()
  local initial = gameInfo.getSnapshotAt(now())
  state.ball = initial and initial.ball
  for _, player in ipairs(gameInfo.getPlayers()) do
    watchPlayer(state, player)
  end
  listen(state, players.PlayerAdded, function(player)
    if current == state then
      watchPlayer(state, player)
    end
  end)
  listen(state, players.PlayerRemoving, function(player)
    local sensor = state.sensors[player.UserId]
    if sensor then
      disconnectPool(state, sensor.characterConnections)
      disconnectPool(state, sensor.playerConnections)
      state.sensors[player.UserId] = nil
    end
    if state.partner == player.UserId then
      deactivate(state, "opponent_left_or_died", now())
    end
  end)
  local world = utils.getWorkspace()
  listen(state, world:GetAttributeChangedSignal("MatchStatus"), function()
    clearObservation(state)
    for _, sensor in pairs(state.sensors) do
      local lives = sensor.player:GetAttribute("Lives")
      sensor.lives, sensor.reported = lives, false
      sensor.participated = world:GetAttribute("MatchStatus") == 6 and finite(lives) and lives > 0 and sensor.player:GetAttribute("Playing") ~= false
    end
    if world:GetAttribute("MatchStatus") ~= 6 then
      deactivate(state, "match_ended", now())
    end
  end)
  local humanoid = character:FindFirstChildOfClass("Humanoid")
  if humanoid then
    listen(state, humanoid.Died, function()
      if current == state then
        clashStatsModule.freeze(localPlayer.UserId, state)
        deactivate(state, "player_died", now())
      end
    end)
  end
  listen(state, character.AncestryChanged, function(_, parent)
    if not parent and current == state then
      detach("character_removed")
    end
  end)
  inputState.setAutoSpamActive(false)
  AutoSpam.step()
  return true
end
function AutoSpam.step(dt)
  local state = current
  if not state then
    return
  end
  if finite(dt) and dt > 0 then
    state.frameInterval = dt
  end
  local time = now()
  evaluate(state, selectSnapshot(state, gameInfo.getSnapshotAt(time), time), time, false)
end
function AutoSpam.detachCharacter() detach("detach") end
function AutoSpam.teardown()
  detach("teardown")
  utils, gameInfo, clashStatsModule = nil, nil, nil
  players, localPlayer = nil, nil
  motionAPI, inputState, labGates = nil, nil, nil
end
function AutoSpam.onBallSync(data)
  local state = current
  if not state or type(data) ~= "table" then
    return
  end
  local time = now()
  local s = gameInfo.getSnapshotAt(time)
  if not s then
    return
  end
  local received = data.Source == "packet" or data.Source == "replicator"
  if received then
    local incoming = data.Sequence or data.TeleportSequence
    local order = sequenceOrder(state.ball == s.ball and state or {}, incoming)
    if order == "old" or order == "invalid" or (order == "same" and state.receivedSequence == incoming and data.Teleported ~= true) then
      return
    end
    state.receivedSequence = incoming
    s = table.clone(s)
    s.syncSequence, s.syncAt = incoming, time
    if data.TargetPlayerID ~= nil then
      if not userId(data.TargetPlayerID) then
        state.target = nil
      end
      s.exchangeTargetId = data.TargetPlayerID
    end
    if data.Speed ~= nil then
      s.syncSpeed = data.Speed
    end
    if data.RealPosition ~= nil then
      s.realPosition = data.RealPosition
    end
    if vector(data.ForcedDirection) then
      s.syncDirection = data.ForcedDirection
    end
    s.teleported = data.Teleported == true
    if type(data.Locked) == "boolean" then
      s.locked = data.Locked
    end
    if data.ServerTime ~= nil then
      s.serverTime = data.ServerTime
    end
  end
  -- Keep targetSignals from the common snapshot; packet IDs only describe exchanges.
  evaluate(state, s, time, received)
end
function AutoSpam.onDefenseOpportunity(snapshot)
  local state = current
  if state and snapshot and snapshot.mode ~= "training" then
    evaluate(state, snapshot, now(), false)
  end
  return AutoSpam.isActive()
end
function AutoSpam.isActive() return current ~= nil and current.active end
function AutoSpam.canSendManual()
  local state = current
  return state ~= nil
    and utils ~= nil
    and utils.isActive()
    and inputState.isManualSpamActive()
    and state.root.Parent ~= nil
    and state.character.Parent ~= nil
    and playerIsAlive(localPlayer.UserId)
end
function AutoSpam.canSend()
  local state = current
  if not state or not state.active then
    return false
  end
  local time = now()
  local stop = lifecycleStopReason(state)
  if not stop then
    local s = gameInfo.getSnapshotAt(time)
    stop = deactivationGate(state, s) or labGates.getStopReason(s, state.root, state.partner, time)
  end
  if stop then
    state.gates.deactivation = stop
    deactivate(state, stop, time)
    state.lastSendBlockReason, state.lastSendBlockAt = stop, time
    return false
  end
  return true
end
function AutoSpam.hasClashPrediction() return false end
function AutoSpam.stopSpam(reason)
  if current then
    deactivate(current, reason or "stop_spam", now())
  end
end
function AutoSpam.getActivationContext()
  return { active = current ~= nil and current.active, reason = current and current.reason or "detached", partner = current and current.partner or -1 }
end
function AutoSpam.getTargetSwitch()
  return {
    timestampMs = current and (current.lastSwitchAt or 0) * 1000 or 0,
    partnerId = current and current.partner or -1,
    intervalMs = current and current.intervalMs or 0,
    resetToken = generation,
  }
end
function AutoSpam.getDashData()
  local dashing, speed, duration = motionAPI.getLocalDashState()
  return { dashing = dashing == true, speed = speed or 120, duration = duration or 0.2, windowFactor = 1 }
end
function AutoSpam.getStatus()
  local state = current
  local time = utils and now() or 0
  local s = state and gameInfo.getSnapshotAt(time)
  return {
    active = state ~= nil and state.active,
    phase = state and state.phase or "detached",
    engineVersion = 9,
    gatesReady = true,
    distance = CONFIG.DISTANCE,
    lab = labGates and labGates.getStatus() or {},
    reason = state and state.reason,
    gates = state and table.clone(state.gates) or {},
    candidateId = state and state.candidate or -1,
    targetId = state and state.target or -1,
    clashPartnerId = state and state.partner or -1,
    targetUncertain = s and s.targetUncertain == true or false,
    snapshotAge = s and finite(s.syncAt) and time - s.syncAt or nil,
    ballDistance = s and state and vector(s.position) and (s.position - state.root.Position).Magnitude or nil,
    lastActivationReason = lastActivationReason,
    lastActivationAt = lastActivationAt,
    lastStopReason = lastStopReason,
    lastStopAt = lastStopAt,
    lastSendBlockReason = state and state.lastSendBlockReason,
    lastSendBlockAt = state and state.lastSendBlockAt,
    clashStats = clashStatsModule and clashStatsModule.getStatus() or nil,
  }
end

-- contract
AutoSpam.__contract = {
  access = { methods = { canSend = "combat.runtime", canSendManual = "combat.runtime", stopSpam = "combat.runtime" } },
  requires = {
    LabGates = "spamlabgates",
    Motion = "playermotion",
    InputState = "inputstate",
    Utils = "utils",
    GameInfo = "gameinfo",
    ClashStats = "clashstats",
  },
  requiresMethods = {
    LabGates = { "reset", "observe", "canActivate", "getActivation", "getStopReason", "begin", "stop", "getStatus" },
    Motion = { "getLocalDashState", "getPlayerMotion" },
    InputState = { "isManualSpamActive", "setAutoSpamActive" },
    Utils = {
      "now",
      "getLocalPlayer",
      "getPlayers",
      "getWorkspace",
      "isActive",
      "getConfigValue",

      "trackCharacter",
      "untrackCharacter",
      "recordTransition",
    },
    GameInfo = { "getPlayerParts", "getPlayers", "getSnapshotAt", "isSnapshotValid" },
    ClashStats = { "getStatus", "begin", "finish", "observe", "freeze", "get", "waitForNextClash" },
  },
  provides = {
    "step",
    "setup",
    "bindCharacter",
    "detachCharacter",
    "teardown",
    "onBallSync",
    "onDefenseOpportunity",
    "isActive",
    "canSend",
    "canSendManual",
    "getActivationContext",
    "getStatus",
    "getTargetSwitch",
    "getDashData",
    "stopSpam",
    "hasClashPrediction",
  },
  bindCharacter = true,
}

return AutoSpam
