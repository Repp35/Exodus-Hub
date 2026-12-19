-- [[ ui/nav: page navigation, header page buttons, gamepad focus ]]
--!optimize 2
--
-- nav.create(ctx) -> { addHeaderButtons(definitions), mountPageControls(),
-- update(navState), gamepadInput(input) -> handled, bindFocus() }
-- Mounts are separate calls because the window builds header, footer and
-- pages in that order and sibling/listener order is behavior (layout,
-- first focusable descendant, input handling): nav creates nothing until
-- the window reaches each mount point, and update is wired as the pages
-- onNavigate only after mountPageControls.
-- ctx: kit, scope, api, panel, screenGui, headerButton(name, order, icon,
-- zIndex), inputMode, pages() -> pages controller, panelOpen(), closing(),
-- keyCapture(), toggle().
-- No UI animation: page, selection and focus changes land instantly.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local State = import("ui/state")
local T = Theme.current
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Nav = {}

function Nav.create(ctx)
  local kit, scope, api = ctx.kit, ctx.scope, ctx.api
  local panel, screenGui = ctx.panel, ctx.screenGui
  local inst = kit.instance
  local nav = {}
  local headerActive, pageButtons = {}, {}

  function nav.addHeaderButtons(definitions)
    for index, definition in ipairs(definitions or {}) do
      local item = ctx.headerButton("Header_" .. tostring(definition.id or index), index, definition.icon)
      scope.connect(item.Activated, function()
        if definition.page then
          ctx.pages().toggle(definition.page)
        elseif definition.onClick then
          definition.onClick(api)
        elseif definition.action then
          local callback = kit.resolveCallback(definition, "onClick")
          if callback then
            callback(api)
          end
        end
      end)
      pageButtons[#pageButtons + 1] = { button = item, page = definition.page }
    end
  end

  function nav.mountPageControls()
    local previous = inst("TextButton", {
      Name = "PreviousPage",
      Size = UDim2.new(0, 32, 0, 26),
      Position = UDim2.new(0, Spec.PAD, 1, -Spec.PAD - 26),
      BackgroundColor3 = T.PageButton,
      BackgroundTransparency = Theme.TRANSPARENCY.HeaderButton,
      Text = "",
      TextColor3 = T.Text,
      TextSize = 20,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
    }, panel)
    local pageLabel = inst("TextLabel", {
      Name = "PageLabel",
      Size = UDim2.new(0, 82, 0, 26),
      Position = UDim2.new(0, Spec.PAD + 34, 1, -Spec.PAD - 26),
      BackgroundTransparency = 1,
      Text = "",
      TextColor3 = T.Text,
      TextSize = 9,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
    }, panel)
    local nextPage = inst("TextButton", {
      Name = "NextPage",
      Size = UDim2.new(0, 32, 0, 26),
      Position = UDim2.new(0, Spec.PAD + 118, 1, -Spec.PAD - 26),
      BackgroundColor3 = T.PageButton,
      BackgroundTransparency = Theme.TRANSPARENCY.HeaderButton,
      Text = "",
      TextColor3 = T.Text,
      TextSize = 20,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
    }, panel)
    kit.corner(previous, Theme.RADIUS.PageButton)
    kit.corner(nextPage, Theme.RADIUS.PageButton)
    kit.blur(previous)
    kit.blur(nextPage)
    kit.stroke(previous)
    kit.stroke(nextPage)
    for _, item in ipairs({ previous, nextPage }) do
      kit.feedback(scope, item, function(active, pressed)
        item:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
      end, function()
        return item.Active
      end)
    end
    local previousIcon = kit.icon(previous, "chevron", { Rotation = 90 })
    local nextIcon = kit.icon(nextPage, "chevron", { Rotation = -90 })
    nav.update = function(navState)
      local label = navState.utility and navState.title or tostring(navState.index) .. "/" .. tostring(navState.count) .. " " .. navState.title
      if pageLabel.Text ~= label then
        pageLabel.Text = label
        pageLabel.Position = UDim2.new(0, Spec.PAD + 34, 1, -Spec.PAD - 26)
        pageLabel.TextTransparency = 0
      end
      for _, item in ipairs({ previous, nextPage }) do
        item.Visible = not navState.utility
        item.BackgroundTransparency = Theme.TRANSPARENCY.HeaderButton
      end
      previous.Active = navState.index ~= nil and navState.index > 1
      previous.Selectable = previous.Active
      nextPage.Active = navState.index ~= nil and navState.index < navState.count
      nextPage.Selectable = nextPage.Active
      previousIcon.ImageTransparency = previous.Active and 0 or Theme.TRANSPARENCY.DisabledIcon
      nextIcon.ImageTransparency = nextPage.Active and 0 or Theme.TRANSPARENCY.DisabledIcon
      for _, entry in ipairs(pageButtons) do
        local isActive = navState.id == entry.page
        if headerActive[entry.button] ~= isActive then
          headerActive[entry.button] = isActive
          entry.button.BackgroundColor3 = isActive and T.HeaderButtonActive or T.HeaderButton
          entry.button.BackgroundTransparency = isActive and 0 or Theme.TRANSPARENCY.HeaderButton
        end
      end
    end
    scope.connect(previous.Activated, function()
      ctx.pages().step(-1)
    end)
    scope.connect(nextPage.Activated, function()
      ctx.pages().step(1)
    end)
  end

  function nav.gamepadInput(input)
    local gamepad = input.UserInputType.Name:match("^Gamepad") ~= nil
    if
      (input.KeyCode == Enum.KeyCode.ButtonSelect or input.KeyCode == Enum.KeyCode.Menu)
      and not ctx.closing()
      and not ctx.keyCapture()
      and not kit.isCapturing(input)
      and not kit.suspended
      and not kit.modal
      and not UIS:GetFocusedTextBox()
      and not GuiService.MenuIsOpen
    then
      ctx.toggle()
      return true
    end
    if ctx.panelOpen() and gamepad and not ctx.keyCapture() then
      if input.KeyCode == Enum.KeyCode.ButtonB and not UIS:GetFocusedTextBox() and not kit.isCapturing(input) then
        if not kit.back() then
          ctx.toggle()
        end
      end
      return true
    end
    return false
  end

  function nav.bindFocus()
    local previousSelection = GuiService.SelectedObject
    local function visibleIn(object)
      if not object or not object.Parent then
        return false
      end
      local root = kit.getFocusRoot() or screenGui
      local ancestor = object
      while ancestor and ancestor ~= root do
        if ancestor:IsA("GuiObject") and not ancestor.Visible then
          return false
        end
        ancestor = ancestor.Parent
      end
      return ancestor == root
    end
    local savedNavigation = {}
    for _, property in ipairs({ "GuiNavigationEnabled", "AutoSelectGuiEnabled" }) do
      local ok, value = pcall(function()
        return GuiService[property]
      end)
      if ok then
        savedNavigation[property] = value
      end
    end
    local navigationOwned = false
    local function setNavigation(value)
      if value == navigationOwned then
        return
      end
      navigationOwned = value
      for property, previous in pairs(savedNavigation) do
        pcall(function()
          GuiService[property] = value and true or previous
        end)
      end
    end
    local controllerNavigation = ctx.inputMode == "gamepad"
    scope.connect(UIS.LastInputTypeChanged, function(kind)
      controllerNavigation = kind.Name:match("^Gamepad") ~= nil
    end)
    local function refreshFocus()
      local selected = GuiService.SelectedObject
      local navigating = ctx.panelOpen()
        and not ctx.closing()
        and screenGui.Enabled
        and controllerNavigation
        and not GuiService.MenuIsOpen
        and not UIS:GetFocusedTextBox()
      setNavigation(navigating)
      if navigating then
        if not visibleIn(selected) or not selected.Selectable or not selected.Active then
          local focusRoot = kit.getFocusRoot()
          local focusPanel = focusRoot and focusRoot ~= screenGui and focusRoot or panel
          for _, item in ipairs(focusPanel:GetDescendants()) do
            if (item:IsA("GuiButton") or item:IsA("TextBox")) and item.Selectable and item.Active and visibleIn(item) then
              GuiService.SelectedObject = item
              break
            end
          end
        end
      elseif selected and selected:IsDescendantOf(screenGui) then
        GuiService.SelectedObject = nil
      end
    end
    local lastFocusScan = 0
    State.every(scope, 0, function()
      -- Cheap path every frame; the descendant scan inside refreshFocus
      -- only matters while gamepad-navigating with a bad selection.
      if not controllerNavigation or not ctx.panelOpen() then
        refreshFocus()
        return
      end
      local selected = GuiService.SelectedObject
      if selected and selected.Selectable and selected.Active and visibleIn(selected) then
        refreshFocus()
        return
      end
      local now = os.clock()
      if now - lastFocusScan >= 0.25 then
        lastFocusScan = now
        refreshFocus()
      end
    end)
    scope.add(function()
      setNavigation(false)
      local selected = GuiService.SelectedObject
      if selected and selected:IsDescendantOf(screenGui) then
        GuiService.SelectedObject = previousSelection and previousSelection.Parent and previousSelection or nil
      end
    end)
  end

  return nav
end

return Nav
