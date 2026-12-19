-- [[ controls ]]
--!optimize 2

-- state
local Controls = {}
local Env = import("core/system/env")
local utils, options, client, player, input, gui, run, actions
local scope, activation, playerSource, playerAPI, movement, cameraInput, controller, menus
local movementBlocked, originalBlocked
local owner, lastSpeed, lastErrorAt = nil, nil, -math.huge
local movementScripts = { VoxelAirMovement = true, VoxelLavaMovement = true }
local collisionModule, collisionOriginal, collisionReplacement, collisionToken
local teardownNoclip, setupNoclip

-- checks
local function enabled()
  return utils and utils.isActive()
end
local function typing()
  return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen or gui.SelectedObject ~= nil
end
local function live()
  local character = player and player.Character
  local human = character and character:FindFirstChildOfClass("Humanoid")
  local root = character and character:FindFirstChild("HumanoidRootPart")
  if human and root and human.Health > 0 then
    return character, human, root
  end
end
local function report(reason)
  if os.clock() - lastErrorAt >= 5 then
    lastErrorAt = os.clock()
    utils.recordError("mcpvp.controls", tostring(reason))
  end
end
local function library(source)
  if not source then
    return nil
  end
  local ok, value = pcall(require, source)
  return ok and type(value) == "table" and value or nil
end

-- blocker
local function restoreBlocker()
  if controller and controller.IsBlocked == movementBlocked then
    controller.IsBlocked = originalBlocked
  end
  movementBlocked, originalBlocked = nil, nil
end
local function bindBlocker(value, token)
  if controller == value and movementBlocked and controller.IsBlocked == movementBlocked then
    return
  end
  restoreBlocker()
  controller = value
  if not controller or type(controller.IsBlocked) ~= "function" then
    return
  end
  local original = controller.IsBlocked
  originalBlocked = original
  movementBlocked = function(...)
    if token.alive and enabled() and not typing() then
      local caller = debug.info(2, "f")
      local ok, environment = pcall(Env.get("getfenv") or function()
        return nil
      end, caller)
      local source = ok and environment and environment.script
      if typeof(source) == "Instance" and source.Parent == player:FindFirstChild("PlayerScripts") and movementScripts[source.Name] then
        return false
      end
    end
    return original(...)
  end
  controller.IsBlocked = movementBlocked
end
local function discover(token)
  local scripts = player:FindFirstChild("PlayerScripts")
  local source = scripts and scripts:FindFirstChild("PlayerModule")
  local api = source and (source == playerSource and playerAPI or library(source))
  local move = source and library(source:FindFirstChild("ControlModule"))
  if api and type(api.GetControls) == "function" then
    local ok, value = pcall(api.GetControls, api)
    if ok and type(value) == "table" then
      move = value
    end
  end
  local camera = source and source:FindFirstChild("CameraModule")
  local cameraAPI = camera and library(camera:FindFirstChild("CameraInput"))
  local storage = game:GetService("ReplicatedStorage")
  local native = library(storage:FindFirstChild("ControllerInput"))
  local manager = library(storage:FindFirstChild("MenuManager"))
  if not token.alive then
    return
  end
  playerSource, playerAPI, movement, cameraInput, menus = source, api, move, cameraAPI, manager
  bindBlocker(native, token)
end

-- inputs
local function ensureInputs()
  local modern = playerAPI and playerAPI.ControlModule
  if type(modern) == "table" and modern.Enabled == false then
    modern.Enabled = true
  end
  if movement and (movement.controlsEnabled == false or movement.activeController and movement.activeController.enabled == false) then
    if modern then
      movement.controlsEnabled = true
      if type(movement.UpdateActiveControlModuleEnabled) == "function" then
        movement:UpdateActiveControlModuleEnabled()
      end
    elseif type(movement.Enable) == "function" then
      movement:Enable(true)
    end
  end
  if input.TouchEnabled and gui.TouchControlsEnabled == false then
    gui.TouchControlsEnabled = true
  end
  local contexts = player:FindFirstChild("InputContexts") or playerSource and playerSource:FindFirstChild("InputContexts")
  if contexts then
    for _, name in ipairs({ "CharacterContext", "CameraContext" }) do
      local context = contexts:FindFirstChild(name)
      if context then
        if context.Enabled == false then
          context.Enabled = true
        end
        for _, action in ipairs(context:GetChildren()) do
          if action:IsA("InputAction") and action.Enabled == false then
            action.Enabled = true
          end
        end
      end
    end
  end
  if
    cameraInput
    and type(cameraInput.getInputEnabled) == "function"
    and type(cameraInput.setInputEnabled) == "function"
    and not cameraInput.getInputEnabled()
  then
    cameraInput.setInputEnabled(true)
  end
  if input.MouseDeltaSensitivity == 0 then
    input.MouseDeltaSensitivity = 1
  end
