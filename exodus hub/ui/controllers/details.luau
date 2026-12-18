-- [[ generic readout data binding ]]
--!optimize 2
-- @modules uidetails
local Details = {}
function Details.setup() return true end
function Details.create(context)
  local previous, reported = {}, {}
  local snapshotFailure
  local function refresh()
    local ok, values = pcall(context.deps.Information.snapshot)
    if not ok or type(values) ~= "table" then
      local reason = ok and ("Expected a table from Information.snapshot, got " .. type(values)) or tostring(values)
      if snapshotFailure ~= reason then
        snapshotFailure = reason
        context.deps.State.recordError("UI.Information", reason)
      end
      return
    end
    snapshotFailure = nil
    local changed = false
    local function render(key, value)
      if (previous[key] ~= value or reported[key]) and context.pages.getReadout(key) then
        local rendered, reason = pcall(context.pages.setReadout, key, value)
        if not rendered and not reported[key] then
          warn("[Exodus Readout] " .. tostring(reason))
        end
        reported[key] = not rendered
        changed = changed or rendered
      end
    end
    for key, value in pairs(values) do
      render(key, value)
    end
    for key in pairs(previous) do
      if values[key] == nil then
        render(key, nil)
      end
    end
    previous = table.clone(values)
    if changed then
      context.pages.refresh()
    end
  end
  refresh()
  if context.every then
    context.every(0.5, function()
      if context.state.panelOpen then
        refresh()
      end
    end)
  else
    local elapsed = 0
    context.scope.connect(context.services.RunService.Heartbeat, function(dt)
      elapsed += dt
      if elapsed >= 0.5 and context.state.panelOpen then
        elapsed = 0
        refresh()
      end
    end)
  end
  return {}
end
Details.__contract = { provides = { "setup", "create" }, requires = {} }
return Details
