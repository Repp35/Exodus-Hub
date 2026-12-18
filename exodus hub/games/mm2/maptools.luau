--!optimize 2
-- [[ maptools ]]
local function create(API)
  local Player, Services, Runtime, Match, Drops = API.Player, API.Roblox, API.Runtime, API.Services.Match, API.Services.Drops
  local MapTools = { FavoriteMaps = {}, AutoGunTeleportEnabled = false, IsWalking = false, MovementOwner = nil }
  local moveGeneration, moveThread, voteThread, autoGunThread = 0, nil, nil, nil
  local manualMoveUntil, voteRetryAt, voteBackoff = 0, 0, 2
  local function notify(content)
    API.Notify("Mapa", content)
  end
  local function localParts()
    local character = Player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not character:IsDescendantOf(Services.Workspace) or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
      return nil
    end
    return character, humanoid, root
  end
  -- Single teleport path: always zeroes velocity, one notify per outcome.
  local function teleportTo(cframe, success, failure)
    local character, _, root = localParts()
    if not character then
      notify("Seu personagem não está disponível para teleportar.")
      return false
    end
    local ok = pcall(function()
      character:PivotTo(cframe)
      root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
    end)
    if success then
      notify(ok and success or failure)
    end
    return ok
  end
  local function optionsFrom(names)
    local options, seen = { "None" }, { None = true }
    for _, name in ipairs(names) do
      if not seen[name] then
        seen[name], options[#options + 1] = true, name
      end
    end
    table.sort(options, function(a, b)
      return a == "None" or b ~= "None" and a:lower() < b:lower()
    end)
    return options
  end
  function MapTools:GetPlayerOptions()
    local names = {}
    for _, target in ipairs(Services.Players:GetPlayers()) do
      if target ~= Player then
        names[#names + 1] = target.Name
      end
    end
    return optionsFrom(names)
  end
  function MapTools:GetFavoriteMapOptions()
    local names = table.clone(self.FavoriteMaps)
    for _, entry in ipairs(self:GetVoteBoard()) do
      names[#names + 1] = entry.Name
    end
    return optionsFrom(names)
  end
  function MapTools:TeleportToMap()
    local _, map = Match:GetRoundContext()
    local spawns = map and map:FindFirstChild("Spawns")
    local spawn = spawns and spawns:FindFirstChildWhichIsA("BasePart", true)
    if not spawn then
      notify(map and "Não encontrei um ponto de spawn no mapa." or "Não há um mapa carregado no momento.")
      return false
    end
    return teleportTo(spawn.CFrame, "Teleportado para " .. tostring(map:GetAttribute("MapID")) .. ".", "Não foi possível teleportar para o mapa.")
  end
  function MapTools:TeleportToLobby()
    local lobby = Services.Workspace:FindFirstChild("RegularLobby")
    if not lobby then
      notify("Lobby não encontrado.")
      return false
    end
    local spawn = lobby:FindFirstChildWhichIsA("SpawnLocation", true)
    for _, name in ipairs({ "LobbySpawn", "Spawn", "SpawnPoint" }) do
      local candidate = not spawn and lobby:FindFirstChild(name, true)
      spawn = candidate and candidate:IsA("BasePart") and candidate or spawn
    end
    local destination = spawn and spawn.CFrame + Vector3.new(0, 4, 0)
    if not destination and lobby:IsA("Model") then
      local box, size = lobby:GetBoundingBox()
      destination = box * CFrame.new(0, size.Y / 2 + 5, 0)
    elseif not destination and lobby:IsA("BasePart") then
      destination = lobby.CFrame + Vector3.new(0, lobby.Size.Y / 2 + 4, 0)
    end
    if not destination then
      notify("Não encontrei um local válido no lobby.")
      return false
    end
    return teleportTo(destination, "Teleportado para o lobby.", "Falha no teleporte.")
  end
  -- Teleports to the nearest dropped gun; returns its part on success.
  local function gunTeleport(silent, skip)
    local _, map = Match:GetRoundContext()
    local _, _, root = localParts()
    local nearest, distance
    if map and root then
      for _, gun in ipairs(Drops:GetAll()) do
        local part = Drops:GetPart(gun)
        local gap = part and (root.Position - part.Position).Magnitude
        if gap and (not distance or gap < distance) then
          nearest, distance = part, gap
        end
      end
    end
    if not nearest then
      if not silent then
        notify(map and "Não encontrei uma arma caída no mapa." or "Não há uma partida em andamento.")
      end
      return nil
    end
    if nearest == skip then
      return nearest
    end
    local ok =
      teleportTo(nearest.CFrame + Vector3.new(0, 2.5, 0), not silent and "Teleportado até a arma caída.", "Não foi possível teleportar até a arma.")
    return ok and nearest or nil
  end
  function MapTools:TeleportToGun()
    return gunTeleport(false) ~= nil
  end
  -- The auto-gun thread only exists while the toggle is on, and each
  -- dropped gun is teleported to once per character.
  function MapTools:SetAutoGunTeleport(enabled)
    self.AutoGunTeleportEnabled = enabled == true
    if not self.AutoGunTeleportEnabled or autoGunThread then
      return
    end
    autoGunThread = Runtime:TrackTask(task.spawn(function()
      local lastGun, lastCharacter
      while MapTools.AutoGunTeleportEnabled and not Runtime.ShuttingDown do
        local character = localParts()
        if character ~= lastCharacter then
          lastGun, lastCharacter = nil, character
        end
        local part = gunTeleport(true, lastGun)
        if part and part ~= lastGun then
          lastGun = part
        end
        task.wait(0.15)
      end
      autoGunThread = nil
    end))
  end
  local function aliveTarget(target)
    if not target or target == Player or target:GetAttribute("Alive") == false then
      return nil
    end
    local profiles = Match:GetPlayerData()
    local character, _, root = Match:AliveCharacter(target, profiles and profiles[target.Name])
    return character, root
  end
  function MapTools:TeleportToPlayer(target)
    local character, root = aliveTarget(target)
    if not character then
      notify("Escolha outro jogador vivo.")
      return false
    end
    return teleportTo(root.CFrame * CFrame.new(0, 0, 3), "Teleportado até " .. target.DisplayName .. ".", "Não foi possível teleportar até o jogador.")
  end
  function MapTools:TeleportToRole(role)
    local profiles = Match:GetPlayerData() or {}
    for _, target in ipairs(Services.Players:GetPlayers()) do
      local profile = target ~= Player and profiles[target.Name]
      local match = type(profile) == "table"
        and (role == "GunHolder" and Match:FindWeapon(target, "Gun") ~= nil or profile.Role == role or role == "Sheriff" and profile.Role == "Hero")
      if match and aliveTarget(target) then
        return self:TeleportToPlayer(target)
      end
    end
    notify(role == "GunHolder" and "Não encontrei alguém vivo com a arma." or "Não encontrei esse papel vivo.")
    return false
  end
  local function stopMovement(owner)
    if owner and MapTools.MovementOwner ~= owner then
      return
    end
    moveGeneration += 1
    if moveThread then
      pcall(task.cancel, moveThread)
      moveThread = nil
    end
    local _, humanoid, root = localParts()
    if humanoid then
      pcall(function()
        humanoid:MoveTo(root.Position)
      end)
    end
    MapTools.IsWalking, MapTools.MovementOwner = false, nil
  end
  -- Walks to wherever getDestination() points, repathing when it moves or
  -- a waypoint stalls. onFail runs when no path is found (vote backoff).
  local function walkTo(getDestination, label, owner, onFail)
    local character, humanoid, root = localParts()
    local inRound = Match:GetRoundContext() == true
    if not character or inRound and Player:GetAttribute("Alive") == false or not getDestination() then
      notify("Você precisa estar vivo para caminhar.")
      return false
    end
    stopMovement()
    moveGeneration += 1
    local generation = moveGeneration
    MapTools.IsWalking, MapTools.MovementOwner = true, owner
    if owner == "manual" then
      manualMoveUntil = os.clock() + 25
    end
    local function current()
      return moveGeneration == generation and Player.Character == character and humanoid.Health > 0 and (Match:GetRoundContext() == true) == inRound
    end
    moveThread = Runtime:TrackTask(task.spawn(function()
      local arrived = false
      while current() do
        local destination = getDestination()
        if not destination or (root.Position - destination).Magnitude <= 4 then
          arrived = destination ~= nil
          break
        end
        local path = Services.PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 4 })
        if not pcall(function()
          path:ComputeAsync(root.Position, destination)
        end) or path.Status ~= Enum.PathStatus.Success then
          if onFail then
            onFail()
          else
            notify("Não encontrei um caminho até " .. label .. ".")
          end
          break
        end
        for _, waypoint in ipairs(path:GetWaypoints()) do
          local moved = current() and getDestination()
          if not moved or (moved - destination).Magnitude > 10 then
            break -- target moved (or walk cancelled): repath from here
          end
          if waypoint.Action == Enum.PathWaypointAction.Jump then
            pcall(function()
              humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
            end)
          end
          humanoid:MoveTo(waypoint.Position)
          local deadline = os.clock() + math.max((root.Position - waypoint.Position).Magnitude / math.max(humanoid.WalkSpeed, 1) + 2, 3)
          while current() and (root.Position - waypoint.Position).Magnitude > 3 and os.clock() < deadline do
            Services.RunService.Heartbeat:Wait()
          end
          if current() and (root.Position - waypoint.Position).Magnitude > 3 then
            break -- stuck on this waypoint: repath
          end
        end
      end
      if moveGeneration == generation then
        moveThread, MapTools.IsWalking, MapTools.MovementOwner = nil, false, nil
        if arrived then
          notify("Você chegou até " .. label .. ".")
        end
      end
    end))
    return true
  end
  function MapTools:WalkToPlayer(target)
    if not aliveTarget(target) then
      notify("Escolha outro jogador vivo.")
      return false
    end
    return walkTo(function()
      local _, root = aliveTarget(target)
      return root and root.Position
    end, target.DisplayName, "manual")
  end
  local function normalize(value)
    return string.lower(tostring(value)):gsub("[%s_%-]", "")
  end
  function MapTools:GetVoteBoard()
    local lobby = Services.Workspace:FindFirstChild("RegularLobby")
    local pads = lobby and lobby:FindFirstChild("VotePads")
    local board = {}
    for index = 1, pads and 3 or 0 do
      local pad, detector = lobby:FindFirstChild("VotePad" .. index), pads:FindFirstChild("Detector" .. index)
      local label = pad and detector and detector:IsA("BasePart") and pad:FindFirstChild("MapName", true)
      if label and label:IsA("TextLabel") and label.Text ~= "" and label.Text ~= "MAP NAME" then
        board[#board + 1] = { Name = label.Text, Detector = detector }
      end
    end
    return board
  end
  local function voteLoop()
    if voteThread then
      return
    end
    voteThread = Runtime:TrackTask(task.spawn(function()
      while #MapTools.FavoriteMaps > 0 and not Runtime.ShuttingDown do
        local _, _, root = localParts()
        if root and not Match:GetRoundContext() and not MapTools.IsWalking and os.clock() >= manualMoveUntil and os.clock() >= voteRetryAt then
          for _, entry in ipairs(MapTools:GetVoteBoard()) do
            local wanted = false
            for _, favourite in ipairs(MapTools.FavoriteMaps) do
              wanted = wanted or normalize(entry.Name) == normalize(favourite)
            end
            if wanted and (root.Position - entry.Detector.Position).Magnitude > 4.5 then
              walkTo(
                function()
                  return entry.Detector.Parent and entry.Detector.Position
                end,
                "a votação de " .. entry.Name,
                "vote",
                function()
                  voteRetryAt, voteBackoff = os.clock() + voteBackoff, math.min(voteBackoff * 2, 30)
                end
              )
              break
            elseif wanted then
              voteBackoff = 2
            end
          end
        end
        task.wait(2)
      end
      voteThread = nil
    end))
  end
  function MapTools:SetFavoriteMaps(favorites)
    self.FavoriteMaps = {}
    for _, name in ipairs(type(favorites) == "table" and favorites or { favorites }) do
      if type(name) == "string" and name ~= "" and name ~= "None" and name ~= "Nenhum" then
        self.FavoriteMaps[#self.FavoriteMaps + 1] = name
      end
    end
    if #self.FavoriteMaps > 0 then
      voteLoop()
    else
      if voteThread then
        pcall(task.cancel, voteThread)
        voteThread = nil
      end
      stopMovement("vote")
    end
  end
  Runtime:OnShutdown(function()
    stopMovement()
    if voteThread then
      pcall(task.cancel, voteThread)
      voteThread = nil
    end
  end)
  return MapTools
end
return { create = create }
