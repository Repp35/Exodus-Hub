-- [[ universal section ]]
--!optimize 2
-- @modules sectionantilag
local Section = {}
Section.definition = {
  column = 1,
  title = "Desempenho",
  components = {
    {
      kind = "toggle",
      title = "Anti Lag",
      key = "AntiLagEnabled",
      description = "Simplifica o cenário, remove luzes e sombras e limita a renderização a 300 studs.",
    },
    {
      kind = "toggle",
      title = "Remover texturas também",
      key = "AntiLagRemoveTextures",
      parentKey = "AntiLagEnabled",
      description = "Opcional. Desligue para manter as texturas com o Anti Lag ativo.",
    },
  },
}
Section.__config = { schema = {}, defaults = {} }
for _, component in ipairs(Section.definition.components) do
  if component.shortcutKey then
    Section.__config.schema[component.shortcutKey] = "keyCode"
    Section.__config.defaults[component.shortcutKey] = component.shortcutKey == "JumpKeybind" and Enum.KeyCode.J or Enum.KeyCode.Unknown
  end
end
function Section.setup() return true end
Section.__contract = { section = 50, provides = { "setup" }, data = { "definition" }, requires = {} }
return Section
