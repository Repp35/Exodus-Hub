-- [[ gameui ]]
--!optimize 2
local GameUI = {}
local miniBalls = {
  { title = "Maçã ao parar", label = "MAÇÃ", key = "MCAutoApple", prefix = "MCAppleBall" },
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
    title = "Lançar pérola",
    label = "LANÇAR\nPÉROLA",
    action = "onThrowPearl",
    prefix = "MCThrowPearlBall",
    description = "Lança uma pérola na direção da mira.",
  },
  { title = "Encerrar PvP", label = "ENCERRAR\nPVP", action = "onStopPvP", prefix = "MCStopPvPBall" },
}
for _, mini in ipairs(miniBalls) do
  mini.mobileOnly = true
  mini.textSize = 14
  if mini.action == "onThrowPearl" then
    mini.offColor, mini.pulse = "accent", true
  end
  mini.id = mini.prefix
  mini.visibleKey = mini.prefix .. "Visible"
  mini.xKey, mini.yKey = mini.prefix .. "X", mini.prefix .. "Y"
  mini.scaleKey, mini.squareKey = mini.prefix .. "Scale", mini.prefix .. "Square"
end
GameUI.definition = {
  miniBalls = miniBalls,
  pageOrder = { "mcpvp", "mcpvp-mini" },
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
              description = "Continua o combate após os ataques de confirmação.",
            },
            {
              kind = "toggle",
              title = "Crítico automático",
              key = "MCAutoCrit",
              description = "Prepara um crítico para cada ataque solicitado.",
            },

          },
        },
        {
          title = "Mira",
          column = 2,
          components = {
            {
              kind = "toggle",
              title = "Favorecer a lateral",
              key = "MCAimSide",
              description = "Corrige a mira para o lado fora do olhar do oponente.",
            },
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
              description = "Usa uma pérola para alcançar o oponente.",
            },
          },
        },
        {
          title = "Sobrevivência",
          column = 2,
          components = {
            { kind = "toggle", title = "Maçã ao parar", key = "MCAutoApple", description = "Come parado, no chão e com vida incompleta." },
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
              description = "Usa pérola e maçã para escapar com pouca vida.",
            },
          },
        },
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
  schema = { MCMiniSettings = "boolean", MCAdvancedSettings = "boolean" },
  defaults = { MCMiniSettings = false, MCAdvancedSettings = false },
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
  GameUI.__config.defaults[visibleKey] = false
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

end
GameUI.definition.pages[#GameUI.definition.pages + 1] = {
  id = "mcpvp-mini",
  title = "Atalhos na tela",
  columns = 1,
  sections = { { components = miniComponents } },
}
local sections = GameUI.definition.pages[1].sections
sections[#sections + 1] = {
  title = "Ações",
  column = 1,
  components = {
    { kind = "button", title = "Lançar pérola", action = "onThrowPearl", description = "Lança na direção da mira." },
    { kind = "button", title = "Encerrar PvP", action = "onStopPvP", description = "Cancela as ações e libera o alvo." },
  },
}
sections[#sections + 1] = {
  title = "Ajustes",
  column = 2,
  components = {
    { kind = "toggle", title = "Avançado", key = "MCAdvancedSettings", description = "Ajuste o início do combate e os críticos." },
    {
      kind = "slider",
      title = "Ataques para iniciar",
      key = "MCCombatStartHits",
      parentKey = "MCAdvancedSettings",
      min = 2,
      max = 5,
      increment = 1,
      description = "Acertos manuais confirmados no mesmo alvo.",
    },
    {
      kind = "slider",
      title = "Intervalo de confirmação",
      key = "MCCombatStartWindow",
      parentKey = "MCAdvancedSettings",
      min = 0.5,
      max = 3,
      increment = 0.1,
      valueName = "s",
      description = "Tempo máximo entre os acertos iniciais.",
    },
    {
      kind = "toggle",
      title = "Pular para o crítico",
      key = "MCCritJump",
      parentKey = "MCAdvancedSettings",
      description = "Permite um pulo por ataque, com a arma carregada.",
    },
  },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition" }, requires = {} }
return GameUI
