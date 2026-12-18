-- [[ mcpcamera ]]
--!optimize 2
local Camera = {}
local scope, utils, player, input, gui, token
local cameraInput, originalRotation, replacement
local touch, delta, stick = nil, Vector2.zero, Vector2.zero
local manualAt = -math.huge
local function available() return utils and utils.isActive() and not gui.MenuIsOpen and not input:GetFocusedTextBox() end
local function onControl(position)
  local playerGui = player:FindFirstChildOfClass("PlayerGui")
  if not playerGui then
    return false
  end
  local ok, objects = pcall(playerGui.GetGuiObjectsAtPosition, playerGui, position.X, position.Y)
  if not ok then
    return false
  end
  for _, object in ipairs(objects) do
    local ancestor = object
    local interactive = false
    while ancestor and ancestor ~= playerGui do
      if ancestor:IsA("GuiObject") and ancestor.Active then
        interactive = true
      end
      if interactive and ancestor:IsA("ScreenGui") and ancestor:GetAttribute("ExodusLayer") then
        return true
      end
      if ancestor:IsA("GuiButton") or ancestor:IsA("ScrollingFrame") or ancestor:IsA("TextBox") then
        return true
      end
      ancestor = ancestor.Parent
    end
  end
  return false
end
local function resetInput()
  touch, delta, stick, manualAt = nil, Vector2.zero, Vector2.zero, -math.huge
end
function Camera.manual() return available() and (os.clock() - manualAt <= 0.15 or stick.Magnitude > 0.12) end
local function restore()
  if cameraInput and cameraInput.getRotation == replacement then
    cameraInput.getRotation = originalRotation
  end
  cameraInput, originalRotation, replacement = nil, nil, nil
end
local function discover(lifetime)
  local scripts = player:FindFirstChild("PlayerScripts")
  local module = scripts and scripts:FindFirstChild("PlayerModule")
  local camera = module and module:FindFirstChild("CameraModule")
  local source = camera and camera:FindFirstChild("CameraInput")
  local ok, api = pcall(function() return source and require(source) end)
  if not lifetime.alive or not ok or type(api) ~= "table" or type(api.getRotation) ~= "function" then
    return
  end
  if api == cameraInput then
    return
  end
  restore()
  local original = api.getRotation
  local function rotation(dt, ...)
    local native = original(dt, ...)
    if not lifetime.alive or not available() then
      return native
    end
    local pending = os.clock() - manualAt <= 0.15 and delta or Vector2.zero
    delta = Vector2.zero
    local elapsed = type(dt) == "number" and math.clamp(dt, 0, 0.05) or 1 / 60
    if stick.Magnitude > 0.12 then
      pending += Vector2.new(stick.X, -stick.Y) * elapsed * math.rad(150)
    end
    -- Use real input only when the native pipeline swallowed it. Preserve the
    -- native camera controller, position, zoom and normal sensitivity otherwise.
    if pending.Magnitude > 0 and (native == nil or typeof(native) == "Vector2" and native.Magnitude < 1e-6) then
      return pending
    end
    return native
  end
  cameraInput, originalRotation, replacement = api, original, rotation
  api.getRotation = rotation
end
function Camera.teardown()
  if token then
    token.alive = false
    token = nil
  end
  if scope then
    scope.destroy()
    scope = nil
  end
  restore()
  resetInput()
  return true
end
function Camera.setup(deps)
  Camera.teardown()
  utils, player = deps.Utils, deps.Utils.getLocalPlayer()
  input, gui = game:GetService("UserInputService"), game:GetService("GuiService")
  scope, token = deps.Lifetime.scope(), { alive = true }
  local lifetime, activation = scope, token
  lifetime.connect(input.InputBegan, function(event)
    local camera = workspace.CurrentCamera
    if
      available()
      and not touch
      and camera
      and event.UserInputType == Enum.UserInputType.Touch
      and event.Position.X >= camera.ViewportSize.X * 0.5
      and not onControl(event.Position)
    then
      touch = event
    end
  end)
  lifetime.connect(input.InputChanged, function(event)
    if not available() then
      resetInput()
      return
    end
    if event.KeyCode == Enum.KeyCode.Thumbstick2 then
      stick = Vector2.new(event.Position.X, event.Position.Y)
    elseif event == touch then
      local change = Vector2.new(event.Delta.X, event.Delta.Y)
      if change.Magnitude > 0.1 then
        delta += change * 0.003
        manualAt = os.clock()
      end
    elseif event.UserInputType == Enum.UserInputType.MouseMovement and event.Delta.Magnitude > 0.5 then
      local looking = input.MouseBehavior ~= Enum.MouseBehavior.Default
        or input:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
        or player.CameraMode == Enum.CameraMode.LockFirstPerson
      if looking and not onControl(input:GetMouseLocation()) then
        delta += Vector2.new(event.Delta.X, event.Delta.Y) * 0.002
        manualAt = os.clock()
      end
    end
  end)
  lifetime.connect(input.InputEnded, function(event)
    if event == touch then
      touch = nil
    elseif event.KeyCode == Enum.KeyCode.Thumbstick2 then
      stick = Vector2.zero
    end
  end)
  lifetime.connect(input.WindowFocusReleased, resetInput)
  local function maintain()
    if not activation.alive then
      return
    end
    local ok, reason = pcall(discover, activation)
    if not ok then
      utils.recordError("mcpvp.camera.input", tostring(reason))
    end
    if activation.alive then
      lifetime.delay(0.5, maintain)
    end
  end
  lifetime.defer(maintain)
  return true
end
Camera.__contract = {
  provides = { "setup", "teardown", "manual" },
  requires = { Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = { Utils = { "getLocalPlayer", "isActive", "recordError" }, Lifetime = { "scope" } },
}
return Camera
