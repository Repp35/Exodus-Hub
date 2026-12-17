-- [[ ordered subscriptions with stable dispatch snapshots ]]
--!optimize 2
-- @modules events
local Events = {}
function Events.setup() return true end
function Events.create(name, report)
  local first, last, snapshot
  local event = {}
  function event.connect(callback)
    assert(type(callback) == "function", "Event callback required")
    local connection = { Connected = true, callback = callback, previous = last }
    function connection:Disconnect()
      if not self.Connected then
        return
      end
      self.Connected = false
      if self.previous then
        self.previous.next = self.next
      else
        first = self.next
      end
      if self.next then
        self.next.previous = self.previous
      else
        last = self.previous
      end
      self.previous, self.next, self.callback, snapshot = nil, nil, nil, nil
    end
    if last then
      last.next = connection
    else
      first = connection
    end
    last, snapshot = connection, nil
    return connection
  end
  function event.emit(...)
    if not snapshot then
      snapshot = {}
      local connection = first
      while connection do
        snapshot[#snapshot + 1] = connection
        connection = connection.next
      end
    end
    -- Connections added during dispatch start with the next emission. Removed
    -- connections are skipped, including when a callback clears the event.
    local dispatch = snapshot
    for _, connection in ipairs(dispatch) do
      if connection.Connected then
        local ok, reason = pcall(connection.callback, ...)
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
    while last do
      last:Disconnect()
    end
  end
  return event
end
Events.__contract = {
  provides = { "setup", "create" },
  requires = {},
  access = { default = "lifetime.manage" },
}
return Events
