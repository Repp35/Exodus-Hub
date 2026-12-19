-- [[ walk_speed ]]
--!optimize 2

-- state
local Speed = {}
local controller, binding

-- control
function Speed.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function Speed.setValue(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setValue(value)
end
function Speed.teardown()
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
function Speed.setup(api)
  Speed.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local Binding = api.import("universal/shared/property_binding")
  binding = Binding.character(api, function(humanoid)
    local value = math.clamp(tonumber(api.config.get("UniversalSpeed")) or 16, 0, 200)
    return { WalkSpeed = value }
  end)
  controller = Runtime.controller(api, {
    key = "UniversalSpeedEnabled",
    valueKey = "UniversalSpeed",
    min = 0,
    max = 200,
    start = function(scope)
      Runtime.connectPhysics(scope, binding.update)
    end,
    stop = binding.restore,
    update = binding.update,
  })
  return controller.sync()
end

-- interface
Speed.defaults = { UniversalSpeedEnabled = false, UniversalSpeed = 16, SpeedKeybind = Enum.KeyCode.Unknown }
Speed.resolveDefaults = function(player)
  local character = player and player.Character
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  local value = humanoid and humanoid.WalkSpeed or game:GetService("StarterPlayer").CharacterWalkSpeed
  return { UniversalSpeed = type(value) == "number" and value or 16 }
end
Speed.components = {
  {
    kind = "toggle",
    title = "Velocidade ao andar",
    key = "UniversalSpeedEnabled",
    default = false,
    desktopExpanded = true,
    shortcutKey = "SpeedKeybind",
  },
  {
    kind = "scroll",
    title = "Velocidade (studs/s)",
    key = "UniversalSpeed",
    parentKey = "UniversalSpeedEnabled",
    min = 0,
    max = 200,
    increment = 1,
    valueName = "studs/s",
  },
}

-- module
return Speed
