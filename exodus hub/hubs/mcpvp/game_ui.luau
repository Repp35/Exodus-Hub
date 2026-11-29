-- [[ gameui ]]
--!optimize 2
local GameUI = {}
local miniBalls = {
  {
    title = "Foguete",
    label = "FOGUETE",
    action = "onRocket",
    read = "isRocketActive",
    prefix = "MCRocketBall",
    description = "Inicia ou encerra o combo de elytra, foguete e mace no mesmo alvo. Para após três erros nesse jogador.",
  },
  { title = "Mace automática", label = "MACE", key = "MCAutoMace", prefix = "MCMaceBall" },
  { title = "Maçã automática", label = "MAÇÃ", key = "MCAutoApple", prefix = "MCAutoAppleBall" },
  { title = "Trava de mira", label = "TRAVA", key = "MCAimLock", prefix = "MCAimLockBall" },
  { title = "Assistência de mira", label = "MIRA", key = "MCAimAssist", prefix = "MCAimAssistBall" },
  { title = "Ataque automático", label = "ATAQUE", key = "MCAutoSword", prefix = "MCSwordBall" },
  { title = "Crítico automático", label = "CRÍTICO", key = "MCAutoCrit", prefix = "MCCritBall" },
  { title = "Poções automáticas", label = "POÇÕES", key = "MCAutoPotion", prefix = "MCStrengthBall" },
  { title = "Fuga automática", label = "FUGA", key = "MCAutoEscape", prefix = "MCEscapeBall" },
  { title = "Pérola automática", label = "PÉROLA", key = "MCAutoPearl", prefix = "MCPearlBall" },
  { title = "Totem automático", label = "TOTEM", key = "MCAutoTotem", prefix = "MCTotemBall" },
  { title = "Reposição automática", label = "REPOR", key = "MCAutoRefill", prefix = "MCRefillBall" },
  { title = "Vento no pé", label = "VENTO", action = "onWindFeet", prefix = "MCWindFeetBall", description = "Lança uma Carga de Vento no pé por toque." },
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
    description = "Uma pérola por toque no alvo atual ou no último PvP de até 10 segundos.",
  },
  { title = "Encerrar PvP", label = "ENCERRAR\nPVP", action = "onStopPvP", prefix = "MCStopPvPBall" },
}
for _, mini in ipairs(miniBalls) do
  mini.mobileOnly = true
  mini.textSize = 14
  if mini.action == "onThrowPearl" or mini.action == "onPursue" or mini.action == "onWindFeet" then
    mini.offColor, mini.pulse = "accent", true
  end
  mini.id = mini.prefix
  mini.visibleKey = mini.prefix .. "Visible"
  mini.xKey, mini.yKey = mini.prefix .. "X", mini.prefix .. "Y"
  mini.scaleKey, mini.squareKey = mini.prefix .. "Scale", mini.prefix .. "Square"
