-- [[ ui/components/color: colorPicker (alias color) + color modal ]]
--!optimize 2
-- Fields: title, description, key, default/value/color ({255,0,0} |
-- {r,g,b,a} 0..1 | Color3). Value stored as { r, g, b, a } in 0..1.
-- The modal has an HSV square, hue/opacity sliders, hex input and
-- before/after previews; it opens through kit.openColorModal.

local Color = {}

function Color.install(context)
  local kit, components, C, inst = context.kit, context.components, context.C, context.inst
  local normalized = context.colorValue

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
      local square = inst("Frame", {
        Name = "SaturationValue",
        Size = UDim2.new(1, -8, 0, 108),
        BackgroundColor3 = Color3.fromHSV(hue, 1, 1),
        Active = true,
        LayoutOrder = 1,
        ZIndex = 6,
      }, parent)
      kit.corner(square)
      kit.stroke(square)
      local camera = workspace.CurrentCamera
      local function fitSquare()
        local height = camera and camera.ViewportSize.Y or 720
        local fixedHeight = 130 + 32 + context.Theme.CARD_H * 2 + 52 + context.Theme.CARD_GAP * 3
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
        BackgroundColor3 = C.text,
        ZIndex = 9,
      }, square)
      kit.corner(cursor, 6)
      kit.stroke(cursor)
      local spectrum = {}
      for index = 0, 6 do
        spectrum[#spectrum + 1] = ColorSequenceKeypoint.new(index / 6, Color3.fromHSV(index / 6, 1, 1))
      end
      local refresh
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
        PlaceholderColor3 = C.placeholder,
        Font = context.FONT.strong,
        TextSize = context.TEXT.control,
        TextColor3 = C.text,
        BackgroundColor3 = C.inputBg,
        ZIndex = 7,
      }, row)
      kit.corner(hex)
      kit.stroke(hex)
      kit.focusable(owner, hex, kit.motion)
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
      -- Dragging the square refreshes dry (direct manipulation); a hex
      -- commit passes animated=true and everything glides to the new color.
      refresh = function(animated)
        local _, color = current()
        local cursorTarget = UDim2.new(saturation, (0.5 - saturation) * 12, 1 - brightness, (brightness - 0.5) * 12)
        if animated then
          kit.motion.play(square, "feedback", { BackgroundColor3 = Color3.fromHSV(hue, 1, 1) })
          kit.motion.play(cursor, "feedback", { Position = cursorTarget })
          kit.motion.play(preview, "feedback", { BackgroundColor3 = color, BackgroundTransparency = 1 - alpha })
        else
          square.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
          cursor.Position = cursorTarget
          preview.BackgroundColor3, preview.BackgroundTransparency = color, 1 - alpha
        end
        if game:GetService("UserInputService"):GetFocusedTextBox() ~= hex then
          hex.Text = "#" .. color:ToHex():upper()
        end
        opacitySlider.setGradient(ColorSequence.new(color), NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }))
        hueSlider.setValue(hue * 360, animated)
        opacitySlider.setValue(alpha * 100, animated)
      end
      owner.connect(hex.FocusLost, function()
        local value = hex.Text:gsub("#", "")
        if value:match("^%x%x%x%x%x%x$") then
          hue, saturation, brightness = Color3.fromHex(value):ToHSV()
        end
        hex.Text = "#" .. Color3.fromHSV(hue, saturation, brightness):ToHex():upper()
        refresh(true)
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

  function components.colorPicker(parent, definition)
    definition = definition or {}
    local handle = context.control(parent, definition, definition.description and context.Theme.CARD_H + 22 or context.Theme.CARD_H)
    context.title(handle, definition, 110, handle.Root.Size.Y.Offset)
    local swatch = context.button(handle.Root, "", { Name = "Color", Size = UDim2.fromOffset(86, 32), Position = UDim2.new(1, -100, 0.5, -16), ZIndex = 14 })
    local value
    function handle.setValue(nextValue)
      local first = value == nil
      value = normalized(nextValue)
      local color = Color3.new(value.r, value.g, value.b)
      local textColor = color.R * 0.299 + color.G * 0.587 + color.B * 0.114 > 0.6 and C.bg or C.text
      swatch.Text = "#" .. color:ToHex():upper()
      if first then
        swatch.BackgroundColor3, swatch.TextColor3 = color, textColor
      else
        handle.motion.play(swatch, "feedback", { BackgroundColor3 = color, TextColor3 = textColor })
      end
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

return Color
