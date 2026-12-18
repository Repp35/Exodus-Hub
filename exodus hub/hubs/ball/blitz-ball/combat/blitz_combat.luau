--!optimize 2
-- AP Lab ALT combat engine (Repp35/random-), adapted for Exodus configuration and lifetime.
local Combat = {}
local utils, scope, inputModule, prediction, native, rate, dynamicModule, statsModule, inputMode, nativeUI
local stats, status = nil, {}

local function watch(lifetime, player)
  local T, Flight, Rules, AbilityFlight, Preferences, Motion, Control = native.load()
  if not lifetime.alive then
    return
  end

  local Players = game:GetService("Players")
  local Collection = game:GetService("CollectionService")
  local Run = game:GetService("RunService")
  local uid = player.UserId
  local settings = {}
  local keys = {
    AP = "BlitzAutoParry",
    AutoSpam = "BlitzAutoSpam",
    Spam = "BlitzSpam",
  }
  local function readSettings()
    for name, key in pairs(keys) do
      settings[name] = utils.getConfigValue(key) == true
    end
    settings.rateMode = utils.getConfigValue("BlitzSpamRateMode")
    settings.cps = utils.getConfigValue("BlitzCPS")
    settings.cpf = utils.getConfigValue("BlitzCPF")
    settings.ms = utils.getConfigValue("BlitzMS")
    settings.method = utils.getConfigValue("BlitzClickMethod")
    settings.duelPanel = utils.getConfigValue("BlitzManualUIOnDuel") == true
    settings.distanceInfo = utils.getConfigValue("BlitzClashDistanceVisible") == true
  end
  readSettings()
  local snapshot, attempted
  local armUntil, nextReady = 0, 0
  local input = inputModule.create(player, Preferences, T)
  local dynamic = dynamicModule.create(lifetime, utils, player, input, inputMode, nativeUI)
  local frameDuration = 1 / 60
  local stepBusy = false
  local ping, pingAt, jitter = 0, 0, 0
  local function now() return workspace:GetServerTimeNow() end
  local function root(id)
    local character
    if id == 0 then
      character = Collection:GetTagged("RallyTrainingBot")[1]
    elseif type(id) == "number" then
      local p = Players:GetPlayerByUserId(id)
      character = p and p.Character
    end
    return character and character:FindFirstChild("HumanoidRootPart")
  end
  local function living()
    local c = player.Character
    local h = c and c:FindFirstChildOfClass("Humanoid")
    return h and h.Health > 0 and root(uid)
  end
  local function finite(x) return type(x) == "number" and x == x and math.abs(x) < math.huge end
  local function valid(s) return type(s) == "table" and finite(s.r) and finite(s.l) and finite(s.t) end
  local function legKey(s) return tostring(s.r) .. ":" .. tostring(s.l) .. ":" .. tostring(s.recovery) end
  local function accept(s)
    if not valid(s) then
      return false
    end
    local old = snapshot
    if old and (s.r < old.r or (s.r == old.r and (s.l < old.l or (s.l == old.l and s.t < old.t)))) then
      return false
    end
    if old and s.r == old.r and s.l == old.l and s.t == old.t and s.recovery == old.recovery and s.target == old.target and s.active == old.active then
      return false
    end
    if old and s.r ~= old.r then
      attempted, armUntil, nextReady = nil, 0, 0
      input.resetPress()
    elseif old and (s.l ~= old.l or s.recovery ~= old.recovery or s.target ~= old.target) then
      attempted, armUntil = nil, 0
      nextReady = finite(s.targetReady) and s.targetReady or 0
    end
    if not s.active then
      attempted, armUntil, nextReady = nil, 0, 0
    end
    snapshot = s
    stats.snapshot(s, uid)
    status.observedAt = s.t
    status.ballSpeed = finite(s.s) and s.s or nil
    local wasClash = status.clash
    status.clash = s.active == true and finite(s.clash) and s.clash > 0 and (s.target == uid or s.other == uid)
    if status.clash and not wasClash then
      status.startDistance, status.distance = nil, nil
    end
    if settings.distanceInfo and status.clash then
      local opponent = s.target == uid and s.other or s.target
      local mine, other = root(uid), root(opponent)
      if mine and other and mine ~= other then
        status.distance = (mine.Position - other.Position).Magnitude
        if not status.startDistance then
          status.startDistance = status.distance
        end
      end
    end
    status.duel = false
    if settings.duelPanel and s.active and type(s.players) == "table" and #s.players == 2 and table.find(s.players, uid) then
      local function alive(id)
        local part = root(id)
        local character = part and part.Parent
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        return humanoid and humanoid.Health > 0
      end
      status.duel = alive(s.players[1]) and alive(s.players[2]) and true or false
    end
    return true
  end
  lifetime.add(utils.observeConfig(readSettings))
  local function inClash(s) return finite(s.clash) and s.clash > 0 and (s.target == uid or s.other == uid) end
  -- One prediction per decision, native flight/curve/capture rules, no visual ball polling.
  local predict = prediction.create(T, Flight, Rules, AbilityFlight, root, uid)
  local function press(t, gap, mode, method)
    local sent, reason = input.press(t, gap, mode, method or settings.method)
    if sent then
      stats.record(mode)
    elseif mode == "Auto Spam" and reason ~= "rate limit" then
      status.autoGate = reason or "input unavailable"
    end
    return sent
  end
  local function tick()
    local t, me, s = now(), living(), snapshot
    local dynamicActive = dynamic.step(t, s)
    if not me then
      if status.autoActive then
        status.lastDeactivation = "player unavailable"
      end
      status.autoActive, status.autoGate = false, "player unavailable"
      return
    end
    local clash = s and inClash(s) or false
    local gap = rate.gap(settings.rateMode, settings.cps, settings.cpf, settings.ms, T, clash, frameDuration)
    local inRoster = s and type(s.players) == "table" and table.find(s.players, uid) ~= nil
    local validRound = s and s.active and inRoster and t - s.t <= 0.45 and not (s.serveAt and t < s.serveAt)
    local autoActive = validRound and not settings.Spam and not dynamicActive and settings.AutoSpam and clash and gap ~= math.huge or false
    local reason = settings.Spam and "manual spam priority"
      or not validRound and "waiting for an active round"
      or dynamicActive and "dynamic parry priority"
      or not settings.AutoSpam and "disabled"
      or not clash and "not in clash"
      or gap == math.huge and "rate disabled"
      or "active"
    if status.autoActive ~= autoActive then
      if autoActive then
        status.lastActivation = "clash"
      elseif status.autoActive then
        status.lastDeactivation = reason
      end
      status.autoActive = autoActive
    end
    status.autoGate = reason
    if settings.Spam then
      press(t, gap, "Spam")
      return
    end
    if not s or not s.active or not inRoster or t - s.t > 0.45 then
      return
    end
    if s.serveAt and t < s.serveAt then
      return
    end
    if dynamicActive then
      -- Native dispatch prevents synthetic key input from retriggering the hold controller.
      press(t, gap, "Dynamic", "Standard")
      return
    end
    if settings.AutoSpam and clash then
      press(t, gap, "Auto Spam")
      return
    end
    if not settings.AP or s.target ~= uid or s.clashTrailing == uid or not finite(s.s) then
      return
    end
    local key = legKey(s)
    if attempted == key and t < armUntil then
      return
    end
    local parryGap = clash and 1 / 40 or T.InputMinGap
    if t - input.lastPress() < parryGap then
      return
    end
    local cooldown = clash and 0 or (player:GetAttribute("BlockCooldownEndsAt") or 0)
    local ready = math.max(nextReady, s.targetReady or 0, cooldown, player:GetAttribute("BlockMissCooldownEndsAt") or 0)
    if t + (clash and T.ClashInputBuffer or T.DeflectInputBuffer) < ready then
      return
    end
    if not clash and (t < (player:GetAttribute("BlitzReturnUntil") or 0) or t < (player:GetAttribute("BlitzDrumArmedUntil") or 0)) then
      return
    end
    if t >= pingAt then
      pingAt = t + 0.5
      local ok, value = pcall(player.GetNetworkPing, player)
      if ok and finite(value) then
        jitter = jitter * 0.75 + math.abs(value - ping) * 0.25
        ping = value
      end
    end
    local dynamic = math.clamp(s.s / T.ClashMaxSpeed, 0, 1) * 0.09
    local lead = math.clamp(ping * 2 + jitter * 2 + 3 * T.Step + dynamic, 0.065, 0.28)
    if predict(s, me, t, lead) and press(t, parryGap, "AP") then
      attempted, armUntil = key, math.max(t, ready) + T.DeflectDuration
    end
  end
  local lastErrorAt = -math.huge
  local function safeTick()
    if not lifetime.alive or not utils.isActive() or stepBusy then
      return
    end
    stepBusy = true
    local ok, reason = pcall(tick)
    stepBusy = false
    if not ok and os.clock() - lastErrorAt >= 5 then
      lastErrorAt = os.clock()
      utils.recordError("blitz-ball.defense", tostring(reason))
    end
  end
  lifetime.connect(Motion.OnClientEvent, function(s)
    if accept(s) then
      safeTick()
    end
  end)
  lifetime.connect(Control.OnClientEvent, function(kind, a, b, c, d)
    if kind == "state" then
      accept(a)
    elseif kind == "result" and valid(c) then
      local current = snapshot
      if current and (c.r < current.r or (c.r == current.r and c.l < current.l)) then
        return
      end
      accept(c)
      if not snapshot or c.r ~= snapshot.r or c.l ~= snapshot.l then
        return
      end
      if finite(d) then
        nextReady = math.max(nextReady, d)
      end
      if b == "Too early" or b == "Window missed" or b == "Too late" or b == "Cooldown" then
        if not attempted or attempted == legKey(c) then
          attempted, armUntil = nil, 0
        end
      elseif b == "Returned" then
        -- A response for an older press must not clear a newer AP reservation.
        if attempted and attempted ~= legKey(snapshot) then
          attempted, armUntil = nil, 0
        end
      end
    end
    safeTick()
  end)
  local function sync()
    local ok, reason = pcall(function() Control:FireServer("sync") end)
    if not ok then
      utils.recordError("blitz-ball.sync", tostring(reason))
    end
  end
  lifetime.connect(player.CharacterAdded, function()
    snapshot, attempted, armUntil, nextReady = nil, nil, 0, 0
    stats.resetSnapshot()
    status.ballSpeed, status.clash, status.duel = nil, false, false
    input.resetPress()
    input.resetBackend()
    sync()
  end)
  lifetime.connect(Run.Heartbeat, function(dt)
    if type(dt) == "number" and dt > 0 and dt < 1 then
      frameDuration = dt
    end
    safeTick()
  end)
  lifetime.connect(Run.RenderStepped, safeTick)
  sync()
