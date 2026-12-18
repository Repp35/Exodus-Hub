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
  local gap, buttonGap, buttonSize = 12, 6, 30
  local icon = inst("ImageLabel", {
    Name = "HubIcon",
    Position = UDim2.fromOffset(T.PAD, (T.TITLE_H - 28) / 2),
    Size = UDim2.fromOffset(28, 28),
    BackgroundTransparency = 1,
    ImageColor3 = T.COLORS.icon,
    ScaleType = Enum.ScaleType.Fit,
    Visible = false,
    ZIndex = 7,
  }, parent)
  local title = inst("Frame", { Name = "HeaderText", BackgroundTransparency = 1, ClipsDescendants = true, Active = true, ZIndex = 7 }, parent)
  local brand = inst("TextLabel", {
    Name = "Brand",
    BackgroundTransparency = 1,
    Text = context.brand.name .. (context.brand.version and (" | v" .. context.brand.version) or ""),
    RichText = false,
    TextColor3 = T.COLORS.text,
    TextSize = T.TITLE_TEXT_SIZE,
    Font = Enum.Font.GothamBlack,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    ZIndex = 7,
  }, title)
  local author = inst("TextLabel", {
    Name = "Author",
    BackgroundTransparency = 1,
    Text = "— " .. context.brand.author,
    TextColor3 = T.COLORS.text,
    TextTransparency = T.AUTHOR_TRANSPARENCY,
    TextSize = T.AUTHOR_TEXT_SIZE,
    Font = Enum.Font.Gotham,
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
    ScrollBarImageColor3 = T.COLORS.subtext,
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
    local left = T.PAD + (icon.Visible and 28 + gap or 0)
    local width = math.max(0, panelWidth - T.PAD - controlsWidth - gap - left)
    local plain = context.brand.name .. (context.brand.version and (" | v" .. context.brand.version) or "")
    local bounds = game:GetService("TextService"):GetTextSize(plain, T.TITLE_TEXT_SIZE, Enum.Font.GothamBlack, Vector2.new(10000, T.TITLE_H))
    local brandWidth = math.min(width, math.ceil(bounds.X) + 2)
    local authorWidth = math.max(0, width - brandWidth - T.TITLE_SPACING)
    local shown = authorWidth > 24
    if refreshed then
      motion.play(buttons, "feedback", { Size = UDim2.fromOffset(controlsWidth, 38) })
      motion.play(title, "feedback", { Position = UDim2.fromOffset(left, 0), Size = UDim2.fromOffset(width, T.TITLE_H) })
      motion.play(brand, "feedback", { Size = UDim2.fromOffset(brandWidth, T.TITLE_H) })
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
      brand.Size = UDim2.fromOffset(brandWidth, T.TITLE_H)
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
        icon.Image = ""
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
