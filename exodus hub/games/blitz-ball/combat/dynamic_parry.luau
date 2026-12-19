-- [[ dynamic_parry ]]
--!optimize 2

-- state
local DynamicParry = {}

-- create
function DynamicParry.create(scope, utils, player, input, inputMode, nativeUI)
  local UIS = game:GetService("UserInputService")
  local held, active, startAt = nil, false, nil
  local clashSeen, currentGate, lastStopReason = false, "inactive", nil
  local buttons, nextScan, lastDisplay = {}, 0, nil

  -- activation
  local function enabled()
    return utils.isActive() and utils.getConfigValue("BlitzDynamicParryParry") == true
  end
  local function show()
    local state = active or held ~= nil
    if state ~= lastDisplay then
      lastDisplay = state
      for _, entry in pairs(buttons) do
        entry.view.setState(state)
      end
    end
  end
  local function stop(reason)
    active, startAt, clashSeen = false, nil, false
    currentGate = reason or "inactive"
    if reason then
      lastStopReason = reason
    end
    show()
  end
  local function sameInput(a, b)
    return a == b or a and b and a.UserInputType ~= Enum.UserInputType.Touch and a.KeyCode == b.KeyCode and a.UserInputType == b.UserInputType
  end
  local function begin(event, native)
    if not enabled() or held or input.isInjecting() or inputMode.isBlocked() then
      return
    end
    held = event
    if active then
      stop("user")
      return
    end
    clashSeen, currentGate = false, "waiting for clash"
    startAt = os.clock() + 0.18
    if not native then
      input.press(workspace:GetServerTimeNow(), 0, "DynamicParry", "Standard")
    end
    show()
  end

  -- input
  scope.connect(UIS.InputBegan, function(event, processed)
    local key = utils.getConfigValue("BlitzDynamicParryKey")
    local matches = key ~= Enum.KeyCode.Unknown and (event.KeyCode == key or event.UserInputType == key)
    if not matches then
      return
    end
    local native = input.isNativeKey(event.KeyCode) or event.UserInputType == Enum.UserInputType.MouseButton1 or event.KeyCode == Enum.KeyCode.ButtonR2
    if processed and not native then
      return
    end
    begin(event, native)
  end)
  scope.connect(UIS.InputEnded, function(event)
    if not held or not sameInput(held, event) then
      return
    end
    held = nil
    startAt = nil
    if utils.getConfigValue("BlitzDynamicParryMode") == "Hold" then
      stop("released")
    end
    show()
  end)
  local function release(reason)
    held = nil
    stop(reason or "focus")
  end
  scope.connect(UIS.WindowFocusReleased, function()
    release("focus lost")
  end)
  scope.connect(UIS.GamepadDisconnected, function()
    release("gamepad disconnected")
  end)
  scope.connect(player.CharacterAdded, function()
    release("player unavailable")
  end)
  scope.add(utils.observeConfig(function(changes)
    if changes.BlitzDynamicParryParry ~= nil or changes.BlitzDynamicParryKey ~= nil or changes.BlitzDynamicParryMode ~= nil then
      release("configuration changed")
    end
  end))

  -- buttons
  local function path(node, ...)
    for _, name in ipairs({ ... }) do
      node = node and node:FindFirstChild(name)
    end
    return node
  end
  local function removeButtons()
    for button, entry in pairs(buttons) do
      entry.scope.destroy()
      buttons[button] = nil
    end
    lastDisplay = nil
  end
  scope.add(removeButtons)
  local function scan()
    local gui = player:FindFirstChildOfClass("PlayerGui")
    local interface = gui and gui:FindFirstChild("Interface")
    local candidates = {
      path(interface, "MobileUI", "Buttons", "Jump", "BLOCK", "Button"),
      path(interface, "HUD", "Bottom", "Abilities", "Block", "Button"),
    }
    local found = {}
    for _, button in pairs(candidates) do
      if button and button:IsA("GuiButton") and button.Parent then
        found[button] = true
        if not buttons[button] then
          local child = scope.child()
          local view = nativeUI.editButton(button)
          child.add(view, view.destroy)
          child.connect(button.InputBegan, function(event)
            if event.UserInputType == Enum.UserInputType.Touch or event.UserInputType == Enum.UserInputType.MouseButton1 then
              begin(event, true)
            end
          end)
          buttons[button] = { scope = child, view = view }
          view.setState(active or held ~= nil)
        end
      end
    end
    for button, entry in pairs(buttons) do
      if not found[button] then
        entry.scope.destroy()
        buttons[button] = nil
      end
    end
  end

  -- controller
  local controller = {}
  function controller.step(snapshot, gates)
    gates = gates or {}
    if not enabled() then
      if active or held or startAt then
        release("disabled")
      end
      if next(buttons) then
        removeButtons()
      end
      return false
    end
    local clock = os.clock()
    if clock >= nextScan then
      nextScan = clock + 0.5
      scan()
    end
    if held and startAt and clock >= startAt then
      if snapshot and snapshot.active then
        active, startAt = true, nil
      else
        held, startAt = nil, nil
      end
      show()
    end
    if active then
      local character = player.Character
      local humanoid = character and character:FindFirstChildOfClass("Humanoid")
      if not humanoid or humanoid.Health <= 0 or not gates.playerAvailable then
        held = nil
        stop("player unavailable")
      elseif utils.getConfigValue("BlitzDynamicParryDeactivation") == true and gates.manualSpam then
        held = nil
        stop("manual spam priority")
      elseif not gates.validRound or snapshot and snapshot.active == false then
        held = nil
        stop("round ended")
      elseif utils.getConfigValue("BlitzDynamicParryDeactivation") == true and clashSeen and not gates.clash then
        held = nil
        stop("clash ended")
      elseif utils.getConfigValue("BlitzDynamicParryDeactivation") == true and not gates.rateAvailable then
        held = nil
        stop("rate disabled")
      else
        if gates.clash then
          clashSeen = true
          currentGate = "clash"
        else
          currentGate = "waiting for clash"
        end
      end
    elseif held then
      currentGate = "arming"
    else
      currentGate = lastStopReason or "inactive"
    end
    return active
  end
  function controller.reset()
    held = nil
    stop("reset")
  end
  function controller.status()
    return { active = active, held = held ~= nil, gate = currentGate, lastStopReason = lastStopReason }
  end
  return controller
end

-- module
return DynamicParry
