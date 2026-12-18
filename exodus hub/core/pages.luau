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

-- Mini balls declare scaleKey/visibleKey; each scale key gets a generated
-- "<scaleKey>Locked" toggle (default false, registered by bootstrap) placed
-- next to its visibility/scale control, or in the settings mini group when
-- the mini has no row of its own. Same behavior as the old composition.
local function addMiniLocks(pages, minis)
  local locks, captions = {}, {}
  for _, mini in ipairs(minis) do
    if mini.scaleKey then
      locks[mini.scaleKey] = mini.scaleKey .. "Locked"
      captions[mini.scaleKey] = mini.title or mini.label or mini.id
    end
  end
  if next(locks) == nil then
    return
  end
  local emitted = {}
  local function lockControl(scaleKey, parentKey, source, title)
    emitted[scaleKey] = true
    return {
      kind = "toggle",
      title = title or "Travar posição",
      description = "Fixa a posição sem desativar o botão.",
      key = locks[scaleKey],
      parentKey = parentKey,
      parentAction = not parentKey and source.parentAction or nil,
      mobileOnly = source.mobileOnly,
      desktopOnly = source.desktopOnly,
      requiresCapability = source.requiresCapability,
      abilityOnly = source.abilityOnly,
      visibleWhen = source.visibleWhen,
      api = source.api,
    }
  end
  -- Anchor after the visibleKey/scaleKey control, past its disclosure group.
  local parents = {}
  for _, mini in ipairs(minis) do
    if mini.scaleKey and mini.visibleKey then
      parents[mini.scaleKey] = mini.visibleKey
    end
  end
  for _, page in ipairs(pages) do
    for _, section in ipairs(sectionsOf(page)) do
      local anchors, present = {}, {}
      for index, component in ipairs(section.components or {}) do
        present[component.key or component] = true
        if locks[component.key] and not emitted[component.key] and (component.parentKey or component.parentAction) then
          local last = index
          for nextIndex = index + 1, #section.components do
            local sibling = section.components[nextIndex]
            if sibling.parentKey == component.parentKey and sibling.parentAction == component.parentAction then
              last = nextIndex
            end
          end
          anchors[last] = anchors[last] or {}
          anchors[last][#anchors[last] + 1] = component
        end
      end
      local components = {}
      for index, component in ipairs(section.components or {}) do
        components[#components + 1] = component
        for _, source in ipairs(anchors[index] or {}) do
          if not emitted[source.key] then
            components[#components + 1] = lockControl(source.key, source.parentKey, source)
          end
        end
        for scaleKey, visibleKey in pairs(parents) do
          if component.key == visibleKey and not emitted[scaleKey] and not present[scaleKey] then
            components[#components + 1] = lockControl(scaleKey, visibleKey, component)
          end
        end
      end
      section.components = components
    end
  end
  local remaining = {}
  for scaleKey in pairs(locks) do
    if not emitted[scaleKey] then
      remaining[#remaining + 1] = scaleKey
    end
  end
  table.sort(remaining)
  for _, page in ipairs(pages) do
    for _, section in ipairs(sectionsOf(page)) do
      for _, component in ipairs(table.clone(section.components or {})) do
        if component.key == "MiniUIsAllowed" then
          for _, scaleKey in ipairs(remaining) do
            local caption = captions[scaleKey] or scaleKey:gsub("Scale$", "")
            local control = lockControl(scaleKey, component.key, component, "Travar " .. caption)
            control.mobileOnly = true
            section.components[#section.components + 1] = control
          end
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
function Pages.compose(gameOwner, universalOwner, systemApi)
  local pages, minis = {}, {}
  local function annotate(value, api)
    if type(value) == "table" then
      value.api = api
    end
    return value
  end
  local function collectMinis(declaration, api)
    for _, mini in ipairs(declaration.minis or declaration.miniBalls or {}) do
      minis[#minis + 1] = annotate(copy(mini), api)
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
  for _, page in ipairs(pages) do
    for _, section in ipairs(sectionsOf(page)) do
      section.api = section.api or page.api
      for _, component in ipairs(section.components or {}) do
        component.api = component.api or section.api
      end
    end
  end
  addMiniLocks(pages, minis)
  return pages, minis
end

return Pages
