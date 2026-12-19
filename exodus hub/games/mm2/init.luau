-- [[ MM2 ]]
--!optimize 2
-- Declarative game definition + wiring. Feature logic lives in the sibling
-- modules (combat, farm, esp, pickup, shoot, maptools, alerts, match, drops,
-- coin, map); this file only declares pages/minis/defaults and connects the
-- config keys to the features, exactly as the old game_ui + game_runtime did.
-- Menu is static, ordered by importance: Combate, Farm, Visuals, Partida.

local apiRef, owner, features, matchService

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

local definition = {
  pages = {
    {
      id = "mm2-combat",
      title = "Combat",
      description = "Sheriff, Murderer e arma no chão.",
      columns = 1,
      sections = {
        {
          title = "Sheriff",
          components = {
            {
              kind = "toggle",
              title = "Shoot Murder manual",
              key = "ManualShootMurder",
              description = "Use a Mini UI no mobile ou o atalho no PC/controle.",
            },
            { kind = "toggle", title = "Botão de Shoot invisível", key = "ManualShootMurderInvisible", mobileOnly = true, parentKey = "ManualShootMurder" },
            { kind = "toggle", title = "Botão de Shoot quadrado", key = "ShootMiniSquare", mobileOnly = true, parentKey = "ManualShootMurder" },
            {
              kind = "slider",
              title = "Tamanho do botão de Shoot",
              key = "ShootMiniScale",
              mobileOnly = true,
              parentKey = "ManualShootMurder",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Precisão do Shoot manual",
              key = "ManualShootMurderAccuracy",
              parentKey = "ManualShootMurder",
              min = 0,
              max = 100,
              increment = 5,
              valueName = "%",
            },
            {
              kind = "keybind",
              title = "Tecla para Shoot Murder",
              key = "ShootKeybind",
              shortcutKey = "ShootKeybind",
              action = "mm2Shoot",
              parentKey = "ManualShootMurder",
              desktopOnly = true,
              silentShortcut = true,
            },
            { kind = "toggle", title = "Auto Shoot Murder", key = "AutoShootMurder" },
            {
              kind = "slider",
              title = "Precisão do Auto Shoot",
              key = "AutoShootMurderAccuracy",
              parentKey = "AutoShootMurder",
              min = 0,
              max = 100,
              increment = 5,
              valueName = "%",
            },
            { kind = "toggle", title = "Legit", key = "LegitSheriff", sectionChild = true, description = "Aguarda o assassino sacar a faca." },
          },
        },
        {
          title = "Murderer",
          components = {
            { kind = "toggle", title = "Auto Attack (faca)", key = "AutoKnifeAttack" },
            {
              kind = "dropdown",
              title = "Alvo do Auto Attack",
              key = "AutoKnifeAttackTargets",
              parentKey = "AutoKnifeAttack",
              options = {
                { value = "All", label = "Todos" },
                { value = "Sheriff/Hero", label = "Sheriff / Herói" },
                { value = "Innocent", label = "Inocentes" },
              },
            },
            {
              kind = "toggle",
              title = "Manual Lançar Faca",
              key = "ManualKnifeThrow",
              description = "Use a Mini UI ou atalho. Prioriza o Sheriff visível.",
            },
            { kind = "toggle", title = "Botão de faca invisível", key = "ManualKnifeInvisible", mobileOnly = true, parentKey = "ManualKnifeThrow" },
            { kind = "toggle", title = "Botão de faca quadrado", key = "KnifeMiniSquare", mobileOnly = true, parentKey = "ManualKnifeThrow" },
            {
              kind = "slider",
              title = "Tamanho do botão de faca",
              key = "KnifeMiniScale",
              mobileOnly = true,
              parentKey = "ManualKnifeThrow",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "keybind",
              title = "Tecla para lançar faca",
              key = "KnifeThrowKeybind",
              shortcutKey = "KnifeThrowKeybind",
              action = "mm2Throw",
              parentKey = "ManualKnifeThrow",
              desktopOnly = true,
              silentShortcut = true,
            },
            { kind = "toggle", title = "Auto Lançar Faca", key = "AutoKnifeThrow" },
            {
              kind = "dropdown",
              title = "Alvo do lançamento",
              key = "AutoKnifeThrowTargets",
              sectionChild = true,
              options = {
                "Auto",
                { value = "Sheriff/Hero", label = "Sheriff / Herói" },
                { value = "Innocent", label = "Inocentes" },
                { value = "Nearest", label = "Mais próximo" },
              },
              description = "Seleção compartilhada entre o lançamento manual e automático.",
            },
            {
              kind = "slider",
              title = "Área de mira da faca",
              key = "KnifeCone",
              sectionChild = true,
              min = 5,
              max = 85,
              increment = 1,
              valueName = "°",
              description = "Amplia a mira. Sheriff/Herói visível tem prioridade.",
            },
          },
        },
        {
          title = "Arma no chão",
          components = {
            { kind = "toggle", title = "Auto Pick Gun", key = "AutoGunPickup" },
            {
              kind = "toggle",
              title = "Evitar o Murderer ao pegar a arma",
              key = "GunPickupSafety",
              sectionChild = true,
              description = "Evita coletar a arma sob ameaça do assassino.",
            },
          },
        },
      },
    },
    {
      id = "mm2-farm",
      title = "Auto Farm",
      description = "Coleta de moedas, velocidade e comportamento quando a bolsa enche.",
      columns = 1,
      sections = {
        {
          title = "Coleta de moedas",
          components = {
            { kind = "toggle", title = "Auto Farm", key = "AutoFarm" },
            { kind = "toggle", title = "Evitar moedas perto do Murderer", key = "AvoidMurdererCoins", sectionChild = true },
            { kind = "toggle", title = "Reset com a bolsa cheia (inocente)", key = "ResetWhenBagFull", sectionChild = true },
            {
              kind = "slider",
              title = "Velocidade do Auto Farm",
              key = "FarmSpeed",
              parentKey = "AutoFarm",
              min = 5,
              max = 100,
              increment = 1,
              valueName = "studs/s",
            },
          },
        },
      },
    },
    {
      id = "mm2-visuals",
      title = "Visuals",
      description = "ESP de jogadores e objetos, informações exibidas e cores.",
      columns = 1,
      sections = {
        {
          title = "ESP de jogadores e objetos",
          components = {
            { kind = "checkbox", title = "ESP", key = "ESPEnabled" },
            { kind = "checkbox", title = "Mostrar função ou tipo de objeto", key = "ESPShowIdentity", parentKey = "ESPEnabled" },
            { kind = "checkbox", title = "Username", key = "ESPShowUsername", parentKey = "ESPEnabled" },
            { kind = "checkbox", title = "Mostrar meu personagem", key = "ESPShowSelf", parentKey = "ESPEnabled", tint = { 235, 235, 235 } },
            { kind = "checkbox", title = "Mostrar distância", key = "ESPShowDistance", parentKey = "ESPEnabled" },
            { kind = "checkbox", title = "Murderer", key = "ESPMurderer", parentKey = "ESPEnabled", tint = { 255, 65, 65 } },
            { kind = "checkbox", title = "Sheriff + Herói", key = "ESPSheriff", parentKey = "ESPEnabled", tint = { 70, 155, 255 } },
            { kind = "checkbox", title = "Inocentes", key = "ESPInnocent", parentKey = "ESPEnabled", tint = { 70, 220, 120 } },
            { kind = "checkbox", title = "Outros jogadores", key = "ESPPlayer", parentKey = "ESPEnabled", tint = { 235, 235, 235 } },
            { kind = "checkbox", title = "Doces / Moedas", key = "ESPCandyCoin", parentKey = "ESPEnabled", tint = { 255, 185, 70 } },
            { kind = "checkbox", title = "Arma no chão", key = "ESPGun", parentKey = "ESPEnabled", tint = { 70, 225, 255 } },
          },
        },
      },
    },
    {
      id = "mm2-round",
      title = "Partida",
      description = "Avisos, votação de mapa, teleportes e jogadores.",
      columns = 1,
      sections = {
        {
          title = "Avisos",
          components = {
            { kind = "toggle", title = "Avisar minha função e quem é o Murderer", key = "AlertRoleAndMurderer" },
            { kind = "toggle", title = "Avisar quando a arma cair", key = "AlertGunDropped" },
          },
        },
        {
          title = "Teleporte",
          components = {
            {
              kind = "button",
              title = "Teleport para o mapa",
              shortcutKey = "MM2mm2MapKeybind",
              action = function()
                return actions.mm2Map()
              end,
            },
            {
              kind = "button",
              title = "Teleport para o lobby",
              shortcutKey = "MM2mm2LobbyKeybind",
              action = function()
                return actions.mm2Lobby()
              end,
            },
            {
              kind = "button",
              title = "Teleport para o Murderer",
              shortcutKey = "MM2mm2MurdererKeybind",
              action = function()
                return actions.mm2Murderer()
              end,
            },
            {
              kind = "button",
              title = "Teleport para a arma",
              shortcutKey = "MM2mm2GunKeybind",
              action = function()
                return actions.mm2Gun()
              end,
            },
            {
              kind = "button",
              title = "Teleport para quem está com a arma",
              shortcutKey = "MM2mm2GunHolderKeybind",
              action = function()
                return actions.mm2GunHolder()
              end,
            },
            { kind = "toggle", title = "Auto Teleport para a arma", key = "AutoTeleportToGun" },
          },
        },
        {
          title = "Jogadores",
          components = {
            { kind = "dropdown", title = "Player", key = "MapTargetPlayer", choiceSource = "mm2Players", options = { "None" } },
            {
              kind = "button",
              title = "Teleport para o player",
              sectionChild = true,
              shortcutKey = "MM2mm2PlayerKeybind",
              action = function()
                return actions.mm2Player()
              end,
            },
            {
              kind = "button",
              title = "Andar até o player",
              sectionChild = true,
              shortcutKey = "MM2mm2WalkKeybind",
              action = function()
                return actions.mm2Walk()
              end,
            },
          },
        },
        {
          title = "Votação",
          components = {
            { kind = "dropdown", title = "Mapa preferido para votar", key = "FavoriteMap", choiceSource = "mm2Maps", options = { "None" } },
          },
        },
      },
    },
  },
  minis = {
    {
      id = "MM2Shoot",
      mobileOnly = true,
      title = "Shoot\nMurder",
      action = function()
        return shoot()
      end,
      visibleKey = "ManualShootMurder",
      invisibleKey = "ManualShootMurderInvisible",
      squareKey = "ShootMiniSquare",
      scaleKey = "ShootMiniScale",
      xKey = "ShootMiniX",
      yKey = "ShootMiniY",
      shape = "square",
      color = "accent",
      ability = "mm2Shoot",
    },
    {
      id = "MM2Knife",
      mobileOnly = true,
      title = "Lançar\nFaca",
      action = function()
        return throwKnife()
      end,
      visibleKey = "ManualKnifeThrow",
      invisibleKey = "ManualKnifeInvisible",
      squareKey = "KnifeMiniSquare",
      scaleKey = "KnifeMiniScale",
      xKey = "KnifeMiniX",
      yKey = "KnifeMiniY",
      shape = "square",
      color = "red",
      ability = "mm2Throw",
    },
  },
}
local defaults = {
  ShootKeybind = Enum.KeyCode.Q,
  KnifeThrowKeybind = Enum.KeyCode.E,
  AutoFarm = false,
  AvoidMurdererCoins = false,
  ResetWhenBagFull = false,
  FarmSpeed = 40,
  ManualShootMurder = false,
  ManualShootMurderInvisible = false,
  ManualShootMurderAccuracy = 100,
  AutoShootMurder = false,
  AutoShootMurderAccuracy = 100,
  LegitSheriff = false,
  AutoKnifeAttack = false,
  AutoKnifeAttackTargets = "All",
  ManualKnifeThrow = false,
  ManualKnifeInvisible = false,
  AutoKnifeThrow = false,
  AutoKnifeThrowTargets = "Auto",
  KnifeCone = 35,
  AutoGunPickup = true,
  GunPickupSafety = false,
  AutoTeleportToGun = false,
  MapTargetPlayer = "None",
  FavoriteMap = "None",
  ESPEnabled = true,
  ESPShowIdentity = true,
  ESPShowUsername = true,
  ESPShowSelf = true,
  ESPShowDistance = true,
  ESPMurderer = true,
  ESPPlayer = true,
  ESPSheriff = true,
  ESPInnocent = true,
  ESPCandyCoin = false,
  ESPGun = true,
  AlertRoleAndMurderer = true,
  AlertGunDropped = true,
  ShootMiniSquare = true,
  ShootMiniScale = 1,
  KnifeMiniSquare = true,
  KnifeMiniScale = 1,
}
-- Same normalization the old game_ui ran at load: every non-mobile
-- toggle/checkbox/button gets a shortcut keybind (default Unknown), and a
-- tinted checkbox becomes color-editable with a "<key>Color" config key.
for _, page in ipairs(definition.pages) do
  for _, section in ipairs(page.sections) do
    for _, component in ipairs(section.components) do
      if component.key and defaults[component.key] ~= nil then
        component.default = defaults[component.key]
      end
      if component.choiceSource == "mm2Players" then
        component.choices = function()
          local map = feature("MapTools")
          return map and map:GetPlayerOptions() or { "None" }
        end
      elseif component.choiceSource == "mm2Maps" then
        component.choices = function()
          local map = feature("MapTools")
          return map and map:GetFavoriteMapOptions() or { "None" }
        end
      end
      if
        not component.mobileOnly
        and component.action ~= actions.mm2Shoot
        and component.action ~= actions.mm2Throw
        and (component.kind == "toggle" or component.kind == "checkbox" or component.kind == "button")
      then
        component.shortcutKey = component.shortcutKey or ("MM2" .. (component.key or "Action") .. "Keybind")
      end
      if component.shortcutKey and defaults[component.shortcutKey] == nil then
        defaults[component.shortcutKey] = Enum.KeyCode.Unknown
      end
      if component.tint then
        component.colorEditable = true
        component.colorKey = component.key .. "Color"
        defaults[component.colorKey] = { r = component.tint[1] / 255, g = component.tint[2] / 255, b = component.tint[3] / 255, a = 1 }
        component.color = Color3.fromRGB(table.unpack(component.tint))
        component.tint = nil
      end
    end
  end
