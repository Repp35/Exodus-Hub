-- [[ scheduler ]]
-- Shared frame loops: one render binding and one pair of physics signals
-- serve every subscriber, however many features ask. Subscriptions belong
-- to a lifetime scope and die with it. Errors go to the scope's fail hook
-- when it has one (feature controllers), otherwise to warn.
--!optimize 2

local Scheduler = {}
local RunService = game:GetService("RunService")
local RENDER_BINDING = "ExodusBeforeRender"

local channels = {
  render = { entries = {}, bound = false },
  physics = { entries = {}, bound = false },
}

local function compact(channel)
  local write = 1
  for read = 1, #channel.entries do
    local entry = channel.entries[read]
    if entry.alive and entry.scope.alive then
      channel.entries[write], write = entry, write + 1
    end
  end
  for index = #channel.entries, write, -1 do
    channel.entries[index] = nil
  end
end

local function dispatch(channel, ...)
  channel.dispatching = true
  for index = 1, #channel.entries do
    local entry = channel.entries[index]
    if entry and entry.alive and entry.scope.alive then
      local ok, reason = pcall(entry.callback, ...)
      if not ok then
        if entry.scope.fail then
          entry.scope.fail(reason)
        else
          warn("[Exodus] " .. tostring(reason))
        end
      end
    end
  end
  channel.dispatching = false
  if channel.dirty then
    compact(channel)
    channel.dirty = false
  end
  if #channel.entries == 0 then
    channel.unbind()
  end
end

channels.render.unbind = function()
  if channels.render.bound then
    RunService:UnbindFromRenderStep(RENDER_BINDING)
    channels.render.bound = false
  end
end
channels.render.bind = function()
  if channels.render.bound then
    return
  end
  channels.render.bound = true
  RunService:BindToRenderStep(RENDER_BINDING, Enum.RenderPriority.Last.Value + 1, function(dt)
    dispatch(channels.render, dt)
  end)
end

channels.physics.unbind = function()
  if channels.physics.bound then
    for _, connection in ipairs(channels.physics.signals or {}) do
      connection:Disconnect()
    end
    channels.physics.signals, channels.physics.bound = nil, false
  end
end
channels.physics.bind = function()
  if channels.physics.bound then
    return
  end
  -- Two phases per step: before and after physics, like the old controller.
  local before, after = RunService.PreSimulation or RunService.Stepped, RunService.PostSimulation or RunService.Heartbeat
  assert(before and after and before ~= after, "Two physics phases are required")
  channels.physics.bound = true
  channels.physics.signals = {
    before:Connect(function(first, second)
      dispatch(channels.physics, second or first)
    end),
    after:Connect(function(dt)
      dispatch(channels.physics, dt)
    end),
  }
end

local function subscribe(channel, scope, callback)
  assert(type(scope) == "table" and type(scope.add) == "function" and type(callback) == "function", "Invalid scheduler subscription")
  if not scope.alive then
    return nil
  end
  local entry = { alive = true, callback = callback, scope = scope }
  channel.entries[#channel.entries + 1] = entry
  channel.bind()
  local handle = {}
  function handle:Disconnect()
    if not entry.alive then
      return
    end
    entry.alive = false
    channel.dirty = true
    if not channel.dispatching then
      compact(channel)
      channel.dirty = false
      if #channel.entries == 0 then
        channel.unbind()
      end
    end
  end
  scope.add(handle)
  return handle
end

function Scheduler.onRender(scope, callback)
  return subscribe(channels.render, scope, callback)
end

function Scheduler.onPhysics(scope, callback)
  return subscribe(channels.physics, scope, callback)
end

-- Repeating timer owned by scope. First run after `seconds`.
function Scheduler.every(scope, seconds, callback)
  assert(type(seconds) == "number" and seconds > 0, "Interval required")
  local handle = { Connected = true }
  local function tick()
    if not handle.Connected or not scope.alive then
      return
    end
    local ok, reason = pcall(callback)
    if not ok then
      if scope.fail then
        scope.fail(reason)
      else
        warn("[Exodus] " .. tostring(reason))
      end
    end
    if handle.Connected and scope.alive then
      scope.delay(seconds, tick)
    end
  end
  function handle:Disconnect()
    handle.Connected = false
  end
  scope.add(handle)
  scope.delay(seconds, tick)
  return handle
end

function Scheduler.teardown()
  for _, channel in pairs(channels) do
    table.clear(channel.entries)
    channel.unbind()
  end
end

return Scheduler
