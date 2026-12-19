-- [[ ui/components/dropdown: inline expanding dropdown with search ]]
--!optimize 2
-- Fields: title, description, key, default/value, options/choices
-- (array | function(api) -> array; choice = value | {value, label, color}),
-- choiceSource (api.choices(source) refreshes on open), placeholder,
-- multi, searchable (auto when multi or >= 8 choices), maxVisible.
-- The list opens INLINE under the trigger, expanding the card and
-- pushing the content below it (owner: never an overlay portal);
-- the chevron flips to ^ while open. Search filtering reflows rows
-- and the card height follows. Solid surfaces, one outline system.

local Dropdown = {}
local UIS = game:GetService("UserInputService")

function Dropdown.install(context)
  local kit, components, Theme, C, TEXT = context.kit, context.components, context.Theme, context.C, context.TEXT
  local inst, text, control, title, button = context.inst, context.text, context.control, context.title, context.button
  local commit, bind, read = context.commit, context.bind, context.read
  local choiceValue, choiceLabel, popup = context.choiceValue, context.choiceLabel, context.popup
  local Locale = import("ui/localization")

  local function resolveChoices(definition)
    local choices = definition.options or definition.choices or {}
    if type(choices) == "function" then
      choices = choices(context.api) or {}
    end
    return choices
  end

  function components.dropdown(parent, definition)
    definition = definition or {}
    local choices = resolveChoices(definition)
    local multi = definition.multi == true
    local triggerH = 32
    local baseHeight = 28 + triggerH + 8
    local handle = control(parent, definition, baseHeight)
    local hasDescription = type(definition.description) == "string" and definition.description ~= ""
    local _, description = title(handle, definition, 0, hasDescription and baseHeight or 24)
    local trigger = button(handle.Root, "", { Name = "Select", Size = UDim2.new(1, -20, 0, triggerH), Position = UDim2.fromOffset(10, 28) })
    local expandedExtra = 0
    local function applyRootHeight(animated)
      local target = UDim2.new(handle.Root.Size.X.Scale, handle.Root.Size.X.Offset, 0, baseHeight + expandedExtra)
      if animated then
        handle.motion.play(handle.Root, "control", { Size = target })
      else
        handle.Root.Size = target
      end
    end
    if description then
      description.AutomaticSize = Enum.AutomaticSize.Y
      description.Size = UDim2.new(1, -28, 0, 0)
      local function layout()
        local y = description.Position.Y.Offset + description.AbsoluteSize.Y + 8
        trigger.Position = UDim2.fromOffset(10, y)
        baseHeight = y + triggerH + 8
        applyRootHeight(false)
      end
      handle.scope.connect(description:GetPropertyChangedSignal("AbsoluteSize"), layout)
      layout()
    end
    local selectedLabel = text(trigger, "", { Name = "Selected", Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -38, 1, 0), ZIndex = 11 })
    local arrow = kit.icon(trigger, "chevron", { Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(14, 14) })
    local value, openScope, menu, selecting, closing, optionViews = nil, nil, nil, false, false, {}
    local close
    local function finishClose(owner)
      if openScope ~= owner then
        return
      end
      if popup.close == close then
        popup.close, popup.root = nil, nil
      end
      openScope, menu, selecting, closing, optionViews = nil, nil, false, false, {}
      expandedExtra = 0
      owner.destroy()
    end
    close = function(animated)
      if not openScope then
        return
      end
      handle.motion.play(arrow, "feedback", { Rotation = 0 })
      local owner = openScope
      if animated ~= false then
        if closing then
          return
        end
        closing = true
        local done = false
        local function complete()
          if not done then
            done = true
            finishClose(owner)
          end
        end
        -- Collapse mirrors expand: list shrinks into the trigger,
        -- card height follows, content below slides back up.
        expandedExtra = 0
        applyRootHeight(true)
        handle.motion.group(menu, "control", { Size = UDim2.new(1, -20, 0, 0), GroupTransparency = 1 }, complete)
        owner.delay(0.5, complete)
      else
        expandedExtra = 0
        applyRootHeight(false)
        finishClose(owner)
      end
    end
    kit.feedback(handle.scope, trigger, function(active, pressed)
      kit.hover(trigger, active and (pressed and 2 or 1) or 0)
      handle.motion.play(trigger, "feedback", { BackgroundColor3 = active and C.cardHover or C.inputBg })
    end, function()
      return handle.enabled and not handle.locked and not kit.isLocked(handle)
    end)
    function handle.setValue(nextValue)
      value = multi and table.clone(type(nextValue) == "table" and nextValue or {}) or nextValue
      local label = tostring(value == nil and (definition.placeholder or "Selecionar") or value)
      for _, choice in ipairs(choices) do
        if choiceValue(choice) == value then
          label = choiceLabel(choice, not definition.choiceSource)
          break
        end
      end
      if multi then
        local labels = {}
        for _, choice in ipairs(choices) do
          if table.find(value, choiceValue(choice)) then
            labels[#labels + 1] = choiceLabel(choice, not definition.choiceSource)
          end
        end
        label = #labels > 0 and table.concat(labels, ", ") or definition.placeholder or "Selecionar"
      end
      if selectedLabel.Text ~= label then
        local first = selectedLabel.Text == ""
        selectedLabel.Text = label
        if not first then
          selectedLabel.TextTransparency = 0.6
          handle.motion.play(selectedLabel, "feedback", { TextTransparency = 0 })
        end
      end
      for _, refresh in ipairs(optionViews) do
        refresh()
      end
    end
    function handle.getValue()
      return multi and table.clone(value) or value
    end
    local function open()
      if definition.choiceSource and context.options.choices then
        choices = context.options.choices(definition.choiceSource) or {}
        handle.setValue(value)
      elseif type(definition.options) == "function" or type(definition.choices) == "function" then
        choices = resolveChoices(definition)
        handle.setValue(value)
      end
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) or #choices == 0 then
        return
      end
      kit.dismiss()
      openScope = handle.scope.child()
      popup.close = close
      local layout = Theme.DROPDOWN
      local rowH, pad = layout.rowHeight, layout.padding
      local searchH = (multi or definition.searchable == true or #choices >= 8) and 40 or 0
      local maxRows = math.clamp(tonumber(definition.maxVisible) or 4, 1, #choices)
      local menuY = trigger.Position.Y.Offset + triggerH + layout.gap
      menu = inst("CanvasGroup", {
        Name = "DropdownList",
        Position = UDim2.fromOffset(10, menuY),
        Size = UDim2.new(1, -20, 0, 0),
        BackgroundColor3 = C.card,
        GroupTransparency = 1,
        ClipsDescendants = true,
        ZIndex = 12,
      }, handle.Root)
      popup.root = menu
      kit.corner(menu)
      kit.stroke(menu)
      local search
      if searchH > 0 then
        search = inst("TextBox", {
          Name = "Search",
          Text = "",
          PlaceholderText = Locale.translate("Buscar..."),
          ClearTextOnFocus = false,
          BackgroundColor3 = C.inputBg,
          TextColor3 = C.text,
          PlaceholderColor3 = C.placeholder,
          Font = context.FONT.body,
          TextSize = TEXT.body,
          Position = UDim2.fromOffset(pad, pad),
          Size = UDim2.new(1, -pad * 2, 0, 32),
          ZIndex = 14,
        }, menu)
        kit.corner(search)
        kit.stroke(search)
        kit.focusable(openScope, search, handle.motion)
      end
      local list = inst("ScrollingFrame", {
        Name = "Options",
        Position = UDim2.fromOffset(0, searchH),
        Size = UDim2.new(1, 0, 1, -searchH),
        BackgroundTransparency = 1,
        Active = true,
        CanvasSize = UDim2.new(),
        ScrollBarThickness = Theme.SCROLLBAR,
        ScrollBarImageColor3 = C.placeholder,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ZIndex = 13,
      }, menu)
      local items = {}
      local function menuHeight(shown)
        return pad * 2 + searchH + math.min(math.max(shown, 1), maxRows) * rowH
      end
      local function reflow(animated)
        if closing or not openScope then
          return
        end
        local query = search and search.Text:lower() or ""
        local shown = 0
        for _, item in ipairs(items) do
          local matches = query == "" or item.Text:lower():find(query, 1, true) ~= nil
          item.Visible = matches
          if matches then
            shown += 1
            item.Position = UDim2.fromOffset(pad, pad + (shown - 1) * rowH)
          end
        end
        list.CanvasSize = UDim2.fromOffset(0, shown * rowH + pad * 2)
        local height = menuHeight(shown)
        expandedExtra = layout.gap + height
        if animated then
          handle.motion.play(menu, "control", { Size = UDim2.new(1, -20, 0, height) })
          applyRootHeight(true)
        else
          menu.Size = UDim2.new(1, -20, 0, height)
          applyRootHeight(false)
        end
      end
      if search then
        openScope.connect(search:GetPropertyChangedSignal("Text"), function()
          list.CanvasPosition = Vector2.zero
          reflow(true)
        end)
      end
      for index, choice in ipairs(choices) do
        local item = button(list, choiceLabel(choice, not definition.choiceSource), {
          LayoutOrder = index,
          Size = UDim2.new(1, -pad * 2 - Theme.SCROLLBAR, 0, rowH),
          BackgroundColor3 = C.surface,
          TextColor3 = C.text,
          TextXAlignment = Enum.TextXAlignment.Left,
          ZIndex = 13,
        })
        inst("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, item)
        -- Connected list: divider between rows instead of boxed rows;
        -- the container carries the standardized outline.
        if index < #choices then
          inst("Frame", {
            Name = "Divider",
            Position = UDim2.new(0, 10, 1, -1),
            Size = UDim2.new(1, -20, 0, 1),
            BackgroundColor3 = C.border,
            BackgroundTransparency = 0.45,
            Active = false,
            ZIndex = 14,
          }, item)
        end
        items[#items + 1] = item
        local function selectedNow()
          return multi and table.find(value, choiceValue(choice)) ~= nil or not multi and choiceValue(choice) == value
        end
        local function paint(active)
          local selected = selectedNow()
          handle.motion.play(item, "feedback", {
            BackgroundColor3 = selected and C.toggleOn or active and C.cardHover or C.surface,
            TextColor3 = C.text,
            TextTransparency = (selected or active) and 0 or Theme.SUBTEXT_TRANSPARENCY,
          })
        end
        local refresh = kit.feedback(openScope, item, function(active, pressed)
          kit.hover(item, active and (pressed and 2 or 1) or 0)
          paint(active)
        end, function()
          return not selecting and not closing
        end)
        optionViews[#optionViews + 1] = function()
          paint(false)
          refresh()
        end
        paint(false)
        openScope.connect(item.Activated, function()
          if selecting or closing then
            return
          end
          local requested = choiceValue(choice)
          if multi then
            requested = table.clone(value)
            local found = table.find(requested, choiceValue(choice))
            if found then
              table.remove(requested, found)
            else
              requested[#requested + 1] = choiceValue(choice)
            end
          end
          if not commit(handle, definition, requested) then
            return
          end
          handle.setValue(requested)
          if multi then
            return
          end
          selecting = true
          local owner = openScope
          owner.delay(Theme.DROPDOWN.selectionDelay, function()
            if owner.alive and openScope == owner then
              close(true)
            end
          end)
        end)
      end
      -- Expand in flow: card grows, list unfolds under the trigger.
      reflow(false)
      menu.Size = UDim2.new(1, -20, 0, 0)
      expandedExtra = 0
      applyRootHeight(false)
      expandedExtra = layout.gap + menuHeight(#choices)
      applyRootHeight(true)
      handle.motion.group(menu, "control", { Size = UDim2.new(1, -20, 0, menuHeight(#choices)), GroupTransparency = 0 })
      handle.motion.play(arrow, "feedback", { Rotation = 180 })
      openScope.connect(UIS.InputBegan, function(input)
        if input.KeyCode == Enum.KeyCode.Escape then
          close()
          return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
          return
        end
        local pos, size = handle.Root.AbsolutePosition, handle.Root.AbsoluteSize
        local inside = input.Position.X >= pos.X and input.Position.X <= pos.X + size.X and input.Position.Y >= pos.Y and input.Position.Y <= pos.Y + size.Y
        if not inside then
          close()
        end
      end)
    end
    handle.scope.add(function()
      close(false)
    end)
    handle.scope.connect(trigger.Activated, function()
      if openScope then
        close()
      else
        open()
      end
    end)
    handle.setValue(read(definition.key, definition.value ~= nil and definition.value or definition.default))
    bind(handle, definition.key, handle.setValue)
    return handle
  end

  function components.multiSelect(parent, definition)
    definition = table.clone(definition or {})
    definition.multi = true
    return components.dropdown(parent, definition)
  end
end

return Dropdown