end
local function settingsOpen()
  local playerGui = player:FindFirstChildOfClass("PlayerGui")
  local settings = playerGui and playerGui:FindFirstChild("PlayerSettingsUI")
  return settings and settings.Enabled == true, settings
end
local function inventoryOpen()
  local playerGui = player:FindFirstChildOfClass("PlayerGui")
  local hud = playerGui and playerGui:FindFirstChild("VoxelPackHUD")
  local panel = hud and hud:FindFirstChild("Inventory", true)
  if not hud or not hud.Enabled or not panel then
    return false
  end
  local ancestor = panel
  while ancestor and ancestor ~= hud do
    if ancestor:IsA("GuiObject") and not ancestor.Visible then
      return false
    end
    ancestor = ancestor.Parent
  end
  return ancestor == hud
end
local function releaseBindings(force)
  actions:UnbindAction("SettingsFreezeMovement")
  if force or not settingsOpen() then
    actions:UnbindAction("SettingsCapture")
    actions:UnbindAction("SettingsFOVArrows")
    run:UnbindFromRenderStep("SettingsCursor")
    if player:GetAttribute("SettingsOpen") == true then
      player:SetAttribute("SettingsOpen", false)
    end
  end
  if force or not inventoryOpen() then
    actions:UnbindAction("InventoryController")
    run:UnbindFromRenderStep("PillarsInventoryMouse")
    if player:GetAttribute("MenuOpen") == true then
      player:SetAttribute("MenuOpen", nil)
    end
  end
end

-- movement
function Controls.moving()
  if not input or typing() then
    return false
  end
  for _, key in ipairs({
    Enum.KeyCode.W,
    Enum.KeyCode.A,
    Enum.KeyCode.S,
    Enum.KeyCode.D,
    Enum.KeyCode.Up,
    Enum.KeyCode.Down,
    Enum.KeyCode.Left,
    Enum.KeyCode.Right,
  }) do
    if input:IsKeyDown(key) then
      return true
    end
  end
  if movement and type(movement.GetMoveVector) == "function" then
    local ok, vector = pcall(movement.GetMoveVector, movement)
    if ok and typeof(vector) == "Vector3" and vector.Magnitude > 0.05 then
      return true
    end
  end
  local contexts = player:FindFirstChild("InputContexts") or playerSource and playerSource:FindFirstChild("InputContexts")
  local context = contexts and contexts:FindFirstChild("CharacterContext")
  local move = context and context:FindFirstChild("MoveAction")
  if move and move:IsA("InputAction") then
    local vector = move:GetState()
    return (typeof(vector) == "Vector2" or typeof(vector) == "Vector3") and vector.Magnitude > 0.05
  end
  return false
end
local function ensureCharacter()
  local character, human, root = live()
  if not character then
    return false
  end
  if owner ~= character then
    owner, lastSpeed = character, nil
  end
  if root.Anchored then
    root.Anchored = false
  end
  if player:GetAttribute("DuelFrozen") == true then
    player:SetAttribute("DuelFrozen", false)
  end
  if character:GetAttribute("DuelFrozen") == true then
    character:SetAttribute("DuelFrozen", false)
  end
  if not options.isEnabled("UniversalFly") then
    human.PlatformStand, human.Sit = false, false
    if human.WalkSpeed > 0 then
      lastSpeed = human.WalkSpeed
    else
      human.WalkSpeed = lastSpeed or game:GetService("StarterPlayer").CharacterWalkSpeed
    end
    local state = human:GetState()
    if state == Enum.HumanoidStateType.PlatformStanding or state == Enum.HumanoidStateType.Physics or state == Enum.HumanoidStateType.Seated then
      human:SetStateEnabled(Enum.HumanoidStateType.Running, true)
      human:ChangeState(Enum.HumanoidStateType.Running)
    end
  end
  return true, human
end
local function ensureCamera(human)
  local camera = workspace.CurrentCamera
  if not camera then
    return
  end
  if camera.CameraType ~= Enum.CameraType.Custom then
    camera.CameraType = Enum.CameraType.Custom
  end
  if camera.CameraSubject ~= human then
    camera.CameraSubject = human
  end
end

