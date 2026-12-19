-- [[ ui/components/toggle: toggle, checkbox, button, group, row ]]
--!optimize 2
-- Fields: title, description, key, default/value, shortcutKey, color
-- (Color3), locked/lockedChildren, with = { compact parts } (see kit;
-- legacy colorEditable + colorKey is migrated to a joined color part),
-- getState
-- (function(api) | state name), action (function(api) | action name),
-- onClick(api), onChange(api, value), confirm (modal definition | true),
-- toast (notify on toggle), expandedDescription, enabled.

local Toggle = {}

function Toggle.install(context)
  local kit, components, C, inst = context.kit, context.components, context.C, context.inst
  local Theme, control, title = context.Theme, context.control, context.title
  local hitbox, commit, shortcut, bind, read = context.hitbox, context.commit, context.shortcut, context.bind, context.read

  local function heightOf(definition)
    if definition.expandedDescription and definition.description then
      return Theme.CARD_H + 40
    end
    return definition.description and Theme.CARD_H + 22 or Theme.CARD_H
  end

  function components.toggle(parent, definition)
    definition = definition or {}
    local height = heightOf(definition)
    local handle = control(parent, definition, height)
    title(handle, definition, definition.shortcutKey and 102 or 58, height)
    local checkbox = definition.kind == "checkbox"
    -- No colored function state by default (owner): the on track is
    -- the neutral light fill; only an explicit definition.color (or
    -- setColor) paints it a hue.
    local custom = definition.color ~= nil
    local tint = definition.color or C.toggleOn
    local tintAlpha = 1
    local track = inst("Frame", {
      Size = checkbox and UDim2.fromOffset(28, 28) or UDim2.fromOffset(48, 30),
      Position = checkbox and UDim2.new(1, -46, 0.5, -14) or UDim2.new(1, -62, 0.5, -15),
      BackgroundColor3 = C.toggleOff,
      ZIndex = 8,
    }, handle.Root)
    if definition.expandedDescription and definition.description then
      track.Position = UDim2.new(1, checkbox and -46 or -62, 0, 8)
    end
    kit.corner(track, checkbox and 8 or Theme.RADIUS.pill)
    kit.stroke(track)
    local thumb
    if checkbox then
      thumb = inst("CanvasGroup", { Name = "Checkmark", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 9 }, track)
      kit.icon(thumb, "check", { Size = UDim2.fromOffset(18, 18) })
      -- Dark check on the neutral light on-track; an explicit color
      -- keeps the light check.
      if not custom then
        for _, line in ipairs(thumb:GetDescendants()) do
          if line:IsA("Frame") and line.BackgroundTransparency == 0 then
            line.BackgroundColor3 = C.bg
          end
        end
      end
    else
      thumb = inst("Frame", { Size = UDim2.fromOffset(20, 20), BackgroundColor3 = C.thumb, BackgroundTransparency = Theme.GLASS.thumb, ZIndex = 9 }, track)
      kit.corner(thumb, Theme.RADIUS.pill)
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
      -- Thumb inverts on the neutral light track (dark on light);
      -- explicit colors keep the near-white thumb.
      local thumbColor = value and not custom and C.bg or C.thumb
      local thumbTransparency = value and not custom and 0 or Theme.GLASS.thumb
      if first then
        track.BackgroundColor3 = value and tint or C.toggleOff
        track.BackgroundTransparency = value and 1 - tintAlpha or Theme.GLASS.off
        if checkbox then
          thumb.GroupTransparency = value and 0 or 1
          checkScale.Scale = value and 1 or 0.9
        else
          thumb.Position = thumbPosition(value)
          thumb.BackgroundColor3, thumb.BackgroundTransparency = thumbColor, thumbTransparency
        end
        return
      end
      handle.motion.play(track, "control", {
        BackgroundColor3 = value and tint or C.toggleOff,
        BackgroundTransparency = value and 1 - tintAlpha or Theme.GLASS.off,
      })
      if checkbox then
        handle.motion.group(thumb, "control", { GroupTransparency = value and 0 or 1 })
        handle.motion.play(checkScale, "feedback", { Scale = value and 1 or 0.9 })
      else
        handle.motion.play(thumb, "control", { Position = thumbPosition(value), BackgroundColor3 = thumbColor, BackgroundTransparency = thumbTransparency })
      end
    end
    function handle.setColor(color)
      if not color then
        return
      end
      local normalized = context.colorValue(color)
      tint, tintAlpha = Color3.new(normalized.r, normalized.g, normalized.b), normalized.a
      custom = true
      if checkbox then
        for _, line in ipairs(thumb:GetDescendants()) do
          if line:IsA("Frame") and line.BackgroundTransparency == 0 then
            line.BackgroundColor3 = C.icon
          end
        end
      elseif value then
        handle.motion.play(thumb, "control", { BackgroundColor3 = C.thumb, BackgroundTransparency = Theme.GLASS.thumb })
      end
      if value then
        handle.motion.play(track, "control", { BackgroundColor3 = tint, BackgroundTransparency = 1 - tintAlpha })
      end
      if handle.ColorButton then
        handle.motion.play(handle.ColorButton, "feedback", { BackgroundColor3 = tint })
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
        if definition.toast == true then
          kit.notify({ tostring(definition.title or definition.text or "Option") .. " ", { text = handle.getValue() and "On" or "Off", bold = true } })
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
    local height = definition.description and Theme.CARD_H + 22 or Theme.CARD_H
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
      local titleLabel = handle.Root:FindFirstChild("Title")
      if titleLabel.Text ~= tostring(value) then
        titleLabel.Text = tostring(value)
        titleLabel.TextTransparency = 0.6
        handle.motion.play(titleLabel, "feedback", { TextTransparency = 0 })
      end
    end
    return handle
  end

  function components.group(parent, definition)
    definition = definition or {}
    local height = definition.description and Theme.CARD_H + 22 or Theme.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 0, height)
    return handle
  end

  -- Empty host for joined `with` parts: title/description card only.
  function components.row(parent, definition)
    definition = definition or {}
    local height = definition.description and Theme.CARD_H + 22 or Theme.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 0, height)
    return handle
  end
end

return Toggle
