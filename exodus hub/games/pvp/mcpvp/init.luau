--!optimize 2
-- Kit PvP (MCPvP): declaração + runtime. Módulos ao lado; deps.luau monta o
-- objeto de dependências que os módulos esperam a partir da api pública.
local declaration = {
  title = "Kit PvP",
  places = { 75260404327641 },
  universes = { 10774244015 },
  version = "3.2.8",
  access = "private",
}
local defaults = {
  MCAimLock = true,
  MCAimAssist = true,
  MCAutoPotion = true,
  MCAutoStrength = true,
  MCAutoSpeed = true,
  MCAutoEscape = true,
  MCAutoCrit = true,
  MCAutoSword = true,
  MCAutoMace = false,
  MCAutoPearl = true,
  MCAutoRefill = true,
  MCAutoTotem = true,
  MCTotemNoInventory = false,
  MCSpearReturnMace = true,
  MCSpearMaceKind = "Anterior",
  MCSpearAdjust = true,
  MCSpearAuto = false,
  MCAutoOrganize = false,
  MCOrganizeMace = "Wind Burst",
  MCMaceCombo = true,
}
local schema = {}
local miniBalls = {
  {
    title = "Comer maçã",
    label = "MAÇÃ",
    action = "onEatApple",
    prefix = "MCEatAppleBall",
    description = "Come uma maçã e volta ao item anterior. Toque novamente para cancelar.",
  },
  { title = "Mace automática", label = "MACE", key = "MCAutoMace", prefix = "MCMaceBall" },
  { title = "Trava de mira", label = "TRAVA", key = "MCAimLock", prefix = "MCAimLockBall" },
  { title = "Assistência de mira", label = "MIRA", key = "MCAimAssist", prefix = "MCAimAssistBall" },
  { title = "Ataque automático", label = "ATAQUE", key = "MCAutoSword", prefix = "MCSwordBall" },
  { title = "Crítico automático", label = "CRÍTICO", key = "MCAutoCrit", prefix = "MCCritBall" },
  { title = "Poções automáticas", label = "POÇÕES", key = "MCAutoPotion", prefix = "MCStrengthBall" },
  { title = "Fuga automática", label = "FUGA", key = "MCAutoEscape", prefix = "MCEscapeBall" },
  { title = "Pérola automática", label = "PÉROLA", key = "MCAutoPearl", prefix = "MCPearlBall" },
  { title = "Totem automático", label = "TOTEM", key = "MCAutoTotem", prefix = "MCTotemBall" },
  { title = "Reposição automática", label = "REPOR", key = "MCAutoRefill", prefix = "MCRefillBall" },
  {
    title = "Impulso de lança",
    label = "LANÇA",
    action = "onSpearLunge",
    prefix = "MCSpearBall",
    description = "Usa Lunge na direção horizontal da sua mira.",
  },
  { title = "Vento no pé", label = "VENTO", action = "onWindFeet", prefix = "MCWindFeetBall", description = "Lança uma Carga de Vento no pé por toque." },
  {
    title = "Picareta",
    label = "PICARETA",
    action = "onBreakBlock",
    prefix = "MCBreakBlockBall",
    description = "Quebra um bloco com a picareta e volta ao item anterior.",
  },
  {
    title = "Lançar pérola",
    label = "LANÇAR\nPÉROLA",
    action = "onThrowPearl",
    prefix = "MCThrowPearlBall",
    description = "Lança uma pérola na direção da mira.",
  },
  {
    title = "Perseguir oponente",
    label = "PERSEGUIR",
    action = "onPursue",
    prefix = "MCPursuitBall",
    description = "Lança uma única pérola por toque para se aproximar do último oponente.",
  },
  {
    title = "Encerrar PvP",
    label = "ENCERRAR\nPVP",
    action = "onStopPvP",
    prefix = "MCStopPvPBall",
    description = "Encerra o combate e cancela as ações automáticas em andamento.",
  },
}
for _, mini in ipairs(miniBalls) do
  mini.mobileOnly = true
  mini.ability = mini.key or mini.action
  mini.defaultVisible = false
  mini.textSize = 14
  if
    mini.action == "onThrowPearl"
    or mini.action == "onPursue"
    or mini.action == "onWindFeet"
    or mini.action == "onSpearLunge"
    or mini.action == "onBreakBlock"
  then
    mini.offColor, mini.pulse = "accent", true
  end
  mini.id = mini.prefix
  mini.visibleKey = mini.prefix .. "Visible"
  -- Old defaults were saved as true without a manual opt-in.
  if mini.prefix == "MCEatAppleBall" or mini.prefix == "MCSpearBall" then
    mini.visibleKey = mini.prefix .. "ManualVisible"
  end
  mini.xKey, mini.yKey = mini.prefix .. "X", mini.prefix .. "Y"
  mini.scaleKey, mini.squareKey = mini.prefix .. "Scale", mini.prefix .. "Square"
