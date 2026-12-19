-- [[ editors ]]
--!optimize 2

-- state
local Editors = {}
local UIS = game:GetService("UserInputService")

-- install
function Editors.install(context)
  local kit, components, Spec, T, FONT, TEXT = context.kit, context.components, context.Spec, context.T, context.FONT, context.TEXT
  local inst, text, control, title, button = context.inst, context.text, context.control, context.title, context.button
  local commit, bind, read, finite = context.commit, context.bind, context.read, context.finite

  -- slider
  function components.slider(parent, definition)
    definition = definition or {}
    local minimum, maximum = finite(definition.min) or 0, finite(definition.max) or 100
    local step = finite(definition.increment or definition.step) or 1
    assert(maximum > minimum and step > 0, "slider requires max > min and step > 0")
    local height = definition.description and 88 or (definition.compact and Spec.CARD_H or Spec.SLIDER_H)
    local handle = control(parent, definition, height)
    title(handle, definition, 72, math.min(height - 24, 70))
    local label = text(handle.Root, "", {
      Name = "Value",
      Size = UDim2.fromOffset(68, 20),
      Position = UDim2.new(1, -82, 0, 5),
      TextSize = TEXT.caption,
      TextXAlignment = Enum.TextXAlignment.Right,
    })
    local track = inst("Frame", {
      Name = "Track",
      Size = UDim2.new(1, -28, 0, 6),
      Position = UDim2.new(0, 14, 1, -17),
      BackgroundColor3 = T.SliderRail,
      ZIndex = 8,
    }, handle.Root)
    kit.corner(track, T.Radius.Pill)
    kit.stroke(track)
    local fill = inst("Frame", { Name = "Fill", BackgroundColor3 = definition.color or T.SliderFill, Size = UDim2.new(), ZIndex = 9 }, track)
    kit.corner(fill, T.Radius.Pill)
    local knob = inst("Frame", {
      Name = "Thumb",
      AnchorPoint = Vector2.new(0.5, 0.5),
      Size = UDim2.fromOffset(14, 14),
      BackgroundColor3 = T.SliderThumb,
      ZIndex = 10,
    }, track)
    kit.corner(knob, T.Radius.Pill)
    local hit = button(handle.Root, "", {
      Name = "SliderHitbox",
      Size = UDim2.new(1, 0, 0, 28),
      Position = UDim2.new(0, 0, 1, -28),
      BackgroundTransparency = 1,
      ZIndex = 11,
    })
    hit.NextSelectionLeft, hit.NextSelectionRight = hit, hit
    local gradient

    -- gradient
    function handle.setGradient(sequence, transparency)
      assert(sequence == nil or typeof(sequence) == "ColorSequence", "Slider gradient must be a ColorSequence")
      assert(transparency == nil or typeof(transparency) == "NumberSequence", "Slider gradient transparency must be a NumberSequence")
      if sequence then
        if not gradient then
          gradient = inst("UIGradient", {}, track)
        end
        gradient.Color, gradient.Enabled = sequence, true
        gradient.Transparency = transparency or NumberSequence.new(0)
        track.BackgroundColor3, fill.Visible = Color3.new(1, 1, 1), false
      else
        if gradient then
          gradient.Enabled = false
        end
        track.BackgroundColor3, fill.Visible = T.SliderRail, true
      end
    end
    handle.setGradient(definition.gradient, definition.gradientTransparency)

    -- value
    local value, dragging = nil, false
    kit.feedback(handle.scope, hit, function(active, pressed)
      track:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
    end, function()
      return handle.enabled and not handle.locked
    end)
    local function normalize(nextValue)
      return math.clamp(minimum + math.floor(((finite(nextValue) or minimum) - minimum) / step + 0.5) * step, minimum, maximum)
    end
    function handle.setValue(nextValue)
      local first = value == nil
      value = normalize(nextValue)
      local alpha = (value - minimum) / (maximum - minimum)
      if first or dragging then
        fill.Size = UDim2.fromScale(alpha, 1)
        knob.Position = UDim2.new(alpha, 0, 0.5, 0)
      else
        kit.apply(fill, { Size = UDim2.fromScale(alpha, 1) })
        kit.apply(knob, { Position = UDim2.new(alpha, 0, 0.5, 0) })
        kit.apply(label, { TextTransparency = 0 })
      end
      label.Text = definition.format and tostring(definition.format(value))
        or tostring(math.floor(value * 1000 + 0.5) / 1000) .. (definition.valueName and " " .. definition.valueName or "")
    end
    function handle.getValue()
      return value
    end
    local function change(nextValue)
      local normalized = normalize(nextValue)
      if normalized ~= value and commit(handle, definition, normalized) then
        handle.setValue(normalized)
      end
    end

    -- drag
    local cancelDrag = kit.drag(handle.scope, hit, function(input)
      if handle.enabled and not handle.locked and not kit.isLocked(handle) and track.AbsoluteSize.X > 0 then
        dragging = true
        change(minimum + math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1) * (maximum - minimum))
        dragging = false
      end
    end, function()
      return handle.enabled and not handle.locked and not kit.isLocked(handle) and not kit.isBlocked(handle)
    end)
    context.drags[cancelDrag] = true
    handle.scope.add(function()
      context.drags[cancelDrag] = nil
    end)
    handle.scope.connect(UIS.InputBegan, function(input)
      if
        kit.isBlocked(handle)
        or not handle.enabled
        or handle.locked
        or kit.isLocked(handle)
        or UIS:GetFocusedTextBox()
        or game:GetService("GuiService").SelectedObject ~= hit
      then
        return
      end
      if input.KeyCode == Enum.KeyCode.Left or input.KeyCode == Enum.KeyCode.DPadLeft then
        change(value - step)
      end
      if input.KeyCode == Enum.KeyCode.Right or input.KeyCode == Enum.KeyCode.DPadRight then
        change(value + step)
      end
    end)
    context.shortcut(handle, definition.shortcutKey, -64, true)
    handle.setValue(read(definition.key, definition.value ~= nil and definition.value or definition.default))
    bind(handle, definition.key, handle.setValue)
    return handle
  end
  local normalized = context.colorValue

  -- text
  function components.textInput(parent, definition)
    definition = definition or {}
    local height = definition.fullWidth and 82 or (definition.description and Spec.CARD_H + 22 or Spec.CARD_H)
    local handle = control(parent, definition, height)
    local _, description = title(handle, definition, definition.fullWidth and 0 or 76, definition.fullWidth and 28 or height)
    local input = inst("TextBox", {
      Name = "Input",
      Selectable = true,
      Active = true,
      Size = definition.fullWidth and UDim2.new(1, -28, 0, 34) or UDim2.fromOffset(62, 30),
      Position = definition.fullWidth and UDim2.fromOffset(14, 34) or UDim2.new(1, -76, 0.5, -15),
      BackgroundColor3 = T.Input,
      TextColor3 = T.InputText,
      TextSize = TEXT.control,
      Font = FONT.strong,
      ClearTextOnFocus = false,
      PlaceholderText = definition.placeholder or "",
      PlaceholderColor3 = T.InputPlaceholder,
      ZIndex = 11,
    }, handle.Root)
    if definition.fullWidth and description then
      description.AutomaticSize = Enum.AutomaticSize.Y
      description.Size = UDim2.new(1, -28, 0, 0)
      local function layout()
        local ancestor, scale = handle.Root, 1
        while ancestor do
          local transform = ancestor:FindFirstChildOfClass("UIScale")
          if transform then
            scale *= transform.Scale
          end
          ancestor = ancestor.Parent
        end
        local y = description.Position.Y.Offset + description.AbsoluteSize.Y / math.max(0.01, scale) + 10
        input.Position = UDim2.fromOffset(14, y)
        handle.Root.Size = UDim2.new(1, -8, 0, y + 34 + 14)
      end
      handle.scope.connect(description:GetPropertyChangedSignal("AbsoluteSize"), layout)
      handle.scope.connect(handle.Root:GetPropertyChangedSignal("AbsoluteSize"), layout)
      layout()
    end
    kit.corner(input)
    kit.stroke(input)
    kit.focusable(handle.scope, input)

    -- value
    local value
    function handle.setValue(nextValue)
      value = nextValue
      if UIS:GetFocusedTextBox() == input then
        return
      end
      input.Text = tostring(definition.format and definition.format(value) or (value == nil and "" or value))
    end
    function handle.getValue()
      return value
    end
    function handle.setText(nextText)
      input.Text = tostring(nextText)
    end
    function handle.getText()
      return input.Text
    end

    -- commit
    handle.scope.connect(input.FocusLost, function(enterPressed)
      if not handle.enabled or handle.locked or kit.isLocked(handle) then
        handle.setValue(read(definition.key, value))
        return
      end
      local nextValue = input.Text
      if definition.parse then
        nextValue = definition.parse(input.Text)
      end
      if definition.numeric then
        nextValue = finite(input.Text)
        if nextValue then
          nextValue = math.clamp(nextValue, definition.min or 0, definition.max or math.huge)
          nextValue = nextValue / (definition.displayScale or 1)
        end
      end
      local valid, reason = nextValue ~= nil, nil
      if valid and definition.validate then
        valid, reason = definition.validate(nextValue)
      end
      if valid and commit(handle, definition, nextValue) then
        value = nextValue
      elseif reason then
        kit.notify(tostring(reason), true)
      end
      handle.setValue(read(definition.key, value))
      if definition.onSubmit then
        definition.onSubmit(input.Text, enterPressed)
      end
    end)
    handle.setValue(read(definition.key, definition.value ~= nil and definition.value or definition.default))
    bind(handle, definition.key, handle.setValue)
    return handle
  end

  -- numeric
  function components.number(parent, definition)
    local copy = table.clone(definition)
    copy.numeric = true
    copy.format = function(value)
      return tostring((finite(value) or 0) * (definition.displayScale or 1))
    end
    return components.textInput(parent, copy)
  end

  -- modal
  function components.__openColorModal(initial, onCommit)
    initial = normalized(initial)
    local original = Color3.new(initial.r, initial.g, initial.b)
    local hue, saturation, brightness = original:ToHSV()
    local alpha = initial.a
    local function current()
      local color = Color3.fromHSV(hue, saturation, brightness)
      return { r = color.R, g = color.G, b = color.B, a = alpha }, color
    end
    return kit.openModal({
      title = "Cor",
      width = 360,
      actions = { { id = "cancel", label = "Cancelar" }, { id = "confirm", label = "Aplicar", primary = true } },
      onConfirm = function()
        if not onCommit then
          return true
        end
        kit.confirming = true
        local ok, accepted = pcall(onCommit, current())
        kit.confirming = false
        if not ok then
          error(accepted, 0)
        end
        return accepted
      end,
    }, function(parent, owner, modal)
      -- square
      local square = inst("Frame", {
        Name = "SaturationValue",
        Size = UDim2.new(1, -8, 0, 108),
        BackgroundColor3 = Color3.fromHSV(hue, 1, 1),
        Active = true,
        LayoutOrder = 1,
        ZIndex = 6,
      }, parent)
      kit.corner(square)
      local camera = workspace.CurrentCamera
      local function fitSquare()
        local height = camera and camera.ViewportSize.Y or 720
        local fixedHeight = 130 + 32 + context.Spec.CARD_H * 2 + 52 + context.Spec.CARD_GAP * 3
        square.Size = UDim2.new(1, -8, 0, math.clamp(height - fixedHeight, 56, 108))
      end
      if camera then
        owner.connect(camera:GetPropertyChangedSignal("ViewportSize"), fitSquare)
      end
      fitSquare()
      local white = inst("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 7 }, square)
      kit.corner(white)
      inst("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }) }, white)
      local black = inst("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), ZIndex = 8 }, square)
      kit.corner(black)
      inst("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }) }, black)
      local cursor = inst("Frame", {
        Name = "Cursor",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = T.ColorCursor,
        ZIndex = 9,
      }, square)
      kit.corner(cursor, T.Radius.ColorCursor)
      kit.stroke(cursor)
      local spectrum = {}
      for index = 0, 6 do
        spectrum[#spectrum + 1] = ColorSequenceKeypoint.new(index / 6, Color3.fromHSV(index / 6, 1, 1))
      end
      local refresh

      -- sliders
      local hueSlider = components.slider(parent, {
        name = "HueSlider",
        title = "Matiz",
        compact = true,
        min = 0,
        max = 360,
        step = 1,
        value = hue * 360,
        valueName = "°",
        gradient = ColorSequence.new(spectrum),
        onChange = function(_, value)
          hue = value / 360
          if refresh then
            refresh()
          end
        end,
      })
      hueSlider.Root.LayoutOrder = 2
      owner.add(hueSlider, hueSlider.destroy)
      local opacitySlider = components.slider(parent, {
        name = "OpacitySlider",
        title = "Opacidade",
        compact = true,
        min = 0,
        max = 100,
        step = 1,
        value = alpha * 100,
        valueName = "%",
        onChange = function(_, value)
          alpha = value / 100
          if refresh then
            refresh()
          end
        end,
      })
      opacitySlider.Root.LayoutOrder = 3
      owner.add(opacitySlider, opacitySlider.destroy)

      -- values
      local row = inst("Frame", { Name = "ColorValues", Size = UDim2.new(1, -8, 0, 52), BackgroundTransparency = 1, LayoutOrder = 4, ZIndex = 6 }, parent)
      local function label(value, x, width)
        kit.typography(row, value, "description", { Position = UDim2.new(x, 0, 0, 0), Size = UDim2.new(width, 0, 0, 16), ZIndex = 7 })
      end
      label("HEX", 0, 0.55)
      label("Antes", 0.59, 0.19)
      label("Nova", 0.81, 0.19)
      local hex = inst("TextBox", {
        Name = "Hex",
        Position = UDim2.fromOffset(0, 22),
        Size = UDim2.new(0.55, 0, 0, 30),
        ClearTextOnFocus = false,
        Text = "",
        PlaceholderText = "#RRGGBB",
        PlaceholderColor3 = T.InputPlaceholder,
        Font = context.FONT.strong,
        TextSize = context.TEXT.control,
        TextColor3 = T.InputText,
        BackgroundColor3 = T.Input,
        ZIndex = 7,
      }, row)
      kit.corner(hex)
      kit.stroke(hex)
      kit.focusable(owner, hex)
      local previous = inst("Frame", {
        Name = "Previous",
        Position = UDim2.new(0.59, 0, 0, 22),
        Size = UDim2.new(0.19, 0, 0, 30),
        BackgroundColor3 = original,
        BackgroundTransparency = 1 - initial.a,
        ZIndex = 7,
      }, row)
      local preview = inst("Frame", {
        Name = "Current",
        Position = UDim2.new(0.81, 0, 0, 22),
        Size = UDim2.new(0.19, 0, 0, 30),
        BackgroundColor3 = original,
        ZIndex = 7,
      }, row)
      kit.corner(previous)
      kit.stroke(previous)
      kit.corner(preview)
      kit.stroke(preview)

      -- refresh
      refresh = function()
        local _, color = current()
        square.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
        cursor.Position = UDim2.new(saturation, (0.5 - saturation) * 12, 1 - brightness, (brightness - 0.5) * 12)
        kit.apply(preview, { BackgroundColor3 = color, BackgroundTransparency = 1 - alpha })
        if game:GetService("UserInputService"):GetFocusedTextBox() ~= hex then
          hex.Text = "#" .. color:ToHex():upper()
        end
        opacitySlider.setGradient(ColorSequence.new(color), NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }))
        hueSlider.setValue(hue * 360)
        opacitySlider.setValue(alpha * 100)
      end
      owner.connect(hex.FocusLost, function()
        local value = hex.Text:gsub("#", "")
        if value:match("^%x%x%x%x%x%x$") then
          hue, saturation, brightness = Color3.fromHex(value):ToHSV()
        end
        hex.Text = "#" .. Color3.fromHSV(hue, saturation, brightness):ToHex():upper()
        refresh()
      end)
      kit.drag(owner, square, function(input)
        local position, size = square.AbsolutePosition, square.AbsoluteSize
        saturation = math.clamp((input.Position.X - position.X) / math.max(1, size.X), 0, 1)
        brightness = 1 - math.clamp((input.Position.Y - position.Y) / math.max(1, size.Y), 0, 1)
        refresh()
      end, function()
        return not kit.isBlocked(square)
      end)
      modal.controls.color = {
        getValue = function()
          return (current())
        end,
      }
      refresh()
    end)
  end

  -- picker
  function components.colorPicker(parent, definition)
    definition = definition or {}
    local handle = context.control(parent, definition, definition.description and context.Spec.CARD_H + 22 or context.Spec.CARD_H)
    context.title(handle, definition, 110, handle.Root.Size.Y.Offset)
    local swatch = context.button(handle.Root, "", { Name = "Color", Size = UDim2.fromOffset(86, 28), Position = UDim2.new(1, -100, 0.5, -14), ZIndex = 14 })
    local value
    function handle.setValue(nextValue)
      value = normalized(nextValue)
      local color = Color3.new(value.r, value.g, value.b)
      kit.apply(swatch, {
        BackgroundColor3 = color,
        TextColor3 = color.R * 0.299 + color.G * 0.587 + color.B * 0.114 > 0.6 and Color3.new(0, 0, 0) or T.Text,
      })
      swatch.Text = "#" .. color:ToHex():upper()
    end
    function handle.getValue()
      return table.clone(value)
    end
    handle.scope.connect(swatch.Activated, function()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return
      end
      kit.openColorModal(value, function(color)
        if context.commit(handle, definition, color) then
          handle.setValue(color)
        else
          return false
        end
      end)
    end)
    handle.setValue(context.read(definition.key, definition.value or definition.default or definition.color))
    context.bind(handle, definition.key, handle.setValue)
    return handle
  end
end

return Editors
