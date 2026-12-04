-- [[ mcpzoom ]]
--!optimize 2
local Zoom = {}
local scope, activation, player, options, bridge, utils, cameraModule, nativeInput
local originalMin, originalMax, previousMode, previousController, previousDistance
local pendingDistance, pinchDistance, transitionRequested
local nextCameraScan = 0
local MAX_ZOOM, FIRST_PERSON = 1000000, 1.25
local ACTION = "ExodusMCPZoom"
local function third() return player:GetAttribute("ThirdPersonCamera") == true and player.CameraMode == Enum.CameraMode.Classic end
local function cameraController()
  if not cameraModule and os.clock() >= nextCameraScan then
    nextCameraScan = os.clock() + 0.5
    local scripts = player:FindFirstChild("PlayerScripts")
    local module = scripts and scripts:FindFirstChild("PlayerModule") or game:GetService("StarterPlayer"):FindFirstChild("PlayerModule")
    local source = module and module:FindFirstChild("CameraModule")
    local ok, value = pcall(function() return source and require(source) end)
    cameraModule = ok and type(value) == "table" and value or nil
    local inputSource = game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput")
    local inputOk, input = pcall(function() return inputSource and require(inputSource) end)
    nativeInput = inputOk and type(input) == "table" and input or nil
  end
  return cameraModule and cameraModule.activeCameraController
end
local function available()
  if
    not utils.isActive()
    or not third()
    or player:GetAttribute("MenuOpen") == true
    or game:GetService("GuiService").MenuIsOpen
    or game:GetService("UserInputService"):GetFocusedTextBox()
  then
    return false
  end
  if nativeInput and type(nativeInput.IsBlocked) == "function" and nativeInput.IsBlocked() then
    return false
  end
  local camera, character = workspace.CurrentCamera, player.Character
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  return camera ~= nil and humanoid ~= nil and humanoid.Health > 0 and camera.CameraSubject == humanoid
end
local function clearState()
  previousMode, previousController, previousDistance = nil, nil, nil
  pendingDistance, pinchDistance, transitionRequested = nil, nil, false
end
local function restoreLimits()
  if player and originalMin ~= nil and third() then
    -- Restore the game's limits without changing view or recreating its viewmodel.
    if player.CameraMaxZoomDistance < originalMin then
      player.CameraMaxZoomDistance = originalMax
    end
    player.CameraMinZoomDistance = originalMin
    player.CameraMaxZoomDistance = originalMax
  end
  originalMin, originalMax = nil, nil
  clearState()
end
local function stop()
  if activation then
    activation.destroy()
    activation = nil
  end
  restoreLimits()
end
local function setLimits()
  if originalMin == nil then
    originalMin, originalMax = player.CameraMinZoomDistance, player.CameraMaxZoomDistance
  end
  if player.CameraMaxZoomDistance ~= MAX_ZOOM then
    player.CameraMaxZoomDistance = MAX_ZOOM
  end
  -- Keep the Roblox controller outside its internal first-person threshold (1).
  if player.CameraMinZoomDistance ~= FIRST_PERSON then
    player.CameraMinZoomDistance = FIRST_PERSON
  end
end
local function syncMode(controller)
  local mode = player:GetAttribute("CameraViewMode")
  if previousMode ~= mode or previousController ~= controller then
    clearState()
    previousMode, previousController = mode, controller
    previousDistance = controller:GetCameraToSubjectDistance()
  end
end
local function requestDistance(distance)
  pendingDistance = math.clamp(distance, FIRST_PERSON, MAX_ZOOM)
  if pendingDistance <= FIRST_PERSON then
    transitionRequested = true
  else
    transitionRequested = false
  end
end
local function enterFirstPerson()
  local setter = bridge.get("thirdPerson")
  if not setter then
    return false
  end
  local ok, reason = pcall(setter, false)
  if not ok then
    utils.recordError("mcpvp.zoom", tostring(reason))
    return false
  end
  if not third() then
    originalMin, originalMax = nil, nil
    clearState()
    return true
  end
  return false
