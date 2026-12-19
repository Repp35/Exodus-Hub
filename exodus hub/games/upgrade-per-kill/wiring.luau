-- [[ wiring ]]
--!optimize 2

-- state
local Wiring = {}
local native, utils, lifetime
local scope, activation
local nativeRef, blockedFrames

-- helpers
function Wiring.reset()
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
function Wiring.setup(api)
  local Runtime = api.import("universal/runtime")
  native = api.import("games/upgrade-per-kill/native")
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
function Wiring.teardown()
  stop()
  if scope then
    scope.destroy()
    scope = nil
  end
  return true
end
local function updateBlocked()
  if not nativeRef then
    return false
  end
  local status = nativeRef.getStatus()
  if status.targetUserId == nil and status.phase ~= "healing" then
    blockedFrames = nil
    return false
  end
  if blockedFrames ~= nil and status.frames == blockedFrames then
    return false
  end
  blockedFrames = status.frames
  return true
end
function Wiring.attach(declaration)
  function declaration.onLoad(api)
    nativeRef = api.import("games/upgrade-per-kill/native")
    blockedFrames = nil
    nativeRef.setup(api)
    Wiring.setup(api)
    declaration.resetState = Wiring.reset
    declaration.controls = { onStopPvP = Wiring.reset }
    declaration.actions = declaration.controls
  end
  function declaration.onUnload(api)
    nativeRef, blockedFrames = nil, nil
    Wiring.teardown()
    api.import("games/upgrade-per-kill/native").teardown()
  end
  declaration.updateBlocked = updateBlocked
end

return Wiring
