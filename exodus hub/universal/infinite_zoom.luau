-- [[ infinite zoom ]]
--!optimize 2
-- @modules infinitezoom
local InfiniteZoom = {}
local controller, binding, player, originalMin, originalMax
local kitCamera, kitInput, raycast, requestedMode, requestedAt
local MAX_ZOOM = 1000000
-- Switch just before the native camera enters the head (BaseCamera threshold: 1 stud).
local FIRST_PERSON_TRIGGER = 1.25
local CONFIG = { schema = { UniversalInfiniteZoom = "boolean" }, defaults = { UniversalInfiniteZoom = false } }
local function findKitCamera()
  local scripts = player.FindFirstChild and player:FindFirstChild("PlayerScripts")
  if not scripts or not scripts:FindFirstChild("VoxelThirdPersonMouseLook") or not scripts:FindFirstChild("VoxelCombatClient") then
    return
  end
  local module = scripts:FindFirstChild("PlayerModule") or game:GetService("StarterPlayer"):FindFirstChild("PlayerModule")
  local cameraModule = module and module:FindFirstChild("CameraModule")
  local inputModule = game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput")
  if not cameraModule or not inputModule then
    return
  end
  local okCamera, camera = pcall(require, cameraModule)
  local okInput, input = pcall(require, inputModule)
  if
    okCamera
    and type(camera) == "table"
    and okInput
    and type(input) == "table"
    and type(input.BeginTouch) == "function"
    and type(input.EndTouch) == "function"
  then
    kitCamera, kitInput = camera, input
  end
end
local function isThirdPerson() return player:GetAttribute("ThirdPersonCamera") == true and player.CameraMode == Enum.CameraMode.Classic end
local function updateLimits()
  if not isThirdPerson() then
    return
  end
  player.CameraMaxZoomDistance = MAX_ZOOM
  player.CameraMinZoomDistance = 0.5
end
local function renderKit()
  if not isThirdPerson() then
    requestedMode = nil
    return
  end
  local camera = workspace.CurrentCamera
  local character = player.Character
  local active = kitCamera.activeCameraController
  local mode = player:GetAttribute("CameraViewMode")
  if not camera or not character or camera.CameraSubject ~= character:FindFirstChildOfClass("Humanoid") or not active or (mode ~= 1 and mode ~= 2) then
    requestedMode = nil
    return
  end
  local distance = active:GetCameraToSubjectDistance()
  local finishRearTransition = requestedMode == 1 and mode == 2
  if requestedMode and not finishRearTransition and (requestedMode ~= mode or os.clock() - requestedAt > 0.5) then
    requestedMode = nil
  end
  -- Native camera action: rear -> front -> first person.
  -- Complete the second step even though the game resets zoom between views.
  if finishRearTransition or (not requestedMode and distance <= FIRST_PERSON_TRIGGER) then
    if kitInput.BeginTouch("Camera") then
      kitInput.EndTouch("Camera")
      requestedMode, requestedAt = mode, os.clock()
    end
    return
  end
  if requestedMode or mode ~= 2 then
    return
  end
  -- Replace only the fixed 12.8 distance in the game's front-view calculation.
  local aim = player:GetAttribute("FrontCameraAimCFrame")
  if typeof(aim) ~= "CFrame" then
    return
  end
  local focus, direction = camera.Focus.Position, aim.LookVector
  local spawn = workspace:FindFirstChild("SkySpawn")
  local structure = spawn and spawn:FindFirstChild("Structure")
  local walls = structure and structure:FindFirstChild("Walls")
  local barriers = walls and walls:FindFirstChild("Barriers")
  local exclusions = { character, camera }
  if barriers then
    table.insert(exclusions, barriers)
  end
  raycast.FilterDescendantsInstances = exclusions
  local hit = workspace:Raycast(focus, direction * math.min(distance, 15000), raycast)
  if hit then
    distance = math.max(0.5, hit.Distance - 0.3)
  end
  camera.CFrame = CFrame.lookAt(focus + direction * distance, focus, Vector3.new(0, 1, 0))
end
local function restore()
  if kitCamera then
    if player and isThirdPerson() then
      player.CameraMinZoomDistance = 12.8
      player.CameraMaxZoomDistance = 12.8
    end
    kitCamera, kitInput, raycast, requestedMode, requestedAt = nil, nil, nil, nil, nil
    player, originalMin, originalMax = nil, nil, nil
    return
  end
  if player and originalMax ~= nil then
    if player.CameraMinZoomDistance > originalMax then
      player.CameraMinZoomDistance = math.min(originalMin, originalMax)
    end
  end
  if binding then
    binding.restore()
  end
  player, originalMin, originalMax = nil, nil, nil
end
function InfiniteZoom.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function InfiniteZoom.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  restore()
  binding = nil
  return true
end
function InfiniteZoom.setup(deps)
  InfiniteZoom.teardown()
  binding = deps.Binding.create(function() return player end, function() return { CameraMaxZoomDistance = MAX_ZOOM } end)
  controller = deps.Controller.create(deps.Utils, deps.Lifetime, {
    key = "UniversalInfiniteZoom",
    start = function(scope)
      player = assert(deps.Utils.getLocalPlayer(), "LocalPlayer indisponível")
      originalMin, originalMax = player.CameraMinZoomDistance, player.CameraMaxZoomDistance
      findKitCamera()
      if kitCamera then
        raycast = RaycastParams.new()
        raycast.FilterType = Enum.RaycastFilterType.Exclude
        raycast.RespectCanCollide = true
        deps.Controller.connectPhysics(scope, updateLimits)
        deps.Controller.connectRender(scope, renderKit)
        updateLimits()
      else
        deps.Controller.connectPhysics(scope, binding.update)
        binding.update()
      end
    end,
    stop = restore,
  })
  return controller.sync()
end
InfiniteZoom.__config = CONFIG
InfiniteZoom.__contract = {
  requires = { Utils = "utils", Lifetime = "lifetime", Controller = "universalcontroller", Binding = "propertybinding" },
  requiresMethods = {
    Utils = { "getConfigValue", "setConfig", "observeConfig", "getLocalPlayer", "trackGlobal", "untrackGlobal", "recordError" },
    Lifetime = { "scope" },
    Controller = { "create", "connectPhysics", "connectRender" },
    Binding = { "create" },
  },
  provides = { "setup", "teardown", "setEnabled" },
}
return InfiniteZoom
