-- [[ actions ]]
--!optimize 2

-- state
local Actions = {}

-- install
function Actions.install(context)
  local kit, components, T, inst = context.kit, context.components, context.T, context.inst
  local Spec, control, title = context.Spec, context.control, context.title
  local hitbox, commit, shortcut, bind, read = context.hitbox, context.commit, context.shortcut, context.bind, context.read
  local function heightOf(definition)
    if definition.expandedDescription and definition.description then
      return Spec.CARD_H + 40
    end
    return definition.description and Spec.CARD_H + 22 or Spec.CARD_H
  end

  -- toggle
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
    local trackOutline = kit.stroke(track)
    local thumb
    if checkbox then
      thumb = inst("CanvasGroup", { Name = "Checkmark", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 9 }, track)
      kit.icon(thumb, "check", { Size = UDim2.fromOffset(18, 18), ImageColor3 = T.Checkmark })
    else
      thumb = inst("Frame", { Size = UDim2.fromOffset(20, 20), BackgroundColor3 = T.ToggleThumb, ZIndex = 9 }, track)
      kit.corner(thumb, T.Radius.Pill)
    end
    local value
    local function thumbPosition(on)
      return UDim2.new(0, on and 24 or 4, 0.5, -10)
    end

    -- value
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
        else
          thumb.Position = thumbPosition(value)
        end
        return
      end
      kit.apply(track, { BackgroundColor3 = value and tint or (checkbox and T.CheckboxOff or T.ToggleSlider) })
      if checkbox then
        kit.apply(thumb, { GroupTransparency = value and 0 or 1 })
      else
        thumb.Size = UDim2.fromOffset(20, 20)
        kit.apply(thumb, { Position = thumbPosition(value) })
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
        kit.apply(track, { BackgroundColor3 = tint })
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

    -- activate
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

  -- button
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

  -- group
  function components.group(parent, definition)
    definition = definition or {}
    local height = definition.description and Spec.CARD_H + 22 or Spec.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 0, height)
    return handle
  end
  function components.row(parent, definition)
    definition = definition or {}
    local height = definition.description and Spec.CARD_H + 22 or Spec.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 0, height)
    return handle
  end

  -- keybind
  function components.keybind(parent, definition)
    assert(kit.isDesktop(), "Keybind controls are unavailable in mobile mode; enable PC UI in settings")
    definition = definition or {}
    local height = Spec.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 64, height)
    shortcut(handle, definition.shortcutKey or definition.key, -64)
    function handle.activate()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return false
      end
      local callback = kit.resolveCallback(definition, "onClick")
      if type(callback) == "table" and type(callback.onToggle) == "function" then
        return callback.onToggle(context.api, true, kit.actionContext()) ~= false
      end
      if type(callback) == "function" then
        return callback(context.api) ~= false
      end
      return true
    end
    function handle.getValue()
      return context.keyBinding(context.read(definition.key, definition.default))
    end
    return handle
  end
end

-- module
return Actions
