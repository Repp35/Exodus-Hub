-- [[ camera ]]
--!optimize 2
-- @modules camera

local Camera = {}
local utils
local cameraEpoch = 0
local cameraInput
local cameraOriginal
local cameraWrapped
local configConnection
local cameraThread
local sensitivity = 1
local CONFIG = {
  DEFAULT_SENSITIVITY = 1,
  MODULE_SEARCH_RETRY = 0.5,
}

local function normalizeSensitivity(value)
  value = tonumber(value)
  if not value or value ~= value or value < 0 or value == math.huge then
    return CONFIG.DEFAULT_SENSITIVITY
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
    while token == cameraEpoch and utils and utils.isActive() do
      local player = utils.getLocalPlayer()
      local scripts = player and player:FindFirstChild("PlayerScripts")
      local module = scripts and scripts:FindFirstChild("PlayerModule")
      local camera = module and module:FindFirstChild("CameraModule")
      local input = camera and camera:FindFirstChild("CameraInput")
      if input and input:IsA("ModuleScript") then
        local loaded, api = pcall(require, input)
        if token ~= cameraEpoch or not utils then
          return
        end
        if loaded and type(api) == "table" and type(api.getRotation) == "function" then
          cameraInput, cameraOriginal = api, api.getRotation
          local original, boundUtils = cameraOriginal, utils
          local wrapped
          wrapped = function(...)
            local rotation = original(...)
            if token ~= cameraEpoch or utils ~= boundUtils or not boundUtils.isActive() then
              if api.getRotation == wrapped then
                api.getRotation = original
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
      task.wait(CONFIG.MODULE_SEARCH_RETRY)
    end
  end)
end
function Camera.setup(deps)
  if type(deps) ~= "table" or type(deps.Utils) ~= "table" then
    return false, "dependência ausente: Utils"
  end
  Camera.teardown()
  utils = deps.Utils
  sensitivity = normalizeSensitivity(utils.getConfigValue("CameraSensitivity"))
  if sensitivity ~= CONFIG.DEFAULT_SENSITIVITY then
    startCamera()
  end
  configConnection = utils.observeConfig(function(changes)
    if changes.CameraSensitivity ~= nil then
      sensitivity = normalizeSensitivity(changes.CameraSensitivity)
      if sensitivity == CONFIG.DEFAULT_SENSITIVITY then
        stopCamera()
      elseif not cameraWrapped then
        startCamera()
      end
    end
  end)
  utils.trackGlobal(configConnection)
  return true
end
function Camera.teardown()
  if configConnection then
    if utils then
      utils.untrackGlobal(configConnection)
    end
    configConnection:Disconnect()
    configConnection = nil
  end
  stopCamera()
  utils = nil
end
Camera.__config = { schema = { CameraSensitivity = "rate" }, defaults = { CameraSensitivity = 1 }, constraints = { CameraSensitivity = { min = 0, max = 10 } } }
Camera.__contract = {
  requires = { Utils = "utils" },
  requiresMethods = {
    Utils = {
      "getLocalPlayer",
      "getConfigValue",
      "isActive",
      "observeConfig",
      "trackGlobal",
      "untrackGlobal",
    },
  },
  provides = { "setup", "teardown" },
}
return Camera
