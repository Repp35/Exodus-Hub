-- [[ jump_power ]]
--!optimize 2

-- state
local JumpPower = {}
local controller, binding

-- control
function JumpPower.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function JumpPower.setValue(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setValue(value)
end
function JumpPower.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  if binding then
    binding.restore()
    binding = nil
  end
  return true
end
function JumpPower.setup(api)
  JumpPower.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local Binding = api.import("universal/shared/property_binding")
  binding = Binding.character(api, function(humanoid, originals)
    local value = math.clamp(tonumber(api.config.get("UniversalJumpPower")) or 50, 0, 300)
    local usePower = originals.UseJumpPower
    if usePower == nil then
      usePower = humanoid.UseJumpPower
    end
    if usePower then
      return { JumpPower = value }
    end
    local gravity = game:GetService("Workspace").Gravity
    if gravity <= 0 then
      return { UseJumpPower = true, JumpPower = value }
    end
    return { JumpHeight = value * value / (2 * gravity) }
  end)
  controller = Runtime.controller(api, {
    key = "UniversalJumpPowerEnabled",
    valueKey = "UniversalJumpPower",
    min = 0,
    max = 300,
    start = function(scope)
      Runtime.connectPhysics(scope, binding.update)
    end,
    stop = binding.restore,
    update = binding.update,
  })
  return controller.sync()
end

-- interface
JumpPower.defaults = { UniversalJumpPowerEnabled = false, UniversalJumpPower = 50, JumpPowerKeybind = Enum.KeyCode.Unknown }
JumpPower.resolveDefaults = function(player)
  local character = player and player.Character
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  local workspace = game:GetService("Workspace")
  local starter = game:GetService("StarterPlayer")
  local power = humanoid and humanoid.JumpPower or starter.CharacterJumpPower
  local usePower = humanoid and humanoid.UseJumpPower
  if not humanoid then
    usePower = starter.CharacterUseJumpPower
  end
  if usePower == false then
    local height = humanoid and humanoid.JumpHeight or starter.CharacterJumpHeight
    power = math.sqrt(math.max(0, 2 * workspace.Gravity * height))
  end
  return { UniversalJumpPower = type(power) == "number" and power or 50 }
end
JumpPower.components = {
  {
    kind = "toggle",
    title = "Força do pulo",
    key = "UniversalJumpPowerEnabled",
    default = false,
    shortcutKey = "JumpPowerKeybind",
  },
  {
    kind = "scroll",
    title = "Força",
    key = "UniversalJumpPower",
    parentKey = "UniversalJumpPowerEnabled",
    min = 0,
    max = 300,
    increment = 1,
  },
}

-- module
return JumpPower
