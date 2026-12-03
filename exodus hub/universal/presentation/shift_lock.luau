--!optimize 2
-- @modules sectionshiftlock

local Section = {}
Section.definition = {
  column = 1,
  title = "Shift Lock",
  components = {
    {
      kind = "toggle",
      title = "Shift Lock universal",
      description = "Adiciona um Shift Lock independente do jogo.",
      key = "UniversalShiftLockEnabled",
    },
    { kind = "label", title = "Controles", parentKey = "UniversalShiftLockEnabled", desktopOnly = true },
    {
      kind = "toggle",
      title = "Ativado",
      key = "UniversalShiftLockActive",
      parentKey = "UniversalShiftLockEnabled",
      desktopOnly = true,
    },
    {
      kind = "keybind",
      title = "Tecla do Shift Lock",
      description = "Atalho adicional. O Shift Lock do jogo continua independente.",
      key = "ShiftLockKeybind",
      parentKey = "UniversalShiftLockEnabled",
      desktopOnly = true,
    },
    { kind = "label", title = "Botão no mobile", parentKey = "UniversalShiftLockEnabled", mobileOnly = true },
    {
      kind = "slider",
      title = "Tamanho do botão",
      key = "ShiftLockButtonScale",
      parentKey = "UniversalShiftLockEnabled",
      mobileOnly = true,
      min = 0.5,
      max = 2,
      increment = 0.05,
      valueName = "x",
    },
    {
      kind = "toggle",
      title = "Travar posição",
      description = "Fixa a posição sem desativar o botão.",
      key = "ShiftLockButtonLocked",
      parentKey = "UniversalShiftLockEnabled",
      mobileOnly = true,
    },
    {
      kind = "toggle",
      title = "Vibração",
      description = "Vibra ao ligar e desligar, se o aparelho oferecer suporte.",
      key = "ShiftLockVibration",
      parentKey = "UniversalShiftLockEnabled",
      mobileOnly = true,
    },
  },
}
function Section.setup() return true end
Section.translations = {
  ["en-US"] = {
    ["Controles"] = "Controls",
    ["Botão no mobile"] = "Mobile button",
    ["Shift Lock universal"] = "Universal Shift Lock",
    ["Adiciona um Shift Lock independente do jogo."] = "Adds a Shift Lock independent of the game's controls.",
    ["Ativado"] = "Active",
    ["Tecla do Shift Lock"] = "Shift Lock key",
    ["Atalho adicional. O Shift Lock do jogo continua independente."] = "Additional shortcut. The game's Shift Lock stays independent.",
    ["Vibração"] = "Vibration",
    ["Vibra ao ligar e desligar, se o aparelho oferecer suporte."] = "Vibrates when toggling on and off, if supported by your device.",
    ["Tamanho do botão"] = "Button size",
  },
}
Section.__contract = { section = 35, provides = { "setup" }, data = { "definition", "translations" }, requires = {} }
return Section
