-- [[ lifecycle ]]
--!optimize 2

-- state
local Lifecycle = {}

-- events
local function event(name, report)
  local first, last, snapshot
  local created = {}
  function created.connect(callback)
    assert(type(callback) == "function", "Event callback required")
    local connection = { Connected = true, callback = callback, previous = last }
    function connection:Disconnect()
      if not self.Connected then
        return
      end
      self.Connected = false
      if self.previous then
        self.previous.next = self.next
      else
        first = self.next
      end
      if self.next then
        self.next.previous = self.previous
      else
        last = self.previous
      end
      self.previous, self.next, self.callback, snapshot = nil, nil, nil, nil
    end
    if last then
      last.next = connection
    else
      first = connection
    end
    last, snapshot = connection, nil
    return connection
  end
  function created.emit(...)
    if not snapshot then
      snapshot = {}
      local connection = first
      while connection do
        snapshot[#snapshot + 1] = connection
        connection = connection.next
      end
    end
    local dispatch = snapshot
    for _, connection in ipairs(dispatch) do
      if connection.Connected then
        local ok, reason = pcall(connection.callback, ...)
        if not ok then
          if report then
            pcall(report, name, reason)
          else
            warn("[" .. tostring(name) .. "] " .. tostring(reason))
          end
        end
      end
    end
  end
  function created.clear()
    while last do
      last:Disconnect()
    end
  end
  return created
end

-- input
local function inputMode(api)
  local input = game:GetService("UserInputService")
  local gui = game:GetService("GuiService")
  return {
    get = function()
      local ok, preferred = pcall(function()
        return input.PreferredInput
      end)
      local name = ok and preferred and preferred.Name
      if name == "Touch" then
        return "touch"
      end
      if name == "Gamepad" or name == "MicroGamepad" then
        return "gamepad"
      end
      if name == "KeyboardAndMouse" or input.KeyboardEnabled or input.MouseEnabled then
        return "pointer"
      end
      if input.GamepadEnabled then
        return "gamepad"
      end
      return input.TouchEnabled and "touch" or "pointer"
    end,
    isBlocked = function()
      local captured = api.ui and api.ui.isInputCaptured and api.ui.isInputCaptured() == true
      return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen == true or gui.SelectedObject ~= nil or captured
    end,
  }
end

-- context
function Lifecycle.context(api)
  local Runtime = api.import("universal/shared/feature_runtime")

  -- utils
  local utils = {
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
    getLocalPlayer = function()
      return api.player
    end,
    getPlayers = function()
      return game:GetService("Players")
    end,
    getWorkspace = function()
      return game:GetService("Workspace")
    end,
    getReplicatedStorage = function()
      return game:GetService("ReplicatedStorage")
    end,
    getRunService = function()
      return game:GetService("RunService")
    end,
    isActive = api.isActive,
    recordError = api.log,
    recordTransition = function(source, fromState, toState, reason)
      api.log(source, ("transition %s -> %s (%s)"):format(tostring(fromState), tostring(toState), tostring(reason)))
    end,
    isFiniteNumber = function(value)
      return type(value) == "number" and value == value and value > -math.huge and value < math.huge
    end,
    now = os.clock,
    apiVersion = function()
      return 1
    end,
    trackGlobal = function(connection)
      return api.scope.add(connection)
    end,
    untrackGlobal = function() end,
    trackCharacter = function(connection)
      return api.scope.add(connection)
    end,
    untrackCharacter = function() end,
  }

  -- siblings
  local function sibling(name)
    return api.import("games/phantom-ball/" .. name)
  end
  return {
    Utils = utils,
    Lifetime = {
      scope = function()
        return Runtime.childScope(api.scope)
      end,
    },
    Events = { create = event },
    Profiler = {
      begin = function()
        return os.clock()
      end,
      finish = function() end,
    },
    InputMode = inputMode(api),
    Options = {
      get = api.config.get,
      isEnabled = function(key)
        return api.config.get(key) == true
      end,
      observe = function(keys, callback)
        local observer = api.config.observe(keys, function()
          callback()
        end)
        return observer
      end,
    },
    NativeAbility = {
      create = function(ability, options)
        local native = api.ui and api.ui.nativeAbility
        if native and native.create then
          return native.create(api.scope, ability, options)
        end
        return { destroy = function() end, setState = function() end }
      end,
      reveal = function(ability)
        local native = api.ui and api.ui.nativeAbility
        if native and native.reveal then
          return native.reveal(ability)
        end
      end,
    },
    AbilityInfo = sibling("abilities/ability_info"),
    AutoDark = sibling("abilities/auto_dark"),
    AutoDash = sibling("abilities/auto_dash"),
    AutoFierce = sibling("abilities/auto_fierce"),
    AutoParry = sibling("combat/auto_parry"),
    AutoSpam = sibling("combat/auto_spam"),
    BallInfo = sibling("ball/ball_info"),
    ClashStats = sibling("ball/clash_stats"),
    DeflectCooldown = sibling("combat/deflect_cooldown"),
    Dash = sibling("abilities/dash"),
    DeflectGeometry = sibling("ball/deflect_geometry"),
    DynamicParry = sibling("combat/dynamic_parry"),
    GameInfo = sibling("match/game_info"),
    MatchState = sibling("match/match_state"),
    NativeAccess = sibling("native/native_access"),
    Players = sibling("match/players"),
    SendMethod = sibling("native/send_method"),
    GameRules = sibling("native/game_rules"),
    Spam = sibling("combat/spam"),
  }
end

-- migration
local function migrateConfig(data)
  local changed = false
  if data.AutoSpam == nil and type(data.AutoClash) == "boolean" then
    data.AutoSpam = data.AutoClash
    changed = true
  end
  if data.AutoParryFactor08Applied ~= true then
    data.AutoParryWindowFactor, data.AutoParryFactor08Applied, changed = 0.25, true, true
  elseif tonumber(data.AutoParryWindowFactor) == 0.8 then
    data.AutoParryWindowFactor, changed = 0.25, true
  end
  if data.AutoParryFactor03Applied ~= true then
    if tonumber(data.AutoParryWindowFactor) == 0.25 then
      data.AutoParryWindowFactor = 0.3
    end
    data.AutoParryFactor03Applied, changed = true, true
  end
  if data.ClickMethod == "Game" then
    data.ClickMethod, changed = "Deflect", true
  end
  if data.AutoParryLabFactorApplied ~= true then
    if data.AutoParryWindowFactor == nil or data.AutoParryWindowFactor == 0.3 or data.AutoParryWindowFactor == 0.45 then
      data.AutoParryWindowFactor = 0.4
    end
    data.AutoParryLabFactorApplied, changed = true, true
  end
  for _, key in ipairs({
    "AutoClash",
    "AutoClashActivationMs",
    "AutoClashDeactivationMs",
    "ClashMaxDistance",
    "AutoSpamClashPrediction",
    "AutoSpamPredictionMargin",
    "ClashGrace",
    "ClashMaxAge",
  }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  return changed
end

-- respawn
local respawnRoot
local function stopRespawn()
  if respawnRoot then
    respawnRoot.destroy()
    respawnRoot = nil
  end
  return true
end
local function startRespawn(api)
  local deps = Lifecycle.context(api)
  local player = api.player
  local utils = deps.Utils
  respawnRoot = deps.Lifetime.scope()
  local characterScope

  -- watching
  local function watch(character)
    if characterScope then
      characterScope.destroy()
    end
    characterScope = respawnRoot.child()
    local humanoids = {}
    local function bind(humanoid)
      if not humanoid:IsA("Humanoid") or humanoids[humanoid] then
        return
      end
      humanoids[humanoid] = true
      characterScope.connect(humanoid.Died, function()
        if
          player.Character == character
          and utils.isActive()
          and utils.getConfigValue("ParryOnDeath") == true
          and utils.getConfigValue("AutoParry") ~= true
        then
          utils.setConfig({ AutoParry = true })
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
local apiRef

-- importing
local function sibling(name)
  return import("games/phantom-ball/" .. name)
end

-- imports
local gameInfo = sibling("match/game_info")
local abilityInfo = sibling("abilities/ability_info")
local dash = sibling("abilities/dash")
local spam = sibling("combat/spam")
local autoDark = sibling("abilities/auto_dark")
local autoSpam = sibling("combat/auto_spam")
local players = sibling("match/players")
local crates = sibling("native/crates")
local combatLoop = sibling("combat/combat_loop")
local SETUP_ORDER = {
  "native/native_access",
  "abilities/ability_info",
  "match/players",
  "match/match_state",
  "match/game_info",
  "native/send_method",
  "native/crates",
  "combat/deflect_cooldown",
  "ball/ball_info",
  "ball/deflect_geometry",
  "ball/clash_stats",
  "abilities/dash",
  "combat/auto_spam",
  "combat/dynamic_parry",
  "combat/spam",
  "combat/auto_parry",
  "abilities/auto_dark",
  "abilities/auto_dash",
  "abilities/auto_fierce",
  "combat/combat_loop",
  "native/sword_audio",
}

-- attach
function Lifecycle.attach(declaration)
  -- controls
  declaration.controls = {
    setManualSpam = spam.setManualSpamActive,
    isManualSpamActive = spam.isManualSpamActive,
    onAutoDarkChanged = autoDark.sync,
    onUpDash = function()
      local ok, result = pcall(dash.upDash)
      if not ok and apiRef then
        apiRef.log("UpDash", result)
      end
    end,
    onPanic = function()
      if apiRef then
        apiRef.config.set("AutoParry", false)
        apiRef.config.set("AutoSpam", false)
      end
      spam.stopAllSpam()
      autoSpam.stopSpam()
    end,
  }

  -- actions
  declaration.actions = {
    panic = {
      onToggle = function(api, enabled, context)
        if context and context.setPrimaryActive then
          context.setPrimaryActive(false)
        end
        declaration.controls.onPanic()
      end,
    },
    upDash = {
      onToggle = function(api, enabled, context)
        local ok, reason = abilityInfo.getAbilityAvailability("abilities/dash")
        if ok then
          declaration.controls.onUpDash()
        elseif context and context.notify then
          context.notify(reason)
        end
      end,
      resolve = function(component)
        component.silentShortcut = true
      end,
    },
    manualSpam = {
      onToggle = function(api, enabled, context)
        if context and context.desktop then
          if api.config.get("ManualSpamMode") == "Hold" then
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
          return spam.isManualSpamActive()
        end
        return api.config.get("MiniSpamVisible") == true
      end,
      resolve = function(component, context)
        if not (context and context.desktop) then
          component.key = "MiniSpamVisible"
        end
        component.silentShortcut = true
      end,
    },
    spinSword = {
      create = function(api, context)
        return crates.create(nil, context)
      end,
    },
    spinEmote = {
      create = function(api, context)
        return crates.create(nil, context)
      end,
    },
    spinExplosion = {
      create = function(api, context)
        return crates.create(nil, context)
      end,
    },
  }

  -- declaration
  declaration.createActions = function(context)
    return crates.create(nil, context)
  end
  declaration.observeState = spam.observeSpam
  declaration.getGameContext = gameInfo.getGameContext
  declaration.areAbilitiesEnabled = abilityInfo.areAbilitiesEnabled
  declaration.getAbilityAvailability = abilityInfo.getAbilityAvailability
  declaration.observeAbilityMode = abilityInfo.observeAbilityMode
  declaration.hasClashPrediction = autoSpam.hasClashPrediction
  declaration.resetState = spam.resetState
  declaration.getJumpButton = function()
    local player = apiRef and apiRef.player
    local gui = player and player:FindFirstChildOfClass("PlayerGui")
    for _, name in ipairs({ "Interface", "MobileUI", "Buttons", "Jump", "Button" }) do
      gui = gui and gui:FindFirstChild(name)
    end
    return gui
  end
  declaration.miniVisibility = {
    MiniSpamVisible = function(api)
      if api.config.get("ManualSpamUIOnDuel") ~= true then
        return false
      end
      local match = gameInfo.getGameContext()
      if not match.inMatch or not match.alive or not match.roundActive then
        return false
      end
      return players.getLivingCount() == 2
    end,
  }
  declaration.updateBlocked = function()
    local ok, match = pcall(gameInfo.getGameContext)
    return ok and match ~= nil and match.inMatch == true
  end
  declaration.migrateConfig = migrateConfig

  -- loading
  declaration.onLoad = function(api)
    apiRef = api
    for _, name in ipairs(SETUP_ORDER) do
      local module = sibling(name)
      if module.setup then
        module.setup(api)
      end
    end
    startRespawn(api)
    local syncErrors = {}

    -- sync
    local function dispatchBallSync(decodedData)
      if not api.isActive() or type(decodedData) ~= "table" then
        return
      end
      local ok, result, detail = pcall(combatLoop.onBallSync, decodedData)
      if not ok or result == false then
        local message = not ok and debug.traceback(tostring(result), 2) or tostring(detail or "handler retornou false")
        local time = os.clock()
        if not syncErrors.combatloop or time - syncErrors.combatloop >= 1 then
          syncErrors.combatloop = time
          api.log("combatloop.onBallSync", message)
        end
      end
    end
    local pendingAttributeRefresh = false
    local function notifyBallSync(data)
      if type(data) ~= "table" then
        return
      end
      if data.Source == "clash" or (data.Source == "target" and data.TargetPlayerID == nil) then
        if pendingAttributeRefresh then
          return
        end
        pendingAttributeRefresh = true
        task.defer(function()
          pendingAttributeRefresh = false
          if api.isActive() then
            dispatchBallSync({ Source = "clash" })
          end
        end)
      else
        dispatchBallSync(data)
      end
    end
    local pendingSyncRefresh = false

    -- scheduling
    local function scheduleSyncRefresh()
      if pendingSyncRefresh then
        return
      end
      pendingSyncRefresh = true
      task.defer(function()
        pendingSyncRefresh = false
        if not api.isActive() then
          return
        end
        local refreshed = gameInfo.applySync(nil)
        if type(refreshed) == "table" then
          refreshed = table.clone(refreshed)
          refreshed.Source = "replicator"
          notifyBallSync(refreshed)
        end
      end)
    end
    local HttpService = game:GetService("HttpService")

    -- handling
    local function onBallSync(...)
      if not api.isActive() then
        return
      end
      local argCount = select("#", ...)
      local data
      for index = 1, argCount do
        local value = select(index, ...)
        if typeof(value) == "buffer" then
          if type(gameInfo.decodeBallPacket) == "function" then
            local packet = gameInfo.decodeBallPacket(value)
            if type(packet) == "table" and type(packet.Sequence) == "number" then
              packet.Source = "packet"
              if gameInfo.applyPacket(packet) then
                notifyBallSync(packet)
              end
            end
          end
          scheduleSyncRefresh()
          return
        end
        if type(value) == "table" then
          data = value
          break
        end
        if type(value) == "string" then
          local decodedOk, decoded = pcall(HttpService.JSONDecode, HttpService, value)
          if decodedOk and type(decoded) == "table" then
            data = decoded
            break
          end
        end
      end
      local decodedData = gameInfo.applySync(data)
      if type(decodedData) ~= "table" then
        scheduleSyncRefresh()
        return
      end
      decodedData = table.clone(decodedData)
      decodedData.Source = "packet"
      notifyBallSync(decodedData)
    end
    local watcherReady = gameInfo.installBallWatcher(function(connection)
      return api.scope.add(connection)
    end, notifyBallSync)
    if watcherReady ~= true then
      error("GameInfo.installBallWatcher falhou", 2)
    end
    gameInfo.bindBallSync(onBallSync)
    local maintenanceReady = gameInfo.startMaintenance({
      isActive = api.isActive,
      onBallSync = onBallSync,
    })
    if maintenanceReady ~= true then
      error("GameInfo.startMaintenance falhou", 2)
    end
    local providers = {
      autoparry = sibling("combat/auto_parry"),
      autospam = autoSpam,
      dynamicparry = sibling("combat/dynamic_parry"),
    }

    -- readouts
    local function statusOf(name)
      local provider = providers[name]
      if not provider or type(provider.getStatus) ~= "function" then
        return nil
      end
      local ok, value = pcall(provider.getStatus)
      return ok and type(value) == "table" and value or nil
    end
    local function finite(v)
      return type(v) == "number" and v == v and v > -math.huge and v < math.huge
    end
    local function positive(v)
      return finite(v) and v > 0
    end
    local function object(v)
      return type(v) == "table" and v or {}
    end
    local function text(v)
      return type(v) == "string" and v ~= "" and v ~= "nil" and v ~= "null"
    end
    local function formatPanels(data)
      data = object(data)
      local ap, auto = object(data.ap), object(data.autoSpam)
      local stats = object(auto.clashStats)
      local out = { ap = {}, gates = {}, travel = {}, distance = {} }
      if positive(ap.maxObservedCps) then
        out.ap[1] = string.format("AP max: %.2f CPS", ap.maxObservedCps)
      end
      local predictionGate = object(auto.gates).prediction
      if text(predictionGate) then
        out.gates[#out.gates + 1] = "Prediction: " .. predictionGate
      end
      if text(auto.lastActivationReason) then
        out.gates[#out.gates + 1] = "Last activation: " .. auto.lastActivationReason
      end
      if text(auto.lastStopReason) then
        out.gates[#out.gates + 1] = "Last deactivation: " .. auto.lastStopReason
      end
      local dynamic = object(data.dynamicParry)
      if text(dynamic.lastStopReason) and dynamic.lastStopReason ~= "player_died" and dynamic.lastStopReason ~= "opponent_left_or_died" then
        out.gates[#out.gates + 1] = "Dynamic deactivation: " .. dynamic.lastStopReason
      end
      local start = object(stats.startSample)
      if finite(start.distance) and start.distance >= 0 then
        out.distance[#out.distance + 1] = string.format("Start: %.1f studs", start.distance)
      end
      local sample = object(stats.endSample)
      if finite(sample.distance) and sample.distance >= 0 then
        out.distance[#out.distance + 1] = string.format(stats.frozen == true and "Final distance: %.1f studs" or "Distance: %.1f studs", sample.distance)
      end
      local speed = positive(sample.speed) and sample.speed or stats.speed
      if positive(speed) then
        out.distance[#out.distance + 1] = string.format("Speed: %.0f", speed)
      end
      if positive(stats.currentCps) then
        out.distance[#out.distance + 1] = string.format("Clash: %.2f CPS", stats.currentCps)
      end
      if positive(stats.duration) then
        out.distance[#out.distance + 1] = string.format("Duration: %.2fs", stats.duration)
      end
      local travel = object(data.travel or stats)
      if finite(travel.incomingRecordedAt) or finite(travel.outgoingRecordedAt) then
        local function tti(value)
          return finite(value) and value >= 0 and string.format("%.0f ms", value * 1000) or "unavailable"
        end
        out.travel[1] = "Last target TTI: " .. tti(travel.lastIncomingTTI)
        out.travel[2] = "Previous target TTI: " .. tti(travel.previousIncomingTTI)
        if finite(travel.outgoingRecordedAt) then
          out.travel[#out.travel + 1] = "Opponent target TTI: " .. tti(travel.lastOutgoingTTI)
          out.travel[#out.travel + 1] = "Previous opponent TTI: " .. tti(travel.previousOutgoingTTI)
        end
        return out
      end
      if finite(travel.travelElapsed) and travel.travelElapsed >= 0 and text(travel.travelTargetName) then
        out.travel[#out.travel + 1] = string.format("Target (%s): %.0f ms", travel.travelTargetName, travel.travelElapsed * 1000)
      end
      if positive(travel.lastTravelTime) then
        local who = text(travel.lastTravelTargetName) and (" (" .. travel.lastTravelTargetName .. ")") or ""
        out.travel[#out.travel + 1] = string.format("Last target%s: %.0f ms", who, travel.lastTravelTime * 1000)
      end
      if positive(travel.fatalTravelTime) then
        local who = text(travel.deceasedName) and (" (" .. travel.deceasedName .. ")") or ""
        out.travel[#out.travel + 1] = string.format("Last death%s: %.0f ms", who, travel.fatalTravelTime * 1000)
      end
      return out
    end
    local function panels()
      local lastActivation, lastStop = nil, nil
      local lastPeak = nil
      local lastTravel = {}
      local function finite(v)
        return type(v) == "number" and v == v and v > -math.huge and v < math.huge
      end
      local function validText(v)
        return type(v) == "string" and v ~= "" and v ~= "nil" and v ~= "null"
      end
      local function read()
        local enabled = {
          ap = api.config.get("APMaxCpsVisible") == true,
          gates = api.config.get("ClashGateInfoVisible") == true,
          travel = api.config.get("ClashTravelTimeVisible") == true,
          distance = api.config.get("ClashDistanceVisible") == true,
        }
        local data = {}
        if enabled.ap then
          data.ap = statusOf("autoparry")
        end
        if enabled.gates then
          data.dynamicParry = statusOf("dynamicparry")
        end
        if enabled.gates or enabled.travel or enabled.distance then
          data.autoSpam = statusOf("autospam")
        end
        if type(data.autoSpam) == "table" then
          local status = data.autoSpam
          if
            type(status.lastActivationReason) == "string"
            and status.lastActivationReason ~= ""
            and status.lastActivationReason ~= "nil"
            and status.lastActivationReason ~= "null"
          then
            lastActivation = status.lastActivationReason
          end
          if type(status.lastStopReason) == "string" and status.lastStopReason ~= "" and status.lastStopReason ~= "nil" and status.lastStopReason ~= "null" then
            lastStop = status.lastStopReason
          end
        end
        local status = type(data.autoSpam) == "table" and table.clone(data.autoSpam) or {}
        status.lastActivationReason, status.lastStopReason = lastActivation, lastStop
        data.autoSpam = status
        local peak = type(data.ap) == "table" and data.ap.maxObservedCps
        if finite(peak) and peak > 0 and (not lastPeak or peak > lastPeak) then
          lastPeak = peak
        end
        data.ap = { maxObservedCps = lastPeak }
        local stats = type(status.clashStats) == "table" and status.clashStats or {}
        if stats.partnerId and stats.partnerId ~= lastTravel.partnerId then
          lastTravel.partnerId = stats.partnerId
          lastTravel.outgoingRecordedAt, lastTravel.lastOutgoingTTI, lastTravel.previousOutgoingTTI = nil, nil, nil
        end
        if finite(stats.outgoingRecordedAt) then
          lastTravel.outgoingRecordedAt, lastTravel.lastOutgoingTTI, lastTravel.previousOutgoingTTI =
            stats.outgoingRecordedAt, stats.lastOutgoingTTI, stats.previousOutgoingTTI
        end
        if finite(stats.incomingRecordedAt) then
          lastTravel.incomingRecordedAt, lastTravel.lastIncomingTTI, lastTravel.previousIncomingTTI =
            stats.incomingRecordedAt, stats.lastIncomingTTI, stats.previousIncomingTTI
        end
        if finite(stats.travelElapsed) and stats.travelElapsed >= 0 and validText(stats.travelTargetName) then
          lastTravel.travelElapsed, lastTravel.travelTargetName = stats.travelElapsed, stats.travelTargetName
        end
        if finite(stats.lastTravelTime) and stats.lastTravelTime > 0 then
          lastTravel.lastTravelTime, lastTravel.lastTravelTargetName = stats.lastTravelTime, stats.lastTravelTargetName
        end
        if finite(stats.fatalTravelTime) and stats.fatalTravelTime > 0 then
          lastTravel.fatalTravelTime, lastTravel.deceasedName = stats.fatalTravelTime, stats.deceasedName
        end
        data.travel = lastTravel
        local panels = formatPanels(data)
        return panels
      end
    end
    declaration.readouts = {
      { id = "distance", key = "ClashDistanceVisible", anchor = Vector2.new(0.5, 0), position = UDim2.new(0.5, 0, 0, 0), panels = panels, keepLast = true },
      { id = "travel", key = "ClashTravelTimeVisible", anchor = Vector2.new(0.5, 1), position = UDim2.new(0.5, 0, 1, -20), panels = panels },
      { id = "gates", key = "ClashGateInfoVisible", anchor = Vector2.new(0, 0.5), position = UDim2.new(0, 0, 0.5, 0), panels = panels },
      { id = "ap", key = "APMaxCpsVisible", anchor = Vector2.new(1, 0.5), position = UDim2.new(1, 0, 0.5, 0), panels = panels },
    }
  end

  -- unloading
  declaration.onUnload = function()
    stopRespawn()
    for index = #SETUP_ORDER, 1, -1 do
      local module = sibling(SETUP_ORDER[index])
      if module.teardown then
        pcall(module.teardown)
      end
    end
    apiRef = nil
  end
end

-- module
return Lifecycle
