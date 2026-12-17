-- [[ settings page ]]
--!optimize 2
-- @modules pagesettings
local UIPage = {}
UIPage.definition = {
  id = "config",
  title = "Configurações",
  description = "Personalize a interface e as preferências do Exodus.",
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
      description = "Ajuste idioma, modo de interação e botões flutuantes.",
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
          title = "Modo PC",
          key = "ForcePCUI",
          description = "Oculta botões de toque e usa atalhos.",
          touchOnly = true,
        },
        { kind = "toggle", title = "Mini UI", key = "MiniUISettings", mobileOnly = true, description = "Configura os botões flutuantes de todos os jogos." },
        { kind = "toggle", title = "Mini UIs permitidas", key = "MiniUIsAllowed", description = "Oculta todas as Mini UIs sem alterar suas configurações." },
        {
          kind = "toggle",
          title = "Travar posição",
          key = "MiniUILocked",
          mobileOnly = true,
          parentKey = "MiniUISettings",
          description = "Fixa a posição dos botões de toque.",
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
          description = "Multiplica o tamanho sem alterar os ajustes individuais.",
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
    {
      title = "Preferências",
      components = {
        {
          kind = "button",
          title = "Reset settings",
          action = "resetSettings",
          confirm = {
            title = "Restaurar preferências?",
            description = "As configurações voltarão aos valores padrão. Deseja continuar?",
            actions = { { id = "cancel", label = "Cancelar" }, { id = "confirm", label = "Restaurar", primary = true } },
          },
        },
      },
    },
  },
}
function UIPage.setup() return true end
UIPage.__contract = { page = 20, provides = { "setup" }, data = { "definition" }, requires = {} }
return UIPage