end

local translations = {
  ["en-US"] = {
    ["Partida"] = "Round",
    ["Avisos"] = "Alerts",
    ["Votação"] = "Voting",
    ["Teleporte"] = "Teleport",
    ["Jogadores"] = "Players",
    ["Avisos, votação de mapa, teleportes e jogadores."] = "Alerts, map voting, teleports and players.",
    ["Sheriff, Murderer e arma no chão."] = "Sheriff, Murderer and dropped gun.",
    ["Avisar minha função e quem é o Murderer"] = "Notify my role and the Murderer",
    ["Avisar quando a arma cair"] = "Notify when the gun drops",
    ["Mapa preferido para votar"] = "Preferred map vote",
    ["Teleport para o mapa"] = "Teleport to map",
    ["Teleport para o lobby"] = "Teleport to lobby",
    ["Teleport para o Murderer"] = "Teleport to Murderer",
    ["Teleport para a arma"] = "Teleport to gun",
    ["Teleport para quem está com a arma"] = "Teleport to gun holder",
    ["Auto Teleport para a arma"] = "Auto teleport to gun",
    ["Teleport para o player"] = "Teleport to player",
    ["Andar até o player"] = "Walk to player",
    ["Use a Mini UI no mobile ou o atalho no PC/controle."] = "Use the Mini UI on touch or a keyboard/controller shortcut.",
    ["Botão de Shoot invisível"] = "Invisible Shoot button",
    ["Botão de Shoot quadrado"] = "Square Shoot button",
    ["Tamanho do botão de Shoot"] = "Shoot button size",
    ["Precisão do Shoot manual"] = "Manual Shoot accuracy",
    ["Tecla para Shoot Murder"] = "Shoot Murder shortcut",
    ["Precisão do Auto Shoot"] = "Auto Shoot accuracy",
    ["Aguarda o assassino sacar a faca."] = "Wait for the Murderer to draw their knife.",
    ["Alvo do Auto Attack"] = "Auto Attack target",
    ["Todos"] = "All",
    ["Sheriff / Herói"] = "Sheriff / Hero",
    ["Inocentes"] = "Innocents",
    ["Manual Lançar Faca"] = "Manual knife throw",
    ["Use a Mini UI ou atalho. Prioriza o Sheriff visível."] = "Use the Mini UI or shortcut. Prioritizes the visible Sheriff.",
    ["Botão de faca invisível"] = "Invisible knife button",
    ["Botão de faca quadrado"] = "Square knife button",
    ["Tamanho do botão de faca"] = "Knife button size",
    ["Tecla para lançar faca"] = "Knife throw shortcut",
    ["Auto Lançar Faca"] = "Auto knife throw",
    ["Alvo do lançamento"] = "Throw target",
    ["Mais próximo"] = "Nearest",
    ["Seleção compartilhada entre o lançamento manual e automático."] = "Target selection is shared by manual and automatic throws.",
    ["Área de mira da faca"] = "Knife aim cone",
    ["Amplia a mira. Sheriff/Herói visível tem prioridade."] = "Widen the aim cone. A visible Sheriff/Hero has priority.",
    ["Evitar o Murderer ao pegar a arma"] = "Avoid the Murderer when collecting the gun",
    ["Evita coletar a arma sob ameaça do assassino."] = "Avoid collecting the gun while threatened by the Murderer.",
    ["Coleta de moedas, velocidade e comportamento quando a bolsa enche."] = "Coin collection, speed, and behavior when the bag fills up.",
    ["Coleta de moedas"] = "Coin collection",
    ["Evitar moedas perto do Murderer"] = "Avoid coins near the Murderer",
    ["Reset com a bolsa cheia (inocente)"] = "Reset when bag is full (innocent)",
    ["Velocidade do Auto Farm"] = "Auto Farm speed",
    ["ESP de jogadores e objetos, informações exibidas e cores."] = "Player and object ESP, displayed information, and colors.",
    ["ESP de jogadores e objetos"] = "Player and object ESP",
    ["Mostrar função ou tipo de objeto"] = "Show role or object type",
    ["Mostrar meu personagem"] = "Show my character",
    ["Mostrar distância"] = "Show distance",
    ["Sheriff + Herói"] = "Sheriff + Hero",
    ["Outros jogadores"] = "Other players",
    ["Doces / Moedas"] = "Candy / Coins",
    ["Arma no chão"] = "Dropped gun",
    ["Lançar\nFaca"] = "Throw\nKnife",
  },
}

