-- [[ lifecycle ]]
--!optimize 2

-- state
local apiRef
local utils, scope, stats, status = nil, nil, nil, {}
local respawnRoot
local Runtime = import("universal/shared/feature_runtime")
local swordAudio = import("games/blitz-ball/native/sword_audio")
local telemetry = import("games/blitz-ball/match/telemetry")
local nativeAccess = import("games/blitz-ball/native/native_access")
local autoParry = import("games/blitz-ball/combat/auto_parry")
local autoSpam = import("games/blitz-ball/combat/auto_spam")
local dynamicParry = import("games/blitz-ball/combat/dynamic_parry")
local combatLoop = import("games/blitz-ball/combat/combat_loop")
local matchState = import("games/blitz-ball/match/match_state")
local blockInput = import("games/blitz-ball/native/block_input")
local Lifecycle = {}

-- context

-- input
local function createInputMode(api)
  return {
    isBlocked = function()
      local input = game:GetService("UserInputService")
      local gui = game:GetService("GuiService")
      local captured = api.ui and api.ui.isInputCaptured and api.ui.isInputCaptured() == true
      return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen == true or gui.SelectedObject ~= nil or captured
    end,
  }
end

-- settings
local function createSettings(scope, utils)
  local current = {}
  local keys = {
    AP = "BlitzAutoParry",
    AutoSpam = "BlitzAutoSpam",
    Spam = "BlitzSpam",
  }
  local function refresh()
    for name, key in pairs(keys) do
      current[name] = utils.getConfigValue(key) == true
    end
    current.rateMode = utils.getConfigValue("BlitzSpamRateMode")
    current.cps = utils.getConfigValue("BlitzCPS")
    current.cpf = utils.getConfigValue("BlitzCPF")
    current.ms = utils.getConfigValue("BlitzMS")
    current.duelPanel = utils.getConfigValue("BlitzManualUIOnDuel") == true
    current.distanceInfo = utils.getConfigValue("BlitzClashDistanceVisible") == true
  end
  refresh()
  scope.add(utils.observeConfig(refresh))
  return current
end

-- buttons
local nativeUI = {
  editButton = function(button)
    local nativeAbility = apiRef.ui and (apiRef.ui.nativeAbility or apiRef.ui.native)
    if nativeAbility and nativeAbility.editButton then
      return nativeAbility.editButton(scope, button)
    end
    return { destroy = function() end, setState = function() end }
  end,
}

-- combat
local function watch(lifetime, player)
  local T, Flight, Rules, AbilityFlight, Preferences = nativeAccess.load()
  if not lifetime.alive then
    return
  end
  local settings = createSettings(lifetime, utils)
  local input = blockInput.create(player, Preferences, T, apiRef.env.get)
  local match = matchState.create(player, settings, stats, status)
  local ap = autoParry.create(player, player.UserId, T, Flight, Rules, AbilityFlight, match.root, input)
  local spam = autoSpam.create(status, T, Rules, player.UserId)
  local dynamic = dynamicParry.create(lifetime, utils, player, input, createInputMode(apiRef), nativeUI)
  local loop = combatLoop.create(lifetime, utils, player, T, settings, match, input, ap, spam, dynamic, stats, status)
  local remotes = nativeAccess.createRemotes(lifetime, function(s)
    local old = match.read()
    if match.accept(s) then
      ap.onSnapshot(old, s)
      loop.step()
    end
  end, function(kind, a, reason, result, ready)
    if kind == "state" then
      local old = match.read()
      if match.accept(a) then
        ap.onSnapshot(old, a)
      end
    elseif kind == "result" and match.valid(result) then
      if match.isStaleResult(result) then
        return
      end
      local old = match.read()
      if match.accept(result) then
        ap.onSnapshot(old, result)
      end
      if match.matchesResult(result) then
        ap.onResult(reason, result, ready, match.read())
      end
    end
    loop.step()
  end)
  local function sync()
    local ok, reason = remotes.sync()
    if not ok then
      utils.recordError("blitz-ball.sync", tostring(reason))
    end
  end
  lifetime.connect(player.CharacterAdded, function()
    match.reset()
    ap.reset()
    spam.reset("player unavailable")
    dynamic.reset()
    local dynamicState = dynamic.status()
    status.dynamicActive = dynamicState.active
    status.dynamicGate = dynamicState.gate
    status.dynamicLastDeactivation = dynamicState.lastStopReason
    input.resetPress()
    input.resetBackend()
    sync()
  end)
  local Run = game:GetService("RunService")
  lifetime.connect(Run.Heartbeat, loop.frame)
  lifetime.connect(Run.RenderStepped, loop.step)
  sync()
end

-- controls
local function setManualSpam(value)
  return utils and utils.setConfig({ BlitzSpam = value == true }) or false
end
local function isManualSpamActive()
  return utils and utils.getConfigValue("BlitzSpam") == true or false
