-- [[ universal section ]]
--!optimize 2
-- @modules sectiontools
local Section = {}
Section.definition = {
  column = 1,
  title = "Ferramentas",
  components = {
    {
      kind = "toggle",
      title = "Anti AFK",
      description = "Evita desconexão por inatividade.",
      key = "AntiAFK",
      shortcutKey = "AntiAFKKeybind",
    },
    {
      kind = "group",
      id = "dumper",
      title = "Dumper",
      description = "Scripts, remotes, animações, assets e estrutura do jogo. Extras pesados são configuráveis.",
    },
    {
      kind = "toggle",
      title = "Decompilar pelo executor",
      description = "Ativado: salva apenas código decompilado, sem bytecode.",
      key = "DumperDecompileLocal",
      parentId = "dumper",
    },
    {
      kind = "toggle",
      title = "Otimização extrema",
      description = "Máximo desempenho: desliga a renderização 3D, sombras, luzes, partículas e sons durante o dump e restaura tudo no fim. A tela 3D fica apagada enquanto coleta.",
      key = "DumperExtremeOptimization",
      parentId = "dumper",
    },
    {
      kind = "toggle",
      title = "Salvar UIs",
      description = "Serializa cada Gui em ui/. Desligar acelera em jogos com muita interface.",
      key = "DumperSaveUI",
      parentId = "dumper",
    },
    {
      kind = "toggle",
      title = "Salvar modelos 3D",
      description = "Serializa cada Model/Tool em models/. Pode demorar muito em mapa grande; a estrutura já vai no índice.",
      key = "DumperSaveModels",
      parentId = "dumper",
    },
    {
      kind = "toggle",
      title = "Salvar keyframes",
      description = "Serializa KeyframeSequences em animations/keyframes/.",
      key = "DumperSaveKeyframes",
      parentId = "dumper",
    },
    {
      kind = "toggle",
      title = "Propriedades das instâncias",
      description = "Salva propriedades e atributos no índice. Desligar acelera muito e mantém assets, remotes e scripts.",
      key = "DumperSaveProperties",
      parentId = "dumper",
    },
    {
      kind = "toggle",
      title = "Árvore de hierarquia",
      description = "Salva index/tree.txt legível.",
      key = "DumperSaveTree",
      parentId = "dumper",
    },
    {
      kind = "toggle",
      title = "Coletar views do executor",
      description = "Usa getinstances/getnilinstances e afins. Desligar acelera, mas perde nil instances.",
      key = "DumperCollectExecutorViews",
      parentId = "dumper",
    },
    {
      kind = "click",
      title = "Iniciar dump",
      description = "Inicia com as opções acima.",
      action = "dumper",
      parentId = "dumper",
    },
  },
}
Section.__config = {
  schema = {},
  defaults = {},
}
for _, component in ipairs(Section.definition.components) do
  if component.shortcutKey then
    Section.__config.schema[component.shortcutKey] = "keyCode"
    Section.__config.defaults[component.shortcutKey] = component.shortcutKey == "JumpKeybind" and Enum.KeyCode.J or Enum.KeyCode.Unknown
  end
end
function Section.setup() return true end
Section.__contract = { section = 60, provides = { "setup" }, data = { "definition" }, requires = {} }
return Section