translations["pt-BR"] = {
  ["Auto Pick Gun"] = "Coletar arma automaticamente",
  ["Auto Teleport para a arma"] = "Teleportar automaticamente até a arma",
  ["Combat"] = "Combate",
  ["Legit"] = "Aguardar o assassino sacar a faca",
  ["Player"] = "Jogador",
  ["Tecla para Shoot Murder"] = "Atalho para Shoot Murder",
  ["Tecla para lançar faca"] = "Atalho para lançar faca",
  ["Visuals"] = "Visualização",
}
-- Fingerprint from the old hub.json: all three probes must exist, plus at
-- least one of the "any" probes. First path segment may match recursively.
local function probe(service, paths, class)
  local ok, found = pcall(function()
    for _, path in ipairs(paths) do
      local parent = game:GetService(service)
      for index, name in ipairs(path) do
        parent = parent and parent:FindFirstChild(name, index == 1)
      end
      if parent ~= nil and (not class or parent:IsA(class)) then
        return true
      end
    end
    return false
  end)
  return ok and found == true
end

local function fingerprint()
  local all = {
    probe("ReplicatedStorage", { { "Remotes", "Gameplay", "GetCurrentPlayerData" }, { "GetCurrentPlayerData" }, { "GetPlayerData" } }, "RemoteFunction"),
    probe("ReplicatedStorage", { { "Database", "Sync" }, { "Modules", "Sync" }, { "Sync" } }, "ModuleScript"),
    probe("ReplicatedStorage", { { "Modules", "CurrentRoundClient" }, { "CurrentRoundClient" } }, "ModuleScript"),
  }
  for _, found in ipairs(all) do
    if not found then
      return false
    end
  end
  return probe("ReplicatedStorage", { { "Remotes", "Gameplay", "RoundStart" }, { "Remotes", "Gameplay", "RoundEndFade" } }, "RemoteEvent")
    or probe("Workspace", { { "RegularLobby" } }, "Model")
    or probe("ReplicatedStorage", { { "Modules", "ItemID" } }, "ModuleScript")
