--!optimize 2
-- @modules mm2match
-- [[ shared MM2 round state ]]
local function create(API)
  local services, player, runtime = API.Roblox, API.Player, API.Runtime
  local Match = { Data = nil, DataAt = 0, NextPoll = 0, Polling = false, Generation = 0, RoundEnded = false }
  local request, requestTimer
  local function gameplay()
    local remotes = services.ReplicatedStorage:FindFirstChild("Remotes")
    return remotes and remotes:FindFirstChild("Gameplay")
  end
  local function findRoundMap()
    for _, map in ipairs(services.Workspace:GetChildren()) do
      if map:IsA("Model") and (map:GetAttribute("MapID") ~= nil or map:FindFirstChild("CoinContainer")) then
        return map
      end
    end
    return nil
  end
  function Match:GetRemote(names, class)
    local folder = gameplay()
    for _, name in ipairs(names) do
      local remote = folder and folder:FindFirstChild(name)
      if remote and remote:IsA(class) then
        return remote
      end
      remote = services.ReplicatedStorage:FindFirstChild(name, true)
      if remote and remote:IsA(class) then
        return remote
      end
    end
    return nil
  end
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
    self.Generation += 1
    self.NextPoll, self.Polling = 0, false
    if not preserveData then
      self.Data, self.DataAt, self.DataMap = nil, 0, nil
    end
    if ended ~= nil then
      self.RoundEnded = ended
      self.EndedMap = ended and findRoundMap() or nil
    end
    if request then
      pcall(task.cancel, request)
      request = nil
    end
    if requestTimer then
      pcall(task.cancel, requestTimer)
      requestTimer = nil
    end
  end
  function Match:GetRoundContext()
    local map = findRoundMap()
    if self.RoundEnded then
      if not map or map == self.EndedMap then
        return false
      end
      self:Invalidate(false)
    end
    if map then
      local container = map:FindFirstChild("CoinContainer")
      if container and not (container:IsA("Folder") or container:IsA("Model")) then
        container = nil
      end
      return true, map, container
    end
    return false
  end
  function Match:Poll()
    local now = os.clock()
    if self.Polling or now < self.NextPoll or runtime.ShuttingDown or self.RoundEnded then
      return
    end
    self.NextPoll = now + (self.Data and 2 or 0.75)
    local remote = self:GetRemote({ "GetCurrentPlayerData", "GetPlayerData" }, "RemoteFunction")
    if not remote then
      return
    end
    self.Polling = true
    local generation = self.Generation
    local _, requestedMap = self:GetRoundContext()
    request = runtime:TrackTask(task.spawn(function()
      local ok, data = pcall(function() return remote:InvokeServer() end)
      if self.Generation ~= generation or runtime.ShuttingDown then
        return
      end
      local _, currentMap = self:GetRoundContext()
      if currentMap ~= requestedMap then
        self.NextPoll = 0
      elseif ok and type(data) == "table" then
        self.Data, self.DataAt = normalize(data), os.clock()
        self.DataMap = currentMap
      end
      self.Polling = false
      if requestTimer then
        pcall(task.cancel, requestTimer)
        requestTimer = nil
      end
    end))
    if self.Polling then
      requestTimer = runtime:TrackTask(task.delay(4, function()
        requestTimer = nil
        if self.Generation == generation and self.Polling then
          self:Invalidate(nil, true)
        end
      end))
    end
  end
  function Match:GetPlayerData()
    local _, map = self:GetRoundContext()
    if self.DataMap and self.DataMap ~= map then
      self:Invalidate()
    end
    self:Poll()
    if self.Data and map then
      self.DataMap = map
    end
    return self.Data
  end
  function Match:IsAlive(target, profile)
    if not target or target:GetAttribute("Alive") == false or type(profile) ~= "table" or profile.Dead == true or profile.Killed == true then
      return false
    end
    local character = target.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    return character ~= nil and character:IsDescendantOf(services.Workspace) and humanoid ~= nil and humanoid.Health > 0
  end
  function Match:GetLocalRole()
    local data = self:GetPlayerData()
    local mine = data and data[player.Name]
    return type(mine) == "table" and mine.Role or nil
  end
  function Match:FindWeapon(target, kind)
    local tag = "Weapon_" .. kind
    local function find(container)
      if not container then
        return nil
      end
      local named = container:FindFirstChild(kind)
      if named and named:IsA("Tool") then
        return named
      end
      for _, item in ipairs(container:GetChildren()) do
        if item:IsA("Tool") and item:HasTag(tag) then
          return item
        end
      end
      return nil
    end
    local equipped = find(target and target.Character)
    if equipped then
      return equipped
    end
    return find(target and target:FindFirstChildOfClass("Backpack"))
  end
  function Match:GetContext()
    local active, _, container = self:GetRoundContext()
    local data = self:GetPlayerData()
    if not active or not self:IsAlive(player, data and data[player.Name]) then
      return false
    end
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
      return false
    end
    return true, character, character:FindFirstChildOfClass("Humanoid"), root, container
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
      bind("RoundEndFade", function() Match:Invalidate(true) end)
      bind("RoundStart", function()
        local _, map = Match:GetRoundContext()
        -- Roles can arrive before RoundStart. Keep the snapshot for this map.
        local preserve = not Match.RoundEnded and map ~= nil and Match.DataMap == map
        Match:Invalidate(false, preserve)
      end)
      bind("PlayerDataChanged", function(patch)
        if Match.RoundEnded then
          return
        end
        local data = normalize(patch)
        if not data then
          return
        end
        -- CurrentRoundClient publishes a complete snapshot, not a delta.
        if not Match:GetRemote({ "GetCurrentPlayerData" }, "RemoteFunction") then
          local merged = table.clone(Match.Data or {})
          for name, profile in pairs(data) do
            merged[name] = profile
          end
          data = merged
        end
        -- A pushed snapshot supersedes any older, still-yielding poll.
        Match:Invalidate()
        Match.Data, Match.DataAt = data, os.clock()
        Match.NextPoll = Match.DataAt + 2
        local _, map = Match:GetRoundContext()
        Match.DataMap = map
      end)
      task.wait(0.5)
    end
  end))
  runtime:OnShutdown(function() Match:Invalidate(true) end)
  return Match
end
local Module = { create = create }
function Module.setup() return true end
Module.__contract = { provides = { "setup", "create" }, requires = {} }
return Module
