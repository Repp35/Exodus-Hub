-- [[ combat loop ]]
--!optimize 2

-- code
local CombatLoop = {}
local utils
local gameInfo
local profiler
local autoSpam
local autoParry
local autoDash
local autoDark, dynamicParry
local flags = {}
local fierce
local cooldown
local matchState
local scope
local running = false
local pendingPulse
local errorAt = {}
local function invoke(name, callback, ...)
  if not utils or not profiler then
    return
  end
  local metrics, reporting = profiler, utils
  local started = metrics.begin(name)
  local ok, message = pcall(callback, ...)
  metrics.finish(name, started)
  if not ok then
    local now = os.clock()
    if not errorAt[name] or now - errorAt[name] >= 1 then
      errorAt[name] = now
      reporting.recordError(name, message)
    end
  end
end
local function dispatch(data, dt)
  if not utils or not utils.isActive() then
    return
  end
  local info, spam, parry, rescue, cd, dash = gameInfo, autoSpam, autoParry, fierce, cooldown, autoDash
  -- Packets always start a fresh evaluation; ordinary pulses may reuse a
  -- snapshot inside its existing freshness budget.
  info.beginEvaluation(data == nil or data.Source == "target" or data.Source == "clash")
  cd.beginEvaluation()
  local automatic = flags.AutoSpam or spam.isActive()
  if flags.AutoParry or flags.AutoFierce or spam.isActive() or flags.DynamicParry then
    invoke("combat.cooldown", cd.step)
  end
  if data then
    if automatic then
      invoke("combat.autospam", spam.onBallSync, data)
    end
    if flags.AutoParry then
      invoke("combat.autoparry", parry.onBallSync, data)
    end
    if flags.AutoClashUpDash then
      invoke("combat.autodash", dash.onBallSync, data)
    end
  else
    if automatic then
      invoke("combat.autospam", spam.step, dt)
    end
    if flags.AutoParry then
      invoke("combat.autoparry", parry.step, dt)
    end
    if dt ~= nil then
      if flags.AutoClashUpDash then
        invoke("combat.autodash", dash.step)
      end
      if flags.DynamicParry then
        invoke("combat.dynamicparry", dynamicParry.step)
      end
      if flags.AutoDark then
        invoke("combat.autodark", autoDark.step)
      end
    end
  end
  if flags.AutoFierce then
    invoke("combat.fierce", rescue.onBallSync)
  end
  cd.endEvaluation()
  info.endEvaluation()
end
local function evaluate(data, dt)
  if running then
    return
  end
  pendingPulse = nil
  running = true
  local info, reporting = gameInfo, utils
  local ok, reason = pcall(dispatch, data, dt)
  running = false
  if not ok then
    if cooldown then
      pcall(cooldown.endEvaluation)
    end
    if info then
      pcall(info.endEvaluation)
    end
    if reporting then
      reporting.recordError("CombatLoop", reason)
    end
  end
end
-- Attribute/cooldown/rally notifications can all describe one engine update.
-- Coalesce them without delaying real packets, simulation ticks or deadlines.
local function requestPulse()
  if pendingPulse or not scope or not scope.alive then
    return
  end
  local owner = scope
  local token = {}
  pendingPulse = token
  task.defer(function()
    if scope ~= owner or not owner.alive or pendingPulse ~= token then
      return
    end
    pendingPulse = nil
    evaluate()
  end)
end
function CombatLoop.pulse(dt) evaluate(nil, dt) end
function CombatLoop.onBallSync(data) evaluate(data) end
function CombatLoop.teardown()
  if autoParry then
    autoParry.setWakeHandler(nil)
  end
  if scope then
    scope.destroy()
    scope = nil
  end
  running, pendingPulse = false, nil
  table.clear(errorAt)
  utils, gameInfo, profiler, autoSpam, autoParry, fierce, cooldown, autoDash, matchState = nil, nil, nil, nil, nil, nil, nil, nil, nil
  autoDark, dynamicParry = nil, nil
  table.clear(flags)
end
function CombatLoop.setup(deps)
  CombatLoop.teardown()
  utils, gameInfo, profiler, matchState = deps.Utils, deps.GameInfo, deps.Profiler, deps.MatchState
  autoSpam, autoParry, fierce, cooldown, autoDash = deps.AutoSpam, deps.AutoParry, deps.AutoFierce, deps.Cooldown, deps.AutoDash
  autoDark, dynamicParry = deps.AutoDark, deps.DynamicParry
  for _, key in ipairs({ "AutoSpam", "AutoParry", "AutoFierce", "AutoClashUpDash", "DynamicParry", "AutoDark" }) do
    flags[key] = utils.getConfigValue(key) == true
  end
  autoParry.setWakeHandler(CombatLoop.pulse)
  scope = deps.Lifetime.scope()
  local service = utils.getRunService()
  scope.connect(service.PostSimulation or service.Heartbeat, CombatLoop.pulse)
  if service.PreSimulation then
    scope.connect(service.PreSimulation, function(dt)
      if autoParry.isDeadlineDue() then
        CombatLoop.pulse()
      end
    end)
  end
  scope.add(gameInfo.observeTraining(requestPulse))
  scope.add(cooldown.observeDeflect(requestPulse))
  scope.add(matchState.observeRally(requestPulse))
  scope.add(utils.observeConfig(function(changes)
    local changed = false
    for key in pairs(flags) do
      if changes[key] ~= nil then
        flags[key], changed = changes[key] == true, true
      end
    end
    if changes.AutoClashUpDash == false then
      autoDash.onBallSync()
    end
    if changed then
      requestPulse()
    end
  end))
  return true
end
CombatLoop.__contract = {
  requires = {
    Utils = "utils",
    GameInfo = "gameinfo",
    Profiler = "profiler",
    Lifetime = "lifetime",
    AutoSpam = "autospam",
    AutoParry = "autoparry",
    AutoDash = "autodash",
    AutoDark = "autodark",
    DynamicParry = "dynamicparry",
    AutoFierce = "autofierce",
    Cooldown = "cooldown",
    MatchState = "matchstate",
  },
  requiresMethods = {
    Utils = { "isActive", "getRunService", "recordError", "observeConfig", "getConfigValue" },
    GameInfo = { "beginEvaluation", "endEvaluation", "observeTraining" },
    Profiler = { "begin", "finish" },
    Lifetime = { "scope" },
    AutoSpam = { "step", "onBallSync", "isActive" },
    AutoParry = { "setWakeHandler", "step", "isDeadlineDue", "onBallSync" },
    AutoDash = { "onBallSync", "step" },
    AutoDark = { "step" },
    DynamicParry = { "step" },
    AutoFierce = { "onBallSync" },
    Cooldown = { "step", "observeDeflect", "beginEvaluation", "endEvaluation" },
    MatchState = { "observeRally" },
  },
  provides = { "setup", "teardown", "pulse", "onBallSync" },
  onBallSync = true,
}

return CombatLoop
