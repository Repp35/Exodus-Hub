-- [[ lifecycle ]]
--!optimize 2

-- state
local apiRef
local utils, scope, stats, status = nil, nil, nil, {}
local respawnRoot
local Runtime = import("universal/shared/feature_runtime")
local swordAudio = import("games/blitz-ball/native/sword_audio")
local clashStats = import("games/blitz-ball/ball/clash_stats")
local deflectGeometry = import("games/blitz-ball/ball/deflect_geometry")
local ballInfo = import("games/blitz-ball/ball/ball_info")
local gameInfoModule = import("games/blitz-ball/match/game_info")
local playersModule = import("games/blitz-ball/match/players")
local spamModule = import("games/blitz-ball/combat/spam")
local deflectCooldown = import("games/blitz-ball/combat/deflect_cooldown")
local nativeAccess = import("games/blitz-ball/native/native_access")
local autoParry = import("games/blitz-ball/combat/auto_parry")
local autoSpam = import("games/blitz-ball/combat/auto_spam")
local dynamicParry = import("games/blitz-ball/combat/dynamic_parry")
local combatLoop = import("games/blitz-ball/combat/combat_loop")
local matchState = import("games/blitz-ball/match/match_state")
local sendMethod = import("games/blitz-ball/native/send_method")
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
  local cooldown = deflectCooldown.create(player)
  local input = sendMethod.create(player, Preferences, T, apiRef.env.get, cooldown)
  local players = playersModule.create(player)
  local match = matchState.create(player)
  local gameInfo = gameInfoModule.create(player, settings, stats, status, players, match)
  local geometry = deflectGeometry.create(T, Rules)
  local ball = ballInfo.create(T, Flight, Rules, AbilityFlight, players.root, player.UserId, geometry)
  local ap = autoParry.create(player, player.UserId, T, ball, input, cooldown)
  local spam = autoSpam.create(status, T, Rules, player.UserId, geometry)
  local dynamic = dynamicParry.create(lifetime, utils, player, input, createInputMode(apiRef), nativeUI)
  local loop = combatLoop.create(lifetime, utils, player, T, settings, gameInfo, match, players, input, ap, spam, spamModule, dynamic, stats, status, cooldown)
  local remotes = gameInfo.connect(lifetime, function(s)
    local old = gameInfo.read()
    if gameInfo.accept(s) then
      ap.onSnapshot(old, s)
      loop.step()
    end
  end, function(kind, a, reason, result, ready)
    if kind == "state" then
      local old = gameInfo.read()
      if gameInfo.accept(a) then
        ap.onSnapshot(old, a)
      end
    elseif kind == "result" and gameInfo.valid(result) then
      if gameInfo.isStaleResult(result) then
        return
      end
      local old = gameInfo.read()
      if gameInfo.accept(result) then
        ap.onSnapshot(old, result)
      end
      if gameInfo.matchesResult(result) then
        ap.onResult(reason, result, ready, gameInfo.read())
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
    gameInfo.reset()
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
  return spamModule.create(utils).setManualSpamActive(value)
end
local function isManualSpamActive()
  return spamModule.create(utils).isManualSpamActive()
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
  stats, status = clashStats.create(), {}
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

-- readouts
local function lines(text)
  return string.split(text, "\n")
end
local function createReadouts(combat)
  local readouts = {
    {
      id = "blitz-ap",
      key = "BlitzAPInfoVisible",
      anchor = Vector2.new(1, 0.5),
      position = UDim2.new(1, 0, 0.5, 0),
      lines = function()
        local state = combat.getStatus()
        return lines(string.format("AP sent: %d CPS\nAP max: %d CPS", state.apCps, state.apMaxCps))
      end,
    },
    {
      id = "blitz-spam",
      key = "BlitzSpamInfoVisible",
      anchor = Vector2.new(0, 0.5),
      position = UDim2.new(0, 0, 0.5, 0),
      lines = function()
        return lines(string.format("Spam sent: %d CPS", combat.getStatus().spamCps))
      end,
    },
    {
      id = "blitz-distance",
      key = "BlitzClashDistanceVisible",
      anchor = Vector2.new(0.5, 0),
      position = UDim2.new(0.5, 0, 0, 35),
      lines = function()
        local state = combat.getStatus()
        if not state.distance then
          return lines("Clash distance unavailable")
        end
        local label = state.clash and "Distance" or "Last distance"
        local start = state.startDistance and string.format("\nFirst sample: %.1f studs", state.startDistance) or ""
        return lines(string.format("%s: %.1f studs%s", label, state.distance, start))
      end,
    },
    {
      id = "blitz-travel",
      key = "BlitzTravelVisible",
      anchor = Vector2.new(0.5, 1),
      position = UDim2.new(0.5, 0, 1, -20),
      lines = function()
        local state = combat.getStatus()
        local function ms(value)
          return value and string.format("%.0f ms", value * 1000) or "unavailable"
        end
        local current = state.legElapsed and string.format("Current leg (%s): %s\n", state.legToPlayer and "to you" or "away", ms(state.legElapsed)) or ""
        return lines(
          current
            .. "Last incoming leg: "
            .. ms(state.incomingTime)
            .. "\nPrevious incoming: "
            .. ms(state.previousIncomingTime)
            .. "\nLast outgoing leg: "
            .. ms(state.outgoingTime)
            .. "\nPrevious outgoing: "
            .. ms(state.previousOutgoingTime)
            .. "\nObserved estimates"
        )
      end,
    },
    {
      id = "blitz-gates",
      key = "BlitzGateVisible",
      anchor = Vector2.new(0, 0.5),
      position = UDim2.new(0, 0, 0.5, 35),
      lines = function()
        local state = combat.getStatus()
        return lines(
          "Auto Spam: "
            .. (state.autoActive and "ON" or "OFF")
            .. "\nGate: "
            .. (state.autoGate or "waiting for state")
            .. (state.autoDistance and string.format("\nDistance: %.1f | pre-clash: %.1f-%.1f", state.autoDistance, state.autoRangeMin, state.autoRangeMax) or "")
            .. "\nLast activation gate: "
            .. (state.lastActivation or "not triggered")
            .. "\nLast deactivation gate: "
            .. (state.lastDeactivation or "not triggered")
            .. "\nDynamic Parry: "
            .. (state.dynamicActive and "ON" or "OFF")
            .. "\nDynamic deactivation gate: "
            .. (state.dynamicGate or "inactive")
            .. (state.autoInputGate and "\nInput: " .. state.autoInputGate or "")
        )
      end,
    },
    {
      id = "blitz-ball",
      key = "BlitzBallInfoVisible",
      anchor = Vector2.new(0.5, 0),
      position = UDim2.new(0.5, 0, 0, 0),
      lines = function()
        local state = combat.getStatus()
        return lines(
          state.ballSpeed and string.format("Ball speed: %.0f\nClash: %s", state.ballSpeed, state.clash and "active" or "inactive") or "Ball data unavailable"
        )
      end,
    },
  }
  return readouts
end

-- attach
function Lifecycle.attach(declaration)
  declaration.fingerprint = nativeAccess.fingerprint
  declaration.readouts = createReadouts({ getStatus = getStatus })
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
