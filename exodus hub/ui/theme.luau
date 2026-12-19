-- [[ ui/theme: design tokens, motion presets and surface color math ]]
--!optimize 2

local Theme = {}

-- THE SYSTEM (one UI lib, owner 19/12): the panel is SOLID base color,
-- as it always was; menu transparency is only an opt-in slider whose
-- default is 0. Every component on it is SOLID and tinted. Surface
-- tokens below are pale violet washes baked opaque over the base,
-- one step lighter than the near-black wash that read as plain black
-- in game, so components separate clearly from the panel.
-- Elevation is only lightness: surface < card < raised < hover, input
-- recessed between surface and card. Transparency exists only where
-- it means something: the panel, notifications and minis (glass over
-- the game, minis configurable), the modal backdrop, and transient
-- animation/locked/disabled fades. Function state is never colored by
-- default: on/selected reads by position and neutral contrast;
-- saturated color is decoration only (page title, brand, particles),
-- an explicit definition color, or the tinted Reiniciar/Fechar
-- action identity. Every solid surface carries the one standardized
-- outline (Theme.STROKE) -- no surface ships without it.
-- Restored verbatim from the pre-reform theme (owner-approved):
-- bg/header/card/border/btn tokens below are the original values,
-- including the light header/footer bands.
local BASE = Color3.fromRGB(8, 8, 22)
local ELEVATION_TOP = Color3.fromRGB(178, 140, 255)
local function elevate(amount)
  return BASE:Lerp(ELEVATION_TOP, amount)
end
-- Bake a pale tint at an alpha over the base into a solid token.
local function solid(red, green, blue, alpha)
  return BASE:Lerp(Color3.fromRGB(red, green, blue), alpha)
end
local SURFACE = Color3.fromRGB(14, 14, 34) -- original header
local CARD = Color3.fromRGB(20, 20, 44) -- original card
local RAISED = Color3.fromRGB(30, 30, 65) -- original btnDark
local HOVER = Color3.fromRGB(24, 24, 50) -- original cardHover
local INPUT = Color3.fromRGB(16, 16, 38) -- original inputBg
local OFF = Color3.fromRGB(45, 45, 80) -- original toggleOff
local TEXT = Color3.fromRGB(244, 239, 243)
-- Colored action buttons (close red, restart navy) are never the pure
-- sampled color: a fifth of the ghost pink/magenta accent is mixed
-- over them so they sit in the ecosystem instead of reading stock,
-- then pulled toward the dark base so they sit at the same depth as
-- the glass cards instead of glowing against them.
local ACTION_TINT = Color3.fromRGB(236, 72, 153)
local function tintAction(color)
  return color:Lerp(ACTION_TINT, 0.2):Lerp(BASE, 0.32)
