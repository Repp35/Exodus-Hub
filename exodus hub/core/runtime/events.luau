-- [[ owned subscriptions with stable dispatch snapshots ]]
-- @modules events
--!optimize 2
local Events = {}
function Events.setup() return true end
function Events.create(name, report)
  local callbacks, snapshot = {}, nil
  local event = {}
  function event.connect(callback)
    assert(type(callback) == "function", "event callback required")
    local connection = { Connected = true }
    function connection:Disconnect()
      if self.Connected then
        self.Connected = false
        callbacks[self], snapshot = nil, nil
      end
    end
    callbacks[connection], snapshot = callback, nil
    return connection
  end
  function event.emit(...)
    if not snapshot then
      snapshot = table.clone(callbacks)
    end
    local dispatch = snapshot
    for connection, callback in pairs(dispatch) do
      if connection.Connected then
        local ok, reason = pcall(callback, ...)
        if not ok then
          if report then
            pcall(report, name, reason)
          else
            warn("[" .. tostring(name) .. "] " .. tostring(reason))
          end
        end
      end
    end
  end
  function event.clear()
    for connection in pairs(callbacks) do
      connection.Connected = false
    end
    table.clear(callbacks)
    snapshot = nil
  end
  return event
end
Events.__contract = {
  provides = { "setup", "create" },
  requires = {},
  access = { default = "lifetime.manage" },
}
return Events
