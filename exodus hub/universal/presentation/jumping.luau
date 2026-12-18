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
      title = "Mini Auto Jump",
      description = "Mostra o botão flutuante de Auto Jump.",
      key = "UniversalAutoJumpMiniVisible",
      parentKey = "AutoJump",
    },
    {
      kind = "slider",
      title = "Tamanho da Mini UI",
      key = "UniversalAutoJumpMiniScale",
      parentKey = "UniversalAutoJumpMiniVisible",
      min = 0.5,
      max = 2,
      increment = 0.05,
      valueName = "x",
    },
    { kind = "toggle", title = "Formato quadrado", key = "UniversalAutoJumpMiniSquare", parentKey = "UniversalAutoJumpMiniVisible" },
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
Section.miniBalls = {
  {
    id = "universalAutoJump",
    label = "JUMP",
    option = "AutoJump",
    visibleKey = "UniversalAutoJumpMiniVisible",
    xKey = "UniversalAutoJumpMiniX",
    yKey = "UniversalAutoJumpMiniY",
    scaleKey = "UniversalAutoJumpMiniScale",
    squareKey = "UniversalAutoJumpMiniSquare",
    onColor = "jumpOn",
    offColor = "jumpOff",
    textSize = 15,
    defaultX = 86,
    offsetY = -32,
  },
}
Section.__config = {
  schema = {
    UniversalAutoJumpMiniVisible = "boolean",
    UniversalAutoJumpMiniX = "position",
    UniversalAutoJumpMiniY = "position",
    UniversalAutoJumpMiniScale = "miniScale",
    UniversalAutoJumpMiniSquare = "boolean",
  },
  defaults = { UniversalAutoJumpMiniVisible = false, UniversalAutoJumpMiniScale = 1, UniversalAutoJumpMiniSquare = true },
}
for _, component in ipairs(Section.definition.components) do
  if component.shortcutKey then
    Section.__config.schema[component.shortcutKey] = "keyCode"
    Section.__config.defaults[component.shortcutKey] = component.shortcutKey == "JumpKeybind" and Enum.KeyCode.J or Enum.KeyCode.Unknown
  end
end
Section.translations = {
  ["en-US"] = {
    ["Mostra o botão flutuante de Auto Jump."] = "Shows the Auto Jump floating button.",
    ["Tamanho da Mini UI"] = "Mini UI size",
    ["Formato quadrado"] = "Square shape",
  },
  ["pt-BR"] = { ["Mini Auto Jump"] = "Mini UI do Auto Jump" },
}
function Section.setup() return true end
Section.__contract = { section = 20, provides = { "setup" }, data = { "definition", "miniBalls", "translations" }, requires = {} }
return Section
