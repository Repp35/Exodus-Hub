--!optimize 2
-- Blitz composition only: owns resources and connects the game modules.
local Combat = {}
local utils, scope, stats, status = nil, nil, nil, {}
local function watch(lifetime, player, deps)
  local T, Flight, Rules, AbilityFlight, Preferences = deps.BlitzNative.load()
  if not lifetime.alive then
    return
  end
  local settings = deps.BlitzSettings.create(lifetime, utils)
  local input = deps.BlitzInput.create(player, Preferences, T)
  local match = deps.BlitzMatch.create(player, settings, stats, status)
  local predict = deps.BlitzPrediction.create(T, Flight, Rules, AbilityFlight, match.root, player.UserId)
  local ap = deps.BlitzAP.create(player, player.UserId, T, input, predict)
  local spam = deps.BlitzAutoSpam.create(status, T, Rules, player.UserId)
  local dynamic = deps.BlitzDynamic.create(lifetime, utils, player, input, deps.InputMode, deps.NativeUI)
  local loop = deps.BlitzLoop.create(lifetime, utils, player, T, settings, match, input, deps.BlitzRate, ap, spam, dynamic, stats, status)
  local remotes = deps.BlitzRemotes.create(lifetime, function(s)
    local old = match.read()
    if match.accept(s) then
      ap.onSnapshot(old, s)
      loop.step()
    end
  end, function(kind, a, reason, result, ready)
    if kind == "state" then
      local old = match.read()
      if match.accept(a) then
        ap.onSnapshot(old, a)
      end
    elseif kind == "result" and match.valid(result) then
      if match.isStaleResult(result) then
        return
      end
      local old = match.read()
      if match.accept(result) then
        ap.onSnapshot(old, result)
      end
      if match.matchesResult(result) then
        ap.onResult(reason, result, ready, match.read())
      end
    end
    loop.step()
  end)
  local function sync()
    local ok, reason = remotes.sync()
    if not ok then
      utils.recordError("blitz-ball.sync", tostring(reason))
    end
  end
  lifetime.connect(player.CharacterAdded, function()
    match.reset()
    ap.reset()
    spam.reset("player unavailable")
    dynamic.reset()
    local dynamicState = dynamic.status()
    status.dynamicActive = dynamicState.active
    status.dynamicGate = dynamicState.gate
    status.dynamicLastDeactivation = dynamicState.lastStopReason
    input.resetPress()
    input.resetBackend()
    sync()
  end)
  local Run = game:GetService("RunService")
  lifetime.connect(Run.Heartbeat, loop.frame)
  lifetime.connect(Run.RenderStepped, loop.step)
  sync()
end
function Combat.setManualSpam(value) return utils and utils.setConfig({ BlitzSpam = value == true }) or false end
function Combat.isManualSpamActive() return utils and utils.getConfigValue("BlitzSpam") == true or false end
function Combat.getStatus()
  local result = stats and stats.read() or { apCps = 0, apMaxCps = 0, spamCps = 0 }
  local fresh = status.observedAt and workspace:GetServerTimeNow() - status.observedAt <= 0.45
  result.ballSpeed, result.clash = fresh and status.ballSpeed or nil, fresh and status.clash or false
  result.duel = fresh and status.duel or false
  result.distance, result.startDistance = status.distance, status.startDistance
  result.autoActive = status.autoActive == true
  result.dynamicActive = status.dynamicActive == true
  result.autoGate, result.autoInputGate = status.autoGate, status.autoInputGate
  result.autoDistance, result.autoRangeMin, result.autoRangeMax = status.autoDistance, status.autoRangeMin, status.autoRangeMax
  result.dynamicGate, result.dynamicLastDeactivation = status.dynamicGate, status.dynamicLastDeactivation
  result.lastActivation, result.lastDeactivation = status.lastActivation, status.lastDeactivation
  return result
end
function Combat.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  return true
end
function Combat.setup(deps)
  Combat.teardown()
  utils = deps.Utils
  stats, status = deps.BlitzStats.create(), {}
  local player = utils.getLocalPlayer()
  local lifetime = deps.Lifetime.scope()
  scope = lifetime
  local function start()
    local attempt = lifetime.child()
    local ok, reason = pcall(watch, attempt, player, deps)
    if not ok and lifetime.alive then
      attempt.destroy()
      utils.recordError("blitz-ball.setup", tostring(reason))
      lifetime.delay(2, start)
    end
  end
  lifetime.defer(start)
  return true
end
Combat.__config = {
  schema = { BlitzAutoParry = "boolean", BlitzAutoSpam = "boolean", BlitzSpam = "boolean" },
  defaults = { BlitzAutoParry = true, BlitzAutoSpam = true, BlitzSpam = false },
}
Combat.__contract = {
  provides = { "setup", "teardown", "setManualSpam", "isManualSpamActive", "getStatus" },
  requires = {
    Utils = "utils",
    Lifetime = "lifetime",
    BlitzNative = "blitznative",
    BlitzRemotes = "blitzremotes",
    BlitzSettings = "blitzsettings",
    BlitzMatch = "blitzmatch",
    BlitzLoop = "blitzloop",
    BlitzInput = "blitzinput",
    BlitzPrediction = "blitzprediction",
    BlitzAP = "blitzap",
    BlitzAutoSpam = "blitzautospam",
    BlitzDynamic = "blitzdynamic",
    BlitzRate = "blitzrate",
    BlitzStats = "blitzstats",
    InputMode = "uiinputmode",
    NativeUI = "uinativeability",
  },
  requiresMethods = {
    Utils = { "getLocalPlayer", "getConfigValue", "observeConfig", "isActive", "setConfig", "recordError" },
    Lifetime = { "scope" },
    BlitzNative = { "load" },
    BlitzRemotes = { "create" },
    BlitzSettings = { "create" },
    BlitzMatch = { "create" },
    BlitzLoop = { "create" },
    BlitzInput = { "create" },
    BlitzPrediction = { "create" },
    BlitzAP = { "create" },
    BlitzAutoSpam = { "create" },
    BlitzDynamic = { "create" },
    BlitzRate = { "gap" },
    BlitzStats = { "create" },
    InputMode = { "isBlocked" },
    NativeUI = { "editButton" },
  },
}
return Combat
