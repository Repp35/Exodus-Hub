-- [[ gameui ]]
--!optimize 2
local GameUI = {}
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
GameUI.definition = {
  miniOccluder = { screen = "VoxelPackHUD", panel = "Inventory" },
  miniBalls = miniBalls,
  pageOrder = { "mcpvp", "mcpvp-survival", "mcpvp-mobility" },
  pages = {
    {
      id = "mcpvp",
      title = "MCPvP",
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
              childrenExpanded = true,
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
          title = "Recuperação e efeitos",
          column = 1,
          components = {
            {
              title = "Comer maçã",
              action = "onEatApple",
              key = "onEatAppleKeybind",
              shortcutKey = "onEatAppleKeybind",
              desktopOnly = true,
              childrenExpanded = true,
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
        {
          title = "Fuga",
          column = 2,
          components = {
            {
              kind = "toggle",
              title = "Fuga automática",
              key = "MCAutoEscape",
              description = "Usa pérola ou caminhada com pouca vida apenas se não houver nenhum totem.",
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
              childrenExpanded = true,
              description = "Lança na direção da mira.",
            },
            {
              kind = "keybind",
              title = "Perseguir oponente",
              action = "onPursue",
              key = "onPursueKeybind",
              shortcutKey = "onPursueKeybind",
              desktopOnly = true,
              childrenExpanded = true,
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
              childrenExpanded = true,
              description = "Usa Lunge na direção horizontal da sua mira.",
            },
            {
              kind = "toggle",
              title = "Ajuste de lança",
              key = "MCSpearAdjust",
              description = "Ajusta o impulso para o alvo na mira, compensando o movimento dos dois, inclusive no auge do vento.",
            },
            {
              kind = "toggle",
              title = "Lança automática",
              key = "MCSpearAuto",
              description = "Prevê o tempo de impulso e a primeira passagem sobre o oponente mais próximo. Usa a lança apenas se a queda e o alcance da Mace permitirem o acerto antes de pousar.",
            },
            { kind = "toggle", title = "Voltar para mace após impulso", key = "MCSpearReturnMace" },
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
              kind = "keybind",
              title = "Vento no pé",
              action = "onWindFeet",
              key = "onWindFeetKeybind",
              shortcutKey = "onWindFeetKeybind",
              desktopOnly = true,
              childrenExpanded = true,
              description = "Lança uma Carga de Vento no pé.",
            },
          },
        },
      },
    },
  },
}
GameUI.__config = {
  schema = {},
  defaults = {},
  legacy = {
    "MCMiniSettings",
    "MCAdvancedSettings",
    "MCAppleBallVisible",
    "MCAppleBallScale",
    "MCAppleBallSquare",
    "MCAppleBallX",
    "MCAppleBallY",
    "MCEatAppleBallVisible",
    "MCSpearBallVisible",
    "onBreakBlockKeybind",
  },
}
for _, ball in ipairs(miniBalls) do
  for _, key in ipairs({ ball.visibleKey, ball.squareKey }) do
    GameUI.__config.schema[key] = "boolean"
  end
  GameUI.__config.schema[ball.scaleKey] = "miniScale"
  GameUI.__config.schema[ball.xKey], GameUI.__config.schema[ball.yKey] = "position", "position"
  GameUI.__config.defaults[ball.visibleKey] = false
  GameUI.__config.defaults[ball.scaleKey], GameUI.__config.defaults[ball.squareKey] = 1, true
end
for _, page in ipairs(GameUI.definition.pages) do
  for _, section in ipairs(page.sections) do
    local components = {}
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
        GameUI.__config.schema[key], GameUI.__config.defaults[key] = "keyCode", Enum.KeyCode.Unknown
        if control.action == "onStopPvP" then
          control.shortcutPriority = 0
        end
      end
      for _, ball in ipairs(miniBalls) do
        local visibilityControl = control.key == ball.visibleKey
        if visibilityControl or control.key and control.key == ball.key or control.action and control.action == ball.action then
          ball.description = ball.description or control.description or ("Controla a função " .. ball.title .. ".")
          if not visibilityControl then
            components[#components + 1] = {
              kind = "toggle",
              title = "Mini UI " .. ball.title,
              key = ball.visibleKey,
              parentKey = ball.key,
              mobileOnly = true,
              description = ball.description,
            }
          end
          components[#components + 1] = {
            kind = "slider",
            title = "Tamanho",
            description = "Ajusta o tamanho desta Mini UI.",
            key = ball.scaleKey,
            parentKey = ball.visibleKey,
            visibleWhen = ball.visibleKey,
            mobileOnly = true,
            min = 0.5,
            max = 2,
            increment = 0.05,
            valueName = "x",
          }
          components[#components + 1] = {
            kind = "toggle",
            title = "Formato quadrado",
            description = "Alterna esta Mini UI entre redonda e quadrada.",
            key = ball.squareKey,
            parentKey = ball.visibleKey,
            visibleWhen = ball.visibleKey,
            mobileOnly = true,
          }
          components[#components + 1] = {
            kind = "toggle",
            title = "Travar posição",
            description = "Fixa a posição sem desativar o botão.",
            key = ball.scaleKey .. "Locked",
            parentKey = ball.visibleKey,
            visibleWhen = ball.visibleKey,
            mobileOnly = true,
          }
        end
      end
    end
    section.components = components
  end
end
function GameUI.setup() return true end
GameUI.translations = {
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
    ["Recuperação e efeitos"] = "Recovery and effects",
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
GameUI.translations["pt-BR"] = {
  ["MCPvP"] = "Combate",
}
for _, ball in ipairs(miniBalls) do
  local english = GameUI.translations["en-US"]
  english["Mini UI " .. ball.title] = "Mini UI: " .. (english[ball.title] or ball.title)
end
GameUI.__contract = { provides = { "setup" }, data = { "definition", "translations" }, requires = {} }
return GameUI
