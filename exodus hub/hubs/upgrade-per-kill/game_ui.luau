--!optimize 2
local GameUI = {}
local miniBalls = {
  { id = "PERAttack", title = "Ataque automático", label = "ATAQUE", key = "PERAutoAttack" },
  { id = "PERCrit", title = "Crítico automático", label = "CRÍTICO", key = "PERAutoCrit" },
  { id = "PERAim", title = "Aimlock", label = "MIRA", key = "PERAimLock" },
  { id = "PERStopPvP", title = "Encerrar PvP", label = "ENCERRAR\nPVP", action = "onStopPvP" },
}
local miniControls = {}
GameUI.__config = {
  schema = { PERAutoAttackKeybind = "keyCode", PERAutoCritKeybind = "keyCode", PERAimLockKeybind = "keyCode", PERStopPvPKeybind = "keyCode" },
  defaults = {
    PERAutoAttackKeybind = Enum.KeyCode.Unknown,
    PERAutoCritKeybind = Enum.KeyCode.Unknown,
    PERAimLockKeybind = Enum.KeyCode.Unknown,
    PERStopPvPKeybind = Enum.KeyCode.Unknown,
  },
}
for _, mini in ipairs(miniBalls) do
  mini.mobileOnly, mini.defaultVisible, mini.textSize = true, false, 14
  mini.visibleKey, mini.scaleKey, mini.squareKey = mini.id .. "Visible", mini.id .. "Scale", mini.id .. "Square"
  mini.xKey, mini.yKey = mini.id .. "X", mini.id .. "Y"
  local schema, defaults = GameUI.__config.schema, GameUI.__config.defaults
  schema[mini.visibleKey], defaults[mini.visibleKey] = "boolean", false
  schema[mini.scaleKey], defaults[mini.scaleKey] = "miniScale", 1
  schema[mini.squareKey], defaults[mini.squareKey] = "boolean", true
  schema[mini.xKey], schema[mini.yKey] = "position", "position"
  miniControls[#miniControls + 1] = {
    kind = "toggle",
    title = "Mini UI " .. mini.title,
    key = mini.visibleKey,
    mobileOnly = true,
  }
  miniControls[#miniControls + 1] = {
    kind = "slider",
    title = "Tamanho",
    key = mini.scaleKey,
    parentKey = mini.visibleKey,
    visibleWhen = mini.visibleKey,
    mobileOnly = true,
    min = 0.5,
    max = 2,
    increment = 0.05,
    valueName = "x",
  }
  miniControls[#miniControls + 1] = {
    kind = "toggle",
    title = "Formato quadrado",
    key = mini.squareKey,
    parentKey = mini.visibleKey,
    visibleWhen = mini.visibleKey,
    mobileOnly = true,
  }
end
GameUI.definition = {
  pageOrder = { "per-combat", "per-mini" },
  miniBalls = miniBalls,
  pages = {
    {
      id = "per-combat",
      title = "Combate",
      columns = 1,
      sections = {
        {
          title = "+1 Upgrade per Kill",
          components = {
            {
              kind = "toggle",
              title = "Ataque automático",
              key = "PERAutoAttack",
              shortcutKey = "PERAutoAttackKeybind",
              description = "Ataca o alvo na mira e no alcance nativo, quando o ataque automático está disponível no jogo.",
            },
            {
              kind = "toggle",
              title = "Crítico automático",
              key = "PERAutoCrit",
              shortcutKey = "PERAutoCritKeybind",
              description = "Prepara o pulo e interrompe o sprint na queda para tentar crítico no próximo ataque, sem atrasar ataques automáticos ou manuais.",
            },
            {
              kind = "toggle",
              title = "Aimlock",
              key = "PERAimLock",
              shortcutKey = "PERAimLockKeybind",
              description = "Mira suavemente em alvos visíveis e no alcance, mantendo o alvo atacado sem girar para trás.",
            },
            {
              kind = "button",
              title = "Encerrar PvP",
              action = "onStopPvP",
              shortcutKey = "PERStopPvPKeybind",
              shortcutPriority = 0,
              description = "Desliga o ataque, o crítico e o aimlock automáticos.",
            },
          },
        },
      },
    },
    {
      id = "per-mini",
      title = "Mini UI",
      columns = 1,
      sections = { { title = "Botões flutuantes", components = miniControls } },
    },
  },
}
GameUI.translations = {
  ["en-US"] = {
    ["Combate"] = "Combat",
    ["Ataque automático"] = "Auto attack",
    ["Crítico automático"] = "Auto critical",
    ["Prepara o pulo e interrompe o sprint na queda para tentar crítico no próximo ataque, sem atrasar ataques automáticos ou manuais."] = "Prepare the jump and stop sprinting during descent to attempt a critical on the next attack, without delaying automatic or manual attacks.",
    ["ATAQUE"] = "ATTACK",
    ["CRÍTICO"] = "CRITICAL",
    ["MIRA"] = "AIM",
    ["Aimlock"] = "Aimlock",
    ["Mini UI Crítico automático"] = "Auto critical Mini UI",
    ["Mini UI Aimlock"] = "Aimlock Mini UI",
    ["Mira suavemente em alvos visíveis e no alcance, mantendo o alvo atacado sem girar para trás."] = "Smoothly aim at visible targets within reach, retaining the attacked target without turning backward.",
    ["Encerrar PvP"] = "Stop PvP",
    ["ENCERRAR\nPVP"] = "STOP\nPVP",
    ["Botões flutuantes"] = "Floating buttons",
    ["Mini UI Ataque automático"] = "Auto attack Mini UI",
    ["Mini UI Encerrar PvP"] = "Stop PvP Mini UI",
    ["Tamanho"] = "Size",
    ["Formato quadrado"] = "Square shape",
    ["Ataca o alvo na mira e no alcance nativo, quando o ataque automático está disponível no jogo."] = "Attack the target under your aim within native reach, when auto attack is available in the game.",
    ["Desliga o ataque, o crítico e o aimlock automáticos."] = "Turn off auto attack, auto critical and aimlock.",
  },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition", "translations" }, requires = {} }
return GameUI
