-- [[ input ]]
--!optimize 2
-- @modules uiinput

-- module
local Controller = {}

-- configuration

-- setup
function Controller.setup() return true end

-- controller
function Controller.create(context)
  local Utils = context.deps.State
  local UIState = context.state
  local UIS = context.services.UIS
  local gui = game:GetService("GuiService")
  local inputDefinition = context.inputDefinition or {}
  local primary = inputDefinition.primary
  local function writePrimary(value)
    if primary and context.deps.Controls[primary.write] then
      context.deps.Controls[primary.write](value)
    end
  end
  local trackConn = context.trackConn
  local function inputBinding(input)
    if input.UserInputType == Enum.UserInputType.Keyboard or input.UserInputType.Name:match("^Gamepad") then
      return input.KeyCode
    end
    if
      input.UserInputType == Enum.UserInputType.MouseButton1
      or input.UserInputType == Enum.UserInputType.MouseButton2
      or input.UserInputType == Enum.UserInputType.MouseButton3
    then
      return input.UserInputType
    end
    return nil
  end
  local function isKey(input, binding) return input and binding and binding ~= Enum.KeyCode.Unknown and inputBinding(input) == binding end
  local function bindInput(actions)
    trackConn(UIS.InputBegan:Connect(function(input, gameProcessed)
      local gamepad = input.UserInputType.Name:match("^Gamepad") ~= nil
      if
        (input.KeyCode == Enum.KeyCode.ButtonSelect or input.KeyCode == Enum.KeyCode.Menu)
        and not UIState.keyCapture
        and not context.kit.suspended
        and not UIS:GetFocusedTextBox()
        and not gui.MenuIsOpen
      then
        context.window.toggle()
        return
      end
      if UIState.panelOpen and gamepad and not UIState.keyCapture then
        if input.KeyCode == Enum.KeyCode.ButtonB and not UIS:GetFocusedTextBox() and not context.kit.isCapturing(input) then
          if not context.kit.back() then
            context.window.toggle()
          end
        end
        return
      end
      if
        gameProcessed
        or context.kit.suspended
        or gui.MenuIsOpen
        or gamepad and gui.SelectedObject ~= nil
        or UIState.keyCapture
        or context.kit.isCapturing(input)
        or UIS:GetFocusedTextBox()
        or (not UIState.desktop and not gamepad)
        or not inputBinding(input)
      then
        return
      end
      if UIState.closing then
        return
      end
      for _, reserved in ipairs(inputDefinition.reserved or {}) do
        if Utils.getConfigValue(reserved.enabledKey) == true and isKey(input, Utils.getConfigValue(reserved.bindingKey)) then
          return
        end
      end
      if actions.triggerShortcut(inputBinding(input), true) then
        return
      elseif primary and isKey(input, Utils.getConfigValue(primary.bindingKey)) then
        if Utils.getConfigValue(primary.modeKey) == "Hold" then
          if not UIState.manualHoldInput then
            UIState.manualHoldInput = input
            writePrimary(true)
          end
        else
          writePrimary(not context.deps.Controls[primary.read]())
        end
      else
        actions.triggerShortcut(inputBinding(input))
      end
    end))
    trackConn(UIS.InputEnded:Connect(function(input)
      local held = UIState.manualHoldInput
      if held and (held == input or (inputBinding(held) and inputBinding(held) == inputBinding(input))) then
        UIState.manualHoldInput = nil
        writePrimary(false)
      end
    end))
    local function releaseHeld()
      if UIState.manualHoldInput then
        UIState.manualHoldInput = nil
        writePrimary(false)
      end
    end
    trackConn(UIS.WindowFocusReleased:Connect(releaseHeld))
    trackConn(UIS.GamepadDisconnected:Connect(releaseHeld))
  end
  local previousSelection = gui.SelectedObject
  local function visible(object)
    if not object or not object.Parent then
      return false
    end
    local root = context.kit.getFocusRoot() or context.refs.screenGui
    local parent = object
    while parent and parent ~= root do
      if parent:IsA("GuiObject") and not parent.Visible then
        return false
      end
      parent = parent.Parent
    end
    return parent == root
  end
  local savedNavigation = {}
  for _, property in ipairs({ "GuiNavigationEnabled", "AutoSelectGuiEnabled" }) do
    local ok, value = pcall(function() return gui[property] end)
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
      pcall(function() gui[property] = value and true or previous end)
    end
  end
  local controllerNavigation = UIState.inputMode == "gamepad"
  local function focusFirst()
    local focusRoot = context.kit.getFocusRoot()
    local panel = focusRoot and focusRoot ~= context.refs.screenGui and focusRoot or context.refs.configPanel
    if not panel then
      return
    end
    for _, item in ipairs(panel:GetDescendants()) do
      if (item:IsA("GuiButton") or item:IsA("TextBox")) and item.Selectable and item.Active and visible(item) then
        gui.SelectedObject = item
        return
      end
    end
  end
  trackConn(UIS.LastInputTypeChanged:Connect(function(kind) controllerNavigation = kind.Name:match("^Gamepad") ~= nil end))
  local function refreshFocus()
    local selected = gui.SelectedObject
    local navigating = UIState.panelOpen
      and not UIState.closing
      and context.refs.screenGui.Enabled
      and controllerNavigation
      and not gui.MenuIsOpen
      and not UIS:GetFocusedTextBox()
    setNavigation(navigating)
    if navigating then
      if not visible(selected) or not selected.Selectable or not selected.Active then
        focusFirst()
      end
    elseif selected and selected:IsDescendantOf(context.refs.screenGui) then
      gui.SelectedObject = nil
    end
  end
  if context.every then
    context.every(0, refreshFocus)
  else
    trackConn(context.services.RunService.Heartbeat:Connect(refreshFocus))
  end
  context.scope.add(function()
    setNavigation(false)
    local selected = gui.SelectedObject
    if selected and selected:IsDescendantOf(context.refs.screenGui) then
      gui.SelectedObject = previousSelection and previousSelection.Parent and previousSelection or nil
    end
  end)
  bindInput(context.actions)
  return {}
end

-- contract
Controller.__contract = { provides = { "setup", "create" }, requires = {} }

return Controller
