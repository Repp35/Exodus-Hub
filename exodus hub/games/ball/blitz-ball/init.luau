-- [[ Blitz Ball ]]
--!optimize 2
-- Declarative game definition + wiring. Combat logic lives in the sibling
-- modules; this init declares pages/minis/input/defaults and connects the
-- combat, audio and respawn modules, as game_ui + game_runtime did.

local apiRef
local combat = import("games/ball/blitz-ball/combat")
local audio = import("games/ball/blitz-ball/audio")
local respawn = import("games/ball/blitz-ball/respawn")
local telemetry = import("games/ball/blitz-ball/telemetry")

local definition = {
  input = {
    primary = {
      visibleKey = "BlitzMiniSpamVisible",
      bindingKey = "BlitzSpamKeybind",
      modeKey = "BlitzManualMode",
      read = "isManualSpamActive",
      write = "setManualSpam",
    },
    reserved = { { enabledKey = "BlitzDynamicParry", bindingKey = "BlitzDynamicKey" } },
  },
  minis = {
    {
      id = "blitzParry",
      mobileOnly = true,
      label = "PARRY",
      key = "BlitzAutoParry",
      visibleKey = "BlitzParryMiniVisible",
      xKey = "BlitzParryMiniX",
      yKey = "BlitzParryMiniY",
      scaleKey = "BlitzParryMiniScale",
      squareKey = "BlitzParryMiniSquare",
      defaultX = 14,
      offsetY = -104,
    },
    {
      id = "blitzClash",
      mobileOnly = true,
      onText = "ON",
      offText = "OFF",
      key = "BlitzAutoSpam",
      visibleKey = "BlitzClashMiniVisible",
      xKey = "BlitzClashMiniX",
      yKey = "BlitzClashMiniY",
      scaleKey = "BlitzClashMiniScale",
      squareKey = "BlitzClashMiniSquare",
      pulse = true,
      defaultX = 14,
      offsetY = -32,
    },
    {
      id = "blitzManual",
      mobileOnly = true,
      panel = true,
      title = "Spam",
      onText = "ON",
      offText = "OFF",
      action = "setManualSpam",
      read = "isManualSpamActive",
      modeKey = "BlitzManualMode",
      visibleKey = "BlitzMiniSpamVisible",
      xKey = "BlitzMiniX",
      yKey = "BlitzMiniY",
      scaleKey = "BlitzMiniSpamScale",
      squareKey = "BlitzMiniSpamSquare",
      widthKey = "BlitzMiniSpamWidth",
      heightKey = "BlitzMiniSpamHeight",
    },
  },
  pages = {
    {
      id = "blitz-combat",
      title = "Main",
      columns = 2,
      sections = {
        {
          title = "Defesa",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "BlitzAutoParry", shortcutKey = "BlitzAutoParryKeybind" },
            { kind = "toggle", title = "Mini Parry UI", key = "BlitzParryMiniVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "slider",
              title = "Tamanho da Mini UI",
              key = "BlitzParryMiniScale",
              mobileOnly = true,
              parentKey = "BlitzParryMiniVisible",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            { kind = "toggle", title = "Formato quadrado", key = "BlitzParryMiniSquare", mobileOnly = true, parentKey = "BlitzParryMiniVisible" },
            { kind = "toggle", title = "Religar AP ao morrer", key = "BlitzParryOnDeath", sectionChild = true },
            { kind = "toggle", title = "Dynamic Parry", key = "BlitzDynamicParry" },
            {
              kind = "segmented",
              title = "Activation Mode",
              key = "BlitzDynamicMode",
              parentKey = "BlitzDynamicParry",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            { kind = "toggle", title = "Dynamic Deactivation", key = "BlitzDynamicDeactivation", parentKey = "BlitzDynamicParry" },
            { kind = "keybind", title = "PC / Controller Button", key = "BlitzDynamicKey", desktopOnly = true, parentKey = "BlitzDynamicParry" },
          },
        },
        {
          title = "Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Spam", key = "BlitzAutoSpam", shortcutKey = "BlitzAutoSpamKeybind" },
            { kind = "toggle", title = "Mini Clash UI", key = "BlitzClashMiniVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "slider",
              title = "Tamanho da Mini UI",
              key = "BlitzClashMiniScale",
              mobileOnly = true,
              parentKey = "BlitzClashMiniVisible",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            { kind = "toggle", title = "Formato quadrado", key = "BlitzClashMiniSquare", mobileOnly = true, parentKey = "BlitzClashMiniVisible" },
            { kind = "toggle", title = "Manual Spam", action = "manualSpam", shortcutKey = "BlitzSpamKeybind" },
            {
              kind = "segmented",
              title = "Spam activation",
              key = "BlitzManualMode",
              parentAction = "manualSpam",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            {
              kind = "slider",
              title = "Manual Spam Size",
              key = "BlitzMiniSpamScale",
              mobileOnly = true,
              parentAction = "manualSpam",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Manual Spam Width",
              key = "BlitzMiniSpamWidth",
              mobileOnly = true,
              parentAction = "manualSpam",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Manual Spam Height",
              key = "BlitzMiniSpamHeight",
              mobileOnly = true,
              parentAction = "manualSpam",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "toggle",
              title = "Mostrar GUI de spam no x1",
              description = "Mostra o painel de spam no x1. Não ativa o spam.",
              key = "BlitzManualUIOnDuel",
              mobileOnly = true,
              parentAction = "manualSpam",
            },
            {
              kind = "rate_selector",
              title = "Spam Rate",
              key = "BlitzSpamRateMode",
              sectionChild = true,
              options = {
                { value = "CPS", label = "CPS", valueKey = "BlitzCPS" },
                { value = "CPF", label = "CPF", valueKey = "BlitzCPF" },
                { value = "MS", label = "MS", valueKey = "BlitzMS" },
                { value = "Auto", label = "Auto", readOnly = true },
              },
            },
          },
        },
      },
    },
    {
      id = "blitz-info",
      title = "Settings",
      columns = 1,
      sections = {
        {
          title = "Indicadores e áudio",
          components = {
            { kind = "toggle", title = "AP Max CPS", key = "BlitzAPInfoVisible" },
            { kind = "toggle", title = "Spam CPS", key = "BlitzSpamInfoVisible" },
            { kind = "toggle", title = "Ball and clash", key = "BlitzBallInfoVisible" },
            { kind = "toggle", title = "Clash Distance", key = "BlitzClashDistanceVisible", shortcutKey = "BlitzDistanceKeybind" },
            { kind = "toggle", title = "Ball travel time", key = "BlitzTravelVisible", shortcutKey = "BlitzTravelKeybind" },
            { kind = "toggle", title = "AutoSpam Gates", key = "BlitzGateVisible", shortcutKey = "BlitzGateKeybind" },
            { kind = "toggle", title = "Remover som da espada", key = "BlitzMuteSword" },
          },
        },
      },
    },
  },
}
local defaults = {
  BlitzAutoParryKeybind = Enum.KeyCode.F6,
  BlitzAutoSpamKeybind = Enum.KeyCode.F7,
  BlitzSpamKeybind = Enum.KeyCode.F8,
  BlitzDistanceKeybind = Enum.KeyCode.Unknown,
  BlitzTravelKeybind = Enum.KeyCode.Unknown,
  BlitzGateKeybind = Enum.KeyCode.Unknown,
  BlitzParryOnDeath = false,
  BlitzManualUIOnDuel = false,
  BlitzMuteSword = false,
  BlitzClashDistanceVisible = false,
  BlitzTravelVisible = false,
  BlitzGateVisible = false,
  BlitzDynamicParry = false,
  BlitzDynamicMode = "Toggle",
  BlitzDynamicDeactivation = true,
  BlitzDynamicKey = Enum.KeyCode.F,
  BlitzManualMode = "Toggle",
  BlitzSpamRateMode = "Auto",
  BlitzCPS = 40,
  BlitzCPF = 1,
  BlitzMS = 25,
  BlitzAPInfoVisible = false,
  BlitzSpamInfoVisible = false,
  BlitzBallInfoVisible = false,
  BlitzParryMiniVisible = false,
  BlitzParryMiniScale = 1,
  BlitzParryMiniSquare = true,
  BlitzClashMiniVisible = false,
  BlitzClashMiniScale = 1,
  BlitzClashMiniSquare = true,
  BlitzMiniSpamVisible = false,
  BlitzMiniSpamScale = 1,
  BlitzMiniSpamWidth = 1,
  BlitzMiniSpamHeight = 1,
  BlitzMiniSpamSquare = true,
}
defaults.BlitzAutoParry = true
defaults.BlitzAutoSpam = true
defaults.BlitzSpam = false
for _, page in ipairs(definition.pages) do
  for _, section in ipairs(page.sections) do
    for _, component in ipairs(section.components) do
      if component.key and component.default == nil and defaults[component.key] ~= nil then
        component.default = defaults[component.key]
      end
      if component.action == "manualSpam" then
        component.silentShortcut = true
      end
    end
  end
