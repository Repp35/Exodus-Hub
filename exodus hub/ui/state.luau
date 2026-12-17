-- [[ UI state adapters; independent of hub configuration ]]
--!optimize 2
-- @modules uistate
local State = {}
local events
function State.setup(deps)
  events = deps.Events
  return true
end
function State.create(options)
  local values = { MobileNotifications = true, DesktopNotifications = true, DesktopShortcutNotifications = true, CornerNotifications = true }
  for key, value in pairs(options.defaults or {}) do
    values[key] = value
  end
  local known = {}
  for key in pairs(values) do
    known[key] = true
  end
  local changes = events.create("UI state", function(source, reason)
    if options.state and options.state.recordError then
      options.state.recordError(source, reason)
    else
      warn("[Exodus UI] " .. tostring(reason))
    end
  end)
  local state = table.clone(options.state or {})
  if options.state then
    assert(
      type(state.getConfigValue) == "function" and type(state.setConfig) == "function" and type(state.observeConfig) == "function",
      "State requires getConfigValue, setConfig and observeConfig"
    )
  end
  local read = state.getConfigValue or options.read
  state.getConfigValue = function(key, fallback)
    if key == nil then
      return fallback
    end
    known[key] = true
    local value
    if read then
      value = read(key)
    end
    if value == nil then
      value = values[key]
    end
    if value == nil then
      return fallback
    end
    return value
  end
  state.getConfig = state.getConfig
    or options.snapshot
    or function()
      local result = table.clone(values)
      for key in pairs(known) do
        result[key] = state.getConfigValue(key)
      end
      return result
    end
  state.setConfig = state.setConfig
    or function(patch)
      assert(type(patch) == "table", "State patch required")
      if options.write then
        local ok, reason = options.write(patch)
        if ok == false then
          return false, reason
        end
      end
      local applied = {}
      for key, value in pairs(patch) do
        if values[key] ~= value then
          values[key], applied[key], known[key] = value, value, true
        end
      end
      if next(applied) then
        changes.emit(table.freeze(applied))
      end
      return true
    end
  state.observeConfig = state.observeConfig or options.observe or changes.connect
  state.recordError = state.recordError or function(source, reason) warn(tostring(source) .. ": " .. tostring(reason)) end
  state.isActive = state.isActive or function() return true end
  return state, changes.clear
end
State.__contract = {
  provides = { "setup", "create" },
  requires = { Events = "events" },
  requiresMethods = { Events = { "create" } },
}
return State
