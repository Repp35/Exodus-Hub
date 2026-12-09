-- [[ gameui ]]
--!optimize 2

-- code
local GameUI = {}
local function createActions(context)
  local utils, controls, hub = context.utils, context.controls, context.hub
  local holdSettingsOpen = false
  return {
    callbacks = {
      panic = function()
        context.setPrimaryActive(false)
        if controls.onPanic then
          controls.onPanic()
        end
      end,
      upDash = function()
        local ok, reason = hub.getAbilityAvailability("dash")
        if ok then
          controls.onUpDash()
        else
          context.notify(reason)
        end
      end,
      manualSpam = function(enabled)
        if context.desktop then
          if utils.getConfigValue("ManualSpamMode") == "Hold" then
            holdSettingsOpen = enabled == true
          else
            context.setPrimaryActive(enabled)
          end
        else
          context.showPrimary(enabled)
        end
        return true
      end,
    },
    states = {
      manualSpam = function()
        if context.desktop then
          if utils.getConfigValue("ManualSpamMode") == "Hold" then
            return holdSettingsOpen
          end
          return controls.isManualSpamActive()
        end
        return utils.getConfigValue("MiniSpamVisible") == true
      end,
    },
    resolve = function(definition)
      if definition.action == "manualSpam" and not context.desktop then
        definition.key = "MiniSpamVisible"
      end
      if definition.action == "manualSpam" or definition.action == "upDash" then
        definition.silentShortcut = true
      end
    end,
  }
end