-- recover
local function recover()
  if not utils or not utils.isActive() then
    return false, "Controles indisponíveis"
  end
  if controller and type(controller.CancelTouchActions) == "function" then
    pcall(controller.CancelTouchActions)
  end
  if menus and type(menus.CloseAll) == "function" then
    pcall(menus.CloseAll)
  end
  local _, settings = settingsOpen()
  local close = settings and settings:FindFirstChild("OpenSettings")
  if close and close:IsA("BindableEvent") then
    pcall(close.Fire, close, false)
  end
  local closeInventory = client.get("open")
  if closeInventory then
    pcall(closeInventory, false)
  end
  releaseBindings(true)
  player:SetAttribute("MenuOpen", nil)
  for _, name in ipairs({
    "DuelFrozen",
    "DuelMenuOpen",
    "SettingsOpen",
    "UpgradeShopOpen",
    "RobuxShopOpen",
    "CosmeticsOpen",
    "CosmeticCrateOpen",
    "DailyRewardsOpen",
  }) do
    if player:GetAttribute(name) == true then
      player:SetAttribute(name, false)
    end
  end
  gui.SelectedObject = nil
  ensureInputs()
  local alive, human = ensureCharacter()
  if alive then
    ensureCamera(human)
  end
  input.MouseBehavior = Enum.MouseBehavior.Default
  return true
end

-- noclip
teardownNoclip = function()
  if collisionToken then
    collisionToken.alive = false
    collisionToken = nil
  end
  if collisionModule and collisionModule.Resolve == collisionReplacement then
    pcall(function()
      collisionModule.Resolve = collisionOriginal
    end)
  end
  collisionModule, collisionOriginal, collisionReplacement = nil, nil, nil
  return true
end
setupNoclip = function(context)
  teardownNoclip()
  local source = game:GetService("ReplicatedStorage"):FindFirstChild("VoxelBlockCollision")
  if not source then
    return true
  end
  local ok, module = pcall(require, source)
  if not ok or type(module) ~= "table" or type(module.Resolve) ~= "function" then
    return true
  end
  local player = game:GetService("Players").LocalPlayer
  collisionModule, collisionOriginal = module, module.Resolve
  local resolve = collisionOriginal
  local token = { alive = true }
  collisionToken = token
  collisionReplacement = function(position, movement, ...)
    if not token.alive then
      return resolve(position, movement, ...)
    end
    local model = player and player.Character
    local root = model and model:FindFirstChild("HumanoidRootPart")
    if context.noclip.isEnabled() and root and typeof(position) == "Vector3" and typeof(movement) == "Vector3" and (position - root.Position).Magnitude < 1 then
      return movement, { x = false, y = false, z = false, grounded = false }
    end
    return resolve(position, movement, ...)
  end
  local installed = pcall(function()
    collisionModule.Resolve = collisionReplacement
  end)
  if not installed then
    utils.recordError("MCPvP.Noclip", "O controlador nativo de colisão não permite adaptação neste executor.")
    teardownNoclip()
  end
  return true
end

-- lifecycle
function Controls.teardown()
  teardownNoclip()
  if activation then
    activation.alive = false
    activation = nil
  end
  if scope then
    scope.destroy()
    scope = nil
  end
  restoreBlocker()
  playerSource, playerAPI, movement, cameraInput, controller, menus, owner, lastSpeed = nil, nil, nil, nil, nil, nil, nil, nil
  return true
end
function Controls.setup(api, context)
  Controls.teardown()
  utils, options, client = context.utils, context.options, api.import("games/mcpvp/native/native_functions")
  player = utils.getLocalPlayer()
  input, gui, run, actions =
    game:GetService("UserInputService"), game:GetService("GuiService"), game:GetService("RunService"), game:GetService("ContextActionService")
  scope, activation = context.lifetime.scope(), { alive = true }
  setupNoclip(context)
  local lifetime, token = scope, activation
  local repairedCharacter
  local function safe(callback)
    local ok, reason = pcall(callback)
    if not ok then
      report(reason)
    end
  end
  local function maintain()
    if not token.alive then
      return
    end
    safe(function()
      discover(token)
    end)
    if token.alive then
      local character = live()
      if enabled() and character and character ~= repairedCharacter then
        safe(recover)
        repairedCharacter = character
      end
      lifetime.delay(0.5, maintain)
    end
  end
  lifetime.defer(maintain)
  local binding = "ExodusMCPControls_" .. tostring(token)
  lifetime.add(function()
    run:UnbindFromRenderStep(binding)
  end)
  run:BindToRenderStep(binding, Enum.RenderPriority.Input.Value - 1, function()
    if not enabled() or typing() or not live() then
      return
    end
    safe(function()
      releaseBindings(false)
      ensureInputs()
    end)
  end)
  lifetime.connect(run.PreSimulation, function()
    if enabled() and not typing() then
      safe(ensureCharacter)
    end
  end)
  return true
end

-- module
return Controls
