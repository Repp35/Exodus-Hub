--!optimize 2
-- Blitz Ball prediction adapted from Repp35/random- AP Lab ALT.
local Combat = {}
local utils, scope
local SPAM_GAP = 1 / 40

local function watch(lifetime, deps, player)
  local rs = game:GetService("ReplicatedStorage")
  local lab = assert(rs:WaitForChild("RallyLab", 12), "RallyLab indisponível")
  local function rallyModule(name) return require(assert(lab:WaitForChild(name, 5), name .. " indisponível")) end
  local T, Flight, Rules = rallyModule("Tuning"), rallyModule("Flight"), rallyModule("RallyRules")
  local AbilityFlight = rallyModule("AbilityFlight")
  local Preferences = require(assert(rs:WaitForChild("BlitzPreferences", 5), "BlitzPreferences indisponível"))
  local Motion = assert(lab:WaitForChild("Motion", 5), "Motion indisponível")
  local Control = assert(lab:WaitForChild("Control", 5), "Control indisponível")
  if not lifetime.alive then
    return
  end

  local Players = game:GetService("Players")
  local Collection = game:GetService("CollectionService")
  local UIS = game:GetService("UserInputService")
  local GuiService = game:GetService("GuiService")
  local inputMode = deps.InputMode
  local virtual
  pcall(function() virtual = game:GetService("VirtualInputManager") end)
  local env = type(getgenv) == "function" and getgenv() or _G
  local getConnections = env.getconnections or getfenv().getconnections
  local uid = player.UserId
  local settings = {}
  local keys = {
    AP = "BlitzAutoParry",
    AutoSpam = "BlitzAutoSpam",
    Spam = "BlitzSpam",
    ClickFX = "BlitzClickFX",
  }
  local function readSettings()
    for name, key in pairs(keys) do
      settings[name] = utils.getConfigValue(key) == true
    end
  end
  readSettings()
  local snapshot, attempted
  local armUntil, nextReady, lastPress = 0, 0, -math.huge
  local backendAt, backend, backendAction, callbackRetry = 0, nil, nil, 0
  local stepBusy = false
  local ping, pingAt, jitter = 0, 0, 0
  local activeTouch, touchRetryAt = nil, 0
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
  local function vec(x) return typeof(x) == "Vector3" end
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
      attempted, armUntil, nextReady, lastPress = nil, 0, 0, -math.huge
    elseif old and (s.l ~= old.l or s.recovery ~= old.recovery or s.target ~= old.target) then
      attempted, armUntil = nil, 0
      nextReady = finite(s.targetReady) and s.targetReady or 0
    end
    if not s.active then
      attempted, armUntil, nextReady = nil, 0, 0
    end
    snapshot = s
    return true
  end
  local function getBlockKey()
    for _, pref in ipairs({ "Block1", "Block2" }) do
      local name = Preferences.clean(pref, Preferences.read(player, pref))
      if type(name) == "string" and name ~= "" then
        local ok, key = pcall(function() return Enum.KeyCode[name] end)
        if ok and key and key ~= Enum.KeyCode.Unknown and key ~= Enum.KeyCode.None then
          return key
        end
      end
    end
  end
  local function resolveBackend(t)
    if t < backendAt and backend and (not backendAction or backendAction.Parent) then
      return backend
    end
    backendAt = t + 0.5
    backend, backendAction = nil, nil
    local ctx = player:FindFirstChild("BlitzBlock")
    local action = ctx and ctx:FindFirstChild("Block")
    if t >= callbackRetry and action and type(getConnections) == "function" then
      local ok, list = pcall(function() return getConnections(action.Pressed) end)
      if ok and type(list) == "table" then
        for _, c in ipairs(list) do
          local good, fn = pcall(function() return c.Function end)
          if good and type(fn) == "function" then
            backendAction = action
            backend = function()
              if not ctx.Parent or action.Parent ~= ctx or not ctx.Enabled then
                return false
              end
              fn()
              return true
            end
            return backend
          end
        end
      end
    end
    if virtual then
      backend = function()
        local key = getBlockKey()
        if not key or UIS:IsKeyDown(key) then
          return false
        end
        virtual:SendKeyEvent(true, key, false, game)
        virtual:SendKeyEvent(false, key, false, game)
        return true
      end
      return backend
    end
  end
  local function findPath(node, ...)
    for _, name in ipairs({ ... }) do
      node = node and node:FindFirstChild(name)
      if not node then
        return nil
      end
    end
    return node
  end
  local function visibleButton(button)
    if not button or not button:IsA("GuiButton") or not button.Interactable then
      return false
    end
    local node = button
    while node do
      if node:IsA("GuiObject") and not node.Visible then
        return false
      end
      if node:IsA("LayerCollector") and not node.Enabled then
        return false
      end
      node = node.Parent
    end
    return true
  end
  local function releaseTouch()
    local touch = activeTouch
    if not touch then
      return
    end
    activeTouch = nil
    pcall(function() virtual:SendTouchEvent(touch.id, Enum.UserInputState.End.Value, touch.x, touch.y) end)
  end
  lifetime.add(utils.observeConfig(function()
    readSettings()
    if not settings.ClickFX then
      releaseTouch()
    end
  end))
  local function tapBlock(t)
    if not virtual or t < touchRetryAt then
      return false
    end
    if activeTouch then
      releaseTouch()
    end
    local pg = player:FindFirstChildOfClass("PlayerGui")
    local ui = pg and pg:FindFirstChild("Interface")
    local mobile = findPath(ui, "MobileUI", "Buttons", "Jump", "BLOCK", "Button")
    local hud = findPath(ui, "HUD", "Bottom", "Abilities", "Block", "Button")
    local button = visibleButton(mobile) and mobile or (visibleButton(hud) and hud or nil)
    if not button then
      return false
    end
    local size = button.AbsoluteSize
    if size.X <= 0 or size.Y <= 0 then
      return false
    end
    local point = button.AbsolutePosition + size * 0.5
    local layer = button:FindFirstAncestorWhichIsA("ScreenGui")
    if layer and not layer.IgnoreGuiInset then
      local inset = GuiService:GetGuiInset()
      point += inset
    end
    local camera = workspace.CurrentCamera
    if camera and (point.X < 0 or point.Y < 0 or point.X >= camera.ViewportSize.X or point.Y >= camera.ViewportSize.Y) then
      return false
    end
    local touch = { id = 10001, x = point.X, y = point.Y }
    local ok = pcall(function() virtual:SendTouchEvent(touch.id, Enum.UserInputState.Begin.Value, touch.x, touch.y) end)
    if not ok then
      touchRetryAt = t + 5
      return false
    end
    activeTouch = touch
    lifetime.delay(0.012, function()
      if activeTouch == touch then
        releaseTouch()
      end
    end)
    return true
  end
  local function press(t, gap)
    local missReady = player:GetAttribute("BlockMissCooldownEndsAt") or 0
    if t - lastPress + 1e-5 < gap or t + T.DeflectInputBuffer < missReady or UIS:GetFocusedTextBox() or player:GetAttribute("CapturingCombatKey") == true then
      return false
    end
    if settings.ClickFX then
      local ok, sent = pcall(tapBlock, t)
      if ok and sent then
        lastPress = t
        return true
      end
    end
    local fn = resolveBackend(t)
    if not fn then
      return false
    end
    local ok, sent = pcall(fn)
    if not ok or not sent then
      if not ok then
        if backendAction then
          callbackRetry = t + 5
        end
        backend, backendAt = nil, t
      end
      return false
    end
    lastPress = t
    return true
  end
  local function inClash(s) return finite(s.clash) and s.clash > 0 and (s.target == uid or s.other == uid) end
  -- One prediction per decision, native flight/curve/capture rules, no visual ball polling.
  local function predict(s, me, t, horizon)
    if not vec(s.p) or not vec(s.d) or not finite(s.s) or not vec(s.aim) then
      return false
    end
    if s.serveAt and t < s.serveAt then
      return false
    end
    local kind = s.ability and s.ability.Kind
    if kind then
      return false
    end -- Native predictDeflect waits for scripted flight release.
    local pos, direction, speed, sim = s.p, s.d, s.s, s.t
    local center = me.Position
    local velocity = me.AssemblyLinearVelocity
    local isClash = (s.clash or 0) > 0
    local other = root(s.other)
    local otherAim = other and other.Position or s.otherAim
    local reach, contactRadius
    if isClash and vec(otherAim) then
      local separation = (center - otherAim).Magnitude
      reach = Rules.clashReach(separation)
      contactRadius = Rules.clashContactRadius(separation)
    end
    local contact = s.contact
    if finite(contact) then
      return contact <= t + horizon and t - contact <= T.LateWindow
    end
    if isClash and s.clashTrailing == uid then
      return false
    end
    local finish = math.min(t + horizon, s.t + 0.5)
    if finish <= s.t then
      return false
    end
    local duration = math.max(0, finish - s.t)
    local maxTravel = (math.max(speed, 0) + (finite(s.backBoost) and math.abs(s.backBoost) or T.CurveBackBoost) + T.Acceleration * duration) * duration
    local maxReach = math.max(T.BodyRadius + T.BallRadius + (reach or T.DeflectReach), contactRadius or 0)
    if (pos - center).Magnitude > maxReach + maxTravel + velocity.Magnitude * (duration + 0.1) then
      return false
    end
    local previousAim = s.aim
    -- Do not treat an old snapshot as a current contact before simulating its age.
    local bend = vec(s.bend) and s.bend or Vector3.zero
    local release = s.abilityRelease or 0
    local fastCatchUsed, tornadoApproach = s.fastCatchUsed, s.tornadoApproach
    local launched = s.launched or s.t
    while sim < finish do
      local dt = math.min(T.Step, finish - sim)
      if dt <= 0 then
        break
      end
      local when = sim + dt
      local aim = center + velocity * math.clamp(when - t, -0.1, horizon)
      local age = when - launched
      local steer = Rules.steerPoint(aim, bend, age, (aim - pos).Magnitude)
      local turn, boost = Rules.launchMotion(age, s.cameraLaunch, s.backBoost)
      local newPos, newDir, newSpeed = Flight.step(pos, direction, speed, steer, dt, s.speedLimit, aim, turn, boost)
      if contactRadius then
        newPos = Flight.clashTravel(pos, newPos, aim, contactRadius, age, dt)
      end
      local entry
      if tornadoApproach or (not fastCatchUsed and not isClash and newSpeed >= T.FastReturnDeflectSpeed) then
        entry = AbilityFlight.deflectEntry(pos, newPos, previousAim, aim)
        if entry then
          newPos = entry
          release = math.max(release, when + (tornadoApproach and T.TornadoDeflectGrace or T.FastReturnDeflectGrace))
          tornadoApproach, fastCatchUsed = false, true
        end
      end
      if not entry and when < release then
        newPos = AbilityFlight.limitApproach(pos, newPos, aim, T.BodyRadius + T.BallRadius, release - sim, dt)
      end
      local f
      if when >= release then
        f = Flight.legContactFraction(pos, newPos, previousAim, aim, contactRadius, age, dt)
      end
      if f ~= nil then
        local hitAt = sim + f * dt
        return hitAt >= t - T.LateWindow and hitAt <= t + horizon
      end
      pos, direction, speed, sim, previousAim = newPos, newDir, newSpeed, when, aim
      if when >= t and when <= finish and Flight.canDeflect(pos, direction, speed, aim, when, nil, reach) then
        return true
      end
    end
    return false
  end
  local function tick()
    if inputMode.isBlocked() or not utils.isActive() or not (settings.AP or settings.AutoSpam or settings.Spam) then
      return
    end
    local t = now()
    local me, s = living(), snapshot
    if not me or not s or not s.active or (type(s.players) ~= "table" or not table.find(s.players, uid)) or t - s.t > 0.45 then
      return
    end
    if s.serveAt and t < s.serveAt then
      return
    end
    local clash = inClash(s)
    if settings.Spam then
      press(t, SPAM_GAP)
      return
    end
    if settings.AutoSpam and clash then
      press(t, SPAM_GAP)
      return
    end
    if not settings.AP or not finite(s.s) or s.target ~= uid or s.clashTrailing == uid then
      return
    end
    local key = legKey(s)
    if attempted == key and t < armUntil then
      return
    end
    local gap = clash and SPAM_GAP or T.InputMinGap
    if t - lastPress < gap then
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
    if predict(s, me, t, lead) and press(t, gap) then
      attempted, armUntil = key, math.max(t, ready) + T.DeflectDuration
    end
  end
  local lastErrorAt = -math.huge
  local function safeTick()
    if not lifetime.alive or stepBusy then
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
  lifetime.add(releaseTouch)
  lifetime.connect(player.CharacterAdded, function()
    releaseTouch()
    snapshot, attempted, armUntil, nextReady, lastPress = nil, nil, 0, 0, -math.huge
    backendAt, backend, backendAction, callbackRetry = 0, nil, nil, 0
    sync()
  end)
  deps.Scheduler.connectPhysics(lifetime, safeTick)
  sync()
end

function Combat.stop() return utils.setConfig({ BlitzAutoParry = false, BlitzAutoSpam = false, BlitzSpam = false }) end
function Combat.setup(deps)
  Combat.teardown()
  utils = deps.Utils
  local player = utils.getLocalPlayer()
  local lifetime = deps.Lifetime.scope()
  scope = lifetime
  local function start()
    local attempt = lifetime.child()
    local ok, reason = pcall(watch, attempt, deps, player)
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
  schema = { BlitzAutoParry = "boolean", BlitzAutoSpam = "boolean", BlitzSpam = "boolean", BlitzClickFX = "boolean" },
  defaults = { BlitzAutoParry = true, BlitzAutoSpam = true, BlitzSpam = false, BlitzClickFX = false },
}
Combat.__contract = {
  provides = { "setup", "teardown", "stop" },
  requires = { Utils = "utils", Lifetime = "lifetime", Scheduler = "universalcontroller", InputMode = "uiinputmode" },
  requiresMethods = {
    Utils = { "getLocalPlayer", "getConfigValue", "observeConfig", "isActive", "setConfig", "recordError" },
    Lifetime = { "scope" },
    Scheduler = { "connectPhysics" },
    InputMode = { "isBlocked" },
  },
}
return Combat
