--!optimize 2
local GameUI = {}
local function createActions(context)
  local utils, controls = context.utils, context.controls
  return {
    callbacks = {
      manualSpam = function(enabled)
        if context.desktop then
          if utils.getConfigValue("BlitzManualMode") == "Hold" then
            return false
          end
          context.setPrimaryActive(enabled)
        else
          context.showPrimary(enabled)
        end
        return true
      end,
    },
    states = {
      manualSpam = function()
        if context.desktop then
          return controls.isManualSpamActive()
        end
        return utils.getConfigValue("BlitzMiniSpamVisible") == true
      end,
    },
    resolve = function(definition)
      if definition.action == "manualSpam" and not context.desktop then
        definition.key = "BlitzMiniSpamVisible"
      end
      if definition.action == "manualSpam" then
        definition.silentShortcut = true
      end
    end,
  }
end

GameUI.definition = {
  createActions = createActions,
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
  miniBalls = {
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
          title = "Auto Parry",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "BlitzAutoParry", shortcutKey = "BlitzAutoParryKeybind" },
            { kind = "toggle", title = "Religar AP ao morrer", key = "BlitzParryOnDeath", parentKey = "BlitzAutoParry" },
            { kind = "toggle", title = "Mini Parry UI", key = "BlitzParryMiniVisible", mobileOnly = true, parentKey = "BlitzAutoParry" },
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
          },
        },
        {
          title = "Dynamic Parry",
          column = 1,
          components = {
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
            {
              kind = "rate_selector",
              title = "Spam Rate",
              key = "BlitzSpamRateMode",
              options = {
                { value = "CPS", label = "CPS", valueKey = "BlitzCPS" },
                { value = "CPF", label = "CPF", valueKey = "BlitzCPF" },
                { value = "MS", label = "MS", valueKey = "BlitzMS" },
                { value = "Auto", label = "Auto", readOnly = true },
              },
            },
            {
              kind = "dropdown",
              title = "Click Method",
              key = "BlitzClickMethod",
              options = {
                { value = "Standard", label = "Standard" },
                { value = "Key", label = "Key input" },
                { value = "Mouse", label = "Mouse click" },
              },
            },
          },
        },
        {
          title = "Auto Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Spam", key = "BlitzAutoSpam", shortcutKey = "BlitzAutoSpamKeybind" },
            { kind = "toggle", title = "Mini Clash UI", key = "BlitzClashMiniVisible", mobileOnly = true, parentKey = "BlitzAutoSpam" },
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
          },
        },
        {
          title = "Manual Spam",
          column = 2,
          components = {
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
          },
        },
      },
    },
    {
      id = "blitz-utilities",
      title = "Áudio",
      columns = 1,
      sections = {
        { title = "Áudio", components = { { kind = "toggle", title = "Remover som da espada", key = "BlitzMuteSword" } } },
      },
    },
    {
      id = "blitz-info",
      title = "Settings",
      columns = 1,
      sections = {
        {
          title = "Clash Indicators",
          components = {
            { kind = "toggle", title = "AP CPS and maximum", key = "BlitzAPInfoVisible" },
            { kind = "toggle", title = "Spam CPS", key = "BlitzSpamInfoVisible" },
            { kind = "toggle", title = "Ball and clash", key = "BlitzBallInfoVisible" },
            { kind = "toggle", title = "Clash Distance", key = "BlitzClashDistanceVisible", shortcutKey = "BlitzDistanceKeybind" },
            { kind = "toggle", title = "Ball travel time", key = "BlitzTravelVisible", shortcutKey = "BlitzTravelKeybind" },
            { kind = "toggle", title = "AutoSpam Gates", key = "BlitzGateVisible", shortcutKey = "BlitzGateKeybind" },
          },
        },
      },
    },
  },
}

