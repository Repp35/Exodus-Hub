-- [[ ui/theme: design tokens, motion presets and surface color math ]]
--!optimize 2

local Theme = {}

-- One base color under every standard surface. Menu components are
-- glass: a pale lavender-white at high BackgroundTransparency, so the
-- base (and the particles behind the cards) shows through instead of
-- a solid fill. Elevation is only how much glass: surface < card <
-- raised < hover. Outside the menu (notifications, minis, readouts,
-- modal) surfaces stay opaque at Theme.opaqueSurface of the same
-- token -- glass is a menu-only treatment, per the owner. Function
-- state is never colored by default (owner): on/selected reads by
-- position and neutral contrast; saturated color is decoration only
-- (page title, brand, particles), an explicit definition color, or
-- the tinted Reiniciar/Fechar action identity.
local BASE = Color3.fromRGB(10, 6, 20)
local ELEVATION_TOP = Color3.fromRGB(178, 140, 255)
local function elevate(amount)
  return BASE:Lerp(ELEVATION_TOP, amount)
end
local SURFACE = Color3.fromRGB(224, 205, 255)
local CARD = Color3.fromRGB(232, 214, 255)
local RAISED = Color3.fromRGB(238, 220, 255)
local HOVER = Color3.fromRGB(244, 228, 255)
local INPUT = Color3.fromRGB(228, 210, 255)
local OFF = Color3.fromRGB(236, 218, 255)
-- Primary text is never pure white: a minuscule pink/gray tint
-- (owner), natural against the purple base.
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
  icon = Color3.fromRGB(232, 214, 255),
  bg = BASE,
  surface = SURFACE,
  header = SURFACE,
  card = CARD,
  cardHover = HOVER,
  accent = Color3.fromRGB(192, 38, 211),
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
  thumb = Color3.fromRGB(240, 236, 242),
  subtext = TEXT,
  -- Placeholder/scrollbar have no transparency channel: the text color
  -- pre-blended toward the base at the same visual weight.
  placeholder = TEXT:Lerp(BASE, 0.58),
  border = elevate(0.38),
  btnBlue = tintAction(Color3.fromRGB(42, 51, 120)),
  btnDark = RAISED,
  -- Neutral on/selected fill: tinted light gray, never a hue. State
  -- reads by thumb position + this contrast against the dark glass
  -- off track; the thumb/check on it goes dark (see toggle).
  toggleOn = Color3.fromRGB(214, 208, 220),
  toggleOff = OFF,
  darkOn = Color3.fromRGB(219, 39, 119),
  darkOff = OFF,
  jumpOn = Color3.fromRGB(16, 154, 201),
  jumpOff = OFF,
  upDash = Color3.fromRGB(226, 135, 36),
  hold = Color3.fromRGB(236, 72, 153),
  inputBg = INPUT,
}
-- Glass transparency per elevation, menu components only.
-- kit.instance injects the matching value whenever a standard surface
-- color is created without an explicit BackgroundTransparency;
-- animations that move a menu surface between states goal these same
-- numbers, never 0. Outside-menu surfaces pass an explicit opaque
-- color (Theme.opaqueSurface) and transparency 0.
-- Level 3 glass tint, saturation brought back (owner: components
-- read desaturated), then one step more transparent (owner) while
-- text and outline stay legible over the base.
Theme.GLASS = {
  surface = 0.95,
  card = 0.91,
  raised = 0.89,
  hover = 0.86,
  input = 0.93,
  off = 0.88,
  action = 0.12,
  thumb = 0.06,
  -- Outside-menu glass (notification, minis): see-through dark tint
  -- over the game, legible, never the menu's level-3 wash.
  outside = 0.3,
}
local GLASS_BY_COLOR = {
  { SURFACE, Theme.GLASS.surface },
  { CARD, Theme.GLASS.card },
  { RAISED, Theme.GLASS.raised },
  { HOVER, Theme.GLASS.hover },
  { INPUT, Theme.GLASS.input },
  { OFF, Theme.GLASS.off },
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
-- What a glass surface actually looks like over the hub base: the
-- outline algorithm contrasts against this, not the pale glass color.
function Theme.effectiveSurface(color, transparency)
  local alpha = 1 - math.clamp(transparency or Theme.glassTransparency(color) or 0, 0, 1)
  return BASE:Lerp(color, alpha)
end
-- The opaque twin of a glass token: same visual color over the base,
-- zero transparency. Outside-menu surfaces use this so they read as
-- the same family without letting the game show through.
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
Theme.DROPDOWN = { gap = 5, margin = 6, rowHeight = 32, rowGap = 3, padding = 4, selectionDelay = 0.18 }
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
-- toward white/black until it reaches the target, so it can never land
-- on (or near) the surface color. Hover/focus only raises the target.
Theme.STROKE = { thickness = 1, contrast = { [0] = 1.25, [1] = 1.5, [2] = 1.9 } }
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
  -- Neutral surfaces have no hue to preserve: stay neutral (soft
  -- white/black), never invent a tint.
  if saturation < 0.08 then
    saturation = 0
  end
  -- Direction: whichever extreme (white/black) contrasts more with the
  -- surface; the crossover luminance is ~0.183.
  local lighten = Theme.luminance(background) <= 0.1833
  local function at(k)
    if lighten then
      -- Saturation drains fully by k=1: a saturated blue at full value
      -- still is not luminous enough for the hover target on its own.
      return Color3.fromHSV(hue, saturation * (1 - 0.55 * k - 0.45 * k ^ 3), value + (1 - value) * k)
    end
    return Color3.fromHSV(hue, math.min(0.9, saturation * (1 + 0.15 * k)), value * (1 - k) + 0.04 * k)
  end
  -- Binary search the smallest step that reaches the target ratio.
  -- The end of the walk is near-white/near-black, whose ratio against
  -- any surface on its side of the luminance split exceeds every
  -- target above, so the search always lands.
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
