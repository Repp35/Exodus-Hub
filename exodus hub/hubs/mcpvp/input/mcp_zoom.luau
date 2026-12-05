-- [[ mcpzoom ]]
--!optimize 2
local Zoom = {}
local scope, player, options, bridge, utils, cameraModule
local originalMin, originalMax, previousController, previousDistance
local nextCameraScan = 0
local FIRST_PERSON, MAX_ZOOM = 0.5, 1000000
local function third() return player:GetAttribute("ThirdPersonCamera") == true and player.CameraMode == Enum.CameraMode.Classic end
local function cameraController()
  if not cameraModule and os.clock() >= nextCameraScan then
    nextCameraScan = os.clock() + 0.5
    local scripts = player:FindFirstChild("PlayerScripts")
    local module = scripts and scripts:FindFirstChild("PlayerModule") or game:GetService("StarterPlayer"):FindFirstChild("PlayerModule")
    local source = module and module:FindFirstChild("CameraModule")
    local ok, value = pcall(function() return source and require(source) end)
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
function Zoom.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  restoreLimits()
  cameraModule, nextCameraScan = nil, 0
end
function Zoom.setup(deps)
  Zoom.teardown()
  utils, options, bridge, player = deps.Utils, deps.Options, deps.Bridge, deps.Utils.getLocalPlayer()
  scope = deps.Lifetime.scope()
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
    -- Roblox owns wheel, pinch, gamepad, zoom speed and camera collision.
    -- Only lift the game's fixed 12.8-stud distance constraint.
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
      -- The game publishes the unmirrored aim before its front-view render.
      -- Keep that front orientation and aim; only replace its fixed 12.8-stud
      -- distance with the zoom chosen by the native Roblox controller.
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
      -- Let the game's setter synchronize its viewmodel with Roblox first person.
      local setter = bridge.get("thirdPerson")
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
Zoom.__contract = {
  provides = { "setup", "teardown" },
  requires = { Utils = "utils", Options = "options", Bridge = "mcpbridge", Lifetime = "lifetime" },
  requiresMethods = {
    Utils = { "getLocalPlayer", "isActive", "recordError" },
    Options = { "get" },
    Bridge = { "get" },
    Lifetime = { "scope" },
  },
}
return Zoom
