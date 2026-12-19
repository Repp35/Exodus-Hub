-- [[ field_of_view ]]
--!optimize 2

-- state
local FOV = {}
local controller, binding, initialFOV
local Workspace = game:GetService("Workspace")

-- control
function FOV.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function FOV.setValue(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setValue(value)
end

-- lifecycle
function FOV.teardown()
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
function FOV.setup(api)
  FOV.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local Binding = api.import("universal/shared/property_binding")
  if api.config.get("UniversalFOVCustomized") ~= true then
    api.config.set("UniversalFOV", initialFOV or (Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView) or 70)
  end
  Runtime.observe(api, { "UniversalFOV" }, function()
    api.config.set("UniversalFOVCustomized", true)
  end)
  local values = {}
  binding = Binding.create(function()
    return Workspace.CurrentCamera
  end, function()
    values.FieldOfView = math.clamp(tonumber(api.config.get("UniversalFOV")) or 70, 1, 120)
    return values
  end)
  local applying = false
  local function apply()
    if applying then
      return
    end
    applying = true
    local ok, reason = pcall(binding.update)
    applying = false
    if not ok then
      error(reason, 0)
    end
  end
  controller = Runtime.controller(api, {
    key = "UniversalFOVEnabled",
    valueKey = "UniversalFOV",
    min = 1,
    max = 120,
    start = function(scope)
      local propertyConnection
      local function watchCamera()
        if propertyConnection then
          scope.remove(propertyConnection)
          propertyConnection = nil
        end
        local camera = Workspace.CurrentCamera
        if camera then
          propertyConnection = scope.connect(camera:GetPropertyChangedSignal("FieldOfView"), apply)
        end
        apply()
      end
      scope.connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), watchCamera)
      Runtime.connectPhysics(scope, apply)
      Runtime.connectRender(scope, apply)
      watchCamera()
    end,
    stop = binding.restore,
    update = apply,
  })
  return controller.sync()
end

-- interface
FOV.defaults = { UniversalFOVEnabled = false, UniversalFOV = 70, UniversalFOVCustomized = false }
FOV.resolveDefaults = function()
  local camera = Workspace.CurrentCamera
  initialFOV = camera and camera.FieldOfView or 70
  return { UniversalFOV = initialFOV }
end
FOV.components = {
  { kind = "toggle", title = "Campo de visão (FOV)", description = "Quanto do cenário aparece na tela.", key = "UniversalFOVEnabled", default = false },
  {
    kind = "scroll",
    title = "Ângulo (°)",
    key = "UniversalFOV",
    parentKey = "UniversalFOVEnabled",
    min = 1,
    max = 120,
    increment = 1,
    valueName = "°",
  },
}

-- module
return FOV
