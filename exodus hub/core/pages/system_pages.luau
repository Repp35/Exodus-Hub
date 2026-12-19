-- [[ system_pages ]]
--!optimize 2

-- state
local Translations = import("core/pages/translations")
local SystemPages = {}

-- readout
local function readout(info)
  return {
    kind = "readout",
    info = info,
    text = function(api)
      return api.services.info.snapshot()[info]
    end,
  }
end

-- declaration
SystemPages.system = {
  title = "Exodus Hub",
  sessionOnly = { "AutoExecuteOnJoin", "AutoExecuteAllGames" },
  keys = {
    BtnX = "number",
    BtnY = "number",
    PanelX = "number",
    PanelY = "number",
    ExpandedControls = "booleanMap",
  },
  -- defaults
  defaults = {
    AutoSave = true,
    AutoSaveGame = true,
    AutoSaveConfig = true,
    AutoSaveUniversal = true,
    AutoExecuteOnJoin = false,
    AutoExecuteAllGames = false,
    AutoExecute = true,
    InterfaceLanguage = "mixed",
    MobileNotifications = true,
    DesktopNotifications = true,
    DesktopShortcutNotifications = true,
    CornerNotifications = true,
    ForcePCUI = false,
    MiniUIScale = 1,
    MiniUIsAllowed = true,
    ExpandedControls = {},
    MiniUILocked = false,
    FloatingButtonSize = 56,
    FloatingButtonShape = "circle",
    FloatingButtonTransparency = 0.1,
    FloatingButtonInvisible = false,
    FloatingButtonMovable = true,
    FloatingButtonLocked = false,
  },
  -- pages
  pages = {
    -- universal
    {
      id = "indeed",
      title = "Universal",
      columns = 1,
      sections = {},
    },
    -- config
    {
      id = "config",
      title = "Configurações",
      description = "Personalize a interface e as preferências do Exodus.",
      columns = 1,
      utility = true,
      sections = {
        -- saving
        {
          title = "Salvamento",
          components = {
            { kind = "toggle", title = "Salvar automaticamente", key = "AutoSave", description = "Guarda suas escolhas para a próxima abertura." },
            { kind = "toggle", title = "Opções do jogo", key = "AutoSaveGame", parentKey = "AutoSave" },
            { kind = "toggle", title = "Configurações do hub", key = "AutoSaveConfig", parentKey = "AutoSave" },
            { kind = "toggle", title = "Universal", key = "AutoSaveUniversal", parentKey = "AutoSave" },
          },
        },
        -- startup
        {
          title = "Inicialização e atualizações",
          components = {
            {
              kind = "toggle",
              title = "Executar ao entrar (Auto Execute)",
              key = "AutoExecuteOnJoin",
              description = "Abre o hub sozinho ao entrar no jogo. Depende do executor.",
            },
            {
              kind = "toggle",
              title = "Todos os jogos",
              key = "AutoExecuteAllGames",
              parentKey = "AutoExecuteOnJoin",
              description = "Desligado: só neste jogo.",
            },
            {
              kind = "toggle",
              title = "Atualizar automaticamente",
              key = "AutoExecute",
              description = "Baixa a versão nova do hub e aplica quando o jogo liberar.",
            },
          },
        },
        -- interface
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
              title = "Layout de PC",
              key = "ForcePCUI",
              description = "Oculta os botões de toque e usa atalhos de teclado/controle.",
              touchOnly = true,
            },
            {
              kind = "toggle",
              title = "Permitir Mini UIs",
              key = "MiniUIsAllowed",
              description = "Desligado oculta todas as Mini UIs, sem apagar os ajustes delas.",
            },
            {
              kind = "toggle",
              title = "Travar posição de todas",
              key = "MiniUILocked",
              mobileOnly = true,
              parentKey = "MiniUIsAllowed",
              description = "Fixa a posição dos botões de toque.",
            },
            {
              kind = "slider",
              title = "Tamanho geral das Mini UIs",
              parentKey = "MiniUIsAllowed",
              key = "MiniUIScale",
              min = 0.5,
              max = 2,
              step = 0.05,
              increment = 0.05,
              valueName = "x",
              description = "Multiplica o tamanho de todas, sem mexer nos ajustes individuais.",
              mobileOnly = true,
            },
          },
        },
        -- button
        {
          title = "Botão flutuante",
          description = "O botão de abrir e fechar o Exodus.",
          components = {
            {
              kind = "slider",
              title = "Tamanho",
              key = "FloatingButtonSize",
              sectionChild = true,
              min = 36,
              max = 72,
              step = 1,
              increment = 1,
              valueName = "px",
            },
            {
              kind = "dropdown",
              title = "Formato",
              key = "FloatingButtonShape",
              sectionChild = true,
              options = {
                { value = "circle", label = "Círculo" },
                { value = "rounded", label = "Arredondado" },
                { value = "square", label = "Quadrado" },
              },
            },
            {
              kind = "slider",
              title = "Transparência",
              key = "FloatingButtonTransparency",
              sectionChild = true,
              min = 0,
              max = 0.8,
              step = 0.05,
              increment = 0.05,
            },
            {
              kind = "toggle",
              title = "Invisível",
              key = "FloatingButtonInvisible",
              sectionChild = true,
              description = "O botão some, mas continua clicável no mesmo lugar.",
            },
            {
              kind = "toggle",
              title = "Permitir mover",
              key = "FloatingButtonMovable",
              sectionChild = true,
              description = "Permite arrastar o botão para outra posição.",
            },
            {
              kind = "toggle",
              title = "Travar posição",
              key = "FloatingButtonLocked",
              sectionChild = true,
              description = "Fixa a posição sem desativar o botão.",
            },
          },
        },
        -- notifications
        {
          title = "Notificações",
          components = {
            { kind = "toggle", title = "Notificações temporárias", key = "DesktopNotifications", desktopOnly = true },
            {
              kind = "toggle",
              title = "Avisos de atalhos",
              key = "DesktopShortcutNotifications",
              parentKey = "DesktopNotifications",
              desktopOnly = true,
              description = "Avisa ao ligar/desligar uma função pelo atalho.",
            },
            { kind = "toggle", title = "Notificações temporárias", key = "MobileNotifications", mobileOnly = true },
            { kind = "toggle", title = "Avisos no canto inferior direito", key = "CornerNotifications" },
          },
        },
        -- actions
        {
          title = "Ações",
          components = {
            {
              kind = "button",
              title = "Resetar personagem",
              action = function(api)
                local ok, reason = api.services.resetCharacter()
                if ok == false then
                  api.notify(reason or "Personagem indisponível", nil, { kind = "warning" })
                end
              end,
            },
            {
              kind = "button",
              title = "Entrar novamente no servidor",
              description = "Reconecta no mesmo servidor.",
              action = function(api)
                local function report(message)
                  api.notify(message, nil, { topic = "server_navigation", duration = 5 })
                end
                local ok, reason = api.services.rejoin(report)
                if ok == false then
                  api.log("Servers", reason)
                  report(reason)
                end
              end,
            },
            {
              kind = "button",
              title = "Trocar de servidor",
              description = "Busca outro servidor com ping até 100 ms.",
              action = function(api)
                local function report(message)
                  api.notify(message, nil, { topic = "server_navigation", duration = 5 })
                end
                local ok, reason = api.services.serverHop(report)
                if ok == false then
                  api.log("Servers", reason)
                  report(reason)
                end
              end,
            },
            {
              kind = "button",
              title = "Restaurar configurações",
              description = "Volta tudo ao padrão. Pede confirmação.",
              confirm = {
                title = "Restaurar preferências?",
                description = "As configurações voltarão aos valores padrão. Deseja continuar?",
                actions = { { id = "cancel", label = "Cancelar" }, { id = "confirm", label = "Restaurar", primary = true } },
              },
              action = function(api)
                local ok, reason = pcall(api.services.resetSettings)
                if not ok then
                  api.notify("Reset failed", nil, { kind = "warning" })
                  warn("[Exodus] Reset settings: " .. tostring(reason))
                end
              end,
            },
          },
        },
      },
    },
    -- information
    {
      id = "information",
      title = "Informações",
      columns = 1,
      utility = true,
      sections = {
        { title = "Sessão", components = { readout("session") } },
        { title = "Jogo", components = { readout("game") } },
        { title = "Servidor", components = { readout("server") } },
        { title = "Versões", components = { readout("versions") } },
        { title = "Desenvolvedores", components = { readout("developers") } },
      },
    },
  },
}

