-- [[ ui/theme: design tokens, motion presets and surface color math ]]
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
Theme.PARTICLE_COLORS = { Color3.fromRGB(85, 90, 140), Color3.fromRGB(110, 95, 150), Color3.fromRGB(150, 95, 130), Color3.fromRGB(95, 130, 165) }
Theme.ICON = nil
Theme.BTN_SIZE = 56
Theme.CLASH_SIZE = 64
Theme.MINI_W = 112
Theme.MINI_H = 96
-- Centered single-column content cap; pages also scale it with panel width
-- (see ui/pages) so components stay narrower than the panel on resize.
Theme.SINGLE_COLUMN_W = 330
Theme.PANEL_W = 540
Theme.PANEL_H = 380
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
Theme.AUTHOR_TRANSPARENCY = 0.22
Theme.RADIUS = { panel = 16, card = 12, control = 8, pill = 999 }
Theme.FONT = { body = Enum.Font.Gotham, label = Enum.Font.GothamSemibold, strong = Enum.Font.GothamBold }
Theme.TEXT = { body = 12, caption = 10, control = 13, title = 16 }
Theme.HEADING_OUTDENT = 20
Theme.TYPOGRAPHY = {
  page = { size = 16, font = Theme.FONT.strong, color = Theme.COLORS.text, transparency = 0 },
  section = { size = 12, font = Theme.FONT.label, color = Theme.COLORS.text, transparency = 0.25 },
  control = { size = Theme.TEXT.control, font = Theme.FONT.label, color = Theme.COLORS.text, transparency = 0 },
  body = { size = Theme.TEXT.body, font = Theme.FONT.body, color = Theme.COLORS.text, transparency = 0.1 },
  description = { size = 11, font = Theme.FONT.body, color = Theme.COLORS.text, transparency = 0.4 },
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
Theme.PAGE_TOP_OFFSET = 56
Theme.SCROLLBAR = 3
Theme.LAYERS = { panel = 30, outline = 1000 }
Theme.CHILD_VERTICAL_PADDING = 6
Theme.CONTROL_BLEED = 2
Theme.DISPLAY_ORDER = 2147483647
Theme.SCREEN_LAYERS = { window = 1, information = 2, notifications = 3, popup = 4, modal = 5 }

-- Surface color math (formerly ui/appearance). Stroke gradients are static:
-- hover/focus only recolors them, nothing tweens forever.
function Theme.borderColor(background, light)
  local hue, saturation, value = background:ToHSV()
  if saturation < 0.1 then
    hue, saturation = 0.69, 0.5
  end
  saturation = math.clamp(saturation, 0.45, 0.8)
  local brightness = value > 0.72 and value * 0.7 or math.clamp(value + 0.14, 0.25, 0.55)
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
