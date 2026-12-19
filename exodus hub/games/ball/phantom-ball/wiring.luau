-- [[ games/ball/phantom-ball/wiring: handlers e ciclo de vida do Phantom Ball ]]
--!optimize 2
-- Liga controles, ações, onLoad/onUnload, updateBlocked e migrateConfig
-- na declaração do init. Cada módulo irmão monta as próprias
-- dependências no setup(api), em ordem de dependência (SETUP_ORDER).
local apiRef
local function sibling(name)
  return import("games/ball/phantom-ball/" .. name)
end
local gameInfo = sibling("game_info")
local inputState = sibling("input_state")
local autoDark = sibling("auto_dark")
local movement = sibling("movement")
local autoSpam = sibling("auto_spam")
local spam = sibling("spam")
local playerRegistry = sibling("player_registry")
local inventoryActions = sibling("inventory_actions")
local telemetry = sibling("telemetry")
local combatLoop = sibling("combat_loop")
local SETUP_ORDER = {
  "rules",
  "targeting",
  "trajectory",
  "ball_projection",
  "presence",
  "ball_sync",
  "snapshots",
  "native_api",
  "abilities",
  "player_registry",
  "input_state",
  "network_latency",
  "player_motion",
  "match_state",
  "training",
  "ball_observer",
  "game_info",
  "remote",
  "movement",
  "inventory_actions",
  "ability_guard",
  "cooldown",
  "ball_physics",
  "deflect_geometry",
  "clash_stats",
  "dash",
  "auto_spam",
  "dynamic_parry",
  "spam",
  "auto_parry",
  "auto_dark",
  "auto_dash",
  "auto_fierce",
  "combat_loop",
  "sword_audio",
}
local Wiring = {}
function Wiring.attach(declaration)
  declaration.controls = {
    setManualSpam = inputState.setManualSpamActive,
    isManualSpamActive = inputState.isManualSpamActive,
    onAutoDarkChanged = autoDark.sync,
    onUpDash = function()
      local ok, result = pcall(movement.upDash)
      if not ok and apiRef then
        apiRef.log("UpDash", result)
      end
    end,
    onPanic = function()
      if apiRef then
        apiRef.config.set("AutoParry", false)
        apiRef.config.set("AutoSpam", false)
      end
      inputState.stopAllSpam()
      autoSpam.stopSpam()
    end,
  }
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
        local ok, reason = gameInfo.getAbilityAvailability("dash")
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
          return inputState.isManualSpamActive()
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
        return inventoryActions.create(nil, context)
      end,
    },
    spinEmote = {
      create = function(api, context)
        return inventoryActions.create(nil, context)
      end,
    },
    spinExplosion = {
      create = function(api, context)
        return inventoryActions.create(nil, context)
      end,
    },
  }
  declaration.createActions = function(context)
    return inventoryActions.create(nil, context)
  end
  declaration.observeState = inputState.observeSpam
  declaration.getGameContext = gameInfo.getGameContext
  declaration.areAbilitiesEnabled = gameInfo.areAbilitiesEnabled
  declaration.getAbilityAvailability = gameInfo.getAbilityAvailability
  declaration.observeAbilityMode = gameInfo.observeAbilityMode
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
      return playerRegistry.getLivingCount() == 2
    end,
  }
  -- Whole match, not just clash/spam: inMatch already means inside the
  -- round, alive, with lives left. pcall-guarded: an error here would
  -- count as blocked forever, and getGameContext only throws when the
  -- module is not set up (then he is not in a match anyway).
  declaration.updateBlocked = function()
    local ok, match = pcall(gameInfo.getGameContext)
    return ok and match ~= nil and match.inMatch == true
  end
  declaration.migrateConfig = function(data)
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
  declaration.onLoad = function(api)
    apiRef = api
    local Runtime = api.import("universal/runtime")
    for _, name in ipairs(SETUP_ORDER) do
      local module = sibling(name)
      if module.setup then
        module.setup(api)
      end
    end
    -- Parry on death.
    local player = api.player
    local assistScope = Runtime.childScope(api.scope)
    local characterScope
    local function watch(character)
      if characterScope then
        characterScope.destroy()
      end
      characterScope = assistScope.child()
      local humanoids = {}
      local function bind(humanoid)
        if not humanoid:IsA("Humanoid") or humanoids[humanoid] then
          return
        end
        humanoids[humanoid] = true
        characterScope.connect(humanoid.Died, function()
          if player.Character == character and api.isActive() and api.config.get("ParryOnDeath") == true and api.config.get("AutoParry") ~= true then
            api.config.set("AutoParry", true)
          end
        end)
      end
      characterScope.connect(character.ChildAdded, bind)
      for _, child in ipairs(character:GetChildren()) do
        bind(child)
      end
    end
    assistScope.connect(player.CharacterAdded, watch)
    assistScope.connect(player.CharacterRemoving, function()
      if characterScope then
        characterScope.destroy()
        characterScope = nil
      end
    end)
    if player.Character then
      watch(player.Character)
    end
    -- BallSync dispatch: combat_loop is the only
    -- subscriber; it fans out to auto spam/parry/dash internally.
    local syncErrors = {}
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
    -- Readouts need the status providers; built here, read by core after
    -- onLoad when composing the model.
    local providers = {
      autoparry = sibling("auto_parry"),
      autospam = autoSpam,
      dynamicparry = sibling("dynamic_parry"),
    }
    declaration.readouts = telemetry.create({
      utils = { getConfigValue = api.config.get },
      status = {
        get = function(name)
          local provider = providers[name]
          if not provider or type(provider.getStatus) ~= "function" then
            return nil
          end
          local ok, value = pcall(provider.getStatus)
          return ok and type(value) == "table" and value or nil
        end,
      },
    })
  end
  declaration.onUnload = function()
    for index = #SETUP_ORDER, 1, -1 do
      local module = sibling(SETUP_ORDER[index])
      if module.teardown then
        pcall(module.teardown)
      end
    end
    apiRef = nil
  end
end
return Wiring