end

-- Fingerprint from the old hub.json: every probe must exist.
local function fingerprint()
  local ok, found = pcall(function()
    local replicated = game:GetService("ReplicatedStorage")
    local rally = replicated:FindFirstChild("RallyLab")
    if not rally then
      return false
    end
    local preferences = replicated:FindFirstChild("BlitzPreferences")
    if not (preferences and preferences:IsA("ModuleScript")) then
      return false
    end
    for _, name in ipairs({ "Tuning", "Flight", "RallyRules", "AbilityFlight" }) do
      local child = rally:FindFirstChild(name)
      if not (child and child:IsA("ModuleScript")) then
        return false
      end
    end
    return rally:FindFirstChild("Motion") ~= nil and rally:FindFirstChild("Control") ~= nil
  end)
  return ok and found == true
end

return {
  title = "Blitz Ball",
  places = { 110749104221136 },
  fingerprint = fingerprint,
  defaults = defaults,
  keys = {
    BlitzParryMiniX = "position",
    BlitzParryMiniY = "position",
    BlitzClashMiniX = "position",
    BlitzClashMiniY = "position",
    BlitzMiniX = "position",
    BlitzMiniY = "position",
  },
  pages = definition.pages,
  minis = definition.minis,
  input = definition.input,
  translations = {
    ["en-US"] = {
      ["Formato quadrado"] = "Square shape",
      ["Mostra o painel de spam no x1. Não ativa o spam."] = "Show the spam panel in duels. Does not start spam.",
      ["Mostrar GUI de spam no x1"] = "Show spam panel in duels",
      ["Religar AP ao morrer"] = "Re-enable AP on death",
      ["Remover som da espada"] = "Remove sword sound",
      ["Tamanho da Mini UI"] = "Mini UI size",
      ["Áudio"] = "Audio",
      ["Defesa"] = "Defense",
      ["Indicadores e áudio"] = "Indicators and audio",
    },
    ["pt-BR"] = {
      ["AP CPS and maximum"] = "CPS do AP e máximo",
      ["Activation Mode"] = "Modo de ativação",
      ["Ball and clash"] = "Bola e clash",
      ["Dynamic Deactivation"] = "Desativação automática",
      ["Main"] = "Combate",
      ["Mini Clash UI"] = "Mini UI do Auto Spam",
      ["Mini Parry UI"] = "Mini UI do Parry",
      ["PC / Controller Button"] = "Tecla / botão do controle",
      ["Settings"] = "Informações",
      ["Spam"] = "Configurações do spam",
    },
  },
  readouts = telemetry.create(combat),
  controls = {
    setManualSpam = combat.setManualSpam,
    isManualSpamActive = combat.isManualSpamActive,
  },
  actions = {
    manualSpam = {
      -- Same logic as the old createActions: desktop toggles the primary
      -- input (Hold mode ignores the toggle), mobile shows/hides it.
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
          return combat.isManualSpamActive()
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
  },
  miniVisibility = {
    BlitzMiniSpamVisible = function()
      return apiRef ~= nil and apiRef.config.get("BlitzManualUIOnDuel") == true and combat.getStatus().duel == true
    end,
  },
  -- Whole round while alive in it; getStatus freshness-gates the signal
  -- on the last snapshot, so a stopped loop/snapshot stream unblocks.
  updateBlocked = function()
    return combat.getStatus().inMatch == true
  end,
  onLoad = function(api)
    apiRef = api
    combat.setup(api)
    audio.setup(api)
    respawn.setup(api)
  end,
  onUnload = function()
    combat.teardown()
    audio.teardown()
    respawn.teardown()
    apiRef = nil
  end,
}
