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
      title = "Dumper",
      description = "Configure as opções e inicie a captura dos scripts.",
      key = "DumperSettingsExpanded",
    },
    {
      kind = "toggle",
      title = "Decompilar pelo executor",
      description = "Salva também o código legível usando o decompilador disponível no executor.",
      key = "DumperDecompileLocal",
      parentKey = "DumperSettingsExpanded",
    },
    {
      kind = "click",
      title = "Iniciar dump",
      description = "Salva bytecode bruto e os códigos decompilados quando a opção estiver ligada.",
      action = "dumper",
      parentKey = "DumperSettingsExpanded",
    },
  },
}
Section.__config = {
  schema = { DumperSettingsExpanded = "boolean" },
  defaults = { DumperSettingsExpanded = false },
  persistent = { DumperSettingsExpanded = false },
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