end

function Combat.stop() return utils.setConfig({ BlitzAutoParry = false, BlitzAutoSpam = false, BlitzSpam = false, BlitzDynamicParry = false }) end
function Combat.setManualSpam(value) return utils.setConfig({ BlitzSpam = value == true }) end
function Combat.isManualSpamActive() return utils and utils.getConfigValue("BlitzSpam") == true end
function Combat.getStatus()
  local result = stats and stats.read() or { apCps = 0, apMaxCps = 0, spamCps = 0 }
  local fresh = status.observedAt and workspace:GetServerTimeNow() - status.observedAt <= 0.45
  result.ballSpeed, result.clash = fresh and status.ballSpeed or nil, fresh and status.clash or false
  result.duel = fresh and status.duel or false
  result.distance, result.startDistance = status.distance, status.startDistance
  result.autoGate, result.lastActivation, result.lastDeactivation = status.autoGate, status.lastActivation, status.lastDeactivation
  return result
end
function Combat.setup(deps)
  Combat.teardown()
  utils = deps.Utils
  inputModule, prediction, native = deps.BlitzInput, deps.BlitzPrediction, deps.BlitzNative
  rate, dynamicModule, statsModule, inputMode, nativeUI = deps.BlitzRate, deps.BlitzDynamic, deps.BlitzStats, deps.InputMode, deps.NativeUI
  stats, status = statsModule.create(), {}
  local player = utils.getLocalPlayer()
  local lifetime = deps.Lifetime.scope()
  scope = lifetime
  local function start()
    local attempt = lifetime.child()
    local ok, reason = pcall(watch, attempt, player)
    if not ok and lifetime.alive then
      attempt.destroy()
      utils.recordError("blitz-ball.setup", tostring(reason))
      lifetime.delay(2, start)
    end
  end
  lifetime.defer(start)
  return true
