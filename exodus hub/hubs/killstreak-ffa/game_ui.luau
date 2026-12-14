--!optimize 2
local GameUI = {}
local miniBalls = {
  { id = "FFAAttack", title = "Ataque automático", label = "ATAQUE", key = "FFAAutoAttack" },
  { id = "FFAStopPvP", title = "Encerrar PvP", label = "ENCERRAR\nPVP", action = "onStopPvP" },
}
local miniControls = {}
GameUI.__config = {
  schema = { FFAAutoAttackKeybind = "keyCode", FFAAutoCritKeybind = "keyCode", FFAStopPvPKeybind = "keyCode" },
  defaults = { FFAAutoAttackKeybind = Enum.KeyCode.Unknown, FFAAutoCritKeybind = Enum.KeyCode.Unknown, FFAStopPvPKeybind = Enum.KeyCode.Unknown },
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
              description = "Ataca automaticamente os jogadores no alcance, priorizando quem estiver mais próximo do centro da sua mira. Não precisa clicar antes.",
            },
            {
              kind = "toggle",
              title = "Crítico automático",
              key = "FFAAutoCrit",
              parentKey = "FFAAutoAttack",
              shortcutKey = "FFAAutoCritKeybind",
              description = "Pula com a arma carregada e tenta atacar na queda. Requer Ataque automático.",
            },
            {
              kind = "button",
              title = "Encerrar PvP",
              action = "onStopPvP",
              shortcutKey = "FFAStopPvPKeybind",
              shortcutPriority = 0,
              description = "Desliga o ataque automático.",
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
    ["Pula com a arma carregada e tenta atacar na queda. Requer Ataque automático."] = "Jump with a charged weapon and try to strike while falling. Requires Auto attack.",
    ["ATAQUE"] = "ATTACK",
    ["Encerrar PvP"] = "Stop PvP",
    ["ENCERRAR\nPVP"] = "STOP\nPVP",
    ["Botões flutuantes"] = "Floating buttons",
    ["Mini UI Ataque automático"] = "Auto attack Mini UI",
    ["Mini UI Encerrar PvP"] = "Stop PvP Mini UI",
    ["Tamanho"] = "Size",
    ["Formato quadrado"] = "Square shape",
    ["Ataca automaticamente os jogadores no alcance, priorizando quem estiver mais próximo do centro da sua mira. Não precisa clicar antes."] = "Automatically attack players within reach, prioritizing the closest to the center of your aim. No initial click is required.",
    ["Desliga o ataque automático."] = "Turn off auto attack.",
  },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition", "translations" }, requires = {} }
return GameUI
