-- [[ Phantom Ball ]]
--!optimize 2
-- Declarative game definition + wiring. The combat/game modules beside
-- this init keep their logic; each setup(api) builds its dependencies
-- from sibling imports (see deps.luau). This init declares
-- pages/minis/input/defaults, sets the modules up in dependency order
-- and binds BallSync, exactly as game_ui + game_runtime did.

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
local matchState = sibling("match_state")
local playerRegistry = sibling("player_registry")
local inventoryActions = sibling("inventory_actions")
local telemetry = sibling("telemetry")
local combatLoop = sibling("combat_loop")

local definition = {
  input = {
    primary = { visibleKey = "MiniSpamVisible", bindingKey = "SpamKeybind", modeKey = "ManualSpamMode", read = "isManualSpamActive", write = "setManualSpam" },
    reserved = { { enabledKey = "DynamicParry", bindingKey = "DynamicParryKey" } },
  },
  minis = {
    {
      id = "parry",
      label = "PARRY",
      key = "AutoParry",
      visibleKey = "ParryBallVisible",
      xKey = "ParryBallX",
      yKey = "ParryBallY",
      textSize = 14,
      defaultX = 14,
      offsetY = -104,
    },
    {
      id = "clash",
      onText = "ON",
      offText = "OFF",
      key = "AutoSpam",
      visibleKey = "ClashBallVisible",
      xKey = "ClashBallX",
      yKey = "ClashBallY",
      onTextSize = 18,
      offTextSize = 16,
      pulse = true,
      defaultX = 14,
      offsetY = -32,
    },
    {
      id = "dark",
      onText = "ON",
      offText = "OFF",
      key = "AutoDark",
      visibleKey = "DarkBallVisible",
      xKey = "DarkBallX",
      yKey = "DarkBallY",
      ability = "dark",
      onColor = "darkOn",
      offColor = "darkOff",
      onTextSize = 18,
      offTextSize = 16,
      pulse = true,
      defaultX = 14,
      offsetY = 40,
    },
    {
      id = "dash",
      label = "DASH\n↑",
      action = "onUpDash",
      visibleKey = "UpDashBallVisible",
      xKey = "UpDashBallX",
      yKey = "UpDashBallY",
      ability = "dash",
      offColor = "upDash",
      textSize = 15,
      pulse = true,
      defaultX = 86,
      offsetY = 40,
    },
    {
      id = "manual",
      panel = true,
      title = "Spam",
      onText = "ON",
      offText = "OFF",
      widthKey = "MiniSpamWidth",
      heightKey = "MiniSpamHeight",
      action = "setManualSpam",
      read = "isManualSpamActive",
      modeKey = "ManualSpamMode",
      visibleKey = "MiniSpamVisible",
      xKey = "MiniX",
      yKey = "MiniY",
      scaleKey = "MiniSpamScale",
      invisibleKey = "MiniSpamInvisible",
    },
  },
  combatUI = true,
  abilityKeys = { AutoDark = "dark", DarkBallVisible = "dark", AutoFierce = "fierce", AutoClashUpDash = "dash", UpDashBallVisible = "dash" },
  pages = {
    {
      id = "main",
      title = "Main",
      columns = 2,
      sections = {
        {
          title = "Defesa",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "AutoParry", shortcutKey = "ParryKeybind" },
            {
              kind = "toggle",
              title = "Religar AP ao morrer",
              description = "Religa o Auto Parry ao morrer.",
              key = "ParryOnDeath",
              under = "AutoParry",
            },
            {
              kind = "toggle",
              title = "Mini Parry UI",
              description = "Mostra o botão de parry.",
              key = "ParryBallVisible",
              mobileOnly = true,
              sectionChild = true,
            },
            { kind = "toggle", title = "Dynamic Parry", key = "DynamicParry" },
            {
              kind = "segmented",
              title = "Activation Mode",
              key = "DynamicParryMode",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
              parentKey = "DynamicParry",
            },
            { kind = "toggle", title = "Dynamic Deactivation", key = "DynamicParryDeactivation", parentKey = "DynamicParry" },
            { kind = "keybind", title = "PC / Controller Button", key = "DynamicParryKey", desktopOnly = true, parentKey = "DynamicParry" },
          },
        },
        {
          title = "Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Spam", key = "AutoSpam", shortcutKey = "ClashKeybind" },
            {
              kind = "toggle",
              title = "Mini Clash UI",
              description = "Mostra o botão de spam.",
              key = "ClashBallVisible",
              mobileOnly = true,
              sectionChild = true,
            },
            { kind = "toggle", title = "Manual Spam", action = "manualSpam", shortcutKey = "SpamKeybind" },
            {
              kind = "segmented",
              title = "Spam activation",
              key = "ManualSpamMode",
              parentAction = "manualSpam",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            {
              kind = "slider",
              title = "Manual Spam Size",
              key = "MiniSpamScale",
              parentAction = "manualSpam",
              compact = true,
              mobileOnly = true,
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Manual Spam Width",
              key = "MiniSpamWidth",
              parentAction = "manualSpam",
              compact = true,
              mobileOnly = true,
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Manual Spam Height",
              key = "MiniSpamHeight",
              parentAction = "manualSpam",
              compact = true,
              mobileOnly = true,
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "toggle",
              title = "Travar posição",
              key = "MiniSpamScaleLocked",
              parentAction = "manualSpam",
              mobileOnly = true,
            },
            {
              kind = "toggle",
              title = "Mostrar GUI de spam no x1",
              description = "Mostra o painel de spam no x1. Não ativa o spam.",
              key = "ManualSpamUIOnDuel",
              parentAction = "manualSpam",
              mobileOnly = true,
            },
            {
              kind = "rate_selector",
              title = "Spam Rate",
              key = "SpamRateMode",
              sectionChild = true,
              options = {
                { value = "CPS", label = "CPS", valueKey = "CPS" },
                { value = "CPF", label = "CPF", valueKey = "CPF" },
                { value = "MS", label = "MS", valueKey = "MS" },
                { value = "Auto", label = "Auto", readOnly = true },
              },
            },
            {
              kind = "dropdown",
              title = "Click Method",
              key = "ClickMethod",
              sectionChild = true,
              options = {
                { value = "Deflect", label = "Standard" },
                { value = "Direct", label = "Direct remote" },
                { value = "Input", label = "Key input" },
              },
            },
          },
        },
      },
    },
    {
      id = "automatic",
      title = "Automatic",
      columns = 2,
      sections = {
        {
          title = "Habilidades automáticas",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Dark", key = "AutoDark", shortcutKey = "DarkKeybind" },
            {
              kind = "toggle",
              title = "Mini Dark UI",
              description = "Mostra o botão de Auto Dark.",
              key = "DarkBallVisible",
              mobileOnly = true,
              sectionChild = true,
            },
            { kind = "toggle", title = "Auto Fierce", key = "AutoFierce", shortcutKey = "FierceKeybind" },
            { kind = "toggle", title = "Auto Dash (clash)", key = "AutoClashUpDash", shortcutKey = "AutoDashKeybind" },
          },
        },
        {
          title = "Quick Controls",
          column = 2,
          components = {
            { kind = "keybind", title = "Up Dash", action = "upDash", key = "UpDashKeybind", shortcutKey = "UpDashKeybind", desktopOnly = true },
            {
              kind = "toggle",
              title = "Mini Up Dash",
              description = "Mostra o botão de Up Dash.",
              key = "UpDashBallVisible",
              mobileOnly = true,
              sectionChild = true,
            },
            {
              kind = "keybind",
              title = "Stop Functions",
              action = "panic",
              key = "Keybind",
              shortcutPriority = 0,
              shortcutKey = "Keybind",
              desktopOnly = true,
            },
          },
        },
      },
    },
    {
      id = "settings",
      title = "Settings",
      columns = 1,
      sections = {
        {
          title = "Indicators",
          column = 1,
          components = {
            { kind = "toggle", title = "Clash Distance", key = "ClashDistanceVisible", shortcutKey = "DistanceInfoKeybind" },
            { kind = "toggle", title = "Ball travel time", key = "ClashTravelTimeVisible", shortcutKey = "TravelInfoKeybind" },
            { kind = "toggle", title = "AutoSpam Gates", key = "ClashGateInfoVisible", shortcutKey = "GateInfoKeybind" },
            { kind = "toggle", title = "AP Max CPS", key = "APMaxCpsVisible" },
          },
        },
      },
    },
    {
      id = "utilities",
      title = "Utilities",
      columns = 1,
      sections = {
        {
          title = "Utilities",
          column = 1,
          components = {
            { kind = "toggle", title = "Sword", action = "spinSword", shortcutKey = "SwordKeybind" },
            { kind = "toggle", title = "Emote", action = "spinEmote", shortcutKey = "EmoteKeybind" },
            { kind = "toggle", title = "Explosion", action = "spinExplosion", shortcutKey = "ExplosionKeybind" },
            { kind = "toggle", title = "Remover som da espada", key = "PhantomRemoveSwordSounds" },
          },
        },
      },
    },
  },
}
local defaults = {
  PhantomRemoveSwordSounds = false,
  AutoParry = true,
  AutoParryWindowFactor = 0.4,
  AutoParryLabFactorApplied = true,
  AutoParryFactor08Applied = true,
  AutoParryFactor03Applied = true,
  ParryBallVisible = false,
  AutoSpam = true,
  AutoDark = false,
  AutoFierce = true,
  AutoClashUpDash = true,
  ClashBallVisible = false,
  ClashDistanceVisible = false,
  ClashTravelTimeVisible = false,
  ClashGateInfoVisible = false,
  APMaxCpsVisible = false,
  MiniSpamVisible = false,
  MiniSpamInvisible = false,
  MiniSpamScale = 1,
  MiniSpamWidth = 1,
  MiniSpamHeight = 1,
  DarkBallVisible = false,
  UpDashBallVisible = false,
  CPS = 200,
  CPF = 10,
  MS = 10,
  SpamRateMode = "CPF",
  DynamicParry = false,
  DynamicParryMode = "Toggle",
  DynamicParryKey = Enum.KeyCode.F,
  DynamicParryDeactivation = true,
  ManualSpamMode = "Toggle",
  ClickMethod = "Deflect",
  Keybind = Enum.KeyCode.F9,
  SpamKeybind = Enum.KeyCode.F,
  ManualSpamUIOnDuel = false,
  ParryOnDeath = false,
  ManualSpamEnabled = false,
  ParryKeybind = Enum.KeyCode.P,
  ClashKeybind = Enum.KeyCode.C,
  DarkKeybind = Enum.KeyCode.D,
  UpDashKeybind = Enum.KeyCode.U,
}
-- Same normalization the old game_ui ran at load: shortcut defaults and
-- mini scale/square keys + inserted mini size/shape components.
for _, page in ipairs(definition.pages) do
  for _, section in ipairs(page.sections) do
    for _, component in ipairs(section.components or {}) do
      local key = component.shortcutKey
      if key and defaults[key] == nil then
        defaults[key] = Enum.KeyCode.Unknown
      end
      if component.key and component.default == nil and defaults[component.key] ~= nil then
        component.default = defaults[component.key]
      end
      if component.action == "manualSpam" or component.action == "upDash" then
        component.silentShortcut = true
      end
    end
  end
