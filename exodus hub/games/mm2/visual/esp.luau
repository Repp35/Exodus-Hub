-- [[ esp ]]
--!optimize 2

-- state
local function create(API)
  local Services, Player, Runtime = API.Roblox, API.Player, API.Runtime
  local Coin, Match, Drops = API.Services.Coin, API.Services.Match, API.Services.Drops
  local Workspace = Services.Workspace
  local createLabel, createBillboard = API.UI.createWorldLabel, API.UI.createWorldBillboard
  local createHighlight, destroyMarker = API.UI.createWorldHighlight, API.UI.destroyWorldMarker
  local ESP = {
    Enabled = false,
    ShowIdentity = true,
    ShowUsername = true,
    ShowSelf = true,
    ShowDistance = true,
    FillTransparency = 0.82,
    OutlineTransparency = 0,
    Generation = 0,
    RefreshQueued = false,
    RestartQueued = false,
    BootRestarted = false,
    LastRestartAt = -math.huge,
    LastErrorAt = 0,
    PlayerMarkers = {},
    CoinMarkers = {},
    GunMarkers = {},
    Filters = { Murderer = true, Sheriff = true, Innocent = true, Player = true, Self = true, CandyCoin = false, Gun = true },
    Colors = {
      Murderer = Color3.fromRGB(255, 65, 65),
      Sheriff = Color3.fromRGB(70, 155, 255),
      Innocent = Color3.fromRGB(70, 220, 120),
      Player = Color3.fromRGB(235, 235, 235),
      Self = Color3.fromRGB(235, 235, 235),
      CandyCoin = Color3.fromRGB(255, 185, 70),
      Gun = Color3.fromRGB(70, 225, 255),
    },
  }
  local ROLE_CATEGORY = { Murderer = "Murderer", Sheriff = "Sheriff", Hero = "Sheriff", Innocent = "Innocent", Survivor = "Innocent", Zombie = "Murderer" }
  local ROLE_LABEL = { Murderer = "Assassino", Sheriff = "Xerife", Hero = "Herói", Innocent = "Inocente", Survivor = "Sobrevivente", Zombie = "Zumbi" }

  -- markers
  local function labelColor(color)
    return color:Lerp(Color3.new(1, 1, 1), 0.38)
  end
  local function textSize(distance)
    local progress = math.clamp(((distance or 240) - 24) / 216, 0, 1)
    return math.floor(12 + 5 * progress + 0.5)
  end
  local function cameraPosition()
    local camera = Workspace.CurrentCamera
    return camera and camera.CFrame.Position or nil
  end
  local function distanceTo(part)
    local origin = cameraPosition()
    return origin and part and (origin - part.Position).Magnitude or nil
  end
  local function applyColor(marker, color)
    if marker.AppliedColor == color then
      return
    end
    marker.AppliedColor = color
    marker.Highlight.FillColor = color
    marker.Highlight.FillTransparency = ESP.FillTransparency
    marker.Highlight.OutlineColor = color
    marker.Highlight.OutlineTransparency = ESP.OutlineTransparency
    local text = labelColor(color)
    if marker.Top then
      marker.Top.TextColor3 = text
    end
    marker.Main.TextColor3 = text
  end
  local function makeMarker(name, adornee, parent, color, withTop, highlightAdornee)
    local gui = createBillboard(name .. "Name", adornee, parent)
    gui.Size = UDim2.fromOffset(260, withTop and 36 or 24)
    gui.StudsOffset = Vector3.new(0, adornee.Size.Y * 0.5 + 0.55, 0)
    local marker = { Highlight = createHighlight(ESP, name .. "ESP", highlightAdornee or adornee, color), Gui = gui, Adornee = adornee }
    if withTop then
      marker.Top = createLabel("Username", gui)
      marker.Top.Position = UDim2.fromOffset(0, 0)
      marker.Top.Size = UDim2.new(1, 0, 0, 14)
      marker.Top.TextXAlignment = Enum.TextXAlignment.Center
    end
    marker.Main = createLabel("Identity", gui)
    marker.Main.Position = UDim2.fromOffset(0, withTop and 14 or 0)
    marker.Main.Size = UDim2.new(1, 0, 0, withTop and 20 or 24)
    marker.Main.TextXAlignment = Enum.TextXAlignment.Center
    applyColor(marker, color)
    return marker
  end
  local function markerAlive(marker)
    return marker.Gui.Parent ~= nil and marker.Highlight.Parent ~= nil
  end

  -- cleanup
  local function sweep(map, keep)
    for key, marker in pairs(map) do
      if not keep[key] then
        destroyMarker(marker)
        map[key] = nil
      end
    end
  end
  local function clearAll()
    sweep(ESP.PlayerMarkers, {})
    sweep(ESP.CoinMarkers, {})
    sweep(ESP.GunMarkers, {})
  end
  local function reportError(context, message)
    local now = os.clock()
    if now - ESP.LastErrorAt >= 5 then
      ESP.LastErrorAt = now
      warn("[Exodus MM2] ESP recuperando após erro em " .. context .. ": " .. tostring(message))
    end
  end

  -- labels
  local function composeMain(marker)
    local parts = {}
    if ESP.ShowIdentity and marker.Identity then
      parts[#parts + 1] = marker.Identity
    end
    if ESP.ShowDistance and marker.Meters then
      parts[#parts + 1] = marker.Meters .. "m"
    end
    local text = table.concat(parts, " · ")
    if marker.Main.Text ~= text then
      marker.Main.Text = text
    end
    local mainVisible = text ~= ""
    if marker.Main.Visible ~= mainVisible then
      marker.Main.Visible = mainVisible
    end
    local topVisible = ESP.ShowUsername == true
    if marker.Top and marker.Top.Visible ~= topVisible then
      marker.Top.Visible = topVisible
    end
    local guiEnabled = mainVisible or (marker.Top ~= nil and topVisible)
    if marker.Gui.Enabled ~= guiEnabled then
      marker.Gui.Enabled = guiEnabled
    end
  end

  -- players
  local function refreshPlayer(target, inMatch, roleData)
    local isSelf = target == Player
    if isSelf and not ESP.ShowSelf then
      return false
    end
    local character = target.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not character:IsDescendantOf(Workspace) or not humanoid or humanoid.Health <= 0 or not root then
      return false
    end
    local profile = inMatch and roleData and roleData[target.Name] or nil
    local role = type(profile) == "table" and profile.Role or nil
    local category = isSelf and "Self" or ROLE_CATEGORY[role] or "Player"
    if not ESP.Filters[category] then
      return false
    end
    local roleLabel = ROLE_LABEL[role]
    local identity = isSelf and (roleLabel and "Você · " .. roleLabel or "Você") or roleLabel or "Sem papel"
    local head = character:FindFirstChild("Head")
    local adornee = head and head:IsA("BasePart") and head or root
    local marker = ESP.PlayerMarkers[target]
    if not marker or marker.Character ~= character or marker.Adornee ~= adornee or not markerAlive(marker) then
      if marker then
        destroyMarker(marker)
      end
      local parent = isSelf and Player:FindFirstChildOfClass("PlayerGui") or root
      marker = makeMarker("ExodusPlayer", adornee, parent or root, ESP.Colors[category], true, character)
      if isSelf then
        marker.Highlight.Parent = Workspace
        marker.Gui.StudsOffsetWorldSpace = Vector3.new(0, 2, 0)
      end
      marker.Character, marker.Root = character, root
      ESP.PlayerMarkers[target] = marker
    end
    marker.Category, marker.Identity = category, identity
    if marker.Top.Text ~= target.Name then
      marker.Top.Text = target.Name
    end
    local distance = distanceTo(root)
    marker.Meters = distance and math.floor(distance * 0.28) or nil
    local size = textSize(distance)
    if marker.Main.TextSize ~= size then
      marker.Main.TextSize = size
    end
    local topSize = math.max(10, size - 3)
    if marker.Top.TextSize ~= topSize then
      marker.Top.TextSize = topSize
    end
    applyColor(marker, ESP.Colors[category])
    composeMain(marker)
    return true
  end
  local function refreshPlayers(inMatch, roleData)
    local keep = {}
    for _, target in ipairs(Services.Players:GetPlayers()) do
      local ok, visible = pcall(refreshPlayer, target, inMatch, roleData)
      if ok then
        keep[target] = visible
      else
        keep[target] = ESP.PlayerMarkers[target] ~= nil
      end
      if not ok then
        reportError("jogador " .. target.Name, visible)
      end
    end
    sweep(ESP.PlayerMarkers, keep)
  end

  -- objects
  local function refreshObjects(map, entries, color, labelOf)
    local keep = {}
    for _, entry in ipairs(entries) do
      local part, text = entry.part, labelOf(entry)
      if not part or not text then
        continue
      end
      local marker = map[entry.key]
      if not marker or marker.Adornee ~= part or not markerAlive(marker) then
        if marker then
          destroyMarker(marker)
        end
        marker = makeMarker(entry.name, part, part, color, false)
        map[entry.key] = marker
      end
      keep[entry.key] = true
      marker.Identity = text
      marker.Meters = nil
      local size = textSize(distanceTo(part))
      if marker.Main.TextSize ~= size then
        marker.Main.TextSize = size
      end
      applyColor(marker, color)
      composeMain(marker)
    end
    sweep(map, keep)
  end

  -- refresh
  local function refresh()
    local inMatch, _, container = Match:GetRoundContext()
    refreshPlayers(inMatch, inMatch and Match:GetPlayerData() or nil)
    if ESP.Filters.CandyCoin and container then
      local entries = {}
      for _, part in ipairs(Coin:GetCollectableParts(container)) do
        entries[#entries + 1] = { key = part, part = part, name = "ExodusCandyCoin", kind = Coin:GetKind(part) }
      end
      refreshObjects(ESP.CoinMarkers, entries, ESP.Colors.CandyCoin, function(entry)
        return entry.kind and (entry.kind == "candy" and "Candy" or "Coin") or nil
      end)
    else
      sweep(ESP.CoinMarkers, {})
    end
    if ESP.Filters.Gun then
      local entries = {}
      for _, gun in ipairs(Drops:GetAll()) do
        entries[#entries + 1] = { key = gun, part = Drops:GetPart(gun), name = "ExodusGun" }
      end
      refreshObjects(ESP.GunMarkers, entries, ESP.Colors.Gun, function()
        return "Arma"
      end)
    else
      sweep(ESP.GunMarkers, {})
    end
  end
  local function requestRefresh()
    if ESP.RefreshQueued or not ESP.Enabled or Runtime.ShuttingDown then
      return
    end
    ESP.RefreshQueued = true
    local generation = ESP.Generation
    task.defer(function()
      ESP.RefreshQueued = false
      if ESP.Enabled and generation == ESP.Generation and not Runtime.ShuttingDown then
        local ok, message = xpcall(refresh, API.Util.FormatError)
        if not ok then
          reportError("atualização", message)
        end
      end
    end)
  end

  -- distances
  local lastDistanceAt = 0
  local function updateDistances()
    local now = os.clock()
    if now - lastDistanceAt < 0.1 then
      return
    end
    lastDistanceAt = now
    for _, marker in pairs(ESP.PlayerMarkers) do
      if marker.Root and marker.Root.Parent and markerAlive(marker) then
        local distance = distanceTo(marker.Root)
        local meters = distance and math.floor(distance * 0.28) or nil
        if meters ~= marker.Meters then
          marker.Meters = meters
          local size = textSize(distance)
          if marker.Main.TextSize ~= size then
            marker.Main.TextSize = size
          end
        end
        composeMain(marker)
      end
    end
  end

  -- revive
  local function reviveHighlights()
    for _, map in ipairs({ ESP.PlayerMarkers, ESP.CoinMarkers, ESP.GunMarkers }) do
      for _, marker in pairs(map) do
        local highlight = marker.Highlight
        if highlight.Parent and not highlight.Enabled then
          highlight.Enabled = true
        end
      end
    end
  end

  -- toggles
  function ESP:SetFilter(filter, enabled)
    if self.Filters[filter] == nil then
      return false
    end
    self.Filters[filter] = enabled == true
    if filter == "Self" then
      self.ShowSelf = self.Filters.Self
    end
    if enabled then
      requestRefresh()
    elseif filter == "CandyCoin" then
      sweep(self.CoinMarkers, {})
    elseif filter == "Gun" then
      sweep(self.GunMarkers, {})
    else
      for target, marker in pairs(self.PlayerMarkers) do
        if marker.Category == filter then
          destroyMarker(marker)
          self.PlayerMarkers[target] = nil
        end
      end
    end
    return true
  end
  function ESP:SetShowSelf(enabled)
    self.ShowSelf = enabled == true
    self.Filters.Self = self.ShowSelf
    if self.ShowSelf then
      requestRefresh()
    elseif self.PlayerMarkers[Player] then
      destroyMarker(self.PlayerMarkers[Player])
      self.PlayerMarkers[Player] = nil
    end
    return true
  end

  -- lifecycle
  local function scheduleRestart(delay)
    if ESP.RestartQueued or not ESP.Enabled or Runtime.ShuttingDown then
      return
    end
    ESP.RestartQueued = true
    local generation = ESP.Generation
    Runtime:TrackTask(task.delay(delay, function()
      ESP.RestartQueued = false
      if ESP.Enabled and generation == ESP.Generation and not Runtime.ShuttingDown then
        ESP.LastRestartAt = os.clock()
        ESP:Stop()
        ESP:Start()
      end
    end))
  end
  function ESP:Start()
    if Runtime.ShuttingDown then
      return
    end
    if self.Enabled then
      requestRefresh()
      reviveHighlights()
      return
    end
    self.Enabled = true
    self.Generation += 1
    if not self.BootRestarted then
      self.BootRestarted = true
      scheduleRestart(1)
    end
    local generation = self.Generation
    clearAll()
    local ok, message = xpcall(refresh, API.Util.FormatError)
    if not ok then
      reportError("atualização inicial", message)
    end
    self.RenderConnection = Runtime:Track(Services.RunService.PreRender:Connect(function()
      if self.Enabled and generation == self.Generation then
        updateDistances()
      end
    end))
    self.Thread = Runtime:TrackTask(task.spawn(function()
      local nextReviveAt = os.clock() + 0.5
      while self.Enabled and generation == self.Generation and not Runtime.ShuttingDown do
        task.wait(0.25)
        if self.Enabled and generation == self.Generation and not Runtime.ShuttingDown then
          local refreshed, refreshMessage = xpcall(refresh, API.Util.FormatError)
          if not refreshed then
            reportError("atualização", refreshMessage)
          end
          if os.clock() >= nextReviveAt then
            nextReviveAt = os.clock() + 0.5
            local revived, reviveMessage = xpcall(reviveHighlights, API.Util.FormatError)
            if not revived then
              reportError("highlight", reviveMessage)
            end
          end
          local character = Player.Character
          local humanoid = character and character:FindFirstChildOfClass("Humanoid")
          if
            self.ShowSelf
            and character
            and humanoid
            and humanoid.Health > 0
            and character:IsDescendantOf(Workspace)
            and not self.PlayerMarkers[Player]
            and os.clock() - self.LastRestartAt >= 5
          then
            scheduleRestart(0.5)
          end
        end
      end
    end))
  end
  function ESP:Stop()
    self.Enabled = false
    self.Generation += 1
    if self.RenderConnection then
      pcall(function()
        self.RenderConnection:Disconnect()
      end)
      self.RenderConnection = nil
    end
    if self.Thread then
      pcall(task.cancel, self.Thread)
      self.Thread = nil
    end
    clearAll()
  end
  local function onCharacter(target)
    requestRefresh()
    if target == Player then
      scheduleRestart(0.6)
    end
  end
  Runtime:Track(Services.Players.PlayerAdded:Connect(function(target)
    Runtime:Track(target.CharacterAdded:Connect(function()
      onCharacter(target)
    end))
    requestRefresh()
  end))
  for _, target in ipairs(Services.Players:GetPlayers()) do
    Runtime:Track(target.CharacterAdded:Connect(function()
      onCharacter(target)
    end))
  end
  Runtime:Track(Services.Players.PlayerRemoving:Connect(requestRefresh))
  Runtime:OnShutdown(function()
    ESP:Stop()
  end)
  return ESP
end

-- module
return { create = create }
