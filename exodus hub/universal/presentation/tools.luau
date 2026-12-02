-- [[ universal section ]]
--!optimize 2
-- @modules sectiontools
local Section = {}
Section.definition = {
  column = 1,
  title = "Utilidades",
  components = {
    {
      kind = "toggle",
      title = "Manter sessão ativa",
      description = "Mantém a sessão ativa quando você fica parado (Anti AFK).",
      key = "AntiAFK",
      shortcutKey = "AntiAFKKeybind",
    },
    {
      kind = "toggle",
      title = "Exportar scripts (Dumper)",
      description = "Abra as opções para configurar e iniciar a exportação.",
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
      title = "Iniciar exportação",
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
