-- [[ ui/components/input: textInput (alias input) and number ]]
--!optimize 2
-- Fields: title, description, key, default/value, placeholder, fullWidth,
-- numeric, min, max, displayScale, format(value), parse(text),
-- validate(value) -> ok, reason, onSubmit(text, enterPressed).
-- Focus strengthens the border (kit.focusable).

local Input = {}
local UIS = game:GetService("UserInputService")

function Input.install(context)
  local kit, components, Spec, T, FONT, TEXT = context.kit, context.components, context.Spec, context.T, context.FONT, context.TEXT
  local inst, control, title = context.inst, context.control, context.title
  local commit, bind, read, finite = context.commit, context.bind, context.read, context.finite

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
    kit.focusable(handle.scope, input, handle.motion)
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
        -- Invalid input shakes in place, Fluent-style.
        local home = input.Position
        local shake = handle.motion
        shake.play(input, "press", { Position = home + UDim2.fromOffset(-4, 0) }, function()
          shake.play(input, "press", { Position = home + UDim2.fromOffset(4, 0) }, function()
            shake.play(input, "feedback", { Position = home })
          end)
        end)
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

  function components.number(parent, definition)
    local copy = table.clone(definition)
    copy.numeric = true
    copy.format = function(value)
      return tostring((finite(value) or 0) * (definition.displayScale or 1))
    end
    return components.textInput(parent, copy)
  end
end

return Input
