-- [[ graphics ]]
--!optimize 2

-- state
local Graphics = {}

-- graphics
function Graphics.optimize(token, environment, safeProperty)
  token.propertyOverrides = {}

  -- overrides
  local function setValue(object, property, value)
    local ok, original = pcall(function()
      return object[property]
    end)
    if not ok or original == value then
      return
    end
    local overrides = token.propertyOverrides[object]
    if not overrides then
      overrides = {}
      token.propertyOverrides[object] = overrides
    end
    if overrides[property] == nil then
      overrides[property] = original
    end
    if pcall(function()
      object[property] = value
    end) then
      token.restoreGraphics[#token.restoreGraphics + 1] = function()
        if object[property] == value then
          object[property] = original
        end
      end
    end
  end
  local function setMany(object, values)
    if not object then
      return
    end
    for property, value in pairs(values) do
      setValue(object, property, value)
    end
  end

  -- rendering
  local runService = game:GetService("RunService")
  if pcall(function()
    runService:Set3dRenderingEnabled(false)
  end) then
    token.renderingDisabled = true
    token.restoreGraphics[#token.restoreGraphics + 1] = function()
      runService:Set3dRenderingEnabled(true)
    end
  end
  local lookup = environment()
  local setFpsCap, getFpsCap = lookup("setfpscap"), lookup("getfpscap")
  if setFpsCap then
    local previous
    if getFpsCap then
      local ok, value = pcall(getFpsCap)
      previous = ok and tonumber(value) or nil
    end
    if pcall(setFpsCap, 1000) then
      token.restoreGraphics[#token.restoreGraphics + 1] = function()
        setFpsCap(previous or 60)
      end
    end
  end
  local function settingsService(name)
    local ok, service = pcall(function()
      return game:GetService(name)
    end)
    if ok and service then
      return service
    end
    local settingsFn = lookup("settings")
    if settingsFn then
      local okSettings, userSettings = pcall(settingsFn)
      if okSettings and userSettings then
        local okService, found = pcall(function()
          return userSettings:GetService(name)
        end)
        if okService then
          return found
        end
      end
    end
    return nil
  end
  setMany(settingsService("RenderSettings"), {
    QualityLevel = Enum.QualityLevel.Level01,
    EditQualityLevel = Enum.QualityLevel.Level01,
    MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level01,
    EnableFRM = false,
  })
  setMany(settingsService("UserGameSettings"), {
    SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1,
    MasterVolume = 0,
    VignetteEnabled = false,
    ReducedMotion = true,
  })
  setMany(settingsService("PhysicsSettings"), {
    PhysicsEnvironmentalThrottle = Enum.EnviromentalPhysicsThrottle.Always,
    AllowSleep = true,
  })

  -- scene
  local lighting = game:GetService("Lighting")
  setMany(lighting, {
    GlobalShadows = false,
    EnvironmentDiffuseScale = 0,
    EnvironmentSpecularScale = 0,
    ShadowSoftness = 0,
    FogStart = 0,
    FogEnd = 15,
    Brightness = 0,
    Ambient = Color3.new(0, 0, 0),
    OutdoorAmbient = Color3.new(0, 0, 0),
    ColorShift_Top = Color3.new(0, 0, 0),
    ColorShift_Bottom = Color3.new(0, 0, 0),
    ExposureCompensation = -5,
  })
  local setHidden, getHidden = lookup("sethiddenproperty"), lookup("gethiddenproperty")
  if setHidden and getHidden then
    local ok, technology = pcall(getHidden, lighting, "Technology")
    if ok and technology ~= Enum.Technology.Compatibility and pcall(setHidden, lighting, "Technology", Enum.Technology.Compatibility) then
      token.restoreGraphics[#token.restoreGraphics + 1] = function()
        setHidden(lighting, "Technology", technology)
      end
    end
  end
  for _, effect in ipairs(lighting:GetChildren()) do
    if effect:IsA("PostEffect") or effect:IsA("Clouds") then
      setValue(effect, "Enabled", false)
    elseif effect:IsA("Sky") then
      setMany(effect, { CelestialBodiesShown = false, StarCount = 0, SunAngularSize = 0, MoonAngularSize = 0 })
    elseif effect:IsA("Atmosphere") then
      setMany(effect, { Density = 0, Haze = 0, Glare = 0 })
    end
  end
  local terrain = workspace:FindFirstChildOfClass("Terrain")
  setMany(terrain, {
    Decoration = false,
    GrassLength = 0,
    WaterReflectance = 0,
    WaterTransparency = 1,
    WaterWaveSize = 0,
    WaterWaveSpeed = 0,
  })
  setMany(safeProperty(workspace, "CurrentCamera"), { FieldOfView = 5 })
  local camera = safeProperty(workspace, "CurrentCamera")
  if camera then
    for _, effect in ipairs(camera:GetChildren()) do
      if effect:IsA("PostEffect") then
        setValue(effect, "Enabled", false)
      end
    end
  end
  setMany(game:GetService("SoundService"), { DopplerScale = 0, DistanceFactor = 0 })

  -- suppression
  local disabledClasses = {
    ParticleEmitter = true,
    Trail = true,
    Beam = true,
    Smoke = true,
    Fire = true,
    Sparkles = true,
    PointLight = true,
    SpotLight = true,
    SurfaceLight = true,
    Highlight = true,
    BillboardGui = true,
    SurfaceGui = true,
  }
  token.suppressVisual = function(object, class)
    if disabledClasses[class] then
      setValue(object, "Enabled", false)
    elseif class == "Decal" or class == "Texture" then
      setValue(object, "Transparency", 1)
    elseif class == "Sound" then
      setValue(object, "Volume", 0)
    elseif class == "Humanoid" then
      setMany(object, {
        DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None,
        HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff,
        NameDisplayDistance = 0,
        HealthDisplayDistance = 0,
      })
    elseif class == "MeshPart" or class == "UnionOperation" then
      setValue(object, "RenderFidelity", Enum.RenderFidelity.Performance)
      setValue(object, "CastShadow", false)
      setValue(object, "Reflectance", 0)
    elseif object:IsA("BasePart") then
      setValue(object, "CastShadow", false)
      setValue(object, "Reflectance", 0)
    end
  end
end

-- cleanup
function Graphics.stop(token)
  for _, connection in ipairs(token.connections) do
    pcall(function()
      connection:Disconnect()
    end)
  end
  table.clear(token.connections)
  local current = coroutine.running()
  for worker in pairs(token.workers) do
    if worker ~= current then
      pcall(task.cancel, worker)
    end
  end
  table.clear(token.workers)
  for index = #token.restoreGraphics, 1, -1 do
    pcall(token.restoreGraphics[index])
  end
  table.clear(token.restoreGraphics)
  token.suppressVisual = nil
  token.propertyOverrides = nil
  token.renderingDisabled = nil
end

-- module
return Graphics