-- buttons
SystemPages.headerButtons = {
  { id = "information", page = "information", icon = "information" },
  { id = "config", page = "config", icon = "settings" },
}

-- migration
function SystemPages.migrate(data)
  local changed = false
  for _, key in ipairs({ "PanelWidth", "PanelHeight", "MenuTransparency", "HubToggleKey", "HubHideCompletely", "AllowOffscreenUI", "ShowHierarchyLines" }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  local expanded = type(data.ExpandedControls) == "table" and table.clone(data.ExpandedControls) or {}
  local oldDumper = expanded["indeed/DumperSettingsExpanded"]
  if expanded["indeed/group:dumper"] == nil then
    local value = oldDumper
    if value == nil then
      value = data.DumperSettingsExpanded
    end
    if type(value) == "boolean" then
      expanded["indeed/group:dumper"] = value
      changed = true
    end
  end
  if oldDumper ~= nil then
    expanded["indeed/DumperSettingsExpanded"] = nil
    changed = true
  end
  if changed then
    data.ExpandedControls = expanded
  end
  if type(data.MiniUISettings) == "boolean" then
    local current = type(data.ExpandedControls) == "table" and table.clone(data.ExpandedControls) or {}
    if current["config/MiniUIsAllowed"] == nil then
      current["config/MiniUIsAllowed"] = data.MiniUISettings
    end
    data.ExpandedControls = current
    changed = true
  end
  for _, key in ipairs({ "MiniUISquare", "MiniUIRoundDefaultRestored", "MiniUISettings", "DumperSettingsExpanded" }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  return changed
end

-- translations
SystemPages.translations = Translations

return SystemPages
