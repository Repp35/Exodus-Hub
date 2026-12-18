--!optimize 2

local ShiftLock = {}
local api, Binding, Runtime, root, enabledScope, activation, view
local cameraModule, cameraSource
local refresh, step, updateView
local input = game:GetService("UserInputService")
local gui = game:GetService("GuiService")
local actions = game:GetService("ContextActionService")
local ACTION = "ExodusUniversalShiftLock"
local OFFSET = Vector3.new(1.75, 0, 0)
local KEYS = {
  "UniversalShiftLockEnabled",
  "UniversalShiftLockActive",
  "ShiftLockKeybind",
  "ShiftLockVibration",
  "ShiftLockButtonScale",
  "ShiftLockButtonLocked",
  "ShiftLockButtonX",
  "ShiftLockButtonY",
  "ForcePCUI",
}
local function setting(key)
  return api.config.get(key)
end
local function inputMode()
  local ok, preferred = pcall(function()
    return input.PreferredInput
  end)
  local name = ok and preferred and preferred.Name
  if name == "Touch" then
    return "touch"
  end
  if name == "Gamepad" or name == "MicroGamepad" then
    return "gamepad"
  end
  if name == "KeyboardAndMouse" or input.KeyboardEnabled or input.MouseEnabled then
    return "pointer"
  end
  if input.GamepadEnabled then
    return "gamepad"
  end
  return input.TouchEnabled and "touch" or "pointer"
end
local function touch()
  return inputMode() == "touch" and setting("ForcePCUI") ~= true
end
local function blocked()
  local captured = api.ui and api.ui.isInputCaptured and api.ui.isInputCaptured() == true
  return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen == true or captured
end
local function toggle()
  if enabledScope then
    api.config.set("UniversalShiftLockActive", setting("UniversalShiftLockActive") ~= true)
    return true
  end
  return false
end
local function character()
  local player = api.player
  local model = player and player.Character
  local humanoid = model and model:FindFirstChildOfClass("Humanoid")
  local part = model and model:FindFirstChild("HumanoidRootPart")
  return humanoid, part
end
local function supported()
  local camera = workspace.CurrentCamera
  local humanoid, part = character()
  return camera ~= nil
    and camera.CameraType == Enum.CameraType.Custom
    and camera.CameraSubject == humanoid
    and humanoid ~= nil
    and humanoid.Health > 0
    and part ~= nil
    and not humanoid.Sit
    and not humanoid.PlatformStand
    and not part.Anchored
    and not game:GetService("VRService").VREnabled
end
local function nativeController()
  return cameraModule and cameraModule.activeCameraController
end
local function nativeLock()
  local lock = cameraModule and cameraModule.activeMouseLockController
  if lock and type(lock.GetIsMouseLocked) == "function" then
    return lock:GetIsMouseLocked()
  end
  return nil
end
local function bindKey()
  actions:UnbindAction(ACTION)
  local key = setting("ShiftLockKeybind")
  if not key or key == Enum.KeyCode.Unknown then
    return
  end
  -- Only the additional Exodus binding is owned here. Game bindings stay intact.
  actions:BindActionAtPriority(ACTION, function(_, state)
    if state ~= Enum.UserInputState.Begin then
      return Enum.ContextActionResult.Pass
    end
    if blocked() then
      return Enum.ContextActionResult.Pass
    end
    toggle()
    return Enum.ContextActionResult.Sink
  end, false, Enum.ContextActionPriority.High.Value + 1, key)
end
local function discover()
  local player = api.player
  local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
  if view and not view.isAlive() then
    view.destroy()
    view = nil
  end
  if not view and playerGui then
    local native = api.ui and (api.ui.nativeMouseLock or api.ui.native)
    if native and native.create then
      view = native.create(enabledScope, playerGui, {
        name = "ExodusUniversalShiftLock",
        onActivate = toggle,
        onMove = function(x, y)
          api.config.set("ShiftLockButtonX", x)
          api.config.set("ShiftLockButtonY", y)
        end,
      })
    end
  end
  local scripts = player and player:FindFirstChild("PlayerScripts")
  local playerModule = scripts and scripts:FindFirstChild("PlayerModule")
  local source = playerModule and playerModule:FindFirstChild("CameraModule")
  if source ~= cameraSource then
    cameraSource, cameraModule = source, nil
    if source and source:IsA("ModuleScript") then
      local owner = enabledScope
      owner.defer(function()
        local ok, result = pcall(require, source)
        if owner.alive and cameraSource == source and ok and type(result) == "table" then
          cameraModule = result
          step()
        end
      end)
    end
  end
