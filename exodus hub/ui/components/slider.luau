-- [[ ui/components/slider: slider (alias scroll) ]]
--!optimize 2
-- Fields: title, description, key, default/value, min, max, step/increment,
-- valueName (suffix), format(value) -> string, color, gradient +
-- gradientTransparency, compact, shortcutKey. Drag, touch and gamepad
-- Left/Right (when focused) adjust; handle.setGradient(seq, transparency).

local Slider = {}
local UIS = game:GetService("UserInputService")

function Slider.install(context)
  local kit, components, Theme, C, TEXT = context.kit, context.components, context.Theme, context.C, context.TEXT
  local inst, text, control, title, button = context.inst, context.text, context.control, context.title, context.button
  local commit, bind, read, finite = context.commit, context.bind, context.read, context.finite

  function components.slider(parent, definition)
    definition = definition or {}
    local minimum, maximum = finite(definition.min) or 0, finite(definition.max) or 100
    local step = finite(definition.increment or definition.step) or 1
    assert(maximum > minimum and step > 0, "slider requires max > min and step > 0")
    local height = definition.description and 88 or (definition.compact and Theme.CARD_H or Theme.SLIDER_H)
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
      BackgroundColor3 = C.inputBg,
      ZIndex = 8,
    }, handle.Root)
    kit.corner(track, Theme.RADIUS.pill)
    kit.stroke(track)
    -- Neutral fill: mid lavender-gray glass like the on toggle --
    -- themed tint, never a feature/mode hue (owner); only an
    -- explicit definition.color paints it.
    local fill = inst("Frame", {
      Name = "Fill",
      BackgroundColor3 = definition.color or C.toggleOn,
      BackgroundTransparency = definition.color and 0 or Theme.GLASS.on,
      Size = UDim2.new(),
      ZIndex = 9,
    }, track)
    kit.corner(fill, Theme.RADIUS.pill)
    kit.stroke(fill)
    local knob = inst("Frame", {
      Name = "Thumb",
      AnchorPoint = Vector2.new(0.5, 0.5),
      Size = UDim2.fromOffset(14, 14),
      BackgroundColor3 = C.thumb,
      ZIndex = 10,
    }, track)
    kit.corner(knob, Theme.RADIUS.pill)
    kit.stroke(knob)
    local hit = button(handle.Root, "", {
      Name = "SliderHitbox",
      Size = UDim2.new(1, 0, 0, 36),
      Position = UDim2.new(0, 0, 1, -36),
      BackgroundTransparency = 1,
      ZIndex = 11,
    })
    hit.NextSelectionLeft, hit.NextSelectionRight = hit, hit
    local gradient, gradientOn = nil, false
    function handle.setGradient(sequence, transparency)
      assert(sequence == nil or typeof(sequence) == "ColorSequence", "Slider gradient must be a ColorSequence")
      assert(transparency == nil or typeof(transparency) == "NumberSequence", "Slider gradient transparency must be a NumberSequence")
      if sequence then
        if not gradient then
          gradient = inst("UIGradient", {}, track)
        end
        gradient.Color, gradient.Enabled = sequence, true
        gradient.Transparency = transparency or NumberSequence.new(0)
        track.BackgroundColor3 = Color3.new(1, 1, 1)
        track.BackgroundTransparency = 0
        if not gradientOn then
          gradientOn = true
          handle.motion.play(fill, "feedback", { BackgroundTransparency = 1 }, function()
            if gradientOn then
              fill.Visible = false
            end
          end)
        end
      else
        if gradient then
          gradient.Enabled = false
        end
        track.BackgroundColor3 = C.inputBg
        track.BackgroundTransparency = Theme.GLASS.input
        if gradientOn then
          gradientOn = false
          fill.Visible = true
          handle.motion.play(fill, "feedback", { BackgroundTransparency = definition.color and 0 or Theme.GLASS.on })
        end
      end
    end
    handle.setGradient(definition.gradient, definition.gradientTransparency)
    local value
    local function normalize(nextValue)
      return math.clamp(minimum + math.floor(((finite(nextValue) or minimum) - minimum) / step + 0.5) * step, minimum, maximum)
    end
    -- Dragging sets the value dry (direct manipulation); external writes
    -- and keyboard steps pass animated=true and glide with "feedback".
    function handle.setValue(nextValue, animated)
      value = normalize(nextValue)
      local alpha = (value - minimum) / (maximum - minimum)
      if animated then
        handle.motion.play(fill, "feedback", { Size = UDim2.fromScale(alpha, 1) })
        handle.motion.play(knob, "feedback", { Position = UDim2.new(alpha, 0, 0.5, 0) })
      else
        fill.Size = UDim2.fromScale(alpha, 1)
        knob.Position = UDim2.new(alpha, 0, 0.5, 0)
      end
      label.Text = definition.format and tostring(definition.format(value))
        or tostring(math.floor(value * 1000 + 0.5) / 1000) .. (definition.valueName and " " .. definition.valueName or "")
    end
    function handle.getValue()
      return value
    end
    local function change(nextValue, animated)
      local normalized = normalize(nextValue)
      if normalized ~= value and commit(handle, definition, normalized) then
        handle.setValue(normalized, animated)
      end
    end
    kit.feedback(handle.scope, hit, function(active, pressed)
      local size = pressed and 18 or (active and 16 or 14)
      handle.motion.play(knob, "feedback", { Size = UDim2.fromOffset(size, size) })
    end, function()
      return handle.enabled and not handle.locked and not kit.isLocked(handle)
    end)
    local cancelDrag = kit.drag(handle.scope, hit, function(input)
      if handle.enabled and not handle.locked and not kit.isLocked(handle) and track.AbsoluteSize.X > 0 then
        change(minimum + math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1) * (maximum - minimum))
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
        change(value - step, true)
      end
      if input.KeyCode == Enum.KeyCode.Right or input.KeyCode == Enum.KeyCode.DPadRight then
        change(value + step, true)
      end
    end)
    context.shortcut(handle, definition.shortcutKey, -64, true)
    handle.setValue(read(definition.key, definition.value ~= nil and definition.value or definition.default))
    bind(handle, definition.key, function(nextValue)
      handle.setValue(nextValue, true)
    end)
    return handle
  end
end

return Slider
