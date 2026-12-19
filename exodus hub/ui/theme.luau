-- [[ ui/theme: color only. The palette and color derivations live
-- here; layout, typography, motion and layers are fixed in ui/spec
-- and never change when the theme changes. Secondary text is the
-- text color with transparency (ui/spec), never a gray token. ]]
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
Theme.COLORS.warning = Color3.fromRGB(234, 179, 8)
Theme.BASE = Theme.COLORS.bg
Theme.PARTICLE_COLORS = {
  Color3.fromRGB(85, 90, 140),
  Color3.fromRGB(110, 95, 150),
  Color3.fromRGB(150, 95, 130),
  Color3.fromRGB(95, 130, 165),
}
Theme.SELECTOR_COLORS = {
  CPS = Theme.COLORS.accent,
  CPF = Theme.COLORS.accentPink,
  MS = Color3.fromRGB(234, 179, 8),
  Auto = Theme.COLORS.autoMode,
  Toggle = Theme.COLORS.accent,
  Hold = Theme.COLORS.hold,
}

-- Original appearance math (ui-audit/appearance.luau): outline and
-- interaction colors derived from a surface color. Color only.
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
