-- [[ gameui ]]
--!optimize 2

-- code
local GameUI = {}
local function createActions(context)
  local utils, controls, hub = context.utils, context.controls, context.hub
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
          if utils.getConfigValue("ManualSpamMode") ~= "Hold" then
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
        return context.desktop and controls.isManualSpamActive() or not context.desktop and utils.getConfigValue("MiniSpamVisible") == true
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
  pageOrder = { "main", "settings", "automatic", "utilities" },
  pages = {
    {
      id = "main",
      title = "Combate",
      columns = 2,
      sections = {
        {
          title = "Auto Parry",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "AutoParry", shortcutKey = "ParryKeybind" },
            { kind = "toggle", title = "Religar ao morrer", key = "ParryOnDeath", parentKey = "AutoParry" },
            { kind = "toggle", title = "Mini UI do Auto Parry", key = "ParryBallVisible", parentKey = "AutoParry", mobileOnly = true },
          },
        },
        {
          title = "Dynamic Parry",
          column = 1,
          components = {
            { kind = "toggle", title = "Dynamic Parry", key = "DynamicParry", description = "Substitui o botão nativo de block e mantém o layout do jogo." },
            { kind = "toggle", title = "Desativação dinâmica", key = "DynamicParryDeactivation", parentKey = "DynamicParry" },
            {
              kind = "segmented",
              title = "Modo de ativação",
              key = "DynamicParryMode",
              parentKey = "DynamicParry",
              options = { { value = "Toggle", label = "Alternar" }, { value = "Hold", label = "Segurar" } },
            },
            { kind = "keybind", title = "Tecla de defesa", key = "DynamicParryKey", parentKey = "DynamicParry", desktopOnly = true },
          },
        },
        {
          title = "Controle rápido",
          column = 1,
          components = {
            { kind = "button", title = "Parar funções", action = "panic", shortcutPriority = 0, shortcutKey = "Keybind" },
          },
        },
        {
          title = "Auto Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Spam", key = "AutoSpam", shortcutKey = "ClashKeybind" },
            { kind = "toggle", title = "Mini UI do Auto Spam", key = "ClashBallVisible", parentKey = "AutoSpam", mobileOnly = true },
          },
        },
        {
          title = "Spam manual",
          column = 2,
          components = {
            { kind = "toggle", title = "Mostrar painel de spam", action = "manualSpam", key = "MiniSpamVisible", mobileOnly = true },
            { kind = "toggle", title = "Ativar spam manual", action = "manualSpam", shortcutKey = "SpamKeybind", desktopOnly = true },
            {
              kind = "slider",
              title = "Tamanho do painel",
              key = "MiniSpamScale",
              parentKey = "MiniSpamVisible",
              mobileOnly = true,
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Largura do painel",
              key = "MiniSpamWidth",
              parentKey = "MiniSpamVisible",
              mobileOnly = true,
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Altura do painel",
              key = "MiniSpamHeight",
              parentKey = "MiniSpamVisible",
              mobileOnly = true,
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "segmented",
              title = "Modo de ativação",
              key = "ManualSpamMode",
              options = { { value = "Toggle", label = "Alternar" }, { value = "Hold", label = "Segurar" } },
            },
            {
              kind = "toggle",
              title = "Mostrar painel automaticamente no x1",
              key = "ManualSpamUIOnDuel",
              mobileOnly = true,
              description = "Mostra o painel no x1. Não ativa o spam.",
            },
          },
        },
        {
          title = "Configurações compartilhadas",
          column = 2,
          components = {
            {
              kind = "rate_selector",
              title = "Velocidade do spam",
              description = "Compartilhada pelos modos de spam.",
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
              title = "Método de defesa",
              key = "ClickMethod",
              options = {
                { value = "Deflect", label = "Padrão" },
                { value = "Direct", label = "Remote direto" },
                { value = "Input", label = "Entrada de tecla" },
              },
            },
          },
        },
      },
    },
    {
      id = "settings",
      title = "Informações de combate",
      columns = 1,
      sections = {
        {
          title = "Indicadores",
          components = {
            { kind = "toggle", title = "Distância no clash", key = "ClashDistanceVisible", shortcutKey = "DistanceInfoKeybind" },
            { kind = "toggle", title = "Tempo de chegada da bola", key = "ClashTravelTimeVisible", shortcutKey = "TravelInfoKeybind" },
            { kind = "toggle", title = "Diagnóstico do Auto Spam", key = "ClashGateInfoVisible", shortcutKey = "GateInfoKeybind" },
            { kind = "toggle", title = "CPS do Auto Parry", key = "APMaxCpsVisible" },
          },
        },
      },
    },
    {
      id = "automatic",
      title = "Habilidades",
      columns = 2,
      sections = {
        {
          title = "Dark Seal",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Dark", key = "AutoDark", shortcutKey = "DarkKeybind" },
            { kind = "toggle", title = "Mini UI do Auto Dark", key = "DarkBallVisible", parentKey = "AutoDark", mobileOnly = true },
          },
        },
        {
          title = "Fierce Deflect",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Fierce", key = "AutoFierce", shortcutKey = "FierceKeybind" },
          },
        },
        {
          title = "Dash para cima",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Dash no clash", key = "AutoClashUpDash", shortcutKey = "AutoDashKeybind" },
            { kind = "button", title = "Usar Dash manualmente", action = "upDash", shortcutKey = "UpDashKeybind", desktopOnly = true },
            { kind = "toggle", title = "Mini UI de Dash manual", key = "UpDashBallVisible", mobileOnly = true },
          },
        },
      },
    },
    {
      id = "utilities",
      title = "Utilidades",
      columns = 1,
      sections = {
        {
          title = "Abrir caixas automaticamente",
          components = {
            { kind = "toggle", title = "Caixas de espadas", action = "spinSword", shortcutKey = "SwordKeybind" },
            { kind = "toggle", title = "Caixas de emotes", action = "spinEmote", shortcutKey = "EmoteKeybind" },
            { kind = "toggle", title = "Caixas de explosões", action = "spinExplosion", shortcutKey = "ExplosionKeybind" },
          },
        },
      },
    },
  },
  additions = {
    {
      page = "indeed",
      sectionTitle = "Som das espadas",
      components = {
        {
          kind = "toggle",
          title = "Remover som das espadas",
          key = "PhantomRemoveSwordSounds",
          parentKey = "AntiLagEnabled",
          description = "Mantém música e os demais sons do jogo.",
        },
      },
    },
    {
      page = "indeed",
      sectionTitle = "Botão de pulo",
      components = {
        { kind = "toggle", title = "Mini UI do pulo automático", key = "JumpBallVisible", parentKey = "AutoJump", mobileOnly = true },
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
    MiniSpamScale = "miniScale",
    MiniSpamWidth = "miniScale",
    MiniSpamHeight = "miniScale",
    MiniSpamInvisible = "boolean",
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
    PhantomRemoveSwordSounds = true,
    AutoParry = true,
    AutoParryWindowFactor = 0.45,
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
    MiniSpamScale = 1,
    MiniSpamWidth = 1,
    MiniSpamHeight = 1,
    MiniSpamInvisible = false,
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
  GameUI.__config.defaults[mini.squareKey] = false
end

function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition" }, requires = {} }

return GameUI
