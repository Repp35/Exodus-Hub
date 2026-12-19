-- [[ spam ]]
--!optimize 2

-- state
local Spam = {}
local Utils
local Remote
local abilityAPI, constants, world
local AutoSpam
local DynamicParry
local spamObserver
local configObserver
local generation = 0
local running = false
local currentMode
local currentRate
local status = {
  phase = "stopped",
  lastRequestAt = 0,
  lastError = nil,
  lastErrorAt = -math.huge,
}
local samples, acceptedSamples = {}, {}
local head = 1
local tail = 0
local attempts = 0
local accepted = 0

-- flags
local values = { manual = false, automatic = false, dynamic = false }
local changedListeners = {}
local changedReport
local changed = {}

-- helpers
function changed.connect(callback)
  local connection = { Connected = true, callback = callback }
  function connection:Disconnect()
    if not self.Connected then
      return
    end
    self.Connected = false
    local index = table.find(changedListeners, self)
    if index then
      table.remove(changedListeners, index)
    end
  end
  changedListeners[#changedListeners + 1] = connection
  return connection
end
function changed.emit()
  local snapshot = table.clone(changedListeners)
  for _, connection in ipairs(snapshot) do
    if connection.Connected then
      local ok, reason = pcall(connection.callback)
      if not ok then
        if changedReport then
          pcall(changedReport, "Phantom.Input", reason)
        else
          warn("[Phantom.Input] " .. tostring(reason))
        end
      end
    end
  end
end
function changed.clear()
  for _, connection in ipairs(table.clone(changedListeners)) do
    connection:Disconnect()
  end
end
local function setFlag(key, value)
  value = value == true
  if values[key] == value then
    return false
  end
  values[key] = value
  changed.emit()
  return true
end
function Spam.isManualSpamActive()
  return values.manual
end
function Spam.isAutoSpamActive()
  return values.automatic
end
function Spam.isDynamicSpamActive()
  return values.dynamic
end
function Spam.isSpamActive()
  return values.manual or values.automatic or values.dynamic
end
function Spam.setManualSpamActive(value)
  return setFlag("manual", value)
end
function Spam.setAutoSpamActive(value)
  return setFlag("automatic", value)
end
function Spam.setDynamicSpamActive(value)
  return setFlag("dynamic", value)
end
function Spam.stopAllSpam()
  local didChange = Spam.isSpamActive()
  for key in pairs(values) do
    values[key] = false
  end
  if didChange then
    changed.emit()
  end
  return true
end
function Spam.observeSpam(callback)
  return changed.connect(callback)
end
function Spam.normalizeSpamRate(value, fallback)
  local number = tonumber(value) or tonumber(fallback) or 0
  return number == number and number < math.huge and math.max(0, number) or 0
end

-- delay
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
function Spam.getMinimumSpamInterval()
  return constants.parry.MIN_INTERVAL
end
function Spam.getAutoSpamDelay()
  local ability = abilityAPI.getDeflectAbility()
  if not ability then
    return nil
  end
  local time = os.clock()
  local last = ability.LastDeflectCallAt or ability.LastPressClock
  local delay = finite(last) and math.max(0, constants.parry.MIN_INTERVAL - (time - last)) or 0
  local limit = world:GetAttribute("CPS_LIMIT")
  if not finite(limit) then
    limit = constants.parry.CPS_LIMIT
  end
  limit = math.floor(limit)
  if limit <= 0 then
    return nil
  end
  local clicks = ability.ClickInstances
  if type(clicks) ~= "table" then
    return nil
  end
  if #clicks >= limit then
    local remaining
    for _, click in ipairs(clicks) do
      if type(click) == "table" and finite(click.Time) then
        remaining = remaining and math.min(remaining, click.Time) or click.Time
      end
    end
    if not remaining then
      return nil
    end
    delay = math.max(delay, remaining > 0 and remaining or 1 / 240)
  end
  return delay
end

-- statistics
local function clearSamples()
  table.clear(samples)
  table.clear(acceptedSamples)
  head, tail = 1, 0
  attempts, accepted = 0, 0
end
local function expireSamples(now)
  while head <= tail and now - samples[head] >= 1 do
    attempts -= 1
    if acceptedSamples[head] then
      accepted -= 1
    end
    samples[head], acceptedSamples[head] = nil, nil
    head += 1
  end
  if head > tail then
    clearSamples()
  elseif head > 128 then
    local count = tail - head + 1
    table.move(samples, head, tail, 1)
    table.move(acceptedSamples, head, tail, 1)
    for i = count + 1, tail do
      samples[i], acceptedSamples[i] = nil, nil
    end
    head, tail = 1, count
  end
end
local function recordSample(wasAccepted)
  local now = os.clock()
  expireSamples(now)
  tail += 1
  samples[tail], acceptedSamples[tail] = now, wasAccepted
  attempts += 1
  if wasAccepted then
    accepted += 1
  end
end

-- rate
local function getRate()
  local mode = Utils.getConfigValue("SpamRateMode")
  if mode ~= "Auto" and mode ~= "CPF" and mode ~= "CPS" and mode ~= "MS" then
    mode = "CPS"
  end
  if mode == "Auto" then
    return mode, 1
  end
  local rate = tonumber(Utils.getConfigValue(mode)) or 0
  if rate ~= rate or rate <= 0 or rate == math.huge then
    return mode, 0
  end
  if mode == "MS" then
    rate = 1000 / rate
  end
  if rate == math.huge then
    return mode, 0
  end
  return mode, rate
end

-- status
local function transition(phase, reason)
  if status.phase == phase then
    return
  end
  local previous = status.phase
  status.phase = phase
  if Utils and type(Utils.recordTransition) == "function" then
    pcall(Utils.recordTransition, "Spam", previous, phase, reason)
  end
end
local function stop(reason)
  generation += 1
  running, currentMode, currentRate = false, nil, nil
  transition("stopped", reason)
end
local function reportError(utils, err)
  status.lastError = tostring(err)
  local now = os.clock()
  if now - status.lastErrorAt < 1 then
    return
  end
  status.lastErrorAt = now
  local ok, message = pcall(utils.recordError, "Spam", status.lastError)
  if not ok then
    warn("[Spam] " .. tostring(message))
  end
end

-- engine
local function run(token, mode, rate, U, R, A, D)
  local heartbeat = U.getRunService().Heartbeat
  local function active()
    return token == generation and U.isActive() and (Spam.isManualSpamActive() or Spam.isAutoSpamActive() or Spam.isDynamicSpamActive())
  end
  local function canSend()
    if not active() then
      return false
    end
    if Spam.isDynamicSpamActive() then
      return D.canSend()
    end
    if Spam.isManualSpamActive() then
      return A.canSendManual()
    end
    return A.canSend()
  end
  local prepared = type(R.prepareParry) == "function" and R.prepareParry(canSend) or function()
    return R.fireParry(1, canSend)
  end
  local function dispatch()
    if Spam.isDynamicSpamActive() then
      return R.fireNativeParry(canSend)
    end
    return prepared()
  end
  local function send()
    if not active() then
      return false
    end
    local requestedAt = os.clock()
    local result, detail = dispatch()
    if token ~= generation or (result == false and detail == "Deflect cancelado") then
      return false
    end
    recordSample(result == true)
    status.lastRequestAt = math.max(status.lastRequestAt, requestedAt)
    if result == true then
      status.lastError = nil
    elseif result == false then
      status.lastError = nil
    else
      reportError(U, detail or "Remote.fireParry indisponível")
    end
    return true
  end

  -- readiness
  local function autoReady()
    local delay = Spam.getAutoSpamDelay()
    local minimum = Spam.getMinimumSpamInterval()
    if type(minimum) ~= "number" or minimum ~= minimum or minimum <= 0 or minimum == math.huge then
      minimum = 0.0301
    end
    return (delay == nil or (type(delay) == "number" and delay == delay and delay <= 0)) and os.clock() - status.lastRequestAt >= minimum
  end
  if mode == "CPF" then
    local credit, frameId, frameDuration = 0, 0, 1 / 60
    local lastSent, lastSpacing
    while active() do
      frameId += 1
      local owner, started = frameId, os.clock()
      credit += rate
      local count = math.floor(credit)
      credit -= count
      if count > 0 then
        local spacing = frameDuration / count
        local expires = started + frameDuration
        local function slot(index)
          if owner ~= frameId or not active() then
            return
          end
          local now = os.clock()
          if now >= expires or index >= count then
            return
          end
          local due = started + index * spacing
          if now < due then
            task.delay(due - now, slot, index)
            return
          end
          if not lastSent or now - lastSent + 1e-9 >= math.max(spacing, lastSpacing or 0) then
            local ok, sent = pcall(send)
            if not ok then
              reportError(U, sent)
              return
            end
            if sent then
              lastSent, lastSpacing = os.clock(), spacing
            end
          end
          local nextIndex = math.max(index + 1, math.floor((os.clock() - started) / spacing) + 1)
          if nextIndex < count then
            task.delay(math.max(0, started + nextIndex * spacing - os.clock()), slot, nextIndex)
          end
        end
        slot(0)
      end
      local before = os.clock()
      local dt = heartbeat:Wait()
      local elapsed = os.clock() - before
      if type(dt) == "number" and dt == dt and dt > 0 then
        frameDuration = dt
      elseif elapsed > 0 then
        frameDuration = elapsed
      end
    end
    frameId += 1
    return
  end

  -- pacing
  local function interval()
    local requested
    if mode == "Auto" then
      requested = Spam.getMinimumSpamInterval()
      if type(requested) ~= "number" or requested ~= requested or requested <= 0 or requested == math.huge then
        requested = 0.0301
      end
    else
      requested = 1 / rate
    end
    return requested
  end
  local nextAt = math.max(os.clock(), status.lastRequestAt > 0 and status.lastRequestAt + interval() or 0)
  while active() do
    local now = os.clock()
    if now >= nextAt then
      if (mode ~= "Auto" or autoReady()) and send() then
        nextAt = os.clock() + interval()
      else
        nextAt = now + interval()
      end
    end
    if not active() then
      break
    end
    task.wait(math.max(0, nextAt - os.clock()))
  end
end

-- synchronization
local function sync()
  if not Utils or not Remote then
    return
  end
  local mode, rate = getRate()
  local enabled = Utils.isActive() and rate > 0 and (Spam.isManualSpamActive() or Spam.isAutoSpamActive() or Spam.isDynamicSpamActive())
  if not enabled then
    if running then
      stop("spam_disabled")
    end
    return
  end
  if running and currentMode == mode and currentRate == rate then
    return
  end
  if running then
    stop("rate_changed")
  end
  generation += 1
  local token = generation
  local U, R, A, D = Utils, Remote, AutoSpam, DynamicParry
  running = true
  currentMode, currentRate = mode, rate
  transition("running", "spam_active")
  task.defer(function()
    if token ~= generation then
      return
    end
    local ok, err = xpcall(function()
      run(token, mode, rate, U, R, A, D)
    end, function(message)
      return debug.traceback(tostring(message), 2)
    end)
    if token ~= generation then
      return
    end
    stop(ok and "spam_disabled" or "spam_error")
    if not ok then
      reportError(U, err)
      local retryToken = generation
      task.delay(0.03, function()
        if retryToken == generation and Utils == U and U.isActive() then
          sync()
        end
      end)
    end
  end)
end

-- lifecycle
function Spam.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  Spam.teardown()
  Utils = deps.Utils
  changedReport = Utils.recordError
  Remote = deps.SendMethod
  abilityAPI, constants, world = deps.AbilityInfo, deps.GameRules.constants, Utils.getWorkspace()
  AutoSpam = deps.AutoSpam
  DynamicParry = deps.DynamicParry
  spamObserver = Spam.observeSpam(sync)
  configObserver = Utils.observeConfig(function(changes)
    if changes and (changes.SpamRateMode ~= nil or changes.CPS ~= nil or changes.CPF ~= nil or changes.MS ~= nil) then
      sync()
    end
  end)
  Utils.trackGlobal(spamObserver)
  Utils.trackGlobal(configObserver)
  sync()
  return true
end
function Spam.resetState()
  Spam.setAutoSpamActive(false)
  stop("reset")
  status.lastError = nil
  status.lastErrorAt = -math.huge
  clearSamples()
  local token = generation
  task.defer(function()
    if token == generation then
      sync()
    end
  end)
end
function Spam.teardown()
  for key in pairs(values) do
    values[key] = false
  end
  changed.clear()
  stop("teardown")
  clearSamples()
  status.lastRequestAt = 0
  status.lastError = nil
  status.lastErrorAt = -math.huge
  if Utils then
    if spamObserver then
      Utils.untrackGlobal(spamObserver)
      spamObserver:Disconnect()
    end
    if configObserver then
      Utils.untrackGlobal(configObserver)
      configObserver:Disconnect()
    end
  end
  spamObserver, configObserver = nil, nil
  Utils, Remote, AutoSpam, DynamicParry = nil, nil, nil, nil
  abilityAPI, constants, world = nil, nil, nil
end
function Spam.getStatus()
  expireSamples(os.clock())
  return {
    schema = Utils and Utils.apiVersion() or 1,
    phase = status.phase,
    lastRequestAt = status.lastRequestAt,
    lastError = status.lastError,
    attemptsLastSecond = attempts,
    acceptedLastSecond = accepted,
    cpfFps = 0,
    cpfClicks = 0,
    cpfCompensation = false,
  }
end

-- module
return Spam
