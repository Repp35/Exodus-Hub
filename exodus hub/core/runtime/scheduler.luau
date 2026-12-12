-- [[ controller ]]
--!optimize 2
-- @modules universalcontroller

local Controller = {}
local callbacks, signals = {}, {}
local dispatching = false
local physicsDirty, renderDirty = false, false
local renderCallbacks, renderBound, rendering = {}, false, false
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
local function disconnectRender()
  if renderBound then
    game:GetService("RunService"):UnbindFromRenderStep(RENDER_BINDING)
    renderBound = false
  end
end
local function disconnectSignals()
  for _, connection in ipairs(signals) do
    connection:Disconnect()
  end
  table.clear(signals)
end
local function step(...)
  dispatching = true
  local count = #callbacks
  for index = 1, count do
    local entry = callbacks[index]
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
  dispatching = false
  if physicsDirty then
    compact(callbacks)
    physicsDirty = false
  end
  if #callbacks == 0 then
    disconnectSignals()
  end
end
function Controller.setup() return true end
function Controller.teardown()
  disconnectSignals()
  disconnectRender()
  table.clear(callbacks)
  table.clear(renderCallbacks)
  physicsDirty, renderDirty = false, false
  return true
end
function Controller.connectPhysics(scope, callback)
  assert(type(scope) == "table" and type(scope.add) == "function" and type(callback) == "function", "Invalid physics subscription")
  if not scope.alive then
    return
  end
  local entry = { alive = true, callback = callback, scope = scope }
  callbacks[#callbacks + 1] = entry
  scope.add(function()
    entry.alive = false
    physicsDirty = true
    if not dispatching then
      compact(callbacks)
      physicsDirty = false
      if #callbacks == 0 then
        disconnectSignals()
      end
    end
  end)
  if #signals == 0 then
    local run = game:GetService("RunService")
    local before, after = run.PreSimulation or run.Stepped, run.PostSimulation or run.Heartbeat
    assert(before and after and before ~= after, "Two physics phases are required")
    signals[1] = before:Connect(function(first, second) step(second or first) end)
    signals[2] = after:Connect(step)
  end
end
function Controller.connectRender(scope, callback)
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
      if #renderCallbacks == 0 then
        disconnectRender()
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
      if #renderCallbacks == 0 then
        disconnectRender()
      end
    end)
  end
end
function Controller.create(utils, lifetime, definition)
  local root = lifetime.scope()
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
    utils.setConfig({ [definition.key] = false })
    utils.recordError(definition.key, tostring(reason))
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
        enabled = utils.getConfigValue(definition.key) == true
      end
      if enabled ~= active then
        if enabled then
          activation = root.child()
          activation.fail = fail
          active = true
          local connect = activation.connect
          activation.connect = function(signal, callback)
            return connect(signal, function(...)
              local ok, reason = pcall(callback, ...)
              if not ok then
                fail(reason)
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
    if not utils.setConfig({ [definition.key] = enabled == true }) then
      return false, "configuração rejeitada"
    end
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
    if not utils.setConfig({ [definition.valueKey] = value }) then
      return false, "configuração rejeitada"
    end
    return controller.sync()
  end
  root.add(utils.observeConfig(function(changes)
    if changes[definition.key] ~= nil or definition.valueKey and changes[definition.valueKey] ~= nil then
      controller.sync()
    end
  end))
  local cleanup = { Disconnect = function() root.destroy() end }
  utils.trackGlobal(cleanup)
  root.add(function() utils.untrackGlobal(cleanup) end)
  root.add(stop)
  function controller.destroy() root.destroy() end
  return controller
end
Controller.__contract = {
  access = { default = "lifetime.manage" },
  provides = { "setup", "teardown", "create", "connectPhysics", "connectRender" },
  requires = {},
}
return Controller
