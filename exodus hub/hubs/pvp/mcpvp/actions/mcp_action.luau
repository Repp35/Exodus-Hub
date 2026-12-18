-- [[ mcpaction ]]
--!optimize 2
-- Every command has one immutable terminal outcome. Sending is never success.
local Action = {}
local serial, history = 0, {}
local function finish(action, status, now, reason)
  if action.status ~= "pending" and action.status ~= "prepared" then
    return action.status == "confirmed"
  end
  action.status, action.finishedAt, action.reason = status, now, reason
  history[#history + 1] = table.freeze({ id = action.id, kind = action.kind, status = status, at = now, reason = reason })
  if #history > 32 then
    table.remove(history, 1)
  end
  return status == "confirmed"
end
function Action.setup() return true end
function Action.create(snap, kind, fields)
  serial += 1
  local action = table.clone(fields or {})
  action.id, action.kind, action.status = serial, kind, "prepared"
  action.character, action.selection, action.at = snap.character, snap.selection, snap.now
  return action
end
function Action.submit(action, snap, timeout)
  if action.status ~= "prepared" or action.character ~= snap.character then
    return false
  end
  action.status, action.requestAt, action.deadline = "pending", snap.now, snap.now + timeout
  return true
end
function Action.cancel(action, now, reason)
  if action then
    finish(action, "cancelled", now, reason or "cancelled")
  end
end
function Action.resolve(action, snap, evidence, reason)
  if action.status ~= "pending" then
    return action.status == "confirmed"
  end
  if action.character ~= snap.character or action.selection ~= nil and snap.selection ~= action.selection then
    return finish(action, "cancelled", snap.now, "ownership_changed")
  end
  if evidence ~= nil then
    return finish(action, evidence and "confirmed" or "failed", snap.now, reason)
  end
  if snap.now >= action.deadline then
    return finish(action, "timed_out", snap.now, "confirmation_timeout")
  end
  return nil
end
function Action.history() return table.clone(history) end
Action.__contract = { provides = { "setup", "create", "submit", "resolve", "cancel", "history" }, requires = {} }
return Action