GameUI.definition = {
  createActions = createActions,
  input = {
    primary = { visibleKey = "MiniSpamVisible", bindingKey = "SpamKeybind", modeKey = "ManualSpamMode", read = "isManualSpamActive", write = "setManualSpam" },
    reserved = { { enabledKey = "DynamicParry", bindingKey = "DynamicParryKey" } },
  },
  miniBalls = {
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
      id = "jump",
      label = "JUMP",
      option = "AutoJump",
      visibleKey = "JumpBallVisible",
      xKey = "JumpBallX",
      yKey = "JumpBallY",
      onColor = "jumpOn",
      offColor = "jumpOff",
      textSize = 15,
      defaultX = 86,
      offsetY = -32,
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
  pageOrder = { "main", "automatic", "settings", "utilities", "audio" },
  pages = {
    {
      id = "main",
      title = "Main",
      columns = 2,
      sections = {
        {
          title = "Auto Parry",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "AutoParry", shortcutKey = "ParryKeybind" },
            {
              kind = "toggle",
              title = "Religar AP ao morrer",
              description = "Religa o Auto Parry ao morrer.",
              key = "ParryOnDeath",
              parentKey = "AutoParry",
            },
            {
              kind = "toggle",
              title = "Mini Parry UI",
              description = "Mostra o botão de parry.",
              key = "ParryBallVisible",
              mobileOnly = true,
              parentKey = "AutoParry",
            },
          },
        },
        {
          title = "Dynamic Parry",
          column = 1,
          components = {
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
          title = "Shortcuts",
          column = 1,
          desktopOnly = true,
          components = {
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
        {
          title = "Spam",
          column = 2,
          components = {
            {
              kind = "rate_selector",
              title = "Spam Rate",
              key = "SpamRateMode",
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
              options = {
                { value = "Deflect", label = "Standard" },
                { value = "Direct", label = "Direct remote" },
                { value = "Input", label = "Key input" },
              },
            },
          },
        },
        {
          title = "Auto Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Spam", key = "AutoSpam", shortcutKey = "ClashKeybind" },
            {
              kind = "toggle",
              title = "Mini Clash UI",
              description = "Mostra o botão de spam.",
              key = "ClashBallVisible",
              mobileOnly = true,
              parentKey = "AutoSpam",
            },
          },
        },
        {
          title = "Manual Spam",
          column = 2,
          components = {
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
            { kind = "toggle", title = "Auto Fierce", key = "AutoFierce", shortcutKey = "FierceKeybind" },
            { kind = "toggle", title = "Auto Dash (clash)", key = "AutoClashUpDash", shortcutKey = "AutoDashKeybind" },
            {
              kind = "toggle",
              title = "Mini Dark UI",
              description = "Mostra o botão de Auto Dark.",
              key = "DarkBallVisible",
              mobileOnly = true,
              parentKey = "AutoDark",
            },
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
            },
            {
              kind = "toggle",
              title = "Mini Auto Jump",
              description = "Mostra o botão de Auto Jump.",
              key = "JumpBallVisible",
              mobileOnly = true,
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
          title = "Clash Indicators",
          column = 1,
          components = {
            { kind = "toggle", title = "Clash Distance", key = "ClashDistanceVisible", shortcutKey = "DistanceInfoKeybind" },
            { kind = "toggle", title = "Ball travel time", key = "ClashTravelTimeVisible", shortcutKey = "TravelInfoKeybind" },
            { kind = "toggle", title = "AutoSpam Gates", key = "ClashGateInfoVisible", shortcutKey = "GateInfoKeybind" },
          },
        },
        { title = "Parry", column = 1, components = {
          { kind = "toggle", title = "AP Max CPS", key = "APMaxCpsVisible" },
        } },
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
          },
        },
      },
    },
    {
      id = "audio",
      title = "Áudio",
      columns = 1,
      sections = {
        {
          title = "Áudio",
          column = 1,
          components = {
            { kind = "toggle", title = "Remover som da espada", key = "PhantomRemoveSwordSounds" },
          },
        },
      },
    },
  },
}
GameUI.__config = {
  constraints = {
    SpamRateMode = { choices = { "CPS", "CPF", "MS", "Auto" } },
    ClickMethod = { choices = { "Deflect", "Direct", "Input" } },
    DynamicParryMode = { choices = { "Toggle", "Hold" } },
    ManualSpamMode = { choices = { "Toggle", "Hold" } },
  },
  legacy = {
    "DynamicMiniScale",
    "DynamicMiniSquare",
    "DynamicMiniScaleLocked",
    "AutoClash",
    "AutoClashActivationMs",
    "AutoClashDeactivationMs",
    "ClashMaxDistance",
    "AutoSpamClashPrediction",
    "AutoSpamPredictionMargin",
    "ClashGrace",
    "ClashMaxAge",
  },
  schema = {
    PhantomRemoveSwordSounds = "boolean",
    AutoParry = "boolean",
    AutoParryWindowFactor = "rate",
    AutoParryLabFactorApplied = "boolean",
    AutoParryFactor08Applied = "boolean",
    AutoParryFactor03Applied = "boolean",
    ParryBallVisible = "boolean",
    ParryBallX = "position",
    ParryBallY = "position",
    AutoSpam = "boolean",
    AutoDark = "boolean",
    AutoFierce = "boolean",
    AutoClashUpDash = "boolean",
    ClashBallVisible = "boolean",
    ClashDistanceVisible = "boolean",
    ClashTravelTimeVisible = "boolean",
    ClashGateInfoVisible = "boolean",
    APMaxCpsVisible = "boolean",
    MiniSpamVisible = "boolean",
    MiniSpamInvisible = "boolean",
    MiniSpamScale = "miniScale",
    MiniSpamWidth = "miniScale",
    MiniSpamHeight = "miniScale",
    DarkBallVisible = "boolean",
    JumpBallVisible = "boolean",
    UpDashBallVisible = "boolean",
    CPS = "rate",
    CPF = "rate",
    MS = "rate",
    SpamRateMode = "text",
    DynamicParry = "boolean",
    DynamicParryMode = "text",
    DynamicParryKey = "keyCode",
    DynamicParryDeactivation = "boolean",
    ManualSpamMode = "text",
    ClickMethod = "text",
    Keybind = "keyCode",
    SpamKeybind = "keyCode",
    ManualSpamUIOnDuel = "boolean",
    ParryOnDeath = "boolean",
    ManualSpamEnabled = "boolean",
    ParryKeybind = "keyCode",
    ClashKeybind = "keyCode",
    DarkKeybind = "keyCode",
    UpDashKeybind = "keyCode",
    ClashBallX = "position",
    ClashBallY = "position",
    DarkBallX = "position",
    DarkBallY = "position",
    JumpBallX = "position",
    JumpBallY = "position",
    UpDashBallX = "position",
    UpDashBallY = "position",
    MiniX = "position",
    MiniY = "position",
  },
  defaults = {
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
    JumpBallVisible = false,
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
  },
}
for _, page in ipairs(GameUI.definition.pages) do
  for _, section in ipairs(page.sections) do
    for _, component in ipairs(section.components or {}) do
      local key = component.shortcutKey
      if key then
        GameUI.__config.schema[key] = "keyCode"
        if GameUI.__config.defaults[key] == nil then
          GameUI.__config.defaults[key] = Enum.KeyCode.Unknown
        end
      end
    end
  end
end
for _, mini in ipairs(GameUI.definition.miniBalls) do
  mini.mobileOnly = true
  mini.scaleKey = mini.scaleKey or (mini.id .. "MiniScale")
  mini.squareKey = mini.id .. "MiniSquare"
  GameUI.__config.schema[mini.scaleKey] = "miniScale"
  GameUI.__config.schema[mini.squareKey] = "boolean"
  GameUI.__config.defaults[mini.scaleKey] = GameUI.__config.defaults[mini.scaleKey] or 1
  GameUI.__config.defaults[mini.squareKey] = true
end

for _, mini in ipairs(GameUI.definition.miniBalls) do
  if not mini.panel then
    for _, page in ipairs(GameUI.definition.pages) do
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

function GameUI.setup() return true end
GameUI.translations = {
  ["en-US"] = {
    ["Ações de movimento"] = "Movement actions",
    ["Combate"] = "Combat",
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
GameUI.translations["pt-BR"] = {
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
  ["Settings"] = "Informações",
  ["Shortcuts"] = "Controle rápido",
  ["Spam"] = "Configurações do spam",
  ["Stop Functions"] = "Parar funções",
  ["Sword"] = "Espadas",
  ["Utilities"] = "Roletas automáticas",
}
GameUI.__contract = { provides = { "setup" }, data = { "definition", "translations" }, requires = {} }

return GameUI
