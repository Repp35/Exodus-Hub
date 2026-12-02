-- [[ universal section ]]
--!optimize 2
-- @modules sectionjumping
local Section = {}
Section.definition = {
  column = 1,
  title = "Jump & Gravity",
  components = {
    {
      kind = "toggle",
      title = "Jump Power",
      description = "Define a força do pulo.",
      key = "UniversalJumpPowerEnabled",
      shortcutKey = "JumpPowerKeybind",
    },
    {
      kind = "scroll",
      title = "Jump Power",
      key = "UniversalJumpPower",
      parentKey = "UniversalJumpPowerEnabled",
      min = 0,
      max = 300,
      increment = 1,
    },
    {
      kind = "toggle",
      title = "Infinite Jump",
      description = "Permite pular no ar.",
      key = "UniversalInfiniteJump",
      shortcutKey = "InfiniteJumpKeybind",
    },
    {
      kind = "toggle",
      title = "Auto Jump",
      description = "Pula novamente ao tocar o chão.",
      key = "AutoJump",
      shortcutKey = "JumpKeybind",
    },
    {
      kind = "toggle",
      title = "Gravity",
      description = "Valores menores deixam a queda mais lenta.",
      key = "UniversalGravityEnabled",
      shortcutKey = "GravityKeybind",
    },
    {
      kind = "scroll",
      title = "Gravity",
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
