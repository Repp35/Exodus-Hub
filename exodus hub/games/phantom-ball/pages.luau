-- [[ pages ]]
--!optimize 2

-- definition
local definition = {
  -- input
  input = {
    primary = { visibleKey = "MiniSpamVisible", bindingKey = "SpamKeybind", modeKey = "ManualSpamMode", read = "isManualSpamActive", write = "setManualSpam" },
    reserved = { { enabledKey = "DynamicParry", bindingKey = "DynamicParryKey" } },
  },
  -- minis
  minis = {
    -- parry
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
    -- clash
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
    -- dark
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
    -- dash
    {
      id = "abilities/dash",
      label = "DASH\n↑",
      action = "onUpDash",
      visibleKey = "UpDashBallVisible",
      xKey = "UpDashBallX",
      yKey = "UpDashBallY",
      ability = "abilities/dash",
      offColor = "upDash",
      textSize = 15,
      pulse = true,
      defaultX = 86,
      offsetY = 40,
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
    -- manual
    {
      id = "manual",
      panel = true,
      absorbDeclared = true,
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
  -- bindings
  combatUI = true,
  abilityKeys = { AutoDark = "dark", DarkBallVisible = "dark", AutoFierce = "fierce", AutoClashUpDash = "abilities/dash", UpDashBallVisible = "abilities/dash" },
  -- pages
  pages = {
    -- combat
    {
      id = "main",
      title = "Combate",
      columns = 2,
      sections = {
        -- defense
        {
          title = "Defesa",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "AutoParry", shortcutKey = "ParryKeybind" },
            { kind = "toggle", title = "Mini UI do Auto Parry", key = "ParryBallVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "toggle",
              title = "Religar Auto Parry ao morrer",
              description = "Se o Auto Parry estiver desligado quando você morrer, ele religa sozinho.",
              key = "ParryOnDeath",
              parentKey = "AutoParry",
            },
            {
              kind = "toggle",
              title = "Dynamic Parry",
              description = "Ao apertar a tecla ou o botão de deflect, vira spam de parry contínuo até você desativar.",
              key = "DynamicParry",
            },
            {
              kind = "segmented",
              title = "Modo de ativação",
              description = "Toggle liga/desliga no aperto; Hold só enquanto segurar.",
              key = "DynamicParryMode",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
              parentKey = "DynamicParry",
            },
            {
              kind = "toggle",
              title = "Desativação automática",
              description = "Para sozinho quando o cooldown do deflect acaba.",
              key = "DynamicParryDeactivation",
              parentKey = "DynamicParry",
            },
            { kind = "keybind", title = "Tecla / botão do controle", key = "DynamicParryKey", desktopOnly = true, parentKey = "DynamicParry" },
          },
        },
        -- spam
        {
          title = "Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Auto Spam", key = "AutoSpam", shortcutKey = "ClashKeybind" },
            { kind = "toggle", title = "Mini UI do Auto Spam", key = "ClashBallVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "toggle",
              title = "Manual Spam",
              description = "No PC ativa o spam; no celular mostra o painel de spam.",
              action = "manualSpam",
              shortcutKey = "SpamKeybind",
            },
            {
              kind = "segmented",
              title = "Modo de ativação",
              description = "Toggle liga/desliga no aperto; Hold só enquanto segurar.",
              key = "ManualSpamMode",
              parentAction = "manualSpam",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            {
              kind = "slider",
              title = "Tamanho",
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
              title = "Largura",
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
              title = "Altura",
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
              title = "Mostrar painel de spam no x1",
              description = "Mostra o painel no x1. Não ativa o spam.",
              key = "ManualSpamUIOnDuel",
              parentAction = "manualSpam",
              mobileOnly = true,
            },
            {
              kind = "rate_selector",
              title = "Velocidade do spam",
              description = "CPS, CPF ou MS fixos, ou Auto seguindo o ritmo do jogo. Vale pro Auto, Manual e Dynamic.",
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
              title = "Método de clique",
              description = "Como o parry é enviado: Padrão (habilidade do jogo), Remote direto ou Entrada de tecla.",
              key = "ClickMethod",
              sectionChild = true,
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
    -- abilities
    {
      id = "automatic",
      title = "Habilidades",
      columns = 2,
      sections = {
        -- automatic
        {
          title = "Habilidades automáticas",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Auto Dark",
              description = "Usa o Dark Seal automaticamente sempre que estiver disponível.",
              key = "AutoDark",
              shortcutKey = "DarkKeybind",
            },
            { kind = "toggle", title = "Mini UI do Auto Dark", key = "DarkBallVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "toggle",
              title = "Auto Fierce",
              description = "Resgate: se você errar o parry e a bola continuar vindo, usa o Fierce pra se salvar.",
              key = "AutoFierce",
              shortcutKey = "FierceKeybind",
            },
            {
              kind = "toggle",
              title = "Auto Dash no clash",
              description = "Dá dash pra cima sozinho durante o clash.",
              key = "AutoClashUpDash",
              shortcutKey = "AutoDashKeybind",
            },
          },
        },
        -- actions
        {
          title = "Ações rápidas",
          column = 2,
          components = {
            {
              kind = "keybind",
              title = "Up Dash",
              description = "Dash pra cima na tecla escolhida.",
              action = "upDash",
              key = "UpDashKeybind",
              shortcutKey = "UpDashKeybind",
              desktopOnly = true,
            },
            { kind = "toggle", title = "Mini UI do Up Dash", key = "UpDashBallVisible", mobileOnly = true, sectionChild = true },
            {
              kind = "keybind",
              title = "Parar parry e spam",
              description = "Desliga Auto Parry e Auto Spam e para o spam manual na hora.",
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
    -- info
    {
      id = "settings",
      title = "Informações",
      columns = 1,
      sections = {
        -- indicators
        {
          title = "Indicadores",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Distância do clash",
              description = "Distância, velocidade da bola e CPS do clash.",
              key = "ClashDistanceVisible",
              shortcutKey = "DistanceInfoKeybind",
            },
            {
              kind = "toggle",
              title = "Tempo de viagem da bola",
              description = "Quanto a bola levou pra chegar em você e no oponente.",
              key = "ClashTravelTimeVisible",
              shortcutKey = "TravelInfoKeybind",
            },
            { kind = "toggle", title = "CPS máximo do Auto Parry", key = "APMaxCpsVisible" },
            {
              kind = "toggle",
              title = "Diagnóstico do Auto Spam",
              description = "Motivos de ativar/desativar do Auto Spam e do Dynamic Parry.",
              key = "ClashGateInfoVisible",
              shortcutKey = "GateInfoKeybind",
            },
          },
        },
        -- audio
        {
          title = "Áudio",
          column = 1,
          components = {
            { kind = "toggle", title = "Remover som da espada", key = "PhantomRemoveSwordSounds" },
          },
        },
      },
    },
    -- crates
    {
      id = "utilities",
      title = "Roletas",
      columns = 1,
      sections = {
        {
          title = "Roletas automáticas",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Roleta de espadas",
              description = "Gira a roleta de espadas sem parar. Só uma roleta por vez.",
              action = "spinSword",
              shortcutKey = "SwordKeybind",
            },
            { kind = "toggle", title = "Roleta de emotes", action = "spinEmote", shortcutKey = "EmoteKeybind" },
            { kind = "toggle", title = "Roleta de explosões", action = "spinExplosion", shortcutKey = "ExplosionKeybind" },
          },
        },
      },
    },
  },
}

-- defaults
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

-- application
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

-- translations
local translations = {
  ["en-US"] = {
    ["Ações rápidas"] = "Quick actions",
    ["Altura"] = "Height",
    ["Ao apertar a tecla ou o botão de deflect, vira spam de parry contínuo até você desativar."] = "Pressing the deflect key or button turns into continuous parry spam until you turn it off.",
    ["Áudio"] = "Audio",
    ["Auto Dash no clash"] = "Auto Dash in clash",
    ["Combate"] = "Combat",
    ["Como o parry é enviado: Padrão (habilidade do jogo), Remote direto ou Entrada de tecla."] = "How parry is sent: Standard (game ability), Direct remote or Key input.",
    ["CPS máximo do Auto Parry"] = "Auto Parry maximum CPS",
    ["CPS, CPF ou MS fixos, ou Auto seguindo o ritmo do jogo. Vale pro Auto, Manual e Dynamic."] = "Fixed CPS, CPF or MS, or Auto following the game pace. Applies to Auto, Manual and Dynamic.",
    ["Dá dash pra cima sozinho durante o clash."] = "Dashes up on its own during the clash.",
    ["Dash pra cima na tecla escolhida."] = "Dash up on the chosen key.",
    ["Defesa"] = "Defense",
    ["Desativação automática"] = "Automatic deactivation",
    ["Desliga Auto Parry e Auto Spam e para o spam manual na hora."] = "Turns off Auto Parry and Auto Spam and stops manual spam right away.",
    ["Diagnóstico do Auto Spam"] = "Auto Spam diagnostics",
    ["Distância do clash"] = "Clash distance",
    ["Distância, velocidade da bola e CPS do clash."] = "Clash distance, ball speed and CPS.",
    ["Entrada de tecla"] = "Key input",
    ["Formato quadrado"] = "Square shape",
    ["Gira a roleta de espadas sem parar. Só uma roleta por vez."] = "Spins the sword crate nonstop. Only one crate at a time.",
    ["Habilidades"] = "Abilities",
    ["Habilidades automáticas"] = "Automatic abilities",
    ["Indicadores"] = "Indicators",
    ["Informações"] = "Information",
    ["Largura"] = "Width",
    ["Método de clique"] = "Click method",
    ["Mini UI do Auto Dark"] = "Auto Dark Mini UI",
    ["Mini UI do Auto Parry"] = "Auto Parry Mini UI",
    ["Mini UI do Auto Spam"] = "Auto Spam Mini UI",
    ["Mini UI do Up Dash"] = "Up Dash Mini UI",
    ["Modo de ativação"] = "Activation mode",
    ["Mostra o painel no x1. Não ativa o spam."] = "Show the panel in duels. Does not start spam.",
    ["Mostrar painel de spam"] = "Show spam panel",
    ["Mostrar painel de spam no x1"] = "Show spam panel in duels",
    ["Motivos de ativar/desativar do Auto Spam e do Dynamic Parry."] = "Reasons Auto Spam and Dynamic Parry turn on/off.",
    ["No PC ativa o spam; no celular mostra o painel de spam."] = "On PC it starts spam; on mobile it shows the spam panel.",
    ["Padrão"] = "Standard",
    ["Para sozinho quando o cooldown do deflect acaba."] = "Stops on its own when the deflect cooldown ends.",
    ["Parar parry e spam"] = "Stop parry and spam",
    ["Quanto a bola levou pra chegar em você e no oponente."] = "How long the ball took to reach you and your opponent.",
    ["Religar Auto Parry ao morrer"] = "Re-enable Auto Parry on death",
    ["Remote direto"] = "Direct remote",
    ["Remover som da espada"] = "Remove sword sound",
    ["Resgate: se você errar o parry e a bola continuar vindo, usa o Fierce pra se salvar."] = "Rescue: if you miss the parry and the ball keeps coming, uses Fierce to save you.",
    ["Roleta de emotes"] = "Emote crate",
    ["Roleta de espadas"] = "Sword crate",
    ["Roleta de explosões"] = "Explosion crate",
    ["Roletas"] = "Crates",
    ["Roletas automáticas"] = "Auto crates",
    ["Se o Auto Parry estiver desligado quando você morrer, ele religa sozinho."] = "If Auto Parry is off when you die, it turns itself back on.",
    ["Tamanho"] = "Size",
    ["Tamanho da Mini UI"] = "Mini UI size",
    ["Tecla / botão do controle"] = "Keyboard / controller button",
    ["Tempo de viagem da bola"] = "Ball travel time",
    ["Toggle liga/desliga no aperto; Hold só enquanto segurar."] = "Toggle switches on press; Hold only while held.",
    ["Transparência"] = "Transparency",
    ["Usa o Dark Seal automaticamente sempre que estiver disponível."] = "Uses Dark Seal automatically whenever it is available.",
    ["Velocidade do spam"] = "Spam speed",
  },
  ["pt-BR"] = {},
}

-- declaration
local declaration = {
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
}
import("games/phantom-ball/lifecycle").attach(declaration)

return declaration
