-- [[ universal section ]]
--!optimize 2
-- @modules sectioncamera
local Section = {}
Section.definition = {
  column = 1,
  title = "Câmera",
  components = {
    {
      kind = "toggle",
      title = "FOV",
      description = "Ajusta o campo de visão da câmera.",
      key = "UniversalFOVEnabled",
    },
    {
      kind = "scroll",
      title = "Field of View",
      key = "UniversalFOV",
      parentKey = "UniversalFOVEnabled",
      min = 1,
      max = 120,
      increment = 1,
      valueName = "°",
    },
    {
      kind = "number",
      title = "Camera Sensitivity",
      description = "Multiplica a sensibilidade. 1 mantém o padrão.",
      key = "CameraSensitivity",
      min = 0,
      max = 10,
    },
    {
      kind = "toggle",
      title = "Infinite Zoom",
      description = "Libera o limite de zoom da câmera.",
      key = "UniversalInfiniteZoom",
    },
    {
      kind = "toggle",
      title = "Invisicam",
      description = "Oculta obstáculos entre a câmera e o personagem.",
      key = "UniversalInvisicam",
      shortcutKey = "InvisicamKeybind",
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
Section.__contract = { section = 30, provides = { "setup" }, data = { "definition" }, requires = {} }
return Section
