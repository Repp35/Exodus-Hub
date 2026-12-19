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
-- action identity. One universal outline (Theme.outline): the
-- component color one small fixed step away from its own lightness
-- (dark lightens, light darkens), nothing else.
-- Restored verbatim from the pre-reform theme (owner-approved):
-- bg/header/card/border/btn tokens below are the original values,
-- the header since moved to the component base color (owner).
local BASE = Color3.fromRGB(10, 9, 18) -- near-black, whisper of violet-blue
local ELEVATION_TOP = Color3.fromRGB(178, 140, 255)
local function elevate(amount)
  return BASE:Lerp(ELEVATION_TOP, amount)
end
-- Bake a pale tint at an alpha over the base into a solid token.
local function solid(red, green, blue, alpha)
  return BASE:Lerp(Color3.fromRGB(red, green, blue), alpha)
end
local SURFACE = Color3.fromRGB(16, 14, 24)
-- Nav/header uses the same base color as the components (CARD):
-- no special band color of its own (owner). The footer has no band.
local CARD = Color3.fromRGB(22, 19, 32)
local RAISED = Color3.fromRGB(30, 27, 42)
local HOVER = Color3.fromRGB(27, 24, 38)
local INPUT = Color3.fromRGB(19, 17, 28)
local OFF = Color3.fromRGB(40, 37, 54)
local TEXT = Color3.fromRGB(240, 240, 248)
-- Colored action buttons (close red, restart navy) are never the pure
-- sampled color: a fifth of the violet accent is mixed
-- over them so they sit in the ecosystem instead of reading stock,
-- then pulled toward the dark base so they sit at the same depth as
-- the glass cards instead of glowing against them.
local ACTION_TINT = Color3.fromRGB(140, 95, 225)
local function tintAction(color)
  return color:Lerp(ACTION_TINT, 0.2):Lerp(BASE, 0.32)
end
Theme.BASE = BASE
Theme.ACTION_TINT_AMOUNT = 0.2
Theme.tintAction = tintAction
Theme.COLORS = {
  icon = Color3.fromRGB(232, 234, 250),
  bg = BASE,
  surface = SURFACE,
  header = CARD,
  card = CARD,
  cardHover = HOVER,
  accent = Color3.fromRGB(150, 138, 218),
  accentPink = Color3.fromRGB(175, 105, 228),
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
  thumb = Color3.fromRGB(226, 228, 242),
  subtext = TEXT,
  -- Placeholder/scrollbar have no transparency channel: the text color
  -- pre-blended toward the base at the same visual weight.
  placeholder = TEXT:Lerp(BASE, 0.58),
  border = Color3.fromRGB(72, 70, 105),
  btnBlue = tintAction(Color3.fromRGB(45, 55, 130)),
  btnDark = RAISED,
  -- On/selected fill: solid lavender with visible saturation, never
  -- the gray it read as in game and never dry white/black (owner).
  -- Clearly lifted from the off track, soft enough that the tinted
  -- near-white thumb/check/text stays on top. State reads by
  -- position + that lift; the tint is the theme, not a hue signal.
  toggleOn = Color3.fromRGB(145, 140, 192), -- desaturated violet-blue (slider/segmented/progress/mini share it)
  toggleOff = OFF,
  darkOn = Color3.fromRGB(150, 95, 220),
  darkOff = OFF,
  jumpOn = Color3.fromRGB(16, 154, 201),
  jumpOff = OFF,
  upDash = Color3.fromRGB(226, 135, 36),
  hold = Color3.fromRGB(160, 105, 230),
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
-- What a translucent surface actually looks like over the hub base.
function Theme.effectiveSurface(color, transparency)
  local alpha = 1 - math.clamp(transparency or Theme.glassTransparency(color) or 0, 0, 1)
  return BASE:Lerp(color, alpha)
end
-- Surface tokens are already solid; this stays as the named way to
-- ask for the opaque twin of a token (outside-menu surfaces).
function Theme.opaqueSurface(color)
  return Theme.effectiveSurface(color)
end
-- The universal outline color: the component color one small fixed
-- step away from its own lightness -- a dark surface lightens one
-- step, a light surface darkens one step -- same hue, less
-- saturated than the component. That is the whole rule. Lightness
-- is HSL, not HSV value: a light yellow has near-max value but
-- high lightness, so an HSV step barely darkened it and the
-- desaturation washed it pale; HSL darkens light colors for real
-- while dark surfaces step the same as before.
function Theme.outline(color)
  local r, g, b = color.R, color.G, color.B
  local max, min = math.max(r, g, b), math.min(r, g, b)
  local lightness = (max + min) / 2
  local delta = max - min
  local hue, saturation = 0, 0
  if delta > 0 then
    saturation = lightness > 0.5 and delta / (2 - max - min) or delta / (max + min)
    if max == r then
      hue = ((g - b) / delta) % 6
    elseif max == g then
      hue = (b - r) / delta + 2
    else
      hue = (r - g) / delta + 4
    end
    hue = hue / 6
  end
  -- Lightness ceiling: however light the step would land, the outline
  -- never gets brighter than this (owner: it was reading too light).
  local stepped = lightness < 0.5 and math.min(0.32, lightness + 0.16) or math.max(0, lightness - 0.16)
  saturation = saturation * 0.55
  if saturation == 0 then
    return Color3.new(stepped, stepped, stepped)
  end
  local q = stepped < 0.5 and stepped * (1 + saturation) or stepped + saturation - stepped * saturation
  local p = 2 * stepped - q
  local function channel(t)
    t = t % 1
    if t < 1 / 6 then
      return p + (q - p) * 6 * t
    elseif t < 1 / 2 then
      return q
    elseif t < 2 / 3 then
      return p + (q - p) * (2 / 3 - t) * 6
    end
    return p
  end
  return Color3.new(channel(hue + 1 / 3), channel(hue), channel(hue - 1 / 3))
end
-- Ghost-ecosystem accent: violet -> blue. Decoration
-- only: page titles (and particles/brand); never function state.
-- The brand wordmark itself stays white/transparent like
-- ghost/search. Text
-- stops run lighter and desaturated (owner: less neon) so titles
-- read on the near-black base without glowing.
Theme.GRADIENT = {
  surface = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(139, 92, 246)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(124, 108, 240)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(99, 130, 235)),
  }),
  text = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(196, 182, 238)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(190, 196, 245)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(178, 205, 245)),
  }),
}
Theme.PARTICLE_COLORS = { Color3.fromRGB(125, 115, 175), Color3.fromRGB(140, 132, 195), Color3.fromRGB(155, 155, 210), Color3.fromRGB(115, 115, 168) }
Theme.ICON = nil
-- ~7% near-black blue multiply filter over the ghost logo (nav +
-- floating button): 93% white + 7% near-black blue, desaturated a
-- little further so the blue barely reads, and the mark stays light
-- without reading pure white. ImageColor3 multiplies the artwork.
Theme.LOGO_TINT = Color3.fromRGB(238, 241, 247)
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
Theme.LAYERS = { panel = 30 }
Theme.CHILD_VERTICAL_PADDING = 6
Theme.CONTROL_BLEED = 2
Theme.DISPLAY_ORDER = 2147483647
Theme.SCREEN_LAYERS = { window = 1, information = 2, notifications = 3, popup = 4, modal = 5 }

-- Independent/disclosure children read a little smaller as a whole:
-- card, text and inner control scale by the same factor (ui/pages).
Theme.CHILD_SCALE = { under = 0.88, disclosure = 0.92 }

return Theme
