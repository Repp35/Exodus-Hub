-- [[ dumper ]]
--!optimize 2

-- Full client dump: every instance replicated to the client is catalogued
-- once, organized by type, and identical scripts are extracted only once.
-- Server-only instances and script sources are not replicated, so they can
-- only be reported as unavailable; everything the client can see is saved.

local Dumper = {}
local api
local activeToken
local status = { running = false, total = 0, processed = 0, saved = 0, failed = 0, bytecode = 0, unavailable = 0, duplicates = 0 }
local CONFIG = { PREFIX = "SrcDump", API_TIMEOUT = 10 }
local SCRIPT_CLASSES = { Script = true, LocalScript = true, ModuleScript = true }
local REMOTE_CLASSES = {
  RemoteEvent = true,
  RemoteFunction = true,
  UnreliableRemoteEvent = true,
  BindableEvent = true,
  BindableFunction = true,
}
local GUI_CLASSES = { ScreenGui = true, SurfaceGui = true, BillboardGui = true }
local MODEL_CLASSES = { Model = true, Tool = true, Accessory = true }
-- Engine/executor containers are not part of the game.
local EXCLUDED_SERVICES = {
  CoreGui = true,
  CorePackages = true,
  CoreScriptSyncService = true,
  RobloxPluginGuiService = true,
  PluginGuiService = true,
  Selection = true,
  ScriptService = true,
}
local SERVICE_NAMES = {
  "Workspace",
  "Players",
  "Lighting",
  "MaterialService",
  "ReplicatedFirst",
  "ReplicatedStorage",
  "ServerScriptService",
  "ServerStorage",
  "StarterGui",
  "StarterPack",
  "StarterPlayer",
  "Teams",
  "SoundService",
  "TextChatService",
  "Chat",
  "LocalizationService",
  "TestService",
  "CollectionService",
  "ContextActionService",
  "ContentProvider",
  "Debris",
  "GuiService",
  "HttpService",
  "InsertService",
  "JointsService",
  "LogService",
  "MarketplaceService",
  "NetworkClient",
  "PathfindingService",
  "PhysicsService",
  "ProximityPromptService",
  "RunService",
  "ScriptContext",
  "SocialService",
  "Stats",
  "TeleportService",
  "TweenService",
  "UserInputService",
  "VoiceChatService",
  "VRService",
  "AvatarEditorService",
  "BadgeService",
  "HapticService",
  "PolicyService",
}
-- Properties probed once per class, then read for every instance of that
-- class. Reading a missing property errors, so the probe result is cached
-- and the per-instance cost stays proportional to the real property count.
local PROPERTY_NAMES = {
  "Archivable",
  "Enabled",
  "Disabled",
  "RunContext",
  "Value",
  "Anchored",
  "CanCollide",
  "CanQuery",
  "CanTouch",
  "CastShadow",
  "Massless",
  "Transparency",
  "Reflectance",
  "Color",
  "Material",
  "MaterialVariant",
  "Size",
  "Position",
  "Orientation",
  "CFrame",
  "Velocity",
  "RotVelocity",
  "Shape",
  "MeshId",
  "TextureID",
  "TextureId",
  "DoubleSided",
  "Scale",
  "Offset",
  "MeshType",
  "VertexColor",
  "Texture",
  "Color3",
  "Face",
  "StudsPerTileU",
  "StudsPerTileV",
  "ColorMap",
  "MetalnessMap",
  "NormalMap",
  "RoughnessMap",
  "AlphaMode",
  "Image",
  "HoverImage",
  "PressedImage",
  "ImageColor3",
  "ImageTransparency",
  "ImageRectOffset",
  "ImageRectSize",
  "ScaleType",
  "SliceCenter",
  "SliceScale",
  "TileSize",
  "ResampleMode",
  "Text",
  "PlaceholderText",
  "Font",
  "FontFace",
  "TextSize",
  "TextColor3",
  "TextTransparency",
  "TextStrokeColor3",
  "TextStrokeTransparency",
  "TextScaled",
  "TextWrapped",
  "TextXAlignment",
  "TextYAlignment",
  "RichText",
  "LineHeight",
  "MaxVisibleGraphemes",
  "AnchorPoint",
  "BackgroundColor3",
  "BackgroundTransparency",
  "BorderColor3",
  "BorderSizePixel",
  "BorderMode",
  "LayoutOrder",
  "Visible",
  "ZIndex",
  "Rotation",
  "ClipsDescendants",
  "Active",
  "Selectable",
  "AutoButtonColor",
  "Modal",
  "DisplayOrder",
  "IgnoreGuiInset",
  "ResetOnSpawn",
  "ZIndexBehavior",
  "AlwaysOnTop",
  "LightInfluence",
  "MaxDistance",
  "PixelsPerStud",
  "SizingMode",
  "StudsOffset",
  "StudsOffsetWorldSpace",
  "ExtentsOffset",
  "ExtentsOffsetWorldSpace",
  "CanvasSize",
  "CanvasPosition",
  "ScrollBarThickness",
  "ScrollingEnabled",
  "AutomaticCanvasSize",
  "Padding",
  "FillDirection",
  "HorizontalAlignment",
  "VerticalAlignment",
  "SortOrder",
  "CellSize",
  "CellPadding",
  "FillDirectionMaxCells",
  "CornerRadius",
  "Thickness",
  "ApplyStrokeMode",
  "LineJoinMode",
  "AspectRatio",
  "DominantAxis",
  "AspectType",
  "MaxSize",
  "MinSize",
  "FlexMode",
  "GrowRatio",
  "ShrinkRatio",
  "Health",
  "MaxHealth",
  "WalkSpeed",
  "JumpPower",
  "JumpHeight",
  "HipHeight",
  "RigType",
  "DisplayName",
  "DisplayDistanceType",
  "HealthDisplayDistance",
  "NameDisplayDistance",
  "AutoJumpEnabled",
  "AutoRotate",
  "Sit",
  "PlatformStand",
  "Grip",
  "GripPos",
  "GripForward",
  "GripRight",
  "GripUp",
  "RequiresHandle",
  "CanBeDropped",
  "ToolTip",
  "ManualActivationOnly",
  "SoundId",
  "Volume",
  "PlaybackSpeed",
  "Looped",
  "Playing",
  "TimePosition",
  "TimeLength",
  "RollOffMode",
  "RollOffMinDistance",
  "RollOffMaxDistance",
  "EmitterSize",
  "AnimationId",
  "Priority",
  "Weight",
  "Speed",
  "LoopedAnimation",
  "Rate",
  "Lifetime",
  "SpreadAngle",
  "EmissionDirection",
  "Drag",
  "Acceleration",
  "Brightness",
  "Range",
  "Angle",
  "Shadows",
  "AngleX",
  "AngleY",
  "Width0",
  "Width1",
  "CurveSize0",
  "CurveSize1",
  "Segments",
  "Attachment0",
  "Attachment1",
  "Part0",
  "Part1",
  "C0",
  "C1",
  "Length",
  "Stiffness",
  "Damping",
  "MaxForce",
  "MaxTorque",
  "Responsiveness",
  "AngularVelocity",
  "MaxAngularVelocity",
  "LinearVelocity",
  "RelativeTo",
  "VelocityConstraintMode",
  "Ambient",
  "OutdoorAmbient",
  "ClockTime",
  "GeographicLatitude",
  "FogColor",
  "FogStart",
  "FogEnd",
  "GlobalShadows",
  "ShadowSoftness",
  "EnvironmentDiffuseScale",
  "EnvironmentSpecularScale",
  "ExposureCompensation",
  "SkyboxBk",
  "SkyboxDn",
  "SkyboxFt",
  "SkyboxLf",
  "SkyboxRt",
  "SkyboxUp",
  "CelestialBodiesShown",
  "MoonAngularSize",
  "MoonTextureId",
  "SunAngularSize",
  "SunTextureId",
  "StarCount",
  "Density",
  "Haze",
  "Glare",
  "OffsetDensity",
  "Cover",
  "CloudColor",
  "ShirtTemplate",
  "PantsTemplate",
  "Graphic",
  "HeadColor",
  "TorsoColor",
  "LeftArmColor",
  "RightArmColor",
  "LeftLegColor",
  "RightLegColor",
  "BodyPart",
  "OverlayTextureId",
  "BaseTextureId",
  "MeshPartId",
  "Puffiness",
  "ActionText",
  "ObjectText",
  "HoldDuration",
  "MaxActivationDistance",
  "RequiresLineOfSight",
  "KeyboardKeyCode",
  "GamepadKeyCode",
  "ClickablePrompt",
  "TeamColor",
  "Neutral",
  "AllowTeamChangeOnTouch",
  "Duration",
  "RespawnLocation",
  "MaxPlayers",
  "PreferredPlayers",
  "Gravity",
  "FallenPartsDestroyHeight",
  "FieldOfView",
  "CameraType",
  "CameraSubject",
  "HeadScale",
  "BodyTypeScale",
  "ProportionScale",
  "WidthScale",
  "HeightScale",
  "DepthScale",
  "UsePartColor",
  "CollisionGroup",
  "CustomPhysicalProperties",
  "RootPriority",
  "EnableFluidForces",
  "AudioCanHear",
  "IsLoaded",
  "StreamingEnabled",
  "PrimaryPart",
  "Adornee",
  "Part",
  "RootPart",
  "Character",
  "Team",
  "LocalPlayer",
  "CurrentCamera",
  "UserId",
  "AccountAge",
  "MembershipType",
  "CameraMode",
  "AssemblyLinearVelocity",
  "AssemblyAngularVelocity",
  "PivotOffset",
  "WorldPivot",
  "ModelStreamingMode",
  "LevelOfDetail",
  "Transform",
  "Axis",
  "SecondaryAxis",
  "WorldPosition",
  "WorldCFrame",
  "WorldAxis",
  "WorldOrientation",
  "EasingDirection",
  "EasingStyle",
  "MaskWeight",
  "TextureLength",
  "TextureMode",
  "TextureSpeed",
  "LightEmission",
  "FaceCamera",
  "SecondaryColor",
  "Heat",
  "TintColor",
  "Contrast",
  "Saturation",
  "FarIntensity",
  "FocusDistance",
  "InFocusRadius",
  "NearIntensity",
  "Spread",
  "Decay",
  "MaterialColors",
  "WaterColor",
  "WaterTransparency",
  "WaterWaveSize",
  "WaterWaveSpeed",
  "WaterReflectance",
  "Decoration",
  "Video",
  "GroupColor3",
  "GroupTransparency",
  "BorderStrokePosition",
  "MaxTextSize",
  "MinTextSize",
  "ClearTextOnFocus",
  "MultiLine",
  "TextEditable",
  "Style",
  "Selected",
  "HairAccessory",
  "HatAccessory",
  "FaceAccessory",
  "NeckAccessory",
  "ShouldersAccessory",
  "FrontAccessory",
  "BackAccessory",
  "WaistAccessory",
  "Shirt",
  "Pants",
  "GraphicTShirt",
  "Head",
  "Torso",
  "LeftArm",
  "RightArm",
  "LeftLeg",
  "RightLeg",
  "ClimbAnimation",
  "FallAnimation",
  "IdleAnimation",
  "JumpAnimation",
  "RunAnimation",
  "SwimAnimation",
  "WalkAnimation",
  "MoodAnimation",
}
local ASSET_PROPERTIES = {
  AnimationId = "animation",
  SoundId = "audio",
  MeshId = "mesh",
  MeshPartId = "mesh",
  TextureID = "image",
  TextureId = "image",
  Texture = "image",
  Image = "image",
  HoverImage = "image",
  PressedImage = "image",
  ColorMap = "image",
  MetalnessMap = "image",
  NormalMap = "image",
  RoughnessMap = "image",
  SkyboxBk = "skybox",
  SkyboxDn = "skybox",
  SkyboxFt = "skybox",
  SkyboxLf = "skybox",
  SkyboxRt = "skybox",
  SkyboxUp = "skybox",
  MoonTextureId = "image",
  SunTextureId = "image",
  ShirtTemplate = "clothing",
  PantsTemplate = "clothing",
  Graphic = "clothing",
  OverlayTextureId = "image",
  BaseTextureId = "image",
  Video = "video",
  HairAccessory = "accessory",
  HatAccessory = "accessory",
  FaceAccessory = "accessory",
  NeckAccessory = "accessory",
  ShouldersAccessory = "accessory",
  FrontAccessory = "accessory",
  BackAccessory = "accessory",
  WaistAccessory = "accessory",
  Shirt = "clothing",
  Pants = "clothing",
  GraphicTShirt = "clothing",
  Head = "body",
  Torso = "body",
  LeftArm = "body",
  RightArm = "body",
  LeftLeg = "body",
  RightLeg = "body",
  Face = "face",
  ClimbAnimation = "animation",
  FallAnimation = "animation",
  IdleAnimation = "animation",
  JumpAnimation = "animation",
  RunAnimation = "animation",
  SwimAnimation = "animation",
  WalkAnimation = "animation",
  MoodAnimation = "animation",
}

