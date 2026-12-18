--!optimize 2
local Dynamic = {}
function Dynamic.setup() return true end

function Dynamic.create(scope, utils, player, input, inputMode, nativeUI)
  local UIS = game:GetService("UserInputService")
  local held, active, startAt, protectedUntil = nil, false, nil, 0
  local buttons, nextScan, lastDisplay = {}, 0, nil
  local lastStopReason
  local function enabled() return utils.isActive() and utils.getConfigValue("BlitzDynamicParry") == true end
  local function show()
    local state = active or held ~= nil
    if state ~= lastDisplay then
      lastDisplay = state
      for _, entry in pairs(buttons) do
        entry.indicator.setState(state)
      end
    end
  end
  local function stop(reason)
    active, startAt = false, nil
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
    startAt = os.clock() + 0.18
    if not native then
      input.press(workspace:GetServerTimeNow(), 0, "Dynamic", "Standard")
    end
    show()
  end
  scope.connect(UIS.InputBegan, function(event, processed)
    local key = utils.getConfigValue("BlitzDynamicKey")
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
    if utils.getConfigValue("BlitzDynamicMode") == "Hold" then
      stop("released")
    end
    show()
  end)
  local function release()
    held = nil
    stop("focus")
  end
  scope.connect(UIS.WindowFocusReleased, release)
  scope.connect(UIS.GamepadDisconnected, release)
  scope.connect(player.CharacterAdded, release)
  scope.add(utils.observeConfig(function(changes)
    if changes.BlitzDynamicParry ~= nil or changes.BlitzDynamicKey ~= nil or changes.BlitzDynamicMode ~= nil then
      release()
    end
  end))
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
          local indicator = nativeUI.createStateIndicator(button)
          child.add(indicator, indicator.destroy)
          child.connect(button.InputBegan, function(event)
            if event.UserInputType == Enum.UserInputType.Touch or event.UserInputType == Enum.UserInputType.MouseButton1 then
              begin(event, true)
            end
          end)
          buttons[button] = { scope = child, indicator = indicator }
          indicator.setState(active or held ~= nil)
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
  local controller = {}
  function controller.step(serverTime, snapshot)
    if not enabled() then
      if active or held or startAt then
        release()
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
        active, startAt, protectedUntil = true, nil, clock + 0.3
      else
        held, startAt = nil, nil
      end
      show()
    end
    if active then
      local character = player.Character
      local humanoid = character and character:FindFirstChildOfClass("Humanoid")
      if not humanoid or humanoid.Health <= 0 then
        held = nil
        stop("player_died")
      elseif snapshot and snapshot.active == false then
        held = nil
        stop("round_ended")
      elseif
        utils.getConfigValue("BlitzDynamicDeactivation") ~= false
        and clock >= protectedUntil
        and (player:GetAttribute("BlockMissCooldownEndsAt") or 0) > serverTime
      then
        held = nil
        stop("miss_cooldown")
      end
    end
    return active
  end
  function controller.reset()
    held = nil
    stop("reset")
  end
  function controller.status() return { active = active, held = held ~= nil, lastStopReason = lastStopReason } end
  return controller
end
Dynamic.__contract = { provides = { "setup", "create" }, requires = {} }
return Dynamic
