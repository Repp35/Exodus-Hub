-- [[ MM2 ]]
--!optimize 2
-- Declarative game definition + wiring. Feature logic lives in the sibling
-- modules (combat, farm, esp, pickup, shoot, maptools, alerts, match, drops,
-- coin, map); this file only declares pages/minis/defaults and connects the
-- config keys to the features, exactly as the old game_ui + game_runtime did.
-- Menu is static, ordered by importance: Combate, Auto Farm, Visualização, Partida.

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
      title = "Combate",
      description = "Sheriff, Murderer e arma caída.",
      columns = 1,
      sections = {
        {
          title = "Sheriff",
          components = {
            {
              kind = "toggle",
              title = "Atirar no Murderer (manual)",
              key = "ManualShootMurder",
              description = "Mira automática: toque na Mini UI ou use o atalho. Precisa da arma na mão e visão livre dele.",
            },
            {
              kind = "slider",
              title = "Precisão do tiro",
              key = "ManualShootMurderAccuracy",
              parentKey = "ManualShootMurder",
              min = 0,
              max = 100,
              increment = 5,
              valueName = "%",
              description = "Abaixo de 100%, o tiro desvia de propósito.",
            },
            {
              kind = "keybind",
              title = "Atalho para atirar",
              key = "ShootKeybind",
              shortcutKey = "ShootKeybind",
              action = "mm2Shoot",
              parentKey = "ManualShootMurder",
              desktopOnly = true,
              silentShortcut = true,
            },
            {
              kind = "toggle",
              title = "Atirar no Murderer (automático)",
              key = "AutoShootMurder",
              description = "Atira sozinho quando ele está visível e você tem a arma.",
            },
            {
              kind = "slider",
              title = "Precisão do tiro",
              key = "AutoShootMurderAccuracy",
              parentKey = "AutoShootMurder",
              min = 0,
              max = 100,
              increment = 5,
              valueName = "%",
            },
            {
              kind = "toggle",
              title = "Aguardar ele sacar a faca",
              key = "LegitSheriff",
              sectionChild = true,
              description = "Vale para o tiro manual e o automático: só atira com a faca na mão dele.",
            },
          },
        },
        {
          title = "Murderer",
          components = {
            {
              kind = "toggle",
              title = "Atacar com a faca (automático)",
              key = "AutoKnifeAttack",
              description = "Golpeia quem estiver perto, com a faca na mão.",
            },
            {
              kind = "dropdown",
              title = "Alvo do ataque",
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
              title = "Lançar a faca (manual)",
              key = "ManualKnifeThrow",
              description = "Mira automática: toque na Mini UI ou use o atalho.",
            },
            {
              kind = "keybind",
              title = "Atalho para lançar a faca",
              key = "KnifeThrowKeybind",
              shortcutKey = "KnifeThrowKeybind",
              action = "mm2Throw",
              parentKey = "ManualKnifeThrow",
              desktopOnly = true,
              silentShortcut = true,
            },
            {
              kind = "toggle",
              title = "Lançar a faca (automático)",
              key = "AutoKnifeThrow",
              description = "Lança sozinho quando há alvo válido na mira.",
            },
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
              description = "Vale para o manual e o automático. Auto = todos, priorizando Sheriff/Herói visível.",
            },
            {
              kind = "slider",
              title = "Ângulo de mira do lançamento",
              key = "KnifeCone",
              sectionChild = true,
              min = 5,
              max = 85,
              increment = 1,
              valueName = "°",
              description = "Quão longe do centro da tela o alvo pode estar. Sheriff/Herói visível é priorizado mesmo fora do ângulo.",
            },
          },
        },
        {
          title = "Arma caída",
          components = {
            {
              kind = "toggle",
              title = "Coletar a arma do chão (automático)",
              key = "AutoGunPickup",
              description = "Pega a arma caída de qualquer distância, sem ir até ela.",
            },
            {
              kind = "toggle",
              title = "Não pegar com o Murderer por perto",
              key = "GunPickupSafety",
              sectionChild = true,
              description = "Espera se ele estiver perto da arma, de você, ou vendo a arma.",
            },
          },
        },
      },
    },
    {
      id = "mm2-farm",
      title = "Auto Farm",
      description = "Coleta de moedas durante a rodada.",
      columns = 1,
      sections = {
        {
          title = "Coleta de moedas",
          components = {
            {
              kind = "toggle",
              title = "Coletar moedas (automático)",
              key = "AutoFarm",
              description = "Vai de moeda em moeda sozinho durante a rodada.",
            },
            {
              kind = "slider",
              title = "Velocidade da coleta",
              key = "FarmSpeed",
              parentKey = "AutoFarm",
              min = 5,
              max = 100,
              increment = 1,
              valueName = "studs/s",
            },
            {
              kind = "toggle",
              title = "Evitar moedas perto do Murderer",
              key = "AvoidMurdererCoins",
              sectionChild = true,
              description = "Também pausa a coleta se ele chegar perto de você.",
            },
            {
              kind = "toggle",
              title = "Resetar com a bolsa cheia",
              key = "ResetWhenBagFull",
              sectionChild = true,
              description = "Só como inocente.",
            },
          },
        },
      },
    },
    {
      id = "mm2-visuals",
      title = "Visualização",
      description = "ESP de jogadores, moedas e arma caída.",
      columns = 1,
      sections = {
        {
          title = "ESP",
          components = {
            { kind = "checkbox", title = "ESP", key = "ESPEnabled" },
            {
              kind = "checkbox",
              title = "Mostrar função ou tipo",
              key = "ESPShowIdentity",
              sectionChild = true,
              description = "Função do jogador, ou tipo do objeto (moeda, doce, arma).",
            },
            { kind = "checkbox", title = "Nome de usuário", key = "ESPShowUsername", sectionChild = true },
            { kind = "checkbox", title = "Distância", key = "ESPShowDistance", sectionChild = true },
            { kind = "checkbox", title = "Meu personagem", key = "ESPShowSelf", sectionChild = true, tint = { 235, 235, 235 } },
            { kind = "checkbox", title = "Murderer", key = "ESPMurderer", sectionChild = true, tint = { 255, 65, 65 } },
            { kind = "checkbox", title = "Sheriff + Herói", key = "ESPSheriff", sectionChild = true, tint = { 70, 155, 255 } },
            { kind = "checkbox", title = "Inocentes", key = "ESPInnocent", sectionChild = true, tint = { 70, 220, 120 } },
            {
              kind = "checkbox",
              title = "Jogadores sem função",
              key = "ESPPlayer",
              sectionChild = true,
              tint = { 235, 235, 235 },
              description = "Quem está sem função na rodada, ex.: no lobby.",
            },
            { kind = "checkbox", title = "Doces / Moedas", key = "ESPCandyCoin", sectionChild = true, tint = { 255, 185, 70 } },
            { kind = "checkbox", title = "Arma caída", key = "ESPGun", sectionChild = true, tint = { 70, 225, 255 } },
          },
        },
      },
    },
    {
      id = "mm2-round",
      title = "Partida",
      description = "Avisos, teleportes, jogadores e votação de mapa.",
      columns = 1,
      sections = {
        {
          title = "Avisos",
          components = {
            {
              kind = "toggle",
              title = "Avisar minha função e quem é o Murderer",
              key = "AlertRoleAndMurderer",
              description = "Notificação com sua função e o nome dele.",
            },
            { kind = "toggle", title = "Avisar quando a arma cair", key = "AlertGunDropped" },
          },
        },
        {
          title = "Teleportes",
          components = {
            {
              kind = "button",
              title = "Teleportar para o mapa",
              shortcutKey = "MM2mm2MapKeybind",
              action = function()
                return actions.mm2Map()
              end,
            },
            {
              kind = "button",
              title = "Teleportar para o lobby",
              shortcutKey = "MM2mm2LobbyKeybind",
              action = function()
                return actions.mm2Lobby()
              end,
            },
            {
              kind = "button",
              title = "Teleportar para o Murderer",
              shortcutKey = "MM2mm2MurdererKeybind",
              action = function()
                return actions.mm2Murderer()
              end,
            },
            {
              kind = "button",
              title = "Teleportar para a arma caída",
              shortcutKey = "MM2mm2GunKeybind",
              action = function()
                return actions.mm2Gun()
              end,
            },
            {
              kind = "button",
              title = "Teleportar para quem está com a arma",
              shortcutKey = "MM2mm2GunHolderKeybind",
              action = function()
                return actions.mm2GunHolder()
              end,
            },
            {
              kind = "toggle",
              title = "Teleportar para a arma caída (automático)",
              key = "AutoTeleportToGun",
              description = "Teleporta uma vez para cada arma que cair. Você vai até ela, diferente de coletar.",
            },
          },
        },
        {
          title = "Jogadores",
          components = {
            {
              kind = "dropdown",
              title = "Jogador",
              key = "MapTargetPlayer",
              choiceSource = "mm2Players",
              options = { "None" },
              description = "Destino dos dois botões abaixo.",
            },
            {
              kind = "button",
              title = "Teleportar para o jogador",
              sectionChild = true,
              shortcutKey = "MM2mm2PlayerKeybind",
              action = function()
                return actions.mm2Player()
              end,
            },
            {
              kind = "button",
              title = "Andar até o jogador",
              sectionChild = true,
              shortcutKey = "MM2mm2WalkKeybind",
              action = function()
                return actions.mm2Walk()
              end,
              description = "Vai andando, sem teleportar.",
            },
          },
        },
        {
          title = "Votação",
          components = {
            {
              kind = "dropdown",
              title = "Votar neste mapa (automático)",
              key = "FavoriteMap",
              choiceSource = "mm2Maps",
              options = { "None" },
              description = "Anda até o pad desse mapa no lobby. Nenhum = não votar.",
            },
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
      groupTitle = "Mini UI",
      groupDescription = "Botão flutuante para atirar.",
      controlTitles = { invisible = "Botão invisível", transparency = "Transparência", scale = "Tamanho do botão" },
      controlDescriptions = {
        invisible = "Some da tela, mas continua clicável no mesmo lugar.",
        transparency = false,
        square = false,
        scale = false,
        movable = false,
        lock = false,
      },
      controlOrder = { "invisible", "transparency", "square", "scale", "movable", "lock" },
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
      groupTitle = "Mini UI",
      groupDescription = "Botão flutuante para lançar a faca.",
      controlTitles = { invisible = "Botão invisível", transparency = "Transparência", scale = "Tamanho do botão" },
      controlDescriptions = {
        invisible = "Some da tela, mas continua clicável no mesmo lugar.",
        transparency = false,
        square = false,
        scale = false,
        movable = false,
        lock = false,
      },
      controlOrder = { "invisible", "transparency", "square", "scale", "movable", "lock" },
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
    ["Combate"] = "Combat",
    ["Sheriff, Murderer e arma caída."] = "Sheriff, Murderer and dropped gun.",
    ["Atirar no Murderer (manual)"] = "Shoot the Murderer (manual)",
    ["Mira automática: toque na Mini UI ou use o atalho. Precisa da arma na mão e visão livre dele."] = "Auto-aim: tap the Mini UI or use the shortcut. Needs the gun in hand and a clear view of him.",
    ["Precisão do tiro"] = "Shot accuracy",
    ["Abaixo de 100%, o tiro desvia de propósito."] = "Below 100%, the shot misses on purpose.",
    ["Atalho para atirar"] = "Shoot shortcut",
    ["Atirar no Murderer (automático)"] = "Shoot the Murderer (automatic)",
    ["Atira sozinho quando ele está visível e você tem a arma."] = "Shoots on its own when he is visible and you have the gun.",
    ["Aguardar ele sacar a faca"] = "Wait for him to draw the knife",
    ["Vale para o tiro manual e o automático: só atira com a faca na mão dele."] = "Applies to manual and automatic shots: only shoots with the knife in his hand.",
    ["Atacar com a faca (automático)"] = "Attack with the knife (automatic)",
    ["Golpeia quem estiver perto, com a faca na mão."] = "Strikes whoever is close, with the knife in hand.",
    ["Alvo do ataque"] = "Attack target",
    ["Todos"] = "All",
    ["Sheriff / Herói"] = "Sheriff / Hero",
    ["Inocentes"] = "Innocents",
    ["Lançar a faca (manual)"] = "Throw the knife (manual)",
    ["Mira automática: toque na Mini UI ou use o atalho."] = "Auto-aim: tap the Mini UI or use the shortcut.",
    ["Atalho para lançar a faca"] = "Knife throw shortcut",
    ["Lançar a faca (automático)"] = "Throw the knife (automatic)",
    ["Lança sozinho quando há alvo válido na mira."] = "Throws on its own when there is a valid target in aim.",
    ["Alvo do lançamento"] = "Throw target",
    ["Mais próximo"] = "Nearest",
    ["Vale para o manual e o automático. Auto = todos, priorizando Sheriff/Herói visível."] = "Applies to manual and automatic. Auto = everyone, prioritizing a visible Sheriff/Hero.",
    ["Ângulo de mira do lançamento"] = "Throw aim angle",
    ["Quão longe do centro da tela o alvo pode estar. Sheriff/Herói visível é priorizado mesmo fora do ângulo."] = "How far from the center of the screen the target can be. A visible Sheriff/Hero is prioritized even outside the angle.",
    ["Arma caída"] = "Dropped gun",
    ["Coletar a arma do chão (automático)"] = "Collect the dropped gun (automatic)",
    ["Pega a arma caída de qualquer distância, sem ir até ela."] = "Picks up the dropped gun from any distance, without going to it.",
    ["Não pegar com o Murderer por perto"] = "Don't collect with the Murderer nearby",
    ["Espera se ele estiver perto da arma, de você, ou vendo a arma."] = "Waits if he is near the gun, near you, or watching the gun.",
    ["Coleta de moedas durante a rodada."] = "Coin collection during the round.",
    ["Coleta de moedas"] = "Coin collection",
    ["Coletar moedas (automático)"] = "Collect coins (automatic)",
    ["Vai de moeda em moeda sozinho durante a rodada."] = "Goes from coin to coin on its own during the round.",
    ["Velocidade da coleta"] = "Collection speed",
    ["Evitar moedas perto do Murderer"] = "Avoid coins near the Murderer",
    ["Também pausa a coleta se ele chegar perto de você."] = "Also pauses collection if he comes near you.",
    ["Resetar com a bolsa cheia"] = "Reset with a full bag",
    ["Só como inocente."] = "Only as an innocent.",
    ["Visualização"] = "Visuals",
    ["ESP de jogadores, moedas e arma caída."] = "ESP for players, coins and the dropped gun.",
    ["Mostrar função ou tipo"] = "Show role or type",
    ["Função do jogador, ou tipo do objeto (moeda, doce, arma)."] = "The player's role, or the object type (coin, candy, gun).",
    ["Nome de usuário"] = "Username",
    ["Distância"] = "Distance",
    ["Meu personagem"] = "My character",
    ["Sheriff + Herói"] = "Sheriff + Hero",
    ["Jogadores sem função"] = "Players without a role",
    ["Quem está sem função na rodada, ex.: no lobby."] = "Whoever has no role in the round, e.g. in the lobby.",
    ["Doces / Moedas"] = "Candy / Coins",
    ["Partida"] = "Round",
    ["Avisos, teleportes, jogadores e votação de mapa."] = "Alerts, teleports, players and map voting.",
    ["Avisos"] = "Alerts",
    ["Avisar minha função e quem é o Murderer"] = "Notify my role and the Murderer",
    ["Notificação com sua função e o nome dele."] = "Notification with your role and his name.",
    ["Avisar quando a arma cair"] = "Notify when the gun drops",
    ["Teleportes"] = "Teleports",
    ["Teleportar para o mapa"] = "Teleport to the map",
    ["Teleportar para o lobby"] = "Teleport to the lobby",
    ["Teleportar para o Murderer"] = "Teleport to the Murderer",
    ["Teleportar para a arma caída"] = "Teleport to the dropped gun",
    ["Teleportar para quem está com a arma"] = "Teleport to the gun holder",
    ["Teleportar para a arma caída (automático)"] = "Teleport to the dropped gun (automatic)",
    ["Teleporta uma vez para cada arma que cair. Você vai até ela, diferente de coletar."] = "Teleports once for each gun that drops. You go to it, unlike collecting.",
    ["Jogadores"] = "Players",
    ["Jogador"] = "Player",
    ["Destino dos dois botões abaixo."] = "Destination of the two buttons below.",
    ["Teleportar para o jogador"] = "Teleport to the player",
    ["Andar até o jogador"] = "Walk to the player",
    ["Vai andando, sem teleportar."] = "Walks there, without teleporting.",
    ["Votação"] = "Voting",
    ["Votar neste mapa (automático)"] = "Vote for this map (automatic)",
    ["Anda até o pad desse mapa no lobby. Nenhum = não votar."] = "Walks to this map's pad in the lobby. None = don't vote.",
    ["Botão flutuante para atirar."] = "Floating button to shoot.",
    ["Botão flutuante para lançar a faca."] = "Floating button to throw the knife.",
    ["Botão invisível"] = "Invisible button",
    ["Transparência"] = "Transparency",
    ["Tamanho do botão"] = "Button size",
    ["Lançar\nFaca"] = "Throw\nKnife",
  },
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
  local invisicam = api.import("universal/invisi_cam")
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
