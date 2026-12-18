-- [[ session ]]
-- One running hub: identity, config, root scope, diagnostics and the close
-- sequence (UI animation first, teardown after). Bootstrap fills the fields;
-- the loader holds the session handle and drives updates through it.
--!optimize 2

local Lifetime = import("core/lifetime")
local Diagnostics = import("core/diagnostics")

local Session = {}
Session.NAME = "Exodus Hub"
Session.VERSION = "3.0.0"
Session.API_VERSION = 2
Session.AUTHOR = "deltapolinha_2915"

function Session.create(profile, transport)
  local session = {
    name = Session.NAME,
    version = Session.VERSION,
    apiVersion = Session.API_VERSION,
    author = profile.author or Session.AUTHOR,
    profile = profile,
    transport = transport or {},
    scope = Lifetime.scope(),
    diagnostics = Diagnostics.create(),
    active = false,
    phase = "starting",
    generation = 0,
    startedAt = os.clock(),
    updateState = { phase = "idle", interval = 10 },
  }
  session.import = session.transport.import

  function session.isActive()
    return session.active
  end

  function session.setPhase(phase)
    if session.phase ~= phase then
      session.diagnostics.transition("Lifecycle", session.phase, phase, "phase_change")
      session.phase = phase
    end
    session.refreshNamespace()
  end

  function session.snapshot()
    return {
      schema = session.apiVersion,
      generatedAt = os.clock(),
      active = session.active,
      phase = session.phase,
      profile = profile.id,
      revision = session.transport.revision,
      config = session.config and session.config.snapshot() or {},
      scopeCount = session.scope.count(),
    }
  end

  -- Public namespace other scripts already read (_G.Exodus).
  function session.refreshNamespace()
    local namespace = type(_G.Exodus) == "table" and _G.Exodus or {}
    namespace.Name, namespace.InternalName = session.name, "Exodus"
    namespace.Version, namespace.ApiVersion, namespace.Author = session.version, session.apiVersion, session.author
    namespace.Revision = session.transport.revision
    namespace.Hub = table.clone(profile)
    namespace.Started = session.active
    namespace.UIReady = session.phase == "ready"
    namespace.State = session.snapshot()
    namespace.Config = session.config and session.config.snapshot() or {}
    namespace.Diagnostics = session.diagnostics.snapshot()
    if session.options then
      namespace.Options = session.options
    end
    _G.Exodus = namespace
  end

  -- Close: UI closing animation first, then teardown. reason is "close"
  -- (user), "restart"/"update"/"reload" (config snapshot survives in
  -- _G.ExodusSessionSettings for the next start in this same server).
  local closing = false
  function session.close(reason)
    if closing or not session.active and session.phase == "stopped" then
      return true
    end
    closing = true
    reason = reason or "close"
    if reason == "close" then
      _G.ExodusSessionSettings = nil
    elseif session.config then
      _G.ExodusSessionSettings = {
        placeId = game.PlaceId,
        jobId = game.JobId,
        profile = profile.id,
        values = session.config.snapshot(),
      }
    end
    local ok, err = pcall(function()
      if session.view then
        local close = session.view.close or session.view.fade or session.view.destroy
        if close then
          close(session.view)
        end
      end
    end)
    if not ok then
      session.diagnostics.record("UI", err)
    end
    if session.notifyHandle and session.notifyHandle.exitAll then
      pcall(session.notifyHandle.exitAll)
    end
    session.active = false
    session.generation += 1
    if session.onUnload then
      local unloadOk, unloadErr = pcall(session.onUnload)
      if not unloadOk then
        session.diagnostics.record("Unload", unloadErr)
      end
    end
    if session.config and session.config.persistence() then
      local saved, saveError = pcall(session.config.persistence().stop)
      if not saved then
        warn("Failed to save configuration: " .. tostring(saveError))
      end
    end
    session.scope.destroy()
    if session.view and session.view.destroy then
      pcall(session.view.destroy, session.view)
    end
    session.view = nil
    local namespace = type(_G.Exodus) == "table" and _G.Exodus or {}
    namespace.Started, namespace.UIReady = false, false
    namespace.Runtime, namespace.UI, namespace.Context, namespace.Options = nil, nil, nil, nil
    _G.Exodus = namespace
    if _G.ExodusStop == session.stopHandle then
      _G.ExodusStop = nil
    end
    session.setPhase("stopped")
    if reason == "close" and type(print) == "function" then
      print("[Exodus] Closed.")
    end
    closing = false
    return true
  end

  session.stopHandle = function()
    return session.close("restart")
  end
  return session
end

return Session
