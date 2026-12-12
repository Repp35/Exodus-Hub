-- [[ Dark Seal uses the shared combat pulse and owns only its option observer ]]
--!optimize 2
local AutoDark = {}
local abilityAPI, utils, remote, gameInfo, world, configObserver
local active, lastErrorAt = false, -math.huge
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
  local ok, reason = pcall(remote.fireDark, gameInfo.getDarkSealEventId(), camera.CFrame)
  if not ok and os.clock() - lastErrorAt >= 1 then
    lastErrorAt = os.clock()
    utils.recordError("AutoDark", reason)
  end
end
function AutoDark.setup(deps)
  if
    type(deps) ~= "table"
    or type(deps.Utils) ~= "table"
    or type(deps.Remote) ~= "table"
    or type(deps.GameInfo) ~= "table"
    or type(deps.Abilities) ~= "table"
  then
    return false, "dependências ausentes"
  end
  AutoDark.teardown()
  abilityAPI, utils, remote, gameInfo = deps.Abilities, deps.Utils, deps.Remote, deps.GameInfo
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
  abilityAPI, utils, remote, gameInfo, world, configObserver = nil, nil, nil, nil, nil, nil
  active, lastErrorAt = false, -math.huge
end
AutoDark.__contract = {
  requires = { Abilities = "abilities", Utils = "utils", Remote = "remote", GameInfo = "gameinfo" },
  requiresMethods = {
    Abilities = { "areAbilitiesEnabled" },
    Utils = { "getConfigValue", "getWorkspace", "trackGlobal", "untrackGlobal", "isActive", "observeConfig", "recordError" },
    Remote = { "fireDark" },
    GameInfo = { "getDarkSealEventId" },
  },
  provides = { "setup", "sync", "step", "teardown" },
}
return AutoDark
