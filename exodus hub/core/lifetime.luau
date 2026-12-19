-- [[ lifetime ]]
-- One scope type for the whole hub. A scope owns connections, instances,
-- threads and cleanup functions; destroying it runs them in reverse order.
-- Adding to a dead scope disposes immediately, so late registrations can
-- never leak past teardown.
--!optimize 2

local Lifetime = {}

function Lifetime.scope()
  local scope = { alive = true }
  local entries, byResource, count, deadCount = {}, {}, 0, 0

  -- Completed delay/defer/forget entries used to stay in the array until
  -- destroy, growing without bound in maintenance loops. Compact them
  -- out once dead entries dominate: order of the survivors is preserved
  -- (teardown stays reverse-registration), cost is amortized O(1) per
  -- forget, and the array stays within ~2x the live entries + slack.
  local function compact()
    deadCount = 0
    local write = 1
    for read = 1, #entries do
      local entry = entries[read]
      if not entry.dead then
        entries[write], write = entry, write + 1
      end
    end
    for index = #entries, write, -1 do
      entries[index] = nil
    end
  end

  local function cleanupOf(resource, dispose)
    if dispose then
      return dispose
    end
    if type(resource) == "function" then
      return resource
    end
    if typeof(resource) == "Instance" then
      return function()
        resource:Destroy()
      end
    end
    if type(resource) == "table" and type(resource.destroy) == "function" then
      return function()
        resource.destroy()
      end
    end
    assert(type(resource) == "table" or typeof(resource) == "RBXScriptConnection", "Resource needs a disposer")
    return function()
      resource:Disconnect()
    end
  end

  function scope.add(resource, dispose)
    assert(resource ~= nil, "Resource required")
    local cleanup = cleanupOf(resource, dispose)
    assert(type(cleanup) == "function", "Resource disposer required")
    if not scope.alive then
      local ok, reason = pcall(cleanup)
      if not ok then
        warn("[Exodus] Cleanup failed: " .. tostring(reason))
      end
      return resource
    end
    if byResource[resource] then
      return resource
    end
    local entry = { resource = resource, cleanup = cleanup }
    entries[#entries + 1] = entry
    byResource[resource] = entry
    count += 1
    return resource
  end

  function scope.forget(resource)
    local entry = byResource[resource]
    if not entry then
      return false
    end
    byResource[resource] = nil
    entry.dead = true
    count -= 1
    deadCount += 1
    -- Never compact mid-destroy: destroy is walking this same array.
    if scope.alive and deadCount > 32 and deadCount >= count then
      compact()
    end
    return true
  end

  function scope.remove(resource)
    local entry = byResource[resource]
    if entry and scope.forget(resource) then
      entry.cleanup()
    end
  end

  function scope.count()
    return count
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
    thread = seconds and task.delay(seconds, run) or task.defer(run)
    if thread then
      scope.add(thread, function()
        if coroutine.status(thread) ~= "dead" and thread ~= coroutine.running() then
          pcall(task.cancel, thread)
        end
      end)
    end
    return thread
  end

  function scope.defer(callback, ...)
    return schedule(nil, callback, ...)
  end

  function scope.delay(seconds, callback, ...)
    return schedule(seconds, callback, ...)
  end

  function scope.child()
    local child = Lifetime.scope()
    scope.add(child, child.destroy)
    child.add(function()
      scope.forget(child)
    end)
    return child
  end

  function scope.destroy()
    if not scope.alive then
      return
    end
    scope.alive = false
    for index = #entries, 1, -1 do
      local entry = entries[index]
      entries[index] = nil
      if not entry.dead then
        byResource[entry.resource] = nil
        local ok, reason = pcall(entry.cleanup)
        if not ok then
          warn("[Exodus] Cleanup failed: " .. tostring(reason))
        end
      end
    end
    count, deadCount = 0, 0
  end

  return scope
end

return Lifetime