end
Theme.BASE = BASE
Theme.ACTION_TINT_AMOUNT = 0.2
Theme.tintAction = tintAction
Theme.COLORS = {
  icon = Color3.fromRGB(220, 230, 255),
  bg = BASE,
  surface = SURFACE,
  header = SURFACE,
  card = CARD,
  cardHover = HOVER,
  accent = Color3.fromRGB(99, 102, 241),
  accentPink = Color3.fromRGB(236, 72, 153),
  autoMode = Color3.fromRGB(16, 154, 201),
  green = Color3.fromRGB(34, 197, 94),
  warning = Color3.fromRGB(234, 179, 8),
  red = Color3.fromRGB(239, 68, 68),
  -- Sampled from the owner's pre-identity screenshot: navy restart,
  -- dark-red close. These are purposeful action colors, not surfaces.
  redDark = tintAction(Color3.fromRGB(128, 27, 28)),
  text = TEXT,
  -- Toggle thumb: near-white with just a whisper of the base tint,
  -- only so it is not pure white (owner: lavender was too dark/blue).
  thumb = Color3.fromRGB(232, 224, 238),
  subtext = TEXT,
  -- Placeholder/scrollbar have no transparency channel: the text color
  -- pre-blended toward the base at the same visual weight.
  placeholder = TEXT:Lerp(BASE, 0.58),
  border = Color3.fromRGB(55, 55, 100),
  btnBlue = tintAction(Color3.fromRGB(45, 55, 130)),
  btnDark = RAISED,
  -- On/selected fill: solid lavender with visible saturation, never
  -- the gray it read as in game and never dry white/black (owner).
  -- Clearly lifted from the off track, soft enough that the tinted
  -- near-white thumb/check/text stays on top. State reads by
  -- position + that lift; the tint is the theme, not a hue signal.
  toggleOn = Color3.fromRGB(139, 92, 246), -- original toggleOn
  toggleOff = OFF,
  darkOn = Color3.fromRGB(219, 39, 119),
  darkOff = OFF,
  jumpOn = Color3.fromRGB(16, 154, 201),
  jumpOff = OFF,
  upDash = Color3.fromRGB(226, 135, 36),
  hold = Color3.fromRGB(236, 72, 153),
  inputBg = INPUT,
}
-- Transparency tokens. Panel and menu components are solid: every
-- menu entry is 0, kept so state animations goal a named token
-- instead of a magic number. The panel only goes see-through when
-- the owner raises the MenuTransparency slider (default 0); outside
-- glass (bubble notification/mini over the game) and the modal
-- backdrop are see-through by design.
Theme.PANEL_TRANSPARENCY = 0
Theme.GLASS = {
  surface = 0,
  card = 0,
  raised = 0,
  hover = 0,
  input = 0,
  off = 0,
  on = 0,
  action = 0,
  thumb = 0,
  -- Outside-menu glass (notification, minis): see-through dark tint
  -- over the game, legible. Minis override per-mini via config.
  outside = 0.3,
}
local GLASS_BY_COLOR = {
  { SURFACE, Theme.GLASS.surface },
  { CARD, Theme.GLASS.card },
  { RAISED, Theme.GLASS.raised },
  { HOVER, Theme.GLASS.hover },
  { INPUT, Theme.GLASS.input },
  { OFF, Theme.GLASS.off },
  { Theme.COLORS.toggleOn, Theme.GLASS.on },
  { Theme.COLORS.btnBlue, Theme.GLASS.action },
  { Theme.COLORS.redDark, Theme.GLASS.action },
}
function Theme.glassTransparency(color)
  if typeof(color) ~= "Color3" then
    return nil
  end
  for _, entry in ipairs(GLASS_BY_COLOR) do
    local token = entry[1]
    if math.abs(color.R - token.R) < 0.004 and math.abs(color.G - token.G) < 0.004 and math.abs(color.B - token.B) < 0.004 then
      return entry[2]
    end
  end
  return nil
end
-- What a translucent surface actually looks like over the hub base:
-- the outline algorithm contrasts against this.
function Theme.effectiveSurface(color, transparency)
  local alpha = 1 - math.clamp(transparency or Theme.glassTransparency(color) or 0, 0, 1)
  return BASE:Lerp(color, alpha)
end
-- Surface tokens are already solid; this stays as the named way to
-- ask for the opaque twin of a token (outside-menu surfaces).
function Theme.opaqueSurface(color)
  return Theme.effectiveSurface(color)
