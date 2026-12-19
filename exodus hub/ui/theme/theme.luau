-- [[ theme ]]
--!optimize 2

-- state
local Theme = {}

-- palette
local function rgb(r, g, b)
  return Color3.fromRGB(r, g, b)
end

-- exodus
local Exodus = {
  -- colors
  Name = "Exodus",
  Accent = rgb(143, 113, 247),
  AccentPink = rgb(242, 91, 166),
  Text = rgb(242, 242, 255),
  Icon = rgb(224, 232, 255),
  Warning = rgb(240, 190, 31),
  Success = rgb(52, 203, 108),
  Error = rgb(245, 87, 87),
  Panel = rgb(17, 12, 28),
  TitleBar = rgb(29, 22, 44),
  TitleBarLine = rgb(63, 57, 96),
  HeaderButton = rgb(43, 32, 63),
  HeaderButtonActive = rgb(143, 113, 247),
  PageButton = rgb(43, 32, 63),
  CloseButton = rgb(138, 38, 55),
  CloseButtonText = rgb(242, 242, 255),
  ReloadButton = rgb(76, 58, 138),
  FloatingButton = rgb(22, 17, 36),
  Readout = rgb(22, 17, 36),
  Scrollbar = rgb(143, 113, 247),
  Element = rgb(29, 22, 44),
  ElementHover = rgb(29, 22, 44),
  Hover = rgb(29, 22, 44),
  HoverChange = 0.05,
  PressChange = 0.09,
  FocusRing = rgb(182, 154, 247),
  ActiveIndicator = rgb(242, 135, 191),
  Pressed = rgb(29, 22, 44),
  InputFocused = rgb(27, 20, 42),
  SectionAccent = rgb(188, 104, 206),
  Shadow = Color3.new(0, 0, 0),
  ToggleSlider = rgb(58, 46, 77),
  ToggleToggled = rgb(154, 110, 252),
  ToggleThumb = rgb(242, 242, 255),
  CheckboxOff = rgb(58, 46, 77),
  CheckboxOn = rgb(208, 108, 226),
  Checkmark = rgb(224, 232, 255),
  SliderRail = rgb(27, 20, 42),
  SliderFill = rgb(173, 110, 252),
  SliderThumb = rgb(242, 242, 255),
  SelectionTrack = rgb(22, 17, 36),
  SelectionThumb = rgb(143, 113, 247),
  DropdownFrame = rgb(29, 22, 44),
  DropdownHolder = rgb(29, 22, 44),
  DropdownOption = rgb(29, 22, 44),
  DropdownOptionText = rgb(242, 242, 255),
  DropdownSelected = rgb(61, 52, 114),
  DropdownSearch = rgb(27, 20, 42),
  Input = rgb(27, 20, 42),
  InputText = rgb(242, 242, 255),
  InputPlaceholder = rgb(242, 242, 255),
  InputIndicator = rgb(242, 135, 191),
  Keybind = rgb(27, 20, 42),
  Dialog = rgb(29, 22, 44),
  DialogHolder = Color3.new(0, 0, 0),
  DialogButton = rgb(43, 32, 63),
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
  MiniPanel = rgb(22, 17, 36),
  MiniHeader = rgb(29, 22, 44),
  MiniAccentLine = rgb(250, 130, 193),
  MiniButtonOn = rgb(52, 203, 108),
  MiniButtonOff = rgb(245, 87, 87),
  MiniText = Color3.new(1, 1, 1),
  ProgressFill = rgb(242, 135, 191),
  Divider = rgb(63, 57, 96),
  ColorCursor = rgb(242, 242, 255),
  AbilityOn = rgb(39, 163, 85),
  AbilityOff = rgb(186, 50, 62),
  AbilityStateOn = rgb(79, 236, 130),
  AbilityStateOff = rgb(255, 115, 115),
  AbilityText = Color3.new(1, 1, 1),
  -- selectors
  SelectorColors = {
    CPS = rgb(143, 113, 247),
    CPF = rgb(242, 91, 166),
    MS = rgb(240, 190, 31),
    Auto = rgb(36, 164, 207),
    Toggle = rgb(188, 104, 206),
    Hold = rgb(242, 91, 166),
  },
  -- particles
  ParticleColors = {
    rgb(109, 99, 146),
    rgb(133, 105, 156),
    rgb(156, 105, 138),
    rgb(106, 139, 171),
  },
  -- transparency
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
    Dialog = 0.02,
    DialogHolder = 0.35,
    Toast = 0.2,
    Notification = 0.2,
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
  -- blur
  Blur = {
    Enabled = true,
    Strength = Enum.UIBlurStrength.Heavy,
    Color = Color3.new(1, 1, 1),
    ModalSceneSize = 18,
  },
  -- outline
  Outline = {
    Thickness = 1,
    DarkFactor = 0.5,
    LightFactor = 2,
    MinDifference = 0.16,
    OuterLightFactor = 1.8,
    OuterMinDifference = 0.13,
    HoverFactor = 2.3,
    HoverMinDifference = 0.2,
    PressFactor = 2.6,
    PressMinDifference = 0.24,
    MaxBrightness = 0.85,
    GradientRotation = 20,
    HueFallback = 0.69,
    SaturationFallback = 0.32,
    SaturationScale = 0.75,
    SaturationMin = 0.18,
    SaturationMax = 0.45,
    GradientHueShift = 0.025,
  },
  -- effects
  Effects = {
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
  -- radius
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
    MiniButton = 10,
    MiniAccentLine = 1,
    ColorCursor = 6,
    DisplayStripe = 2,
    Toast = 8,
    Notification = 14,
  },
}

