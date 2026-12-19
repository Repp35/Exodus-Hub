-- [[ ui/components/selection: segmented (aliases tabs, selection), rate_selector ]]
--!optimize 2
-- segmented fields: title, key, default/value, options/choices
-- (choice = value | {value, label, color}), colors = { [value] = Color3 }.
-- rate_selector fields: title, key (mode), value, options =
-- { {value, label, valueKey} | {value, label, readOnly = true} }, min, max.
-- The numeric box edits the selected mode's valueKey.

local Selection = {}
local UIS = game:GetService("UserInputService")

function Selection.install(context)
  local kit, components, Theme, C, FONT, TEXT = context.kit, context.components, context.Theme, context.C, context.FONT, context.TEXT
  local inst, control, title, button = context.inst, context.control, context.title, context.button
  local commit, bind, read, finite = context.commit, context.bind, context.read, context.finite
  local choiceValue, choiceLabel = context.choiceValue, context.choiceLabel

  function components.segmented(parent, definition)
    definition = definition or {}
    local choices = definition.options or definition.choices or {}
    if type(choices) == "function" then
      choices = choices(context.api) or {}
    end
    assert(#choices > 0, "segmented requires options")
    local handle = control(parent, definition, Theme.RATE_CARD_H)
    title(handle, definition, 0, 24)
    local track = inst("Frame", {
      Name = "Track",
      Size = UDim2.new(1, -20, 0, 30),
      Position = UDim2.fromOffset(10, 28),
      BackgroundColor3 = C.inputBg,
      ZIndex = 8,
    }, handle.Root)
    kit.corner(track)
    kit.stroke(track)
    local thumb = inst("Frame", { Name = "Thumb", Size = UDim2.new(1 / #choices, -4, 1, -4), BackgroundColor3 = C.toggleOn, ZIndex = 9 }, track)
    kit.corner(thumb)
    local buttons, value = {}, nil
    function handle.setValue(nextValue)
      if value == nextValue then
        return
      end
      value = nextValue
      -- Selected reads by position + neutral contrast, never a mode
      -- hue by default (owner); only an explicit choice/definition
      -- color paints the thumb, keeping light text on it.
      local explicit = nil
      for _, choice in ipairs(choices) do
        if choiceValue(choice) == value then
          explicit = type(choice) == "table" and choice.color or nil
        end
      end
      explicit = explicit or (definition.colors and definition.colors[value])
      for index, choice in ipairs(choices) do
        local selected = choiceValue(choice) == value
        if selected then
          local color = explicit or C.toggleOn
          handle.motion.play(thumb, "control", {
            Position = UDim2.new((index - 1) / #choices, 2, 0, 2),
            BackgroundColor3 = color,
            BackgroundTransparency = explicit and (Theme.glassTransparency(color) or Theme.GLASS.action) or 0,
          })
        end
        handle.motion.play(buttons[index], "control", {
          TextColor3 = selected and not explicit and C.bg or C.text,
          TextTransparency = selected and 0 or Theme.SUBTEXT_TRANSPARENCY,
        })
      end
    end
    function handle.getValue()
      return value
    end
    for index, choice in ipairs(choices) do
      local item = button(track, choiceLabel(choice), {
        Size = UDim2.new(1 / #choices, 0, 1, 0),
        Position = UDim2.fromScale((index - 1) / #choices, 0),
        BackgroundTransparency = 1,
        ZIndex = 10,
      })
      buttons[index] = item
      handle.scope.connect(item.Activated, function()
        local nextValue = choiceValue(choice)
        if nextValue ~= value and handle.enabled and not kit.isBlocked(handle) and commit(handle, definition, nextValue) then
          handle.setValue(nextValue)
        end
      end)
    end
    handle.setValue(read(definition.key, definition.value ~= nil and definition.value or definition.default or choiceValue(choices[1])))
    bind(handle, definition.key, handle.setValue)
    return handle
  end

  function components.rate_selector(parent, definition)
    local choices = assert(definition.options, "Selector options required")
    local modeKey = assert(definition.key, "Selector mode key required")
    for _, choice in ipairs(choices) do
      assert(type(choice) == "table" and (type(choice.valueKey) == "string" or choice.readOnly == true), "Each mode needs a value key or readOnly")
    end
    local handle = components.segmented(parent, {
      title = definition.title,
      key = modeKey,
      options = choices,
      value = definition.value,
      default = definition.default,
      locked = definition.locked,
      lockedChildren = definition.lockedChildren,
      enabled = definition.enabled,
      with = definition.with,
    })
    local updateMode = handle.setValue
    handle.Root:FindFirstChild("Track").Size = UDim2.new(1, -88, 0, 30)
    local input = inst("TextBox", {
      Name = "ValueInput",
      Size = UDim2.fromOffset(58, 30),
      Position = UDim2.new(1, -68, 0, 28),
      BackgroundColor3 = C.inputBg,
      TextColor3 = C.text,
      TextSize = TEXT.control,
      Font = FONT.strong,
      ClearTextOnFocus = false,
      ZIndex = 11,
    }, handle.Root)
    kit.corner(input)
    kit.stroke(input)
    kit.focusable(handle.scope, input, handle.motion)
    local function selected()
      local mode = read(modeKey, definition.value or definition.default or choices[1].value)
      for _, choice in ipairs(choices) do
        if choice.value == mode then
          return choice
        end
      end
    end
    local function paint()
      local choice = selected()
      if not choice then
        return
      end
      updateMode(choice.value)
      input.TextEditable = choice.readOnly ~= true and handle.enabled and not handle.locked and not kit.isLocked(handle)
      handle.motion.play(input, "feedback", {
        BackgroundColor3 = choice.readOnly and C.btnDark or C.inputBg,
        BackgroundTransparency = choice.readOnly and Theme.GLASS.raised or Theme.GLASS.input,
        TextColor3 = C.text,
        TextTransparency = choice.readOnly and Theme.SUBTEXT_TRANSPARENCY or 0,
      })
      if UIS:GetFocusedTextBox() ~= input then
        input.Text = choice.readOnly and tostring(choice.label or choice.value) or tostring(read(choice.valueKey, 0))
      end
    end
    bind(handle, modeKey, paint)
    local seen = {}
    for _, choice in ipairs(choices) do
      if choice.valueKey and not seen[choice.valueKey] then
        bind(handle, choice.valueKey, paint)
        seen[choice.valueKey] = true
      end
    end
    handle.scope.connect(input.FocusLost, function()
      local choice, value = selected(), finite(input.Text)
      if
        choice
        and not choice.readOnly
        and handle.enabled
        and not handle.locked
        and not kit.isLocked(handle)
        and value
        and value >= (definition.min or 0)
        and (not definition.max or value <= definition.max)
      then
        context.write(choice.valueKey, value)
      end
      paint()
    end)
    paint()
    return handle
  end
end

return Selection
