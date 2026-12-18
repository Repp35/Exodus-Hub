-- [[ universal runtime helpers ]]
--!optimize 2
-- Internal helpers shared by universal features and games, built only on
-- the public api (config/scope/services/log). This is the old
-- universalcontroller + lifetime child-scope behavior, kept in one place:
-- physics callbacks run on both simulation phases, render callbacks run
-- after the last render priority, and a failing feature turns itself off.

local Runtime = {}

local function disconnect(value)
  if type(value) == "function" then
    value()
  elseif value and value.Disconnect then
    value:Disconnect()
  end
end

-- Child scope over api.scope: add/connect/child/destroy with alive flag,
-- mirroring the old lifetime scope the features were written against.
function Runtime.childScope(parent)
  local scope = { alive = true }
  local cleanups = {}
  local function runCleanups()
    for index = #cleanups, 1, -1 do
      local cleanup = cleanups[index]
      cleanups[index] = nil
      if type(cleanup) == "function" then
        pcall(cleanup)
      else
        pcall(disconnect, cleanup)
      end
    end
  end
  function scope.add(resource, dispose)
    local cleanup = dispose or resource
    if not scope.alive then
      if type(cleanup) == "function" then
        pcall(cleanup)
      else
        pcall(disconnect, cleanup)
      end
      return resource
    end
    cleanups[#cleanups + 1] = cleanup
    return resource
  end
  function scope.remove(cleanup)
    for index, entry in ipairs(cleanups) do
      if entry == cleanup then
        table.remove(cleanups, index)
        break
      end
    end
    pcall(disconnect, cleanup)
  end
  function scope.defer(callback)
    local thread = task.defer(function()
      if scope.alive then
        callback()
      end
    end)
    scope.add(function()
      if coroutine.status(thread) ~= "dead" then
        pcall(task.cancel, thread)
      end
    end)
    return thread
  end
  function scope.delay(seconds, callback)
    local thread = task.delay(seconds, function()
      if scope.alive then
        callback()
      end
    end)
    scope.add(function()
      if coroutine.status(thread) ~= "dead" then
        pcall(task.cancel, thread)
      end
    end)
    return thread
  end
  function scope.connect(signal, callback)
    local connection = signal:Connect(callback)
    scope.add(connection)
    return connection
  end
  function scope.child()
    local child = Runtime.childScope(scope)
    scope.add(function()
      child.destroy()
    end)
    return child
  end
  function scope.destroy()
    if not scope.alive then
      return
    end
    scope.alive = false
    runCleanups()
  end
  if parent and parent.add then
    -- api.scope uses :add; child scopes (alive field) use .add.
    if parent.alive ~= nil then
      parent.add(function()
        scope.destroy()
      end)
    else
      parent:add(function()
        scope.destroy()
      end)
    end
  end
  return scope
end

-- Observe several config keys; callback receives the changes table,
-- exactly like the old observeConfig. Registered on api.scope.
function Runtime.observe(api, keys, callback)
  local observer = api.config.observe(keys, callback)
  api.scope.add(function()
    disconnect(observer)
  end)
  return observer
end

local physicsCallbacks, physicsSignals, physicsDispatching, physicsDirty = {}, {}, false, false
local renderCallbacks, renderBound, rendering, renderDirty = {}, false, false, false
local RENDER_BINDING = "ExodusUniversalBeforeRender"

local function compact(entries)
  local write = 1
  for read = 1, #entries do
    local entry = entries[read]
    if entry.alive and entry.scope.alive then
      entries[write], write = entry, write + 1
    end
  end
  for index = #entries, write, -1 do
    entries[index] = nil
  end
end

local function disconnectPhysics()
  for _, connection in ipairs(physicsSignals) do
    connection:Disconnect()
  end
  table.clear(physicsSignals)
end

local function physicsStep(...)
  physicsDispatching = true
  local count = #physicsCallbacks
  for index = 1, count do
    local entry = physicsCallbacks[index]
    if entry and entry.alive and entry.scope.alive then
      local ok, reason = pcall(entry.callback, ...)
      if not ok then
        if entry.scope.fail then
          entry.scope.fail(reason)
        else
          warn("[Exodus Universal] " .. tostring(reason))
        end
      end
    end
  end
  physicsDispatching = false
  if physicsDirty then
    compact(physicsCallbacks)
    physicsDirty = false
  end
  if #physicsCallbacks == 0 then
    disconnectPhysics()
  end
end

function Runtime.connectPhysics(scope, callback)
  assert(type(scope) == "table" and type(scope.add) == "function" and type(callback) == "function", "Invalid physics subscription")
  if not scope.alive then
    return
  end
  local entry = { alive = true, callback = callback, scope = scope }
  physicsCallbacks[#physicsCallbacks + 1] = entry
  scope.add(function()
    entry.alive = false
    physicsDirty = true
    if not physicsDispatching then
      compact(physicsCallbacks)
      physicsDirty = false
      if #physicsCallbacks == 0 then
        disconnectPhysics()
      end
    end
  end)
  if #physicsSignals == 0 then
    local run = game:GetService("RunService")
    local before, after = run.PreSimulation or run.Stepped, run.PostSimulation or run.Heartbeat
    assert(before and after and before ~= after, "Two physics phases are required")
    physicsSignals[1] = before:Connect(function(first, second)
      physicsStep(second or first)
    end)
    physicsSignals[2] = after:Connect(physicsStep)
  end
end

function Runtime.connectRender(scope, callback)
  assert(type(scope) == "table" and type(scope.add) == "function" and type(callback) == "function", "Invalid render subscription")
  if not scope.alive then
    return
  end
  local entry = { alive = true, callback = callback, scope = scope }
  renderCallbacks[#renderCallbacks + 1] = entry
  scope.add(function()
    entry.alive = false
    renderDirty = true
    if not rendering then
      compact(renderCallbacks)
      renderDirty = false
      if #renderCallbacks == 0 and renderBound then
        game:GetService("RunService"):UnbindFromRenderStep(RENDER_BINDING)
        renderBound = false
      end
    end
  end)
  if not renderBound then
    renderBound = true
    game:GetService("RunService"):BindToRenderStep(RENDER_BINDING, Enum.RenderPriority.Last.Value + 1, function(dt)
      rendering = true
      local count = #renderCallbacks
      for index = 1, count do
        local item = renderCallbacks[index]
        if item and item.alive and item.scope.alive then
          local ok, reason = pcall(item.callback, dt)
          if not ok then
            if item.scope.fail then
              item.scope.fail(reason)
            else
              warn("[Exodus Universal] " .. tostring(reason))
            end
          end
        end
      end
      rendering = false
      if renderDirty then
        compact(renderCallbacks)
        renderDirty = false
      end
      if #renderCallbacks == 0 and renderBound then
        game:GetService("RunService"):UnbindFromRenderStep(RENDER_BINDING)
        renderBound = false
      end
    end)
  end
end

-- Feature controller: syncs a boolean config key (plus optional value key)
-- with start/stop/update, turning the feature off if it errors. Same
-- semantics as the old universalcontroller.create.
function Runtime.controller(api, definition)
  local root = Runtime.childScope(api.scope)
  local active, activation, applying = false, nil, false
  local controller = {}
  local function stop()
    active = false
    if activation then
      activation.destroy()
      activation = nil
    end
    if definition.stop then
      definition.stop()
    end
  end
  local function fail(reason)
    applying = true
    pcall(stop)
    api.config.set(definition.key, false)
    api.log(definition.key, tostring(reason))
    applying = false
    return false, tostring(reason)
  end
  function controller.sync()
    if applying or not root.alive then
      return true
    end
    applying = true
    local ok, reason = pcall(function()
      local enabled
      if definition.isEnabled then
        enabled = definition.isEnabled() == true
      else
        enabled = api.config.get(definition.key) == true
      end
      if enabled ~= active then
        if enabled then
          activation = root.child()
          activation.fail = fail
          active = true
          local connect = activation.connect
          activation.connect = function(signal, callback)
            return connect(signal, function(...)
              local callbackOk, callbackReason = pcall(callback, ...)
              if not callbackOk then
                fail(callbackReason)
              end
            end)
          end
          assert(definition.start(activation) ~= false, "falha ao iniciar recurso")
        else
          stop()
        end
      end
      if active and definition.update then
        definition.update()
      end
    end)
    if not ok then
      return fail(reason)
    end
    applying = false
    return true
  end
  function controller.setEnabled(enabled)
    if not root.alive then
      return false, "recurso encerrado"
    end
    api.config.set(definition.key, enabled == true)
    local ok, reason = controller.sync()
    if ok and enabled == true and not active then
      return false, "falha ao ativar recurso"
    end
    return ok, reason
  end
  function controller.setValue(value)
    value = tonumber(value)
    if not value or value ~= value or math.abs(value) == math.huge or not definition.valueKey then
      return false, "valor inválido"
    end
    value = math.clamp(value, definition.min or 0, definition.max or 200)
    api.config.set(definition.valueKey, value)
    return controller.sync()
  end
  local keys = { definition.key }
  if definition.valueKey then
    keys[#keys + 1] = definition.valueKey
  end
  Runtime.observe(api, keys, function()
    controller.sync()
  end)
  root.add(stop)
  function controller.destroy()
    root.destroy()
  end
  return controller
end

return Runtime
