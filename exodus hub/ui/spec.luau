-- [[ ui/spec: fixed UI specification. Layout, typography, motion and
-- layers live here and never change with the theme; ui/theme is color
-- only. Swapping the theme cannot move, resize or re-time the UI. ]]
--!optimize 2

local Spec = {}

Spec.BTN_SIZE = 56
Spec.CLASH_SIZE = 64
Spec.MINI_W = 112
Spec.MINI_H = 96
Spec.SINGLE_COLUMN_W = 360
Spec.PANEL_W = 540
Spec.PANEL_H = 380
Spec.PANEL_MIN_W = 540
Spec.PANEL_MIN_H = 380
Spec.PANEL_TRANSPARENCY = 0.03
Spec.TITLE_H = 50
Spec.PAD = 14
Spec.GAP = 12
Spec.CARD_GAP = 6
Spec.CARD_H = 44
Spec.SLIDER_H = 60
Spec.BLOCK_GAP = 14
Spec.HEADING_GAP = 4
Spec.HEADING_TOP = 4
Spec.HEADING_BOTTOM = 6
Spec.RATE_CARD_H = 64
Spec.DRAG_EDGE = 8
Spec.DRAG_THRESHOLD_SQ = 100
Spec.TITLE_SPACING = 7
Spec.TITLE_TEXT_SIZE = 16
Spec.HUB_TEXT_SIZE = 13
Spec.HUB_TRANSPARENCY = 0.35
Spec.AUTHOR_TEXT_SIZE = 14
Spec.AUTHOR_TRANSPARENCY = 0.22
Spec.SECONDARY_TEXT_TRANSPARENCY = 0.4
Spec.RADIUS = { panel = 16, card = 12, control = 8, pill = 999 }
Spec.FONT_FAMILY = "Gotham"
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
Spec.FONT = FONT_FAMILIES[Spec.FONT_FAMILY]()
function Spec.measureFont(role)
  local font = Spec.FONT[role]
  if typeof(font) == "EnumItem" then
    return font
  end
  return FONT_FAMILIES.Gotham()[role]
end
function Spec.applyFont(object, role)
  local font = Spec.FONT[role]
  if typeof(font) == "FontFace" or typeof(font) == "Font" then
    object.FontFace = font
  else
    object.Font = font
  end
end
Spec.TEXT = { body = 12, caption = 10, control = 13, title = 16 }
Spec.HEADING_OUTDENT = 20
-- Typography roles carry size/font/transparency only; the color always
-- comes from the theme text color at render time (kit.typography).
Spec.TYPOGRAPHY = {
  page = { size = 16, font = Spec.FONT.strong, transparency = 0 },
  section = { size = 12, font = Spec.FONT.label, transparency = 0.25 },
  control = { size = Spec.TEXT.control, font = Spec.FONT.label, transparency = 0 },
  body = { size = Spec.TEXT.body, font = Spec.FONT.body, transparency = 0.1 },
  description = { size = 11, font = Spec.FONT.body, transparency = 0.4 },
}
Spec.MOTION = {
  press = { duration = 0.08, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  feedback = { duration = 0.16, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  control = { duration = 0.32, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  page = { duration = 0.42, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
  panel = { duration = 0.52, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.Out },
}
Spec.DROPDOWN = { gap = 5, margin = 6, rowHeight = 32, rowGap = 3, padding = 4, selectionDelay = 0.18 }
Spec.PAGE_OFFSET = 70
Spec.SCROLLBAR = 3
Spec.LAYERS = { panel = 30, outline = 1000 }
Spec.CHILD_VERTICAL_PADDING = 6
Spec.CONTROL_BLEED = 2
Spec.DISPLAY_ORDER = 2147483647
Spec.SCREEN_LAYERS = { window = 1, information = 2, notifications = 3, popup = 4, modal = 5 }

return Spec