end

local function onLoad(api)
  apiRef = api
  owner = { ShuttingDown = false }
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
  local invisicam = api.import("universal/invisicam")
  local internal = {
    Roblox = services,
    -- ESP world markers are created by the UI kit (never by the game):
    -- api.ui.kit.markers { label, billboard, highlight, destroy }.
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
  matchService = internal.Services.Match
  features = internal.Features
  for _, entry in ipairs({
    { "ESP", "esp" },
    { "AutoFarm", "farm" },
    { "AutoGunPickup", "pickup" },
    { "MapTools", "maptools" },
    { "MurderCombat", "combat" },
    { "ShootMurder", "shoot" },
    { "Alerts", "alerts" },
  }) do
    features[entry[1]] = api.import("games/mm2/" .. entry[2]).create(internal)
  end

  local f = features
  local function toggle(target, value)
    if value then
      target:Start()
    else
      target:Stop()
    end
  end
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
  local function apply(key, value)
    if not bindings[key] then
      return
    end
    local ok, err = pcall(bindings[key], value)
    if not ok then
      api.log("MM2." .. key, tostring(err))
    end
  end
  -- Settings first, then the features that start loops.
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
          "Shoot Murder manual",
          "Ativado: use o botão de toque ou configure um atalho de teclado/controle. O envio é tentado sem checar seu cargo.",
          {
            id = "mm2.manual-shoot-role",
            duration = 5,
            color = Color3.fromRGB(70, 155, 255),
          }
        )
      elseif value == true and key == "ManualKnifeThrow" then
        internal.Notify(
          "Lançamento manual",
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

local function onUnload()
  if owner then
    owner.ShuttingDown = true
  end
  -- Keep `owner` (ShuttingDown = true): scope cleanups still read it
  -- after onUnload; the next onLoad replaces it.
  apiRef, features, matchService = nil, nil, nil
end

return {
  title = "Murder Mystery",
  places = { 142823291, 115744583613781, 89259651049585, 131563127340874, 137173049886119, 127066479584274, 12928877533, 107863754821263 },
  universes = { 66654135, 7330597503 },
  fingerprint = fingerprint,
  defaults = defaults,
  pages = definition.pages,
  minis = definition.minis,
  translations = translations,
  actions = actions,
  abilities = {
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
  },
  -- Whole round while he is alive in it (GetContext), plus the farm /
  -- gun-pickup transactions that also run outside a round. pcall-guarded:
  -- an error here would count as blocked forever.
  updateBlocked = function()
    local farm, pickup = feature("AutoFarm"), feature("AutoGunPickup")
    if (farm and farm.Farming) or (pickup and pickup.Busy) then
      return true
    end
    if not matchService then
      return false
    end
    local ok, inRound = pcall(matchService.GetContext, matchService)
    return ok and inRound == true
  end,
  onLoad = onLoad,
  onUnload = onUnload,
}