end
-- Ghost-ecosystem accent: violet -> magenta -> pink. Decoration
-- only: page titles (and particles/brand); never function state.
-- The brand wordmark itself stays white/transparent like
-- ghost/search. Text
-- stops run lighter and desaturated (owner: less neon) so titles
-- read on the near-black base without glowing.
Theme.GRADIENT = {
  surface = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(168, 85, 247)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(217, 70, 239)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(236, 72, 153)),
  }),
  text = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(196, 182, 238)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(233, 196, 240)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(242, 192, 220)),
  }),
}
Theme.PARTICLE_COLORS = { Color3.fromRGB(109, 72, 160), Color3.fromRGB(147, 92, 190), Color3.fromRGB(190, 92, 180), Color3.fromRGB(92, 72, 150) }
Theme.ICON = nil
Theme.BTN_SIZE = 56
Theme.CLASH_SIZE = 64
Theme.MINI_W = 112
Theme.MINI_H = 96
-- Centered single-column content cap; pages also scale it with panel width
-- (see ui/pages) so components stay narrower than the panel on resize.
Theme.SINGLE_COLUMN_W = 330
Theme.PANEL_W = 640
Theme.PANEL_H = 460
Theme.PANEL_MIN_W = 420
Theme.PANEL_MIN_H = 300
-- Windows-style panel resize: narrow edge zone, bigger corner grab,
-- movement/hold threshold before the resize captures the pointer.
Theme.RESIZE_EDGE = 6
Theme.RESIZE_CORNER = 14
Theme.RESIZE_THRESHOLD = 6
Theme.RESIZE_HOLD = 0.18
Theme.TITLE_H = 50
Theme.PAD = 14
Theme.GAP = 12
Theme.CARD_GAP = 6
Theme.CARD_H = 44
Theme.HIERARCHY_INDENT = 18
Theme.SLIDER_H = 60
Theme.BLOCK_GAP = 14
Theme.HEADING_GAP = 4
Theme.HEADING_TOP = 4
Theme.HEADING_BOTTOM = 6
Theme.RATE_CARD_H = 64
Theme.DRAG_EDGE = 8
Theme.DRAG_THRESHOLD_SQ = 100
Theme.TITLE_SPACING = 7
Theme.TITLE_TEXT_SIZE = 16
Theme.AUTHOR_TEXT_SIZE = 14
Theme.AUTHOR_TRANSPARENCY = 0.45
-- Secondary text (author, section, description, placeholders): white
-- at this transparency instead of a gray color, hub-wide.
Theme.SUBTEXT_TRANSPARENCY = 0.45
Theme.RADIUS = { panel = 16, card = 12, control = 8, pill = 999 }
-- One switch for the whole hub font. Candidates: "Gotham" (current),
-- "BuilderSans" (Roblox's new default, FontFace family), "Montserrat",
-- "SourceSans". Values are Enum.Font where the family has one, FontFace
-- for BuilderSans; kit.instance and Theme.applyFont accept both.
-- GetTextSize only takes Enum.Font, so Theme.measureFont maps a role to
-- the closest Enum for measuring (exact except BuilderSans ~ Gotham).
Theme.FONT_FAMILY = "Gotham"
-- FontFace is a bare global in Roblox; some offline engines only expose
-- it through _G (the visual-test harness stubs it there).
local fontFaceNew = FontFace and FontFace.new or function(family, weight)
  return rawget(_G, "FontFace").new(family, weight)
end
local function fontFaceFamily(family)
  return {
    body = fontFaceNew(family, Enum.FontWeight.Regular),
    medium = fontFaceNew(family, Enum.FontWeight.Medium),
    label = fontFaceNew(family, Enum.FontWeight.SemiBold),
    strong = fontFaceNew(family, Enum.FontWeight.Bold),
    black = fontFaceNew(family, Enum.FontWeight.Heavy),
  }
end
-- Built lazily: only the selected family is constructed (an invalid
-- Enum member in an unused family must not break startup).
local FONT_FAMILIES = {
  Gotham = function()
    return {
      body = Enum.Font.Gotham,
      medium = Enum.Font.GothamMedium,
      label = Enum.Font.GothamSemibold,
      strong = Enum.Font.GothamBold,
      black = Enum.Font.GothamBlack,
    }
  end,
  Montserrat = function()
    return fontFaceFamily("rbxasset://fonts/families/Montserrat.json")
  end,
  SourceSans = function()
    return fontFaceFamily("rbxasset://fonts/families/SourceSansPro.json")
  end,
  BuilderSans = function()
    return fontFaceFamily("rbxasset://fonts/families/BuilderSans.json")
  end,
}
Theme.FONT = FONT_FAMILIES[Theme.FONT_FAMILY]()
function Theme.measureFont(role)
  local font = Theme.FONT[role]
  if typeof(font) == "EnumItem" then
    return font
  end
  return FONT_FAMILIES.Gotham()[role]
end
function Theme.applyFont(object, role)
  local font = Theme.FONT[role]
  if typeof(font) == "FontFace" or typeof(font) == "Font" then
    object.FontFace = font
  else
    object.Font = font
  end
end
Theme.TEXT = { body = 12, caption = 10, control = 13, title = 16 }
Theme.HEADING_OUTDENT = 20
Theme.TYPOGRAPHY = {
  page = { size = 16, font = Theme.FONT.strong, color = Theme.COLORS.text, transparency = 0 },
  section = { size = 12, font = Theme.FONT.label, color = Theme.COLORS.text, transparency = 0.35 },
  control = { size = Theme.TEXT.control, font = Theme.FONT.label, color = Theme.COLORS.text, transparency = 0 },
  body = { size = Theme.TEXT.body, font = Theme.FONT.body, color = Theme.COLORS.text, transparency = 0.1 },
  description = { size = 11, font = Theme.FONT.body, color = Theme.COLORS.text, transparency = 0.45 },
}
-- The only motion presets in the hub. Every animation names one of these
-- (or an explicit duration for progress/particles); ui/motion is the only
-- module allowed to create tweens.
Theme.MOTION = {
  press = { duration = 0.08, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  feedback = { duration = 0.16, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  control = { duration = 0.32, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  page = { duration = 0.42, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  panel = { duration = 0.52, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  cascade = { duration = 0.32, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
}
-- Hierarchical cascade (motion.cascade): short per-node stagger, capped so
-- long lists never trail far behind their parent. Reduced motion skips it.
Theme.CASCADE = { step = 0.035, max = 0.28 }
Theme.DROPDOWN = { gap = 6, rowHeight = 34, padding = 4, selectionDelay = 0.18 }
Theme.PAGE_OFFSET = 70
Theme.PAGE_TOP_OFFSET = 56
Theme.SCROLLBAR = 3
Theme.LAYERS = { panel = 30, outline = 1000 }
Theme.CHILD_VERTICAL_PADDING = 6
Theme.CONTROL_BLEED = 2
Theme.DISPLAY_ORDER = 2147483647
Theme.SCREEN_LAYERS = { window = 1, information = 2, notifications = 3, popup = 4, modal = 5 }

-- The one outline of the hub: same algorithm, same weight everywhere
-- (kit.stroke and notify both draw exactly this; no per-surface light
-- flag or hand-tuned thickness). Dark surface -> light outline, light
-- surface -> dark outline, hue preserved, and the WCAG contrast ratio
-- against the surface is guaranteed by construction: the color walks
-- lighter/darker until it reaches the target, so it can never land
-- on (or near) the surface color. Hover/focus only raises the target.
-- The walk never reaches white/black or dry gray (owner: no black or
-- white outline was ever asked for): saturation has a floor and
-- near-neutral surfaces borrow the base hue, so every outline stays
-- derived from its component with the theme's violet-pink tint.
Theme.STROKE = { thickness = 1, contrast = { [0] = 1.5, [1] = 1.8, [2] = 2.2 } }
-- Independent/disclosure children read a little smaller as a whole:
-- card, text and inner control scale by the same factor (ui/pages).
Theme.CHILD_SCALE = { under = 0.88, disclosure = 0.92 }

local function linearize(channel)
  return channel <= 0.04045 and channel / 12.92 or ((channel + 0.055) / 1.055) ^ 2.4
end

function Theme.luminance(color)
  return 0.2126 * linearize(color.R) + 0.7152 * linearize(color.G) + 0.0722 * linearize(color.B)
end

function Theme.contrastRatio(a, b)
  local la, lb = Theme.luminance(a), Theme.luminance(b)
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05)
end

function Theme.borderColor(background, strength, transparency)
  if transparency and transparency > 0 then
    background = Theme.effectiveSurface(background, transparency)
  end
  local target = Theme.STROKE.contrast[math.clamp(strength or 0, 0, 2)]
  local hue, saturation, value = background:ToHSV()
  -- Near-neutral surfaces borrow the base hue and every surface keeps
  -- a saturation floor: the outline is always tinted, never dry
  -- white/black/gray.
  if saturation < 0.25 then
    local baseHue = BASE:ToHSV()
    if saturation < 0.08 then
      hue = baseHue
    else
      local delta = ((baseHue - hue + 0.5) % 1) - 0.5
      hue = (hue + delta * (0.25 - saturation) / 0.25) % 1
    end
    saturation = math.max(saturation, 0.22)
  end
  -- Direction: whichever side contrasts more with the surface; the
  -- crossover luminance is ~0.183.
  local lighten = Theme.luminance(background) <= 0.1833
  local function at(k)
    if lighten then
      -- Saturation eases but never drains: the floor keeps the tint
      -- visible even at the hover target.
      return Color3.fromHSV(hue, math.max(0.14, saturation * (1 - 0.65 * k)), value + (1 - value) * k)
    end
    return Color3.fromHSV(hue, math.min(0.85, math.max(saturation, 0.24) * (1 + 0.2 * k)), value * (1 - k) + 0.09 * k)
  end
  -- Binary search the smallest step that reaches the target ratio.
  -- The end of the walk is a tinted near-white/near-black whose ratio
  -- against any surface on its side of the luminance split exceeds
  -- every target above, so the search always lands.
  local low, high = 0, 1
  for _ = 1, 24 do
    local mid = (low + high) / 2
    if Theme.contrastRatio(background, at(mid)) < target then
      low = mid
    else
      high = mid
    end
  end
  return at(high)
end

function Theme.borderGradient(background, strength, transparency)
  local hue, saturation, value = background:ToHSV()
  local function stop(offset)
    return Theme.borderColor(Color3.fromHSV((hue + offset) % 1, saturation, value), strength, transparency)
  end
  return ColorSequence.new(stop(-0.025), stop(0.025))
end

return Theme