local function emit(callbacks, name, ...)
  local callback = callbacks and callbacks[name]
  if type(callback) == "function" then
    pcall(callback, ...)
  end
end
local function line(value)
  return tostring(value):gsub("[\r\n]", " ")
end
local function safeProperty(object, key, fallback)
  local ok, value = pcall(function()
    return object[key]
  end)
  if ok and value ~= nil then
    return value
  end
  return fallback
end
local function objectPath(object)
  local ok, value = pcall(function()
    return object:GetFullName()
  end)
  return ok and value or tostring(safeProperty(object, "Name", "Unnamed"))
end
local function filename(value)
  local result = tostring(value):gsub("[^%w%._%-]", "_"):gsub("_+", "_"):sub(1, 80)
  return result ~= "" and result ~= "." and result ~= ".." and result or "unnamed"
end
local function environment()
  return function(name)
    local value = api and api.env.get(name)
    if type(value) == "function" then
      return value
    end
    value = _G[name]
    return type(value) == "function" and value or nil
  end
end
-- Work per frame, workers and flush sizes grow with the game instead of
-- using one fixed pace that is slow for large games and rude for small ones.
local function makePlan(instances, scripts)
  local scale = math.max(instances, scripts * 4)
  -- Workers grow with the amount of work: 500 scripts do not need a huge
  -- pool (scheduling would cost more than it saves), 40k instances do.
  local concurrency
  if scripts <= 500 then
    concurrency = 16
  elseif scripts <= 2000 then
    concurrency = 48
  elseif scripts <= 5000 then
    concurrency = 128
  else
    concurrency = 256
  end
  local structureWorkers
  if instances <= 1000 then
    structureWorkers = 4
  elseif instances <= 6000 then
    structureWorkers = 16
  elseif instances <= 20000 then
    structureWorkers = 32
  else
    structureWorkers = 64
  end
  -- Batch = items claimed and processed in one go between checkpoints.
  -- Sized so the whole job is a few hundred batches at any scale: small
  -- games get small batches, large games swallow thousands at a time.
  local batch = math.clamp(math.ceil(instances / 100), 32, 2048)
  local scriptBatch = math.clamp(math.ceil(scripts / 200), 2, 64)
  return {
    concurrency = concurrency,
    structureWorkers = structureWorkers,
    batch = batch,
    scriptBatch = scriptBatch,
    -- Work budget between frame yields. Large dumps run long stretches
    -- instead of spending most of the time waiting for the next frame.
    frameBudget = scale > 60000 and 0.05 or scale > 20000 and 0.033 or scale > 6000 and 0.016 or scale > 1000 and 0.008 or 0.004,
    checkEvery = batch,
    progressEvery = batch,
    flushBytes = scale > 20000 and 4194304 or scale > 6000 and 1048576 or 262144,
    maxNestedNodes = scale > 60000 and 30000 or 20000,
  }
end
local function checkpoint(token)
  if token.cancelled then
    error("Dump canceled", 0)
  end
  token.checks = (token.checks or 0) + 1
  local plan = token.plan
  if token.checks % (plan and plan.checkEvery or 128) ~= 0 then
    return
  end
  if os.clock() >= token.nextYield then
    if token.renderingDisabled then
      pcall(function()
        game:GetService("RunService"):Set3dRenderingEnabled(false)
      end)
    end
    task.wait()
    token.nextYield = os.clock() + (plan and plan.frameBudget or 0.004)
    if token.cancelled then
      error("Dump canceled", 0)
    end
  end
end
local function timedCall(token, fn, ...)
  if token.cancelled then
    return false, "Dump canceled"
  end
  local arguments = table.pack(...)
  local done, success, result = false, false, nil
  local worker = task.defer(function()
    success, result = pcall(fn, table.unpack(arguments, 1, arguments.n))
    done = true
  end)
  token.workers[worker] = true
  local deadline = os.clock() + CONFIG.API_TIMEOUT
  while not done and not token.cancelled and os.clock() < deadline do
    task.wait(0.01)
  end
  token.workers[worker] = nil
  if not done then
    pcall(task.cancel, worker)
    return false, token.cancelled and "Dump canceled" or "API timed out"
  end
  return success, result
