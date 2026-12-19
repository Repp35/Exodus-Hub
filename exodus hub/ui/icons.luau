-- [[ ui/icons: every icon drawn with shapes, generated from SVG.
-- Sources live in indeed/tools/icons/*.svg; indeed/tools/svg_to_icons.py
-- converts them to normalized segment/ring/dot/bar data in
-- ui/icon_paths.luau, drawn here with rotated Frames/UICorner/UIStroke
-- at whatever size the caller asks. No image assets, no executor
-- filesystem: same drawing in executor, Studio and offline tests.
-- Brand/game imagery is not an icon and stays an image elsewhere. ]]
--!optimize 2

local Theme = import("ui/theme")
local Paths = import("ui/icon_paths")
local Icons = {}

function Icons.create(parent, name, properties)
  local data = assert(Paths[name], "Unknown UI icon: " .. tostring(name))
  local icon = Instance.new("CanvasGroup")
  icon.Name = "Icon_" .. name
  icon.BackgroundTransparency, icon.BorderSizePixel, icon.GroupTransparency = 1, 0, 0
  icon.Active, icon.Selectable = false, false
  icon.AnchorPoint, icon.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
  icon.Size, icon.ZIndex = UDim2.fromOffset(18, 18), parent.ZIndex + 1
  for key, value in pairs(properties or {}) do
    icon[key] = value
  end
  -- Stroke widths are normalized to the icon size so the drawing
  -- scales as a whole (14px chevron, 18px header, child-scaled rows).
  local size = math.max(icon.Size.X.Offset, 1)
  local function shape(frameSize, position, rotation)
    local frame = Instance.new("Frame")
    frame.AnchorPoint, frame.Position = Vector2.new(0.5, 0.5), position
    frame.Size, frame.Rotation = frameSize, rotation or 0
    frame.BackgroundColor3, frame.BorderSizePixel = Theme.COLORS.icon, 0
    frame.Active, frame.Selectable, frame.ZIndex = false, false, icon.ZIndex
    local corner = Instance.new("UICorner")
    corner.CornerRadius, corner.Parent = UDim.new(0.5, 0), frame
    frame.Parent = icon
    return frame
  end
  for _, segment in ipairs(data.segments or {}) do
    local x1, y1, x2, y2, width = segment[1], segment[2], segment[3], segment[4], segment[5]
    local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    shape(UDim2.new(length, 0, 0, math.max(1, width * size)), UDim2.fromScale((x1 + x2) / 2, (y1 + y2) / 2), math.deg(math.atan2(y2 - y1, x2 - x1)))
  end
  for _, ring in ipairs(data.rings or {}) do
    local frame = shape(UDim2.fromScale(ring[3], ring[3]), UDim2.fromScale(ring[1], ring[2]))
    frame.BackgroundTransparency = 1
    local outline = Instance.new("UIStroke")
    outline.Color, outline.Thickness = Theme.COLORS.icon, math.max(1, ring[4] * size)
    outline.Parent = frame
  end
  for _, dot in ipairs(data.dots or {}) do
    shape(UDim2.fromScale(dot[3], dot[3]), UDim2.fromScale(dot[1], dot[2]))
  end
  for _, bar in ipairs(data.bars or {}) do
    local frame = shape(UDim2.fromScale(bar[3], bar[4]), UDim2.fromScale(bar[1] + bar[3] / 2, bar[2] + bar[4] / 2))
    frame:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 1)
  end
  icon.Parent = parent
  return icon
end

return Icons
