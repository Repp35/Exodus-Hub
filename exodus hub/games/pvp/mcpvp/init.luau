-- [[ games/pvp/mcpvp/init: declaração do Kit PvP ]]
--!optimize 2
-- Páginas, seções, componentes, Mini UIs, defaults e traduções. O
-- runtime e os handlers moram em wiring.luau, ligados ao final; os
-- módulos ao lado recebem as dependências via deps.luau.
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
    description = "Come uma maçã e volta ao item anterior. Toque de novo para cancelar.",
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
    description = "Avança com o Lunge na direção da mira.",
  },
  { title = "Vento no pé", label = "VENTO", action = "onWindFeet", prefix = "MCWindFeetBall", description = "Lança uma Carga de Vento no pé." },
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
    description = "Lança na direção da mira.",
  },
  {
    title = "Perseguir oponente",
    label = "PERSEGUIR",
    action = "onPursue",
    prefix = "MCPursuitBall",
    description = "Uma pérola por toque, para encostar no último oponente.",
  },
  {
    title = "Encerrar PvP",
    label = "ENCERRAR\nPVP",
    action = "onStopPvP",
    prefix = "MCStopPvPBall",
    description = "Encerra o combate e cancela as ações automáticas.",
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
              description = "Continua o PvP que você iniciou e ataca no alcance da arma.",
            },
            {
              kind = "toggle",
              title = "Crítico automático",
              key = "MCAutoCrit",
              description = "Tenta crítico nos ataques automáticos e manuais.",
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
              description = "Tenta Breach e depois Wind Burst na mesma queda, mesmo com a outra mace no inventário.",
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
              description = "Mantém a mira no oponente do PvP.",
            },
            {
              kind = "toggle",
              title = "Assistência de mira",
              key = "MCAimAssist",
              description = "Ajuda a mirar só no oponente do PvP, sem brigar com a sua câmera.",
            },
          },
        },
        {
          title = "Encerrar e utilidades",
          column = 2,
          components = {
            {
              kind = "keybind",
              title = "Encerrar PvP",
              action = "onStopPvP",
              key = "onStopPvPKeybind",
              shortcutKey = "onStopPvPKeybind",
              desktopOnly = true,
              description = "Encerra o combate e cancela as ações automáticas.",
            },
            {
              kind = "toggle",
              title = "Mini UI Picareta",
              key = "MCBreakBlockBallVisible",
              mobileOnly = true,
              description = "Quebra um bloco com a picareta e volta ao item anterior.",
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
          title = "Recuperação e fuga",
          column = 1,
          components = {
            {
              title = "Comer maçã",
              action = "onEatApple",
              key = "onEatAppleKeybind",
              shortcutKey = "onEatAppleKeybind",
              desktopOnly = true,
              description = "Come uma maçã e volta ao item anterior. Toque de novo para cancelar.",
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
              description = "Joga a poção de força no seu pé.",
            },
            {
              kind = "toggle",
              title = "Velocidade",
              key = "MCAutoSpeed",
              parentKey = "MCAutoPotion",
              description = "Joga a poção de velocidade no seu pé.",
            },
            {
              kind = "toggle",
              title = "Fuga automática",
              key = "MCAutoEscape",
              description = "Com pouca vida e sem totem, foge com pérola ou andando.",
            },
          },
        },
        {
          title = "Inventário",
          column = 2,
          components = {
            {
              kind = "toggle",
              title = "Totem automático",
              key = "MCAutoTotem",
              description = "Mantém um totem na segunda mão.",
            },
            {
              kind = "toggle",
              title = "Trocar sem abrir inventário",
              key = "MCTotemNoInventory",
              parentKey = "MCAutoTotem",
              description = "Repõe o totem sem abrir a tela do inventário.",
            },
            {
              kind = "toggle",
              title = "Reposição automática",
              key = "MCAutoRefill",
              description = "Repõe o item gasto na mesma posição da hotbar.",
            },
            {
              kind = "toggle",
              title = "Organizar automaticamente",
              key = "MCAutoOrganize",
              description = "Arruma o inventário no padrão do kit, uma vez por sessão. Desligue e ligue para repetir.",
            },
            {
              kind = "dropdown",
              title = "Mace principal na hotbar",
              key = "MCOrganizeMace",
              parentKey = "MCAutoOrganize",
              options = {
                { value = "Wind Burst", label = "Wind Burst" },
                { value = "Breach", label = "Breach" },
              },
              description = "A outra mace vai para a reserva.",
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
              description = "Mira no oponente e só lança se, mesmo errando, você ainda alcança ele ao cair.",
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
              description = "Uma pérola por toque, para encostar no último oponente.",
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
              description = "Avança com o Lunge na direção da mira.",
            },
            {
              kind = "toggle",
              title = "Ajuste de lança",
              key = "MCSpearAdjust",
              sectionChild = true,
              description = "Corrige o impulso para o alvo na mira, compensando o movimento dos dois.",
            },
            {
              kind = "toggle",
              title = "Voltar para a mace após o impulso",
              key = "MCSpearReturnMace",
              sectionChild = true,
              description = "Equipa a mace ao terminar o impulso.",
            },
            {
              kind = "dropdown",
              title = "Mace após o impulso",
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
              description = "Impulsiona sozinha no momento certo para passar sobre o oponente e acertar de mace antes de pousar.",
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
    -- before any other option, as its always-visible section child:
    -- a toggle's collapsible parentKey children render inside the
    -- toggle, above it, and an action's Mini UI is the section
    -- child of its desktop keybind owner (hidden on mobile, where
    -- the Mini UI row itself is the feature's explanation). The
    -- declared Mini UI Picareta has no owner component, so it stays
    -- a top-level row in its section. The Mini UI's own fine
    -- tuning hangs off it via parentKey.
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
              sectionChild = true,
              -- Toggle minis do not repeat the feature description;
              -- action minis keep the action's, the only explanation
              -- visible on mobile.
              description = ball.action and ball.description or "Mostra o botão flutuante desta função.",
            }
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
    ["Travar posição"] = "Lock position",
    ["Fixa a posição sem desativar o botão."] = "Fix the position without disabling the button.",
    ["Ajusta o tamanho desta Mini UI."] = "Adjust the size of this Mini UI.",
    ["Alterna esta Mini UI entre redonda e quadrada."] = "Switch this Mini UI between round and square.",
    ["Encerra o combate e cancela as ações automáticas."] = "End combat and cancel automatic actions.",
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

    ["Ajuda a mirar só no oponente do PvP, sem brigar com a sua câmera."] = "Help aim only at the PvP opponent, without fighting your camera.",
    ["Antecipa a maçã pelo dano e ritmo dos golpes recebidos."] = "Time apples using damage and the pace of incoming hits.",
    ["Anterior ou disponível"] = "Previous or available",
    ["Assistência de mira"] = "Aim assist",
    ["Ataque automático"] = "Auto attack",
    ["Botão de toque desta função."] = "Touch button for this feature.",
    ["Combate"] = "Combat",
    ["Continua o PvP que você iniciou e ataca no alcance da arma."] = "Continue the PvP you started and attack within weapon reach.",
    ["Encerrar e utilidades"] = "Stop and utilities",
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
    ["Joga a poção de força no seu pé."] = "Throw the strength potion at your feet.",
    ["Joga a poção de velocidade no seu pé."] = "Throw the speed potion at your feet.",
    ["Mira no oponente e só lança se, mesmo errando, você ainda alcança ele ao cair."] = "Aim at the opponent and throw only if, even missing, you still reach them when you land.",
    ["Lança e vento"] = "Spear and wind",
    ["Ajuste de lança"] = "Spear adjustment",
    ["Corrige o impulso para o alvo na mira, compensando o movimento dos dois."] = "Correct the lunge toward the aimed target, compensating for both movements.",
    ["Lança automática"] = "Auto spear",
    ["Impulsiona sozinha no momento certo para passar sobre o oponente e acertar de mace antes de pousar."] = "Lunge on its own at the right moment to pass over the opponent and hit with the mace before landing.",
    ["Lança na direção da mira."] = "Throw toward your aim.",
    ["Lança uma Carga de Vento no pé."] = "Throw a Wind Charge at your feet.",
    ["Uma pérola por toque, para encostar no último oponente."] = "One pearl per press, to get close to the last opponent.",
    ["Lançar pérola"] = "Throw pearl",
    ["Mace após o impulso"] = "Mace after the lunge",
    ["Mace automática"] = "Auto mace",
    ["Combinar duas maces"] = "Combine two maces",
    ["Tenta Breach e depois Wind Burst na mesma queda, mesmo com a outra mace no inventário."] = "Try Breach then Wind Burst in the same fall, even with the other mace in your inventory.",
    ["Mantém a mira no oponente do PvP."] = "Keep aim on the PvP opponent.",
    ["Mantém um totem na segunda mão."] = "Keep a totem in the off hand.",
    ["Maçã automática"] = "Auto apple",
    ["Comer maçã"] = "Eat apple",
    ["Come uma maçã e volta ao item anterior. Toque de novo para cancelar."] = "Eat one apple and return to the previous item. Tap again to cancel.",
    ["Mira"] = "Aim",
    ["Mobilidade"] = "Mobility",
    ["Mostrar botão na tela"] = "Show touch button",
    ["Perseguir oponente"] = "Pursue opponent",
    ["Poções automáticas"] = "Auto potions",
    ["Pérola automática"] = "Auto pearl",
    ["Pérolas"] = "Pearls",
    ["Reaplica as poções escolhidas quando o efeito acaba."] = "Reapply selected potions when their effects expire.",
    ["Recuperação e fuga"] = "Recovery and escape",
    ["Reposição automática"] = "Auto refill",
    ["Organizar automaticamente"] = "Auto organize",
    ["Trocar sem abrir inventário"] = "Swap without opening inventory",
    ["Repõe o totem sem abrir a tela do inventário."] = "Replace the totem without opening the inventory screen.",
    ["Mace principal na hotbar"] = "Main mace in the hotbar",
    ["A outra mace vai para a reserva."] = "The other mace goes to storage.",
    ["Arruma o inventário no padrão do kit, uma vez por sessão. Desligue e ligue para repetir."] = "Arrange the inventory to the kit layout, once per session. Toggle off and on to repeat.",
    ["Repõe o item gasto na mesma posição da hotbar."] = "Replace the used item in the same hotbar slot.",
    ["Sobrevivência"] = "Survival",
    ["Tamanho do botão"] = "Button size",
    ["Tenta crítico nos ataques automáticos e manuais."] = "Attempt a critical on automatic and manual attacks.",
    ["Totem automático"] = "Auto totem",
    ["Trava de mira"] = "Aim lock",
    ["Avança com o Lunge na direção da mira."] = "Advance with Lunge toward your aim.",
    ["Com pouca vida e sem totem, foge com pérola ou andando."] = "At low health with no totem, escape with a pearl or on foot.",
    ["Velocidade"] = "Speed",
    ["Vento no pé"] = "Wind at feet",
    ["Voltar para a mace após o impulso"] = "Return to the mace after the lunge",
    ["Equipa a mace ao terminar o impulso."] = "Equip the mace when the lunge ends.",
    ["Golpeia na queda e mantém a elytra equipada."] = "Strike while falling and keep the elytra equipped.",
    ["Usa maçã conforme o dano e os golpes recebidos."] = "Time apples using damage and incoming hits.",
  },
}
for _, ball in ipairs(miniBalls) do
  local english = translations["en-US"]
  english["Mini UI " .. ball.title] = "Mini UI: " .. (english[ball.title] or ball.title)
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
import("games/pvp/mcpvp/wiring").attach(declaration)
return declaration
