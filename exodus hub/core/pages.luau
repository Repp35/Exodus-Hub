-- [[ pages ]]
-- System pages (Universal host, Configurações, Informações) in the same
-- declarative format games use, plus page composition and the mini-ball
-- lock controls generated from minis declarations. All system config keys
-- and defaults that used to live in core presentation/services live here.
--!optimize 2

local Pages = {}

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
Pages.system = {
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
            { kind = "toggle", title = "Jogo", key = "AutoSaveGame", parentKey = "AutoSave" },
            { kind = "toggle", title = "Configurações", key = "AutoSaveConfig", parentKey = "AutoSave" },
            { kind = "toggle", title = "Universal", key = "AutoSaveUniversal", parentKey = "AutoSave" },
          },
        },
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
            {
              kind = "toggle",
              title = "Mini UIs permitidas",
              key = "MiniUIsAllowed",
              description = "Oculta todas as Mini UIs sem alterar suas configurações.",
            },
            {
              kind = "toggle",
              title = "Travar posição",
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
              description = "Multiplica o tamanho sem alterar os ajustes individuais.",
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
              title = "Rejoin",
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
              title = "Server Hop",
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
              title = "Reset settings",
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
        {
          title = "Resumo",
          components = {
            readout("session"),
            readout("game"),
            readout("server"),
            readout("versions"),
            readout("developers"),
          },
        },
      },
    },
  },
}

-- Header shortcut buttons, as before: information and settings.
Pages.headerButtons = {
  { id = "information", page = "information", icon = "information" },
  { id = "config", page = "config", icon = "settings" },
}

-- Saved-config migration for renamed system keys (runs on every load).
function Pages.migrate(data)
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

-- Translation catalog carried over from the old hub translations;
-- game/universal declarations may add their own `translations` tables.
Pages.translations = {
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
  },
}

-- Joined components: a host component may declare
-- with = { { kind = "color", key = ..., default = ... }, ... } compact
-- parts inside its card (contract and compatible kinds in ui/kit).
-- Composition ---------------------------------------------------------------
local function copy(value)
  if type(value) ~= "table" then
    return value
  end
  local result = {}
  for key, item in pairs(value) do
    result[key] = copy(item)
  end
  return result
end
Pages.copy = copy

