-- [[ scoped automatic updates; transport prepares the replacement before swapping ]]
--!optimize 2
-- @modules updates
local Updates = {}
local utils, hub, lifetime, scope, worker, transport
local generation = 0
local checking, pending, phase = false, nil, "idle"
local CONFIG = { POLL_SECONDS = 15, SAFE_SECONDS = 0.4, STATE_INTERVAL = 0.1 }
function Updates.teardown()
  generation += 1
  if scope then
    scope.destroy()
  end
  utils, hub, lifetime, scope, worker, transport = nil, nil, nil, nil, nil, nil
  checking, pending, phase = false, nil, "stopped"
  return true
end
function Updates.setup(deps)
  Updates.teardown()
  utils, hub, lifetime = deps.Utils, deps.Hub, deps.Lifetime
  scope = lifetime.scope()
  phase = "idle"
  return true
end
function Updates.awaitSafe(isCurrent)
  local safeSince
  while utils and utils.isActive() and (not isCurrent or isCurrent()) do
    if hub.canUpdate() then
      safeSince = safeSince or os.clock()
      if os.clock() - safeSince >= CONFIG.SAFE_SECONDS then
        return true
      end
    else
      safeSince = nil
    end
    task.wait(CONFIG.STATE_INTERVAL)
  end
  return false
end
function Updates.check()
  if checking or not transport or not utils or not utils.isActive() then
    return false
  end
  checking, phase = true, "checking"
  local owner, channel, session = generation, transport, utils
  local function current() return owner == generation and session.isActive() end
  local ok, reason = xpcall(function()
    local revision, err = channel.latest()
    if not current() then
      return
    end
    if not revision then
      error(err or "Revisão indisponível", 0)
    end
    if revision == _G.ExodusLastLoadedRevision then
      pending, phase = nil, "current"
      return
    end
    local rejected = _G.ExodusFailedUpdate
    if type(rejected) == "table" and rejected.revision == revision then
      phase = "rejected"
      return
    end
    pending, phase = revision, "preparing"
    local chunk, prepareError = channel.prepare(revision)
    if not chunk then
      _G.ExodusFailedUpdate = { revision = revision, error = prepareError }
      error(prepareError, 0)
    end
    if not current() then
      return
    end
    _G.ExodusRequestedRevision = { revision = revision, automatic = true }
    phase = "applying"
    local applied, detail = chunk()
    if applied == false and detail ~= "cancelled" then
      error(detail or "Falha ao aplicar atualização", 0)
    end
  end, function(err) return debug.traceback(tostring(err), 2) end)
  if owner == generation then
    checking = false
    if not ok then
      phase = "error"
      session.recordError("Updates", reason)
    end
  end
  return ok
end
function Updates.start(channel)
  assert(type(channel.latest) == "function" and type(channel.prepare) == "function", "Missing update transport")
  transport = channel
  local owner, session = generation, utils
  local function synchronize()
    if worker then
      worker.destroy()
      worker = nil
    end
    if owner ~= generation or session.getConfigValue("AutoExecute") ~= true then
      return
    end
    local active = scope.child()
    worker = active
    local function poll()
      if not active.alive or not session.isActive() then
        return
      end
      Updates.check()
      if active.alive and session.isActive() then
        active.delay(CONFIG.POLL_SECONDS, poll)
      end
    end
    active.delay(CONFIG.POLL_SECONDS, poll)
  end
  scope.add(session.observeConfig(function(changes)
    if changes.AutoExecute ~= nil then
      synchronize()
    end
  end))
  synchronize()
  return true
end
function Updates.getStatus() return { checking = checking, revision = pending, phase = phase, interval = CONFIG.POLL_SECONDS } end
Updates.__config = { schema = { AutoExecute = "boolean" }, defaults = { AutoExecute = true } }
Updates.__contract = {
  provides = { "setup", "teardown", "start", "check", "awaitSafe", "getStatus" },
  requires = { Utils = "utils", Hub = "hubapi", Lifetime = "lifetime" },
  requiresMethods = { Utils = { "isActive", "getConfigValue", "recordError", "observeConfig" }, Hub = { "canUpdate" }, Lifetime = { "scope" } },
}
return Updates
