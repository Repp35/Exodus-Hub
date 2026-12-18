--!optimize 2
local BlitzInput = {}
function BlitzInput.setup() return true end
function BlitzInput.create(player, Preferences, T)
  local UIS = game:GetService("UserInputService")
  local virtual
  pcall(function() virtual = game:GetService("VirtualInputManager") end)
  local env = type(getgenv) == "function" and getgenv() or _G
  local getconnections = getfenv().getconnections or env.getconnections
  local lastPress = -math.huge
  local injecting, syntheticUntil = false, 0
  local backendAt, backend, backendAction, callbackRetry = 0, nil, nil, 0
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
    if t >= callbackRetry and action and type(getconnections) == "function" then
      local ok, list = pcall(getconnections, action.Pressed)
      if ok and type(list) == "table" then
        for _, c in ipairs(list) do
          local good, fn = pcall(function() return c.Function end)
          if good and type(fn) == "function" then
            backendAction = action
            backend = function()
              if not ctx.Parent or not ctx.Enabled then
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
        injecting, syntheticUntil = true, os.clock() + 0.01
        local ok = pcall(function()
          virtual:SendKeyEvent(true, key, false, game)
          virtual:SendKeyEvent(false, key, false, game)
        end)
        injecting = false
        return ok
      end
      return backend
    end
  end
  local function sendKey()
    if not virtual then
      return false
    end
    local key = getBlockKey()
    if not key or UIS:IsKeyDown(key) then
      return false
    end
    injecting, syntheticUntil = true, os.clock() + 0.01
    local ok = pcall(function()
      virtual:SendKeyEvent(true, key, false, game)
      virtual:SendKeyEvent(false, key, false, game)
    end)
    injecting = false
    return ok
  end
  local function sendMouse()
    if not virtual or UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
      return false
    end
    local location = UIS:GetMouseLocation()
    injecting, syntheticUntil = true, os.clock() + 0.01
    local ok = pcall(function()
      virtual:SendMouseButtonEvent(location.X, location.Y, 0, true, game, 0)
      virtual:SendMouseButtonEvent(location.X, location.Y, 0, false, game, 0)
    end)
    injecting = false
    return ok
  end
  local function press(t, gap, _mode, method)
    local missReady = player:GetAttribute("BlockMissCooldownEndsAt") or 0
    if t - lastPress + 1e-5 < gap then
      return false, "rate limit"
    end
    if t + T.DeflectInputBuffer < missReady then
      return false, "miss cooldown"
    end
    if UIS:GetFocusedTextBox() or player:GetAttribute("CapturingCombatKey") == true then
      return false, "input capture"
    end
    local fn
    if method == "Key" then
      fn = sendKey
    elseif method == "Mouse" then
      fn = sendMouse
    else
      fn = resolveBackend(t)
    end
    if not fn then
      return false, "input method unavailable"
    end
    local ok, sent = pcall(fn)
    if not ok or not sent then
      if not ok and (method == nil or method == "Standard") then
        if backendAction then
          callbackRetry = t + 5
        end
        backend, backendAt = nil, t
      end
      return false, ok and "input method unavailable" or "input method failed"
    end
    lastPress = t
    return true
  end
  return {
    press = press,
    lastPress = function() return lastPress end,
    isInjecting = function() return injecting or os.clock() < syntheticUntil end,
    isNativeKey = function(key)
      if key == nil then
        return false
      end
      for _, pref in ipairs({ "Block1", "Block2" }) do
        local name = Preferences.clean(pref, Preferences.read(player, pref))
        if type(name) == "string" and name ~= "" and key.Name == name then
          return true
        end
      end
      return false
    end,
    resetPress = function() lastPress = -math.huge end,
    resetBackend = function()
      backendAt, backend, backendAction, callbackRetry = 0, nil, nil, 0
    end,
  }
end
BlitzInput.__contract = { provides = { "setup", "create" }, requires = {} }
return BlitzInput
