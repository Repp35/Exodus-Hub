-- [[ no_fog ]]
--!optimize 2

-- state
local NoFog = {}
local controller, binding
local Lighting = game:GetService("Lighting")

-- control
function NoFog.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end

-- lifecycle
function NoFog.teardown()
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
function NoFog.setup(api)
  NoFog.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local Binding = api.import("universal/shared/property_binding")
  local fogValues = { FogStart = 0, FogEnd = 1000000 }
  local atmosphereValues = { Density = 0, Haze = 0 }
  binding = Binding.create(function()
    return Lighting
  end, function()
    return fogValues
  end)
  controller = Runtime.controller(api, {
    key = "UniversalNoFog",
    start = function(scope)
      -- atmosphere
      local atmospheres = {}
      local function remove(object)
        local entry = atmospheres[object]
        if entry then
          entry.restore()
          atmospheres[object] = nil
        end
      end
      local function add(object)
        if not object:IsA("Atmosphere") or atmospheres[object] then
          return
        end
        local entry = Binding.create(function()
          return object.Parent == Lighting and object or nil
        end, function()
          return atmosphereValues
        end)
        atmospheres[object] = entry
        entry.update()
      end
      scope.add(function()
        for _, entry in pairs(atmospheres) do
          entry.restore()
        end
        table.clear(atmospheres)
      end)
      scope.connect(Lighting.ChildAdded, add)
      scope.connect(Lighting.ChildRemoved, remove)
      for _, object in ipairs(Lighting:GetChildren()) do
        add(object)
      end
      Runtime.connectPhysics(scope, function()
        binding.update()
        for _, entry in pairs(atmospheres) do
          entry.update()
        end
      end)
    end,
    stop = binding.restore,
    update = binding.update,
  })
  return controller.sync()
end

-- interface
NoFog.defaults = { UniversalNoFog = false }
NoFog.components = {
  { kind = "toggle", title = "Remover neblina", description = "Enxerga mais longe, sem neblina.", key = "UniversalNoFog", default = false },
}

return NoFog
