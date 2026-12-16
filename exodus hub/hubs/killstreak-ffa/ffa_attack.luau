--!optimize 2
local Attack = {}
local native, utils, lifetime
local scope, activation
local lastError = -math.huge
function Attack.reset() return native.reset() end
function Attack.stopPvP() return utils.setConfig({ FFAAutoAttack = false, FFAAutoCrit = false, FFAAimLock = false }) end
local function stop()
  if activation then
    activation.destroy()
    activation = nil
  end
end
local function settings()
  return utils.getConfigValue("FFAAutoAttack") == true, utils.getConfigValue("FFAAutoCrit") == true, utils.getConfigValue("FFAAimLock") == true
end
local function activate()
  stop()
  local attack, critical, lock = settings()
  if not (attack or critical or lock) then
    return
  end
  activation = scope.child()
  local current = activation
  local function connect()
    if not current.alive then
      return
    end
    local connected, reason = native.watch(current, settings)
    if not connected then
      if os.clock() - lastError >= 5 then
        lastError = os.clock()
        utils.recordError("killstreak-ffa.native", tostring(reason))
      end
      current.delay(1, connect)
    end
  end
  current.defer(connect)
end
function Attack.setup(deps)
  native, utils, lifetime = deps.Native, deps.Utils, deps.Lifetime
  scope = lifetime.scope()
  scope.add(utils.observeConfig(function(changes)
    if changes.FFAAutoAttack ~= nil or changes.FFAAutoCrit ~= nil or changes.FFAAimLock ~= nil then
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
  schema = { FFAAutoAttack = "boolean", FFAAutoCrit = "boolean", FFAAimLock = "boolean" },
  defaults = { FFAAutoAttack = false, FFAAutoCrit = false, FFAAimLock = false },
}
Attack.__contract = {
  provides = { "setup", "teardown", "reset", "stopPvP" },
  requires = { Native = "ffanative", Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = {
    Native = { "watch", "reset" },
    Utils = { "getConfigValue", "observeConfig", "recordError", "setConfig" },
    Lifetime = { "scope" },
  },
}
return Attack
