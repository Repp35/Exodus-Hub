--!optimize 2
local GameUI = {}
local controls = {
  {
    kind = "toggle",
    title = "Auto Parry",
    description = "Prevê a chegada da bola e usa a defesa do jogo no momento do contato.",
    key = "BlitzAutoParry",
    shortcutKey = "BlitzAutoParryKeybind",
  },
  {
    kind = "toggle",
    title = "Auto Spam",
    description = "Repete a defesa durante uma troca rápida em que você está envolvido.",
    key = "BlitzAutoSpam",
    shortcutKey = "BlitzAutoSpamKeybind",
  },
  {
    kind = "toggle",
    title = "Spam manual",
    description = "Repete a defesa durante a rodada e tem prioridade sobre os modos automáticos.",
    key = "BlitzSpam",
    shortcutKey = "BlitzSpamKeybind",
  },
  {
    kind = "toggle",
    title = "Click FX",
    description = "Prioriza o botão de defesa do jogo para reproduzir o efeito do toque.",
    key = "BlitzClickFX",
    shortcutKey = "BlitzClickFXKeybind",
  },
  {
    kind = "button",
    title = "Desligar assistências",
    action = "onBlitzStop",
  },
}

GameUI.__config = {
  schema = {},
  defaults = {
    BlitzAutoParryKeybind = Enum.KeyCode.F6,
    BlitzAutoSpamKeybind = Enum.KeyCode.F7,
    BlitzSpamKeybind = Enum.KeyCode.F8,
    BlitzClickFXKeybind = Enum.KeyCode.F9,
  },
}
for key in pairs(GameUI.__config.defaults) do
  GameUI.__config.schema[key] = "keyCode"
end

GameUI.definition = {
  pages = {
    {
      id = "blitz-combat",
      title = "Blitz Ball",
      sections = { { title = "Defesa", components = controls } },
    },
  },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition" }, requires = {} }
return GameUI