end
updateView = function()
  if view then
    local mobile = touch()
    view.setOptions({
      visible = mobile,
      active = setting("UniversalShiftLockActive") == true,
      scale = setting("ShiftLockButtonScale"),
      vibration = setting("ShiftLockVibration") == true,
      locked = setting("ShiftLockButtonLocked") == true,
      x = setting("ShiftLockButtonX"),
      y = setting("ShiftLockButtonY"),
    })
  end
end
local function startActive(scope)
  local amount = 0
  local settings
  pcall(function()
    settings = UserSettings():GetService("UserGameSettings")
  end)
  local function gameLocked()
    local locked = nativeLock()
    if locked ~= nil then
      return locked
    end
    return settings ~= nil and settings.RotationType == Enum.RotationType.CameraRelative
  end
  local binding = Binding.create(function()
    if supported() then
      return character()
    end
    return nil
  end, function(humanoid)
    local values = { AutoRotate = false }
    local native = nativeController()
    if not native or type(native.SetIsMouseLocked) ~= "function" then
      local camera = workspace.CurrentCamera
      local firstPerson = (camera.CFrame.Position - camera.Focus.Position).Magnitude < 1
      values.CameraOffset = Binding.getOriginal(humanoid, "CameraOffset") + ((firstPerson or gameLocked()) and Vector3.zero or OFFSET * amount)
    end
    return values
  end)
  local heldCamera, previousLock, previousOffset
  local pointerOwned, writing = false, false
  local restoreBehavior
  local function releaseCamera()
    if heldCamera then
      local desired = nativeLock()
      if desired == nil then
        desired = previousLock
      end
      heldCamera:SetIsMouseLocked(desired == true)
      if previousOffset and type(heldCamera.SetMouseLockOffset) == "function" then
        heldCamera:SetMouseLockOffset(previousOffset)
      end
      heldCamera = nil
    end
  end
  local function releasePointer()
    if pointerOwned then
      pointerOwned, writing = false, true
      local native = nativeLock()
      Binding.release(scope, input, "MouseBehavior", native == true and Enum.MouseBehavior.LockCenter or restoreBehavior)
      writing = false
    end
  end
  local function pointer()
    if not supported() or touch() or blocked() then
      releasePointer()
      return
    end
    if not pointerOwned then
      restoreBehavior = input.MouseBehavior
      pointerOwned = true
    end
    writing = true
    Binding.apply(scope, input, "MouseBehavior", Enum.MouseBehavior.LockCenter)
    writing = false
  end
  local function apply(dt)
    local target = setting("UniversalShiftLockActive") == true and 1 or 0
    amount += (target - amount) * (1 - math.exp(-18 * math.max(0, dt or 0) / 2))
    if target == 0 and amount < 0.001 then
      scope.destroy()
      if activation == scope then
        activation = nil
      end
      updateView()
      return
    end
    binding.update()
    local native = supported() and not blocked() and nativeController() or nil
    if native and type(native.SetIsMouseLocked) ~= "function" then
      native = nil
    end
    if native ~= heldCamera then
      releaseCamera()
      if native then
        heldCamera = native
        previousLock = type(native.GetIsMouseLocked) == "function" and native:GetIsMouseLocked() or false
        previousOffset = type(native.GetMouseLockOffset) == "function" and native:GetMouseLockOffset() or nil
      end
    end
    if heldCamera then
      heldCamera:SetIsMouseLocked(true)
      if type(heldCamera.SetMouseLockOffset) == "function" then
        local base = gameLocked() and (previousOffset or OFFSET) or Vector3.zero
        heldCamera:SetMouseLockOffset(base:Lerp(OFFSET, amount))
      end
    end
    if supported() then
      local _, part = character()
      local direction = workspace.CurrentCamera.CFrame.LookVector
      local flat = Vector3.new(direction.X, 0, direction.Z)
      if flat.Magnitude > 0.001 then
        part.CFrame = part.CFrame:Lerp(CFrame.lookAt(part.Position, part.Position + flat), amount)
      end
    end
    pointer()
  end
  local function fail(reason)
    scope.destroy()
    if activation == scope then
      activation = nil
    end
    api.log("ShiftLock", tostring(reason))
    api.config.set("UniversalShiftLockActive", false)
  end
  scope.fail = fail
  step = function(dt)
    local ok, reason = pcall(apply, dt)
    if not ok then
      fail(reason)
    end
  end
  scope.add(binding.restore)
  scope.add(releasePointer)
  scope.add(releaseCamera)
  scope.add(function()
    step = function() end
  end)
  scope.connect(input:GetPropertyChangedSignal("MouseBehavior"), function()
    if pointerOwned and not writing then
      restoreBehavior = input.MouseBehavior
      pointer()
    end
  end)
  Runtime.connectPhysics(scope, step)
  step()
