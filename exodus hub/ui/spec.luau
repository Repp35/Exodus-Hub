-- [[ ui/spec: fixed UI structure/logic. Sizes, layout, font, text
-- sizes, layers, dropdown geometry and motion timing live here and
-- never change with the theme. Everything purely visual -- color,
-- transparency, blur, outline, effects, radius -- is ui/theme.
-- Swapping the theme cannot move, resize, re-font or re-time. ]]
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
Spec.SECTION_TEXT_SIZE = 11
Spec.HUB_TEXT_SIZE = 14
Spec.AUTHOR_TEXT_SIZE = 14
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
-- Typography roles carry size/font only; color and transparency
-- come from the theme at render time (kit.typography).
Spec.TYPOGRAPHY = {
  page = { size = 17, font = Spec.FONT.strong },
  section = { size = Spec.SECTION_TEXT_SIZE, font = Spec.FONT.strong },
  control = { size = Spec.TEXT.control, font = Spec.FONT.label },
  body = { size = Spec.TEXT.body, font = Spec.FONT.body },
  description = { size = 11, font = Spec.FONT.body },
}
-- Motion system: long, smooth, dynamic -- nothing dry, no dead
-- start. Every preset is Cubic InOut (slow-fast-slow with a
-- visible first frame; Quint InOut started almost still, which
-- read as click delay, then ended dry) and every fade spans the
-- whole duration, overlapping its counterpart: page crossfade,
-- panel, modal/dropdown/disclosure/mini/toast surfaces all fade
-- long. Exits are a little faster than entrances, never a cut.
-- Small controls (toggle, thumb, hover, press) are gentler and
-- shorter, still eased both ways. No stagger, no start delay:
-- the response is visible from the first frame after the click.
Spec.MOTION = {
  press = { duration = 0.1, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  hover = { duration = 0.18, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  feedback = { duration = 0.24, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  pop = { duration = 0.3, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  control = { duration = 0.3, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  exit = { duration = 0.38, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  -- One preset for every floating surface entrance/exit (modal,
  -- dropdown, disclosure, mini, toast): long fade + short travel.
  surface = { duration = 0.45, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  page = { duration = 0.55, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  pageExit = { duration = 0.48, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  panel = { duration = 0.6, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
  panelExit = { duration = 0.5, style = Enum.EasingStyle.Cubic, direction = Enum.EasingDirection.InOut },
}
-- No stagger and no selection delay: anything that holds the
-- response back after a click reads as lag.
Spec.MOTION_STAGGER = 0
Spec.MOTION_STAGGER_MAX = 0
Spec.DROPDOWN = { gap = 4, margin = 6, rowHeight = 32, rowGap = 2, padding = 4, selectionDelay = 0 }
-- Directional navigation travel: horizontal page order, vertical
-- utility (header) layer. See ui/pages for the spatial model.
Spec.PAGE_OFFSET = 56
Spec.PAGE_OFFSET_Y = 46
Spec.SCROLLBAR = 3
Spec.LAYERS = { panel = 30, outline = 1000 }
Spec.CHILD_VERTICAL_PADDING = 6
Spec.CONTROL_BLEED = 2
Spec.DISPLAY_ORDER = 2147483647
Spec.SCREEN_LAYERS = { window = 1, information = 2, notifications = 3, popup = 4, modal = 5 }

return Spec