end
for _, mini in ipairs(definition.minis) do
  mini.mobileOnly = true
  mini.scaleKey = mini.scaleKey or (mini.id .. "MiniScale")
  mini.squareKey = mini.id .. "MiniSquare"
  if defaults[mini.scaleKey] == nil then
    defaults[mini.scaleKey] = 1
  end
  defaults[mini.squareKey] = true
end
for _, mini in ipairs(definition.minis) do
  if not mini.panel then
    for _, page in ipairs(definition.pages) do
      for _, section in ipairs(page.sections) do
        for index, component in ipairs(section.components) do
          if component.key == mini.visibleKey then
            table.insert(section.components, index + 1, {
              kind = "slider",
              title = "Tamanho da Mini UI",
              key = mini.scaleKey,
              parentKey = mini.visibleKey,
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
              mobileOnly = true,
            })
            table.insert(section.components, index + 2, {
              kind = "toggle",
              title = "Formato quadrado",
              key = mini.squareKey,
              parentKey = mini.visibleKey,
              mobileOnly = true,
            })
            break
          end
        end
      end
    end
  end
end

local translations = {
  ["en-US"] = {
    ["Ações de movimento"] = "Movement actions",
    ["Combate"] = "Combat",
    ["Defesa"] = "Defense",
    ["Configurações do spam"] = "Spam settings",
    ["Habilidades automáticas"] = "Automatic abilities",
    ["Controle rápido"] = "Quick controls",
    ["Desativação automática"] = "Automatic deactivation",
    ["Espadas"] = "Swords",
    ["Explosões"] = "Explosions",
    ["Formato quadrado"] = "Square shape",
    ["Habilidades"] = "Abilities",
    ["Informações"] = "Information",
    ["Mini UI do Auto Dark"] = "Auto Dark Mini UI",
    ["Mini UI do Auto Jump"] = "Auto Jump Mini UI",
    ["Mini UI do Auto Spam"] = "Auto Spam Mini UI",
    ["Mini UI do Parry"] = "Parry Mini UI",
    ["Mini UI do Up Dash"] = "Up Dash Mini UI",
    ["Modo de ativação"] = "Activation mode",
    ["Mostra o botão de Auto Dark."] = "Show the Auto Dark button.",
    ["Mostra o botão de Auto Jump."] = "Show the Auto Jump button.",
    ["Mostra o botão de Up Dash."] = "Show the Up Dash button.",
    ["Mostra o botão de parry."] = "Show the parry button.",
    ["Mostra o botão de spam."] = "Show the spam button.",
    ["Mostra o painel de spam no x1. Não ativa o spam."] = "Show the spam panel in duels. Does not start spam.",
    ["Mostrar GUI de spam no x1"] = "Show spam panel in duels",
    ["Parar funções"] = "Stop functions",
    ["Religa o Auto Parry ao morrer."] = "Re-enable Auto Parry on death.",
    ["Religar AP ao morrer"] = "Re-enable AP on death",
    ["Remover som da espada"] = "Remove sword sound",
    ["Áudio"] = "Audio",
    ["Roletas"] = "Crates",
    ["Roletas automáticas"] = "Auto crates",
    ["Spam e clash"] = "Spam and clash",
    ["Tamanho da Mini UI"] = "Mini UI size",
    ["Tecla / botão do controle"] = "Keyboard / controller button",
  },
}
translations["pt-BR"] = {
  ["Activation Mode"] = "Modo de ativação",
  ["Automatic"] = "Habilidades",
  ["Clash Indicators"] = "Spam e clash",
  ["Dynamic Deactivation"] = "Desativação automática",
  ["Emote"] = "Emotes",
  ["Explosion"] = "Explosões",
  ["Main"] = "Combate",
  ["Mini Auto Jump"] = "Mini UI do Auto Jump",
  ["Mini Clash UI"] = "Mini UI do Auto Spam",
  ["Mini Dark UI"] = "Mini UI do Auto Dark",
  ["Mini Parry UI"] = "Mini UI do Parry",
  ["Mini Up Dash"] = "Mini UI do Up Dash",
  ["PC / Controller Button"] = "Tecla / botão do controle",
  ["Quick Controls"] = "Ações de movimento",
  ["Indicators"] = "Indicadores",
  ["Settings"] = "Informações",
  ["Shortcuts"] = "Controle rápido",
  ["Spam"] = "Configurações do spam",
  ["Stop Functions"] = "Parar funções",
  ["Sword"] = "Espadas",
  ["Utilities"] = "Roletas automáticas",
}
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

