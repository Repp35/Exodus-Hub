-- [[ camera ]]
--!optimize 2

-- state
local Camera = {}
local scope, utils, player, input, gui, token
local options, client, cameraModule
local originalMin, originalMax, previousController, previousDistance
local nextCameraScan = 0
local teardownZoom
local FIRST_PERSON, MAX_ZOOM = 0.5, 1000000
local cameraInput, originalRotation, replacement
local touch, delta, stick = nil, Vector2.zero, Vector2.zero
local manualAt = -math.huge

-- input
local function available()
  return utils and utils.isActive() and not gui.MenuIsOpen and not input:GetFocusedTextBox()
end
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
function Camera.manual()
  return available() and (os.clock() - manualAt <= 0.15 or stick.Magnitude > 0.12)
end

-- hook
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
  local ok, api = pcall(function()
    return source and require(source)
  end)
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
  teardownZoom()
  return true
end

-- zoom
local function third()
  return player:GetAttribute("ThirdPersonCamera") == true and player.CameraMode == Enum.CameraMode.Classic
end
local function cameraController()
  if not cameraModule and os.clock() >= nextCameraScan then
    nextCameraScan = os.clock() + 0.5
    local scripts = player:FindFirstChild("PlayerScripts")
    local module = scripts and scripts:FindFirstChild("PlayerModule") or game:GetService("StarterPlayer"):FindFirstChild("PlayerModule")
    local source = module and module:FindFirstChild("CameraModule")
    local ok, value = pcall(function()
      return source and require(source)
    end)
    cameraModule = ok and type(value) == "table" and value or nil
  end
  return cameraModule and cameraModule.activeCameraController
end
local function clearState()
  previousController, previousDistance = nil, nil
end
local function restoreLimits()
  if player and originalMin ~= nil and third() then
    player.CameraMaxZoomDistance = math.max(originalMin, originalMax)
    player.CameraMinZoomDistance = originalMin
    player.CameraMaxZoomDistance = originalMax
  end
  originalMin, originalMax = nil, nil
  clearState()
end
local function setLimits()
  if originalMin == nil then
    originalMin, originalMax = player.CameraMinZoomDistance, player.CameraMaxZoomDistance
  end
  local maximum = options.get("UniversalInfiniteZoom") and MAX_ZOOM or math.max(12.8, game:GetService("StarterPlayer").CameraMaxZoomDistance)
  if player.CameraMaxZoomDistance ~= maximum then
    player.CameraMaxZoomDistance = maximum
  end
  if player.CameraMinZoomDistance ~= FIRST_PERSON then
    player.CameraMinZoomDistance = FIRST_PERSON
  end
end
teardownZoom = function()
  restoreLimits()
  cameraModule, nextCameraScan = nil, 0
end

-- setup
function Camera.setup(api, context)
  Camera.teardown()
  utils, player = context.utils, context.utils.getLocalPlayer()
  options, client = context.options, api.import("games/mcpvp/native/native_functions")
  input, gui = game:GetService("UserInputService"), game:GetService("GuiService")
  scope, token = context.lifetime.scope(), { alive = true }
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
  local current = scope
  local run = game:GetService("RunService")
  local before, after = "ExodusMCPZoomBefore", "ExodusMCPZoomAfter"
  local ray
  current.add(function()
    run:UnbindFromRenderStep(before)
    run:UnbindFromRenderStep(after)
  end)
  run:BindToRenderStep(before, Enum.RenderPriority.Camera.Value - 1, function()
    if not current.alive or not utils.isActive() or not third() then
      restoreLimits()
      return
    end
    setLimits()
  end)
  run:BindToRenderStep(after, Enum.RenderPriority.Camera.Value + 3, function()
    if not current.alive or not utils.isActive() or not third() then
      return
    end
    local camera, controller = workspace.CurrentCamera, cameraController()
    local character = player.Character
    local human = character and character:FindFirstChildOfClass("Humanoid")
    if not camera or not human or human.Health <= 0 or camera.CameraSubject ~= human then
      clearState()
      return
    end
    local distance = controller and controller:GetCameraToSubjectDistance()
    local frontAim = player:GetAttribute("FrontCameraAimCFrame")
    if player:GetAttribute("CameraViewMode") == 2 and typeof(frontAim) == "CFrame" then
      local focus, direction = camera.Focus.Position, frontAim.LookVector
      local frontDistance = distance or (frontAim.Position - focus).Magnitude
      local ignored = { character, camera }
      local spawn = workspace:FindFirstChild("SkySpawn")
      local structure = spawn and spawn:FindFirstChild("Structure")
      local walls = structure and structure:FindFirstChild("Walls")
      local barriers = walls and walls:FindFirstChild("Barriers")
      if barriers then
        ignored[#ignored + 1] = barriers
      end
      if not ray then
        ray = RaycastParams.new()
        ray.FilterType, ray.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
      end
      ray.FilterDescendantsInstances = ignored
      local hit = workspace:Raycast(focus, direction * math.min(frontDistance, 15000), ray)
      if hit then
        frontDistance = math.max(FIRST_PERSON, hit.Distance - 0.3)
      end
      camera.CFrame = CFrame.lookAt(focus + direction * frontDistance, focus, frontAim.UpVector)
    end
    if not controller then
      return
    end
    local wasThird = previousController == controller and previousDistance and previousDistance > 1
    previousController, previousDistance = controller, distance
    if wasThird and distance <= 1 then
      local setter = client.get("thirdPerson")
      if setter then
        local ok, reason = pcall(setter, false)
        if not ok then
          utils.recordError("mcpvp.zoom", tostring(reason))
        elseif not third() then
          originalMin, originalMax = nil, nil
          clearState()
        end
      end
    end
  end)
  return true
end

-- module
return Camera
