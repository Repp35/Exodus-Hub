-- [[ autojump ]]
--!optimize 2

local AutoJump = {}
local controller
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
  local Runtime = api.import("universal/runtime")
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
    title = "Auto Jump",
    description = "Pula novamente ao tocar o chão.",
    key = "AutoJump",
    default = false,
    shortcutKey = "JumpKeybind",
  },
  {
    kind = "toggle",
    title = "Mini Auto Jump",
    description = "Mostra o botão flutuante de Auto Jump.",
    key = "UniversalAutoJumpMiniVisible",
    default = false,
    parentKey = "AutoJump",
  },
  {
    kind = "slider",
    title = "Tamanho da Mini UI",
    key = "UniversalAutoJumpMiniScale",
    parentKey = "UniversalAutoJumpMiniVisible",
    min = 0.5,
    max = 2,
    increment = 0.05,
    valueName = "x",
  },
  { kind = "toggle", title = "Formato quadrado", key = "UniversalAutoJumpMiniSquare", default = true, parentKey = "UniversalAutoJumpMiniVisible" },
}
return AutoJump
