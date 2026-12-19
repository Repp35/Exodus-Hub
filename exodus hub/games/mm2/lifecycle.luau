-- [[ lifecycle ]]
--!optimize 2

-- state
local apiRef, owner, features, matchService

-- actions
local function feature(name)
  return features and features[name]
end
local function shoot()
  local shootFeature = feature("ShootMurder")
  return apiRef ~= nil and apiRef.config.get("ManualShootMurder") == true and shootFeature ~= nil and shootFeature:TryShoot(false) == true
end
local function throwKnife()
  local combat = feature("MurderCombat")
  return apiRef ~= nil and apiRef.config.get("ManualKnifeThrow") == true and combat ~= nil and combat:ThrowManual() == true
end
local function mapCall(method, ...)
  local map = feature("MapTools")
  if map then
    return map[method](map, ...)
  end
end
local function selectedPlayer()
  return game:GetService("Players"):FindFirstChild(apiRef and apiRef.config.get("MapTargetPlayer") or "")
end

-- teleports
local actions = {
  mm2Shoot = shoot,
  mm2Throw = throwKnife,
  mm2Map = function()
    return mapCall("TeleportToMap")
  end,
  mm2Lobby = function()
    return mapCall("TeleportToLobby")
  end,
  mm2Murderer = function()
    return mapCall("TeleportToRole", "Murderer")
  end,
  mm2Gun = function()
    return mapCall("TeleportToGun")
  end,
  mm2GunHolder = function()
    return mapCall("TeleportToRole", "GunHolder")
  end,
  mm2Player = function()
    return mapCall("TeleportToPlayer", selectedPlayer())
  end,
  mm2Walk = function()
    return mapCall("WalkToPlayer", selectedPlayer())
  end,
}

-- abilities
local abilities = {
  mm2Shoot = {
    available = function()
      return apiRef ~= nil and apiRef.config.get("ManualShootMurder") == true
    end,
    action = shoot,
  },
  mm2Throw = {
    available = function()
      return apiRef ~= nil and apiRef.config.get("ManualKnifeThrow") == true
    end,
    action = throwKnife,
  },
}
local Lifecycle = { actions = actions, shoot = shoot, throwKnife = throwKnife, feature = feature }

-- blocked
local function updateBlocked()
  local farm, pickup = feature("AutoFarm"), feature("AutoGunPickup")
  if (farm and farm.Farming) or (pickup and pickup.Busy) then
    return true
  end
  if not matchService then
    return false
  end
  local ok, inRound = pcall(matchService.GetContext, matchService)
  return ok and inRound == true
end

-- context
local function buildContext(api)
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

  -- services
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
  local noclip = api.import("universal/features/movement/noclip")
  local invisicam = api.import("universal/features/camera/camera_obstacles")

  -- internal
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
  for _, entry in ipairs({
    { "Coin", "farm/coins", "createCoins" },
    { "Match", "match/match_state" },
    { "Drops", "match/gun_drops" },
    { "Map", "farm/coins", "createNearest" },
  }) do
    internal.Services[entry[1]] = api.import("games/mm2/" .. entry[2])[entry[3] or "create"](internal)
  end

  -- features
  local features = internal.Features
  for _, entry in ipairs({
    { "ESP", "visual/esp" },
    { "AutoFarm", "farm/coin_farm" },
    { "AutoGunPickup", "farm/gun_pickup" },
    { "MapTools", "match/map_travel" },
    { "MurderCombat", "combat/knife_combat" },
    { "ShootMurder", "combat/shoot_murderer" },
    { "Hitbox", "combat/hitbox" },
    { "Alerts", "match/alerts" },
  }) do
    features[entry[1]] = api.import("games/mm2/" .. entry[2]).create(internal)
  end
  return { internal = internal, features = features, match = internal.Services.Match, owner = owner }
end

