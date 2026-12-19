-- [[ ui/header: brand, author, hub icon and header buttons row ]]
--!optimize 2
-- header.create(kit, parent, brand { name, author, version }, scope)
-- -> { buttons, title, icon, setIcon(image), refresh(), setWidth(panelWidth) }

local Theme = import("ui/theme")
local Header = {}
function Header.create(kit, parent, brand, scope)
  local T, inst = Theme, kit.instance
  local motion = kit.createMotion(scope)
  local context = { brand = brand, scope = scope }
  local gap, buttonGap, buttonSize = 10, 6, 30
  -- Brand mark: the ghost logo (same as the owner's ghost site) +
  -- lowercase "exodus / hub" -- white semibold, faded slash and
  -- white-transparent second word, like ghost/search. No logo asset,
  -- no mark at all.
  local icon = inst("ImageLabel", {
    Name = "HubIcon",
    Position = UDim2.fromOffset(T.PAD, (T.TITLE_H - 24) / 2),
    Size = UDim2.fromOffset(27, 24),
    BackgroundTransparency = 1,
    ImageColor3 = T.LOGO_TINT,
    ScaleType = Enum.ScaleType.Fit,
    Visible = false,
    ZIndex = 8,
  }, parent)
  local title = inst("Frame", { Name = "HeaderText", BackgroundTransparency = 1, ClipsDescendants = true, Active = true, ZIndex = 7 }, parent)
  local primary, secondary = string.match(context.brand.name, "^(%S+)%s+(.+)$")
  primary = string.lower(primary or context.brand.name)
  secondary = secondary and string.lower(secondary) or nil
  local function brandLabel(name, text, color, transparency)
    return inst("TextLabel", {
      Name = name,
      BackgroundTransparency = 1,
      Text = text,
      RichText = false,
      TextColor3 = color,
      TextTransparency = transparency or 0,
      TextSize = T.TITLE_TEXT_SIZE,
      Font = T.FONT.label,
      TextXAlignment = Enum.TextXAlignment.Left,
      TextTruncate = Enum.TextTruncate.AtEnd,
      ZIndex = 7,
    }, title)
  end
  local brandPrimary = brandLabel("BrandPrimary", primary, T.COLORS.text)
  local brandSlash = secondary and brandLabel("BrandSlash", " / ", T.COLORS.text, T.SUBTEXT_TRANSPARENCY) or nil
  local brandSecondary = secondary and brandLabel("BrandSecondary", secondary, T.COLORS.text, T.SUBTEXT_TRANSPARENCY) or nil
  local version = context.brand.version
      and inst("TextLabel", {
        Name = "BrandVersion",
        BackgroundTransparency = 1,
        Text = "v" .. context.brand.version,
        TextColor3 = T.COLORS.text,
        TextTransparency = T.SUBTEXT_TRANSPARENCY,
        TextSize = T.AUTHOR_TEXT_SIZE - 1,
        Font = T.FONT.body,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
      }, title)
    or nil
  local author = inst("TextLabel", {
    Name = "Author",
    BackgroundTransparency = 1,
    Text = context.brand.author,
    TextColor3 = T.COLORS.text,
    TextTransparency = T.AUTHOR_TRANSPARENCY,
    TextSize = T.AUTHOR_TEXT_SIZE,
    Font = T.FONT.body,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    ZIndex = 7,
  }, title)
  local buttons = inst("ScrollingFrame", {
    Name = "HeaderButtons",
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -T.PAD, 0.5, -18),
    AnchorPoint = Vector2.new(1, 0),
    Size = UDim2.fromOffset(0, 38),
    CanvasSize = UDim2.new(),
    ScrollingDirection = Enum.ScrollingDirection.X,
    ScrollBarThickness = 0,
    ScrollBarImageColor3 = T.COLORS.placeholder,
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
  local refreshed, authorShown, iconRevision = false, nil, 0
  local panelWidth = T.PANEL_W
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
    buttons.CanvasSize = UDim2.fromOffset(contentWidth, 0)
    buttons.ScrollingEnabled = contentWidth > controlsWidth
    buttons.ScrollBarThickness = buttons.ScrollingEnabled and 2 or 0
    if not buttons.ScrollingEnabled then
      buttons.CanvasPosition = Vector2.new(0, 0)
    end
    local left = T.PAD + (icon.Visible and 27 + gap or 0)
    local width = math.max(0, panelWidth - T.PAD - controlsWidth - gap - left)
    local textService = game:GetService("TextService")
    local function measure(text, size, role)
      return math.ceil(textService:GetTextSize(text, size, T.measureFont(role), Vector2.new(10000, T.TITLE_H)).X) + 1
    end
    -- Segment widths from real text metrics: primary / slash /
    -- secondary / version sit side by side, author takes the rest.
    local segments = { { brandPrimary, measure(brandPrimary.Text, T.TITLE_TEXT_SIZE, "label") } }
    if brandSlash and brandSecondary then
      segments[#segments + 1] = { brandSlash, measure(brandSlash.Text, T.TITLE_TEXT_SIZE, "label") }
      segments[#segments + 1] = { brandSecondary, measure(brandSecondary.Text, T.TITLE_TEXT_SIZE, "label") }
    end
    if version then
      segments[#segments + 1] = { version, measure(version.Text, T.AUTHOR_TEXT_SIZE - 1, "body") + T.TITLE_SPACING }
    end
    local brandWidth = 0
    for _, segment in ipairs(segments) do
      brandWidth += segment[2]
    end
    brandWidth = math.min(width, brandWidth)
    local x = 0
    for _, segment in ipairs(segments) do
      segment[1].Position = UDim2.fromOffset(x, 0)
      segment[1].Size = UDim2.fromOffset(segment[2], T.TITLE_H)
      x += segment[2]
    end
    local authorWidth = math.max(0, width - brandWidth - T.TITLE_SPACING)
    local shown = authorWidth > 24
    if refreshed then
      motion.play(buttons, "feedback", { Size = UDim2.fromOffset(controlsWidth, 38) })
      motion.play(title, "feedback", { Position = UDim2.fromOffset(left, 0), Size = UDim2.fromOffset(width, T.TITLE_H) })
      motion.play(author, "feedback", {
        Position = UDim2.fromOffset(brandWidth + T.TITLE_SPACING, 0),
        Size = UDim2.fromOffset(authorWidth, T.TITLE_H),
        TextTransparency = shown and T.AUTHOR_TRANSPARENCY or 1,
      }, function()
        if authorShown == false then
          author.Visible = false
        end
      end)
      if shown then
        author.Visible = true
      end
    else
      refreshed = true
      buttons.Size = UDim2.fromOffset(controlsWidth, 38)
      title.Position, title.Size = UDim2.fromOffset(left, 0), UDim2.fromOffset(width, T.TITLE_H)
      author.Position = UDim2.fromOffset(brandWidth + T.TITLE_SPACING, 0)
      author.Size = UDim2.fromOffset(authorWidth, T.TITLE_H)
      author.Visible = shown
    end
    authorShown = shown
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
    setIcon = function(image)
      iconRevision += 1
      local revision = iconRevision
      if image then
        icon.Image = image
        if not icon.Visible then
          icon.Visible = true
          icon.ImageTransparency = 1
        end
        motion.play(icon, "control", { ImageTransparency = 0 })
        refresh()
      elseif icon.Visible then
        motion.play(icon, "feedback", { ImageTransparency = 1 }, function()
          if iconRevision == revision then
            icon.Image, icon.Visible = "", false
            refresh()
          end
        end)
      else
        icon.Image, icon.Visible = "", false
        refresh()
      end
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
