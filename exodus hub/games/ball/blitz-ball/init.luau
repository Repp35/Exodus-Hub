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
      groupTitle = "Ajustes da Mini UI",
      groupDescription = false,
      controlDescriptions = {
        invisible = "Some da tela, mas continua clicável no mesmo lugar.",
        scale = false,
        square = false,
        transparency = false,
        movable = false,
        lock = false,
      },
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
      groupTitle = "Ajustes da Mini UI",
      groupDescription = false,
      controlDescriptions = {
        invisible = "Some da tela, mas continua clicável no mesmo lugar.",
        scale = false,
        square = false,
        transparency = false,
        movable = false,
        lock = false,
      },
    },
    {
      id = "blitzManual",
      mobileOnly = true,
      panel = true,
      absorbDeclared = true,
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
      groupTitle = "Ajustes do painel",
      groupDescription = false,
      controlTitles = { visible = "Mostrar painel de spam", scale = "Tamanho", invisible = "Invisível", transparency = "Transparência" },
      controlDescriptions = {
        invisible = "Some da tela, mas continua clicável no mesmo lugar.",
        visible = false,
        scale = false,
        square = false,
        transparency = false,
        movable = false,
        lock = false,
      },
    },
  },
  pages = {
    {
      id = "blitz-combat",
      title = "Combate",
      columns = 2,
      sections = {
        {
          title = "Defesa",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "BlitzAutoParry", shortcutKey = "BlitzAutoParryKeybind" },
            { kind = "toggle", title = "Mini UI do Auto Parry", key = "BlitzParryMiniVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "toggle",
              title = "Religar Auto Parry ao morrer",
              description = "Se o Auto Parry estiver desligado quando você morrer, ele religa sozinho.",
              key = "BlitzParryOnDeath",
              parentKey = "BlitzAutoParry",
            },
            {
              kind = "toggle",
              title = "Dynamic Parry",
              description = "Ao apertar a tecla ou o botão de block, vira spam de parry contínuo até você desativar.",
              key = "BlitzDynamicParry",
            },
            {
              kind = "segmented",
              title = "Modo de ativação",
              description = "Toggle liga/desliga no aperto; Hold só enquanto segurar.",
              key = "BlitzDynamicMode",
              parentKey = "BlitzDynamicParry",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            {
              kind = "toggle",
              title = "Desativação automática",
              description = "Para sozinho quando o clash acaba, o spam manual assume ou a velocidade é desligada.",
              key = "BlitzDynamicDeactivation",
              parentKey = "BlitzDynamicParry",
            },
            { kind = "keybind", title = "Tecla / botão do controle", key = "BlitzDynamicKey", desktopOnly = true, parentKey = "BlitzDynamicParry" },
          },
        },
        {
          title = "Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Spam", key = "BlitzAutoSpam", shortcutKey = "BlitzAutoSpamKeybind" },
            { kind = "toggle", title = "Mini UI do Auto Spam", key = "BlitzClashMiniVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "toggle",
              title = "Manual Spam",
              description = "No PC ativa o spam; no celular mostra o painel de spam.",
              action = "manualSpam",
              shortcutKey = "BlitzSpamKeybind",
            },
            {
              kind = "segmented",
              title = "Modo de ativação",
              description = "Toggle liga/desliga no aperto; Hold só enquanto segurar.",
              key = "BlitzManualMode",
              parentAction = "manualSpam",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            {
              kind = "slider",
              title = "Tamanho",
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
              title = "Largura",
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
              title = "Altura",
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
              title = "Mostrar painel de spam no x1",
              description = "Mostra o painel no x1. Não ativa o spam.",
              key = "BlitzManualUIOnDuel",
              mobileOnly = true,
              parentAction = "manualSpam",
            },
            {
              kind = "rate_selector",
              title = "Velocidade do spam",
              description = "CPS, CPF ou MS fixos, ou Auto seguindo o ritmo do jogo. Vale pro Auto, Manual e Dynamic.",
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
      title = "Informações",
      columns = 1,
      sections = {
        {
          title = "Indicadores",
          components = {
            { kind = "toggle", title = "Distância do clash", key = "BlitzClashDistanceVisible", shortcutKey = "BlitzDistanceKeybind" },
            {
              kind = "toggle",
              title = "Tempo de viagem da bola",
              description = "Quanto a bola levou pra chegar em você e no oponente.",
              key = "BlitzTravelVisible",
              shortcutKey = "BlitzTravelKeybind",
            },
            {
              kind = "toggle",
              title = "CPS do Auto Parry",
              description = "CPS enviado e máximo do Auto Parry.",
              key = "BlitzAPInfoVisible",
            },
            { kind = "toggle", title = "CPS do spam", key = "BlitzSpamInfoVisible" },
            { kind = "toggle", title = "Velocidade da bola e clash", key = "BlitzBallInfoVisible" },
            {
              kind = "toggle",
              title = "Diagnóstico do Auto Spam",
              description = "Motivos de ativar/desativar do Auto Spam e do Dynamic Parry.",
              key = "BlitzGateVisible",
              shortcutKey = "BlitzGateKeybind",
            },
          },
        },
        {
          title = "Áudio",
          components = {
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
      ["Altura"] = "Height",
      ["Ao apertar a tecla ou o botão de block, vira spam de parry contínuo até você desativar."] = "Pressing the block key or button turns into continuous parry spam until you turn it off.",
      ["Áudio"] = "Audio",
      ["Combate"] = "Combat",
      ["CPS do Auto Parry"] = "Auto Parry CPS",
      ["CPS do spam"] = "Spam CPS",
      ["CPS enviado e máximo do Auto Parry."] = "Auto Parry sent and maximum CPS.",
      ["CPS, CPF ou MS fixos, ou Auto seguindo o ritmo do jogo. Vale pro Auto, Manual e Dynamic."] = "Fixed CPS, CPF or MS, or Auto following the game pace. Applies to Auto, Manual and Dynamic.",
      ["Defesa"] = "Defense",
      ["Desativação automática"] = "Automatic deactivation",
      ["Diagnóstico do Auto Spam"] = "Auto Spam diagnostics",
      ["Distância do clash"] = "Clash distance",
      ["Formato quadrado"] = "Square shape",
      ["Indicadores"] = "Indicators",
      ["Informações"] = "Information",
      ["Largura"] = "Width",
      ["Mini UI do Auto Parry"] = "Auto Parry Mini UI",
      ["Mini UI do Auto Spam"] = "Auto Spam Mini UI",
      ["Modo de ativação"] = "Activation mode",
      ["Mostra o painel no x1. Não ativa o spam."] = "Show the panel in duels. Does not start spam.",
      ["Mostrar painel de spam"] = "Show spam panel",
      ["Mostrar painel de spam no x1"] = "Show spam panel in duels",
      ["Motivos de ativar/desativar do Auto Spam e do Dynamic Parry."] = "Reasons Auto Spam and Dynamic Parry turn on/off.",
      ["No PC ativa o spam; no celular mostra o painel de spam."] = "On PC it starts spam; on mobile it shows the spam panel.",
      ["Para sozinho quando o clash acaba, o spam manual assume ou a velocidade é desligada."] = "Stops on its own when the clash ends, manual spam takes over, or speed is turned off.",
      ["Quanto a bola levou pra chegar em você e no oponente."] = "How long the ball took to reach you and your opponent.",
      ["Religar Auto Parry ao morrer"] = "Re-enable Auto Parry on death",
      ["Remover som da espada"] = "Remove sword sound",
      ["Se o Auto Parry estiver desligado quando você morrer, ele religa sozinho."] = "If Auto Parry is off when you die, it turns itself back on.",
      ["Tamanho"] = "Size",
      ["Tamanho da Mini UI"] = "Mini UI size",
      ["Tecla / botão do controle"] = "Keyboard / controller button",
      ["Tempo de viagem da bola"] = "Ball travel time",
      ["Toggle liga/desliga no aperto; Hold só enquanto segurar."] = "Toggle switches on press; Hold only while held.",
      ["Transparência"] = "Transparency",
      ["Velocidade da bola e clash"] = "Ball speed and clash",
      ["Velocidade do spam"] = "Spam speed",
    },
    ["pt-BR"] = {},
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