end
GameUI.definition = {
  miniBalls = miniBalls,
  pageOrder = { "mcpvp", "mcpvp-mace", "mcpvp-mini" },
  pages = {
    {
      id = "mcpvp",
      title = "MCPvP",
      columns = 2,
      sections = {
        {
          title = "Espada",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Ataque automático",
              key = "MCAutoSword",
              description = "Continua o PvP que você iniciar, usando sua arma.",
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
              description = "Ajuda a recuperar a mira no oponente próximo.",
            },
          },
        },
        {
          title = "Inventário",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Totem automático",
              key = "MCAutoTotem",
              description = "Mantém um totem na segunda mão.",
            },
            {
              kind = "toggle",
              title = "Reposição automática",
              key = "MCAutoRefill",
              description = "Repõe itens na mesma posição da barra rápida.",
            },
          },
        },
        {
          title = "Mobilidade",
          column = 1,
          components = {
            {
              kind = "toggle",
              title = "Pérola automática",
              key = "MCAutoPearl",
              description = "Lança direto no alvo próximo e dentro da tela.",
            },
          },
        },
        {
          title = "Sobrevivência",
          column = 2,
          components = {
            {
              kind = "toggle",
              title = "Maçã automática",
              key = "MCAutoApple",
              description = "Antecipa a maçã pelo dano e ritmo dos golpes recebidos.",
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
              description = "Usa pérola ou caminhada para escapar com pouca vida.",
            },
          },
        },
      },
    },
  },
}
GameUI.definition.pages[#GameUI.definition.pages + 1] = {
  id = "mcpvp-mace",
  title = "Mace",
  columns = 1,
  sections = {
    {
      title = "Combo de elytra",
      components = {
        {
          kind = "button",
          title = "Foguete — iniciar / parar",
          action = "onRocket",
          description = "Escolhe um alvo visível com rota livre, voa, troca para peitoral e golpeia em queda. Exige mace e foguetes na barra, elytra e peitoral.",
        },
      },
    },
    {
      title = "Ataque de queda",
      components = {
        { kind = "toggle", title = "Mace automática", key = "MCAutoMace", description = "Equipa e golpeia na janela de queda, com alcance e caminho livres." },
        { kind = "toggle", title = "Trocar elytra pelo peitoral", key = "MCMaceChest", description = "Troca antes do golpe e aguarda o fim do voo." },
      },
    },
  },
}
local miniComponents = {
  {
    kind = "toggle",
    title = "Configurar atalhos",
    key = "MCMiniSettings",
    mobileOnly = true,
    description = "Escolha os botões flutuantes e ajuste sua aparência.",
  },
}
GameUI.__config = {
  schema = { MCMiniSettings = "boolean" },
  legacy = { "MCAdvancedSettings", "MCAppleBallVisible", "MCAppleBallScale", "MCAppleBallSquare", "MCAppleBallX", "MCAppleBallY" },
  defaults = { MCMiniSettings = false },
}
for _, ball in ipairs(miniBalls) do
  local visibleKey = ball.prefix .. "Visible"
  GameUI.__config.schema[visibleKey] = "boolean"
  GameUI.__config.schema[ball.scaleKey] = "miniScale"
  GameUI.__config.schema[ball.squareKey] = "boolean"
  GameUI.__config.defaults[ball.scaleKey] = 1
  GameUI.__config.defaults[ball.squareKey] = false
  GameUI.__config.schema[ball.prefix .. "X"] = "position"
  GameUI.__config.schema[ball.prefix .. "Y"] = "position"
  GameUI.__config.defaults[visibleKey] = ball.action == "onRocket"
  miniComponents[#miniComponents + 1] = {
    kind = "toggle",
    title = ball.title,
    key = visibleKey,
    parentKey = "MCMiniSettings",
    description = ball.description or (ball.action == "onStopPvP" and "Encerra o combate atual." or "Mostra o botão flutuante desta função."),
    mobileOnly = true,
  }
  miniComponents[#miniComponents + 1] = {
    kind = "slider",
    title = "Tamanho",
    key = ball.scaleKey,
    parentKey = visibleKey,
    min = 0.5,
    max = 2,
    increment = 0.05,
    valueName = "x",
    mobileOnly = true,
  }
  miniComponents[#miniComponents + 1] = { kind = "toggle", title = "Formato quadrado", key = ball.squareKey, parentKey = visibleKey, mobileOnly = true }
  if ball.action == "onWindFeet" then
    miniComponents[#miniComponents + 1] = {
      kind = "toggle",
      title = "Trocar para Wind Burst após vento",
      key = "MCMaceWindSwap",
      parentKey = visibleKey,
      description = "Equipa a mace de Wind Burst após usar o vento.",
      mobileOnly = true,
    }
  end

end
GameUI.definition.pages[#GameUI.definition.pages + 1] = {
  id = "mcpvp-mini",
  title = "Atalhos na tela",
  columns = 1,
  sections = { { components = miniComponents } },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition" }, requires = {} }
return GameUI