end
function Combat.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  return true
end

Combat.__config = {
  schema = { BlitzAutoParry = "boolean", BlitzAutoSpam = "boolean", BlitzSpam = "boolean" },
  defaults = { BlitzAutoParry = true, BlitzAutoSpam = true, BlitzSpam = false },
}
Combat.__contract = {
  provides = { "setup", "teardown", "stop", "setManualSpam", "isManualSpamActive", "getStatus" },
  requires = {
    Utils = "utils",
    Lifetime = "lifetime",
    BlitzInput = "blitzinput",
    BlitzPrediction = "blitzprediction",
    BlitzNative = "blitznative",
    BlitzRate = "blitzrate",
    BlitzDynamic = "blitzdynamic",
    BlitzStats = "blitzstats",
    InputMode = "uiinputmode",
    NativeUI = "uinativeability",
  },
  requiresMethods = {
    Utils = { "getLocalPlayer", "getConfigValue", "observeConfig", "isActive", "setConfig", "recordError" },
    Lifetime = { "scope" },
    BlitzInput = { "create" },
    BlitzPrediction = { "create" },
    BlitzNative = { "load" },
    BlitzRate = { "gap" },
    BlitzDynamic = { "create" },
    BlitzStats = { "create" },
    InputMode = { "isBlocked" },
    NativeUI = { "createStateIndicator" },
  },
}
return Combat
