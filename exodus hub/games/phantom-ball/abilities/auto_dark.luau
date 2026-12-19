-- [[ auto_dark ]]
--!optimize 2

-- state
local AutoDark = {}
local abilityAPI, utils, sendMethod, gameInfo, world, configObserver
local active, lastErrorAt = false, -math.huge

-- firing
function AutoDark.sync()
  active = utils ~= nil and utils.isActive() and utils.getConfigValue("AutoDark") == true
  return true
end
function AutoDark.step()
  if not active or not utils.isActive() or not abilityAPI.areAbilitiesEnabled() then
    return
  end
  local camera = world.CurrentCamera
  if not camera then
    return
  end
  local ok, reason = pcall(sendMethod.fireDark, gameInfo.getDarkSealEventId(), camera.CFrame)
  if not ok and os.clock() - lastErrorAt >= 1 then
    lastErrorAt = os.clock()
    utils.recordError("AutoDark", reason)
  end
end

-- lifecycle
function AutoDark.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  if
    type(deps) ~= "table"
    or type(deps.Utils) ~= "table"
    or type(deps.SendMethod) ~= "table"
    or type(deps.GameInfo) ~= "table"
    or type(deps.AbilityInfo) ~= "table"
  then
    return false, "dependências ausentes"
  end
  AutoDark.teardown()
  abilityAPI, utils, sendMethod, gameInfo = deps.AbilityInfo, deps.Utils, deps.SendMethod, deps.GameInfo
  world = utils.getWorkspace()
  configObserver = utils.observeConfig(function(changes)
    if changes.AutoDark ~= nil then
      AutoDark.sync()
    end
  end)
  utils.trackGlobal(configObserver)
  return AutoDark.sync()
end
function AutoDark.teardown()
  if configObserver then
    utils.untrackGlobal(configObserver)
    configObserver:Disconnect()
  end
  abilityAPI, utils, sendMethod, gameInfo, world, configObserver = nil, nil, nil, nil, nil, nil
  active, lastErrorAt = false, -math.huge
end

-- module
return AutoDark
