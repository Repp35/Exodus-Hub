-- [[ resource lifetime ]]
--!optimize 2
-- @modules lifetime

-- code
local Lifetime = {}
function Lifetime.setup() return true end
function Lifetime.scope()
  local scope = { alive = true }
  local resources, last, count = {}, nil, 0
  local function unlink(resource)
    local entry = resources[resource]
    if not entry then
      return nil
    end
    resources[resource] = nil
    count -= 1
    if entry.previous then
      entry.previous.next = entry.next
    end
    if entry.next then
      entry.next.previous = entry.previous
    else
      last = entry.previous
    end
    return entry.cleanup
  end
  function scope.add(resource, dispose)
    assert(resource ~= nil, "Resource required")
    local cleanup = dispose
    if not cleanup then
      if type(resource) == "function" then
        cleanup = resource
      elseif typeof(resource) == "Instance" then
        cleanup = function() resource:Destroy() end
      else
        assert(type(resource.Disconnect) == "function", "Resource needs a disposer")
        cleanup = function() resource:Disconnect() end
      end
    end
    assert(type(cleanup) == "function", "Resource disposer required")
    if not scope.alive then
      cleanup()
      return resource
    end
    if resources[resource] then
      return resource
    end
    local entry = { resource = resource, cleanup = cleanup, previous = last }
    if last then
      last.next = entry
    end
    resources[resource], last = entry, entry
    count += 1
    return resource
  end
  function scope.count() return count end
  function scope.forget(resource) return unlink(resource) ~= nil end
  function scope.remove(resource)
    local cleanup = unlink(resource)
    if cleanup then
      cleanup()
    end
  end
  function scope.connect(signal, callback)
    return scope.add(signal:Connect(function(...)
      if scope.alive then
        callback(...)
      end
    end))
  end
  local function schedule(seconds, callback, ...)
    assert(type(callback) == "function", "Task callback required")
    if not scope.alive then
      return nil
    end
    local arguments, thread = table.pack(...), nil
    local function run()
      local ok, reason = true, nil
      if scope.alive then
        ok, reason = pcall(callback, table.unpack(arguments, 1, arguments.n))
      end
      if thread then
        scope.forget(thread)
      end
      if not ok then
        error(reason, 0)
      end
    end
    if seconds then
      thread = task.delay(seconds, run)
    else
      thread = task.defer(run)
    end
    if thread then
      scope.add(thread, function()
        if coroutine.status(thread) ~= "dead" and thread ~= coroutine.running() then
          pcall(task.cancel, thread)
        end
      end)
    end
    return thread
  end
  function scope.defer(callback, ...) return schedule(nil, callback, ...) end
  function scope.delay(seconds, callback, ...) return schedule(seconds, callback, ...) end
  function scope.child()
    local child = Lifetime.scope()
    scope.add(child, child.destroy)
    child.add(function() scope.forget(child) end)
    return child
  end
  function scope.destroy()
    if not scope.alive then
      return
    end
    scope.alive = false
    while last do
      local cleanup = unlink(last.resource)
      local ok, reason = pcall(cleanup)
      if not ok then
        warn("[Exodus] Cleanup failed: " .. tostring(reason))
      end
    end
  end
  return scope
end
function Lifetime.connections(utils)
  local scope = Lifetime.scope()
  local pool = { connections = {} }
  function pool.disconnect(name)
    local connection = pool.connections[name]
    pool.connections[name] = nil
    if connection then
      scope.remove(connection)
    end
  end
  function pool.connect(name, signal, callback)
    pool.disconnect(name)
    if not scope.alive then
      return nil
    end
    local connection = scope.connect(signal, callback)
    pool.connections[name] = connection
    utils.trackGlobal(connection)
    scope.forget(connection)
    scope.add(connection, function()
      utils.untrackGlobal(connection)
      connection:Disconnect()
    end)
    return connection
  end
  function pool.destroy()
    scope.destroy()
    table.clear(pool.connections)
  end
  return pool
end
Lifetime.__contract = {
  access = { default = "lifetime.manage" },
  requires = {},
  provides = { "setup", "scope", "connections" },
}

return Lifetime