GameUI.__config = {
  schema = {
    BlitzAutoParryKeybind = "keyCode",
    BlitzAutoSpamKeybind = "keyCode",
    BlitzSpamKeybind = "keyCode",
    BlitzDistanceKeybind = "keyCode",
    BlitzTravelKeybind = "keyCode",
    BlitzGateKeybind = "keyCode",
    BlitzParryOnDeath = "boolean",
    BlitzManualUIOnDuel = "boolean",
    BlitzMuteSword = "boolean",
    BlitzClashDistanceVisible = "boolean",
    BlitzTravelVisible = "boolean",
    BlitzGateVisible = "boolean",
    BlitzDynamicParry = "boolean",
    BlitzDynamicMode = "text",
    BlitzDynamicDeactivation = "boolean",
    BlitzDynamicKey = "keyCode",
    BlitzManualMode = "text",
    BlitzSpamRateMode = "text",
    BlitzCPS = "rate",
    BlitzCPF = "rate",
    BlitzMS = "rate",
    BlitzClickMethod = "text",
    BlitzAPInfoVisible = "boolean",
    BlitzSpamInfoVisible = "boolean",
    BlitzBallInfoVisible = "boolean",
    BlitzParryMiniVisible = "boolean",
    BlitzParryMiniX = "position",
    BlitzParryMiniY = "position",
    BlitzParryMiniScale = "miniScale",
    BlitzParryMiniSquare = "boolean",
    BlitzClashMiniVisible = "boolean",
    BlitzClashMiniX = "position",
    BlitzClashMiniY = "position",
    BlitzClashMiniScale = "miniScale",
    BlitzClashMiniSquare = "boolean",
    BlitzMiniSpamVisible = "boolean",
    BlitzMiniX = "position",
    BlitzMiniY = "position",
    BlitzMiniSpamScale = "miniScale",
    BlitzMiniSpamWidth = "miniScale",
    BlitzMiniSpamHeight = "miniScale",
    BlitzMiniSpamSquare = "boolean",
  },
  defaults = {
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
    BlitzClickMethod = "Standard",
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
  },
  constraints = {
    BlitzDynamicMode = { choices = { "Toggle", "Hold" } },
    BlitzManualMode = { choices = { "Toggle", "Hold" } },
    BlitzSpamRateMode = { choices = { "Auto", "CPS", "CPF", "MS" } },
    BlitzClickMethod = { choices = { "Standard", "Key", "Mouse" } },
    BlitzCPS = { max = 1000 },
    BlitzCPF = { max = 100 },
    BlitzMS = { max = 10000 },
  },
}
function GameUI.setup() return true end
GameUI.translations = {
  ["en-US"] = {
    ["Formato quadrado"] = "Square shape",
    ["Mostra o painel de spam no x1. Não ativa o spam."] = "Show the spam panel in duels. Does not start spam.",
    ["Mostrar GUI de spam no x1"] = "Show spam panel in duels",
    ["Religar AP ao morrer"] = "Re-enable AP on death",
    ["Remover som da espada"] = "Remove sword sound",
    ["Tamanho da Mini UI"] = "Mini UI size",
    ["Áudio"] = "Audio",
  },
  ["pt-BR"] = {
    ["AP CPS and maximum"] = "CPS do AP e máximo",
    ["Activation Mode"] = "Modo de ativação",
    ["Ball and clash"] = "Bola e clash",
    ["Clash Indicators"] = "Spam e clash",
    ["Dynamic Deactivation"] = "Desativação automática",
    ["Main"] = "Combate",
    ["Mini Clash UI"] = "Mini UI do Auto Spam",
    ["Mini Parry UI"] = "Mini UI do Parry",
    ["Mouse click"] = "Clique do mouse",
    ["PC / Controller Button"] = "Tecla / botão do controle",
    ["Settings"] = "Informações",
    ["Spam"] = "Configurações do spam",
  },
}
GameUI.__contract = { provides = { "setup" }, data = { "definition", "translations" }, requires = {} }
return GameUI
