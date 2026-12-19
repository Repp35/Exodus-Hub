-- [[ fullbright ]]
--!optimize 2

-- state
local Fullbright = {}
local controller, binding
local Lighting = game:GetService("Lighting")

-- control
function Fullbright.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function Fullbright.teardown()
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
function Fullbright.setup(api)
  Fullbright.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local Binding = api.import("universal/shared/property_binding")
  local values = {
    Brightness = 2,
    ClockTime = 14,
    Ambient = Color3.fromRGB(255, 255, 255),
    OutdoorAmbient = Color3.fromRGB(255, 255, 255),
    GlobalShadows = false,
    ExposureCompensation = 0,
  }
  binding = Binding.create(function()
    return Lighting
  end, function()
    return values
  end)
  controller = Runtime.controller(api, {
    key = "UniversalFullbright",
    start = function(scope)
      Runtime.connectPhysics(scope, binding.update)
    end,
    stop = binding.restore,
    update = binding.update,
  })
  return controller.sync()
end

-- interface
Fullbright.defaults = { UniversalFullbright = false }
Fullbright.components = {
  { kind = "toggle", title = "Iluminar cenário (Fullbright)", description = "Clareia áreas escuras.", key = "UniversalFullbright", default = false },
}

-- module
return Fullbright
