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
      title = "Campo de visão",
      description = "Ajusta quanto do cenário aparece na tela (FOV).",
      key = "UniversalFOVEnabled",
    },
    {
      kind = "scroll",
      title = "Ângulo de visão",
      key = "UniversalFOV",
      parentKey = "UniversalFOVEnabled",
      min = 1,
      max = 120,
      increment = 1,
      valueName = "°",
    },
    {
      kind = "number",
      title = "Sensibilidade da câmera",
      description = "1 mantém a sensibilidade padrão; valores maiores giram mais rápido.",
      key = "CameraSensitivity",
      min = 0,
      max = 10,
    },
    {
      kind = "toggle",
      title = "Zoom sem limite",
      description = "Libera a distância do zoom (Infinite Zoom).",
      key = "UniversalInfiniteZoom",
    },
    {
      kind = "toggle",
      title = "Câmera sem obstáculos",
      description = "Torna transparentes os objetos entre a câmera e o personagem (Invisicam).",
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
