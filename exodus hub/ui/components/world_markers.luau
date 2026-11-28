-- [[ reusable world-space labels and outlines ]]
--!optimize 2
-- @modules uiworldmarkers
local Markers = {}
local Services = {
  TweenService = game:GetService("TweenService"),
  Players = game:GetService("Players"),
}
local screenGui, screenMarkers = nil, 0
local activeHighlights, highlightLimit = 0, 240
local function destroySafely(object)
  if object then
    pcall(function() object:Destroy() end)
  end
end
function Markers.setup() return true end
function Markers.label(name, parent)
  local label = Instance.new("TextLabel")
  label.Name = name
  label.BackgroundTransparency = 1
  label.BorderSizePixel = 0
  label.Font = Enum.Font.GothamBold
  label.TextColor3 = Color3.new(1, 1, 1)
  label.TextStrokeColor3 = Color3.new(0, 0, 0)
  label.TextStrokeTransparency = 0
  label.TextTruncate = Enum.TextTruncate.None
  label.TextWrapped = false
  label.TextXAlignment = Enum.TextXAlignment.Center
  label.TextYAlignment = Enum.TextYAlignment.Center
  label.Parent = parent
  return label
end
function Markers.billboard(name, adornee, parent)
  local gui = Instance.new("BillboardGui")
  gui.Name = name
  gui.Adornee = adornee
  gui.AlwaysOnTop = true
  gui.LightInfluence = 0
  gui.MaxDistance = 0
  gui.Size = UDim2.fromOffset(260, 24)
  gui.Parent = parent
  return gui
end
function Markers.highlight(esp, name, adornee, color)
  local highlight = Instance.new("Highlight")
  highlight:SetAttribute("UIComponent", true)
  highlight.Name = name
  highlight.Adornee = adornee
  highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
  highlight.FillColor = color
  highlight.FillTransparency = 1
  highlight.OutlineColor = color
  highlight.OutlineTransparency = 1
  highlight.Parent = adornee
  Services.TweenService
    :Create(highlight, TweenInfo.new(0.18), { FillTransparency = esp.FillTransparency, OutlineTransparency = esp.OutlineTransparency })
    :Play()
  return highlight
end
local function screenLayer()
  local player = Services.Players.LocalPlayer
  local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
  if not playerGui then
    return nil
  end
  if not screenGui or not screenGui.Parent then
    screenGui = Instance.new("ScreenGui")
    screenGui.Name = "ExodusESPOverlay"
    screenGui.IgnoreGuiInset = true
    screenGui.ResetOnSpawn = false
    screenGui.DisplayOrder = 2147483646
    screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screenGui.Parent = playerGui
  end
  return screenGui
end
local function textLabel(parent, name, size, position)
  local label = Markers.label(name, parent)
  label.Size, label.Position = size, position
  label.TextSize = 13
  label.TextYAlignment = Enum.TextYAlignment.Center
  return label
end
local function firstPart(adornee)
  if not adornee then
    return nil
  end
  if adornee:IsA("BasePart") then
    return adornee
  end
  if adornee:IsA("Model") then
    return adornee.PrimaryPart or adornee:FindFirstChildWhichIsA("BasePart", true)
  end
  return nil
end
local function selectionAdornee(adornee)
  if adornee and (adornee:IsA("Model") or adornee:IsA("BasePart")) then
    return adornee
  end
  return firstPart(adornee)
end
local function setVisible(marker, visible)
  visible = visible == true
  if marker.Gui then
    marker.Gui.Enabled = visible
  end
  if marker.Highlight then
    marker.Highlight.Enabled = visible
  end
  if marker.Box then
    marker.Box.Visible = visible and marker.boxEnabled == true
  end
  if marker.Arrow then
    marker.Arrow.Visible = visible and marker.arrowEnabled == true
  end
end
local function destroyObject(object)
  if object then
    pcall(function() object:Destroy() end)
  end
