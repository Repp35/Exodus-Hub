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
      kind = "toggle",
      title = "Dumper",
      description = "Configura e inicia a captura dos scripts.",
      key = "DumperSettingsExpanded",
    },
    {
      kind = "toggle",
      title = "Decompilar pelo executor",
      description = "Ativado: salva apenas código decompilado, sem bytecode.",
      key = "DumperDecompileLocal",
      parentKey = "DumperSettingsExpanded",
    },
    {
      kind = "toggle",
      title = "Otimização extrema",
      description = "Reduz efeitos 3D durante o dump preservando a interface e a física.",
      key = "DumperExtremeOptimization",
      parentKey = "DumperSettingsExpanded",
    },
    {
      kind = "click",
      title = "Iniciar dump",
      description = "Salva somente o formato selecionado.",
      action = "dumper",
      parentKey = "DumperSettingsExpanded",
    },
  },
}
Section.__config = {
  schema = { DumperSettingsExpanded = "boolean" },
  defaults = { DumperSettingsExpanded = false },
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
