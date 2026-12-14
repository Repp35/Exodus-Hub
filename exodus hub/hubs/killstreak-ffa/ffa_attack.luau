--!optimize 2
local Attack = {}
local native, utils, lifetime, scheduler
local scope, activation, target, character
local lastClock, lastError = nil, -math.huge
function Attack.reset()
  target, character, lastClock = nil, nil, nil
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
  Attack.reset()
end
local function manual(uid)
  local snap = native.snapshot()
  local chosen = snap and native.candidate(uid)
  if chosen then
    target = { uid = uid, character = chosen.character, entity = chosen.entity }
    character, lastClock = snap.character, snap.clock
  end
end
local function step()
  local snap = native.snapshot()
  if not snap or character and character ~= snap.character then
    Attack.reset()
    return
  end
  if not target then
    return
  end
  local current = native.candidate(target.uid)
  if not current or current.character ~= target.character or current.entity ~= target.entity then
    Attack.reset()
    return
  end
  if snap.clock == lastClock then
    return
  end
  lastClock = snap.clock
  native.strike(snap, current)
end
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
    local connected, reason = native.watch(current, manual)
    if not connected then
      if os.clock() - lastError >= 5 then
        lastError = os.clock()
        utils.recordError("killstreak-ffa.native", tostring(reason))
      end
      current.delay(1, connect)
      return
    end
    scheduler.connectPhysics(current, function()
      local ok, reason = pcall(step)
      if not ok then
        Attack.reset()
        if os.clock() - lastError >= 5 then
          lastError = os.clock()
          utils.recordError("killstreak-ffa.attack", tostring(reason))
        end
      end
    end)
  end
  current.defer(connect)
end
function Attack.setup(deps)
  native, utils, lifetime, scheduler = deps.Native, deps.Utils, deps.Lifetime, deps.Scheduler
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
  return true
end
Attack.__config = { schema = { FFAAutoAttack = "boolean" }, defaults = { FFAAutoAttack = false } }
Attack.__contract = {
  provides = { "setup", "teardown", "reset" },
  requires = { Native = "ffanative", Utils = "utils", Lifetime = "lifetime", Scheduler = "universalcontroller" },
  requiresMethods = {
    Native = { "snapshot", "candidate", "watch", "strike", "clearPending" },
    Utils = { "getConfigValue", "observeConfig", "recordError" },
    Lifetime = { "scope" },
    Scheduler = { "connectPhysics" },
  },
}
return Attack
