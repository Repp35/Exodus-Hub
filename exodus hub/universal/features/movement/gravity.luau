-- [[ gravity ]]
--!optimize 2

-- state
local Gravity = {}
local controller, binding
local Workspace = game:GetService("Workspace")

-- control
function Gravity.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function Gravity.setValue(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setValue(value)
end
function Gravity.teardown()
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
function Gravity.setup(api)
  Gravity.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local Binding = api.import("universal/shared/property_binding")
  local values = {}
  binding = Binding.create(function()
    return Workspace
  end, function()
    values.Gravity = math.clamp(tonumber(api.config.get("UniversalGravity")) or 196.2, 0, 400)
    return values
  end)
  controller = Runtime.controller(api, {
    key = "UniversalGravityEnabled",
    valueKey = "UniversalGravity",
    min = 0,
    max = 400,
    start = function(scope)
      Runtime.connectPhysics(scope, binding.update)
    end,
    stop = binding.restore,
    update = binding.update,
  })
  return controller.sync()
end

-- interface
Gravity.defaults = { UniversalGravityEnabled = false, UniversalGravity = 196.2, GravityKeybind = Enum.KeyCode.Unknown }
Gravity.resolveDefaults = function()
  return { UniversalGravity = Workspace.Gravity or 196.2 }
end
Gravity.components = {
  {
    kind = "toggle",
    title = "Gravidade",
    description = "Valores menores deixam a queda mais lenta.",
    key = "UniversalGravityEnabled",
    default = false,
    shortcutKey = "GravityKeybind",
  },
  {
    kind = "scroll",
    title = "Intensidade (studs/s²)",
    key = "UniversalGravity",
    parentKey = "UniversalGravityEnabled",
    min = 0,
    max = 400,
    increment = 1,
    valueName = "studs/s²",
  },
}

-- module
return Gravity
