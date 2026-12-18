-- [[ information page ]]
--!optimize 2
-- @modules pageinformation
local UIPage = {}
UIPage.definition = {
  id = "information",
  title = "Informações",
  columns = 1,

  utility = true,
  sections = {
    {
      title = "Resumo",
      components = {
        { kind = "readout", info = "session" },
        { kind = "readout", info = "game" },
        { kind = "readout", info = "server" },
        { kind = "readout", info = "versions" },
        { kind = "readout", info = "developers" },
      },
    },
  },
}
function UIPage.setup() return true end
UIPage.__contract = { page = 30, provides = { "setup" }, data = { "definition" }, requires = {} }
return UIPage