end
local definition = {
  miniOccluder = { screen = "VoxelPackHUD", panel = "Inventory" },
  minis = miniBalls,
  pages = {
    {
      id = "mcpvp",
      title = "Kit PvP",
      columns = 2,
      sections = {
        {
          title = "Espada e críticos",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Ataque automático",
              key = "MCAutoSword",
              description = "Continua o PvP iniciado por você e ataca no alcance da arma sem esperar a câmera virar.",
            },
            {
              kind = "toggle",
              title = "Crítico automático",
              key = "MCAutoCrit",
              description = "Tenta críticos nos ataques automáticos e manuais.",
            },
          },
        },
        {
          title = "Mace",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Mace automática",
              key = "MCAutoMace",
              description = "Golpeia na queda e mantém a elytra equipada.",
            },
            {
              kind = "toggle",
              title = "Combinar duas maces",
              key = "MCMaceCombo",
              sectionChild = true,
              description = "Tenta Breach e depois Wind Burst na mesma queda, inclusive com a outra mace no inventário.",
            },
          },
        },
        {
          title = "Mira",
          column = 2,
          components = {
            {
              kind = "toggle",
              title = "Trava de mira",
              key = "MCAimLock",
              description = "Mantém a mira no oponente próximo do PvP.",
            },
            {
              kind = "toggle",
              title = "Assistência de mira",
              key = "MCAimAssist",
              description = "Ajuda a mirar apenas no oponente próximo do PvP, respeitando sua câmera.",
            },
          },
        },
        {
          title = "Controle do combate",
          column = 2,
          components = {
            {
              kind = "toggle",
              title = "Mini UI Picareta",
              key = "MCBreakBlockBallVisible",
              mobileOnly = true,
              description = "Quebra um bloco com a picareta e volta ao item anterior.",
            },
            {
              kind = "keybind",
              title = "Encerrar PvP",
              action = "onStopPvP",
              key = "onStopPvPKeybind",
              shortcutKey = "onStopPvPKeybind",
              desktopOnly = true,
            },
          },
        },
      },
    },
    {
      id = "mcpvp-survival",
      title = "Sobrevivência",
      columns = 2,
      sections = {
        {
          title = "Recuperação, efeitos e fuga",
          column = 1,
          components = {
            {
              title = "Comer maçã",
              action = "onEatApple",
              key = "onEatAppleKeybind",
              shortcutKey = "onEatAppleKeybind",
              desktopOnly = true,
              description = "Come uma maçã e volta ao item anterior. Toque novamente para cancelar.",
              kind = "keybind",
            },
            {
              kind = "toggle",
              title = "Poções automáticas",
              key = "MCAutoPotion",
              description = "Reaplica as poções escolhidas quando o efeito acaba.",
            },
            {
              kind = "toggle",
              title = "Força",
              key = "MCAutoStrength",
              parentKey = "MCAutoPotion",
              description = "Joga uma poção de força no seu pé.",
            },
            {
              kind = "toggle",
              title = "Velocidade",
              key = "MCAutoSpeed",
              parentKey = "MCAutoPotion",
              description = "Joga uma poção de velocidade no seu pé.",
            },
            {
              kind = "toggle",
              title = "Fuga automática",
              key = "MCAutoEscape",
              description = "Usa pérola ou caminhada com pouca vida apenas se não houver nenhum totem.",
            },
          },
        },
        {
          title = "Inventário",
          column = 2,
          components = {
            {
              kind = "toggle",
              title = "Auto organizar",
              key = "MCAutoOrganize",
              description = "Aplica o padrão do kit uma vez por sessão. Desligue e ligue para repetir.",
            },
            {
              kind = "dropdown",
              title = "Mace na hotbar",
              key = "MCOrganizeMace",
              parentKey = "MCAutoOrganize",
              options = {
                { value = "Wind Burst", label = "Wind Burst" },
                { value = "Breach", label = "Invasão (Breach)" },
              },
              description = "Escolhe a mace principal e troca a outra para a reserva.",
            },
            {
              kind = "toggle",
              title = "Totem automático",
              key = "MCAutoTotem",
              description = "Mantém um totem na segunda mão.",
            },
            { kind = "toggle", title = "Trocar sem abrir inventário", key = "MCTotemNoInventory", parentKey = "MCAutoTotem" },
            {
              kind = "toggle",
              title = "Reposição automática",
              key = "MCAutoRefill",
              description = "Repõe itens na mesma posição da barra rápida.",
            },
          },
        },
      },
    },
    {
      id = "mcpvp-mobility",
      title = "Mobilidade",
      columns = 2,
      sections = {
        {
          title = "Pérolas",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Pérola automática",
              key = "MCAutoPearl",
              description = "Mira no oponente e só lança se, ao errar, você ainda puder acertá-lo após cair.",
            },
            {
              kind = "keybind",
              title = "Lançar pérola",
              action = "onThrowPearl",
              key = "onThrowPearlKeybind",
              shortcutKey = "onThrowPearlKeybind",
              desktopOnly = true,
              description = "Lança na direção da mira.",
            },
            {
              kind = "keybind",
              title = "Perseguir oponente",
              action = "onPursue",
              key = "onPursueKeybind",
              shortcutKey = "onPursueKeybind",
              desktopOnly = true,
              description = "Lança uma única pérola por toque para se aproximar do último oponente.",
            },
          },
        },
        {
          title = "Lança e vento",
          column = 2,
          components = {
            {
              kind = "keybind",
              title = "Impulso de lança",
              action = "onSpearLunge",
              key = "onSpearLungeKeybind",
              shortcutKey = "onSpearLungeKeybind",
              desktopOnly = true,
              description = "Usa Lunge na direção horizontal da sua mira.",
            },
            {
              kind = "toggle",
              title = "Ajuste de lança",
              key = "MCSpearAdjust",
              sectionChild = true,
              description = "Ajusta o impulso para o alvo na mira, compensando o movimento dos dois, inclusive no auge do vento.",
            },
            { kind = "toggle", title = "Voltar para mace após impulso", key = "MCSpearReturnMace", sectionChild = true },
            {
              kind = "dropdown",
              title = "Mace após impulso",
              key = "MCSpearMaceKind",
              parentKey = "MCSpearReturnMace",
              options = {
                { value = "Anterior", label = "Anterior ou disponível" },
                { value = "Wind Burst", label = "Wind Burst" },
                {
                  value = "Breach",
                  label = "Breach",
                },
              },
            },
            {
              kind = "toggle",
              title = "Lança automática",
              key = "MCSpearAuto",
              description = "Prevê o tempo de impulso e a primeira passagem sobre o oponente mais próximo. Usa a lança apenas se a queda e o alcance da Mace permitirem o acerto antes de pousar.",
            },
            {
              kind = "keybind",
              title = "Vento no pé",
              action = "onWindFeet",
              key = "onWindFeetKeybind",
              shortcutKey = "onWindFeetKeybind",
              desktopOnly = true,
              description = "Lança uma Carga de Vento no pé.",
            },
          },
        },
      },
    },
  },
}
for _, ball in ipairs(miniBalls) do
  for _, key in ipairs({ ball.visibleKey, ball.squareKey }) do
    schema[key] = "boolean"
  end
  schema[ball.scaleKey] = "miniScale"
  schema[ball.xKey], schema[ball.yKey] = "position", "position"
  defaults[ball.visibleKey] = false
  defaults[ball.scaleKey], defaults[ball.squareKey] = 1, true
