-- [[ camera_sensitivity ]]
--!optimize 2

-- state
local Camera = {}
local api
local cameraEpoch = 0
local cameraInput
local cameraOriginal
local cameraWrapped
local cameraThread
local sensitivity = 1

-- config
local config = {
  DEFAULT_SENSITIVITY = 1,
  MODULE_SEARCH_RETRY = 0.5,
}

-- rotation
local function normalizeSensitivity(value)
  value = tonumber(value)
  if not value or value ~= value or value < 0 or value == math.huge then
    return config.DEFAULT_SENSITIVITY
  end
  return value
end
local function stopCamera()
  cameraEpoch += 1
  if cameraThread then
    pcall(task.cancel, cameraThread)
    cameraThread = nil
  end
  if cameraInput and cameraInput.getRotation == cameraWrapped then
    cameraInput.getRotation = cameraOriginal
  end
  cameraInput, cameraOriginal, cameraWrapped = nil, nil, nil
end
local function startCamera()
  stopCamera()
  local token = cameraEpoch
  cameraThread = task.spawn(function()
    while token == cameraEpoch and api and api.isActive() do
      local player = api.player
      local scripts = player and player:FindFirstChild("PlayerScripts")
      local module = scripts and scripts:FindFirstChild("PlayerModule")
      local camera = module and module:FindFirstChild("CameraModule")
      local input = camera and camera:FindFirstChild("CameraInput")
      if input and input:IsA("ModuleScript") then
        local boundApi = api
        local loaded, cameraApi = pcall(require, input)
        if token ~= cameraEpoch or not api then
          return
        end
        if loaded and type(cameraApi) == "table" and type(cameraApi.getRotation) == "function" then
          cameraInput, cameraOriginal = cameraApi, cameraApi.getRotation
          local original = cameraOriginal
          local wrapped
          wrapped = function(...)
            local rotation = original(...)
            if token ~= cameraEpoch or api ~= boundApi or not boundApi.isActive() then
              if cameraApi.getRotation == wrapped then
                cameraApi.getRotation = original
              end
              return rotation
            end
            return rotation * sensitivity
          end
          cameraWrapped = wrapped
          cameraInput.getRotation = cameraWrapped
          return
        end
      end
      task.wait(config.MODULE_SEARCH_RETRY)
    end
  end)
end

-- lifecycle
function Camera.setup(gameApi)
  Camera.teardown()
  api = gameApi
  sensitivity = normalizeSensitivity(api.config.get("CameraSensitivity"))
  if sensitivity ~= config.DEFAULT_SENSITIVITY then
    startCamera()
  end
  local Runtime = api.import("universal/shared/feature_runtime")
  Runtime.observe(api, { "CameraSensitivity" }, function(changes)
    sensitivity = normalizeSensitivity(changes.CameraSensitivity)
    if sensitivity == config.DEFAULT_SENSITIVITY then
      stopCamera()
    elseif not cameraWrapped then
      startCamera()
    end
  end)
  return true
end
function Camera.teardown()
  stopCamera()
  api = nil
end

-- interface
Camera.defaults = { CameraSensitivity = 1 }
Camera.components = {
  {
    kind = "number",
    title = "Sensibilidade da câmera",
    description = "Multiplica a sensibilidade. 1 mantém o padrão.",
    key = "CameraSensitivity",
    default = 1,
    min = 0,
    max = 10,
  },
}

return Camera
