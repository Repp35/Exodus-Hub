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

-- The default (and currently only) theme. Tokens are named by where
-- they are used, Fluent-style, not by raw palette names. Palette
-- pass (Renan: a little more pastel, a little less dark -- a
-- little): every color below is the previous value with HSV
-- saturation x0.90 and value +0.025, hue untouched, so the
-- pink/purple identity and every base equality survive exactly:
-- Panel = Notification, TitleBar (nav) = Element (component).
local Exodus = {
  Name = "Exodus",

  Accent = rgb(143, 113, 247),
  AccentPink = rgb(242, 91, 166),
  Text = rgb(242, 242, 255),
  Icon = rgb(224, 232, 255),
  Warning = rgb(240, 190, 31),
  Success = rgb(52, 203, 108),
  Error = rgb(245, 87, 87),

  Panel = rgb(17, 12, 28),
  TitleBar = rgb(34, 26, 50),
  TitleBarLine = rgb(70, 63, 106),
  HeaderButton = rgb(49, 37, 71),
  HeaderButtonActive = rgb(143, 113, 247),
  PageButton = rgb(49, 37, 71),
  -- Close and Reload are the same component: identical base,
  -- transparency, radius and text; only the label differs.
  CloseButton = rgb(72, 59, 136),
  CloseButtonText = rgb(242, 242, 255),
  ReloadButton = rgb(72, 59, 136),
  FloatingButton = rgb(25, 19, 40),
  Readout = rgb(25, 19, 40),
  Scrollbar = rgb(143, 113, 247),

  Element = rgb(34, 26, 50),
  ElementHover = rgb(34, 26, 50),
  Hover = rgb(34, 26, 50),
  HoverChange = 0.05,
  PressChange = 0.09,
  -- Interaction states shared by every component: one focus ring,
  -- one active indicator, one pressed fill, one section accent.
  FocusRing = rgb(182, 154, 247),
  ActiveIndicator = rgb(242, 135, 191),
  Pressed = rgb(34, 26, 50),
  InputFocused = rgb(21, 21, 44),
  SectionAccent = rgb(188, 104, 206),
  Shadow = Color3.new(0, 0, 0),

  ToggleSlider = rgb(65, 52, 86),
  ToggleToggled = rgb(154, 110, 252),
  ToggleThumb = rgb(242, 242, 255),
  CheckboxOff = rgb(65, 52, 86),
  CheckboxOn = rgb(208, 108, 226),
  Checkmark = rgb(224, 232, 255),

  SliderRail = rgb(21, 21, 44),
  SliderFill = rgb(173, 110, 252),
  SliderThumb = rgb(242, 242, 255),
  SelectionTrack = rgb(25, 19, 40),
  SelectionThumb = rgb(143, 113, 247),

  DropdownFrame = rgb(34, 26, 50),
  DropdownHolder = rgb(34, 26, 50),
  DropdownOption = rgb(34, 26, 50),
  DropdownOptionText = rgb(242, 242, 255),
  DropdownSelected = rgb(68, 58, 126),
  DropdownSearch = rgb(21, 21, 44),

  Input = rgb(21, 21, 44),
  InputText = rgb(242, 242, 255),
  InputPlaceholder = rgb(242, 242, 255),
  InputIndicator = rgb(242, 135, 191),
  Keybind = rgb(21, 21, 44),

  Dialog = rgb(34, 26, 50),
  DialogHolder = Color3.new(0, 0, 0),
  DialogButton = rgb(49, 37, 71),
  DialogButtonPrimary = rgb(143, 113, 247),
  DialogScrollbar = rgb(143, 113, 247),

  Notification = rgb(17, 12, 28),
  NotificationTitle = Color3.new(1, 1, 1),
  NotificationText = rgb(242, 242, 255),
  ToastInfo = rgb(70, 59, 136),
  ToastSuccess = rgb(29, 98, 66),
  ToastWarning = rgb(106, 75, 28),
  ToastError = rgb(159, 41, 61),
  ToastText = Color3.new(1, 1, 1),
  NotificationScrollbar = Color3.new(1, 1, 1),

  MiniPanel = rgb(25, 19, 40),
  MiniHeader = rgb(34, 26, 50),
  MiniGlow = rgb(143, 113, 247),
  MiniAccentLine = rgb(250, 130, 193),
  MiniButtonOn = rgb(52, 203, 108),
  MiniButtonOff = rgb(245, 87, 87),
  MiniText = Color3.new(1, 1, 1),

  ProgressFill = rgb(242, 135, 191),
  Divider = rgb(70, 63, 106),
  ColorCursor = rgb(242, 242, 255),

  AbilityOn = rgb(39, 163, 85),
  AbilityOff = rgb(186, 50, 62),
  AbilityStateOn = rgb(79, 236, 130),
  AbilityStateOff = rgb(255, 115, 115),
  AbilityText = Color3.new(1, 1, 1),

  SelectorColors = {
    CPS = rgb(143, 113, 247),
    CPF = rgb(242, 91, 166),
    MS = rgb(240, 190, 31),
    Auto = rgb(36, 164, 207),
    Toggle = rgb(188, 104, 206),
    Hold = rgb(242, 91, 166),
  },
  ParticleColors = {
    rgb(109, 99, 146),
    rgb(133, 105, 156),
    rgb(156, 105, 138),
    rgb(106, 139, 171),
  },

  -- Every resting transparency, surface and text. Animation
  -- endpoints (0 shown / 1 hidden) and invisible containers stay
  -- in code; they are states, not material.
  Transparency = {
    Panel = 0.03,
    Element = 0.1,
    FloatingButton = 0.1,
    FloatingButtonOpen = 0.6,
    HeaderButton = 0.3,
    CloseButton = 0.12,
    ReloadButton = 0.12,
    Readout = 0.2,
    DropdownSelected = 0,
    MiniHeader = 0.05,
    MiniGlow = 0.92,
    Dialog = 0.02,
    DialogHolder = 0.35,
    Toast = 0.03, -- same material as Panel; kept as a named alias
    NotificationProgressTrack = 0.8,
    ParticleNear = 0.2,
    ParticleFar = 0.5,
    DisabledIcon = 0.7,
    Disabled = 0.45,
    Shadow = 0.55,
    Divider = 0.35,
    AbilityButton = 0.3,
    AbilityStateStroke = 0.2,
    AbilityCaptionStroke = 0.45,
    SecondaryText = 0.4,
    HubText = 0.22,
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
    -- Two generic kinds, one algorithm (borderGradient below):
    -- EdgeThickness is the outer border of a surface (a CanvasGroup
    -- root, or a floating surface declared "edge" in kit.stroke);
    -- InnerThickness is a component's own outline. A surface never
    -- borrows the inner kind and a component never borrows the edge.
    EdgeThickness = 2,
    InnerThickness = 1,
    Thickness = 1, -- legacy alias of InnerThickness
    ThicknessEmphasis = 1.5, -- legacy emphasis (icons)
    ThicknessStrong = 2, -- legacy alias of EdgeThickness
    GradientRotation = 20,
    GradientRotationAnimated = 40,
    GradientDuration = 8,
    HueFallback = 0.69,
    SaturationFallback = 0.5,
    SaturationMin = 0.4,
    SaturationMax = 0.72,
    BrightnessLift = 0.14,
    BrightnessMin = 0.25,
    BrightnessMax = 0.55,
    BrightnessDarkenAbove = 0.72,
    BrightnessDarkenFactor = 0.7,
    InteractionBrightnessMax = 0.72,
    GradientHueShift = 0.025,
  },

  Effects = {
    AbilityLerp = 0.65,
    PressScale = 1,
    ButtonPressScale = 1,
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
    CloseButton = 8,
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
    Toast = 8,
    Notification = 14, -- same as Panel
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
    border = Theme.borderColor(T.Element),
    btnBlue = T.ReloadButton,
    btnDark = T.HeaderButton,
    toggleOn = T.ToggleToggled,
    toggleOff = T.ToggleSlider,
    checkboxOn = T.CheckboxOn,
    checkboxOff = T.CheckboxOff,
    checkboxBorder = Theme.borderColor(T.CheckboxOff),
    checkmark = T.Checkmark,
    darkOn = rgb(163, 84, 227),
    darkOff = rgb(60, 42, 93),
    jumpOn = rgb(36, 164, 207),
    jumpOff = rgb(34, 80, 111),
    upDash = rgb(232, 148, 57),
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

Theme.setTheme(Theme.defaultName)

return Theme
