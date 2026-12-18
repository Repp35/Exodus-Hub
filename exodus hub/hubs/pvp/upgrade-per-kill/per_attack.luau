--!optimize 2
local Attack = {}
local native, utils, lifetime
local scope, activation
function Attack.reset() return utils.setConfig({ PERAutoAttack = false, PERAutoCrit = false, PERAimLock = false, PERAutoHeal = false }) end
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
function Attack.setup(deps)
  native, utils, lifetime = deps.Native, deps.Utils, deps.Lifetime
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
Attack.__config = {
  schema = { PERAutoAttack = "boolean", PERAutoCrit = "boolean", PERAimLock = "boolean", PERAutoHeal = "boolean" },
  defaults = { PERAutoAttack = false, PERAutoCrit = false, PERAimLock = false, PERAutoHeal = false },
}
Attack.__contract = {
  provides = { "setup", "teardown", "reset" },
  requires = { Native = "pernative", Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = {
    Native = { "watch" },
    Utils = { "getConfigValue", "observeConfig", "recordError", "setConfig" },
    Lifetime = { "scope" },
  },
}
return Attack