local declaration
declaration = {
  title = "Phantom Ball",
  author = "deltapolinha_2915",
  developers = { "deltapolinha_2915" },
  notification = "Phantom Ball carregado.",
  version = "3.7.0",
  places = { 12979690461 },
  universes = { 4538598064 },
  defaults = defaults,
  keys = {
    ParryBallX = "position",
    ParryBallY = "position",
    ClashBallX = "position",
    ClashBallY = "position",
    DarkBallX = "position",
    DarkBallY = "position",
    UpDashBallX = "position",
    UpDashBallY = "position",
    MiniX = "position",
    MiniY = "position",
  },
  pages = definition.pages,
  minis = definition.minis,
  input = definition.input,
  combatUI = definition.combatUI,
  abilityKeys = definition.abilityKeys,
  translations = translations,
  controls = {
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
  },
  actions = {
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
  },
  createActions = function(context)
    return inventoryActions.create(nil, context)
  end,
  observeState = inputState.observeSpam,
  getGameContext = gameInfo.getGameContext,
  areAbilitiesEnabled = gameInfo.areAbilitiesEnabled,
  getAbilityAvailability = gameInfo.getAbilityAvailability,
  observeAbilityMode = gameInfo.observeAbilityMode,
  hasClashPrediction = autoSpam.hasClashPrediction,
  resetState = spam.resetState,
  getJumpButton = function()
    local player = apiRef and apiRef.player
    local gui = player and player:FindFirstChildOfClass("PlayerGui")
    for _, name in ipairs({ "Interface", "MobileUI", "Buttons", "Jump", "Button" }) do
      gui = gui and gui:FindFirstChild(name)
    end
    return gui
  end,
  miniVisibility = {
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
  },
  updateBlocked = function()
    local match = gameInfo.getGameContext()
    if not match.inMatch or not match.alive then
      return false
    end
    local inClash = matchState.isNativeClash()
    local clash = gameInfo.getClashContext()
    local spamContext = autoSpam.getActivationContext()
    return inClash or (clash and type(clash.age) == "number" and clash.age >= 0 and clash.age <= 0.8) or (spamContext and spamContext.active == true)
  end,
  migrateConfig = function(data)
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
  end,
  onLoad = function(api)
    apiRef = api
    local Runtime = api.import("universal/runtime")
    for _, name in ipairs(SETUP_ORDER) do
      local module = sibling(name)
      if module.setup then
        module.setup(api)
      end
    end
    -- Parry on death (old game_runtime bind).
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
    -- BallSync dispatch (old game_runtime bind): combat_loop is the only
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
  end,
  onUnload = function()
    for index = #SETUP_ORDER, 1, -1 do
      local module = sibling(SETUP_ORDER[index])
      if module.teardown then
        pcall(module.teardown)
      end
    end
    apiRef = nil
  end,
}

return declaration