local function sectionsOf(page)
  local sections = table.clone(page.sections or {})
  for _, block in ipairs(page.blocks or {}) do
    for _, section in ipairs(block.sections or {}) do
      sections[#sections + 1] = section
    end
  end
  return sections
end

-- Every mini gets invisible/movable config keys: declared ones are kept
-- (e.g. MM2 ManualShootMurderInvisible), absent ones are derived from the
-- sanitized id/prefix. Bootstrap registers the generated defaults
-- (invisible=false, movable=true) before the schema is built; composition
-- and floating derive the same names, so the keys always agree.
local function miniKeyBase(mini)
  local base = tostring(mini.id or mini.prefix or ""):gsub("[^%w_]", "")
  return base ~= "" and base or "Mini"
end
Pages.miniKeyBase = miniKeyBase

function Pages.deriveMiniKeys(mini)
  if type(mini) ~= "table" then
    return mini
  end
  local base = miniKeyBase(mini)
  if type(mini.invisibleKey) ~= "string" or mini.invisibleKey == "" then
    mini.invisibleKey = base .. "MiniInvisible"
  end
  if type(mini.movableKey) ~= "string" or mini.movableKey == "" then
    mini.movableKey = base .. "MiniMovable"
  end
  if type(mini.transparencyKey) ~= "string" or mini.transparencyKey == "" then
    mini.transparencyKey = base .. "MiniTransparency"
  end
  return mini
end

local function miniLockKey(mini)
  return mini.lockKey or mini.scaleKey and mini.scaleKey .. "Locked" or nil
end
Pages.miniLockKey = miniLockKey

-- Flattened view of one page's components (inline children included),
-- mirroring ui/pages identity/parent rules, for composition decisions.
local function identityOf(component)
  local identity = component.key
    or component.kind == "group" and component.id and "group:" .. component.id
    or type(component.action) == "string" and "action:" .. component.action
    or component.id and "group:" .. component.id
  return identity or nil
end
local function parentIdentityOf(component)
  local parent = component.parentKey or component.parentId and "group:" .. component.parentId or component.parentAction and "action:" .. component.parentAction
  return parent or nil
end
local function pageEntries(page)
  local entries = {}
  for _, section in ipairs(sectionsOf(page)) do
    local function walk(components, inlineParent, topIndex)
      for index, component in ipairs(components or {}) do
        local explicitParent = parentIdentityOf(component)
        local entry = {
          component = component,
          section = section,
          topIndex = topIndex or index,
          inlineParent = inlineParent,
          identity = identityOf(component),
          parentIdentity = explicitParent or inlineParent and inlineParent.identity or nil,
          order = #entries + 1,
        }
        entries[#entries + 1] = entry
        if component.children then
          walk(component.children, entry, entry.topIndex)
        end
      end
    end
    walk(section.components, nil, nil)
  end
  local byIdentity = {}
  for _, entry in ipairs(entries) do
    if entry.identity and not byIdentity[entry.identity] then
      byIdentity[entry.identity] = entry
    end
  end
  for _, entry in ipairs(entries) do
    if entry.parentIdentity then
      entry.parent = byIdentity[entry.parentIdentity]
    end
  end
  return entries
end
local function isDescendant(entry, owner)
  local current = entry.parent
  while current do
    if current == owner then
      return true
    end
    current = current.parent
  end
  return false
end
-- Top-level entry (in its section list) containing the owner's last
-- descendant, so inserting after it lands past the whole subtree.
local function lastDescendantSlot(entries, owner)
  local last = owner
  for _, entry in ipairs(entries) do
    if entry.order > last.order and isDescendant(entry, owner) then
      last = entry
    end
  end
  while last.inlineParent do
    last = last.inlineParent
  end
  return last
end
local function combineVisibleWhen(first, second)
  if first == nil or first == second then
    return second or first
  end
  if second == nil then
    return first
  end
  return function(api)
    local function check(value)
      if type(value) == "function" then
        return value(api) == true
      end
      return type(value) == "string" and api ~= nil and api.config ~= nil and api.config.get(value) == true
    end
    return check(first) and check(second)
  end
end
-- Restrictions a generated mini control inherits from the mini/its owner.
local function inheritRestrictions(control, mini, owner)
  control.mobileOnly = mini.mobileOnly or owner.mobileOnly or nil
  control.desktopOnly = mini.desktopOnly or owner.desktopOnly or nil
  control.abilityOnly = mini.abilityOnly or owner.abilityOnly or nil
  control.requiresCapability = mini.requiresCapability or owner.requiresCapability
  control.visibleWhen = combineVisibleWhen(mini.visibleWhen, owner.visibleWhen)
  control.api = mini.api or owner.api
  return control
end

-- Native mini controls that are not declared anywhere on the page yet, in
-- display order. Panel minis have no square shape to configure.
local function nativeMiniControls(mini, owner, declared)
  local controls = {}
  local function add(control)
    if control.key and not declared[control.key] then
      declared[control.key] = true
      controls[#controls + 1] = inheritRestrictions(control, mini, owner)
    end
  end
  if mini.visibleKey and owner.key ~= mini.visibleKey then
    add({ kind = "toggle", title = "Mostrar Mini UI", description = "Mostra o botão flutuante.", key = mini.visibleKey, default = mini.visibleDefault == true })
  end
  add({
    kind = "toggle",
    title = "Mini UI invisível",
    description = "O botão some, mas continua clicável no mesmo lugar.",
    key = mini.invisibleKey,
    default = false,
  })
  add({
    kind = "slider",
    title = "Transparência da Mini UI",
    description = "Quanto o fundo da Mini UI deixa o jogo aparecer.",
    key = mini.transparencyKey,
    default = 0,
    min = 0,
    max = 0.9,
    step = 0.05,
    increment = 0.05,
    valueName = "",
  })
  add({
    kind = "toggle",
    title = "Permitir mover",
    description = "Permite arrastar a Mini UI para outra posição.",
    key = mini.movableKey,
    default = true,
  })
  add({ kind = "toggle", title = "Travar posição", description = "Fixa a posição sem desativar o botão.", key = miniLockKey(mini), default = false })
  if mini.scaleKey then
    add({
      kind = "slider",
      title = "Tamanho da Mini UI",
      description = "Ajusta o tamanho desta Mini UI.",
      key = mini.scaleKey,
      default = mini.scaleDefault or 1,
      min = 0.5,
      max = 2,
      step = 0.05,
      increment = 0.05,
      valueName = "x",
    })
  end
  if mini.squareKey and not mini.panel then
    add({
      kind = "toggle",
      title = "Formato quadrado",
      description = "Alterna entre formato redondo e quadrado.",
      key = mini.squareKey,
      default = mini.squareDefault ~= false,
    })
  end
  return controls
end

-- The component that owns a mini: its visibleKey control, else the
-- key/option control, else the action control, else the parent of an
-- already-declared native control (panel minis whose scale row hangs off
-- the action toggle). Returns page, entries, owner entry.
local function findMiniOwner(pages, mini)
  local nativeKeys = {}
  for _, key in ipairs({ mini.scaleKey, mini.invisibleKey, mini.squareKey, miniLockKey(mini), mini.visibleKey, mini.transparencyKey }) do
    if key then
      nativeKeys[#nativeKeys + 1] = key
    end
  end
  local matchers = {
    function(component)
      return mini.visibleKey ~= nil and component.key == mini.visibleKey
    end,
    function(component)
      return component.key ~= nil and (component.key == mini.key or component.key == mini.option)
    end,
    function(component)
      return type(mini.action) == "string" and component.action == mini.action
    end,
  }
  for _, matches in ipairs(matchers) do
    for _, page in ipairs(pages) do
      local entries = pageEntries(page)
      for _, entry in ipairs(entries) do
        if matches(entry.component) then
          return page, entries, entry
        end
      end
    end
  end
  for _, key in ipairs(nativeKeys) do
    for _, page in ipairs(pages) do
      local entries = pageEntries(page)
      for _, entry in ipairs(entries) do
        local parent = entry.parent
        if entry.component.key == key and parent and not (parent.component.kind == "group" and tostring(parent.component.id):sub(1, 8) == "mini-ui-") then
          return page, entries, parent
        end
      end
    end
  end
  return nil
end

-- When the owner already has disclosure children, the native mini
-- controls that nobody declared join as a "Mini UI" group that is the
-- owner's LAST child. Owners without children keep the old behavior
-- (addMiniLocks below, no group). Exception: an undeclared mini
-- visibility toggle is an always-visible companion of the feature it
-- serves, not fine tuning of the owner, so for a top-level owner it
-- is generated as a section child immediately below the owner --
-- before the owner's other companions and before any other option,
-- never after another option's subtree or at the end of the section
-- (same shape as a declared "Mini X UI" toggle) -- and the group
-- hangs off it instead. The owner's collapsible children render
-- inside the owner, above the mini toggle.
local function addMiniGroups(pages, minis)
  for _, mini in ipairs(minis) do
    Pages.deriveMiniKeys(mini)
    local page, entries, owner = findMiniOwner(pages, mini)
    if owner then
      local hasChildren, hasSectionChildren = false, false
      for _, entry in ipairs(entries) do
        if entry.parent == owner then
          hasChildren = true
          if not entry.inlineParent then
            hasSectionChildren = true
          end
        end
      end
      if hasChildren then
        local declared, ids = {}, {}
        for _, entry in ipairs(entries) do
          if entry.component.key then
            declared[entry.component.key] = true
          end
          if entry.component.id then
            ids[entry.component.id] = true
          end
        end
        local controls = nativeMiniControls(mini, owner.component, declared)
        local visibleControl
        if hasSectionChildren and not owner.inlineParent and not owner.parent then
          for index, control in ipairs(controls) do
            if mini.visibleKey and control.key == mini.visibleKey then
              visibleControl = table.remove(controls, index)
              visibleControl.sectionChild = true
              break
            end
          end
        end
        if visibleControl or #controls > 0 then
          local group
          if #controls > 0 then
            local id, suffix = "mini-ui-" .. miniKeyBase(mini), 2
            while ids[id] do
              id = "mini-ui-" .. miniKeyBase(mini) .. "-" .. suffix
              suffix += 1
            end
            group = inheritRestrictions({
              kind = "group",
              id = id,
              title = "Mini UI",
              description = "Botão flutuante desta função.",
              children = controls,
            }, mini, owner.component)
          end
          if group and not visibleControl and not hasSectionChildren and owner.component.children and #owner.component.children > 0 then
            owner.component.children[#owner.component.children + 1] = group
          else
            if group then
              local component = owner.component
              if visibleControl then
                group.parentKey = mini.visibleKey
              elseif component.key then
                group.parentKey = component.key
              elseif component.kind == "group" and component.id then
                group.parentId = component.id
              elseif type(component.action) == "string" then
                group.parentAction = component.action
              elseif component.id then
                group.parentId = component.id
              end
            end
            -- A generated mini toggle goes right after its owner;
            -- only the group-only shape (mini toggle already
            -- declared, group collapses inside it) waits for the
            -- owner's last descendant so it stays the last child.
            local slot = visibleControl and owner or lastDescendantSlot(entries, owner)
            local insertAt = slot.topIndex + 1
            if visibleControl then
              table.insert(slot.section.components, insertAt, visibleControl)
              insertAt += 1
            end
            if group then
              table.insert(slot.section.components, insertAt, group)
            end
          end
        end
      end
    end
  end
end

-- Mini balls declare scaleKey/visibleKey; each lock key gets a generated
-- toggle (default false, registered by bootstrap) when no declaration and
-- no Mini UI group already provides it: next to its scale/visibility
-- control, or in the settings mini group when the mini has no row of its
-- own. Declared lock toggles are never duplicated.
local function addMiniLocks(pages, minis)
  local declared = {}
  for _, page in ipairs(pages) do
    for _, entry in ipairs(pageEntries(page)) do
      if entry.component.key then
        declared[entry.component.key] = true
      end
    end
  end
  local remaining = {}
  for _, mini in ipairs(minis) do
    local lockKey = miniLockKey(mini)
    if lockKey and not declared[lockKey] then
      local inserted = false
      for _, page in ipairs(pages) do
        if inserted then
          break
        end
        local entries = pageEntries(page)
        local scaleEntry, visibleEntry
        for _, entry in ipairs(entries) do
          if mini.scaleKey and entry.component.key == mini.scaleKey and entry.parent then
            scaleEntry = scaleEntry or entry
          end
          if mini.visibleKey and entry.component.key == mini.visibleKey then
            visibleEntry = visibleEntry or entry
          end
        end
        local anchor, parentFields
        if scaleEntry then
          anchor = scaleEntry.parent
          parentFields = {
            parentKey = scaleEntry.component.parentKey,
            parentId = scaleEntry.component.parentId,
            parentAction = scaleEntry.component.parentAction,
          }
        elseif visibleEntry then
          anchor = visibleEntry
          parentFields = { parentKey = mini.visibleKey }
        end
        if anchor then
          local control = inheritRestrictions({
            kind = "toggle",
            title = "Travar posição",
            description = "Fixa a posição sem desativar o botão.",
            key = lockKey,
            default = false,
          }, mini, anchor.component)
          for field, value in pairs(parentFields) do
            control[field] = value
          end
          local slot = lastDescendantSlot(entries, anchor)
          table.insert(slot.section.components, slot.topIndex + 1, control)
          inserted = true
        end
      end
      if inserted then
        declared[lockKey] = true
      else
        remaining[#remaining + 1] = mini
      end
    end
  end
  table.sort(remaining, function(a, b)
    return miniLockKey(a) < miniLockKey(b)
  end)
  for _, page in ipairs(pages) do
    for _, section in ipairs(sectionsOf(page)) do
      for _, component in ipairs(table.clone(section.components or {})) do
        if component.key == "MiniUIsAllowed" then
          for _, mini in ipairs(remaining) do
            local caption = mini.title or mini.label or mini.id or mini.prefix or miniLockKey(mini):gsub("Locked$", "")
            local control = inheritRestrictions({
              kind = "toggle",
              title = "Travar " .. caption,
              description = "Fixa a posição sem desativar o botão.",
              key = miniLockKey(mini),
              default = false,
              parentKey = component.key,
              mobileOnly = true,
            }, mini, component)
            control.mobileOnly = true
            section.components[#section.components + 1] = control
          end
          remaining = {}
        end
      end
    end
  end
end

-- gameOwner/universalOwner: { declaration, api } or nil (universal is a
-- game like any other, always present). Game pages first (declaration
-- order), then Universal (universal sections
-- + game additions), Configurações, Informações. Each page/section/
-- component/mini is annotated with its owner's api for the UI to call
-- action/onChange/text/visibleWhen with the right capabilities.
-- The hub organization tree: hub -> pages -> blocks -> sections ->
-- components, derived from the declarations on every compose. It exists
-- whether or not anything draws it: indent, cascade order and the
-- optional tree guides all read this one structure.
-- OWNER RULE: hierarchy is visual/structural organization ONLY, never
-- a functional dependency. Turning a parent off (its value, or
-- enabled=false) does not turn off, lock, dim or hide its children;
-- every child stays editable and its value counts. Collapsing via
-- the ^ is screen organization; a declaration's own enabled/locked
-- apply to itself (locked without lockedChildren only keeps the
-- disclosure shut). The child model: a normal child and a section
-- child are both children of what is above them, with the same
-- visual; the only difference is that the section child is always
-- visible while the normal child collapses under the parent's ^.
-- Normal child = disclosure (parentKey/parentId/parentAction or
-- inline children: grouped under the parent's ^, shown/hidden only
-- by that collapse) -- fine tuning that may be tucked away. Section
-- child (`sectionChild = true`) = always-visible child, placed
-- right after what it serves: the option immediately above, or the
-- whole group/section above when it serves the set rather than one
-- option (its parent may be the conjunto). Position is the
-- meaning, so a section child never sits after an unrelated option:
-- it reads as a child of whatever is above it. The choice between
-- the two is only "always visible, or may it collapse?": important
-- companions (e.g. a feature's Mini UI toggle) stay visible right
-- below their owner; fine tuning collapses. (`under = "<key>"` is
-- the older always-visible form with an explicit parent key.) Each
-- definition is annotated with `hierarchy` (level, indent, relation,
-- parent identity, order, sibling position, guide state) so the UI
-- never recomputes parentage. `under` and parent* are mutually
-- exclusive; validation rejects the combination.
local function blocksOf(page)
  local result = {}
  if not page.blocks or #(page.sections or {}) > 0 then
    result[1] = page
  end
  for _, block in ipairs(page.blocks or {}) do
    result[#result + 1] = block
  end
  return result
end

function Pages.tree(pages)
  local order = 0
  local function node(kind, definition, parent, relation)
    order += 1
    local result = {
      kind = kind,
      definition = definition,
      parent = parent,
      children = {},
      relation = relation or kind,
      depth = parent and parent.depth + 1 or 0,
      order = order,
      identity = definition and identityOf(definition) or nil,
    }
    if parent then
      parent.children[#parent.children + 1] = result
    end
    return result
  end
  local root = node("hub", nil, nil, "root")
  for _, page in ipairs(pages or {}) do
    local pageNode = node("page", page, root)
    page.hierarchy = { level = 0, indent = 0, relation = "page", order = pageNode.order }
    for blockIndex, block in ipairs(blocksOf(page)) do
      local blockNode = node("block", block, pageNode)
      for sectionIndex, section in ipairs(block.sections or {}) do
        local sectionNode = node("section", section, blockNode)
        section.hierarchy = { level = 0, indent = 0, relation = "section", order = sectionNode.order }
        -- Flatten inline children, mirroring ui/pages.
        local flat = {}
        local function walk(components, inlineParent, path)
          for index, component in ipairs(components or {}) do
            local entry = { component = component, inlineParent = inlineParent }
            flat[#flat + 1] = entry
            if component.children and #component.children > 0 then
              if not identityOf(component) then
                component.id = page.id .. ":s" .. sectionIndex .. path .. "." .. index
              end
              walk(component.children, entry, path .. "." .. index)
            end
          end
        end
        walk(section.components, nil, "")
        local byIdentity = {}
        for _, entry in ipairs(flat) do
          local identity = identityOf(entry.component)
          entry.identity = identity
          if identity and not byIdentity[identity] then
            byIdentity[identity] = entry
          end
        end
        for _, entry in ipairs(flat) do
          local component = entry.component
          local disclosureParent = parentIdentityOf(component) or entry.inlineParent and entry.inlineParent.identity or nil
          if disclosureParent then
            entry.relation, entry.parentEntry = "disclosure", byIdentity[disclosureParent]
          elseif type(component.under) == "string" then
            entry.relation, entry.parentEntry = "under", byIdentity[component.under]
          elseif component.sectionChild == true then
            entry.relation, entry.parentEntry = "sectionChild", nil
          else
            entry.relation = "component"
          end
        end
        local function levelOf(entry, seen)
          if entry.level then
            return entry.level
          end
          if not entry.parentEntry or seen[entry] then
            entry.level = entry.relation == "component" and 0 or 1
            return entry.level
          end
          seen[entry] = true
          entry.level = math.min(8, levelOf(entry.parentEntry, seen) + 1)
          return entry.level
        end
        local function indentOf(entry, seen)
          if entry.indent then
            return entry.indent
          end
          if entry.relation == "sectionChild" then
            entry.indent = 1
            return entry.indent
          end
          if entry.relation ~= "under" or seen[entry] then
            entry.indent = entry.parentEntry and indentOf(entry.parentEntry, seen) or 0
            if entry.relation == "under" then
              entry.indent += 1
            end
            return entry.indent
          end
          seen[entry] = true
          entry.indent = indentOf(entry.parentEntry, seen) + 1
          return entry.indent
        end
        for _, entry in ipairs(flat) do
          levelOf(entry, {})
          indentOf(entry, {})
        end
        -- Sibling position among same-parent, same-relation children.
        local siblingGroups = {}
        for _, entry in ipairs(flat) do
          local groupKey = tostring(entry.parentEntry) .. "/" .. entry.relation
          siblingGroups[groupKey] = siblingGroups[groupKey] or {}
          local group = siblingGroups[groupKey]
          group[#group + 1] = entry
          entry.siblingIndex = #group
        end
        for _, group in pairs(siblingGroups) do
          for _, entry in ipairs(group) do
            entry.siblingCount = #group
            entry.isLast = entry.siblingIndex == #group
          end
        end
        for _, entry in ipairs(flat) do
          local parentNode = entry.parentEntry and entry.parentEntry.node or sectionNode
          entry.node = node("component", entry.component, parentNode, entry.relation)
          entry.node.level, entry.node.indent = entry.level, entry.indent
          -- Guide state per indent level: whether that ancestor is the
          -- last of its siblings (its vertical line stops at the branch).
          local guides, current = {}, entry
          while current and current.relation == "under" do
            guides[current.indent] = current.isLast == true
            current = current.parentEntry
          end
          entry.component.hierarchy = {
            level = entry.level,
            indent = entry.indent,
            relation = entry.relation,
            parent = entry.parentEntry and entry.parentEntry.identity or entry.component.under,
            order = entry.node.order,
            siblingIndex = entry.siblingIndex,
            siblingCount = entry.siblingCount,
            isLast = entry.isLast == true,
            guides = guides,
          }
        end
      end
    end
  end
  root.byIdentity = {}
  local function index(current)
    if current.identity and not root.byIdentity[current.identity] then
      root.byIdentity[current.identity] = current
    end
    for _, child in ipairs(current.children) do
      index(child)
    end
  end
  index(root)
  return root
end

function Pages.compose(gameOwner, universalOwner, systemApi)
  local yieldWork = systemApi and systemApi.yieldWork or function() end
  local pages, minis = {}, {}
  local function annotate(value, api)
    if type(value) == "table" then
      value.api = api
    end
    return value
  end
  local function collectMinis(declaration, api)
    for _, mini in ipairs(declaration.minis or declaration.miniBalls or {}) do
      minis[#minis + 1] = annotate(Pages.deriveMiniKeys(copy(mini)), api)
    end
  end

  local universalSections, additions = {}, {}
  if universalOwner then
    local declaration, api = universalOwner.declaration, universalOwner.api
    collectMinis(declaration, api)
    for _, section in ipairs(declaration.sections or {}) do
      universalSections[#universalSections + 1] = annotate(copy(section), api)
    end
    for _, page in ipairs(declaration.pages or {}) do
      if page.id == "indeed" then
        for _, section in ipairs(page.sections or {}) do
          universalSections[#universalSections + 1] = annotate(copy(section), api)
        end
      else
        pages[#pages + 1] = annotate(copy(page), api)
      end
    end
  end
  if gameOwner then
    local declaration = gameOwner.declaration
    collectMinis(declaration, gameOwner.api)
    local gamePages = {}
    for _, page in ipairs(declaration.pages or {}) do
      gamePages[#gamePages + 1] = annotate(copy(page), gameOwner.api)
    end
    for index = #gamePages, 1, -1 do
      table.insert(pages, 1, gamePages[index])
    end
    for _, section in ipairs(declaration.sections or {}) do
      additions[#additions + 1] = annotate(copy(section), gameOwner.api)
    end
    for _, addition in ipairs(declaration.additions or {}) do
      assert(addition.page == nil or addition.page == "indeed", "Only universal extensions are supported")
      additions[#additions + 1] =
        annotate({ title = addition.sectionTitle or addition.title, column = 1, components = copy(addition.components or {}) }, gameOwner.api)
    end
  end

  local seen = {}
  for _, page in ipairs(pages) do
    assert(page.id and not seen[page.id], "Duplicate page: " .. tostring(page.id))
    seen[page.id] = true
  end
  for _, page in ipairs(Pages.system.pages) do
    assert(not seen[page.id], "Duplicate page: " .. tostring(page.id))
    seen[page.id] = true
    local composed = annotate(copy(page), systemApi)
    if composed.id == "indeed" then
      composed.sections = universalSections
      for _, section in ipairs(additions) do
        composed.sections[#composed.sections + 1] = section
      end
    end
    pages[#pages + 1] = composed
  end
  -- Annotate nested sections/components with the page owner's api.
  local function annotateComponents(components, api)
    for _, component in ipairs(components or {}) do
      component.api = component.api or api
      annotateComponents(component.children, component.api)
      annotateComponents(component.with, component.api)
    end
  end
  for _, page in ipairs(pages) do
    for _, section in ipairs(sectionsOf(page)) do
      section.api = section.api or page.api
      annotateComponents(section.components, section.api)
    end
  end
  yieldWork()
  addMiniGroups(pages, minis)
  yieldWork()
  addMiniLocks(pages, minis)
  yieldWork()
  -- The organization tree is built last, over the final declarations
  -- (generated mini groups included), and always exists.
  local tree = Pages.tree(pages)
  return pages, minis, tree
end

return Pages
