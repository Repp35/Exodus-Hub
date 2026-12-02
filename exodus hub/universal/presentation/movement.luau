-- [[ universal section ]]
--!optimize 2
-- @modules sectionmovement
local Section = {}
Section.definition = {
  column = 1,
  title = "Movimento",
  components = {
    {
      kind = "toggle",
      title = "Speed",
      description = "Define a velocidade ao andar.",
      key = "UniversalSpeedEnabled",
      desktopExpanded = true,
      shortcutKey = "SpeedKeybind",
    },
    {
      kind = "scroll",
      title = "Speed",
      key = "UniversalSpeed",
      parentKey = "UniversalSpeedEnabled",
      min = 0,
      max = 200,
      increment = 1,
      valueName = "studs/s",
    },
    { kind = "toggle", title = "Fly", description = "Permite voar.", key = "UniversalFly", shortcutKey = "FlyKeybind" },
    {
      kind = "scroll",
      title = "Fly Speed",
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
      title = "Noclip",
      description = "Atravessa paredes e objetos.",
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
