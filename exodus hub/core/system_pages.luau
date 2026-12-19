-- [[ core/system_pages: declarações das páginas do sistema ]]
-- Universal (host), Configurações e Informações no mesmo formato
-- declarativo dos jogos: keys, defaults e traduções do sistema moram
-- aqui, num lugar só. Montagem da árvore é core/compose.
--!optimize 2

local SystemPages = {}

local function readout(info)
  return {
    kind = "readout",
    info = info,
    text = function(api)
      return api.services.info.snapshot()[info]
    end,
  }
end

-- The system declaration: schema is inferred from these components,
-- `defaults` (keys without a component) and `keys` (keys without a
-- default, e.g. window positions the UI fills in).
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
  pages = {
    {
      id = "indeed",
      title = "Universal",
      columns = 1,
      sections = {},
    },
    {
      id = "config",
      title = "Configurações",
      description = "Personalize a interface e as preferências do Exodus.",
      columns = 1,
      utility = true,
      sections = {
        {
          title = "Salvamento",
          components = {
            { kind = "toggle", title = "Salvar automaticamente", key = "AutoSave", description = "Guarda suas escolhas para a próxima abertura." },
            { kind = "toggle", title = "Opções do jogo", key = "AutoSaveGame", parentKey = "AutoSave" },
            { kind = "toggle", title = "Configurações do hub", key = "AutoSaveConfig", parentKey = "AutoSave" },
            { kind = "toggle", title = "Universal", key = "AutoSaveUniversal", parentKey = "AutoSave" },
          },
        },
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

-- Header shortcut buttons: information and settings.
SystemPages.headerButtons = {
  { id = "information", page = "information", icon = "information" },
  { id = "config", page = "config", icon = "settings" },
}

-- Saved-config migration for renamed system keys (runs on every load).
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

-- System translation catalog; game/universal declarations may add
-- their own `translations` tables.
SystemPages.translations = {
  ["pt-BR"] = {
    ["Anti AFK"] = "Manter sessão ativa",
    ["Auto Jump"] = "Pular automaticamente",
    ["Camera Sensitivity"] = "Sensibilidade da câmera",
    ["Dumper"] = "Exportar scripts (Dumper)",
    ["FOV"] = "Campo de visão",
    ["Ferramentas"] = "Utilidades",
    ["Field of View"] = "Ângulo de visão",
    ["Fly"] = "Voar",
    ["Fly Speed"] = "Velocidade do voo",
    ["Fullbright"] = "Iluminar cenário",
    ["Gravity"] = "Gravidade",
    ["Infinite Jump"] = "Pular no ar",
    ["Infinite Zoom"] = "Zoom sem limite",
    ["Iniciar dump"] = "Iniciar exportação",
    ["Invisicam"] = "Câmera sem obstáculos",
    ["Jump & Gravity"] = "Pulos e gravidade",
    ["Jump Power"] = "Força do pulo",
    ["Modo PC"] = "Layout de teclado / controle",
    ["Movimento"] = "Locomoção",
    ["Noclip"] = "Atravessar objetos",
    ["Speed"] = "Velocidade",
    ["Visual"] = "Visibilidade",

    ["Auto Attack (faca)"] = "Ataque automático (faca)",
    ["Auto Shoot Murder"] = "Disparo automático no Murderer",
    ["AutoSpam Gates"] = "Condições do Auto Spam",
    ["Ball travel time"] = "Tempo de viagem da bola",
    ["Clash Distance"] = "Distância do clash",
    ["Click Method"] = "Método de envio",
    ["Direct remote"] = "Remote direto",
    ["Hold"] = "Segurar",
    ["Key input"] = "Entrada de tecla",
    ["Manual Spam Height"] = "Altura do Manual Spam",
    ["Manual Spam Size"] = "Tamanho do Manual Spam",
    ["Manual Spam Width"] = "Largura do Manual Spam",
    ["None"] = "Nenhum",
    ["OFF"] = "OFF",
    ["ON"] = "ON",
    ["Rejoin"] = "Entrar novamente",
    ["Reset settings"] = "Restaurar configurações",
    ["Server Hop"] = "Trocar de servidor",
    ["Shoot Murder manual"] = "Shoot Murder manual",
    ["Spam Rate"] = "Taxa de cliques",
    ["Spam activation"] = "Modo de ativação",
    ["Standard"] = "Padrão",
    ["Toggle"] = "Alternar",
    ["Username"] = "Nome de usuário",
  },
  ["en-US"] = {
    ["Mini UIs permitidas"] = "Allow Mini UIs",
    ["Oculta todas as Mini UIs sem alterar suas configurações."] = "Hide all Mini UIs without changing their settings.",
    ["Tecla para abrir/fechar o hub"] = "Key to open/close the hub",
    ["Abre e fecha o painel do Exodus."] = "Open and close the Exodus panel.",
    ["Linhas de hierarquia"] = "Hierarchy lines",
    ["Desenha as guias de árvore entre opções ligadas. A hierarquia existe mesmo com as linhas desligadas."] = "Draw tree guides between linked options. The hierarchy exists even with the lines off.",
    ["Permitir UI fora da tela"] = "Allow offscreen UI",
    ["Permite arrastar o menu e as Mini UIs para fora da tela. Desligado: ficam presos dentro da tela."] = "Drag the menu and Mini UIs offscreen. Off: they stay inside the screen.",
    ["Ocultar tudo ao fechar"] = "Hide everything on close",
    ["Ao fechar pela tecla, some painel, botão e Mini UIs. Desligado: ficam botão e Mini UIs."] = "Closing with the key hides the panel, button and Mini UIs. Off: the button and Mini UIs stay.",
    ["Botão flutuante desta função."] = "Floating button for this feature.",
    ["Mostrar Mini UI"] = "Show Mini UI",
    ["Mostra o botão flutuante."] = "Show the floating button.",
    ["Mini UI invisível"] = "Invisible Mini UI",
    ["O botão some, mas continua clicável no mesmo lugar."] = "The button disappears but stays clickable in the same place.",
    ["Transparência do menu"] = "Menu transparency",
    ["Quanto o fundo do painel deixa o jogo aparecer. Componentes continuam sólidos."] = "How much the panel background lets the game show through. Components stay solid.",
    ["Transparência da Mini UI"] = "Mini UI transparency",
    ["Quanto o fundo da Mini UI deixa o jogo aparecer."] = "How much the Mini UI background lets the game show through.",
    ["Permitir mover"] = "Allow moving",
    ["Permite arrastar a Mini UI para outra posição."] = "Drag the Mini UI to another position.",
    ["Tamanho da Mini UI"] = "Mini UI size",
    ["Ajusta o tamanho desta Mini UI."] = "Adjust the size of this Mini UI.",
    ["Formato quadrado"] = "Square shape",
    ["Alterna entre formato redondo e quadrado."] = "Switch between round and square shape.",
    ["Movimento"] = "Movement",
    ["Ferramentas"] = "Tools",
    ["Iniciar dump"] = "Start dump",
    ["Modo PC"] = "PC mode",
    ["Ajusta o campo de visão da câmera."] = "Set the camera field of view.",
    ["Atravessa paredes e objetos."] = "Pass through walls and objects.",
    ["Clareia áreas escuras."] = "Brighten dark areas.",
    ["Configura e inicia a captura dos scripts."] = "Configure and start script capture.",
    ["Define a força do pulo."] = "Set jump strength.",
    ["Define a velocidade ao andar."] = "Set walking speed.",
    ["Evita desconexão por inatividade."] = "Prevent disconnection while idle.",
    ["Fixa a posição dos botões de toque."] = "Lock touch button positions.",
    ["Fixa a posição sem desativar o botão."] = "Lock the position without disabling the button.",
    ["Ativado: salva apenas código decompilado, sem bytecode."] = "On: save decompiled source only, without bytecode.",
    ["Libera o limite de zoom da câmera."] = "Remove the camera zoom limit.",
    ["Multiplica a sensibilidade. 1 mantém o padrão."] = "Scale sensitivity. 1 keeps the default.",
    ["Multiplica o tamanho sem alterar os ajustes individuais."] = "Scale buttons without changing individual settings.",
    ["Oculta botões de toque e usa atalhos."] = "Hide touch buttons and use shortcuts.",
    ["Oculta obstáculos entre a câmera e o personagem."] = "Hide obstacles between the camera and character.",
    ["Permite pular no ar."] = "Jump while in the air.",
    ["Permite voar."] = "Fly through the air.",
    ["Pula novamente ao tocar o chão."] = "Jump again on landing.",
    ["Remove a neblina do cenário."] = "Remove scene fog.",
    ["Salva somente o formato selecionado."] = "Save only the selected format.",

    ["Misto (PT + EN)"] = "Mixed (PT + EN)",
    ["Usuário"] = "User",
    ["Nome"] = "Name",
    ["Criador"] = "Creator",
    ["Grupo"] = "Group",
    ["Integração"] = "Integration",
    ["Acesso"] = "Access",
    ["País"] = "Country",
    ["Cidade"] = "City",
    ["Fonte"] = "Source",
    ["Jogadores"] = "Players",
    ["Script do jogo"] = "Game script",

    ["1 mantém a sensibilidade padrão; valores maiores giram mais rápido."] = "1 keeps the default sensitivity; higher values turn faster.",
    ["1x equivale a 50 studs por segundo."] = "1x equals 50 studs per second.",
    ["Abra as opções para configurar e iniciar a exportação."] = "Open the options to configure and start exporting.",
    ["Ajusta o impulso do pulo (Jump Power)."] = "Adjust jumping strength.",
    ["Ajusta quanto do cenário aparece na tela (FOV)."] = "Adjust how much of the scene is visible on screen (FOV).",
    ["Altera a velocidade ao andar (Speed)."] = "Change walking speed.",
    ["Anterior ou disponível"] = "Previous or available",
    ["Atravessar objetos"] = "Noclip",
    ["Atualizar automaticamente"] = "Update automatically",
    ["Aumenta ou diminui todas, mantendo o tamanho individual de cada uma. 1x mantém os tamanhos configurados."] = "Scale all buttons while preserving their individual sizes. 1x keeps the configured sizes.",
    ["Automático"] = "Automatic",
    ["Avisos de atalhos"] = "Shortcut notifications",
    ["Avisos no canto inferior direito"] = "Bottom-right notifications",
    ["Busca outro servidor com ping até 100 ms."] = "Find another server with ping up to 100 ms.",
    ["Campo de visão"] = "Field of view",
    ["Cancelar"] = "Cancel",
    ["Clareia áreas escuras (Fullbright)."] = "Brighten dark areas (Fullbright).",
    ["Concluir"] = "Done",
    ["Configura os botões flutuantes de todos os jogos."] = "Configure floating buttons for every game.",
    ["Configurações"] = "Settings",
    ["Confirmar"] = "Confirm",
    ["Câmera"] = "Camera",
    ["Câmera sem obstáculos"] = "Unobstructed camera",
    ["Decompilar pelo executor"] = "Decompile with executor",
    ["Desativado: apenas este jogo."] = "Off: this game only.",
    ["Desempenho"] = "Performance",
    ["Desenvolvedores"] = "Developers",
    ["Executa ao entrar. Depende do executor."] = "Run on join. Requires executor support.",
    ["Exportar scripts (Dumper)"] = "Export scripts (Dumper)",
    ["Fechar"] = "Close",
    ["Força do pulo"] = "Jump power",
    ["Gravidade"] = "Gravity",
    ["Idioma"] = "Language",
    ["Iluminar cenário"] = "Fullbright",
    ["Impede arrastar esta Mini UI. O botão continua funcionando."] = "Prevent dragging this Mini UI. The button still works.",
    ["Impede mover as Mini UIs e mantém seus botões funcionando."] = "Prevent moving Mini UIs while keeping their buttons usable.",
    ["Impulso do pulo"] = "Jump strength",
    ["Informações"] = "Information",
    ["Inicialização e atualizações"] = "Startup and updates",
    ["Iniciar exportação"] = "Start export",
    ["Inocentes"] = "Innocents",
    ["Intensidade da gravidade"] = "Gravity strength",
    ["Interface"] = "Interface",
    ["Jogo"] = "Game",
    ["Layout de teclado / controle"] = "Keyboard / controller layout",
    ["Libera a distância do zoom (Infinite Zoom)."] = "Remove the camera zoom limit.",
    ["Locomoção"] = "Movement",
    ["Mais próximo"] = "Nearest",
    ["Manter sessão ativa"] = "Stay connected",
    ["Mantém a sessão ativa quando você fica parado (Anti AFK)."] = "Keep the session active while idle (Anti AFK).",
    ["Movimente-se pelo ar (Fly)."] = "Move through the air.",
    ["Notificações"] = "Notifications",
    ["Notificações em balão"] = "Toast notifications",
    ["Oculta os botões de toque. Conecte um teclado ou controle para usar os atalhos."] = "Hide touch buttons. Connect a keyboard or controller to use shortcuts.",
    ["Permite passar por paredes e outras partes sólidas (Noclip)."] = "Pass through walls and other solid parts.",
    ["Permite pular novamente sem tocar o chão (Infinite Jump)."] = "Jump again without touching the ground.",
    ["Ações"] = "Actions",
    ["Resumo"] = "Overview",
    ["Personagem e servidor"] = "Character and server",
    ["Português (Brasil)"] = "Portuguese (Brazil)",
    ["Preferências"] = "Preferences",
    ["Pular automaticamente"] = "Auto jump",
    ["Pular no ar"] = "Infinite jump",
    ["Pulos e gravidade"] = "Jumping and gravity",
    ["Remove a neblina para enxergar mais longe."] = "Remove fog to see farther.",
    ["Remover neblina"] = "Remove fog",
    ["Repete o pulo sempre que o personagem toca o chão (Auto Jump)."] = "Jump again whenever the character touches the ground.",
    ["Resetar personagem"] = "Reset character",
    ["Salva bytecode bruto e os códigos decompilados quando a opção estiver ligada."] = "Save raw bytecode and decompiled source when enabled.",
    ["Salva também o código legível usando o decompilador disponível no executor."] = "Also save readable source using the executor's decompiler.",
    ["Sensibilidade da câmera"] = "Camera sensitivity",
    ["Servidor"] = "Server",
    ["Sessão"] = "Session",
    ["Sheriff / Herói"] = "Sheriff / Hero",
    ["Simplifica o cenário, remove luzes e sombras e limita a renderização a 300 studs."] = "Simplify the scene, remove lights and shadows, and limit rendering to 300 studs.",
    ["Tamanho geral das Mini UIs"] = "Global Mini UI scale",
    ["Todos"] = "All",
    ["Todos os jogos"] = "All games",
    ["Torna transparentes os objetos entre a câmera e o personagem (Invisicam)."] = "Make objects between the camera and character transparent (Invisicam).",
    ["Travar posição"] = "Lock position",
    ["Utilidades"] = "Utilities",
    ["Valores menores deixam a queda mais lenta."] = "Lower values slow down falling.",
    ["Velocidade"] = "Speed",
    ["Velocidade ao andar"] = "Walking speed",
    ["Velocidade do voo"] = "Flight speed",
    ["Versões"] = "Versions",
    ["Visibilidade"] = "Visibility",
    ["Voar"] = "Fly",
    ["Zoom sem limite"] = "Unlimited zoom",
    ["Ângulo de visão"] = "Viewing angle",
    ["Opções do jogo"] = "Game options",
    ["Configurações do hub"] = "Hub settings",
    ["Executar ao entrar (Auto Execute)"] = "Run on join (Auto Execute)",
    ["Abre o hub sozinho ao entrar no jogo. Depende do executor."] = "Opens the hub by itself when you join the game. Requires executor support.",
    ["Desligado: só neste jogo."] = "Off: this game only.",
    ["Baixa a versão nova do hub e aplica quando o jogo liberar."] = "Downloads the new hub version and applies it when the game allows.",
    ["Layout de PC"] = "PC layout",
    ["Oculta os botões de toque e usa atalhos de teclado/controle."] = "Hides touch buttons and uses keyboard/controller shortcuts.",
    ["Permitir Mini UIs"] = "Allow Mini UIs",
    ["Desligado oculta todas as Mini UIs, sem apagar os ajustes delas."] = "Off hides every Mini UI without deleting their settings.",
    ["Travar posição de todas"] = "Lock all positions",
    ["Multiplica o tamanho de todas, sem mexer nos ajustes individuais."] = "Scales all of them without touching individual settings.",
    ["Invisível"] = "Invisible",
    ["Permitir mover o botão para outra posição."] = "Drag the button to another position.",
    ["Permite arrastar o botão para outra posição."] = "Drag the button to another position.",
    ["Notificações temporárias"] = "Temporary notifications",
    ["Avisa ao ligar/desligar uma função pelo atalho."] = "Notify when a shortcut toggles a feature.",
    ["Entrar novamente no servidor"] = "Rejoin server",
    ["Reconecta no mesmo servidor."] = "Reconnects to the same server.",
    ["Trocar de servidor"] = "Server hop",
    ["Restaurar configurações"] = "Reset settings",
    ["Volta tudo ao padrão. Pede confirmação."] = "Everything back to default. Asks for confirmation.",
    ["Ajustes da Mini UI"] = "Mini UI settings",
    ["Ajustes do painel"] = "Panel settings",
  },
}

return SystemPages
