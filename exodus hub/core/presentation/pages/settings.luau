-- [[ settings page ]]
--!optimize 2
-- @modules pagesettings
local UIPage = {}
UIPage.definition = {
  id = "config",
  title = "Configurações",
  columns = 1,
  utility = true,
  sections = {
    {
      title = "Inicialização e atualizações",
      components = {
        { kind = "toggle", title = "Auto Execute", key = "AutoExecuteOnJoin", description = "Executa ao entrar. Depende do executor." },
        {
          kind = "toggle",
          title = "Todos os jogos",
          key = "AutoExecuteAllGames",
          parentKey = "AutoExecuteOnJoin",
          description = "Desativado: apenas este jogo.",
        },
        { kind = "toggle", title = "Atualizar automaticamente", key = "AutoExecute" },
      },
    },
    {
      title = "Interface",
      components = {
        {
          kind = "dropdown",
          title = "Idioma",
          key = "InterfaceLanguage",
          options = {
            { value = "mixed", label = "Misto (PT + EN)" },
            { value = "auto", label = "Automático" },
            { value = "pt-BR", label = "Português (Brasil)" },
            { value = "en-US", label = "English" },
          },
        },
        {
          kind = "toggle",
          title = "Layout de teclado / controle",
          key = "ForcePCUI",
          description = "Oculta os botões de toque. Conecte um teclado ou controle para usar os atalhos.",
          touchOnly = true,
        },
        { kind = "toggle", title = "Mini UI", key = "MiniUISettings", mobileOnly = true, description = "Configura os botões flutuantes de todos os jogos." },
        {
          kind = "toggle",
          title = "Travar posição",
          key = "MiniUILocked",
          mobileOnly = true,
          parentKey = "MiniUISettings",
          description = "Impede mover as Mini UIs e mantém seus botões funcionando.",
        },
        {
          kind = "slider",
          title = "Tamanho geral das Mini UIs",
          parentKey = "MiniUISettings",
          key = "MiniUIScale",
          min = 0.5,
          max = 2,
          increment = 0.05,
          valueName = "x",
          description = "Aumenta ou diminui todas, mantendo o tamanho individual de cada uma. 1x mantém os tamanhos configurados.",
          mobileOnly = true,
        },
      },
    },
    {
      title = "Notificações",
      components = {
        { kind = "toggle", title = "Notificações em balão", key = "DesktopNotifications", desktopOnly = true },
        { kind = "toggle", title = "Avisos de atalhos", key = "DesktopShortcutNotifications", parentKey = "DesktopNotifications", desktopOnly = true },
        { kind = "toggle", title = "Notificações em balão", key = "MobileNotifications", mobileOnly = true },
        { kind = "toggle", title = "Avisos no canto inferior direito", key = "CornerNotifications" },
      },
    },
    {
      title = "Personagem e servidor",
      components = {
        { kind = "button", title = "Resetar personagem", action = "resetCharacter" },
        { kind = "button", title = "Rejoin", action = "rejoin" },
        { kind = "button", title = "Server Hop", action = "serverHop", description = "Busca outro servidor com ping até 100 ms." },
      },
    },
    { title = "Preferências", components = { { kind = "button", title = "Reset settings", action = "resetSettings" } } },
  },
}
function UIPage.setup() return true end
UIPage.__contract = { page = 20, provides = { "setup" }, data = { "definition" }, requires = {} }
return UIPage
