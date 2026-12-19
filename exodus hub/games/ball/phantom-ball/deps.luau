-- [[ phantom deps ]]
--!optimize 2
-- Composition helper: builds the dependency table the phantom modules
-- were written against, from the public api only (sibling imports by id
-- plus small adapters for Utils/Lifetime/Events/InputMode/Options).
-- Each module's setup(api) calls build(api); init calls setup in
-- dependency order. Logic inside the modules is unchanged.

local KEYS = {
  "APMaxCpsVisible",
  "AutoClashUpDash",
  "AutoDark",
  "AutoDashKeybind",
  "AutoFierce",
  "AutoParry",
  "AutoParryFactor03Applied",
  "AutoParryFactor08Applied",
  "AutoParryLabFactorApplied",
  "AutoParryWindowFactor",
  "AutoSpam",
  "CPF",
  "CPS",
  "ClashBallVisible",
  "ClashBallX",
  "ClashBallY",
  "ClashDistanceVisible",
  "ClashGateInfoVisible",
  "ClashKeybind",
  "ClashTravelTimeVisible",
  "ClickMethod",
  "DarkBallVisible",
  "DarkBallX",
  "DarkBallY",
  "DarkKeybind",
  "DistanceInfoKeybind",
  "DynamicParry",
  "DynamicParryDeactivation",
  "DynamicParryKey",
  "DynamicParryMode",
  "EmoteKeybind",
  "ExplosionKeybind",
  "FierceKeybind",
  "GateInfoKeybind",
  "Keybind",
  "MS",
  "ManualSpamEnabled",
  "ManualSpamMode",
  "ManualSpamUIOnDuel",
  "MiniSpamHeight",
  "MiniSpamInvisible",
  "MiniSpamScale",
  "MiniSpamScaleLocked",
  "MiniSpamVisible",
  "MiniSpamWidth",
  "MiniX",
  "MiniY",
  "ParryBallVisible",
  "ParryBallX",
  "ParryBallY",
  "ParryKeybind",
  "ParryOnDeath",
  "PhantomRemoveSwordSounds",
  "SpamKeybind",
  "SpamRateMode",
  "SwordKeybind",
  "TravelInfoKeybind",
  "UpDashBallVisible",
  "UpDashBallX",
  "UpDashBallY",
  "UpDashKeybind",
  "clashMiniScale",
  "clashMiniSquare",
  "darkMiniScale",
  "darkMiniSquare",
  "dashMiniScale",
  "dashMiniSquare",
  "manualMiniScale",
  "manualMiniSquare",
  "parryMiniScale",
  "parryMiniSquare",
}

