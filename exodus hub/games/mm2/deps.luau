-- [[ deps ]]
--!optimize 2

-- state
local Deps = {}

-- helpers
function Deps.build(api)
  local owner = { ShuttingDown = false }
  function owner:Track(connection)
    if connection then
      api.scope.add(connection)
    end
    return connection
  end
  function owner:TrackTask(thread)
    if thread then
      api.scope.add(function()
        if coroutine.status(thread) ~= "dead" then
          pcall(task.cancel, thread)
        end
      end)
    end
    return thread
  end
  function owner:OnShutdown(callback)
    api.scope.add(callback)
  end
  api.scope.add(function()
    owner.ShuttingDown = true
  end)
  local services = {}
  for _, name in ipairs({
    "Players",
    "RunService",
    "UserInputService",
    "Workspace",
    "TweenService",
    "PathfindingService",
    "ReplicatedStorage",
    "CollectionService",
    "HttpService",
  }) do
    services[name] = game:GetService(name)
  end
  local noclip = api.import("universal/noclip")
  local invisicam = api.import("universal/invisi_cam")
  local internal = {
    Roblox = services,
    UI = (function()
      local markers = api.ui and api.ui.kit and api.ui.kit.markers
      if not markers then
        return {}
      end
      return {
        createWorldLabel = markers.label or markers.createWorldLabel,
        createWorldBillboard = markers.billboard or markers.createWorldBillboard,
        createWorldHighlight = markers.highlight or markers.createWorldHighlight,
        destroyWorldMarker = markers.destroy or markers.destroyWorldMarker,
      }
    end)(),
    Player = api.player,
    Runtime = owner,
    Features = {
      Noclip = {
        Acquire = function(_, lease)
          return noclip.acquire(lease)
        end,
        Release = function(_, lease)
          return noclip.release(lease)
        end,
      },
      Invisicam = {
        SetSource = function(_, source, value)
          return invisicam.setSource(source, value)
        end,
      },
    },
    Services = {},
    Notify = function(title, message, options)
      return api.notify(title, message, options or { duration = 5 })
    end,
    IsActive = api.isActive,
    Get = api.config.get,
    envGet = api.env.get,
    Util = {
      FormatError = function(message)
        return debug.traceback(tostring(message), 2)
      end,
      DestroySafely = function(instance)
        if instance then
          pcall(function()
            instance:Destroy()
          end)
        end
      end,
      IsFiniteVector3 = function(v)
        return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
      end,
    },
  }
  for _, entry in ipairs({ { "Coin", "coin" }, { "Match", "match" }, { "Drops", "drops" }, { "Map", "map" } }) do
    internal.Services[entry[1]] = api.import("games/mm2/" .. entry[2]).create(internal)
  end
  local features = internal.Features
  for _, entry in ipairs({
    { "ESP", "esp" },
    { "AutoFarm", "farm" },
    { "AutoGunPickup", "pickup" },
    { "MapTools", "map_tools" },
    { "MurderCombat", "combat" },
    { "ShootMurder", "shoot" },
    { "Alerts", "alerts" },
  }) do
    features[entry[1]] = api.import("games/mm2/" .. entry[2]).create(internal)
  end
  return { internal = internal, features = features, match = internal.Services.Match, owner = owner }
end

return Deps
