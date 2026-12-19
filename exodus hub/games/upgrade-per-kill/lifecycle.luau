-- [[ lifecycle ]]
--!optimize 2

-- state
local Lifecycle = {}
local native, utils, lifetime
local scope, activation
local nativeRef, blockedFrames

-- control
function Lifecycle.reset()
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

-- setup
function Lifecycle.setup(api)
  local Runtime = api.import("universal/shared/feature_runtime")
  native = api.import("games/upgrade-per-kill/combat/combat_loop")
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

-- lifecycle
function Lifecycle.teardown()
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

-- attach
function Lifecycle.attach(declaration)
  function declaration.onLoad(api)
    nativeRef = api.import("games/upgrade-per-kill/combat/combat_loop")
    blockedFrames = nil
    nativeRef.setup(api)
    Lifecycle.setup(api)
    declaration.resetState = Lifecycle.reset
    declaration.controls = { onStopPvP = Lifecycle.reset }
    declaration.actions = declaration.controls
  end
  function declaration.onUnload(api)
    nativeRef, blockedFrames = nil, nil
    Lifecycle.teardown()
    api.import("games/upgrade-per-kill/combat/combat_loop").teardown()
  end
  declaration.updateBlocked = updateBlocked
end

-- module
return Lifecycle
