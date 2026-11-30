-- [[ mcpcontrols ]]
--!optimize 2
local Controls = {}
local utils, options, bridge, player, input, gui, run, actions
local scope, activation, playerSource, playerAPI, movement, cameraInput, controller, menus
local movementBlocked, originalBlocked
local owner, lastSpeed, lastErrorAt = nil, nil, -math.huge
local movementScripts = { VoxelAirMovement = true, VoxelLavaMovement = true }

Controls.__config = {
  schema = { MCFreeControls = "boolean" },
  defaults = { MCFreeControls = true },
}
local function enabled() return utils and utils.isActive() and utils.getConfigValue("MCFreeControls") == true end
local function typing() return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen end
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
      -- Free only movement. Combat and menu consumers retain their native gates.
      local caller = debug.info(2, "f")
      local ok, environment = pcall(getfenv, caller)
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
  if gui.TouchControlsEnabled == false then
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
  -- These names come from the game's settings and inventory controllers.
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
function Controls.recover()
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
  local closeInventory = bridge.get("open")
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
function Controls.teardown()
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
function Controls.setup(deps)
  Controls.teardown()
  utils, options, bridge = deps.Utils, deps.Options, deps.Bridge
  player = utils.getLocalPlayer()
  input, gui, run, actions =
    game:GetService("UserInputService"), game:GetService("GuiService"), game:GetService("RunService"), game:GetService("ContextActionService")
  scope, activation = deps.Lifetime.scope(), { alive = true }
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
    safe(function() discover(token) end)
    if token.alive then
      local character = live()
      if enabled() and character and character ~= repairedCharacter then
        safe(Controls.recover)
        repairedCharacter = character
      end
      lifetime.delay(0.5, maintain)
    end
  end
  lifetime.defer(maintain)
  local binding = "ExodusMCPControls_" .. tostring(token)
  lifetime.add(function() run:UnbindFromRenderStep(binding) end)
  run:BindToRenderStep(binding, Enum.RenderPriority.Input.Value - 1, function()
    if not enabled() or typing() or not live() then
      return
    end
    safe(function()
      releaseBindings(false)
      ensureInputs()
      local _, human = live()
      ensureCamera(human)
    end)
  end)
  lifetime.connect(run.PreSimulation, function()
    if enabled() and not typing() then
      safe(ensureCharacter)
    end
  end)
  lifetime.add(utils.observeConfig(function(changes)
    if changes.MCFreeControls == true then
      safe(Controls.recover)
    end
  end))
  return true
end
Controls.__contract = {
  provides = { "setup", "teardown", "recover", "moving" },
  requires = { Utils = "utils", Options = "options", Bridge = "mcpbridge", Lifetime = "lifetime" },
  requiresMethods = {
    Utils = { "getLocalPlayer", "getConfigValue", "isActive", "recordError", "observeConfig" },
    Options = { "isEnabled" },
    Bridge = { "get" },
    Lifetime = { "scope" },
  },
}
return Controls