local function event(name, report)
  local first, last, snapshot
  local created = {}
  function created.connect(callback)
    assert(type(callback) == "function", "Event callback required")
    local connection = { Connected = true, callback = callback, previous = last }
    function connection:Disconnect()
      if not self.Connected then
        return
      end
      self.Connected = false
      if self.previous then
        self.previous.next = self.next
      else
        first = self.next
      end
      if self.next then
        self.next.previous = self.previous
      else
        last = self.previous
      end
      self.previous, self.next, self.callback, snapshot = nil, nil, nil, nil
    end
    if last then
      last.next = connection
    else
      first = connection
    end
    last, snapshot = connection, nil
    return connection
  end
  function created.emit(...)
    if not snapshot then
      snapshot = {}
      local connection = first
      while connection do
        snapshot[#snapshot + 1] = connection
        connection = connection.next
      end
    end
    local dispatch = snapshot
    for _, connection in ipairs(dispatch) do
      if connection.Connected then
        local ok, reason = pcall(connection.callback, ...)
        if not ok then
          if report then
            pcall(report, name, reason)
          else
            warn("[" .. tostring(name) .. "] " .. tostring(reason))
          end
        end
      end
    end
  end
  function created.clear()
    while last do
      last:Disconnect()
    end
  end
  return created
end

local function inputMode(api)
  local input = game:GetService("UserInputService")
  local gui = game:GetService("GuiService")
  return {
    get = function()
      local ok, preferred = pcall(function()
        return input.PreferredInput
      end)
      local name = ok and preferred and preferred.Name
      if name == "Touch" then
        return "touch"
      end
      if name == "Gamepad" or name == "MicroGamepad" then
        return "gamepad"
      end
      if name == "KeyboardAndMouse" or input.KeyboardEnabled or input.MouseEnabled then
        return "pointer"
      end
      if input.GamepadEnabled then
        return "gamepad"
      end
      return input.TouchEnabled and "touch" or "pointer"
    end,
    isBlocked = function()
      local captured = api.ui and api.ui.isInputCaptured and api.ui.isInputCaptured() == true
      return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen == true or gui.SelectedObject ~= nil or captured
    end,
  }
end

local Deps = {}

function Deps.build(api)
  local Runtime = api.import("universal/runtime")
  -- One observer over every known key instead of one per key: config
  -- delivers the filtered changes table, which is what callbacks scan.
  local knownKeys
  local function observeAll(callback)
    if not knownKeys then
      knownKeys = {}
      for _, key in ipairs(KEYS) do
        if api.config.has(key) then
          knownKeys[#knownKeys + 1] = key
        end
      end
    end
    if #knownKeys == 0 then
      local observer = { Connected = true }
      function observer:Disconnect()
        self.Connected = false
      end
      return observer
    end
    return api.config.observe(knownKeys, callback)
  end
  local utils = {
    getConfigValue = api.config.get,
    setConfig = function(values)
      for key, value in pairs(values) do
        api.config.set(key, value)
      end
      return true
    end,
    observeConfig = observeAll,
    getLocalPlayer = function()
      return api.player
    end,
    getPlayers = function()
      return game:GetService("Players")
    end,
    getWorkspace = function()
      return game:GetService("Workspace")
    end,
    getReplicatedStorage = function()
      return game:GetService("ReplicatedStorage")
    end,
    getRunService = function()
      return game:GetService("RunService")
    end,
    isActive = api.isActive,
    recordError = api.log,
    recordTransition = function(source, fromState, toState, reason)
      api.log(source, ("transition %s -> %s (%s)"):format(tostring(fromState), tostring(toState), tostring(reason)))
    end,
    isFiniteNumber = function(value)
      return type(value) == "number" and value == value and value > -math.huge and value < math.huge
    end,
    now = os.clock,
    apiVersion = function()
      return 1
    end,
    trackGlobal = function(connection)
      return api.scope.add(connection)
    end,
    untrackGlobal = function() end,
    trackCharacter = function(connection)
      return api.scope.add(connection)
    end,
    untrackCharacter = function() end,
  }
  local function sibling(name)
    return api.import("games/ball/phantom-ball/" .. name)
  end
  return {
    Utils = utils,
    Lifetime = {
      scope = function()
        return Runtime.childScope(api.scope)
      end,
    },
    Events = { create = event },
    Profiler = {
      begin = function()
        return os.clock()
      end,
      finish = function() end,
    },
    InputMode = inputMode(api),
    Options = {
      get = api.config.get,
      isEnabled = function(key)
        return api.config.get(key) == true
      end,
      observe = function(keys, callback)
        local observer = api.config.observe(keys, function()
          callback()
        end)
        return observer
      end,
    },
    NativeAbility = {
      create = function(ability, options)
        local native = api.ui and api.ui.nativeAbility
        if native and native.create then
          return native.create(api.scope, ability, options)
        end
        return { destroy = function() end, setState = function() end }
      end,
      reveal = function(ability)
        local native = api.ui and api.ui.nativeAbility
        if native and native.reveal then
          return native.reveal(ability)
        end
      end,
    },
    Abilities = sibling("abilities"),
    AbilityGuard = sibling("ability_guard"),
    AutoDark = sibling("auto_dark"),
    AutoDash = sibling("auto_dash"),
    AutoFierce = sibling("auto_fierce"),
    AutoParry = sibling("auto_parry"),
    AutoSpam = sibling("auto_spam"),
    BallSync = sibling("ball_sync"),
    ClashStats = sibling("clash_stats"),
    Cooldown = sibling("cooldown"),
    Dash = sibling("dash"),
    DeflectGeometry = sibling("deflect_geometry"),
    DynamicParry = sibling("dynamic_parry"),
    GameInfo = sibling("game_info"),
    InputState = sibling("input_state"),
    Inventory = sibling("inventory_actions"),
    Latency = sibling("network_latency"),
    MatchState = sibling("match_state"),
    Motion = sibling("player_motion"),
    Movement = sibling("movement"),
    Native = sibling("native_api"),
    NativeAPI = sibling("native_api"),
    Observer = sibling("ball_observer"),
    Physics = sibling("ball_physics"),
    PlayerRegistry = sibling("player_registry"),
    Presence = sibling("presence"),
    Projection = sibling("ball_projection"),
    Remote = sibling("remote"),
    Rules = sibling("rules"),
    Snapshots = sibling("snapshots"),
    Targeting = sibling("targeting"),
    Training = sibling("training"),
    Trajectory = sibling("trajectory"),
  }
end

return Deps
