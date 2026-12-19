-- [[ ui/header: brand, author, hub logo and header buttons row ]]
--!optimize 2
-- header.create(kit, parent, brand { name, author, version }, scope)
-- -> { buttons, title, icon, setIcon(image, tint?), refresh(), setWidth(panelWidth) }
-- Brand reads "Exodus / Hub" in the normal font: "Hub" and the author
-- are smaller and transparent (author without a dash). The version is
-- not shown in the header so the brand layout never breaks; it stays
-- available through the session namespace/diagnostics.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local Header = {}
function Header.create(kit, parent, brand, scope)
  local T, inst = Theme.current, kit.instance
  local context = { brand = brand, scope = scope }
  local gap, buttonGap, buttonSize = 12, 6, 30
  local icon = inst("ImageLabel", {
    Name = "HubIcon",
    Position = UDim2.fromOffset(Spec.PAD, (Spec.TITLE_H - 28) / 2),
    Size = UDim2.fromOffset(28, 28),
    BackgroundTransparency = 1,
    BorderSizePixel = 0, -- logo image: no outline, ever
    ImageColor3 = Color3.new(1, 1, 1),
    ScaleType = Enum.ScaleType.Fit,
    Visible = false,
    ZIndex = 7,
  }, parent)
  local title = inst("Frame", { Name = "HeaderText", BackgroundTransparency = 1, ClipsDescendants = true, Active = true, ZIndex = 7 }, parent)
  local mainName, hubName = tostring(context.brand.name or "Exodus"):match("^(.-)%s+(Hub)$")
  if not mainName then
    mainName, hubName = tostring(context.brand.name or "Exodus"), nil
  end
  local brandLabel = inst("TextLabel", {
    Name = "Brand",
    BackgroundTransparency = 1,
    Text = mainName,
    RichText = false,
    TextColor3 = T.Text,
    TextSize = Spec.TITLE_TEXT_SIZE,
    Font = Spec.FONT.body,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    ZIndex = 7,
  }, title)
  local slashLabel = inst("TextLabel", {
    Name = "BrandSlash",
    BackgroundTransparency = 1,
    Text = "/",
    TextColor3 = T.Text,
    TextTransparency = Theme.TRANSPARENCY.HubText,
    TextSize = Spec.HUB_TEXT_SIZE,
    Font = Spec.FONT.body,
    TextXAlignment = Enum.TextXAlignment.Left,
    Visible = hubName ~= nil,
    ZIndex = 7,
  }, title)
  local hubLabel = inst("TextLabel", {
    Name = "BrandHub",
    BackgroundTransparency = 1,
    Text = hubName or "",
    TextColor3 = T.Text,
    TextTransparency = Theme.TRANSPARENCY.HubText,
    TextSize = Spec.HUB_TEXT_SIZE,
    Font = Spec.FONT.body,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    Visible = hubName ~= nil,
    ZIndex = 7,
  }, title)
  local author = inst("TextLabel", {
    Name = "Author",
    BackgroundTransparency = 1,
    Text = tostring(context.brand.author or ""),
    TextColor3 = T.Text,
    TextTransparency = Theme.TRANSPARENCY.AuthorText,
    TextSize = Spec.AUTHOR_TEXT_SIZE,
    Font = Spec.FONT.body,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    ZIndex = 7,
  }, title)
  local buttons = inst("ScrollingFrame", {
    Name = "HeaderButtons",
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -Spec.PAD, 0.5, -18),
    AnchorPoint = Vector2.new(1, 0),
    Size = UDim2.fromOffset(0, 38),
    CanvasSize = UDim2.new(),
    ScrollingDirection = Enum.ScrollingDirection.X,
    ScrollBarThickness = 0,
    ScrollBarImageColor3 = T.Text,
    ScrollBarImageTransparency = Theme.TRANSPARENCY.SecondaryText,
    Active = true,
    ClipsDescendants = true,
    ZIndex = 9,
  }, parent)
  inst("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    SortOrder = Enum.SortOrder.LayoutOrder,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    Padding = UDim.new(0, buttonGap),
  }, buttons)
  inst("UIPadding", { PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2) }, buttons)
  local panelWidth = Spec.PANEL_W
  local textService = game:GetService("TextService")
  local function measure(text, size)
    return math.ceil(textService:GetTextSize(text, size, Spec.measureFont("body"), Vector2.new(10000, Spec.TITLE_H)).X) + 2
  end
  local function refresh()
    local count = 0
    for _, child in ipairs(buttons:GetChildren()) do
      if child:IsA("GuiButton") and child.Visible then
        count += 1
      end
    end
    local contentWidth = math.max(0, count * buttonSize + math.max(0, count - 1) * buttonGap + 4)
    local available = math.floor(panelWidth * 0.35)
    local controlsWidth = math.min(contentWidth, available)
    buttons.Size, buttons.CanvasSize = UDim2.fromOffset(controlsWidth, 38), UDim2.fromOffset(contentWidth, 0)
    buttons.ScrollingEnabled = contentWidth > controlsWidth
    buttons.ScrollBarThickness = buttons.ScrollingEnabled and 2 or 0
    if not buttons.ScrollingEnabled then
      buttons.CanvasPosition = Vector2.new(0, 0)
    end
    local left = Spec.PAD + (icon.Visible and 28 + gap or 0)
    local width = math.max(0, panelWidth - Spec.PAD - controlsWidth - gap - left)
    title.Position, title.Size = UDim2.fromOffset(left, 0), UDim2.fromOffset(width, Spec.TITLE_H)
    local x = 0
    local brandWidth = math.min(width, measure(mainName, Spec.TITLE_TEXT_SIZE))
    brandLabel.Position, brandLabel.Size = UDim2.fromOffset(x, 0), UDim2.fromOffset(brandWidth, Spec.TITLE_H)
    x += brandWidth
    if hubName then
      local slashWidth = measure("/", Spec.HUB_TEXT_SIZE)
      slashLabel.Position, slashLabel.Size = UDim2.fromOffset(x + 4, 0), UDim2.fromOffset(slashWidth, Spec.TITLE_H)
      x += 4 + slashWidth + 4
      local hubWidth = math.min(math.max(0, width - x), measure(hubName, Spec.HUB_TEXT_SIZE))
      hubLabel.Position, hubLabel.Size = UDim2.fromOffset(x, 0), UDim2.fromOffset(hubWidth, Spec.TITLE_H)
      x += hubWidth
    end
    author.Position = UDim2.fromOffset(x + Spec.TITLE_SPACING, 0)
    author.Size = UDim2.fromOffset(math.max(0, width - x - Spec.TITLE_SPACING), Spec.TITLE_H)
    author.Visible = author.Text ~= "" and author.Size.X.Offset > 24
  end
  local function addButton(button)
    button.Size = UDim2.fromOffset(buttonSize, buttonSize)
    context.scope.connect(button:GetPropertyChangedSignal("Visible"), refresh)
    refresh()
  end
  context.scope.connect(buttons.ChildAdded, function(child)
    if child:IsA("GuiButton") then
      addButton(child)
    end
  end)
  context.scope.connect(buttons.ChildRemoved, refresh)
  refresh()
  return {
    buttons = buttons,
    title = title,
    icon = icon,
    setIcon = function(image, tint)
      icon.Image, icon.Visible = image or "", image ~= nil
      icon.ImageColor3 = tint or Color3.new(1, 1, 1)
      refresh()
    end,
    refresh = refresh,
    setWidth = function(width)
      width = tonumber(width)
      if width and width ~= panelWidth then
        panelWidth = width
        refresh()
      end
    end,
  }
end
return Header
