-- [[ ui/components/dropdown: overlay portal dropdown with search ]]
--!optimize 2
-- Fields: title, description, key, default/value, options/choices
-- (array | function(api) -> array; choice = value | {value, label, color}),
-- choiceSource (api.choices(source) refreshes on open), placeholder,
-- multi, searchable (auto when multi or >= 8 choices), maxVisible.
-- The list opens in a portal overlay below the trigger (above when
-- there is no room), clamped to the viewport and following the trigger.

local Dropdown = {}
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

function Dropdown.install(context)
  local kit, components, Spec, T, TEXT = context.kit, context.components, context.Spec, context.T, context.TEXT
  local inst, text, control, title, button = context.inst, context.text, context.control, context.title, context.button
  local commit, bind, read = context.commit, context.bind, context.read
  local choiceValue, choiceLabel, popup = context.choiceValue, context.choiceLabel, context.popup
  local Locale = import("ui/localization")

  local function resolveChoices(definition)
    local choices = definition.choices or definition.options or {}
    if type(choices) == "function" then
      choices = choices(context.api) or {}
    end
    return choices
  end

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
    local value, openScope, menu, menuMotion, menuScale, menuUpward, menuEnter, menuOpenedAt
    local selecting, closing, optionViews = false, false, {}
    local close
    local function finishClose(owner)
      if openScope ~= owner then
        return
      end
      if popup.close == close then
        popup.close = nil
        popup.root = nil
      end
      openScope, menu, menuMotion, menuScale, menuEnter = nil, nil, nil, nil, nil
      selecting, closing, optionViews = false, false, {}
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
        menuMotion.play(menuScale, "exit", { Scale = 0.96 })
        menuMotion.play(menu, "exit", { Position = menu.Position + UDim2.fromOffset(0, menuUpward and 8 or -8) })
        menuMotion.group(menu, "exit", { GroupTransparency = 1 }, function()
          finishClose(owner)
        end)
        owner.delay(0.5, function()
          if openScope == owner and closing then
            finishClose(owner)
          end
        end)
      else
        if popup.close == close then
          popup.close = nil
          popup.root = nil
        end
        finishClose(owner)
      end
    end
    kit.feedback(handle.scope, trigger, function(active, pressed)
      trigger:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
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
      if selectedLabel.Text ~= label and selectedLabel.Text ~= "" then
        selectedLabel.TextTransparency = 1
        selectedLabel.Text = label
        handle.motion.play(selectedLabel, "feedback", { TextTransparency = 0 })
      else
        selectedLabel.Text = label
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
      menu = inst("CanvasGroup", { BackgroundColor3 = T.DropdownFrame, GroupTransparency = 1, ZIndex = 1 }, portal)
      popup.root = menu
      kit.corner(menu)
      kit.blur(menu)
      kit.stroke(menu)
      menuScale = inst("UIScale", { Scale = 0.96 }, menu)
      menuEnter = inst("NumberValue", { Name = "MenuEnter", Value = -8 }, menu)
      menuOpenedAt = os.clock()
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
      menuMotion = kit.createMotion(openScope)
      openScope.add(portal, function()
        portal:Destroy()
      end)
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
        kit.focusable(openScope, search, kit.motion)
      end
      local ensureRoom = true
      local lastGeometry
      local items = {}
      local function position()
        if closing then
          return
        end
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
        if unchanged and not ensureRoom and (not menuOpenedAt or os.clock() - menuOpenedAt > 0.5) and (not menuEnter or math.abs(menuEnter.Value) < 0.01) then
          return
        end
        lastGeometry = geometry
        local layout = Spec.DROPDOWN
        local scale = math.max(0.1, size.Y / 28)
        local row, gap, pad = layout.rowHeight * scale, layout.rowGap * scale, layout.padding * scale
        local visibleRows = math.clamp(tonumber(definition.maxVisible) or 4, 1, #choices)
        local desired = visibleRows * (row + gap) + pad * 2 + searchHeight
        local bottom = math.max(pos.Y + size.Y, handle.Root.AbsolutePosition.Y + handle.Root.AbsoluteSize.Y)
        local margin, spacing = layout.margin, layout.gap * scale
        local below = math.max(0, view.Y - bottom - spacing - margin)
        local moved = false
        if ensureRoom and scroll and below < desired then
          local room = math.max(0, handle.Root.AbsolutePosition.Y - scroll.AbsolutePosition.Y - pad)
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
        -- Origin logic: the menu is anchored to the trigger edge it
        -- grows from (top edge below the trigger, bottom edge above
        -- it) and slides out of the trigger, never from nowhere.
        menu.AnchorPoint = Vector2.new(0.5, upward and 1 or 0)
        menu.Size = UDim2.fromOffset(width, height)
        local menuX = math.clamp(pos.X, margin, math.max(margin, view.X - width - margin)) + width / 2
        local menuY = upward and pos.Y - spacing or bottom + spacing
        menu.Position = UDim2.fromOffset(menuX, menuY + (menuEnter and menuEnter.Value or 0))
        list.Position, list.Size = UDim2.fromOffset(0, searchHeight), UDim2.new(1, 0, 1, -searchHeight)
        local shown = 0
        local elapsed = menuOpenedAt and os.clock() - menuOpenedAt or 1
        for index, item in ipairs(items) do
          local matches = not search or item.Text:lower():find(search.Text:lower(), 1, true) ~= nil
          item.Visible = matches
          if matches then
            shown += 1
          end
          item.Size = UDim2.new(1, -pad * 2 - Spec.SCROLLBAR, 0, row)
          -- Options cascade away from the trigger edge.
          local stagger = math.clamp((elapsed - (shown - 1) * Spec.MOTION_STAGGER) / 0.18, 0, 1)
          local staggerOffset = (1 - stagger) * (1 - stagger) * 8 * (upward and -1 or 1)
          item.Position = UDim2.fromOffset(pad, pad + (shown - 1) * (row + gap) + staggerOffset)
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
      for index, choice in ipairs(choices) do
        local selected = multi and table.find(value, choiceValue(choice)) ~= nil or not multi and choiceValue(choice) == value
        local item = button(list, choiceLabel(choice, not definition.choiceSource), {
          LayoutOrder = index,
          BackgroundColor3 = T.DropdownOption,
          BackgroundTransparency = 1,
          TextColor3 = T.DropdownOptionText,
          TextTransparency = selected and 0 or T.Transparency.SecondaryText,
          ZIndex = 3,
        })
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
          menuMotion.play(border, "feedback", { Transparency = (active or selectedNow) and 0 or 1 })
          menuMotion.play(item, "feedback", {
            BackgroundTransparency = selectedNow and T.Transparency.DropdownSelected or 1,
            BackgroundColor3 = T.DropdownSelected,
            TextColor3 = T.DropdownOptionText,
            TextTransparency = (active or selectedNow) and 0 or T.Transparency.SecondaryText,
          })
        end, function()
          return not selecting and not closing
        end)
        optionViews[#optionViews + 1] = refresh
        refresh()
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
          owner.delay(Spec.DROPDOWN.selectionDelay, function()
            if owner.alive and openScope == owner then
              close(true)
            end
          end)
        end)
      end
      position()
      if not openScope then
        return
      end
      if menuEnter then
        menuEnter.Value = menuUpward and 8 or -8
        position()
        menuMotion.play(menuEnter, "control", { Value = 0 })
      end
      menuMotion.group(menu, "control", { GroupTransparency = 0 })
      menuMotion.play(menuScale, "pop", { Scale = 1 })
      handle.motion.play(arrow, "feedback", { Rotation = 180 })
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
