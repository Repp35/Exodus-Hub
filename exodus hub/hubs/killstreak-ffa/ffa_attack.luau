--!optimize 2
local Attack = {}
local native, utils, lifetime
local scope, activation, target
local lastError = -math.huge
function Attack.reset()
  target = nil
  if native then
    native.clearPending()
  end
  return true
end
local function stop()
  if activation then
    activation.destroy()
    activation = nil
  end
end
local function manual(uid) target = uid end
local function currentTarget() return target end
local function activate()
  stop()
  if utils.getConfigValue("FFAAutoAttack") ~= true then
    return
  end
  activation = scope.child()
  local current = activation
  local function connect()
    if not current.alive then
      return
    end
    local connected, reason = native.watch(current, manual, currentTarget)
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
    if changes.FFAAutoAttack ~= nil then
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
  Attack.reset()
  return true
end
Attack.__config = { schema = { FFAAutoAttack = "boolean" }, defaults = { FFAAutoAttack = false } }
Attack.__contract = {
  provides = { "setup", "teardown", "reset" },
  requires = { Native = "ffanative", Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = {
    Native = { "watch", "clearPending" },
    Utils = { "getConfigValue", "observeConfig", "recordError" },
    Lifetime = { "scope" },
  },
}
return Attack
