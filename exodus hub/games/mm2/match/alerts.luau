-- [[ alerts ]]
--!optimize 2

-- roles
local function create(API)
  local Player, Services, Runtime = API.Player, API.Roblox, API.Runtime
  local Match, Drops = API.Services.Match, API.Services.Drops
  local Alerts = { RoleAndMurdererEnabled = true, GunDroppedEnabled = true, Running = false, Generation = 0, SeenGuns = setmetatable({}, { __mode = "k" }) }
  local roleColors = {
    Murderer = Color3.fromRGB(255, 65, 65),
    Zombie = Color3.fromRGB(255, 65, 65),
    Sheriff = Color3.fromRGB(70, 155, 255),
    Hero = Color3.fromRGB(70, 155, 255),
    Innocent = Color3.fromRGB(70, 220, 120),
    Survivor = Color3.fromRGB(70, 220, 120),
  }
  local function refreshRoles()
    if not Alerts.RoleAndMurdererEnabled then
      return
    end
    local inRound, map = Match:GetRoundContext()
    if not inRound or not map then
      Alerts.ActiveMap, Alerts.LastSignature = nil, nil
      return
    end
    if Alerts.ActiveMap ~= map then
      Alerts.ActiveMap, Alerts.LastSignature = map, nil
    end
    local data = Match:GetPlayerData()
    local mine = data and data[Player.Name]
    if type(mine) ~= "table" or type(mine.Role) ~= "string" or mine.Role == "" or not Match:IsAlive(Player, mine) then
      return
    end
    local murdererName = mine.Role == "Murderer" and (Player.DisplayName or Player.Name) or nil
    if not murdererName then
      for name, profile in pairs(data) do
        local target = name ~= Player.Name and type(profile) == "table" and profile.Role == "Murderer" and Services.Players:FindFirstChild(name)
        if target and Match:IsAlive(target, profile) then
          murdererName = target.DisplayName or target.Name
          break
        end
      end
    end
    if not murdererName then
      return
    end
    local signature = mine.Role .. "|" .. murdererName
    if signature == Alerts.LastSignature then
      return
    end
    Alerts.LastSignature = signature
    API.Notify("Papéis da rodada", {
      { text = "Seu cargo: " },
      { text = mine.Role, color = roleColors[mine.Role] or Color3.fromRGB(235, 235, 235) },
      { text = " · Assassino: " },
      { text = murdererName, color = Color3.fromRGB(255, 65, 65) },
    }, { duration = 5, color = Color3.fromRGB(255, 65, 65), id = "mm2.roles" })
  end

  -- gun
  local function onGunDropped(gun)
    if not Alerts.GunDroppedEnabled or Alerts.SeenGuns[gun] then
      return
    end
    Alerts.SeenGuns[gun] = true
    task.delay(0.15, function()
      if not Alerts.Running or not Alerts.GunDroppedEnabled or not gun.Parent or not gun:IsDescendantOf(Services.Workspace) then
        return
      end
      local inRound, map = Match:GetRoundContext()
      if inRound and map then
        API.Notify("Arma caiu", "Uma arma foi derrubada no mapa.")
      end
    end)
  end

  -- lifecycle
  function Alerts:Start()
    if self.Running or Runtime.ShuttingDown then
      return
    end
    self.Running = true
    self.Generation += 1
    local generation = self.Generation
    table.clear(self.SeenGuns)
    for _, gun in ipairs(Drops:GetAll()) do
      self.SeenGuns[gun] = true
    end
    self.GunConnection = Runtime:Track(Drops:ObserveAdded(onGunDropped))
    self.Thread = Runtime:TrackTask(task.spawn(function()
      while self.Running and generation == self.Generation and not Runtime.ShuttingDown do
        local ok, message = pcall(refreshRoles)
        if not ok then
          warn("[Exodus MM2] Avisos recuperando após erro: " .. tostring(message))
        end
        task.wait(1)
      end
    end))
  end
  function Alerts:Stop()
    self.Running = false
    self.Generation += 1
    if self.Thread then
      pcall(task.cancel, self.Thread)
      self.Thread = nil
    end
    if self.GunConnection then
      pcall(function()
        self.GunConnection:Disconnect()
      end)
      self.GunConnection = nil
    end
    self.ActiveMap, self.LastSignature = nil, nil
  end

  -- toggles
  local function sync()
    if Alerts.RoleAndMurdererEnabled or Alerts.GunDroppedEnabled then
      Alerts:Start()
    else
      Alerts:Stop()
    end
  end
  function Alerts:SetRoleAndMurdererEnabled(enabled)
    self.RoleAndMurdererEnabled = enabled == true
    sync()
  end
  function Alerts:SetGunDroppedEnabled(enabled)
    self.GunDroppedEnabled = enabled == true
    sync()
  end
  Runtime:OnShutdown(function()
    Alerts:Stop()
  end)
  return Alerts
end

-- module
return { create = create }
