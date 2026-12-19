-- [[ input ]]
--!optimize 2

-- state
local Kit = import("ui/kit/kit")
local State = import("ui/foundation/state")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Input = {}

-- create
function Input.create(env)
  local kit, state, buildScope, instance = env.kit, env.state, env.buildScope, env.instance
  local inputDefinition, api, desktop = env.inputDefinition, env.api, env.desktop

  -- input
  local primary = inputDefinition.primary
  local function controlFn(name)
    if type(name) == "function" then
      return name
    end
    return name and api.controls and api.controls[name]
  end
  local function writePrimary(value)
    local writeFn = primary and controlFn(primary.write)
    if writeFn then
      writeFn(api, value)
    end
  end
  local function readPrimary()
    local readFn = primary and controlFn(primary.read)
    return readFn and readFn(api) == true or false
  end
  instance.readPrimary = readPrimary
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
  local function isKey(input, binding)
    return input and binding and Kit.keyBinding(binding) ~= Enum.KeyCode.Unknown and inputBinding(input) == Kit.keyBinding(binding)
  end
  buildScope.connect(UIS.InputBegan, function(input, gameProcessed)
    local gamepad = input.UserInputType.Name:match("^Gamepad") ~= nil
    local binding = inputBinding(input)
    if env.nav.gamepadInput(input) then
      return
    end
    if
      gameProcessed
      or kit.suspended
      or GuiService.MenuIsOpen
      or gamepad and GuiService.SelectedObject ~= nil
      or instance.keyCapture
      or kit.isCapturing(input)
      or UIS:GetFocusedTextBox()
      or (not desktop and not gamepad)
      or not inputBinding(input)
      or env.closing()
    then
      return
    end
    for _, reserved in ipairs(inputDefinition.reserved or {}) do
      if state.get(reserved.enabledKey) == true and isKey(input, state.get(reserved.bindingKey)) then
        return
      end
    end
    if kit.triggerShortcut(inputBinding(input), true) then
      return
    elseif primary and isKey(input, state.get(primary.bindingKey)) then
      if state.get(primary.modeKey) == "Hold" then
        if not instance.manualHoldInput then
          instance.manualHoldInput = input
          writePrimary(true)
        end
      else
        writePrimary(not readPrimary())
      end
    else
      kit.triggerShortcut(inputBinding(input))
    end
  end)
  local function releaseHeld()
    if instance.manualHoldInput then
      instance.manualHoldInput = nil
      writePrimary(false)
    end
  end
  instance.releaseHeld = releaseHeld
  buildScope.connect(UIS.InputEnded, function(input)
    local held = instance.manualHoldInput
    if held and (held == input or (inputBinding(held) and inputBinding(held) == inputBinding(input))) then
      releaseHeld()
    end
  end)
  buildScope.connect(UIS.WindowFocusReleased, releaseHeld)
  buildScope.connect(UIS.GamepadDisconnected, releaseHeld)
  buildScope.add(releaseHeld)

  -- mode
  local function updateInputMode()
    if not buildScope.alive or env.current() ~= instance or not env.presented() or instance.keyCapture then
      return
    end
    local nextMode = State.inputMode()
    if nextMode == instance.inputMode then
      return
    end
    local previousMode = instance.inputMode
    instance.inputMode = nextMode
    if (previousMode == "touch") ~= (nextMode == "touch") then
      env.rebuild()
    end
  end
  for _, property in ipairs({ "PreferredInput", "KeyboardEnabled", "MouseEnabled", "TouchEnabled", "GamepadEnabled" }) do
    local ok, signal = pcall(function()
      return UIS:GetPropertyChangedSignal(property)
    end)
    if ok and signal then
      buildScope.connect(signal, updateInputMode)
    end
  end
  buildScope.connect(UIS.LastInputTypeChanged, updateInputMode)
end

return Input
