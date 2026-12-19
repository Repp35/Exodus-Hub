-- [[ ui/components/toggle: toggle, checkbox, button, group, row ]]
--!optimize 2
-- Fields: title, description, key, default/value, shortcutKey, color
-- (Color3), locked/lockedChildren, with = { compact parts } (see kit;
-- legacy colorEditable + colorKey is migrated to a joined color part),
-- getState
-- (function(api) | state name), action (function(api) | action name),
-- onClick(api), onChange(api, value), confirm (modal definition | true),
-- toast (notify on toggle, on unless toast = false), expandedDescription,
-- enabled.

local Toggle = {}

function Toggle.install(context)
  local kit, components, T, inst = context.kit, context.components, context.T, context.inst
  local Spec, control, title = context.Spec, context.control, context.title
  local hitbox, commit, shortcut, bind, read = context.hitbox, context.commit, context.shortcut, context.bind, context.read

  local function heightOf(definition)
    if definition.expandedDescription and definition.description then
      return Spec.CARD_H + 40
    end
    return definition.description and Spec.CARD_H + 22 or Spec.CARD_H
  end

  function components.toggle(parent, definition)
    definition = definition or {}
    local height = heightOf(definition)
    local handle = control(parent, definition, height)
    title(handle, definition, definition.shortcutKey and 102 or 58, height)
    local checkbox = definition.kind == "checkbox"
    local tint = definition.color or (checkbox and T.CheckboxOn or T.ToggleToggled)
    local tintAlpha = 1
    local track = inst("Frame", {
      Size = checkbox and UDim2.fromOffset(28, 28) or UDim2.fromOffset(48, 30),
      Position = checkbox and UDim2.new(1, -46, 0.5, -14) or UDim2.new(1, -62, 0.5, -15),
      BackgroundColor3 = checkbox and T.CheckboxOff or T.ToggleSlider,
      ZIndex = 8,
    }, handle.Root)
    if definition.expandedDescription and definition.description then
      track.Position = UDim2.new(1, checkbox and -46 or -62, 0, 8)
    end
    kit.corner(track, checkbox and T.Radius.Checkbox or T.Radius.Pill)
    local trackOutline = kit.stroke(track, checkbox and (definition.color or T.CheckboxBorder) or nil)
    local thumb
    if checkbox then
      thumb = inst("CanvasGroup", { Name = "Checkmark", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 9 }, track)
      kit.icon(thumb, "check", { Size = UDim2.fromOffset(18, 18) }).ImageColor3 = T.Checkmark
    else
      thumb = inst("Frame", { Size = UDim2.fromOffset(20, 20), BackgroundColor3 = T.ToggleThumb, ZIndex = 9 }, track)
      kit.corner(thumb, T.Radius.Pill)
    end
    local checkScale = checkbox and inst("UIScale", { Scale = 0.8 }, track) or nil
    local value
    -- Thumb travel from the track's current size, so a child-scaled row
    -- (ui/pages shrinks track and thumb together) keeps equal margins
    -- instead of the thumb hugging the right edge at a fixed offset.
    local function thumbPosition(on)
      local margin = 4 * (track.Size.Y.Offset / 30)
      local x = on and (track.Size.X.Offset - thumb.Size.X.Offset - margin) or margin
      return UDim2.new(0, x, 0.5, -thumb.Size.Y.Offset / 2)
    end
    function handle.setValue(nextValue)
      nextValue = nextValue == true
      if value == nextValue then
        return
      end
      local first = value == nil
      value = nextValue
      if first then
        track.BackgroundColor3 = value and tint or (checkbox and T.CheckboxOff or T.ToggleSlider)
        if checkbox then
          thumb.GroupTransparency = value and 0 or 1
          checkScale.Scale = value and 1 or 0.9
        else
          thumb.Position = thumbPosition(value)
        end
        return
      end
      handle.motion.play(track, "control", { BackgroundColor3 = value and tint or (checkbox and T.CheckboxOff or T.ToggleSlider) })
      if checkbox then
        handle.motion.group(thumb, "control", { GroupTransparency = value and 0 or 1 })
        handle.motion.play(checkScale, value and "pop" or "feedback", { Scale = value and 1 or 0.9 })
      else
        -- Thumb stretches toward its destination, then settles round.
        handle.motion.play(thumb, "control", { Position = thumbPosition(value), Size = UDim2.fromOffset(26, 20) }, function()
          handle.motion.play(thumb, "pop", { Size = UDim2.fromOffset(20, 20), Position = thumbPosition(value) })
        end)
      end
    end
    function handle.setColor(color)
      if not color then
        return
      end
      local normalized = context.colorValue(color)
      tint, tintAlpha = Color3.new(normalized.r, normalized.g, normalized.b), normalized.a
      if checkbox then
        trackOutline.Color = tint
      end
      if value then
        handle.motion.play(track, "control", { BackgroundColor3 = tint })
      end
      if handle.ColorButton then
        handle.ColorButton.BackgroundColor3 = tint
      end
    end
    function handle.getColor()
      return { r = tint.R, g = tint.G, b = tint.B, a = tintAlpha }
    end
    function handle.getValue()
      return value
    end
    function handle.activate()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return false
      end
      local current = kit.hasState(definition) and kit.getStateOf(definition) == true or value
      local requested = not current
      if commit(handle, definition, requested) then
        handle.setValue(kit.hasState(definition) and kit.getStateOf(definition) == true or requested)
        if definition.toast ~= false then
          kit.notify(tostring(definition.title or definition.text or "Option") .. (handle.getValue() and " On" or " Off"))
        end
        return true
      end
      return false
    end
    hitbox(handle, handle.activate)
    shortcut(handle, definition.shortcutKey, nil, definition.expandedDescription and definition.description ~= nil)
    if kit.hasState(definition) then
      handle.setValue(kit.getStateOf(definition) == true)
    else
      handle.setValue(read(definition.key, definition.value ~= nil and definition.value or definition.default))
    end
    bind(handle, definition.key, handle.setValue)
    return handle
  end
  components.checkbox = components.toggle

  function components.button(parent, definition)
    definition = definition or {}
    local height = definition.description and Spec.CARD_H + 22 or Spec.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, definition.shortcutKey and 64 or 0, height)
    function handle.activate()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return false
      end
      local callback = kit.resolveCallback(definition, "onClick")
      if definition.confirm then
        local modal = type(definition.confirm) == "table" and table.clone(definition.confirm) or {}
        modal.title = modal.title or definition.title
        modal.onConfirm = function()
          return not callback or callback(context.api) ~= false
        end
        kit.openModal(modal)
        return true
      end
      if callback then
        return callback(context.api) ~= false
      end
      return true
    end
    hitbox(handle, handle.activate)
    shortcut(handle, definition.shortcutKey, -64)
    function handle.setText(value)
      handle.Root:FindFirstChild("Title").Text = tostring(value)
    end
    return handle
  end

  function components.group(parent, definition)
    definition = definition or {}
    local height = definition.description and Spec.CARD_H + 22 or Spec.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 0, height)
    return handle
  end

  -- Empty host for joined `with` parts: title/description card only.
  function components.row(parent, definition)
    definition = definition or {}
    local height = definition.description and Spec.CARD_H + 22 or Spec.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 0, height)
    return handle
  end
end

return Toggle
