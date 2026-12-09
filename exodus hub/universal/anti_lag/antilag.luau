-- [[ shared anti lag: lowest graphics, no visual effects, reversible properties ]]
--!optimize 2
-- @modules antilag
local AntiLag = {}
local controller, enabled = nil, false
local records, entries, cursor = {}, {}, 0
local CONFIG = {
  schema = { AntiLagEnabled = "boolean" },
  defaults = { AntiLagEnabled = false },
  legacy = {
    "AntiLagDistanceCull",
    "AntiLagRenderDistance",
    "AntiLagKeepNear",
    "AntiLagSimplifyFar",
    "AntiLagRemoveEffects",
    "AntiLagFlatMaterials",
    "AntiLagLowestGraphics",
    "AntiLagRemoveTextures",
  },
}
local function remove(object)
  local entry = entries[object]
  if not entry then
    return
  end
  if entry.connection then
    entry.connection:Disconnect()
  end
  entry.binding.restore()
  local last = records[#records]
  records[entry.index], last.index = last, entry.index
  records[#records], entries[object] = nil, nil
end
local function stop()
  enabled = false
  while #records > 0 do
    remove(records[#records].object)
  end
  cursor = 0
end
function AntiLag.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  stop()
  return true
end
function AntiLag.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function AntiLag.getStatus() return { enabled = enabled, busy = false, instances = #records } end
function AntiLag.setup(deps)
  AntiLag.teardown()
  local world, lighting, graphics = deps.Utils.getWorkspace(), game:GetService("Lighting"), nil
  pcall(function() graphics = UserSettings():GetService("UserGameSettings") end)
  local invisible = NumberSequence.new(1)
  local effectFolders = { Effects = true, VFX = true, VisualEffects = true, ClientEffects = true, LocalEffects = true, ParticleEffects = true }
  local function values(object)
    if object == graphics then
      return { SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1 }
    end
    if object == lighting then
      return { GlobalShadows = false }
    end
    if object:IsA("ParticleEmitter") then
      return { Enabled = false, Lifetime = NumberRange.new(0), Transparency = invisible }
    end
    if object:IsA("Trail") or object:IsA("Beam") then
      return { Enabled = false, Transparency = invisible }
    end
    if object:IsA("Highlight") then
      return { FillTransparency = 1, OutlineTransparency = 1 }
    end
    if object:IsA("Explosion") or object:IsA("ForceField") then
      return { Visible = false }
    end
    if object:IsA("Atmosphere") then
      return { Density = 0, Haze = 0, Glare = 0 }
    end
    if object:IsA("Sky") then
      return { CelestialBodiesShown = false, StarCount = 0 }
    end
    if object:IsA("Smoke") then
      return { Enabled = false, Opacity = 0 }
    end
    if object:IsA("Fire") or object:IsA("Sparkles") or object:IsA("PostEffect") or object:IsA("Light") or object:IsA("Clouds") then
      return { Enabled = false }
    end
    if object:IsA("Terrain") then
      return { WaterWaveSize = 0, WaterWaveSpeed = 0, WaterReflectance = 0 }
    end
    if object:IsA("BasePart") then
      local ancestor = object
      while ancestor and ancestor ~= world do
        if effectFolders[ancestor.Name] or ancestor:GetAttribute("VFX") == true then
          return { CastShadow = false, LocalTransparencyModifier = 1 }
        end
        ancestor = ancestor.Parent
      end
      return { CastShadow = false }
    end
  end
  local function add(object, deferred)
    if (not object.Parent and object ~= graphics) or entries[object] then
      return
    end
    local desired = values(object)
    if not desired then
      return
    end
    local binding = deps.Binding.create(function() return (object == graphics or object.Parent) and object or nil end, function() return desired end)
    local entry = { object = object, binding = binding, index = #records + 1 }
    entries[object], records[entry.index] = entry, entry
    if not deferred or not object:IsA("BasePart") then
      binding.update()
    end
    if object:IsA("ParticleEmitter") or object:IsA("Trail") then
      object:Clear()
    end
    if desired.CastShadow == nil or desired.LocalTransparencyModifier ~= nil then
      entry.connection = object.Changed:Connect(function(key)
        if enabled and desired[key] ~= nil then
          pcall(binding.update)
        end
      end)
    end
  end
  controller = deps.Controller.create(deps.Utils, deps.Lifetime, {
    key = "AntiLagEnabled",
    start = function(scope)
      enabled = true
      for _, root in ipairs({ world, lighting }) do
        scope.connect(root.DescendantAdded, add)
        scope.connect(root.DescendantRemoving, remove)
        for _, object in ipairs(root:GetDescendants()) do
          add(object, true)
        end
      end
      add(lighting)
      if graphics then
        add(graphics)
      end
      deps.Controller.connectPhysics(scope, function()
        local deadline = os.clock() + 0.001
        for _ = 1, math.min(64, #records) do
          if #records == 0 or os.clock() >= deadline then
            break
          end
          cursor = cursor % #records + 1
          records[cursor].binding.update()
        end
      end)
    end,
    stop = stop,
  })
  return controller.sync()
end
AntiLag.__config = CONFIG
AntiLag.__contract = {
  provides = { "setup", "teardown", "setEnabled", "getStatus" },
  requires = { Utils = "utils", Lifetime = "lifetime", Controller = "universalcontroller", Binding = "propertybinding" },
  requiresMethods = {
    Utils = { "getWorkspace", "getConfigValue", "setConfig", "observeConfig", "trackGlobal", "untrackGlobal", "recordError" },
    Lifetime = { "scope" },
    Controller = { "create", "connectPhysics" },
    Binding = { "create" },
  },
}
return AntiLag
