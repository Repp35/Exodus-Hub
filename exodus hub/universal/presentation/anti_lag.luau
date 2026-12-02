-- [[ universal section ]]
--!optimize 2
-- @modules sectionantilag
local Section = {}
Section.definition = {
  column = 1,
  title = "Anti Lag",
  components = {
    {
      kind = "toggle",
      title = "Anti lag",
      key = "AntiLagEnabled",
      description = "Renderização a 300 studs, materiais simples, sem luzes ou sombras.",
    },
    {
      kind = "toggle",
      title = "Remover texturas",
      key = "AntiLagRemoveTextures",
      parentKey = "AntiLagEnabled",
      description = "Opcional. Desligue para restaurar as texturas mantendo o anti lag ativo.",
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
Section.__contract = { section = 10, provides = { "setup" }, data = { "definition" }, requires = {} }
return Section
