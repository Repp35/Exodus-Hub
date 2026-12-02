-- [[ settings page ]]
--!optimize 2
-- @modules pagesettings
local UIPage = {}
UIPage.definition = {
  id = "config",
  title = "Configurações",
  columns = 2,
  utility = true,
  sections = {
    {
      title = "Inicialização",
      column = 1,
      components = {
        { kind = "toggle", title = "Executar ao entrar", key = "AutoExecuteOnJoin", description = "Depende do executor." },
        {
          kind = "toggle",
          title = "Em todos os jogos",
          key = "AutoExecuteAllGames",
          parentKey = "AutoExecuteOnJoin",
          description = "Desativado: executa apenas neste jogo.",
        },
      },
    },
    {
      title = "Atualizações",
      column = 1,
      components = {
        { kind = "toggle", title = "Atualizar automaticamente", key = "AutoExecute" },
      },
    },
    {
      title = "Servidor",
      column = 1,
      components = {
        { kind = "button", title = "Entrar novamente", action = "rejoin" },
        { kind = "button", title = "Trocar de servidor", action = "serverHop", description = "Busca outro servidor com ping até 100 ms." },
      },
    },
    {
      title = "Personagem",
      column = 1,
      components = {
        { kind = "button", title = "Resetar personagem", action = "resetCharacter" },
      },
    },
    {
      title = "Interface",
      column = 2,
      components = {
        { kind = "toggle", title = "Modo PC", key = "ForcePCUI", description = "Usa os controles de desktop.", desktopExpanded = true },
      },
    },
    {
      title = "Notificações",
      column = 2,
      components = {
        { kind = "toggle", title = "Notificações em balão", key = "DesktopNotifications", desktopOnly = true },
        { kind = "toggle", title = "Avisos de atalhos", key = "DesktopShortcutNotifications", parentKey = "DesktopNotifications", desktopOnly = true },
        { kind = "toggle", title = "Notificações em balão", key = "MobileNotifications", mobileOnly = true },
        { kind = "toggle", title = "Avisos no canto inferior direito", key = "CornerNotifications" },
      },
    },
    {
      title = "Preferências",
      column = 2,
      components = {
        { kind = "button", title = "Restaurar configurações", action = "resetSettings" },
      },
    },
  },
}
function UIPage.setup() return true end
UIPage.__contract = { page = 20, provides = { "setup" }, data = { "definition" }, requires = {} }
return UIPage