end
local function getStatus()
  local result = stats and stats.read() or { apCps = 0, apMaxCps = 0, spamCps = 0 }
  local fresh = status.observedAt and workspace:GetServerTimeNow() - status.observedAt <= 0.45
  result.ballSpeed, result.clash = fresh and status.ballSpeed or nil, fresh and status.clash or false
  result.duel = fresh and status.duel or false
  result.inMatch = fresh and status.inMatch == true or false
  result.distance, result.startDistance = status.distance, status.startDistance
  result.autoActive = status.autoActive == true
  result.dynamicActive = status.dynamicActive == true
  result.autoGate, result.autoInputGate = status.autoGate, status.autoInputGate
  result.autoDistance, result.autoRangeMin, result.autoRangeMax = status.autoDistance, status.autoRangeMin, status.autoRangeMax
  result.dynamicGate, result.dynamicLastDeactivation = status.dynamicGate, status.dynamicLastDeactivation
  result.lastActivation, result.lastDeactivation = status.lastActivation, status.lastDeactivation
  return result
end

-- respawn

-- teardown
local function teardownRespawn()
  if respawnRoot then
    respawnRoot.destroy()
    respawnRoot = nil
  end
  return true
end

-- setup
local function setupRespawn(api)
  teardownRespawn()
  local player = api.player
  respawnRoot = Runtime.childScope(api.scope)
  local characterScope

  -- watching
  local function watch(character)
    if characterScope then
      characterScope.destroy()
    end
    characterScope = respawnRoot.child()
    local seen = {}
    local function bind(humanoid)
      if not humanoid:IsA("Humanoid") or seen[humanoid] then
        return
      end
      seen[humanoid] = true
      characterScope.connect(humanoid.Died, function()
        if
          player.Character == character
          and utils.isActive()
          and utils.getConfigValue("BlitzParryOnDeath") == true
          and utils.getConfigValue("BlitzAutoParry") ~= true
        then
          utils.setConfig({ BlitzAutoParry = true })
        end
      end)
    end
    characterScope.connect(character.ChildAdded, bind)
    for _, child in ipairs(character:GetChildren()) do
      bind(child)
    end
  end
  respawnRoot.connect(player.CharacterAdded, watch)
  respawnRoot.connect(player.CharacterRemoving, function()
    if characterScope then
      characterScope.destroy()
      characterScope = nil
    end
  end)
  if player.Character then
    watch(player.Character)
  end
  return true
end

-- lifecycle
local function teardownCombat()
  if scope then
    scope.destroy()
    scope = nil
  end
  return true
end
local function setupCombat(api)
  teardownCombat()
  utils = {
    getConfigValue = api.config.get,
    setConfig = function(values)
      for key, value in pairs(values) do
        api.config.set(key, value)
      end
      return true
    end,
    observeConfig = function(callback)
      return api.config.observe(callback)
    end,
    isActive = api.isActive,
    recordError = api.log,
    getLocalPlayer = function()
      return api.player
    end,
  }
  stats, status = telemetry.createStats(), {}
  local player = api.player
  local lifetime = Runtime.childScope(api.scope)
  scope = lifetime
  local function start()
    local attempt = lifetime.child()
    local ok, reason = pcall(watch, attempt, player)
    if not ok and lifetime.alive then
      attempt.destroy()
      api.log("blitz-ball.setup", tostring(reason))
      lifetime.delay(2, start)
    end
  end
  lifetime.defer(start)
  return true
end

-- attach
function Lifecycle.attach(declaration)
  declaration.fingerprint = nativeAccess.fingerprint
  declaration.readouts = telemetry.create({ getStatus = getStatus })
  declaration.controls = {
    setManualSpam = setManualSpam,
    isManualSpamActive = isManualSpamActive,
  }

  -- actions
  declaration.actions = {
    manualSpam = {
      onToggle = function(api, enabled, context)
        if context and context.desktop then
          if api.config.get("BlitzManualMode") == "Hold" then
            return false
          end
          context.setPrimaryActive(enabled)
        elseif context then
          context.showPrimary(enabled)
        end
        return true
      end,
      state = function(api, context)
        if context and context.desktop then
          return isManualSpamActive()
        end
        return api.config.get("BlitzMiniSpamVisible") == true
      end,
      resolve = function(component, context)
        if not (context and context.desktop) then
          component.key = "BlitzMiniSpamVisible"
        end
        component.silentShortcut = true
      end,
    },
  }
  declaration.miniVisibility = {
    BlitzMiniSpamVisible = function()
      return apiRef ~= nil and apiRef.config.get("BlitzManualUIOnDuel") == true and getStatus().duel == true
    end,
  }
  declaration.updateBlocked = function()
    return getStatus().inMatch == true
  end

  -- loading
  declaration.onLoad = function(api)
    apiRef = api
    setupCombat(api)
    swordAudio.setup(api)
    setupRespawn(api)
  end
  declaration.onUnload = function()
    teardownCombat()
    swordAudio.teardown()
    teardownRespawn()
    apiRef = nil
  end
end

-- module
return Lifecycle