end
step = function() end
refresh = function()
  if not root or not root.alive then
    return
  end
  if setting("UniversalShiftLockEnabled") == true then
    if not enabledScope then
      enabledScope = root.child()
      enabledScope.add(function()
        actions:UnbindAction(ACTION)
        if view then
          view.destroy()
          view = nil
        end
        cameraModule, cameraSource = nil, nil
      end)
      bindKey()
      local owner = enabledScope
      local function maintain()
        discover()
        updateView()
        owner.delay(0.5, maintain)
      end
      maintain()
    end
    if setting("UniversalShiftLockActive") == true then
      if not activation then
        activation = enabledScope.child()
        startActive(activation)
      end
    end
    step()
    updateView()
  elseif enabledScope then
    enabledScope.destroy()
    enabledScope, activation = nil, nil
    if setting("UniversalShiftLockActive") then
      api.config.set("UniversalShiftLockActive", false)
    end
  end
end
function ShiftLock.teardown()
  if root then
    root.destroy()
  end
  root, enabledScope, activation, view, api, Binding, Runtime = nil, nil, nil, nil, nil, nil, nil
  cameraModule, cameraSource = nil, nil
  return true
end
function ShiftLock.setup(gameApi)
  ShiftLock.teardown()
  api = gameApi
  Binding = api.import("universal/property")
  Runtime = api.import("universal/runtime")
  root = Runtime.childScope(api.scope)
  Runtime.observe(api, KEYS, function(changes)
    if enabledScope and changes.ShiftLockKeybind ~= nil then
      bindKey()
    end
    refresh()
  end)
  root.connect(input.LastInputTypeChanged, refresh)
  refresh()
  return true
end
ShiftLock.defaults = {
  UniversalShiftLockEnabled = false,
  UniversalShiftLockActive = false,
  ShiftLockKeybind = Enum.KeyCode.LeftControl,
  ShiftLockVibration = false,
  ShiftLockButtonScale = 1,
  ShiftLockButtonLocked = false,
}
ShiftLock.components = {
  {
    kind = "toggle",
    title = "Shift Lock universal",
    description = "Adiciona um Shift Lock independente do jogo.",
    key = "UniversalShiftLockEnabled",
  },
  { kind = "label", title = "Controles", parentKey = "UniversalShiftLockEnabled", desktopOnly = true },
  {
    kind = "toggle",
    title = "Ativado",
    key = "UniversalShiftLockActive",
    parentKey = "UniversalShiftLockEnabled",
    desktopOnly = true,
  },
  {
    kind = "keybind",
    title = "Tecla do Shift Lock",
    description = "Atalho adicional. O Shift Lock do jogo continua independente.",
    key = "ShiftLockKeybind",
    parentKey = "UniversalShiftLockEnabled",
    desktopOnly = true,
  },
  { kind = "label", title = "Botão no mobile", parentKey = "UniversalShiftLockEnabled", mobileOnly = true },
  {
    kind = "slider",
    title = "Tamanho do botão",
    key = "ShiftLockButtonScale",
    parentKey = "UniversalShiftLockEnabled",
    mobileOnly = true,
    min = 0.5,
    max = 2,
    increment = 0.05,
    valueName = "x",
  },
  {
    kind = "toggle",
    title = "Travar posição",
    description = "Fixa a posição sem desativar o botão.",
    key = "ShiftLockButtonLocked",
    parentKey = "UniversalShiftLockEnabled",
    mobileOnly = true,
  },
  {
    kind = "toggle",
    title = "Vibração",
    description = "Vibra ao ligar e desligar, se o aparelho oferecer suporte.",
    key = "ShiftLockVibration",
    parentKey = "UniversalShiftLockEnabled",
    mobileOnly = true,
  },
}
return ShiftLock
