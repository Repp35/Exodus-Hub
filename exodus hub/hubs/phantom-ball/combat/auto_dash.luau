-- [[ auto dash ]]
--!optimize 2

-- module
local AutoDash = {}
local abilityAPI, motionAPI, matchAPI
local deflectGeometry
local utils
local gameInfo
local dash
local movement
local localPlayer
local runService
local root
local heartbeat
local lastTickAt = -math.huge
local inFlight, handledSignals = nil, {}
local exchangePartner = nil
local exchangeTarget = nil
local exchangeChanges = 0
local exchangeAt = nil

-- configuration
local CONFIG = {
  MAX_EXCHANGE_AGE = 1,
  MAX_EVENT_AGE = 0.2,
  MIN_UP_SPEED = 68,
  MAX_HORIZONTAL_RATIO = 0.65,
  TICK_INTERVAL = 1 / 120,
}

-- helpers
local function finite(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end
local function validVector(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end

-- event-filtering
local function clearExchange()
  exchangePartner, exchangeTarget, exchangeChanges, exchangeAt = nil, nil, 0, nil
end
local function clashPartner(packetTarget)
  local time = utils.now()
  local physics = deflectGeometry.getDefensePhysics()
  local context = matchAPI.getClashContext(true)
  local snapshot = gameInfo.getSnapshotAt(time)
  if
    not physics
    or physics.inClash ~= true
    or not context
    or not gameInfo.isSnapshotValid(snapshot)
    or snapshot.targetUncertain
    or snapshot.teleported
    or snapshot.locked
    or (snapshot.syncAt ~= nil and (not finite(snapshot.syncAt) or time < snapshot.syncAt or time - snapshot.syncAt > 0.5))
  then
    clearExchange()
    return nil
  end
  local partner, target = context.partnerId, packetTarget or snapshot.targetId
  if not finite(partner) or partner <= 0 or partner == localPlayer.UserId or (target ~= localPlayer.UserId and target ~= partner) then
    clearExchange()
    return nil
  end
  if exchangePartner ~= partner or (exchangeAt and (time < exchangeAt or time - exchangeAt > CONFIG.MAX_EXCHANGE_AGE)) then
    clearExchange()
    exchangePartner = partner
  end
  if exchangeTarget ~= target then
    if exchangeTarget ~= nil then
      exchangeChanges = exchangeChanges + 1
    end
    exchangeTarget, exchangeAt = target, time
  end
  if exchangeChanges < 2 then
    return nil
  end
  return partner
end
local function relevantOpponent(event) return clashPartner() == event.userId end

-- event-handling
local function onDash(event)
  local localRoot = root
  if
    not localRoot
    or not localRoot.Parent
    or inFlight
    or not utils.isActive()
    or utils.getConfigValue("AutoClashUpDash") ~= true
    or not abilityAPI.areAbilitiesEnabled()
  then
    return
  end
  if
    type(event) ~= "table"
    or event.confirmed ~= true
    or not finite(event.signalAt)
    or not finite(event.detectedAt)
    or not validVector(event.position)
    or not validVector(event.velocity)
  then
    return
  end
  local time = utils.now()
  if not finite(event.userId) or event.userId <= 0 then
    return
  end
  if
    time < event.detectedAt
    or time - event.detectedAt > CONFIG.MAX_EVENT_AGE
    or event.userId == localPlayer.UserId
    or handledSignals[event.userId] == event.signalAt
  then
    return
  end
  local player = event.player
  if not player or player.UserId ~= event.userId then
    return
  end
  if event.signalActive ~= true or not motionAPI.isPlayerDashing(player) then
    return
  end
  local character = player.Character
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  local localHumanoid = localRoot.Parent:FindFirstChildOfClass("Humanoid")
  if not humanoid or humanoid.Health <= 0 or not localHumanoid or localHumanoid.Health <= 0 then
    return
  end
  local velocity = event.velocity
  local horizontalSpeed = math.sqrt(velocity.X * velocity.X + velocity.Z * velocity.Z)
  if velocity.Y < CONFIG.MIN_UP_SPEED or horizontalSpeed > velocity.Y * CONFIG.MAX_HORIZONTAL_RATIO then
    return
  end
  if not relevantOpponent(event, localRoot) then
    return
  end
  local token = {}
  inFlight = token
  local ok, result = pcall(movement.upDash)
  if inFlight == token then
    inFlight = nil
    if ok and result == true and root == localRoot then
      handledSignals[event.userId] = event.signalAt
    end
  end
  if not ok then
    warn("[AutoDash] " .. tostring(result))
  end
end

-- setup
function AutoDash.setup(deps)
  if type(deps) ~= "table" or type(deps.DeflectGeometry) ~= "table" then
    return false, "DeflectGeometry ausente"
  end
  if type(deps) ~= "table" or not deps.Utils or not deps.GameInfo or not deps.Dash or not deps.Movement then
    return false, "dependências ausentes"
  end
  AutoDash.teardown()

  abilityAPI, motionAPI, matchAPI = deps.Abilities, deps.Motion, deps.MatchState
  deflectGeometry = deps.DeflectGeometry
  utils, gameInfo, dash, movement = deps.Utils, deps.GameInfo, deps.Dash, deps.Movement
  localPlayer, runService = utils.getLocalPlayer(), utils.getRunService()
  if not localPlayer or not runService then
    return false, "serviços indisponíveis"
  end
  dash.setHandler(onDash)
  return true
end

-- character-binding
function AutoDash.bindCharacter(character)
  AutoDash.detachCharacter()
  local newRoot = character and character:FindFirstChild("HumanoidRootPart")
  if not newRoot or not newRoot:IsA("BasePart") or not newRoot.Parent then
    return nil, "HumanoidRootPart indisponível"
  end
  root, lastTickAt = newRoot, -math.huge
  heartbeat = runService.Heartbeat:Connect(function()
    if not root or not root.Parent then
      return
    end
    local time = utils.now()
    if time >= lastTickAt and time - lastTickAt < CONFIG.TICK_INTERVAL then
      return
    end
    lastTickAt = time
    if not utils.isActive() or utils.getConfigValue("AutoClashUpDash") ~= true or not abilityAPI.areAbilitiesEnabled() then
      clearExchange()
      return
    end
    local partner = clashPartner()
    if partner then
      dash.tick(time, true, partner)
    end
  end)
  utils.trackCharacter(heartbeat)
  return true
end
function AutoDash.onBallSync(data)
  if not root or not utils or not utils.isActive() or utils.getConfigValue("AutoClashUpDash") ~= true then
    clearExchange()
    return
  end
  if type(data) ~= "table" then
    return
  end
  if data.Teleported then
    clearExchange()
    return
  end
  clashPartner(data.TargetPlayerID)
end
function AutoDash.detachCharacter()
  root, inFlight, lastTickAt = nil, nil, -math.huge
  table.clear(handledSignals)
  clearExchange()
  if heartbeat then
    utils.untrackCharacter(heartbeat)
    heartbeat:Disconnect()
    heartbeat = nil
  end
end
function AutoDash.teardown()
  AutoDash.detachCharacter()
  if dash then
    dash.setHandler(nil)
  end
  utils, gameInfo, dash, movement, localPlayer, runService = nil, nil, nil, nil, nil, nil
  abilityAPI, motionAPI, matchAPI = nil, nil, nil
end

-- contract
AutoDash.__contract = {
  requires = {
    MatchState = "matchstate",
    Motion = "playermotion",
    Abilities = "abilities",
    DeflectGeometry = "deflectgeometry",
    Utils = "utils",
    GameInfo = "gameinfo",
    Dash = "dash",
    Movement = "movement",
  },
  requiresMethods = {
    MatchState = { "getClashContext" },
    Motion = { "isPlayerDashing" },
    Abilities = { "areAbilitiesEnabled" },
    DeflectGeometry = { "getDefensePhysics" },
    Utils = {
      "getLocalPlayer",
      "getRunService",
      "getConfigValue",
      "isActive",
      "now",
      "trackCharacter",
      "untrackCharacter",
    },
    GameInfo = { "getSnapshotAt", "isSnapshotValid" },
    Dash = { "setHandler", "tick" },
    Movement = { "upDash" },
  },
  provides = { "setup", "bindCharacter", "detachCharacter", "teardown", "onBallSync" },
  bindCharacter = true,
}

return AutoDash
