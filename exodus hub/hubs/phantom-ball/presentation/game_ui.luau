-- [[ Phantom Ball audio options ]]
--!optimize 2
local GameUI = {}
GameUI.definition = {
  pageOrder = { "audio" },
  pages = {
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
  schema = { PhantomRemoveSwordSounds = "boolean" },
  defaults = { PhantomRemoveSwordSounds = false },
}
GameUI.translations = {
  ["en-US"] = {
    ["Áudio"] = "Audio",
    ["Remover som da espada"] = "Remove sword sound",
  },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition", "translations" }, requires = {} }
return GameUI
