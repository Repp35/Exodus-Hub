-- [[ infinite_jump ]]
--!optimize 2

-- state
local InfiniteJump = {}
local api
local controller
local requested = false
local UIS = game:GetService("UserInputService")
local states = { InfiniteJump = false }
local connectionPool

-- connections
local function disconnect(name)
  if connectionPool then
    connectionPool.disconnect(name)
  end
end
local function connect(name, signal, callback)
  return connectionPool.connect(name, signal, callback)
end

-- state
local jumpButton
local lastJump = 0

-- jump
local function jumpInAir()
  if not api or not states.InfiniteJump or UIS:GetFocusedTextBox() then
    requested = false
    return
  end
  local player = api.player
  local character = player and player.Character
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  if not humanoid or humanoid.Health <= 0 or humanoid.Sit then
    requested = false
    return
  end
  local now = os.clock()
  if now - lastJump < 0.05 then
    return
  end
  requested = false
  lastJump = now
  humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
end
local function requestJump()
  requested = true
end
local function attachJumpButton()
  if not api or not states.InfiniteJump then
    return
  end
  local button = api.ui and api.ui.getJumpButton and api.ui.getJumpButton()
  if not button then
    local player = api.player
    local gui = player and player:FindFirstChildOfClass("PlayerGui")
    local touch = gui and gui:FindFirstChild("TouchGui")
    local frame = touch and touch:FindFirstChild("TouchControlFrame")
    button = frame and frame:FindFirstChild("JumpButton")
  end
  if button == jumpButton then
    return
  end
  disconnect("GameJump")
  jumpButton = button
  if button and button:IsA("GuiButton") then
    connect("GameJump", button.MouseButton1Down, requestJump)
  end
end

-- activation
local function startInfiniteJump()
  requested = false
  lastJump = 0
  connect("InfiniteJump", UIS.JumpRequest, requestJump)
  local player = api.player
  local gui = player and player:FindFirstChildOfClass("PlayerGui")
  if gui then
    local queued = false
    connect("JumpGuiAdded", gui.DescendantAdded, function()
      if queued then
        return
      end
      queued = true
      task.defer(function()
        queued = false
        attachJumpButton()
      end)
    end)
    connect("JumpGuiRemoving", gui.DescendantRemoving, function(object)
      if object == jumpButton then
        disconnect("GameJump")
        jumpButton = nil
      end
    end)
  end
  attachJumpButton()
  return true
end
local function stopInfiniteJump()
  disconnect("InfiniteJump")
  disconnect("GameJump")
  disconnect("JumpGuiAdded")
  disconnect("JumpGuiRemoving")
  jumpButton = nil
  return true
end

-- lifecycle
function InfiniteJump.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function InfiniteJump.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  stopInfiniteJump()
  states.InfiniteJump = false
  if connectionPool then
    connectionPool.destroy()
    connectionPool = nil
  end
  api = nil
  return true
end
function InfiniteJump.setup(gameApi)
  InfiniteJump.teardown()
  api = gameApi
  local Runtime = api.import("universal/shared/feature_runtime")
  local poolScope = Runtime.childScope(api.scope)
  local named = {}
  connectionPool = {
    connect = function(name, signal, callback)
      if named[name] then
        named[name]:Disconnect()
      end
      named[name] = poolScope.connect(signal, callback)
      return named[name]
    end,
    disconnect = function(name)
      if named[name] then
        named[name]:Disconnect()
        named[name] = nil
      end
    end,
    destroy = function()
      table.clear(named)
      poolScope.destroy()
    end,
  }
  controller = Runtime.controller(api, {
    key = "UniversalInfiniteJump",
    start = function(scope)
      states.InfiniteJump = true
      Runtime.connectPhysics(scope, function()
        if requested then
          jumpInAir()
        end
      end)
      assert(startInfiniteJump())
    end,
    stop = function()
      requested = false
      states.InfiniteJump = false
      stopInfiniteJump()
    end,
  })
  return controller.sync()
end

-- interface
InfiniteJump.defaults = { UniversalInfiniteJump = false, InfiniteJumpKeybind = Enum.KeyCode.Unknown }
InfiniteJump.components = {
  {
    kind = "toggle",
    title = "Pular no ar",
    description = "Pula de novo sem tocar o chão.",
    key = "UniversalInfiniteJump",
    default = false,
    shortcutKey = "InfiniteJumpKeybind",
  },
}

-- module
return InfiniteJump