end
local function synchronize()
  stop()
  if not options.get("UniversalInfiniteZoom") then
    return
  end
  activation = scope.child()
  local current = activation
  local run = game:GetService("RunService")
  local input = game:GetService("UserInputService")
  local actions = game:GetService("ContextActionService")
  local before, after = "ExodusMCPZoomBefore", "ExodusMCPZoomAfter"
  local ray = RaycastParams.new()
  ray.FilterType, ray.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
  current.add(function()
    actions:UnbindAction(ACTION)
    run:UnbindFromRenderStep(before)
    run:UnbindFromRenderStep(after)
  end)
  actions:BindActionAtPriority(ACTION, function(_, state, event)
    if not available() or state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel or event.Position.Z == 0 then
      return Enum.ContextActionResult.Pass
    end
    local controller = cameraController()
    if not controller then
      return Enum.ContextActionResult.Pass
    end
    syncMode(controller)
    local distance = pendingDistance or controller:GetCameraToSubjectDistance()
    requestDistance(distance - event.Position.Z * math.max(1, distance * 0.18))
    return Enum.ContextActionResult.Sink
  end, false, 3100, Enum.UserInputType.MouseWheel)
  current.connect(input.TouchPinch, function(_, scale, _, state, processed)
    if not available() or processed or state == Enum.UserInputState.Cancel then
      pinchDistance = nil
      return
    end
    local controller = cameraController()
    if not controller then
      return
    end
    syncMode(controller)
    if state == Enum.UserInputState.Begin or not pinchDistance then
      pinchDistance = pendingDistance or controller:GetCameraToSubjectDistance()
    end
    if type(scale) == "number" and scale > 0 then
      requestDistance(pinchDistance / scale)
    end
    if state == Enum.UserInputState.End then
      pinchDistance = nil
    end
  end)
  run:BindToRenderStep(before, Enum.RenderPriority.Camera.Value - 1, function()
    if not current.alive then
      return
    end
    if not utils.isActive() or not third() then
      restoreLimits()
      return
    end
    local controller = cameraController()
    if not controller then
      return
    end
    syncMode(controller)
    setLimits()
    if not available() then
      pendingDistance, pinchDistance, transitionRequested = nil, nil, false
      previousDistance = controller:GetCameraToSubjectDistance()
      return
    end
    if transitionRequested and enterFirstPerson() then
      return
    end
    if pendingDistance then
      controller:SetCameraToSubjectDistance(pendingDistance)
      pendingDistance = nil
    end
  end)
  run:BindToRenderStep(after, Enum.RenderPriority.Camera.Value + 3, function()
    if not current.alive or not utils.isActive() or not third() then
      return
    end
    local camera, controller = workspace.CurrentCamera, cameraController()
    if not camera or not controller then
      return
    end
    local distance = controller:GetCameraToSubjectDistance()
    -- Native zoom inputs that are not handled above (e.g. gamepad) use the same transition.
    if available() and previousDistance and distance < previousDistance and distance <= FIRST_PERSON then
      transitionRequested = true
    end
    previousDistance = distance
    if player:GetAttribute("CameraViewMode") ~= 2 then
      return
    end
    local aim = player:GetAttribute("FrontCameraAimCFrame")
    local character = player.Character
    if not character or camera.CameraSubject ~= character:FindFirstChildOfClass("Humanoid") or typeof(aim) ~= "CFrame" then
      return
    end
    local focus, direction = camera.Focus.Position, aim.LookVector
    -- Same exclusions and orientation as MinecraftFrontViewRender in the dump.
    local exclusions = { character, camera }
    local spawn = workspace:FindFirstChild("SkySpawn")
    local structure = spawn and spawn:FindFirstChild("Structure")
    local walls = structure and structure:FindFirstChild("Walls")
    local barriers = walls and walls:FindFirstChild("Barriers")
    if barriers then
      table.insert(exclusions, barriers)
    end
    ray.FilterDescendantsInstances = exclusions
    -- Roblox limits a single ray to 15,000 studs; do not limit clear-air zoom.
    local hit = workspace:Raycast(focus, direction * math.min(distance, 15000), ray)
    if hit then
      distance = math.max(0.5, hit.Distance - 0.3)
    end
    camera.CFrame = CFrame.lookAt(focus + direction * distance, focus, Vector3.new(0, 1, 0))
  end)
end
function Zoom.teardown()
  stop()
  if scope then
    scope.destroy()
    scope = nil
  end
  cameraModule, nativeInput, nextCameraScan = nil, nil, 0
end
function Zoom.setup(deps)
  Zoom.teardown()
  utils, options, bridge, player = deps.Utils, deps.Options, deps.Bridge, deps.Utils.getLocalPlayer()
  scope = deps.Lifetime.scope()
  scope.add(options.observe({ "UniversalInfiniteZoom" }, synchronize))
  synchronize()
  return true
end
Zoom.__contract = {
  provides = { "setup", "teardown" },
  requires = { Utils = "utils", Options = "options", Bridge = "mcpbridge", Lifetime = "lifetime" },
  requiresMethods = {
    Utils = { "getLocalPlayer", "isActive", "recordError" },
    Options = { "get", "observe" },
    Bridge = { "get" },
    Lifetime = { "scope" },
  },
}
return Zoom