end
for _, page in ipairs(definition.pages) do
  for _, section in ipairs(page.sections) do
    local components = {}
    -- Mini UI controls go immediately below the feature they serve,
    -- before any other option: a feature toggle's Mini UI is its
    -- always-visible section child (the toggle's collapsible
    -- parentKey children render inside the toggle, above it), while
    -- an action's Mini UI is the feature's own mobile row -- its
    -- desktop counterpart is the keybind above it, which never
    -- shows on mobile -- so it stands at the top level instead of
    -- reading as a child of whatever option precedes it on screen.
    -- The Mini UI's own fine tuning hangs off it via parentKey.
    for _, control in ipairs(section.components) do
      components[#components + 1] = control
      if
        control.key ~= "MCBreakBlockBallVisible"
        and not control.parentKey
        and not control.parentAction
        and (control.kind == "toggle" or control.kind == "keybind")
      then
        local key = control.shortcutKey or (control.key or control.action) .. "Keybind"
        control.shortcutKey = key
        schema[key], defaults[key] = "keyCode", Enum.KeyCode.Unknown
        if control.action == "onStopPvP" then
          control.shortcutPriority = 0
        end
      end
      for _, ball in ipairs(miniBalls) do
        local visibilityControl = control.key == ball.visibleKey
        if visibilityControl or control.key and control.key == ball.key or control.action and control.action == ball.action then
          ball.description = ball.description or control.description or ("Controla a função " .. ball.title .. ".")
          local generated = {}
          if not visibilityControl then
            local miniToggle = {
              kind = "toggle",
              title = "Mini UI " .. ball.title,
              key = ball.visibleKey,
              mobileOnly = true,
              description = ball.description,
            }
            if ball.action == nil then
              miniToggle.sectionChild = true
            end
            generated[#generated + 1] = miniToggle
          end
          generated[#generated + 1] = {
            kind = "slider",
            title = "Tamanho",
            description = "Ajusta o tamanho desta Mini UI.",
            key = ball.scaleKey,
            parentKey = ball.visibleKey,
            mobileOnly = true,
            min = 0.5,
            max = 2,
            increment = 0.05,
            valueName = "x",
          }
          generated[#generated + 1] = {
            kind = "toggle",
            title = "Formato quadrado",
            description = "Alterna esta Mini UI entre redonda e quadrada.",
            key = ball.squareKey,
            parentKey = ball.visibleKey,
            mobileOnly = true,
          }
          generated[#generated + 1] = {
            kind = "toggle",
            title = "Travar posição",
            description = "Fixa a posição sem desativar o botão.",
            key = ball.scaleKey .. "Locked",
            parentKey = ball.visibleKey,
            mobileOnly = true,
          }
          for _, generatedControl in ipairs(generated) do
            components[#components + 1] = generatedControl
          end
        end
      end
    end
    section.components = components
  end
end
local translations = {
  ["en-US"] = {
    ["Tamanho"] = "Size",
    ["Ajusta o tamanho desta Mini UI."] = "Adjust the size of this Mini UI.",
    ["Alterna esta Mini UI entre redonda e quadrada."] = "Switch this Mini UI between round and square.",
    ["Encerra o combate e cancela as ações automáticas em andamento."] = "End combat and cancel ongoing automatic actions.",
    ["Picareta"] = "Pickaxe",
    ["PICARETA"] = "PICKAXE",
    ["Mini UI Picareta"] = "Pickaxe Mini UI",
    ["Mostra o botão flutuante desta função."] = "Show the floating button for this feature.",
    ["MAÇÃ"] = "APPLE",
    ["TRAVA"] = "LOCK",
    ["MIRA"] = "AIM",
    ["ATAQUE"] = "ATTACK",
    ["CRÍTICO"] = "CRIT",
    ["POÇÕES"] = "POTIONS",
    ["FUGA"] = "ESCAPE",
    ["PÉROLA"] = "PEARL",
    ["REPOR"] = "REFILL",
    ["LANÇA"] = "SPEAR",
    ["VENTO"] = "WIND",
    ["QUEBRAR"] = "BREAK",
    ["Quebrar bloco"] = "Break block",
    ["Quebra um bloco com a picareta e volta ao item anterior."] = "Break one block with the pickaxe and return to the previous item.",
    ["LANÇAR\nPÉROLA"] = "THROW\nPEARL",
    ["PERSEGUIR"] = "PURSUE",
    ["ENCERRAR\nPVP"] = "STOP\nPVP",

    ["Ajuda a mirar apenas no oponente próximo do PvP, respeitando sua câmera."] = "Help aim only at the nearby PvP opponent while respecting manual camera input.",
    ["Antecipa a maçã pelo dano e ritmo dos golpes recebidos."] = "Time apples using damage and the pace of incoming hits.",
    ["Anterior ou disponível"] = "Previous or available",
    ["Assistência de mira"] = "Aim assist",
    ["Ataque automático"] = "Auto attack",
    ["Botão de toque desta função."] = "Touch button for this feature.",
    ["Combate"] = "Combat",
    ["Continua o PvP iniciado por você e ataca no alcance da arma sem esperar a câmera virar."] = "Continue PvP you initiate and attack within weapon reach without waiting for the camera turn.",
    ["Controle do combate"] = "Combat controls",
    ["Crítico automático"] = "Auto critical",
    ["Encerrar PvP"] = "Stop PvP",
    ["Espada e críticos"] = "Sword and criticals",
    ["Formato quadrado"] = "Square shape",
    ["Força"] = "Strength",
    ["Fuga"] = "Escape",
    ["Fuga automática"] = "Auto escape",
    ["Impulso de lança"] = "Spear lunge",
    ["Interrompe o planeio na aproximação e golpeia na queda, mantendo a elytra equipada."] = "Stop gliding on approach and strike while falling, keeping the elytra equipped.",
    ["Inventário"] = "Inventory",
    ["Joga uma poção de força no seu pé."] = "Throw a strength potion at your feet.",
    ["Joga uma poção de velocidade no seu pé."] = "Throw a speed potion at your feet.",
    ["Mira no oponente e só lança se, ao errar, você ainda puder acertá-lo após cair."] = "Aim at the opponent and throw only when a miss still leaves them within melee reach after landing.",
    ["Lança e vento"] = "Spear and wind",
    ["Ajuste de lança"] = "Spear adjustment",
    ["Ajusta o impulso para o alvo na mira, compensando o movimento dos dois, inclusive no auge do vento."] = "Adjust the lunge toward the aimed target, compensating both movements, including at the wind apex.",
    ["Lança automática"] = "Auto spear",
    ["Prevê o tempo de impulso e a primeira passagem sobre o oponente mais próximo. Usa a lança apenas se a queda e o alcance da Mace permitirem o acerto antes de pousar."] = "Predict the lunge time and first pass over the nearest opponent. Lunge only when fall distance and mace reach allow a hit before landing.",
    ["Lança na direção da mira."] = "Throw toward your aim.",
    ["Lança uma Carga de Vento no pé por toque."] = "Use the touch button to throw a Wind Charge at your feet.",
    ["Lança uma Carga de Vento no pé."] = "Throw a Wind Charge at your feet.",
    ["Lança uma pérola na direção da mira."] = "Throw a pearl toward your aim.",
    ["Lança uma única pérola por toque para se aproximar do último oponente."] = "Throw a single pearl per press to approach the last opponent.",
    ["Lançar pérola"] = "Throw pearl",
    ["Mace após impulso"] = "Mace after lunge",
    ["Mace automática"] = "Auto mace",
    ["Combinar duas maces"] = "Combine two maces",
    ["Tenta Breach e depois Wind Burst na mesma queda, inclusive com a outra mace no inventário."] = "Try Breach followed by Wind Burst in the same fall, including a reserve mace outside the hotbar.",
    ["Mantém a mira no oponente próximo do PvP."] = "Keep aim on the nearby PvP opponent.",
    ["Mantém um totem na segunda mão."] = "Keep a totem in the off hand.",
    ["Maçã automática"] = "Auto apple",
    ["Comer maçã"] = "Eat apple",
    ["Come uma maçã e volta ao item anterior. Toque novamente para cancelar."] = "Eat one apple and return to the previous item. Tap again to cancel.",
    ["Mira"] = "Aim",
    ["Mobilidade"] = "Mobility",
    ["Mostrar botão na tela"] = "Show touch button",
    ["Perseguir oponente"] = "Pursue opponent",
    ["Poções automáticas"] = "Auto potions",
    ["Pérola automática"] = "Auto pearl",
    ["Pérolas"] = "Pearls",
    ["Reaplica as poções escolhidas quando o efeito acaba."] = "Reapply selected potions when their effects expire.",
    ["Recuperação, efeitos e fuga"] = "Recovery, effects and escape",
    ["Reposição automática"] = "Auto refill",
    ["Auto organizar"] = "Auto organize",
    ["Trocar sem abrir inventário"] = "Swap without opening inventory",
    ["Mace na hotbar"] = "Hotbar mace",
    ["Invasão (Breach)"] = "Breach",
    ["Escolhe a mace principal e troca a outra para a reserva."] = "Choose the primary mace and move the other to storage.",
    ["Aplica o padrão do kit uma vez por sessão. Desligue e ligue para repetir."] = "Apply the kit layout once per session. Toggle off and on to repeat.",
    ["Repõe itens na mesma posição da barra rápida."] = "Refill items in the same hotbar slot.",
    ["Sobrevivência"] = "Survival",
    ["Tamanho do botão"] = "Button size",
    ["Tenta críticos nos ataques automáticos e manuais."] = "Attempt criticals on automatic and manual attacks.",
    ["Totem automático"] = "Auto totem",
    ["Trava de mira"] = "Aim lock",
    ["Usa Lunge na direção horizontal da sua mira."] = "Lunge horizontally toward your aim.",
    ["Usa pérola ou caminhada com pouca vida apenas se não houver nenhum totem."] = "Use a pearl or walking to escape at low health only when no totems remain.",
    ["Velocidade"] = "Speed",
    ["Vento no pé"] = "Wind at feet",
    ["Voltar para mace após impulso"] = "Return to mace after lunge",
    ["Golpeia na queda e mantém a elytra equipada."] = "Strike while falling and keep the elytra equipped.",
    ["Usa maçã conforme o dano e os golpes recebidos."] = "Time apples using damage and incoming hits.",
  },
}
for _, ball in ipairs(miniBalls) do
  local english = translations["en-US"]
  english["Mini UI " .. ball.title] = "Mini UI: " .. (english[ball.title] or ball.title)
end
local modules, scope, owner
local dispatch
local queued, commandSerial = {}, 0
local command
local function resetState()
  table.clear(queued)
  if not modules then
    return
  end
  for _, name in ipairs({ "mcpmining", "mcpcombat", "mcpshield", "autopearl", "mcptarget", "mcpaim", "mcpsurvival", "mcpsupplies", "mcpinventory", "mcpnative" }) do
    local ok, reason = pcall(modules[name].reset)
    if not ok then
      modules.utils.recordError("mcpvp.reset." .. name, tostring(reason))
    end
  end
end
local function teardownRuntime()
  if scope then
    scope.destroy()
    scope = nil
  end
  if modules then
    resetState()
    modules.mcpnative.teardown()
  end
  modules, owner = nil, nil
end
local function bindRuntime(loaded)
  teardownRuntime()
  modules, scope = loaded, loaded.lifetime.scope()
  local native, target, melee, pearl, supplies, aim, survival =
    loaded.mcpnative, loaded.mcptarget, loaded.mcpcombat, loaded.autopearl, loaded.mcpsupplies, loaded.mcpaim, loaded.mcpsurvival
  local function run(name, fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then
      if name == "pearl" then
        pearl.reset()
      elseif name == "melee" then
        melee.reset()
      elseif name == "aim" then
        aim.reset()
      else
        pcall(resetState)
      end
      loaded.utils.recordError("mcpvp." .. name, tostring(reason))
    end
  end
  local function synchronize(snap)
    if owner ~= snap.character then
      resetState()
      owner = snap.character
    end
  end
  local function snapshot()
    if not loaded.utils.isActive() then
      return nil
    end
    local snap = native.snapshot()
    if snap then
      synchronize(snap)
      loaded.mcpmace.observe(snap)
    end
    return snap
  end
  local function cancelItems()
    table.clear(queued)
    if loaded.mcpapple.busy() then
      return
    end
    loaded.mcporganizer.reset()
    loaded.mcpspear.reset(true)
    loaded.mcpshield.reset(true)
    loaded.mcpapple.reset(true)
    loaded.mcpmace.reset(true)
    loaded.mcpmining.reset(true)
    pearl.reset(true)
  end
  loaded.mcpinput.bind(snapshot, melee, pearl, supplies, survival, target, cancelItems, command)
  scope.add(loaded.mcpinput.teardown)
  local remotes = {}
  local function bindRemote(folderName, name, callback)
    local folder = game:GetService("ReplicatedStorage"):FindFirstChild(folderName)
    local remote = folder and folder:FindFirstChild(name)
    local old = remotes[name]
    if old and old.remote == remote then
      return
    end
    if old then
      scope.remove(old.connection)
      remotes[name] = nil
    end
    if remote and remote:IsA("RemoteEvent") then
      remotes[name] = { remote = remote, connection = scope.connect(remote.OnClientEvent, function(...)
        run(name, callback, ...)
      end) }
    end
  end
  local activation = scope
  local function maintainRemotes()
    if scope ~= activation or not activation.alive then
      return
    end
    run("remotes", function()
      bindRemote("VoxelCombat", "Swing", target.noteSwing)
      bindRemote("VoxelCombat", "Feedback", function(kind, blocked, feedbackCharacter)
        loaded.mcpspear.feedback(kind, blocked, feedbackCharacter)
        if kind == "HitConfirm" or kind == "Immune" then
          local current = native.snapshot()
          local rejected = kind == "Immune" or blocked == true
          local operation = native.attackFeedback(current, rejected)
          if operation or current then
            target.hit(os.clock(), rejected, operation)
          end
          if operation and operation.mode == "mace" then
            loaded.mcpmace.confirmHit(current, rejected, operation.target, operation)
          end
        end
      end)
      bindRemote("Remotes", "ItemAction", pearl.projectile)
      bindRemote("Remotes", "BlockBreak", loaded.mcpmining.feedback)
    end)
    activation.delay(0.5, maintainRemotes)
  end
  maintainRemotes()
  local service = game:GetService("RunService")
  scope.connect(service.PreSimulation, function()
    run("frame", function()
      local snap = snapshot()
      if not snap then
        if owner then
          resetState()
          owner = nil
        end
        return
      end
      if next(queued) then
        local ready = {}
        for kind, request in pairs(queued) do
          if request.character ~= snap.character or request.selection ~= snap.selection or snap.now >= request.deadline or loaded.mcpinventory.manual() then
            queued[kind] = nil
          else
            local remaining = native.commandDelay(snap, kind)
            if remaining == nil then
              queued[kind] = nil
            elseif remaining <= 0 then
              ready[#ready + 1] = { kind = kind, request = request }
            end
          end
        end
        table.sort(ready, function(a, b)
          return a.request.serial < b.request.serial
        end)
        local entry = ready[1]
        if entry and not native.blocked(snap) then
          -- A ready press owns a single dispatch attempt. A second queued
          -- press must not cancel it in the same physics phase.
          queued[entry.kind] = nil
          dispatch(entry.kind, entry.request.deadline)
          snap = snapshot() or snap
        end
      end
      if target.observe(snap) then
        native.clearAim()
        loaded.mcpmelee.reset()
        pearl.cancelPrepared(snap)
      end
      run("combat", melee.prepare, snap)
    end)
  end)
  scope.connect(service.PostSimulation, function()
    run("melee", function()
      local snap = snapshot()
      if not snap then
        return
      end
      if loaded.mcpapple.busy() or loaded.mcpmining.busy() or loaded.mcporganizer.busy() then
        return
      end
      pearl.trackRange(snap)
      melee.strike(snap)
    end)
  end)
  -- VoxelAirMovement integrates position/fall distance on Heartbeat. Inspect
  -- that updated pose as well as the physics phases, before the next camera frame.
  scope.connect(service.Heartbeat, function()
    run("combat", function()
      local snap = snapshot()
      if snap then
        melee.strike(snap)
      end
    end)
  end)
  local binding = "ExodusMCPAim_" .. tostring(scope)
  scope.add(function()
    service:UnbindFromRenderStep(binding)
  end)
  service:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value + 1, function(dt)
    run("aim", function()
      loaded.mcpinventory.present()
      local snap = snapshot()
      if snap then
        melee.contact(snap)
        if loaded.mcpapple.busy() or loaded.mcpmining.busy() or loaded.mcporganizer.busy() then
          aim.observe(snap)
          return
        end
        if supplies.renderAim(snap, dt) then
          aim.observe(snap)
          return
        end
        survival.move(snap)
        local current = target.current(snap)
        local focus = loaded.utils.getConfigValue("MCAimLock") and target.lock(snap, native.weapon(snap, current) or snap.tool) or nil
        if loaded.mcpcamera.manual() then
          aim.manual(snap, current and current.character)
          if not focus then
            native.clearAim()
            loaded.mcpmace.releaseAim()
            target.observeView(snap)
            aim.observe(snap)
            return
          end
        end
        if loaded.mcpshield.busy() then
          loaded.mcpshield.renderAim(snap, dt)
          aim.observe(snap)
          return
        end
        if loaded.mcpspear.active() then
          aim.observe(snap)
          return
        end
        local swordMode = loaded.mcpgeometry.swordMode(snap)
        if swordMode and not loaded.mcpmace.busy() and not loaded.mcpmace.inRange(snap) then
          native.renderAim(snap, dt, "melee")
        else
          native.clearAim("melee")
          loaded.mcpmace.renderAim(snap, dt)
        end
        target.observeView(snap)
        pearl.aim(snap, dt)
        if not native.blocked(snap) then
          aim.step(snap, focus, dt, current and current.character)
        end
        aim.observe(snap)
      end
    end)
  end)
  return { mode = "mcpvp" }
end
dispatch = function(kind, deadline)
  if not modules or not modules.utils.isActive() then
    return false
  end
  local snap = modules.mcpnative.snapshot()
  if snap and (kind == "wind" or kind == "pearl" or kind == "pursue" or kind == "spear") then
    if modules.mcpapple.busy() or modules.mcpinventory.manual() then
      return false
    end
    -- A manual utility claims input now. Old acknowledgements never queue it
    -- or restore another item over it after their delayed feedback arrives.
    modules.mcporganizer.reset()
    modules.mcpmining.reset(true)
    modules.mcpshield.reset(true)
    modules.mcpspear.reset(true)
    if kind == "wind" then
      modules.mcpmace.reset(true)
    else
      modules.mcpmace.interrupt()
    end
    modules.autopearl.releaseInput(snap)
    modules.mcpinventory.close(true)
    modules.mcpsupplies.release()
    modules.mcpsurvival.reset()
    modules.mcpmelee.reset()
    modules.mcpnative.clearAim()
    snap = modules.mcpnative.snapshot() or snap
    if kind == "wind" then
      return modules.mcpmace.throwWind(snap, deadline)
    elseif kind == "spear" then
      return modules.mcpspear.request(snap)
    end
    modules.autopearl.reset(true)
    if kind == "pursue" then
      return modules.autopearl.pursue(snap, deadline)
    end
    return modules.autopearl.throw(snap, deadline)
  end
  if modules.mcporganizer.busy() then
    return false
  end
  if kind == "apple" and snap then
    if modules.mcpapple.busy() then
      return modules.mcpapple.request(snap)
    end
    local previous = snap.tool
    modules.mcpmining.reset(true)
    modules.mcpspear.reset(true)
    modules.mcpshield.reset(true)
    modules.mcpmace.reset(true)
    modules.autopearl.reset(true)
    modules.mcpsupplies.release()
    modules.mcpinventory.reset()
    modules.mcpsurvival.reset()
    modules.mcpmelee.reset()
    modules.mcpnative.clearAim()
    return modules.mcpapple.request(modules.mcpnative.snapshot() or snap, previous)
  end
  if modules.mcpapple.busy() or modules.mcpmining.busy() then
    return false
  end
  if
    not snap
    or modules.mcpnative.blocked(snap)
    or modules.mcpspear.busy()
    or modules.mcpshield.busy()
    or modules.mcpsupplies.busy()
    or modules.mcpsurvival.busy()
    or modules.mcpapple.busy()
    or modules.mcpmace.busy()
    or modules.mcpmace.windBusy() and kind == "mine"
    or modules.autopearl.busy() and kind == "mine"
  then
    return false
  end
  if kind == "mine" then
    return modules.mcpmining.request(snap)
  end
  return false
end
command = function(kind)
  if not modules or not modules.utils.isActive() then
    return false
  end
  local snap = modules.mcpnative.snapshot()
  if not snap then
    return false
  end
  if kind == "apple" and modules.mcpapple.busy() then
    queued[kind] = nil
    return dispatch(kind)
  end
  local remaining = modules.mcpnative.commandDelay(snap, kind)
  queued[kind] = nil
  if remaining == nil or remaining > 0.4 then
    return false
  end
  if remaining > 0 then
    commandSerial += 1
    queued[kind] = { character = snap.character, selection = snap.selection, at = snap.now, deadline = snap.now + 0.4, serial = commandSerial }
    return true
  end
  return dispatch(kind, snap.now + 0.4)
end
local function createAPI(loaded)
  local loadoutAt, loadout = -math.huge, {}
  local function availability(name)
    local now = os.clock()
    if now - loadoutAt >= 0.05 then
      loadoutAt = now
      local player = loaded.utils.getLocalPlayer()
      local character, backpack = player.Character, player:FindFirstChild("Backpack")
      local flags = {}
      for slot, tool in pairs(loaded.mcpinventory.slots() or {}) do
        if tool and (tool.Parent == character or tool.Parent == backpack) and (tonumber(tool:GetAttribute("Count")) or 1) > 0 then
          flags.inventory = true
          local class = tool:GetAttribute("ClassItem")
          if class == "Totem" then
            flags.totem = true
          end
          flags.potion = flags.potion or class == "StrengthPotion" or class == "SpeedPotion"
          if slot <= 9 then
            local kind = loaded.mcpgeometry.stats(tool).type
            flags.melee = flags.melee or kind == "sword" or kind == "axe" or loaded.mcpgeometry.maceKind(tool) == "breach"
            flags.critical = flags.critical or kind == "sword" or kind == "axe"
            flags.weapon = flags.weapon or kind == "sword" or kind == "axe" or kind == "mace" or kind == "spear"
            flags.mace = flags.mace or kind == "mace"
            flags.spear = flags.spear or kind == "spear" and (tonumber(tool:GetAttribute("Lunge")) or 0) > 0
            flags.pickaxe = flags.pickaxe or kind == "pickaxe"
            flags.wind = flags.wind or class == "WindCharge"
            flags.pearl = flags.pearl or class == "Pearl"
            flags.apple = flags.apple or class == "GoldenApple" or tool.Name == "Gold Apple"
          end
        end
      end
      flags.totem = flags.totem
        or character and character:GetAttribute("OffhandItem") == "totem" and (tonumber(character:GetAttribute("OffhandCount")) or 0) > 0
      loadout = {
        MCAutoMace = flags.mace,
        MCAutoSword = flags.melee,
        MCAutoCrit = flags.critical,
        MCAimLock = flags.weapon,
        MCAimAssist = flags.weapon,
        MCAutoPotion = flags.potion,
        MCAutoPearl = flags.pearl,
        MCAutoTotem = flags.totem,
        MCAutoRefill = flags.inventory,
        MCAutoOrganize = loaded.mcporganizer.available(character),
        MCAutoEscape = true,
        onStopPvP = true,
        onEatApple = flags.apple,
        onSpearLunge = flags.spear,
        onWindFeet = flags.wind,
        onThrowPearl = flags.pearl,
        onPursue = flags.pearl,
        onBreakBlock = flags.pickaxe,
      }
    end
    return loadout[name] == true, "O item necessário não está disponível na hotbar."
  end
  return {
    getAbilityAvailability = availability,
    resetState = resetState,
    controls = {
      onStopPvP = function()
        if not loaded.mcpapple.busy() then
          resetState()
        end
      end,
      onEatApple = function()
        return command("apple")
      end,
      onSpearLunge = function()
        return command("spear")
      end,
      onWindFeet = function()
        return command("wind")
      end,
      onPursue = function()
        return command("pursue")
      end,
      onThrowPearl = function()
        return command("pearl")
      end,
      onBreakBlock = function()
        return command("mine")
      end,
    },
    createActions = function()
      return { states = { onEatApple = loaded.mcpapple.busy, onBreakBlock = loaded.mcpmining.busy } }
    end,
    getGameContext = function()
      return { state = loaded.mcpcombat.state(), actions = loaded.mcpaction.history(), nativeAuto = loaded.mcpbridge.autoState() }
    end,
    updateBlockers = {
      function()
        return next(queued) ~= nil
      end,
      loaded.mcpspear.busy,
      loaded.mcpshield.busy,
      loaded.autopearl.pending,
      loaded.mcpsupplies.busy,
      loaded.mcporganizer.busy,
      loaded.mcpsurvival.busy,
      loaded.mcpnative.busy,
      loaded.mcpapple.busy,
      loaded.mcpmining.busy,
      loaded.mcpmace.busy,
      loaded.mcpmace.windBusy,
      -- busy(), not pending(): pending stays set until the InventoryAction
      -- RPC returns, so a hung InvokeServer would block updates forever.
      -- busy() drops the operation once it expires (3s timeout in step),
      -- while still covering the hand-restore window and the open lease.
      loaded.mcpinventory.busy,
      function()
        local snap = loaded.mcpnative.snapshot()
        return snap ~= nil and loaded.mcpnative.attackPending(snap)
      end,
      -- Fight in progress: activity stamps on engage/manual swing/damage
      -- taken/confirmed hit and quiet() clears 3s after the last one.
      -- snapshot() is built fresh per call (now = os.clock()), so this
      -- self-clears even if the combat loop died; dead/no character
      -- snapshots to nil and unblocks. Never Target.state() ~= "idle":
      -- a fight context can linger long after the fight ends.
      function()
        local snap = loaded.mcpnative.snapshot()
        return snap ~= nil and not loaded.mcptarget.quiet(snap, 3)
      end,
    },
  }
end

local SETUP_ORDER = {
  "units",
  "motion",
  "world",
  "geometry",
  "ballistics",
  "pursuit",
  "layouts",
  "options",
  "action",
  "bridge",
  "attackclock",
  "camera",
  "zoom",
  "controls",
  "inventory",
  "itemcycle",
  "native",
  "supplies",
  "organizer",
  "aim",
  "target",
  "melee",
  "spear",
  "mace",
  "apple",
  "shield",
  "mining",
  "auto_pearl",
  "survival",
  "combat",
  "input",
  "noclip_adapter",
}
local LOADED_NAMES = {
  mcpnative = "native",
  mcptarget = "target",
  mcpcombat = "combat",
  autopearl = "auto_pearl",
  mcpsupplies = "supplies",
  mcpaim = "aim",
  mcpsurvival = "survival",
  mcpmace = "mace",
  mcpapple = "apple",
  mcporganizer = "organizer",
  mcpspear = "spear",
  mcpshield = "shield",
  mcpmining = "mining",
  mcpinput = "input",
  mcpinventory = "inventory",
  mcpcamera = "camera",
  mcpgeometry = "geometry",
  mcpmelee = "melee",
  mcpbridge = "bridge",
  mcpaction = "action",
  mcpoptions = "options",
}
local gameAPI
function declaration.onLoad(api)
  local deps = api.import("games/pvp/mcpvp/deps").build(api)
  for _, name in ipairs(SETUP_ORDER) do
    local module = api.import("games/pvp/mcpvp/" .. name)
    if module.setup then
      module.setup(api)
    end
  end
  local loaded = { utils = deps.Utils, lifetime = deps.Lifetime }
  for oldName, name in pairs(LOADED_NAMES) do
    loaded[oldName] = api.import("games/pvp/mcpvp/" .. name)
  end
  bindRuntime(loaded)
  gameAPI = createAPI(loaded)
  declaration.controls = gameAPI.controls
  declaration.actions = gameAPI.controls
  declaration.createActions = gameAPI.createActions
  declaration.getAbilityAvailability = gameAPI.getAbilityAvailability
  declaration.getGameContext = gameAPI.getGameContext
  declaration.resetState = gameAPI.resetState
end
function declaration.onUnload()
  teardownRuntime()
  gameAPI = nil
end
function declaration.updateBlocked()
  if not gameAPI then
    return false
  end
  for _, blocker in ipairs(gameAPI.updateBlockers) do
    local ok, blocked = pcall(blocker)
    if ok and blocked then
      return true
    end
  end
  return false
end
declaration.pages = definition.pages
declaration.minis = definition.minis
declaration.miniOccluder = definition.miniOccluder
declaration.defaults = defaults
declaration.keys = {}
for key, kind in pairs(schema) do
  if defaults[key] == nil then
    declaration.keys[key] = kind
  end
end
declaration.translations = translations
declaration.migrateConfig = function(data)
  return import("games/pvp/mcpvp/options").migrateConfig(data)
end
return declaration
