-- [[ diagnostics ]]
-- Recent errors and lifecycle transitions, nothing more. One instance per
-- session, created by bootstrap and handed to whoever needs to report.
--!optimize 2

local Diagnostics = {}
local HISTORY_LIMIT = 32

function Diagnostics.create()
  local errors, transitions = {}, {}
  local diagnostics = {}

  local function append(list, entry)
    list[#list + 1] = entry
    if #list > HISTORY_LIMIT then
      table.remove(list, 1)
    end
    return entry
  end

  function diagnostics.record(source, message)
    local entry = append(errors, { source = tostring(source), message = tostring(message), at = os.clock() })
    diagnostics.lastError = entry
    return entry
  end

  function diagnostics.transition(source, fromState, toState, reason)
    local entry = append(transitions, {
      source = tostring(source),
      from = fromState,
      to = toState,
      reason = reason,
      at = os.clock(),
    })
    diagnostics.lastTransition = entry
    return entry
  end

  function diagnostics.recent(limit)
    local result = {}
    for index = math.max(1, #errors - (limit or HISTORY_LIMIT) + 1), #errors do
      result[#result + 1] = table.clone(errors[index])
    end
    return result
  end

  function diagnostics.snapshot()
    return {
      lastError = diagnostics.lastError and table.clone(diagnostics.lastError) or nil,
      lastTransition = diagnostics.lastTransition and table.clone(diagnostics.lastTransition) or nil,
      errors = diagnostics.recent(),
      transitions = table.clone(transitions),
    }
  end

  return diagnostics
end

return Diagnostics
