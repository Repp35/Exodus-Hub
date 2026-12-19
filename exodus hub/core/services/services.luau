-- [[ services ]]
--!optimize 2

-- state
local AutoExecute = import("core/services/auto_execute")
local Location = import("core/services/location")
local Info = import("core/services/info")
local Character = import("core/runtime/character")
local Players = game:GetService("Players")
local Services = {}

-- create
function Services.create(session)
  local services = {}
  services.autoExecute = AutoExecute.create(session)
  services.location = Location.create(session)
  services.info = Info.create(session, services.location)
  services.updates = {
    getStatus = function()
      return table.clone(session.updateState or { phase = "idle", interval = 10 })
    end,
    check = function()
      if session.transport and session.transport.reload then
        return session.transport.reload()
      end
      return false
    end,
  }
  function services.resetCharacter()
    return Character.reset()
  end

  -- servers
  local function serverAction(method, report)
    local ok, servers = pcall(session.import, "universal/features/utilities/server_hop")
    if ok and type(servers) == "table" and type(servers[method]) == "function" then
      return servers[method](report)
    end
    if method == "rejoin" then
      local teleportOk, reason = pcall(function()
        game:GetService("TeleportService"):Teleport(game.PlaceId, Players.LocalPlayer)
      end)
      return teleportOk, reason
    end
    return false, "Server Hop indisponível"
  end
  function services.rejoin(report)
    return serverAction("rejoin", report)
  end
  function services.serverHop(report)
    return serverAction("hop", report)
  end
  function services.resetSettings()
    return session.config.reset()
  end
  function services.start()
    services.autoExecute.start(session.transport)
  end
  return services
end

-- module
return Services
