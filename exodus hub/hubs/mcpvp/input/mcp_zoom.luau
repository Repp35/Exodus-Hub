-- [[ mcpzoom ]]
--!optimize 2
local Zoom = {}
local scope, activation, player, options, bridge, utils, cameraModule
local originalMin, wasThird, zoomed, enteredAt
local nextCameraScan = 0
local frontDistance, pinchDistance
local ACTION = "ExodusMCPZoom"
local function third() return player:GetAttribute("ThirdPersonCamera") == true end
local function cameraController()
  if not cameraModule and os.clock() >= nextCameraScan then
    nextCameraScan = os.clock() + 0.5
    local scripts = player:FindFirstChild("PlayerScripts")
    local module = scripts and scripts:FindFirstChild("PlayerModule")
    local source = module and module:FindFirstChild("CameraModule")
    local ok, value = pcall(function() return source and require(source) end)
    cameraModule = ok and value or nil
  end
  return cameraModule and cameraModule.activeCameraController
end
local function available()
  return utils.isActive()
    and third()
    and player:GetAttribute("MenuOpen") ~= true
    and not game:GetService("GuiService").MenuIsOpen
    and not game:GetService("UserInputService"):GetFocusedTextBox()
end
local function stop()
  if activation then
    activation.destroy()
    activation = nil
  end
  if player and originalMin ~= nil and third() then
    local setter = bridge.get("thirdPerson")
    if setter then
      pcall(setter, true)
    elseif player.CameraMinZoomDistance == 0.5 then
      player.CameraMinZoomDistance = originalMin
    end
  end
  originalMin, wasThird, zoomed, enteredAt = nil, false, false, nil
  frontDistance, pinchDistance = nil, nil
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
  current.add(function()
    actions:UnbindAction(ACTION)
    run:UnbindFromRenderStep(before)
    run:UnbindFromRenderStep(after)
  end)
  actions:BindActionAtPriority(ACTION, function(_, _, event)
    if not available() then
      return Enum.ContextActionResult.Pass
    end
    local controller = cameraController()
    if not controller or type(controller.SetCameraToSubjectDistance) ~= "function" then
      return Enum.ContextActionResult.Pass
    end
    local front = player:GetAttribute("CameraViewMode") == 2
    local distance = front and (frontDistance or controller:GetCameraToSubjectDistance()) or controller:GetCameraToSubjectDistance()
    local desired = math.clamp(distance - event.Position.Z * math.max(1, distance * 0.18), 0.5, 1000000)
    if front then
      frontDistance = desired
    end
    controller:SetCameraToSubjectDistance(desired)
    zoomed = true
    return Enum.ContextActionResult.Sink
  end, false, 3100, Enum.UserInputType.MouseWheel)
  current.connect(input.TouchPinch, function(_, scale, _, state)
    if not available() then
      pinchDistance = nil
      return
    end
    if player:GetAttribute("CameraViewMode") == 2 then
      local controller = cameraController()
      if not controller then
        return
      end
      if state == Enum.UserInputState.Begin or not pinchDistance then
        pinchDistance = frontDistance or controller:GetCameraToSubjectDistance()
      end
      if type(scale) == "number" and scale > 0 then
        frontDistance = math.clamp(pinchDistance / scale, 0.5, 1000000)
        controller:SetCameraToSubjectDistance(frontDistance)
      end
    end
    if state == Enum.UserInputState.End then
      pinchDistance = nil
    else
      zoomed = true
    end
  end)
  run:BindToRenderStep(before, Enum.RenderPriority.Camera.Value - 1, function()
    if not current.alive then
      return
    end
    if not utils.isActive() then
      if wasThird and third() then
        local setter = bridge.get("thirdPerson")
        if setter then
          pcall(setter, true)
        end
      end
      wasThird, zoomed = false, false
      return
    end
    if not third() then
      wasThird, zoomed, originalMin = false, false, nil
      frontDistance, pinchDistance = nil, nil
      return
    end
    local controller = cameraController()
    if not wasThird then
      originalMin, enteredAt, zoomed = player.CameraMinZoomDistance, os.clock(), false
      wasThird = true
      if controller and controller:GetCameraToSubjectDistance() < 1 then
        controller:SetCameraToSubjectDistance(math.max(2, originalMin))
      end
    end
    player.CameraMinZoomDistance, player.CameraMaxZoomDistance = 0.5, 1000000
    local front = player:GetAttribute("CameraViewMode") == 2
    if not front then
      frontDistance = nil
    end
    local distance = front and frontDistance or controller and controller:GetCameraToSubjectDistance()
    if zoomed and available() and distance and os.clock() - enteredAt >= 0.15 and distance <= 1 then
      local setter = bridge.get("thirdPerson")
      if setter then
        local ok, reason = pcall(setter, false)
        if not ok then
          utils.recordError("mcpvp.zoom", tostring(reason))
        end
      end
    end
  end)
  run:BindToRenderStep(after, Enum.RenderPriority.Camera.Value + 3, function()
    if not current.alive or not utils.isActive() or not third() or player:GetAttribute("CameraViewMode") ~= 2 then
      return
    end
    local camera, controller = workspace.CurrentCamera, cameraController()
    local aim = player:GetAttribute("FrontCameraAimCFrame")
    if not camera or not controller or typeof(aim) ~= "CFrame" then
      return
    end
    local distance = frontDistance or controller:GetCameraToSubjectDistance()
    frontDistance = distance
    local focus, direction = camera.Focus.Position, aim.LookVector
    local ray = RaycastParams.new()
    ray.FilterType, ray.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
    ray.FilterDescendantsInstances = { player.Character, camera }
    local hit = workspace:Raycast(focus, direction * distance, ray)
    distance = hit and math.max(0.5, hit.Distance - 0.3) or distance
    camera.CFrame = CFrame.lookAt(focus + direction * distance, focus)
  end)
end
function Zoom.teardown()
  stop()
  if scope then
    scope.destroy()
    scope = nil
  end
  cameraModule, nextCameraScan = nil, 0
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
