-- [[ games/pvp/upgrade-per-kill/attack ]]
--!optimize 2

local Attack = {}
local native, utils, lifetime
local scope, activation
function Attack.reset()
  return utils.setConfig({ PERAutoAttack = false, PERAutoCrit = false, PERAimLock = false, PERAutoHeal = false })
end
local function stop()
  if activation then
    activation.destroy()
    activation = nil
  end
end
local function settings()
  return utils.getConfigValue("PERAutoAttack") == true,
    utils.getConfigValue("PERAutoCrit") == true,
    utils.getConfigValue("PERAimLock") == true,
    utils.getConfigValue("PERAutoHeal") == true
end
local function activate()
  stop()
  local attack, critical, aim, heal = settings()
  if not (attack or critical or aim or heal) then
    return
  end
  activation = scope.child()
  local connected, reason = native.watch(activation, settings)
  if not connected then
    utils.recordError("upgrade-per-kill.native", tostring(reason))
  end
end
function Attack.setup(api)
  local Runtime = api.import("universal/runtime")
  native = api.import("games/pvp/upgrade-per-kill/native")
  utils = {
    getConfigValue = function(key)
      return api.config.get(key)
    end,
    setConfig = function(values)
      for key, value in pairs(values) do
        api.config.set(key, value)
      end
      return true
    end,
    observeConfig = function(callback)
      return Runtime.observe(api, { "PERAutoAttack", "PERAutoCrit", "PERAimLock", "PERAutoHeal" }, callback)
    end,
    recordError = function(scopeName, message)
      api.log(scopeName, message)
    end,
  }
  lifetime = {
    scope = function()
      return Runtime.childScope(api.scope)
    end,
  }
  scope = lifetime.scope()
  scope.add(utils.observeConfig(function(changes)
    if changes.PERAutoAttack ~= nil or changes.PERAutoCrit ~= nil or changes.PERAimLock ~= nil or changes.PERAutoHeal ~= nil then
      activate()
    end
  end))
  activate()
  return true
end
function Attack.teardown()
  stop()
  if scope then
    scope.destroy()
    scope = nil
  end
  return true
end

return Attack
