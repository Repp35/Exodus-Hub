--!optimize 2
local GameUI = {}
local miniBalls = {
  { id = "FFAAttack", title = "Ataque automático", label = "ATAQUE", key = "FFAAutoAttack" },
  { id = "FFACrit", title = "Crítico automático", label = "CRÍTICO", key = "FFAAutoCrit" },
  { id = "FFAAim", title = "Aimlock", label = "MIRA", key = "FFAAimLock" },
  { id = "FFAStopPvP", title = "Encerrar PvP", label = "ENCERRAR\nPVP", action = "onStopPvP" },
}
local miniControls = {}
GameUI.__config = {
  schema = { FFAAutoAttackKeybind = "keyCode", FFAAutoCritKeybind = "keyCode", FFAAimLockKeybind = "keyCode", FFAStopPvPKeybind = "keyCode" },
  defaults = {
    FFAAutoAttackKeybind = Enum.KeyCode.Unknown,
    FFAAutoCritKeybind = Enum.KeyCode.Unknown,
    FFAAimLockKeybind = Enum.KeyCode.Unknown,
    FFAStopPvPKeybind = Enum.KeyCode.Unknown,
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
  pageOrder = { "ffa-combat", "ffa-mini" },
  miniBalls = miniBalls,
  pages = {
    {
      id = "ffa-combat",
      title = "Combate",
      columns = 1,
      sections = {
        {
          title = "Killstreak FFA",
          components = {
            {
              kind = "toggle",
              title = "Ataque automático",
              key = "FFAAutoAttack",
              shortcutKey = "FFAAutoAttackKeybind",
              description = "Ataca continuamente jogadores e bots no alcance real da arma e na mira, sem aguardar carga ou crítico.",
            },
            {
              kind = "toggle",
              title = "Crítico automático",
              key = "FFAAutoCrit",
              shortcutKey = "FFAAutoCritKeybind",
              description = "Prepara o pulo e interrompe o sprint na queda para tentar crítico no próximo ataque, sem atrasar ataques automáticos ou manuais.",
            },
            {
              kind = "toggle",
              title = "Aimlock",
              key = "FFAAimLock",
              shortcutKey = "FFAAimLockKeybind",
              description = "Mira em jogadores e bots no alcance da arma, com giro suave de cerca de 100 ms.",
            },
            {
              kind = "button",
              title = "Encerrar PvP",
              action = "onStopPvP",
              shortcutKey = "FFAStopPvPKeybind",
              shortcutPriority = 0,
              description = "Desliga o ataque, o crítico e o aimlock automáticos.",
            },
          },
        },
      },
    },
    {
      id = "ffa-mini",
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
    ["Mira em jogadores e bots no alcance da arma, com giro suave de cerca de 100 ms."] = "Aim at players and bots within weapon reach, turning smoothly in about 100 ms.",
    ["Encerrar PvP"] = "Stop PvP",
    ["ENCERRAR\nPVP"] = "STOP\nPVP",
    ["Botões flutuantes"] = "Floating buttons",
    ["Mini UI Ataque automático"] = "Auto attack Mini UI",
    ["Mini UI Encerrar PvP"] = "Stop PvP Mini UI",
    ["Tamanho"] = "Size",
    ["Formato quadrado"] = "Square shape",
    ["Ataca continuamente jogadores e bots no alcance real da arma e na mira, sem aguardar carga ou crítico."] = "Continuously attack players and bots within weapon reach and your aim, without waiting for charge or criticals.",
    ["Desliga o ataque, o crítico e o aimlock automáticos."] = "Turn off auto attack, auto critical and aimlock.",
  },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition", "translations" }, requires = {} }
return GameUI
