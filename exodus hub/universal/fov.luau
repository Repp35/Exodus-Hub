-- [[ fov ]]
--!optimize 2
-- @modules fov

local FOV = {}
local controller, binding, preferenceConnection, initialFOV
local Workspace = game:GetService("Workspace")
local CONFIG = {
  schema = { UniversalFOVEnabled = "boolean", UniversalFOV = "rate", UniversalFOVCustomized = "boolean" },
  defaults = { UniversalFOVEnabled = false, UniversalFOVCustomized = false },
  resolveDefaults = function()
    local camera = Workspace.CurrentCamera
    initialFOV = camera and camera.FieldOfView or 70
    return { UniversalFOV = initialFOV }
  end,
}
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
function FOV.teardown()
  if preferenceConnection then
    preferenceConnection:Disconnect()
    preferenceConnection = nil
  end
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
function FOV.setup(deps)
  FOV.teardown()
  local utils = deps.Utils
  if utils.getConfigValue("UniversalFOVCustomized") ~= true then
    utils.setConfig({ UniversalFOV = initialFOV or (Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView) or 70 })
  end
  preferenceConnection = utils.observeConfig(function(changes)
    if changes.UniversalFOV ~= nil and changes.UniversalFOVCustomized == nil then
      utils.setConfig({ UniversalFOVCustomized = true })
    end
  end)
  local values = {}
  binding = deps.Binding.create(function() return Workspace.CurrentCamera end, function()
    values.FieldOfView = math.clamp(tonumber(utils.getConfigValue("UniversalFOV")) or 70, 1, 120)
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
  controller = deps.Controller.create(utils, deps.Lifetime, {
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
      deps.Controller.connectPhysics(scope, apply)
      deps.Controller.connectRender(scope, apply)
      watchCamera()
    end,
    stop = binding.restore,
    update = apply,
  })
  return controller.sync()
end
FOV.__config = CONFIG
FOV.__contract = {
  requires = { Utils = "utils", Lifetime = "lifetime", Controller = "universalcontroller", Binding = "propertybinding" },
  requiresMethods = {
    Utils = { "getConfigValue", "setConfig", "observeConfig", "getLocalPlayer", "trackGlobal", "untrackGlobal", "recordError" },
    Lifetime = { "scope" },
    Controller = { "create", "connectPhysics", "connectRender" },
    Binding = { "create" },
  },
  provides = { "setup", "teardown", "setEnabled", "setValue" },
}
return FOV
