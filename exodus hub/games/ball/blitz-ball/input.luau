-- [[ games/ball/blitz-ball/input ]]
--!optimize 2
local BlitzInput = {}
function BlitzInput.create(player, Preferences, T, envGet)
  local UIS = game:GetService("UserInputService")
  local virtual
  pcall(function()
    virtual = game:GetService("VirtualInputManager")
  end)
  local getgenvFn = envGet and envGet("getgenv")
  local env = type(getgenvFn) == "function" and getgenvFn() or _G
  local getconnections = (envGet and envGet("getconnections")) or env.getconnections
  local lastPress = -math.huge
  local injecting, syntheticUntil = false, 0
  local backendAt, backend, backendAction, callbackRetry = 0, nil, nil, 0
  local function getBlockKey()
    for _, pref in ipairs({ "Block1", "Block2" }) do
      local name = Preferences.clean(pref, Preferences.read(player, pref))
      if type(name) == "string" and name ~= "" then
        local ok, key = pcall(function()
          return Enum.KeyCode[name]
        end)
        if ok and key and key ~= Enum.KeyCode.Unknown and key ~= Enum.KeyCode.None then
          return key
        end
      end
    end
  end
  -- RallyClient binds native Block button InputBegan handlers (dump).
  -- Call only a closure proven to belong to RallyClient; otherwise use native key input.
  local function nativeButton()
    local gui = player:FindFirstChildOfClass("PlayerGui")
    local interface = gui and gui:FindFirstChild("Interface")
    local function path(node, ...)
      for _, name in ipairs({ ... }) do
        node = node and node:FindFirstChild(name)
      end
      return node
    end
    return {
      path(interface, "MobileUI", "Buttons", "Jump", "BLOCK", "Button"),
      path(interface, "HUD", "Bottom", "Abilities", "Block", "Button"),
    }
  end
  local function resolveBackend(t)
    if backend and backendAction and backendAction.Parent then
      return backend
    end
    if backend and not backendAction and t < backendAt then
      return backend
    end
    backendAt = t + 0.5
    backend, backendAction = nil, nil
    if t >= callbackRetry and type(getconnections) == "function" then
      for _, button in pairs(nativeButton()) do
        if button and button:IsA("GuiButton") and button.Parent then
          local ok, connections = pcall(getconnections, button.InputBegan)
          if ok and type(connections) == "table" then
            for _, connection in ipairs(connections) do
              local good, fn = pcall(function()
                return connection.Function
              end)
              if good and type(fn) == "function" then
                local envOK, owner = pcall(function()
                  local fnEnv = envGet and envGet("getfenv") and envGet("getfenv")(fn)
                  return fnEnv and fnEnv.script
                end)
                if envOK and owner and owner.Name == "RallyClient" then
                  backendAction = button
                  backend = function()
                    if not button.Parent then
                      return false
                    end
                    -- The native handler only reads UserInputType from this event.
                    fn({ UserInputType = Enum.UserInputType.Touch })
                    return true
                  end
                  return backend
                end
              end
            end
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
    if (T and _mode == "Auto Spam" and t < missReady) or (t + T.DeflectInputBuffer < missReady) then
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
    lastPress = function()
      return lastPress
    end,
    isInjecting = function()
      return injecting or os.clock() < syntheticUntil
    end,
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
    resetPress = function()
      lastPress = -math.huge
    end,
    resetBackend = function()
      backendAt, backend, backendAction, callbackRetry = 0, nil, nil, 0
    end,
  }
end
return BlitzInput
