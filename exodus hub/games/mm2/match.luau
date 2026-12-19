--!optimize 2
-- [[ shared MM2 round state ]]
local function create(API)
  local services, player, runtime = API.Roblox, API.Player, API.Runtime
  local Match = { Data = nil, DataAt = 0, DataMap = nil, RoundEnded = false }
  -- Positive map validation and its coin container are cached per map
  -- instance; ChildAdded/ChildRemoved below invalidate on swap/exit.
  -- Negative validation is never cached: a map whose spawns/coins have
  -- not replicated yet must be rechecked until it qualifies.
  local cachedMap, cachedContainer, endedMap = nil, nil, nil
  local polling, attempt, nextAttempt = false, nil, 0
  local remoteCache = {}

  local function gameplay()
    local remotes = services.ReplicatedStorage:FindFirstChild("Remotes")
    return remotes and remotes:FindFirstChild("Gameplay")
  end

  function Match:GetRemote(names, class)
    local folder = gameplay()
    for _, name in ipairs(names) do
      local cached = remoteCache[name]
      if cached and cached.Parent and cached:IsA(class) then
        return cached
      end
      local remote = folder and folder:FindFirstChild(name)
      if not (remote and remote:IsA(class)) then
        remote = services.ReplicatedStorage:FindFirstChild(name, true)
      end
      if remote and remote:IsA(class) then
        remoteCache[name] = remote
        return remote
      end
    end
    return nil
  end

  -- The 2026 dump has no MapID/CoinContainer evidence: the round map is a
  -- Workspace model (e.g. Mansion2) beside RegularLobby. Accept the old
  -- markers, or any other model holding spawns or tagged coins.
  local function isRoundMap(map)
    if map == nil or not map:IsA("Model") or map.Name == "RegularLobby" or map.Name == "EffectLoader" or map.Name == "ServerStatus" then
      return false
    end
    if map:GetAttribute("MapID") ~= nil or map:FindFirstChild("CoinContainer") ~= nil or map:FindFirstChild("Spawns") ~= nil then
      return true
    end
    for _, coin in ipairs(services.CollectionService:GetTagged("CoinVisual")) do
      if coin:IsDescendantOf(map) then
        return true
      end
    end
    return false
  end

  local function roundMap()
    if cachedMap and cachedMap.Parent == services.Workspace then
      return cachedMap
    end
    cachedMap, cachedContainer = nil, nil
    for _, child in ipairs(services.Workspace:GetChildren()) do
      if isRoundMap(child) then
        cachedMap = child
        break
      end
    end
    return cachedMap
  end

  runtime:Track(services.Workspace.ChildAdded:Connect(function(child)
    if child ~= cachedMap and isRoundMap(child) then
      cachedMap, cachedContainer = child, nil
    end
  end))
  runtime:Track(services.Workspace.ChildRemoved:Connect(function(child)
    if child == cachedMap then
      cachedMap, cachedContainer = nil, nil
    end
  end))

  local function normalize(data)
    if type(data) ~= "table" then
      return nil
    end
    data = type(data.PlayerData) == "table" and data.PlayerData or data
    local profiles = {}
    for key, profile in pairs(data) do
      if type(profile) == "table" then
        local target = services.Players:FindFirstChild(tostring(key))
        local id = tonumber(key)
        if not target and id then
          target = services.Players:GetPlayerByUserId(id)
        end
        local name = target and target.Name or type(key) == "string" and key
        if name then
          profiles[name] = profile
        end
      end
    end
    return profiles
  end

  function Match:Invalidate(ended, preserveData)
    attempt, polling, nextAttempt = nil, false, 0
    if not preserveData then
      self.Data, self.DataAt, self.DataMap = nil, 0, nil
    end
    if ended ~= nil then
      self.RoundEnded = ended
      endedMap = ended and roundMap() or nil
    end
  end

  function Match:GetRoundContext()
    local map = roundMap()
    if self.RoundEnded then
      if not map or map == endedMap then
        return false
      end
      self:Invalidate(false)
    end
    if not map then
      return false
    end
    if cachedContainer and cachedContainer.Parent == map then
      return true, map, cachedContainer
    end
    local container = map:FindFirstChild("CoinContainer")
    if container and not (container:IsA("Folder") or container:IsA("Model")) then
      container = nil
    end
    -- Only a found container is cached, so a CoinContainer replicating
    -- late is still picked up; the Parent check above drops it if the
    -- map loses it. No CoinContainer (2026 dump): coins are
    -- CoinVisual-tagged parts in the map, so the map is the container.
    cachedContainer = container
    return true, map, container or map
  end

  function Match:Poll()
    local now = os.clock()
    if polling or runtime.ShuttingDown or self.RoundEnded or now < nextAttempt then
      return
    end
    if self.Data and now - self.DataAt < 5 then
      return
    end
    local remote = self:GetRemote({ "GetCurrentPlayerData", "GetPlayerData" }, "RemoteFunction")
    if not remote then
      nextAttempt = now + 1
      return
    end
    polling = true
    nextAttempt = now + 1
    local token = {}
    attempt = token
    local _, requestedMap = self:GetRoundContext()
    runtime:TrackTask(task.spawn(function()
      local ok, data = pcall(function()
        return remote:InvokeServer()
      end)
      if attempt ~= token then
        return
      end
      attempt, polling = nil, false
      if runtime.ShuttingDown or not ok or type(data) ~= "table" then
        return
      end
      local _, currentMap = self:GetRoundContext()
      if currentMap == requestedMap then
        self.Data, self.DataAt, self.DataMap = normalize(data), os.clock(), currentMap
      end
    end))
    runtime:TrackTask(task.delay(4, function()
      if attempt == token then
        attempt, polling = nil, false
      end
    end))
  end

  function Match:GetPlayerData()
    -- Already holding data for the still-cached map: no context to
    -- re-resolve. RoundEnded goes through GetRoundContext so the
    -- ended-map transition keeps its exact semantics.
    local map
    if not self.RoundEnded and self.DataMap and self.DataMap == cachedMap and cachedMap.Parent == services.Workspace then
      map = self.DataMap
    else
      map = select(2, self:GetRoundContext())
      if self.DataMap and self.DataMap ~= map then
        self:Invalidate()
      end
    end
    self:Poll()
    if self.Data and map then
      self.DataMap = map
    end
    return self.Data
  end

  function Match:AliveCharacter(target, profile)
    if not target or target:GetAttribute("Alive") == false then
      return nil
    end
    if profile ~= nil and (type(profile) ~= "table" or profile.Dead == true or profile.Killed == true) then
      return nil
    end
    local character = target.Character
    if not character or not character:IsDescendantOf(services.Workspace) then
      return nil
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or humanoid.Health <= 0 or not root then
      return nil
    end
    return character, humanoid, root
  end

  function Match:IsAlive(target, profile)
    return type(profile) == "table" and self:AliveCharacter(target, profile) ~= nil
  end

  function Match:GetLocalRole()
    local data = self:GetPlayerData()
    local mine = data and data[player.Name]
    return type(mine) == "table" and mine.Role or nil
  end

  local function findWeaponIn(container, kind)
    if not container then
      return nil
    end
    local named = container:FindFirstChild(kind)
    if named and named:IsA("Tool") then
      return named
    end
    local tag = "Weapon_" .. kind
    for _, item in ipairs(container:GetChildren()) do
      if item:IsA("Tool") and item:HasTag(tag) then
        return item
      end
    end
    return nil
  end

  function Match:EquippedWeapon(target, kind)
    return findWeaponIn(target and target.Character, kind)
  end

  function Match:FindWeapon(target, kind)
    return self:EquippedWeapon(target, kind) or findWeaponIn(target and target:FindFirstChildOfClass("Backpack"), kind)
  end

  function Match:GetContext()
    local active, _, container = self:GetRoundContext()
    if not active then
      return false
    end
    local data = self:GetPlayerData()
    local profile = data and data[player.Name]
    if type(profile) ~= "table" then
      return false
    end
    local character, humanoid, root = self:AliveCharacter(player, profile)
    if not character then
      return false
    end
    return true, character, humanoid, root, container
  end

  local passthrough, passthroughAt = nil, 0
  local function passthroughList()
    local now = os.clock()
    if not passthrough or now - passthroughAt > 2 then
      passthrough = services.CollectionService:GetTagged("WeaponPassthrough")
      passthroughAt = now
    end
    return passthrough
  end

  function Match:ClearRay(origin, part, ignoreList)
    if not part or not part.Parent then
      return false
    end
    local ignore = {}
    for _, item in ipairs(passthroughList()) do
      ignore[#ignore + 1] = item
    end
    if ignoreList then
      for _, item in ipairs(ignoreList) do
        ignore[#ignore + 1] = item
      end
    end
    local model = part:FindFirstAncestorOfClass("Model")
    if model and not services.Players:GetPlayerFromCharacter(model) then
      model = nil
    end
    local direction = part.Position - origin
    for _ = 1, 8 do
      local params = RaycastParams.new()
      params.FilterType = Enum.RaycastFilterType.Exclude
      params.FilterDescendantsInstances = ignore
      local hit = services.Workspace:Raycast(origin, direction, params)
      if not hit then
        return true
      end
      local instance = hit.Instance
      if instance == part or instance:IsDescendantOf(part) or (model and instance:IsDescendantOf(model)) then
        return true
      end
      if instance.Transparency < 0.9 then
        return false
      end
      ignore[#ignore + 1] = instance
    end
    return false
  end

  local events = {}
  local function bind(name, callback)
    local event = Match:GetRemote({ name }, "RemoteEvent")
    local previous = events[name]
    if previous and previous.remote == event then
      return
    end
    if previous then
      previous.connection:Disconnect()
      events[name] = nil
    end
    if event then
      events[name] = { remote = event, connection = runtime:Track(event.OnClientEvent:Connect(callback)) }
    end
  end

  runtime:TrackTask(task.spawn(function()
    while not runtime.ShuttingDown do
      Match:Poll()
      bind("RoundEndFade", function()
        Match:Invalidate(true)
      end)
      bind("RoundStart", function()
        local _, map = Match:GetRoundContext()
        local preserve = not Match.RoundEnded and map ~= nil and Match.DataMap == map
        Match:Invalidate(false, preserve)
      end)
      bind("PlayerDataChanged", function(snapshot)
        if Match.RoundEnded then
          return
        end
        local data = normalize(snapshot)
        if not data then
          return
        end
        attempt, polling = nil, false
        Match.Data, Match.DataAt = data, os.clock()
        local _, map = Match:GetRoundContext()
        Match.DataMap = map
      end)
      task.wait(0.5)
    end
  end))
  runtime:OnShutdown(function()
    Match:Invalidate(true)
  end)
  return Match
end
return { create = create }