-- load
local function onLoad(api)
  apiRef = api
  local built = buildContext(api)
  owner, features, matchService = built.owner, built.features, built.match
  local internal = built.internal
  local f = features
  local function toggle(target, value)
    if value then
      target:Start()
    else
      target:Stop()
    end
  end

  -- bindings
  local bindings = {
    AutoFarm = function(v)
      if v then
        f.AutoFarm:Start()
      else
        f.AutoFarm:Stop(true)
      end
    end,
    AvoidMurdererCoins = function(v)
      f.AutoFarm.AvoidMurderer = v == true
    end,
    ResetWhenBagFull = function(v)
      f.AutoFarm:SetResetWhenBagFull(v)
    end,
    FarmSpeed = function(v)
      f.AutoFarm.Speed = math.clamp(tonumber(v) or 40, 5, 100)
    end,
    ManualShootMurder = function(v)
      f.ShootMurder:SetManualEnabled(v)
    end,
    ManualShootMurderAccuracy = function(v)
      f.ShootMurder:SetManualAccuracy(v)
    end,
    AutoShootMurder = function(v)
      f.ShootMurder:SetAutoEnabled(v)
    end,
    AutoShootMurderAccuracy = function(v)
      f.ShootMurder:SetAutoAccuracy(v)
    end,
    LegitSheriff = function(v)
      f.ShootMurder:SetWaitForKnife(v)
    end,
    AutoKnifeAttack = function(v)
      f.MurderCombat:SetAutoAttack(v)
    end,
    HitboxEnabled = function(v)
      toggle(f.Hitbox, v)
    end,
    HitboxExtra = function(v)
      f.Hitbox:SetExtra(v)
    end,
    AutoKnifeAttackTargets = function(v)
      f.MurderCombat:SetAttackTargets(v)
    end,
    AutoKnifeThrow = function(v)
      f.MurderCombat:SetAutoThrow(v)
    end,
    AutoKnifeThrowTargets = function(v)
      f.MurderCombat:SetThrowTargets(v)
    end,
    AutoGunPickup = function(v)
      toggle(f.AutoGunPickup, v)
    end,
    GunPickupSafety = function(v)
      f.AutoGunPickup:SetSafetyEnabled(v)
    end,
    AutoTeleportToGun = function(v)
      f.MapTools:SetAutoGunTeleport(v)
    end,
    FavoriteMap = function(v)
      f.MapTools:SetFavoriteMaps(v)
    end,
    ESPEnabled = function(v)
      toggle(f.ESP, v)
    end,
    ESPShowIdentity = function(v)
      f.ESP.ShowIdentity = v == true
    end,
    ESPShowUsername = function(v)
      f.ESP.ShowUsername = v == true
    end,
    ESPShowSelf = function(v)
      f.ESP:SetShowSelf(v)
    end,
    ESPShowSelfColor = function(v)
      if v then
        f.ESP.Colors.Self = Color3.new(v.r, v.g, v.b)
      end
    end,
    ESPShowDistance = function(v)
      f.ESP.ShowDistance = v == true
    end,
    AlertRoleAndMurderer = function(v)
      f.Alerts:SetRoleAndMurdererEnabled(v)
    end,
    AlertGunDropped = function(v)
      f.Alerts:SetGunDroppedEnabled(v)
    end,
  }
  for _, filter in ipairs({ "Murderer", "Sheriff", "Innocent", "Player", "CandyCoin", "Gun" }) do
    bindings["ESP" .. filter] = function(value)
      f.ESP:SetFilter(filter, value)
    end
    bindings["ESP" .. filter .. "Color"] = function(value)
      if value then
        f.ESP.Colors[filter] = Color3.new(value.r, value.g, value.b)
      end
    end
  end

  -- apply
  local function apply(key, value)
    if not bindings[key] then
      return
    end
    local ok, err = pcall(bindings[key], value)
    if not ok then
      api.log("MM2." .. key, tostring(err))
    end
  end
  for key in pairs(bindings) do
    if key ~= "AutoFarm" and key ~= "ESPEnabled" and key ~= "AutoGunPickup" then
      apply(key, api.config.get(key))
    end
  end
  for _, key in ipairs({ "ESPEnabled", "AutoGunPickup", "AutoFarm" }) do
    apply(key, api.config.get(key))
  end
  for key in pairs(bindings) do
    local disconnect = api.config.observe(key, function(changes)
      local value = changes[key]
      apply(key, value)
      if value == true and key == "ManualShootMurder" then
        internal.Notify(
          "Atirar no Murderer (manual)",
          "Ativado: use o botão de toque ou configure um atalho de teclado/controle. O envio é tentado sem checar seu cargo.",
          {
            id = "mm2.manual-shoot-role",
            duration = 5,
            color = Color3.fromRGB(70, 155, 255),
          }
        )
      elseif value == true and key == "ManualKnifeThrow" then
        internal.Notify(
          "Lançar a faca (manual)",
          "Ativado: use o botão de toque ou configure um atalho de teclado/controle. O envio é tentado sem checar seu cargo.",
          {
            id = "mm2.manual-knife-role",
            duration = 5,
            color = Color3.fromRGB(255, 65, 65),
          }
        )
      end
    end)
    api.scope.add(function()
      if type(disconnect) == "function" then
        disconnect()
      elseif disconnect and disconnect.Disconnect then
        disconnect:Disconnect()
      end
    end)
  end
end

-- unload
local function onUnload()
  if owner then
    owner.ShuttingDown = true
  end
  apiRef, features, matchService = nil, nil, nil
end

-- attach
function Lifecycle.attach(declaration)
  declaration.actions = actions
  declaration.abilities = abilities
  declaration.updateBlocked = updateBlocked
  declaration.onLoad = onLoad
  declaration.onUnload = onUnload
end

-- module
return Lifecycle
