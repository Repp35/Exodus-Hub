-- [[ infinite zoom ]]
--!optimize 2
-- @modules infinitezoom
local InfiniteZoom = {}
local controller, binding, player, originalMin, originalMax
local kit
local MAX_ZOOM, KIT_DISTANCE, KIT_MIN = 1000000, 12.8, 1
local CONFIG = { schema = { UniversalInfiniteZoom = "boolean" }, defaults = { UniversalInfiniteZoom = false } }
local function nativeLibrary(source)
  if not source then
    return nil
  end
  local ok, result = pcall(require, source)
  return ok and type(result) == "table" and result or nil
end
local function kitCamera()
  if not player.FindFirstChild then
    return nil
  end
  local scripts = player:FindFirstChild("PlayerScripts")
  if not scripts or not scripts:FindFirstChild("VoxelThirdPersonMouseLook") or not scripts:FindFirstChild("VoxelCombatClient") then
    return nil
  end
  local module = scripts:FindFirstChild("PlayerModule") or game:GetService("StarterPlayer"):FindFirstChild("PlayerModule")
  local camera = module and nativeLibrary(module:FindFirstChild("CameraModule"))
  local input = nativeLibrary(game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput"))
  if not camera or not input or type(input.BeginTouch) ~= "function" or type(input.EndTouch) ~= "function" then
    return nil
  end
  return { camera = camera, input = input, nextCycle = 0, pending = false }
end
local function updateKitLimits()
  if player:GetAttribute("ThirdPersonCamera") ~= true or player.CameraMode ~= Enum.CameraMode.Classic then
    kit.pending = false
    return
  end
  if player.CameraMaxZoomDistance ~= MAX_ZOOM then
    player.CameraMaxZoomDistance = MAX_ZOOM
  end
  if player.CameraMinZoomDistance ~= KIT_MIN then
    player.CameraMinZoomDistance = KIT_MIN
  end
end
local function cycleNativeCamera()
  if os.clock() < kit.nextCycle then
    return
  end
  kit.nextCycle = os.clock() + 0.25
  if kit.input.BeginTouch("Camera") then
    kit.input.EndTouch("Camera")
  end
end
local function renderKit()
  if player:GetAttribute("ThirdPersonCamera") ~= true or player.CameraMode ~= Enum.CameraMode.Classic then
    kit.pending = false
    return
  end
  local camera = workspace.CurrentCamera
  local character = player.Character
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  local active = kit.camera.activeCameraController
  if not camera or not humanoid or camera.CameraSubject ~= humanoid or not active or type(active.GetCameraToSubjectDistance) ~= "function" then
    kit.pending = false
    return
  end
  local mode = player:GetAttribute("CameraViewMode")
  if mode ~= 1 and mode ~= 2 then
    kit.pending = false
    return
  end
  -- The Roblox controller's requested distance is independent of wall occlusion.
  local distance = active:GetCameraToSubjectDistance()
  if type(distance) ~= "number" then
    return
  end
  if kit.pending and mode == 1 and distance > KIT_MIN + 0.05 then
    kit.pending = false
  end
  if kit.pending or distance <= KIT_MIN + 0.05 then
    -- The native camera action cycles rear -> front -> first person.
    -- Keep the request through the intermediate mode, which resets zoom to 12.8.
    kit.pending = true
    cycleNativeCamera()
    return
  end
  if mode ~= 2 then
    return
  end
  -- MinecraftFrontViewRender has already run at Camera + 2. Its native
  -- restore callback retains the unflipped pose for the next frame.
  local aim = player:GetAttribute("FrontCameraAimCFrame")
  if typeof(aim) ~= "CFrame" then
    return
  end
  local focus, direction = camera.Focus.Position, aim.LookVector
  local params = kit.raycast
  if not params then
    params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.RespectCanCollide = true
    kit.raycast = params
  end
  local exclusions = { character, camera }
  local spawn = workspace:FindFirstChild("SkySpawn")
  local structure = spawn and spawn:FindFirstChild("Structure")
  local walls = structure and structure:FindFirstChild("Walls")
  local barriers = walls and walls:FindFirstChild("Barriers")
  if barriers then
    table.insert(exclusions, barriers)
  end
  params.FilterDescendantsInstances = exclusions
  -- Keep casts within Roblox's ray length limit, without capping clear-air zoom.
  local hit = workspace:Raycast(focus, direction * math.min(distance, 15000), params)
  if hit then
    distance = math.max(0.5, hit.Distance - 0.3)
  end
  camera.CFrame = CFrame.lookAt(focus + direction * distance, focus, Vector3.new(0, 1, 0))
end
local function restore()
  if kit and player then
    if player:GetAttribute("ThirdPersonCamera") == true and player.CameraMode == Enum.CameraMode.Classic then
      player.CameraMinZoomDistance = KIT_DISTANCE
      player.CameraMaxZoomDistance = KIT_DISTANCE
    end
    kit = nil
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
      kit = kitCamera()
      if kit then
        deps.Controller.connectPhysics(scope, updateKitLimits)
        deps.Controller.connectRender(scope, renderKit)
        updateKitLimits()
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