end
function Markers.create(definition)
  definition = definition or {}
  local marker = {
    Gui = nil,
    Highlight = nil,
    Box = nil,
    Arrow = nil,
    Adornee = definition.adornee,
    destroyed = false,
    boxEnabled = false,
    arrowEnabled = false,
  }
  local parent = definition.adornee
  if definition.label ~= false and parent then
    marker.Gui = Markers.billboard(definition.name or "ExodusESP", parent, parent)
    marker.Gui.Size = UDim2.fromOffset(280, 76)
    local holder = Instance.new("Frame")
    holder.Name = "Content"
    holder.BackgroundTransparency = 1
    holder.Size = UDim2.fromScale(1, 1)
    holder.Parent = marker.Gui
    marker.Label = textLabel(holder, "Label", UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 0))
    marker.Health = textLabel(holder, "Health", UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 34))
    marker.Health.TextSize = 11
    marker.Item = textLabel(holder, "Item", UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 50))
    marker.Gui.Enabled = false
  end
  if definition.highlight and activeHighlights < highlightLimit and parent then
    marker.Highlight = Instance.new("Highlight")
    marker.Highlight:SetAttribute("UIComponent", true)
    marker.Highlight.Name = definition.name or "ExodusESPHighlight"
    marker.Highlight.Adornee = parent
    marker.Highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    marker.Highlight.Parent = parent
    marker.Highlight.Enabled = false
    activeHighlights += 1
  end
  if definition.box3d and selectionAdornee(parent) then
    marker.Selection = Instance.new("SelectionBox")
    marker.Selection.Name = definition.name or "ExodusESPBox3D"
    marker.Selection.Adornee = selectionAdornee(parent)
    marker.Selection.LineThickness = 0.03
    marker.Selection.SurfaceTransparency = 1
    marker.Selection.Visible = false
    marker.Selection.Parent = firstPart(parent) or parent
  end
  if definition.box2d or definition.arrow then
    local layer = screenLayer()
    if layer then
      if definition.box2d then
        marker.Box = Instance.new("Frame")
        marker.Box.Name = definition.name or "ExodusESPBox2D"
        marker.Box.BackgroundTransparency = 1
        marker.Box.AnchorPoint = Vector2.new(0.5, 0.5)
        marker.Box.Visible = false
        marker.Box.ZIndex = 20
        marker.Box.Parent = layer
        marker.BoxStroke = Instance.new("UIStroke")
        marker.BoxStroke.Thickness = 1.5
        marker.BoxStroke.Parent = marker.Box
      end
      if definition.arrow then
        marker.Arrow = Instance.new("TextLabel")
        marker.Arrow.Name = definition.name or "ExodusESPArrow"
        marker.Arrow.BackgroundTransparency = 1
        marker.Arrow.Text = "▲"
        marker.Arrow.TextSize = 24
        marker.Arrow.Font = Enum.Font.GothamBold
        marker.Arrow.AnchorPoint = Vector2.new(0.5, 0.5)
        marker.Arrow.Visible = false
        marker.Arrow.ZIndex = 21
        marker.Arrow.Parent = layer
      end
    end
  end
  function marker.update(data)
    if marker.destroyed then
      return false
    end
    data = data or {}
    local color = data.color or Color3.new(1, 1, 1)
    local opacity = math.clamp(tonumber(data.opacity) or 1, 0, 1)
    if marker.Adornee ~= data.adornee and data.adornee then
      marker.Adornee = data.adornee
      if marker.Gui then
        marker.Gui.Adornee = data.adornee
      end
      if marker.Highlight then
        marker.Highlight.Adornee = data.adornee
      end
      if marker.Selection then
        marker.Selection.Adornee = selectionAdornee(data.adornee)
      end
    end
    if marker.Label then
      marker.Label.Text = tostring(data.label or "")
      marker.Label.TextColor3 = color
      marker.Label.TextTransparency = data.showLabel == false and 1 or 1 - opacity
      marker.Label.TextStrokeTransparency = data.showLabel == false and 1 or 1 - opacity
    end
    if marker.Health then
      marker.Health.Text = tostring(data.healthText or "")
      marker.Health.TextColor3 = color
      marker.Health.TextTransparency = data.showHealth == false and 1 or 1 - opacity
      marker.Health.TextStrokeTransparency = data.showHealth == false and 1 or 1 - opacity
    end
    if marker.Item then
      marker.Item.Text = tostring(data.itemText or "")
      marker.Item.TextColor3 = color
      marker.Item.TextTransparency = data.showItem == false and 1 or 1 - opacity
      marker.Item.TextStrokeTransparency = data.showItem == false and 1 or 1 - opacity
    end
    if marker.Highlight then
      marker.Highlight.FillColor = color
      marker.Highlight.OutlineColor = color
      marker.Highlight.FillTransparency = 1 - opacity * (data.showFill == false and 0 or 0.35)
      marker.Highlight.OutlineTransparency = 1 - opacity * (data.showOutline == false and 0 or 0.95)
    end
    if marker.Selection then
      marker.Selection.Color3 = color
      marker.Selection.SurfaceTransparency = 1 - opacity * 0.5
      marker.Selection.Visible = data.visible == true and data.showBox3d ~= false
    end
    if marker.Box then
      marker.BoxStroke.Color = color
      marker.BoxStroke.Transparency = data.visible == true and (data.showBox2d == false and 1 or 1 - opacity) or 1
      local screen = data.screen
      if screen and screen.x and screen.y and screen.w and screen.h then
        marker.Box.Position = UDim2.fromOffset(screen.x, screen.y)
        marker.Box.Size = UDim2.fromOffset(math.max(1, screen.w), math.max(1, screen.h))
      end
      marker.boxEnabled = data.showBox2d ~= false
    end
    if marker.Arrow then
      local screen = data.screen
      if screen and screen.x and screen.y then
        marker.Arrow.Position = UDim2.fromOffset(screen.x, screen.y)
        marker.Arrow.Rotation = tonumber(screen.angle) or 0
      end
      marker.Arrow.TextColor3 = color
      marker.Arrow.TextTransparency = 1 - opacity
      marker.arrowEnabled = data.offscreen == true
    end
    setVisible(marker, data.visible == true)
    return true
  end
  function marker.destroy()
    if marker.destroyed then
      return
    end
    marker.destroyed = true
    if marker.Highlight then
      activeHighlights = math.max(0, activeHighlights - 1)
    end
    destroyObject(marker.Gui)
    destroyObject(marker.Highlight)
    destroyObject(marker.Selection)
    destroyObject(marker.Box)
    destroyObject(marker.Arrow)
    marker.Gui, marker.Highlight, marker.Selection, marker.Box, marker.Arrow = nil, nil, nil, nil, nil
    screenMarkers = math.max(0, screenMarkers - 1)
    if screenMarkers == 0 and screenGui then
      destroyObject(screenGui)
      screenGui = nil
    end
  end
  screenMarkers += 1
  return marker
end
function Markers.destroy(marker)
  if not marker then
    return
  end
  if type(marker.destroy) == "function" then
    marker.destroy()
    return
  end
  local gui, highlight = marker.Gui, marker.Highlight
  if gui and gui.Parent then
    for _, label in ipairs(gui:GetDescendants()) do
      if label:IsA("TextLabel") then
        Services.TweenService:Create(label, TweenInfo.new(0.16), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
      end
    end
  end
  if highlight and highlight.Parent then
    Services.TweenService:Create(highlight, TweenInfo.new(0.16), { FillTransparency = 1, OutlineTransparency = 1 }):Play()
  end
  task.delay(0.18, function()
    destroySafely(gui)
    destroySafely(highlight)
  end)
end

Markers.__contract = { access = { default = "ui.use" }, provides = { "setup", "label", "billboard", "highlight", "create", "destroy" }, requires = {} }
return Markers
