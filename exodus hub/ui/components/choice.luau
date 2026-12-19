-- [[ choice ]]
--!optimize 2

-- state
local Choice = {}
local Locale = import("ui/foundation/localization")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

-- install
function Choice.install(context)
  local kit, components, Theme, Spec, T, FONT, TEXT = context.kit, context.components, context.Theme, context.Spec, context.T, context.FONT, context.TEXT
  local inst, text, control, title, button = context.inst, context.text, context.control, context.title, context.button
  local commit, bind, read, finite = context.commit, context.bind, context.read, context.finite
  local choiceValue, choiceLabel, popup = context.choiceValue, context.choiceLabel, context.popup

  -- choices
  local function resolveChoices(definition)
    local choices = definition.choices or definition.options or {}
    if type(choices) == "function" then
      choices = choices(context.api) or {}
    end
    return choices
  end

  -- trigger
  function components.dropdown(parent, definition)
    definition = definition or {}
    local choices = resolveChoices(definition)
    local multi = definition.multi == true
    local handle = control(parent, definition, Spec.RATE_CARD_H)
    local hasDescription = type(definition.description) == "string" and definition.description ~= ""
    local _, description = title(handle, definition, 0, hasDescription and Spec.RATE_CARD_H or 24)
    local trigger = button(handle.Root, "", { Name = "Select", Size = UDim2.new(1, -20, 0, 28), Position = UDim2.fromOffset(10, 29) })
    if description then
      description.AutomaticSize = Enum.AutomaticSize.Y
      description.Size = UDim2.new(1, -28, 0, 0)
      local function layout()
        local y = description.Position.Y.Offset + description.AbsoluteSize.Y + 8
        trigger.Position = UDim2.fromOffset(10, y)
        handle.Root.Size = UDim2.new(handle.Root.Size.X.Scale, handle.Root.Size.X.Offset, 0, y + 28 + 8)
      end
      handle.scope.connect(description:GetPropertyChangedSignal("AbsoluteSize"), layout)
      layout()
    end
    local selectedLabel = text(trigger, "", {
      Name = "Selected",
      Position = UDim2.fromOffset(10, 0),
      Size = UDim2.new(1, -38, 1, 0),
      ZIndex = 11,
    })
    local arrow = kit.icon(trigger, "chevron", { Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(14, 14) })
    local value, openScope, menu, menuUpward
    local selecting, optionViews = false, {}
    local close

    -- closing
    local function finishClose(owner)
      if openScope ~= owner then
        return
      end
      if popup.close == close then
        popup.close = nil
        popup.root = nil
      end
      openScope, menu = nil, nil
      selecting, optionViews = false, {}
      owner.destroy()
    end
    close = function()
      if not openScope then
        return
      end
      arrow.Rotation = 0
      finishClose(openScope)
    end
    kit.feedback(handle.scope, trigger, function(active, pressed)
      trigger:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
    end, function()
      return handle.enabled and not handle.locked and not kit.isLocked(handle)
    end)

    -- value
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
      selectedLabel.Text = label
      for _, refresh in ipairs(optionViews) do
        refresh()
      end
    end
    function handle.getValue()
      return multi and table.clone(value) or value
    end

    -- open
    local function open()
      if definition.choiceSource and context.options.choices then
        choices = context.options.choices(definition.choiceSource) or {}
        handle.setValue(value)
      elseif type(definition.options) == "function" or type(definition.choices) == "function" then
        choices = resolveChoices(definition)
        handle.setValue(value)
      end
      if
        not handle.enabled
        or handle.locked
        or kit.isLocked(handle)
        or kit.isBlocked(handle)
        or #choices == 0
        or not kit.parent
        or not kit.parent.Parent
        or not kit.isVisible(handle.Root)
      then
        return
      end
      kit.dismiss()
      openScope = handle.scope.child()
      popup.close = close
      local portal = inst("ScreenGui", {
        Name = "ExodusDropdown",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = Spec.DISPLAY_ORDER,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
      }, kit.parent.Parent)
      openScope.add(context.state.mountLayer(openScope, portal, kit.parent.Parent, kit.getPopupLayer()))
      menu = inst("CanvasGroup", { BackgroundColor3 = T.DropdownFrame, GroupTransparency = 0, ZIndex = 1 }, portal)
      popup.root = menu
      kit.corner(menu)
      kit.blur(menu)
      kit.stroke(menu)
      local list = inst("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Active = true,
        CanvasSize = UDim2.new(),
        ScrollBarThickness = Spec.SCROLLBAR,
        ScrollBarImageColor3 = T.Scrollbar,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ZIndex = 2,
      }, menu)
      openScope.add(portal, function()
        portal:Destroy()
      end)

      -- search
      local searchHeight = (multi or definition.searchable == true or #choices >= 8) and 36 or 0
      local search
      if searchHeight > 0 then
        search = inst("TextBox", {
          Name = "Search",
          Text = "",
          PlaceholderText = Locale.translate("Buscar..."),
          ClearTextOnFocus = false,
          BackgroundColor3 = T.DropdownSearch,
          TextColor3 = T.InputText,
          PlaceholderColor3 = T.InputPlaceholder,
          Font = context.FONT.body,
          TextSize = TEXT.body,
          Position = UDim2.fromOffset(6, 4),
          Size = UDim2.new(1, -12, 0, 28),
          ZIndex = 4,
        }, menu)
        kit.corner(search)
        kit.stroke(search)
        kit.focusable(openScope, search)
      end
      local ensureRoom = true
      local lastGeometry, menuBaseY
      local items = {}

      -- position
      local function position()
        if not trigger.Parent or not kit.isVisible(trigger) then
          close()
          return
        end
        local camera = workspace.CurrentCamera
        local view = camera and camera.ViewportSize or Vector2.new(1920, 1080)
        local pos, size = trigger.AbsolutePosition, trigger.AbsoluteSize
        local ancestor = trigger.Parent
        local scroll
        while ancestor and ancestor ~= kit.parent do
          if
            ancestor:IsA("ScrollingFrame") and (pos.Y + size.Y <= ancestor.AbsolutePosition.Y or pos.Y >= ancestor.AbsolutePosition.Y + ancestor.AbsoluteSize.Y)
          then
            close()
            return
          end
          if not scroll and ancestor:IsA("ScrollingFrame") then
            scroll = ancestor
          end
          ancestor = ancestor.Parent
        end
        local rootPosition, rootSize = handle.Root.AbsolutePosition, handle.Root.AbsoluteSize
        local geometry = { pos.X, pos.Y, size.X, size.Y, view.X, view.Y, rootPosition.Y, rootSize.Y }
        local unchanged = lastGeometry ~= nil
        for index, coordinate in ipairs(geometry) do
          if not lastGeometry or lastGeometry[index] ~= coordinate then
            unchanged = false
            break
          end
        end
        if unchanged and not ensureRoom then
          return
        end
        lastGeometry = geometry
        local layout = Spec.DROPDOWN
        local scale = math.max(0.1, size.Y / 28)
        local row, gap, pad = layout.rowHeight * scale, layout.rowGap * scale, layout.padding * scale
        local visibleRows = math.clamp(tonumber(definition.maxVisible) or 4, 1, #choices)
        local desired = visibleRows * (row + gap) + pad * 2 + searchHeight
        local bottom = pos.Y + size.Y
        local margin, spacing = layout.margin, layout.gap * scale
        local below = math.max(0, view.Y - bottom - spacing - margin)
        local moved = false
        if ensureRoom and scroll and below < desired then
          local room = math.max(0, pos.Y - scroll.AbsolutePosition.Y - pad)
          local shift = math.min(desired - below, room)
          if shift > 0 then
            scroll.CanvasPosition = Vector2.new(scroll.CanvasPosition.X, scroll.CanvasPosition.Y + shift / scale)
            moved = true
          end
        end
        ensureRoom = false
        if moved then
          menu.Visible = false
          lastGeometry = nil
          return
        end
        local above = math.max(0, pos.Y - spacing - margin)
        local upward = below < desired and above > below
        local height = math.min(desired, upward and above or below)
        if height <= 0 then
          close()
          return
        end
        local width = math.min(size.X, math.max(1, view.X - margin * 2))
        menu.Visible = true
        menuUpward = upward
        menu.AnchorPoint = Vector2.new(0.5, upward and 1 or 0)
        menu.Size = UDim2.fromOffset(width, height)
        local menuX = math.clamp(pos.X, margin, math.max(margin, view.X - width - margin)) + width / 2
        local menuY = upward and pos.Y - spacing or bottom + spacing
        menuBaseY = menuY
        menu.Position = UDim2.fromOffset(menuX, menuY)
        list.Position, list.Size = UDim2.fromOffset(0, searchHeight), UDim2.new(1, 0, 1, -searchHeight)
        local shown = 0
        for index, item in ipairs(items) do
          local matches = not search or item.Text:lower():find(search.Text:lower(), 1, true) ~= nil
          item.Visible = matches
          if matches then
            shown += 1
          end
          item.Size = UDim2.new(1, -pad * 2 - Spec.SCROLLBAR, 0, row)
          item.Position = UDim2.fromOffset(pad, pad + (shown - 1) * (row + gap))
          item.TextSize = math.max(10, TEXT.body * scale)
        end
        list.CanvasSize = UDim2.fromOffset(0, shown * (row + gap) + pad * 2)
      end
      if search then
        openScope.connect(search:GetPropertyChangedSignal("Text"), function()
          lastGeometry = nil
          list.CanvasPosition = Vector2.zero
          position()
        end)
      end
      local activeItem, resetActive

      -- options
      for index, choice in ipairs(choices) do
        local selected = multi and table.find(value, choiceValue(choice)) ~= nil or not multi and choiceValue(choice) == value
        local item = button(list, choiceLabel(choice, not definition.choiceSource), {
          LayoutOrder = index,
          BackgroundColor3 = T.DropdownOption,
          BackgroundTransparency = 1,
          TextColor3 = T.DropdownOptionText,
          TextTransparency = selected and 0 or T.Transparency.SecondaryText,
          TextXAlignment = Enum.TextXAlignment.Left,
          ZIndex = 3,
        })
        inst("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, item)
        items[#items + 1] = item
        kit.blur(item)
        local border = kit.stroke(item)
        border.Transparency = 1
        local reset
        local refresh
        refresh, reset = kit.feedback(openScope, item, function(active, pressed)
          if active and activeItem ~= item then
            if resetActive then
              resetActive()
            end
            activeItem, resetActive = item, reset
          elseif not active and activeItem == item then
            activeItem, resetActive = nil, nil
          end
          local selectedNow = multi and table.find(value, choiceValue(choice)) ~= nil or not multi and choiceValue(choice) == value
          item:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
          kit.apply(border, { Transparency = (active or selectedNow) and 0 or 1 })
          kit.apply(item, {
            BackgroundTransparency = selectedNow and T.Transparency.DropdownSelected or 1,
            BackgroundColor3 = T.DropdownSelected,
            TextColor3 = T.DropdownOptionText,
            TextTransparency = selectedNow and 0 or T.Transparency.SecondaryText,
          })
        end, function()
          return not selecting
        end)
        optionViews[#optionViews + 1] = refresh
        refresh()
        openScope.connect(item.Activated, function()
          if selecting then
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
          close()
        end)
      end

      -- input
      position()
      if not openScope then
        return
      end
      arrow.Rotation = 180
      openScope.connect(RunService.Heartbeat, position)
      openScope.connect(UIS.InputBegan, function(input)
        if input.KeyCode == Enum.KeyCode.Escape then
          close()
          return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
          return
        end
        local function inside(root)
          local pos, size = root.AbsolutePosition, root.AbsoluteSize
          return input.Position.X >= pos.X and input.Position.X <= pos.X + size.X and input.Position.Y >= pos.Y and input.Position.Y <= pos.Y + size.Y
        end
        if not inside(menu) and not inside(trigger) then
          close()
        end
      end)
    end
    handle.scope.add(function()
      close()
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

  -- multi
  function components.multiSelect(parent, definition)
    definition = table.clone(definition or {})
    definition.multi = true
    return components.dropdown(parent, definition)
  end
  local choiceValue, choiceLabel = context.choiceValue, context.choiceLabel

  -- segmented
  function components.segmented(parent, definition)
    definition = definition or {}
    local choices = definition.options or definition.choices or {}
    if type(choices) == "function" then
      choices = choices(context.api) or {}
    end
    assert(#choices > 0, "segmented requires options")
    local handle = control(parent, definition, Spec.RATE_CARD_H)
    title(handle, definition, 0, 24)
    local track = inst("Frame", {
      Name = "Track",
      Size = UDim2.new(1, -20, 0, 30),
      Position = UDim2.fromOffset(10, 28),
      BackgroundColor3 = T.SelectionTrack,
      ZIndex = 8,
    }, handle.Root)
    kit.corner(track)
    kit.stroke(track)
    local thumb = inst("Frame", { Name = "Thumb", Size = UDim2.new(1 / #choices, -4, 1, -4), BackgroundColor3 = T.SelectionThumb, ZIndex = 9 }, track)
    kit.corner(thumb)
    local buttons, value = {}, nil
    function handle.setValue(nextValue)
      if value == nextValue then
        return
      end
      value = nextValue
      for index, choice in ipairs(choices) do
        local selected = choiceValue(choice) == value
        if selected then
          local color = type(choice) == "table" and choice.color or nil
          color = color
            or (value ~= nil and definition.colors and definition.colors[value])
            or (value ~= nil and Theme.SELECTOR_COLORS[value])
            or T.SelectionThumb
          kit.apply(thumb, { Position = UDim2.new((index - 1) / #choices, 2, 0, 2), BackgroundColor3 = color })
        end
        kit.apply(buttons[index], { TextColor3 = T.Text, TextTransparency = selected and 0 or T.Transparency.SecondaryText })
      end
    end
    function handle.getValue()
      return value
    end

    -- options
    for index, choice in ipairs(choices) do
      local item = button(track, choiceLabel(choice), {
        Size = UDim2.new(1 / #choices, 0, 1, 0),
        Position = UDim2.fromScale((index - 1) / #choices, 0),
        BackgroundTransparency = 1,
        ZIndex = 10,
      })
      buttons[index] = item
      kit.feedback(handle.scope, item, function(active, pressed)
        track:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
      end, function()
        return handle.enabled and not kit.isBlocked(handle)
      end)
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

  -- rate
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

    -- input
    local input = inst("TextBox", {
      Name = "ValueInput",
      Size = UDim2.fromOffset(58, 30),
      Position = UDim2.new(1, -68, 0, 28),
      BackgroundColor3 = T.Input,
      TextColor3 = T.InputText,
      TextSize = TEXT.control,
      Font = FONT.strong,
      ClearTextOnFocus = false,
      ZIndex = 11,
    }, handle.Root)
    kit.corner(input)
    kit.stroke(input)
    kit.focusable(handle.scope, input)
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

    -- commit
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

return Choice
