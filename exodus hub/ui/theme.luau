-- [[ ui/theme: original design tokens (pre-visual-reform), API aliases kept ]]
--!optimize 2

local Theme = {}

Theme.COLORS = {
  icon = Color3.fromRGB(220, 230, 255),
  bg = Color3.fromRGB(8, 8, 22),
  header = Color3.fromRGB(14, 14, 34),
  card = Color3.fromRGB(20, 20, 44),
  cardHover = Color3.fromRGB(24, 24, 50),
  accent = Color3.fromRGB(99, 102, 241),
  accentPink = Color3.fromRGB(236, 72, 153),
  autoMode = Color3.fromRGB(16, 154, 201),
  green = Color3.fromRGB(34, 197, 94),
  red = Color3.fromRGB(239, 68, 68),
  redDark = Color3.fromRGB(153, 27, 27),
  text = Color3.fromRGB(240, 240, 255),
  subtext = Color3.fromRGB(166, 168, 189),
  border = Color3.fromRGB(55, 55, 100),
  btnBlue = Color3.fromRGB(45, 55, 130),
  btnDark = Color3.fromRGB(30, 30, 65),
  toggleOn = Color3.fromRGB(139, 92, 246),
  toggleOff = Color3.fromRGB(45, 45, 80),
  darkOn = Color3.fromRGB(151, 66, 221),
  darkOff = Color3.fromRGB(52, 34, 87),
  jumpOn = Color3.fromRGB(16, 154, 201),
  jumpOff = Color3.fromRGB(24, 72, 105),
  upDash = Color3.fromRGB(226, 135, 36),
  hold = Color3.fromRGB(236, 72, 153),
  inputBg = Color3.fromRGB(16, 16, 38),
}
-- Compatibility aliases for the newer API surface. Their values are
-- original tokens, not new visual tokens.
Theme.COLORS.surface = Theme.COLORS.header
Theme.COLORS.raised = Theme.COLORS.btnDark
Theme.COLORS.hover = Theme.COLORS.cardHover
Theme.COLORS.thumb = Theme.COLORS.text
Theme.COLORS.placeholder = Theme.COLORS.subtext
Theme.COLORS.warning = Color3.fromRGB(234, 179, 8)
Theme.BASE = Theme.COLORS.bg
Theme.PARTICLE_COLORS = {
  Color3.fromRGB(85, 90, 140),
  Color3.fromRGB(110, 95, 150),
  Color3.fromRGB(150, 95, 130),
  Color3.fromRGB(95, 130, 165),
}
Theme.ICON = nil
Theme.BTN_SIZE = 56
Theme.CLASH_SIZE = 64
Theme.MINI_W = 112
Theme.MINI_H = 96
Theme.SINGLE_COLUMN_W = 360
Theme.PANEL_W = 540
Theme.PANEL_H = 380
Theme.PANEL_MIN_W = 540
Theme.PANEL_MIN_H = 380
Theme.PANEL_TRANSPARENCY = 0.03
Theme.TITLE_H = 50
Theme.PAD = 14
Theme.GAP = 12
Theme.CARD_GAP = 6
Theme.CARD_H = 44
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
Theme.AUTHOR_TRANSPARENCY = 0.22
Theme.SUBTEXT_TRANSPARENCY = 0
Theme.RADIUS = { panel = 16, card = 12, control = 8, pill = 999 }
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
  section = { size = 12, font = Theme.FONT.label, color = Theme.COLORS.text, transparency = 0.25 },
  control = { size = Theme.TEXT.control, font = Theme.FONT.label, color = Theme.COLORS.text, transparency = 0 },
  body = { size = Theme.TEXT.body, font = Theme.FONT.body, color = Theme.COLORS.text, transparency = 0.1 },
  description = { size = 11, font = Theme.FONT.body, color = Theme.COLORS.text, transparency = 0.4 },
}
Theme.MOTION = {
  press = { duration = 0.08, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  feedback = { duration = 0.16, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  control = { duration = 0.32, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  page = { duration = 0.42, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  panel = { duration = 0.52, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
}
Theme.SELECTOR_COLORS = {
  CPS = Theme.COLORS.accent,
  CPF = Theme.COLORS.accentPink,
  MS = Color3.fromRGB(234, 179, 8),
  Auto = Theme.COLORS.autoMode,
  Toggle = Theme.COLORS.accent,
  Hold = Theme.COLORS.hold,
}
Theme.DROPDOWN = { gap = 5, margin = 6, rowHeight = 32, rowGap = 3, padding = 4, selectionDelay = 0.18 }
Theme.PAGE_OFFSET = 70
Theme.SCROLLBAR = 3
Theme.LAYERS = { panel = 30, outline = 1000 }
Theme.CHILD_VERTICAL_PADDING = 6
Theme.CONTROL_BLEED = 2
Theme.DISPLAY_ORDER = 2147483647
Theme.SCREEN_LAYERS = { window = 1, information = 2, notifications = 3, popup = 4, modal = 5 }

-- Original appearance math (ui-audit/appearance.luau).
function Theme.borderColor(background)
  local hue, saturation, value = background:ToHSV()
  if saturation < 0.1 then
    hue, saturation = 0.69, 0.50
  end
  saturation = math.clamp(saturation, 0.45, 0.80)
  local brightness = value > 0.72 and value * 0.70 or math.clamp(value + 0.14, 0.25, 0.55)
  return Color3.fromHSV(hue, saturation, brightness)
end
function Theme.interactionColor(background, pressed)
  local hue, saturation, value = Theme.borderColor(background):ToHSV()
  return Color3.fromHSV(hue, saturation, math.min(0.72, value + (pressed and 0.09 or 0.05)))
end
function Theme.borderGradient(background, strength)
  local hue, saturation = background:ToHSV()
  local color = strength and strength > 0 and Theme.interactionColor(background, strength > 1) or Theme.borderColor(background)
  local _, tint, value = color:ToHSV()
  if saturation < 0.1 then
    hue = 0.69
  end
  return ColorSequence.new(Color3.fromHSV((hue - 0.025) % 1, tint, value), Color3.fromHSV((hue + 0.025) % 1, tint, value))
end

return Theme
