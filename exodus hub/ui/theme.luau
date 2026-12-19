-- [[ ui/theme: the purely visual layer, modeled on Fluent UI's theme
-- system. A theme is a complete table of SEMANTIC tokens per
-- element/state (Panel, Element, ToggleToggled, DropdownOption, ...)
-- plus the visual definitions that belong with them: transparency,
-- blur (acrylic), outline logic and parameters, gradients, effects
-- and corner radius. Secondary text is the Text color with
-- transparency, never a gray token.
--
-- Structure/logic is NOT here: sizes, layout, font, text sizes,
-- layers, dropdown geometry and motion timing are fixed in ui/spec,
-- so swapping the theme can only repaint, never move, resize,
-- re-font or re-time the UI.
--
-- Adding a theme = another table in Theme.themes with the same
-- keys; missing keys fall back to the default theme (deep merge in
-- Theme.setTheme). Theme.current is the active theme and is mutated
-- in place by setTheme, so references captured at creation keep
-- reading the active values for anything built afterwards. Live
-- repaint of already-built instances (Fluent's ThemeTag registry)
-- is not wired yet: setTheme before building, or rebuild. ]]
--!optimize 2

local Theme = {}

local function rgb(r, g, b)
  return Color3.fromRGB(r, g, b)
end

-- The default (and currently only) theme. Every value is the exact
-- visual value the UI already used; tokens are named by where they
-- are used, Fluent-style, not by raw palette names.
local Exodus = {
  Name = "Exodus",

  Accent = rgb(150, 122, 255),
  AccentPink = rgb(244, 114, 182),
  Text = rgb(240, 240, 255),
  Icon = rgb(220, 230, 255),
  Warning = rgb(234, 179, 8),
  Success = rgb(34, 197, 94),
  Error = rgb(239, 68, 68),

  Panel = rgb(18, 14, 38),
  TitleBar = rgb(28, 22, 56),
  TitleBarLine = rgb(104, 88, 168),
  HeaderButton = rgb(52, 44, 102),
  HeaderButtonActive = rgb(150, 122, 255),
  PageButton = rgb(52, 44, 102),
  CloseButton = rgb(190, 52, 72),
  CloseButtonText = rgb(255, 200, 200),
  CloseButtonBorder = rgb(250, 160, 170),
  ReloadButtonBorder = rgb(168, 178, 255),
  ReloadButton = rgb(76, 84, 186),
  FloatingButton = rgb(34, 28, 68),
  Readout = rgb(28, 22, 56),
  Scrollbar = rgb(196, 140, 255),

  Element = rgb(38, 32, 76),
  ElementHover = rgb(50, 42, 98),
  ElementBorder = rgb(128, 112, 198),
  InElementBorder = rgb(128, 112, 198),
  Hover = rgb(50, 42, 98),
  HoverChange = 0.05,
  PressChange = 0.09,
  -- Interaction states shared by every component: one focus ring,
  -- one active indicator, one pressed fill, one section accent.
  FocusRing = rgb(205, 180, 255),
  ActiveIndicator = rgb(244, 160, 205),
  Pressed = rgb(64, 54, 120),
  InputFocused = rgb(44, 38, 88),
  SectionAccent = rgb(214, 140, 230),
  Shadow = Color3.new(0, 0, 0),

  ToggleSlider = rgb(84, 72, 140),
  ToggleToggled = rgb(178, 128, 255),
  ToggleThumb = rgb(240, 240, 255),
  CheckboxOff = rgb(84, 72, 140),
  CheckboxOn = rgb(232, 130, 205),
  CheckboxBorder = rgb(240, 160, 215),
  Checkmark = rgb(220, 230, 255),

  SliderRail = rgb(62, 54, 112),
  SliderFill = rgb(190, 132, 255),
  SliderThumb = rgb(240, 240, 255),
  SelectionTrack = rgb(34, 28, 68),
  SelectionThumb = rgb(170, 130, 255),

  DropdownFrame = rgb(42, 36, 84),
  DropdownHolder = rgb(42, 36, 84),
  DropdownBorder = rgb(128, 112, 198),
  DropdownOption = rgb(42, 36, 84),
  DropdownOptionText = rgb(240, 240, 255),
  DropdownSelected = rgb(96, 74, 150),
  DropdownSearch = rgb(34, 28, 68),

  Input = rgb(34, 28, 68),
  InputText = rgb(240, 240, 255),
  InputPlaceholder = rgb(240, 240, 255),
  InputIndicator = rgb(214, 140, 230),
  Keybind = rgb(34, 28, 68),

  Dialog = rgb(40, 34, 80),
  DialogHolder = Color3.new(0, 0, 0),
  DialogHolderLine = rgb(128, 112, 198),
  DialogButton = rgb(52, 44, 102),
  DialogButtonPrimary = rgb(170, 130, 255),
  DialogButtonBorder = rgb(128, 112, 198),
  DialogBorder = rgb(128, 112, 198),
  DialogScrollbar = rgb(196, 140, 255),

  Notification = rgb(44, 38, 88),
  NotificationBorder = rgb(198, 168, 240),
  NotificationTitle = Color3.new(1, 1, 1),
  NotificationText = rgb(240, 240, 255),
  ToastInfo = rgb(84, 96, 205),
  ToastSuccess = rgb(36, 150, 96),
  ToastWarning = rgb(176, 118, 44),
  ToastError = rgb(205, 64, 84),
  ToastText = Color3.new(1, 1, 1),
  NotificationScrollbar = Color3.new(1, 1, 1),

  MiniPanel = rgb(28, 22, 56),
  MiniHeader = rgb(38, 32, 76),
  MiniGlow = rgb(196, 140, 255),
  MiniAccentLine = rgb(244, 114, 182),
  MiniButtonOn = rgb(34, 197, 94),
  MiniButtonOff = rgb(239, 68, 68),
  MiniText = Color3.new(1, 1, 1),

  ProgressFill = rgb(214, 140, 230),
  Divider = rgb(122, 106, 188),
  ColorCursor = rgb(240, 240, 255),
  ColorCursorBorder = rgb(18, 18, 44),

  AbilityOn = rgb(24, 157, 73),
  AbilityOff = rgb(180, 34, 46),
  AbilityStateOn = rgb(60, 230, 115),
  AbilityStateOff = rgb(255, 100, 100),
  AbilityText = Color3.new(1, 1, 1),

  SelectorColors = {
    CPS = rgb(170, 130, 255),
    CPF = rgb(236, 72, 153),
    MS = rgb(234, 179, 8),
    Auto = rgb(16, 154, 201),
    Toggle = rgb(214, 140, 230),
    Hold = rgb(236, 72, 153),
  },
  ParticleColors = {
    rgb(150, 140, 230),
    rgb(190, 150, 240),
    rgb(235, 160, 205),
    rgb(140, 175, 235),
  },

  -- Every resting transparency, surface and text. Animation
  -- endpoints (0 shown / 1 hidden) and invisible containers stay
  -- in code; they are states, not material.
  Transparency = {
    Panel = 0.04,
    Element = 0.08,
    FloatingButton = 0.1,
    FloatingButtonOpen = 0.6,
    HeaderButton = 0.3,
    CloseButton = 0.15,
    ReloadButton = 0.1,
    Readout = 0.2,
    DropdownSelected = 0,
    MiniHeader = 0.05,
    MiniGlow = 0.92,
    Dialog = 0.02,
    DialogHolder = 0.42,
    Toast = 0.12,
    NotificationProgressTrack = 0.8,
    ParticleNear = 0.2,
    ParticleFar = 0.5,
    DisabledIcon = 0.7,
    Disabled = 0.45,
    Shadow = 0.55,
    Divider = 0.15,
    AbilityButton = 0.3,
    AbilityStateStroke = 0.2,
    AbilityCaptionStroke = 0.45,
    SecondaryText = 0.4,
    HubText = 0.35,
    AuthorText = 0.22,
    PageText = 0,
    SectionText = 0.25,
    ControlText = 0,
    BodyText = 0.1,
    DescriptionText = 0.4,
  },

  -- Blur / acrylic: every transparency has blur behind it.
  -- Enabled=false removes surface blur; the modal keeps its own
  -- definition.blur behavior and only reads strength/color/size.
  Blur = {
    Enabled = true,
    Strength = Enum.UIBlurStrength.Heavy,
    Color = Color3.new(1, 1, 1),
    ModalSceneSize = 18,
  },

  Outline = {
    Thickness = 1,
    ThicknessEmphasis = 1.5,
    ThicknessStrong = 2,
    GradientRotation = 20,
    GradientRotationAnimated = 40,
    GradientDuration = 8,
    NotificationThickness = 1.5,
    NotificationInset = 1,
    HueFallback = 0.69,
    SaturationFallback = 0.5,
    SaturationMin = 0.35,
    SaturationMax = 0.8,
    BrightnessLift = 0.24,
    BrightnessMin = 0.4,
    BrightnessMax = 0.64,
    BrightnessDarkenAbove = 0.72,
    BrightnessDarkenFactor = 0.7,
    InteractionBrightnessMax = 0.72,
    GradientHueShift = 0.025,
  },

  Effects = {
    AbilityLerp = 0.65,
    PressScale = 0.98,
    ButtonPressScale = 0.97,
    HoverScale = 1,
    PopScale = 1,
    Particles = {
      FarChance = 0.6,
      NearSizeMin = 4,
      NearSizeMax = 6,
      FarSizeMin = 2,
      FarSizeMax = 3,
      NearDurationMin = 3,
      NearDurationMax = 5,
      FarDurationMin = 5,
      FarDurationMax = 9,
      Drift = 0.15,
    },
  },

  Radius = {
    Panel = 14,
    Card = 10,
    Control = 8,
    Pill = 999,
    Checkbox = 8,
    TitleBar = 14,
    HeaderButton = 9,
    CloseButton = 6,
    ReloadButton = 8,
    PageButton = 6,
    Readout = 8,
    MiniPanel = 14,
    MiniGlow = 18,
    MiniButton = 10,
    MiniAccentLine = 1,
    ColorCursor = 6,
    DisplayStripe = 2,
    NotificationProgress = 2,
    Toast = 12,
    Notification = 12,
  },
}

Theme.themes = { Exodus = Exodus }
Theme.defaultName = "Exodus"
Theme.current = {}
Theme.currentName = nil

-- Compatibility aliases for the api.ui custom surface and any
-- external reader of the old palette names. Stable tables, updated
-- in place on setTheme; internal UI reads semantic tokens instead.
Theme.COLORS = {}
Theme.TRANSPARENCY = {}
Theme.BLUR = {}
Theme.OUTLINE = {}
Theme.EFFECTS = {}
Theme.RADIUS = {}
Theme.PARTICLE_COLORS = {}
Theme.SELECTOR_COLORS = {}

local function isPlainTable(value)
  return type(value) == "table" and getmetatable(value) == nil
end

local function resolve(defaults, overrides)
  local out = {}
  for key, value in pairs(defaults) do
    if isPlainTable(value) then
      out[key] = resolve(value, isPlainTable(overrides and overrides[key]) and overrides[key] or nil)
    elseif overrides and overrides[key] ~= nil then
      out[key] = overrides[key]
    else
      out[key] = value
    end
  end
  if overrides then
    for key, value in pairs(overrides) do
      if out[key] == nil then
        out[key] = value
      end
    end
  end
  return out
end

local function refill(target, source)
  table.clear(target)
  for key, value in pairs(source) do
    target[key] = value
  end
  return target
end

-- setTheme(name) or setTheme(table). Repaints nothing already built
-- (no ThemeTag registry yet); everything created afterwards, and
-- every function reading Theme.current at call time, uses it.
function Theme.setTheme(theme)
  local name, definition
  if type(theme) == "string" then
    name, definition = theme, Theme.themes[theme]
    assert(definition, "Unknown theme: " .. theme)
  else
    definition = theme or {}
    name = definition.Name or Theme.defaultName
  end
  local resolved = resolve(Exodus, definition)
  refill(Theme.TRANSPARENCY, resolved.Transparency)
  refill(Theme.BLUR, resolved.Blur)
  refill(Theme.OUTLINE, resolved.Outline)
  refill(Theme.EFFECTS, resolved.Effects)
  refill(Theme.RADIUS, resolved.Radius)
  refill(Theme.PARTICLE_COLORS, resolved.ParticleColors)
  refill(Theme.SELECTOR_COLORS, resolved.SelectorColors)
  resolved.Transparency, resolved.Blur, resolved.Outline = Theme.TRANSPARENCY, Theme.BLUR, Theme.OUTLINE
  resolved.Effects, resolved.Radius = Theme.EFFECTS, Theme.RADIUS
  resolved.ParticleColors, resolved.SelectorColors = Theme.PARTICLE_COLORS, Theme.SELECTOR_COLORS
  refill(Theme.current, resolved)
  Theme.currentName = name
  local T = Theme.current
  refill(Theme.COLORS, {
    icon = T.Icon,
    bg = T.Panel,
    header = T.TitleBar,
    card = T.Element,
    cardHover = T.ElementHover,
    accent = T.Accent,
    accentPink = T.AccentPink,
    autoMode = T.SelectorColors.Auto,
    green = T.Success,
    red = T.Error,
    redDark = T.CloseButton,
    text = T.Text,
    border = T.ElementBorder,
    btnBlue = T.ReloadButton,
    btnDark = T.HeaderButton,
    toggleOn = T.ToggleToggled,
    toggleOff = T.ToggleSlider,
    checkboxOn = T.CheckboxOn,
    checkboxOff = T.CheckboxOff,
    checkboxBorder = T.CheckboxBorder,
    checkmark = T.Checkmark,
    darkOn = rgb(151, 66, 221),
    darkOff = rgb(52, 34, 87),
    jumpOn = rgb(16, 154, 201),
    jumpOff = rgb(24, 72, 105),
    upDash = rgb(226, 135, 36),
    hold = T.SelectorColors.Hold,
    inputBg = T.Input,
    surface = T.TitleBar,
    raised = T.HeaderButton,
    hover = T.Hover,
    thumb = T.ToggleThumb,
    warning = T.Warning,
  })
  Theme.BASE = T.Panel
  return Theme.current
end

Theme.setTheme(Theme.defaultName)

-- Outline/interaction color logic (original appearance math,
-- ui-audit/appearance.luau), parameterized by Theme.OUTLINE and
-- the HoverChange/PressChange deltas above.
function Theme.borderColor(background)
  local O = Theme.OUTLINE
  local hue, saturation, value = background:ToHSV()
  if saturation < 0.1 then
    hue, saturation = O.HueFallback, O.SaturationFallback
  end
  saturation = math.clamp(saturation, O.SaturationMin, O.SaturationMax)
  local brightness = value > O.BrightnessDarkenAbove and value * O.BrightnessDarkenFactor
    or math.clamp(value + O.BrightnessLift, O.BrightnessMin, O.BrightnessMax)
  return Color3.fromHSV(hue, saturation, brightness)
end
function Theme.interactionColor(background, pressed)
  local hue, saturation, value = Theme.borderColor(background):ToHSV()
  local delta = pressed and Theme.current.PressChange or Theme.current.HoverChange
  return Color3.fromHSV(hue, saturation, math.min(Theme.OUTLINE.InteractionBrightnessMax, value + delta))
end
function Theme.borderGradient(background, strength)
  local hue, saturation = background:ToHSV()
  local color = strength and strength > 0 and Theme.interactionColor(background, strength > 1) or Theme.borderColor(background)
  local _, tint, value = color:ToHSV()
  if saturation < 0.1 then
    hue = Theme.OUTLINE.HueFallback
  end
  local shift = Theme.OUTLINE.GradientHueShift
  return ColorSequence.new(Color3.fromHSV((hue - shift) % 1, tint, value), Color3.fromHSV((hue + shift) % 1, tint, value))
end

return Theme