-- registry
Theme.themes = { Exodus = Exodus }
Theme.defaultName = "Exodus"
Theme.current = {}
Theme.currentName = nil
Theme.COLORS = {}
Theme.TRANSPARENCY = {}
Theme.BLUR = {}
Theme.OUTLINE = {}
Theme.RADIUS = {}
Theme.EFFECTS = {}
Theme.PARTICLE_COLORS = {}
Theme.SELECTOR_COLORS = {}

-- resolve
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

-- switching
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
  refill(Theme.RADIUS, resolved.Radius)
  refill(Theme.EFFECTS, resolved.Effects)
  refill(Theme.PARTICLE_COLORS, resolved.ParticleColors)
  refill(Theme.SELECTOR_COLORS, resolved.SelectorColors)
  resolved.Transparency, resolved.Blur, resolved.Outline = Theme.TRANSPARENCY, Theme.BLUR, Theme.OUTLINE
  resolved.Radius = Theme.RADIUS
  resolved.Effects = Theme.EFFECTS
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

-- borders
function Theme.borderColor(background, outer, strength)
  local O = Theme.OUTLINE
  local hue, saturation, value = background:ToHSV()
  if saturation < 0.1 then
    hue, saturation = O.HueFallback, O.SaturationFallback
  end
  saturation = math.clamp(saturation * O.SaturationScale, O.SaturationMin, O.SaturationMax)
  local factor, minDifference = O.LightFactor, O.MinDifference
  if outer then
    factor, minDifference = O.OuterLightFactor, O.OuterMinDifference
  end
  if strength == 1 then
    factor, minDifference = O.HoverFactor, O.HoverMinDifference
  elseif strength and strength > 1 then
    factor, minDifference = O.PressFactor, O.PressMinDifference
  end
  local dark = value / factor
  local brightness
  if value - dark >= minDifference then
    brightness = dark
  else
    brightness = math.min(O.MaxBrightness, math.max(value * factor, value + minDifference))
  end
  return Color3.fromHSV(hue, saturation, brightness)
end
function Theme.interactionColor(background, pressed, outer)
  return Theme.borderColor(background, outer, pressed and 2 or 1)
end
function Theme.borderGradient(background, strength, outer)
  local hue, saturation = background:ToHSV()
  local color = Theme.borderColor(background, outer, strength or 0)
  local _, tint, value = color:ToHSV()
  if saturation < 0.1 then
    hue = Theme.OUTLINE.HueFallback
  end
  local shift = Theme.OUTLINE.GradientHueShift
  return ColorSequence.new(Color3.fromHSV((hue - shift) % 1, tint, value), Color3.fromHSV((hue + shift) % 1, tint, value))
end
Theme.setTheme(Theme.defaultName)

-- blur
function Theme.blur(surface, scope)
  if not surface or not surface:IsA("GuiObject") or Theme.BLUR.Enabled == false then
    return nil
  end
  local existing = surface:FindFirstChildOfClass("UIBlur")
  if existing then
    return existing
  end
  local created, modifier = pcall(Instance.new, "UIBlur")
  if not created then
    return nil
  end
  local resting = surface.BackgroundTransparency
  local groupAlpha = surface:IsA("CanvasGroup") and surface.GroupTransparency or 0
  local ok = pcall(function()
    modifier.Name = "ExodusBlur"
    modifier.Strength = Theme.BLUR.Strength
    modifier.Color = Theme.BLUR.Color
    modifier.Transparency = 1 - (1 - resting) * (1 - groupAlpha)
    modifier:SetAttribute("ExodusBlurBase", resting)
    modifier.Parent = surface
  end)
  if not ok then
    modifier:Destroy()
    return nil
  end
  local function sync()
    if not modifier.Parent then
      return
    end
    local alpha = surface:IsA("CanvasGroup") and surface.GroupTransparency or 0
    modifier.Transparency = 1 - (1 - surface.BackgroundTransparency) * (1 - alpha)
  end
  local connections = { surface:GetPropertyChangedSignal("BackgroundTransparency"):Connect(sync) }
  if surface:IsA("CanvasGroup") then
    connections[#connections + 1] = surface:GetPropertyChangedSignal("GroupTransparency"):Connect(sync)
  end
  if scope then
    for _, connection in ipairs(connections) do
      scope.add(connection)
    end
  else
    surface.Destroying:Connect(function()
      for _, connection in ipairs(connections) do
        connection:Disconnect()
      end
    end)
  end
  return modifier
end

return Theme
