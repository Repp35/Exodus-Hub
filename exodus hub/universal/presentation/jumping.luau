-- [[ universal section ]]
--!optimize 2
-- @modules sectionjumping
local Section = {}
Section.definition = {
  column = 1,
  title = "Pulos e gravidade",
  components = {
    {
      kind = "toggle",
      title = "Força do pulo",
      description = "Ajusta o impulso do pulo (Jump Power).",
      key = "UniversalJumpPowerEnabled",
      shortcutKey = "JumpPowerKeybind",
    },
    {
      kind = "scroll",
      title = "Impulso do pulo",
      key = "UniversalJumpPower",
      parentKey = "UniversalJumpPowerEnabled",
      min = 0,
      max = 300,
      increment = 1,
    },
    {
      kind = "toggle",
      title = "Pular no ar",
      description = "Permite pular novamente sem tocar o chão (Infinite Jump).",
      key = "UniversalInfiniteJump",
      shortcutKey = "InfiniteJumpKeybind",
    },
    {
      kind = "toggle",
      title = "Pular automaticamente",
      description = "Repete o pulo sempre que o personagem toca o chão (Auto Jump).",
      key = "AutoJump",
      shortcutKey = "JumpKeybind",
    },
    {
      kind = "toggle",
      title = "Gravidade",
      description = "Valores menores deixam a queda mais lenta.",
      key = "UniversalGravityEnabled",
      shortcutKey = "GravityKeybind",
    },
    {
      kind = "scroll",
      title = "Intensidade da gravidade",
      key = "UniversalGravity",
      parentKey = "UniversalGravityEnabled",
      min = 0,
      max = 400,
      increment = 1,
      valueName = "studs/s²",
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
Section.__contract = { section = 20, provides = { "setup" }, data = { "definition" }, requires = {} }
return Section
