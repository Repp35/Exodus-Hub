-- [[ wiring ]]
--!optimize 2

-- state
local apiRef
local utils, scope, stats, status = nil, nil, nil, {}
local audio = import("games/blitz-ball/audio")
local respawn = import("games/blitz-ball/respawn")
local telemetry = import("games/blitz-ball/telemetry")
local native = import("games/blitz-ball/native")
local Wiring = {}

-- helpers
local nativeUI = {
  editButton = function(button)
    local nativeAbility = apiRef.ui and (apiRef.ui.nativeAbility or apiRef.ui.native)
    if nativeAbility and nativeAbility.editButton then
      return nativeAbility.editButton(scope, button)
    end
    return { destroy = function() end, setState = function() end }
  end,
}

-- helpers
local function watch(lifetime, player, deps)
  local T, Flight, Rules, AbilityFlight, Preferences = deps.Native.load()
  if not lifetime.alive then
    return
  end
  local settings = deps.Settings.create(lifetime, utils)
  local input = deps.Input.create(player, Preferences, T, apiRef.env.get)
  local match = deps.Match.create(player, settings, stats, status)
  local predict = deps.Prediction.create(T, Flight, Rules, AbilityFlight, match.root, player.UserId)
  local ap = deps.Ap.create(player, player.UserId, T, input, predict)
  local spam = deps.AutoSpam.create(status, T, Rules, player.UserId)
  local dynamic = deps.Dynamic.create(lifetime, utils, player, input, deps.InputMode, nativeUI)
  local loop = deps.Loop.create(lifetime, utils, player, T, settings, match, input, deps.Rate, ap, spam, dynamic, stats, status)
  local remotes = deps.Remote.create(lifetime, function(s)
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
local function setManualSpam(value)
  return utils and utils.setConfig({ BlitzSpam = value == true }) or false
end
local function isManualSpamActive()
  return utils and utils.getConfigValue("BlitzSpam") == true or false
end
local function getStatus()
  local result = stats and stats.read() or { apCps = 0, apMaxCps = 0, spamCps = 0 }
  local fresh = status.observedAt and workspace:GetServerTimeNow() - status.observedAt <= 0.45
  result.ballSpeed, result.clash = fresh and status.ballSpeed or nil, fresh and status.clash or false
  result.duel = fresh and status.duel or false
  result.inMatch = fresh and status.inMatch == true or false
  result.distance, result.startDistance = status.distance, status.startDistance
  result.autoActive = status.autoActive == true
  result.dynamicActive = status.dynamicActive == true
  result.autoGate, result.autoInputGate = status.autoGate, status.autoInputGate
  result.autoDistance, result.autoRangeMin, result.autoRangeMax = status.autoDistance, status.autoRangeMin, status.autoRangeMax
  result.dynamicGate, result.dynamicLastDeactivation = status.dynamicGate, status.dynamicLastDeactivation
  result.lastActivation, result.lastDeactivation = status.lastActivation, status.lastDeactivation
  return result
end
local function teardownCombat()
  if scope then
    scope.destroy()
    scope = nil
  end
  return true
end
local function setupCombat(api)
  teardownCombat()
  local deps = api.import("games/blitz-ball/deps").build(api)
  utils = deps.Utils
  stats, status = deps.Stats.create(), {}
  local player = api.player
  local lifetime = deps.Lifetime.scope()
  scope = lifetime
  local function start()
    local attempt = lifetime.child()
    local ok, reason = pcall(watch, attempt, player, deps)
    if not ok and lifetime.alive then
      attempt.destroy()
      api.log("blitz-ball.setup", tostring(reason))
      lifetime.delay(2, start)
    end
  end
  lifetime.defer(start)
  return true
end
function Wiring.attach(declaration)
  declaration.fingerprint = native.fingerprint
  declaration.readouts = telemetry.create({ getStatus = getStatus })
  declaration.controls = {
    setManualSpam = setManualSpam,
    isManualSpamActive = isManualSpamActive,
  }
  declaration.actions = {
    manualSpam = {
      onToggle = function(api, enabled, context)
        if context and context.desktop then
          if api.config.get("BlitzManualMode") == "Hold" then
            return false
          end
          context.setPrimaryActive(enabled)
        elseif context then
          context.showPrimary(enabled)
        end
        return true
      end,
      state = function(api, context)
        if context and context.desktop then
          return isManualSpamActive()
        end
        return api.config.get("BlitzMiniSpamVisible") == true
      end,
      resolve = function(component, context)
        if not (context and context.desktop) then
          component.key = "BlitzMiniSpamVisible"
        end
        component.silentShortcut = true
      end,
    },
  }
  declaration.miniVisibility = {
    BlitzMiniSpamVisible = function()
      return apiRef ~= nil and apiRef.config.get("BlitzManualUIOnDuel") == true and getStatus().duel == true
    end,
  }
  declaration.updateBlocked = function()
    return getStatus().inMatch == true
  end
  declaration.onLoad = function(api)
    apiRef = api
    setupCombat(api)
    audio.setup(api)
    respawn.setup(api)
  end
  declaration.onUnload = function()
    teardownCombat()
    audio.teardown()
    respawn.teardown()
    apiRef = nil
  end
end

-- module
return Wiring
