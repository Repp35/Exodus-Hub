-- [[ auto_jump ]]
--!optimize 2

-- state
local AutoJump = {}
local controller

-- control
function AutoJump.sync()
  return controller and controller.sync() or false
end
function AutoJump.setEnabled(value)
  return controller and controller.setEnabled(value) or false
end
function AutoJump.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  return true
end
function AutoJump.setup(api)
  AutoJump.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local function jump()
    local player = api.player
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 or humanoid.Sit or humanoid.PlatformStand or humanoid.FloorMaterial == Enum.Material.Air then
      return
    end
    if humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
      humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
    end
  end
  controller = Runtime.controller(api, {
    key = "AutoJump",
    start = function(scope)
      Runtime.connectPhysics(scope, jump)
    end,
    update = jump,
  })
  return controller.sync()
end

-- interface
AutoJump.defaults = {
  AutoJump = false,
  JumpKeybind = Enum.KeyCode.J,
  UniversalAutoJumpMiniVisible = false,
  UniversalAutoJumpMiniScale = 1,
  UniversalAutoJumpMiniSquare = true,
}
AutoJump.components = {
  {
    kind = "toggle",
    title = "Pular automaticamente",
    description = "Pula de novo ao tocar o chão.",
    key = "AutoJump",
    default = false,
    shortcutKey = "JumpKeybind",
  },
  {
    kind = "toggle",
    title = "Mini UI Pular automaticamente",
    description = "Mostra o botão flutuante desta função.",
    key = "UniversalAutoJumpMiniVisible",
    default = false,
    sectionChild = true,
    mobileOnly = true,
  },
  {
    kind = "slider",
    title = "Tamanho da Mini UI",
    key = "UniversalAutoJumpMiniScale",
    parentKey = "UniversalAutoJumpMiniVisible",
    mobileOnly = true,
    min = 0.5,
    max = 2,
    increment = 0.05,
    valueName = "x",
  },
  {
    kind = "toggle",
    title = "Formato quadrado",
    key = "UniversalAutoJumpMiniSquare",
    default = true,
    parentKey = "UniversalAutoJumpMiniVisible",
    mobileOnly = true,
  },
}

-- module
return AutoJump
