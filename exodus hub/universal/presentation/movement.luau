-- [[ universal section ]]
--!optimize 2
-- @modules sectionmovement
local Section = {}
Section.definition = {
  column = 1,
  title = "Locomoção",
  components = {
    {
      kind = "toggle",
      title = "Velocidade",
      description = "Altera a velocidade ao andar (Speed).",
      key = "UniversalSpeedEnabled",
      desktopExpanded = true,
      shortcutKey = "SpeedKeybind",
    },
    {
      kind = "scroll",
      title = "Velocidade ao andar",
      key = "UniversalSpeed",
      parentKey = "UniversalSpeedEnabled",
      min = 0,
      max = 200,
      increment = 1,
      valueName = "studs/s",
    },
    { kind = "toggle", title = "Voar", description = "Movimente-se pelo ar (Fly).", key = "UniversalFly", shortcutKey = "FlyKeybind" },
    {
      kind = "scroll",
      title = "Velocidade do voo",
      description = "1x equivale a 50 studs por segundo.",
      key = "UniversalFlySpeed",
      parentKey = "UniversalFly",
      min = 0.1,
      max = 10,
      increment = 0.1,
      valueName = "x",
    },
    {
      kind = "toggle",
      title = "Atravessar objetos",
      description = "Permite passar por paredes e outras partes sólidas (Noclip).",
      key = "UniversalNoclip",
      shortcutKey = "NoclipKeybind",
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