end
-- Two independent 32-bit hashes plus length identify identical content
-- without keeping every script in memory.
local function hashContent(content)
  local h1, h2 = 2166136261, 5381
  for index = 1, #content do
    local byte = string.byte(content, index)
    h1 = bit32.bxor(h1, byte)
    -- FNV prime 16777619 = bits 24, 8, 7, 4, 1, 0; shifts avoid the
    -- precision loss a direct double multiplication would cause.
    h1 = bit32.band(bit32.lshift(h1, 24) + bit32.lshift(h1, 8) + bit32.lshift(h1, 7) + bit32.lshift(h1, 4) + bit32.lshift(h1, 1) + h1, 0xffffffff)
    h2 = (h2 * 33 + byte) % 4294967296
  end
  if h1 < 0 then
    h1 += 4294967296
  end
  return ("%08x%08x"):format(h1, h2), #content
end
-- Extreme optimization: squeeze every drop of CPU/GPU for the dump.
-- 3D rendering off, FPS cap unlocked (frame yields return immediately),
-- lowest quality settings, shadows/lights/particles/world UI/sounds
-- suppressed, terrain and lighting flattened. Every mutated property
-- records its original in token.propertyOverrides, and readProperties
-- reports the original, so the dump still describes the real game.
-- Everything is restored when the dump stops, for any reason.
local function optimizeGraphics(token)
  token.propertyOverrides = {}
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

  -- The big one: no 3D rendering at all during the dump.
  local runService = game:GetService("RunService")
  if pcall(function()
    runService:Set3dRenderingEnabled(false)
  end) then
    token.renderingDisabled = true
    token.restoreGraphics[#token.restoreGraphics + 1] = function()
      runService:Set3dRenderingEnabled(true)
    end
  end
  -- Unlock the FPS cap so checkpoint yields come back immediately instead
  -- of waiting out a 60 FPS frame between work stretches.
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
  -- Lowest client quality settings, wherever the executor exposes them.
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

  -- Lighting flattened; hidden Technology forced to Compatibility when the
  -- executor can, which removes the modern shadow/lighting pipeline.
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

  -- Terrain, camera and workspace-level costs.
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

  -- Per-instance suppression, applied as discovery catalogs each object:
  -- no shadow casting, no lights/particles/trails, no world UI, no decals,
  -- no sound, cheapest mesh fidelity, no name/health billboards.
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
local function stopResources(token)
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
local function makeSave(token)
  local lookup = environment()
  local isfolder, makefolder, writefile = lookup("isfolder"), lookup("makefolder"), lookup("writefile")
  local folders = {}
  local function ensureFolder(directory)
    local current = ""
    for part in directory:gmatch("[^/]+") do
      current = current == "" and part or current .. "/" .. part
      while folders[current] == false do
        if token.cancelled then
          return false, "Dump canceled"
        end
        task.wait()
      end
      if token.cancelled then
        return false, "Dump canceled"
      end
      if not folders[current] then
        -- Reserve the folder before a filesystem API can yield. Every
        -- worker shares this cache and writes to the same directory tree.
        folders[current] = false
        local ok, exists = false, false
        if type(isfolder) == "function" then
          ok, exists = pcall(isfolder, current)
        end
        if not ok or not exists then
          local made, reason = pcall(makefolder, current)
          if not made then
            folders[current] = nil
            return false, tostring(reason)
          end
        end
        folders[current] = true
      end
    end
    return true
  end
  local function save(path, content)
    local directory = path:match("^(.*)/[^/]+$")
    if not directory then
      return false, "Invalid output path"
    end
    local ready, reason = ensureFolder(directory)
    if not ready then
      return false, reason
    end
    if token.cancelled then
      return false, "Dump canceled"
    end
    local ok, result = pcall(writefile, path, content)
    if ok then
      token.filesWritten = (token.filesWritten or 0) + 1
      token.bytesWritten = (token.bytesWritten or 0) + #content
    end
    return ok, result
  end
  return save, ensureFolder
end
-- Streams large indexes in scaled chunks when appendfile exists; without
-- it the same chunks are buffered and written once at close.
local function makeStream(token, save, appendFile, path)
  local parts, buffered, started, closed = {}, 0, false, false
  local stream = {}
  local function flush(final)
    if buffered == 0 and (started or not final) then
      return true
    end
    local content = table.concat(parts)
    table.clear(parts)
    buffered = 0
    if not started then
      started = true
      return save(path, content)
    end
    if appendFile then
      local ok, reason = pcall(appendFile, path, content)
      if ok then
        token.bytesWritten = (token.bytesWritten or 0) + #content
      end
      return ok, reason
    end
    return true
  end
  function stream.write(chunk)
    if closed then
      return false, "Stream closed"
    end
    parts[#parts + 1] = chunk
    buffered += #chunk
    if appendFile and buffered >= token.plan.flushBytes then
      return flush(false)
    end
    return true
  end
  function stream.close()
    closed = true
    return flush(true)
  end
  return stream
end
local function nextFolder(name)
  local isfolder = environment()("isfolder")
  local base = CONFIG.PREFIX .. "_" .. filename(name)
  if type(isfolder) ~= "function" then
    return base .. "_" .. tostring(os.time()) .. "_" .. tostring(math.floor(os.clock() * 1000))
  end
  local index = 1
  while isfolder(base .. "_" .. index) do
    index += 1
  end
  return base .. "_" .. index
end
local function originalGameName(token, lookup)
  local ok, result = timedCall(token, function()
    local url = "https://games.roblox.com/v1/games?universeIds=" .. tostring(game.GameId)
    local request = lookup("request") or lookup("http_request")
    local body
    if request then
      local received, response = pcall(request, { Url = url, Method = "GET", Timeout = CONFIG.API_TIMEOUT })
      if received and type(response) == "table" and response.StatusCode == 200 and type(response.Body) == "string" then
        body = response.Body
      end
    end
    if not body then
      body = game:HttpGet(url)
    end
    local payload = game:GetService("HttpService"):JSONDecode(body)
    for _, info in ipairs(payload.data or {}) do
      if info.id == game.GameId then
        local name = type(info.sourceName) == "string" and info.sourceName:match("%S") and info.sourceName or info.name
        if type(name) == "string" and name:match("%S") then
          return name
        end
      end
    end
    error("Original game name unavailable")
  end)
  -- A numeric fallback stays stable when metadata is unavailable in the executor.
  return ok and result or "Place_" .. tostring(game.PlaceId)
end

local serializeValue
serializeValue = function(value, ids, depth)
  local kind = typeof(value)
  if kind == "nil" or kind == "boolean" or kind == "string" then
    return value
  end
  if kind == "number" then
    return value == value and value ~= math.huge and value ~= -math.huge and value or tostring(value)
  end
  if kind == "EnumItem" then
    return { __type = "EnumItem", enum = tostring(value.EnumType), name = value.Name, value = value.Value }
  end
  if kind == "Vector3" or kind == "Vector3int16" then
    return { __type = kind, x = value.X, y = value.Y, z = value.Z }
  end
  if kind == "Vector2" or kind == "Vector2int16" then
    return { __type = kind, x = value.X, y = value.Y }
  end
  if kind == "CFrame" then
    return { __type = "CFrame", components = { value:GetComponents() } }
  end
  if kind == "Color3" then
    return { __type = "Color3", r = value.R, g = value.G, b = value.B }
  end
  if kind == "BrickColor" then
    return { __type = "BrickColor", name = value.Name, number = value.Number }
  end
  if kind == "UDim" then
    return { __type = "UDim", scale = value.Scale, offset = value.Offset }
  end
  if kind == "UDim2" then
    return {
      __type = "UDim2",
      x = { scale = value.X.Scale, offset = value.X.Offset },
      y = { scale = value.Y.Scale, offset = value.Y.Offset },
    }
  end
  if kind == "Rect" then
    return {
      __type = "Rect",
      min = { x = value.Min.X, y = value.Min.Y },
      max = { x = value.Max.X, y = value.Max.Y },
    }
  end
  if kind == "NumberRange" then
    return { __type = "NumberRange", min = value.Min, max = value.Max }
  end
  if kind == "NumberSequence" or kind == "ColorSequence" then
    local keypoints = {}
    for _, keypoint in ipairs(value.Keypoints) do
      keypoints[#keypoints + 1] = {
        time = keypoint.Time,
        value = serializeValue(keypoint.Value, ids, depth + 1),
        envelope = safeProperty(keypoint, "Envelope"),
      }
    end
    return { __type = kind, keypoints = keypoints }
  end
  if kind == "Font" then
    return {
      __type = "Font",
      family = safeProperty(value, "Family"),
      weight = serializeValue(safeProperty(value, "Weight"), ids, depth + 1),
      style = serializeValue(safeProperty(value, "Style"), ids, depth + 1),
    }
  end
  if kind == "PhysicalProperties" then
    return {
      __type = "PhysicalProperties",
      density = value.Density,
      friction = value.Friction,
      elasticity = value.Elasticity,
      frictionWeight = value.FrictionWeight,
      elasticityWeight = value.ElasticityWeight,
    }
  end
  if kind == "Instance" then
    return { __type = "InstanceRef", id = ids[value], path = objectPath(value) }
  end
  if kind == "buffer" then
    local ok, size = pcall(function()
      return buffer.len(value)
    end)
    return { __type = "buffer", bytes = ok and size or nil }
  end
  if kind == "table" then
    if depth >= 4 then
      return { __type = "table", truncated = true }
    end
    local result, count = {}, 0
    for key, item in pairs(value) do
      count += 1
      if count > 200 then
        result.__truncated = true
        break
      end
      result[tostring(key)] = serializeValue(item, ids, depth + 1)
    end
    return result
  end
  return { __type = kind, value = tostring(value) }
end

local function run(token)
  local lookup = environment()
  if type(lookup("writefile")) ~= "function" or type(lookup("makefolder")) ~= "function" then
    error("writefile and makefolder are required", 0)
  end
  local save, ensureFolder = makeSave(token)
  local appendFile = lookup("appendfile")
  local callbacks = token.callbacks
  local http = game:GetService("HttpService")
  local errors = {}
  local function recordError(message)
    if #errors < 5000 then
      errors[#errors + 1] = line(message)
    end
  end
  local function requiredSave(path, content)
    local ok, reason = save(path, content)
    if not ok then
      error("Cannot save " .. path .. ": " .. tostring(reason), 0)
    end
  end
  local gameName = originalGameName(token, lookup)
  local base = nextFolder(gameName)
  token.status.folder = base
  local ready, folderError = ensureFolder(base)
  if not ready then
    error("Cannot create " .. base .. ": " .. tostring(folderError), 0)
  end

  -- Discovery: every service the client has, every descendant, plus the
  -- executor views (nil instances, loaded modules, running scripts).
  local catalog, candidates, ids = {}, {}, {}
  token.plan = makePlan(0, 0)
  token.nextYield = os.clock()
  local observing = true
  local excludedCache = {}
  local function isExcluded(object)
    local cached = excludedCache[object]
    if cached ~= nil then
      return cached
    end
    local chain, current, excluded = {}, object, false
    while current and current ~= game do
      if excludedCache[current] ~= nil then
        excluded = excludedCache[current]
        break
      end
      chain[#chain + 1] = current
      local parent = safeProperty(current, "Parent")
      if parent == game and EXCLUDED_SERVICES[safeProperty(current, "Name", "")] then
        excluded = true
        break
      end
      current = parent
    end
    for _, node in ipairs(chain) do
      excludedCache[node] = excluded
    end
    return excluded
  end
  local function add(object, origin)
    if typeof(object) ~= "Instance" or ids[object] or token.cancelled then
      return false
    end
    if origin == "DescendantAdded" and not observing then
      return false
    end
    if object ~= game and isExcluded(object) then
      return false
    end
    local item = {
      instance = object,
      id = #catalog + 1,
      origin = origin,
      class = safeProperty(object, "ClassName", "Unknown"),
      name = safeProperty(object, "Name", "Unnamed"),
      parent = safeProperty(object, "Parent"),
      path = objectPath(object),
    }
    catalog[#catalog + 1], ids[object] = item, item.id
    if #catalog % 2048 == 0 then
      token.plan = makePlan(#catalog, #candidates)
    end
    if token.suppressVisual then
      token.suppressVisual(object, item.class)
    end
    if SCRIPT_CLASSES[item.class] then
      candidates[#candidates + 1] = item
    end
    return true
  end
  local listening, connection = pcall(function()
    return game.DescendantAdded:Connect(function(object)
      add(object, "DescendantAdded")
    end)
  end)
  if listening then
    token.connections[#token.connections + 1] = connection
  end
  emit(callbacks, "onStatus", "Collecting client instances...")
  add(game, "game")
  local roots, rootSeen = {}, {}
  local function addRoot(root)
    if root and not rootSeen[root] and not EXCLUDED_SERVICES[safeProperty(root, "Name", "")] then
      rootSeen[root] = true
      roots[#roots + 1] = root
    end
  end
  local okChildren, gameChildren = pcall(function()
    return game:GetChildren()
  end)
  if okChildren then
    for _, child in ipairs(gameChildren) do
      addRoot(child)
    end
  end
  for _, name in ipairs(SERVICE_NAMES) do
    local ok, service = pcall(function()
      return game:GetService(name)
    end)
    if ok then
      addRoot(service)
    end
  end
  local function collectDescendants()
    local added = 0
    for _, root in ipairs(roots) do
      if add(root, "service") then
        added += 1
      end
      local ok, descendants = pcall(function()
        return root:GetDescendants()
      end)
      if ok then
        for _, object in ipairs(descendants) do
          if add(object, "service descendants") then
            added += 1
          end
          checkpoint(token)
        end
      else
        recordError("[DISCOVERY] " .. objectPath(root) .. ": " .. line(descendants))
      end
    end
    return added
  end
  local function collectExecutorViews()
    local added = 0
    for _, name in ipairs({ "getinstances", "getnilinstances", "getscripts", "getrunningscripts", "getloadedmodules" }) do
      local api = lookup(name)
      if api then
        local found, objects = timedCall(token, api)
        if found and type(objects) == "table" then
          for _, object in pairs(objects) do
            if add(object, name) then
              added += 1
            end
            checkpoint(token)
          end
        else
          recordError("[DISCOVERY] " .. name .. ": " .. line(objects))
        end
      else
        recordError("[DISCOVERY] " .. name .. ": unavailable")
      end
    end
    return added
  end
  collectDescendants()
  if token.collectExecutorViews then
    collectExecutorViews()
  end
  -- Settle passes catch maps/UI still replicating when the dump starts;
  -- the pass count is bounded so a busy game cannot extend it forever.
  for _ = 1, 3 do
    task.wait(0.25)
    checkpoint(token)
    local added = collectDescendants()
    if added == 0 then
      break
    end
    if token.collectExecutorViews then
      collectExecutorViews()
    end
  end
  observing = false
  for _, event in ipairs(token.connections) do
    event:Disconnect()
  end
  table.clear(token.connections)
  -- Ancestors and detached subtrees the executor only exposed partially.
  local cursor = 1
  while cursor <= #catalog do
    local item = catalog[cursor]
    if item.parent and not ids[item.parent] then
      add(item.parent, "ancestor")
    end
    cursor += 1
    checkpoint(token)
  end
  local detachedRoots = {}
  for _, item in ipairs(catalog) do
    if not item.parent and item.instance ~= game then
      detachedRoots[#detachedRoots + 1] = item
    end
  end
  for _, item in ipairs(detachedRoots) do
    local read, children = pcall(function()
      return item.instance:GetDescendants()
    end)
    if read then
      for _, child in ipairs(children) do
        add(child, "detached subtree")
        checkpoint(token)
      end
    end
  end

  token.plan = makePlan(#catalog, #candidates)
  token.nextYield = os.clock()
  emit(
    callbacks,
    "onStatus",
    ("Found %d instances and %d scripts. Plan: %d script workers, %d structure workers, batches of %d/%d."):format(
      #catalog,
      #candidates,
      token.plan.concurrency,
      token.plan.structureWorkers,
      token.plan.batch,
      token.plan.scriptBatch
    )
  )

  -- Indexes shared by every organized output below.
  local children, classCounts = {}, {}
  for _, item in ipairs(catalog) do
    classCounts[item.class] = (classCounts[item.class] or 0) + 1
    local parentId = item.parent and ids[item.parent]
    item.parentId = parentId
    if parentId then
      local siblings = children[parentId] or {}
      children[parentId] = siblings
      siblings[#siblings + 1] = item
    end
  end
  local tagsById = {}
  local collection = game:GetService("CollectionService")
  local okTags, allTags = pcall(function()
    return collection:GetAllTags()
  end)
  if okTags and type(allTags) == "table" then
    for _, tag in ipairs(allTags) do
      local okTagged, tagged = pcall(function()
        return collection:GetTagged(tag)
      end)
      if okTagged and type(tagged) == "table" then
        for _, object in ipairs(tagged) do
          local id = ids[object]
          if id then
            local tags = tagsById[id] or {}
            tagsById[id] = tags
            tags[#tags + 1] = tag
          end
        end
      end
      checkpoint(token)
    end
  end

  local getProperties = lookup("getproperties")
  local propertyCache = {}
  local assets, assetOrder = {}, {}
  local function recordAsset(property, value, item)
    if type(value) ~= "string" or value == "" then
      return
    end
    local kind = ASSET_PROPERTIES[property]
    if not kind then
      return
    end
    local assetId = value:match("rbxassetid://(%d+)") or value:match("^%d+$")
    local key = assetId and ("id:" .. assetId) or ("url:" .. value)
    local asset = assets[key]
    if not asset then
      asset = { id = assetId and tonumber(assetId) or nil, url = value, kinds = {}, references = {} }
      assets[key] = asset
      assetOrder[#assetOrder + 1] = asset
    end
    asset.kinds[kind] = true
    asset.references[#asset.references + 1] = item.id
  end
  local function readProperties(item, recordAssets)
    local names = propertyCache[item.class]
    local provided
    if not names then
      names = {}
      if getProperties then
        local ok, result = pcall(getProperties, item.instance)
        if ok and type(result) == "table" then
          provided = result
          for key, value in pairs(result) do
            local name = type(key) == "string" and key or type(value) == "string" and value or nil
            if name and name ~= "Parent" and name ~= "Source" and name ~= "Name" and name ~= "ClassName" then
              names[#names + 1] = name
            end
          end
        end
      end
      if #names == 0 then
        for _, name in ipairs(PROPERTY_NAMES) do
          local ok, value = pcall(function()
            return item.instance[name]
          end)
          if ok and typeof(value) ~= "RBXScriptSignal" and typeof(value) ~= "function" then
            names[#names + 1] = name
          end
        end
      end
      table.sort(names)
      propertyCache[item.class] = names
    end
    local properties = {}
    local overrides = token.propertyOverrides and token.propertyOverrides[item.instance]
    for _, name in ipairs(names) do
      local value
      if overrides and overrides[name] ~= nil then
        value = overrides[name]
      elseif provided and provided[name] ~= nil then
        value = provided[name]
      else
        local ok, read = pcall(function()
          return item.instance[name]
        end)
        if ok then
          value = read
        end
      end
      if value ~= nil and typeof(value) ~= "RBXScriptSignal" and typeof(value) ~= "function" then
        properties[name] = serializeValue(value, ids, 0)
        if recordAssets ~= false then
          recordAsset(name, value, item)
        end
      end
    end
    return properties
  end
  local function attributesOf(item)
    local ok, attributes = pcall(function()
      return item.instance:GetAttributes()
    end)
    if not ok or type(attributes) ~= "table" or next(attributes) == nil then
      return nil
    end
    return serializeValue(attributes, ids, 0)
  end

  -- Assets stay in the basic set even when full properties are off: probe
  -- only asset-bearing properties, cached per class like readProperties.
  local assetPropertyCache = {}
  local function scanAssets(item)
    local names = assetPropertyCache[item.class]
    if not names then
      names = {}
      for name in pairs(ASSET_PROPERTIES) do
        local ok, value = pcall(function()
          return item.instance[name]
        end)
        if ok and type(value) == "string" then
          names[#names + 1] = name
        end
      end
      assetPropertyCache[item.class] = names
    end
    for _, name in ipairs(names) do
      local ok, value = pcall(function()
        return item.instance[name]
      end)
      if ok then
        recordAsset(name, value, item)
      end
    end
  end

  -- Complete structure: one JSON object per instance, plus a readable tree.
  emit(callbacks, "onStatus", ("Saving structure of %d instances..."):format(#catalog))
  local instancesStream = makeStream(token, save, appendFile, base .. "/index/instances.jsonl")
  local function encodeRecord(item)
    local record = {
      id = item.id,
      parentId = item.parentId,
      class = item.class,
      name = item.name,
      path = item.path,
      origin = item.origin,
      childCount = children[item.id] and #children[item.id] or 0,
      properties = token.saveProperties and readProperties(item) or nil,
      attributes = token.saveProperties and attributesOf(item) or nil,
      tags = tagsById[item.id],
    }
    if not token.saveProperties then
      scanAssets(item)
    end
    local ok, encoded = pcall(function()
      return http:JSONEncode(record)
    end)
    if ok then
      return encoded
    end
    recordError("[STRUCTURE] " .. item.path .. ": " .. line(encoded))
    return nil
  end
  -- Split the catalog into big chunks claimed by structure workers; the
  -- writer flushes chunks in order as they land, so memory stays bounded
  -- and the file order never changes.
  local chunkSize = math.clamp(math.ceil(#catalog / (token.plan.structureWorkers * 8)), 256, 8192)
  local chunkCount = math.max(1, math.ceil(#catalog / chunkSize))
  local chunks, nextChunk, chunksDone = {}, 1, 0
  local structureFailure = nil
  for _ = 1, math.min(token.plan.structureWorkers, chunkCount) do
    local worker = task.defer(function()
      while not token.cancelled and not structureFailure do
        local chunkIndex = nextChunk
        nextChunk += 1
        if chunkIndex > chunkCount then
          break
        end
        local first = (chunkIndex - 1) * chunkSize + 1
        local last = math.min(#catalog, first + chunkSize - 1)
        local lines = {}
        local ok, reason = xpcall(function()
          for index = first, last do
            local encoded = encodeRecord(catalog[index])
            if encoded then
              lines[#lines + 1] = encoded
            end
            if index % token.plan.batch == 0 then
              checkpoint(token)
            end
          end
        end, function(err)
          return tostring(err)
        end)
        if ok then
          chunks[chunkIndex] = table.concat(lines, "\n") .. (#lines > 0 and "\n" or "")
        else
          structureFailure = structureFailure or reason
          chunks[chunkIndex] = ""
        end
        chunksDone += 1
      end
      token.workers[coroutine.running()] = nil
    end)
    token.workers[worker] = true
  end
  local written = 0
  for chunkIndex = 1, chunkCount do
    while chunks[chunkIndex] == nil and not token.cancelled do
      task.wait(0.01)
    end
    if token.cancelled then
      error("Dump canceled", 0)
    end
    local content = chunks[chunkIndex]
    chunks[chunkIndex] = nil
    if content ~= "" then
      local okWrite, reason = instancesStream.write(content)
      if not okWrite then
        error("Cannot save instances index: " .. tostring(reason), 0)
      end
    end
    written = math.min(#catalog, chunkIndex * chunkSize)
    emit(callbacks, "onProgress", written, #catalog)
  end
  if structureFailure then
    error(structureFailure, 0)
  end
  local closedOk, closeReason = instancesStream.close()
  if not closedOk then
    error("Cannot save instances index: " .. tostring(closeReason), 0)
  end
  if token.saveTree then
    for _, siblings in pairs(children) do
      table.sort(siblings, function(a, b)
        if a.name == b.name then
          return a.id < b.id
        end
        return a.name < b.name
      end)
    end
    local treeStream = makeStream(token, save, appendFile, base .. "/index/tree.txt")
    local treeLines, treeCount = {}, 0
    local function writeTree(item, depth)
      treeLines[#treeLines + 1] = ("%s%s [%s] #%d"):format(string.rep("  ", math.min(depth, 40)), item.name, item.class, item.id)
      treeCount += 1
      if treeCount % token.plan.batch == 0 then
        treeStream.write(table.concat(treeLines, "\n") .. "\n")
        table.clear(treeLines)
        checkpoint(token)
      end
      local siblings = children[item.id]
      if siblings then
        for _, child in ipairs(siblings) do
          writeTree(child, depth + 1)
        end
      end
    end
    for _, item in ipairs(catalog) do
      if not item.parentId then
        writeTree(item, 0)
      end
    end
    if #treeLines > 0 then
      treeStream.write(table.concat(treeLines, "\n") .. "\n")
    end
    treeStream.close()
  end
  local classList = {}
  for class, count in pairs(classCounts) do
    classList[#classList + 1] = { class = class, count = count }
  end
  table.sort(classList, function(a, b)
    return a.count > b.count
  end)
  requiredSave(base .. "/index/classes.json", http:JSONEncode({ totalInstances = #catalog, classes = classList }))

  -- Worker pool: workers pull the next item as soon as they finish, so a
  -- slow decompile never stalls a whole fixed-size wave behind it.
  local function runPool(total, process, label)
    if total == 0 then
      return
    end
    emit(callbacks, "onStatus", ("%s: %d items, %d workers"):format(label, total, math.min(token.plan.concurrency, total)))
    local nextIndex, completed, failure = 1, 0, nil
    local workers = math.min(token.plan.concurrency, total)
    local pending = workers
    for _ = 1, workers do
      local worker = task.defer(function()
        while not token.cancelled and not failure do
          local first = nextIndex
          nextIndex += token.plan.scriptBatch
          if first > total then
            break
          end
          local last = math.min(total, first + token.plan.scriptBatch - 1)
          local ok, reason = xpcall(function()
            for index = first, last do
              process(index)
            end
          end, function(err)
            return tostring(err)
          end)
          completed += last - first + 1
          emit(callbacks, "onProgress", math.min(completed, total), total)
          if not ok then
            failure = failure or reason
            break
          end
        end
        token.workers[coroutine.running()] = nil
        pending -= 1
      end)
      token.workers[worker] = true
    end
    while pending > 0 and not token.cancelled do
      task.wait(0.01)
    end
    checkpoint(token)
    if failure then
      error(failure, 0)
    end
  end

  -- Scripts: identical content is extracted once. Bytecode identity is
  -- checked first when available, so replicated copies (StarterGui vs
  -- PlayerGui, every character's Animate, ...) are not even decompiled.
  local readers, usedReaders = {}, {}
  for _, name in ipairs({ "getscriptbytecode", "dumpstring" }) do
    local fn = lookup(name)
    if fn and not usedReaders[fn] then
      usedReaders[fn] = true
      readers[#readers + 1] = { name = name, fn = fn }
    end
  end
  local capturedAt = os.time()
  local scriptStartedAt = os.clock()
  local groups, groupByKey = {}, {}
  local function groupFor(item)
    local group = { representative = item, members = { item } }
    groups[#groups + 1] = group
    item.group = group
    return group
  end
  if #readers > 0 then
    runPool(#candidates, function(index)
      local item = candidates[index]
      local attempts, bytes, method, apiFailed = {}, nil, nil, false
      for _, reader in ipairs(readers) do
        local read, value = timedCall(token, reader.fn, item.instance)
        if read and type(value) == "string" and #value > 0 then
          bytes, method = value, reader.name
          break
        end
        apiFailed = apiFailed or not read or (value ~= nil and type(value) ~= "string")
        attempts[#attempts + 1] = reader.name .. ": " .. (read and ("returned " .. type(value)) or line(value))
      end
      item.attempts, item.apiFailed, item.bytecodeMethod = attempts, apiFailed, method
      if bytes then
        local hash, size = hashContent(bytes)
        item.hash, item.bytes = hash, size
        local key = hash .. ":" .. size
        local group = groupByKey[key]
        if group then
          group.members[#group.members + 1] = item
          item.group = group
          item.status = "duplicate"
        else
          group = groupFor(item)
          group.hash, group.bytes, group.content = hash, size, bytes
          groupByKey[key] = group
        end
      else
        groupFor(item)
      end
      checkpoint(token)
    end, "Identifying unique scripts")
  else
    for _, item in ipairs(candidates) do
      groupFor(item)
    end
  end

  local remoteNames = {}
  for _, item in ipairs(catalog) do
    if REMOTE_CLASSES[item.class] then
      remoteNames[item.name] = remoteNames[item.name] or {}
      remoteNames[item.name][#remoteNames[item.name] + 1] = item
    end
  end
  local function scanRemoteReferences(source, file)
    local seen = {}
    for tokenName in source:gmatch("[%w_]+") do
      if remoteNames[tokenName] and not seen[tokenName] then
        seen[tokenName] = true
        for _, remote in ipairs(remoteNames[tokenName]) do
          remote.referencedBy = remote.referencedBy or {}
          remote.referencedBy[#remote.referencedBy + 1] = file
        end
      end
    end
  end

  local uniqueSaved, uniqueFailed, uniqueUnavailable, duplicates = 0, 0, 0, 0
  local savedBySourceHash = {}
  runPool(#groups, function(index)
    local group = groups[index]
    local item = group.representative
    duplicates += #group.members - 1
    local problem, unavailable = nil, false
    if token.decompileLocal then
      local ok, source = timedCall(token, token.decompiler, item.instance)
      if not ok then
        problem = tostring(source)
      elseif type(source) ~= "string" or not source:match("%S") then
        problem = "Executor returned empty or invalid source"
      else
        local first = source:find("%S") or 1
        local prefix = source:sub(first, first + 255):lower():gsub("^%-%-%[%[", ""):gsub("^%s*%-%-+%s*", ""):gsub("^%s+", "")
        for _, message in ipairs({
          "failed to",
          "decompilation failed",
          "decompiler error",
          "decompiler timed out",
          "script has no bytecode",
          "no bytecode available",
          "server scripts are impossible",
        }) do
          if prefix:sub(1, #message) == message then
            problem = line(source)
            break
          end
        end
      end
      if not problem then
        local hash, size = hashContent(source)
        local key = hash .. ":" .. size
        local existing = savedBySourceHash[key]
        if existing then
          -- Same source reached through different bytecode: keep one file.
          group.file, group.hash, group.bytes = existing, hash, size
          duplicates += #group.members
          item.status = "duplicate"
        else
          local relative = ("scripts/%s/%s__%s.luau"):format(item.class, hash:sub(1, 12), filename(item.name))
          savedBySourceHash[key] = relative
          local written, reason = save(base .. "/" .. relative, source)
          if written then
            group.file, group.hash, group.bytes = relative, hash, size
            uniqueSaved += 1
            item.status = "saved"
            scanRemoteReferences(source, relative)
          else
            problem = "Cannot save source: " .. tostring(reason)
          end
        end
      end
      if problem then
        uniqueFailed += 1
        item.status, item.error = "decompile_error", problem
        recordError("[DECOMPILE_ERROR] " .. item.path .. " | " .. line(problem))
      end
    elseif group.content then
      local relative = ("bytecode/%s/%s__%s.bin"):format(item.class, group.hash:sub(1, 12), filename(item.name))
      local written, reason = save(base .. "/" .. relative, group.content)
      if written then
        group.file = relative
        uniqueSaved += 1
        item.status = "saved"
      else
        uniqueFailed += 1
        item.status, item.error = "write_error", tostring(reason)
        recordError("[WRITE_ERROR] " .. item.path .. " | " .. line(reason))
      end
      group.content = nil
    elseif #readers == 0 or item.apiFailed then
      uniqueFailed += 1
      item.status = "api_error"
      item.error = #readers == 0 and "No bytecode API available" or table.concat(item.attempts or {}, "; ")
      recordError("[API_ERROR] " .. item.path .. " | " .. item.error)
    else
      uniqueUnavailable += 1
      unavailable = true
      item.status = "no_bytecode_returned"
    end
    for _, member in ipairs(group.members) do
      if member ~= item then
        member.status = group.file and "duplicate" or item.status
        member.error = item.error
      end
      member.file = group.file
      member.hash = member.hash or group.hash
      member.bytes = member.bytes or group.bytes
    end
    token.status.total, token.status.processed = #candidates, math.min(#candidates, uniqueSaved + uniqueFailed + uniqueUnavailable + duplicates)
    token.status.saved, token.status.failed = uniqueSaved, uniqueFailed
    token.status.bytecode = token.decompileLocal and 0 or uniqueSaved
    token.status.unavailable, token.status.duplicates = uniqueUnavailable, duplicates
    token.status.decompiled = token.decompileLocal and uniqueSaved or 0
    token.status.decompileFailed = token.decompileLocal and uniqueFailed or 0
    checkpoint(token)
  end, token.decompileLocal and "Decompiling unique scripts" or "Saving unique bytecode")
  local scriptSeconds = os.clock() - scriptStartedAt

  local scriptEntries = {}
  for _, item in ipairs(candidates) do
    scriptEntries[#scriptEntries + 1] = {
      id = item.id,
      class = item.class,
      name = item.name,
      path = item.path,
      origin = item.origin,
      status = item.status,
      file = item.file,
      hash = item.hash,
      bytes = item.bytes,
      error = item.error,
    }
  end
  requiredSave(
    base .. "/index/scripts.json",
    http:JSONEncode({
      total = #candidates,
      unique = #groups,
      savedFiles = uniqueSaved,
      duplicatesSkipped = duplicates,
      failed = uniqueFailed,
      unavailable = uniqueUnavailable,
      entries = scriptEntries,
    })
  )

  -- Every remote in a single file, grouped by class, with the unique
  -- script files that mention each remote name.
  local remoteCounts, remoteLines = {}, { "-- All remotes replicated to the client. referencedBy lists unique script files mentioning the name.", "return {" }
  local remoteClasses = { "RemoteEvent", "RemoteFunction", "UnreliableRemoteEvent", "BindableEvent", "BindableFunction" }
  local remotesTotal = 0
  for _, class in ipairs(remoteClasses) do
    local entries = {}
    for _, item in ipairs(catalog) do
      if item.class == class then
        entries[#entries + 1] = item
      end
    end
    table.sort(entries, function(a, b)
      return a.path < b.path
    end)
    remoteCounts[class] = #entries
    remotesTotal += #entries
    remoteLines[#remoteLines + 1] = ("  %s = {"):format(class)
    for _, item in ipairs(entries) do
      local references = {}
      for _, file in ipairs(item.referencedBy or {}) do
        references[#references + 1] = ("%q"):format(file)
      end
      remoteLines[#remoteLines + 1] = ("    { id = %d, name = %q, path = %q, parentId = %s, referencedBy = { %s } },"):format(
        item.id,
        item.name,
        item.path,
        item.parentId and tostring(item.parentId) or "nil",
        table.concat(references, ", ")
      )
    end
    remoteLines[#remoteLines + 1] = "  },"
  end
  remoteLines[#remoteLines + 1] = "}"
  requiredSave(base .. "/index/remotes.luau", table.concat(remoteLines, "\n") .. "\n")

  -- Organized extracts by type. The instances index above is the complete
  -- record; these files make UI, models and animations directly usable.
  local subtreeSizes = {}
  local function subtreeSize(item)
    local known = subtreeSizes[item.id]
    if known then
      return known
    end
    subtreeSizes[item.id] = 1
    local size = 1
    for _, child in ipairs(children[item.id] or {}) do
      size += subtreeSize(child)
    end
    subtreeSizes[item.id] = size
    return size
  end
  for _, item in ipairs(catalog) do
    subtreeSize(item)
  end
  local function relativePath(item, folder, extension)
    local segments, current = {}, item
    while current and current.instance ~= game do
      table.insert(segments, 1, filename(current.name))
      current = current.parentId and catalog[current.parentId] or nil
    end
    local path = folder .. "/" .. table.concat(segments, "/") .. "__" .. item.id .. extension
    if #path > 190 then
      path = folder .. "/" .. filename(item.class) .. "__" .. filename(item.name) .. "__" .. item.id .. extension
    end
    return path
  end
  local function buildNode(item)
    local node = {
      id = item.id,
      class = item.class,
      name = item.name,
      path = item.path,
      properties = readProperties(item, false),
      attributes = attributesOf(item),
      tags = tagsById[item.id],
      children = {},
    }
    for _, child in ipairs(children[item.id] or {}) do
      node.children[#node.children + 1] = buildNode(child)
      checkpoint(token)
    end
    return node
  end
  local function saveExtract(item, folder)
    local relative = relativePath(item, folder, ".json")
    local size = subtreeSizes[item.id] or 1
    if size > token.plan.maxNestedNodes then
      -- The full subtree is already in index/instances.jsonl; duplicating
      -- a huge map into one JSON would only slow the dump down.
      save(
        base .. "/" .. relative,
        http:JSONEncode({
          id = item.id,
          class = item.class,
          name = item.name,
          path = item.path,
          descendants = size - 1,
          note = "Subtree too large for a nested file; every node is in index/instances.jsonl under this id.",
        })
      )
      return relative, false
    end
    local ok, encoded = pcall(function()
      return http:JSONEncode(buildNode(item))
    end)
    if not ok then
      recordError("[EXTRACT] " .. item.path .. ": " .. line(encoded))
      return nil, false
    end
    local written, reason = save(base .. "/" .. relative, encoded)
    if not written then
      recordError("[EXTRACT] " .. item.path .. ": " .. line(reason))
      return nil, false
    end
    return relative, true
  end
  local function hasAncestorClass(item, classes)
    local current = item.parentId and catalog[item.parentId] or nil
    while current do
      if classes[current.class] then
        return true
      end
      current = current.parentId and catalog[current.parentId] or nil
    end
    return false
  end
  emit(callbacks, "onStatus", "Saving UI, models and animations...")
  local uiRoots, modelRoots = 0, 0
  for _, item in ipairs(catalog) do
    if token.saveUI and GUI_CLASSES[item.class] and not hasAncestorClass(item, GUI_CLASSES) then
      uiRoots += 1
      saveExtract(item, "ui")
    elseif token.saveModels and MODEL_CLASSES[item.class] and not hasAncestorClass(item, MODEL_CLASSES) then
      modelRoots += 1
      saveExtract(item, "models")
    end
    checkpoint(token)
  end
  local animationEntries, keyframeEntries = {}, {}
  for _, item in ipairs(catalog) do
    if item.class == "Animation" then
      local animationId = safeProperty(item.instance, "AnimationId")
      animationEntries[#animationEntries + 1] = {
        id = item.id,
        name = item.name,
        path = item.path,
        animationId = animationId,
        assetId = type(animationId) == "string" and tonumber(animationId:match("(%d+)")) or nil,
      }
      recordAsset("AnimationId", animationId, item)
    elseif item.class == "KeyframeSequence" then
      local file = token.saveKeyframes and saveExtract(item, "animations/keyframes") or nil
      keyframeEntries[#keyframeEntries + 1] = {
        id = item.id,
        name = item.name,
        path = item.path,
        descendants = (subtreeSizes[item.id] or 1) - 1,
        file = file,
      }
    end
    checkpoint(token)
  end
  requiredSave(base .. "/index/animations.json", http:JSONEncode({ animations = animationEntries, keyframeSequences = keyframeEntries }))
  local assetList = {}
  for _, asset in ipairs(assetOrder) do
    local kinds = {}
    for kind in pairs(asset.kinds) do
      kinds[#kinds + 1] = kind
    end
    table.sort(kinds)
    assetList[#assetList + 1] = {
      id = asset.id,
      url = asset.url,
      kinds = kinds,
      referenceCount = #asset.references,
      references = asset.references,
    }
  end
  table.sort(assetList, function(a, b)
    return a.referenceCount > b.referenceCount
  end)
  requiredSave(base .. "/index/assets.json", http:JSONEncode({ totalAssets = #assetList, assets = assetList }))
  if #errors > 0 then
    requiredSave(base .. "/index/errors.txt", table.concat(errors, "\n") .. "\n")
  end

  local result = {
    format = 4,
    folder = base,
    gameName = gameName,
    placeId = game.PlaceId,
    gameId = game.GameId,
    placeVersion = game.PlaceVersion,
    capturedAt = capturedAt,
    instances = #catalog,
    classes = #classList,
    remotes = remotesTotal,
    remoteCounts = remoteCounts,
    animations = #animationEntries,
    keyframeSequences = #keyframeEntries,
    assets = #assetList,
    uiRoots = uiRoots,
    modelRoots = modelRoots,
    total = #candidates,
    uniqueScripts = #groups,
    saved = uniqueSaved,
    bytecode = token.decompileLocal and 0 or uniqueSaved,
    failed = uniqueFailed,
    unavailable = uniqueUnavailable,
    duplicates = duplicates,
    elapsedSeconds = os.clock() - token.status.startedAt,
    scriptCaptureSeconds = token.decompileLocal and 0 or scriptSeconds,
    decompileLocal = token.decompileLocal,
    decompiled = token.decompileLocal and uniqueSaved or 0,
    decompileFailed = token.decompileLocal and uniqueFailed or 0,
    decompileSeconds = token.decompileLocal and scriptSeconds or 0,
    extraction = token.decompileLocal and "decompiled_source" or "raw_bytecode",
    workers = token.plan.concurrency,
    structureWorkers = token.plan.structureWorkers,
    batch = token.plan.batch,
    scriptBatch = token.plan.scriptBatch,
    options = {
      saveUI = token.saveUI,
      saveModels = token.saveModels,
      saveKeyframes = token.saveKeyframes,
      saveProperties = token.saveProperties,
      saveTree = token.saveTree,
      collectExecutorViews = token.collectExecutorViews,
    },
    filesWritten = token.filesWritten or 0,
    bytesWritten = token.bytesWritten or 0,
    errors = #errors,
  }
  requiredSave(
    base .. "/game.json",
    http:JSONEncode({
      gameName = result.gameName,
      placeId = result.placeId,
      gameId = result.gameId,
      universeId = result.gameId,
      placeVersion = result.placeVersion,
      capturedAt = result.capturedAt,
      extraction = result.extraction,
      format = result.format,
      instances = result.instances,
      classes = result.classes,
      remotes = result.remotes,
      animations = result.animations,
      keyframeSequences = result.keyframeSequences,
      assets = result.assets,
      uiRoots = result.uiRoots,
      modelRoots = result.modelRoots,
      totalScripts = result.total,
      uniqueScripts = result.uniqueScripts,
      savedFiles = result.saved,
      duplicatesSkipped = result.duplicates,
      failed = result.failed,
      unavailable = result.unavailable,
      workers = result.workers,
      options = result.options,
      filesWritten = result.filesWritten,
      bytesWritten = result.bytesWritten,
      errors = result.errors,
      layout = {
        ["index/instances.jsonl"] = "every replicated instance with properties, attributes and tags",
        ["index/tree.txt"] = "readable hierarchy",
        ["index/classes.json"] = "instance counts by class",
        ["index/remotes.luau"] = "all remotes in one file",
        ["index/scripts.json"] = "every script path mapped to its unique saved file",
        ["index/animations.json"] = "Animation and KeyframeSequence index",
        ["index/assets.json"] = "asset ids grouped with referencing instance ids",
        scripts = "unique decompiled sources by script class",
        bytecode = "unique raw bytecode by script class",
        ui = "serialized Gui roots",
        models = "serialized top-level Model/Tool/Accessory roots",
        animations = "serialized KeyframeSequences",
      },
    })
  )
  for index = 1, math.min(#errors, 5) do
    warn("[Exodus Dumper] " .. errors[index])
  end
  return result
end

function Dumper.setup(gameApi)
  Dumper.stop()
  api = gameApi
  return true
end
function Dumper.start(callbacks)
  if activeToken then
    return false, "A dump is already running"
  end
  local decompileLocal = api.config.get("DumperDecompileLocal") == true
  local decompiler = decompileLocal and environment()("decompile") or nil
  if decompileLocal and not decompiler then
    return false, "Decompilador indisponível no executor. Desative a opção para salvar apenas o bytecode."
  end
  local token = {
    cancelled = false,
    decompileLocal = decompileLocal,
    extreme = api.config.get("DumperExtremeOptimization") == true,
    saveUI = api.config.get("DumperSaveUI") ~= false,
    saveModels = api.config.get("DumperSaveModels") == true,
    saveKeyframes = api.config.get("DumperSaveKeyframes") ~= false,
    saveProperties = api.config.get("DumperSaveProperties") ~= false,
    saveTree = api.config.get("DumperSaveTree") ~= false,
    collectExecutorViews = api.config.get("DumperCollectExecutorViews") ~= false,
    restoreGraphics = {},
    decompiler = decompiler,
    callbacks = type(callbacks) == "table" and callbacks or {},
    connections = {},
    workers = {},
    checks = 0,
    filesWritten = 0,
    bytesWritten = 0,
    nextYield = os.clock() + 0.004,
  }
  status = {
    running = true,
    startedAt = os.clock(),
    total = 0,
    processed = 0,
    saved = 0,
    failed = 0,
    bytecode = 0,
    unavailable = 0,
    duplicates = 0,
    decompiled = 0,
    decompileFailed = 0,
  }
  token.status, activeToken = status, token
  task.spawn(function()
    local ok, result = xpcall(function()
      if token.extreme then
        emit(token.callbacks, "onStatus", "Optimizing rendering...")
        checkpoint(token)
        optimizeGraphics(token)
        task.wait()
        checkpoint(token)
      end
      return run(token)
    end, function(reason)
      return debug.traceback(tostring(reason), 2)
    end)
    stopResources(token)
    if activeToken ~= token then
      return
    end
    activeToken, status.running = nil, false
    if not ok then
      emit(token.callbacks, "onError", result)
    else
      emit(token.callbacks, "onComplete", result)
    end
  end)
  return true
end
function Dumper.stop()
  if activeToken then
    local token = activeToken
    token.cancelled = true
    activeToken, status.running = nil, false
    stopResources(token)
    emit(token.callbacks, "onCanceled")
  end
  return true
end
function Dumper.isRunning()
  return activeToken ~= nil
end
function Dumper.getStatus()
  return table.clone(status)
end
function Dumper.teardown()
  return Dumper.stop()
end
-- Basics (scripts, remotes, animations, assets, game data and the
-- instance index) always run. Heavy extracts are opt-in/out here because
-- serializing every model/UI of a large map can dominate the dump time;
-- their nodes are already in the instance index either way.
Dumper.defaults = {
  DumperDecompileLocal = false,
  DumperExtremeOptimization = true,
  DumperSaveUI = true,
  DumperSaveModels = false,
  DumperSaveKeyframes = true,
  DumperSaveProperties = true,
  DumperSaveTree = true,
  DumperCollectExecutorViews = true,
}
-- Start action with progress/result notifications (moved from the old core
-- presentation actions; same messages and durations).
function Dumper.runWithNotifications(notifyApi)
  if Dumper.isRunning() then
    return
  end
  local function progress(message)
    notifyApi.notify("Dumper", message, { id = "dumper_progress", duration = 0 })
  end
  local function finish(message, kind, duration)
    notifyApi.notify("Dumper", message, { id = "dumper_result", kind = kind, duration = duration })
  end
  progress("Preparing dump...")
  local accepted, reason = Dumper.start({
    onStatus = function(message)
      progress(tostring(message))
    end,
    onProgress = function(processed, total)
      progress(("Dumping... %d/%d"):format(processed, total))
    end,
    onComplete = function(result)
      local message
      if result.decompileLocal then
        message = ("Dump completed: %d sources, %d duplicates skipped, %d decompilation errors."):format(
          result.decompiled or 0,
          result.duplicates or 0,
          result.decompileFailed or 0
        )
      else
        message = ("Dump completed: %d bytecodes, %d duplicates skipped, %d errors, %d without bytecode."):format(
          result.saved,
          result.duplicates or 0,
          result.failed,
          result.unavailable or 0
        )
      end
      finish(message, (result.failed > 0 or (result.unavailable or 0) > 0 or (result.decompileFailed or 0) > 0) and "warning" or "success", 5)
    end,
    onCanceled = function()
      finish("Dumping canceled.", "warning", 1.5)
    end,
    onError = function(message)
      warn("[Exodus Dumper] " .. tostring(message))
      finish("Dumper failed. Check the console.", "critical", 2.5)
    end,
  })
  if not accepted then
    warn("[Exodus Dumper] " .. tostring(reason))
    finish(tostring(reason or "Dumper indisponível."), "warning", 5)
  end
end
Dumper.components = {
  {
    kind = "group",
    id = "dumper",
    title = "Dumper",
    description = "Scripts, remotes, animações, assets e estrutura do jogo. Extras pesados são configuráveis.",
  },
  {
    kind = "toggle",
    title = "Decompilar pelo executor",
    description = "Ativado: salva apenas código decompilado, sem bytecode.",
    key = "DumperDecompileLocal",
    parentId = "dumper",
  },
  {
    kind = "toggle",
    title = "Otimização extrema",
    description = "Máximo desempenho: desliga a renderização 3D, sombras, luzes, partículas e sons durante o dump e restaura tudo no fim. A tela 3D fica apagada enquanto coleta.",
    key = "DumperExtremeOptimization",
    parentId = "dumper",
  },
  {
    kind = "toggle",
    title = "Salvar UIs",
    description = "Serializa cada Gui em ui/. Desligar acelera em jogos com muita interface.",
    key = "DumperSaveUI",
    parentId = "dumper",
  },
  {
    kind = "toggle",
    title = "Salvar modelos 3D",
    description = "Serializa cada Model/Tool em models/. Pode demorar muito em mapa grande; a estrutura já vai no índice.",
    key = "DumperSaveModels",
    parentId = "dumper",
  },
  {
    kind = "toggle",
    title = "Salvar keyframes",
    description = "Serializa KeyframeSequences em animations/keyframes/.",
    key = "DumperSaveKeyframes",
    parentId = "dumper",
  },
  {
    kind = "toggle",
    title = "Propriedades das instâncias",
    description = "Salva propriedades e atributos no índice. Desligar acelera muito e mantém assets, remotes e scripts.",
    key = "DumperSaveProperties",
    parentId = "dumper",
  },
  {
    kind = "toggle",
    title = "Árvore de hierarquia",
    description = "Salva index/tree.txt legível.",
    key = "DumperSaveTree",
    parentId = "dumper",
  },
  {
    kind = "toggle",
    title = "Coletar views do executor",
    description = "Usa getinstances/getnilinstances e afins. Desligar acelera, mas perde nil instances.",
    key = "DumperCollectExecutorViews",
    parentId = "dumper",
  },
  {
    kind = "click",
    title = "Iniciar dump",
    description = "Inicia com as opções acima.",
    action = function(api)
      return Dumper.runWithNotifications(api)
    end,
    parentId = "dumper",
  },
}
return Dumper
