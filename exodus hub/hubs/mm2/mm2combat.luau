--!optimize 2
-- @modules mm2combat
-- [[ murdercombat ]]

-- code

local function create(API)
  local Services = API.Roblox
  local Players, Workspace = Services.Players, Services.Workspace
  local RunService = Services.RunService
  local Player, Runtime, MatchService = API.Player, API.Runtime, API.Services.Match
  local CollectionService = Services.CollectionService
  local CONFIG = {
    MELEE_RANGE = 7,
    THROW_MAX_RANGE = 240,
    DEFAULT_KNIFE_SPEED = 96,
  }

  local MELEE_RANGE = CONFIG.MELEE_RANGE
  local THROW_MAX_RANGE = CONFIG.THROW_MAX_RANGE
  local DEFAULT_KNIFE_SPEED = CONFIG.DEFAULT_KNIFE_SPEED
  local Combat = {
    AutoAttack = false,
    AutoThrow = false,
    AttackTargets = "All",
    ThrowTargets = "Auto",
    RoleData = nil,
    RoleDataAt = 0,
    Motion = setmetatable({}, { __mode = "k" }),
    LastStabAt = -math.huge,
    NextThrowAt = 0,
    PendingThrow = nil,
    Destroyed = false,
  }

  local function getRoleData()
    Combat.RoleDataAt = os.clock()
    Combat.RoleData = MatchService:GetPlayerData()
    return Combat.RoleData
  end
  local function characterInfo(target, profile)
    if target == Player or type(profile) ~= "table" or profile.Dead or profile.Killed or target:GetAttribute("Alive") == false then
      return nil
    end
    local character = target.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not character:IsDescendantOf(Workspace) or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
      return nil
    end
    return character, humanoid, root
  end
  local function getContext(ignoreRole)
    local active, character, humanoid, root = MatchService:GetContext()
    if not active then
      return nil
    end
    local profiles = getRoleData()
    local mine = profiles and profiles[Player.Name]
    if not ignoreRole and (type(mine) ~= "table" or mine.Role ~= "Murderer" or mine.Dead or mine.Killed) then
      return nil
    end
    local knife = character:FindFirstChild("Knife")
    if not knife then
      local backpack = Player:FindFirstChildOfClass("Backpack")
      knife = backpack and backpack:FindFirstChild("Knife")
      if knife and knife:IsA("Tool") then
        humanoid:EquipTool(knife)
      end
      if not knife or knife.Parent ~= character then
        return nil
      end
    end
    if not knife:IsA("Tool") or knife:GetAttribute("Disabled") == true then
      return nil
    end
    return character, humanoid, root, knife, profiles
  end
  local function acceptedRole(role, mode)
    if mode == "All" or mode == "Nearest" or mode == "Auto" then
      return role == "Sheriff" or role == "Hero" or role == "Innocent"
    end
    if mode == "Sheriff/Hero" then
      return role == "Sheriff" or role == "Hero"
    end
    if mode == "Innocent" then
      return role == "Innocent"
    end
    return false
  end
  local function getOrigin(character, root, knife)
    local handle = knife:FindFirstChild("Handle")
    if handle and handle:IsA("BasePart") then
      return handle.Position
    end
    return root.Position + Vector3.new(0, 1.5, 0)
  end
  local function raycast(origin, destination, localCharacter, mapContainer)
    local ignores = { localCharacter }
    if mapContainer then
      table.insert(ignores, mapContainer)
    end
    for _, item in ipairs(CollectionService:GetTagged("WeaponPassthrough")) do
      table.insert(ignores, item)
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    for _ = 1, 12 do
      params.FilterDescendantsInstances = ignores
      local result = Workspace:Raycast(origin, destination - origin, params)
      if not result or result.Instance.Transparency ~= 1 then
        return result
      end
      table.insert(ignores, result.Instance)
    end
    return nil
  end
  local function visible(origin, part, targetCharacter, ownCharacter, coinContainer)
    local result = raycast(origin, part.Position, ownCharacter, coinContainer)
    return result == nil or result.Instance:IsDescendantOf(targetCharacter)
  end
  local function getMotion(target, root)
    local now, pos = os.clock(), root.Position
    local raw = root.AssemblyLinearVelocity
    local state = Combat.Motion[target]
    local velocity = raw
    if state and state.Root == root then
      local dt = now - state.At
      if dt > 0.015 and dt < 0.5 then
        local sampled = (pos - state.Position) / dt
        if sampled.Magnitude < 120 then
          velocity = raw * 0.65 + sampled * 0.35
        end
      end
    end
    Combat.Motion[target] = { Root = root, At = now, Position = pos }
    return velocity
  end
  local function getPing()
    local ok, ping = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
    return ok and math.clamp(tonumber(ping) or 0, 0, 300) / 2000 or 0
  end
  local function predictPosition(root, humanoid, velocity, origin, speed, ownCharacter, coinContainer)
    local t, ping = 0, getPing()
    local targetPosition = root.Position
    local jumping = humanoid.FloorMaterial == Enum.Material.Air
    local floorY
    if jumping then
      local ground = raycast(root.Position, root.Position - Vector3.new(0, 25, 0), root.Parent, coinContainer)
      if ground and ground.Instance:IsA("BasePart") then
        floorY = ground.Position.Y + math.max(2.0, humanoid.HipHeight + root.Size.Y * 0.5)
      end
    end
    for _ = 1, 4 do
      t = math.clamp((targetPosition - origin).Magnitude / speed + ping, 0, 2.8)
      local y = root.Position.Y
      if jumping then
        y += velocity.Y * t - 0.5 * Workspace.Gravity * t * t
        if floorY then
          y = math.max(y, floorY)
        end
      else
        y += math.clamp(velocity.Y, -8, 8) * t
      end
      targetPosition = Vector3.new(root.Position.X + velocity.X * t, y, root.Position.Z + velocity.Z * t)
    end
    return targetPosition, t
  end
  local function getKnifeSpeed(knife)
    local speed = tonumber(knife:GetAttribute("ProjectileSpeed"))
    if speed and speed >= 10 then
      return math.clamp(speed, 30, 400)
    end
    for _, projectile in ipairs(CollectionService:GetTagged("ThrowingKnife")) do
      speed = tonumber(projectile:GetAttribute("ThrowSpeed"))
      if speed and speed >= 10 then
        return math.clamp(speed, 30, 400)
      end
    end
    -- Knife.ThrowSpeed is the charge duration in the native KnifeClient.
    -- Only projectile ThrowSpeed (or an explicit ProjectileSpeed) is velocity.
    return DEFAULT_KNIFE_SPEED
  end
  local function getTargets(root, profiles, mode)
    local list = {}
    for _, target in ipairs(Players:GetPlayers()) do
      local profile = profiles[target.Name]
      if type(profile) == "table" and acceptedRole(profile.Role, mode) then
        local character, humanoid, targetRoot = characterInfo(target, profile)
        if character then
          local distance = (targetRoot.Position - root.Position).Magnitude
          table.insert(list, {
            Player = target,
            Character = character,
            Humanoid = humanoid,
            Root = targetRoot,
            Role = profile.Role,
            Distance = distance,
          })
        end
      end
    end
    return list
  end
  local function chooseMelee(character, root, knife, profiles)
    local nearest, shortest
    local _, _, coinContainer = MatchService:GetRoundContext()
    local origin = getOrigin(character, root, knife)
    for _, entry in ipairs(getTargets(root, profiles, Combat.AttackTargets)) do
      if entry.Distance > 0 and entry.Distance <= MELEE_RANGE and (not shortest or entry.Distance < shortest) then
        local part = entry.Character:FindFirstChild("UpperTorso") or entry.Character:FindFirstChild("Torso") or entry.Root
        if visible(origin, part, entry.Character, character, coinContainer) then
          nearest, shortest = entry, entry.Distance
        end
      end
    end
    return nearest
  end
  local function tryStab(knife)
    local events = knife:FindFirstChild("Events")
    local stabbed = events and events:FindFirstChild("KnifeStabbed")
    local touched = events and events:FindFirstChild("HandleTouched")
    if not stabbed or not stabbed:IsA("RemoteEvent") or not touched or not touched:IsA("RemoteEvent") then
      return false
    end
    -- Activated runs KnifeClient's animations and attack window. Its Handle.Touched
    -- callback sends HandleTouched only for physical contacts during that window.
    knife:Activate()
    return true
  end
  local function chooseThrow(character, root, knife, profiles)
    local camera = Workspace.CurrentCamera
    if not camera then
      return nil
    end
    local mode, origin = Combat.ThrowTargets, getOrigin(character, root, knife)
    local _, _, coinContainer = MatchService:GetRoundContext()
    local speed, preferred, bestPriority, bestScore = getKnifeSpeed(knife), nil, nil, nil
    local center = camera.ViewportSize * 0.5
    local cone = math.rad(math.clamp(tonumber(API.Get("KnifeCone")) or 35, 5, 85))
    for _, entry in ipairs(getTargets(root, profiles, mode)) do
      if entry.Distance <= THROW_MAX_RANGE then
        local part = entry.Character:FindFirstChild("UpperTorso") or entry.Character:FindFirstChild("Torso") or entry.Root
        local projected, onScreen = camera:WorldToViewportPoint(part.Position)
        local offset = part.Position - camera.CFrame.Position
        local angle = offset.Magnitude > 0.001 and math.acos(math.clamp(camera.CFrame.LookVector:Dot(offset.Unit), -1, 1)) or 0
        local sheriff = entry.Role == "Sheriff" or entry.Role == "Hero"
        if onScreen and projected.Z > 0 and (angle <= cone or sheriff) then
          local cameraClear = visible(camera.CFrame.Position, part, entry.Character, character, coinContainer)
          if cameraClear and visible(origin, part, entry.Character, character, coinContainer) then
            local velocity = getMotion(entry.Player, entry.Root)
            local aim, flightTime = predictPosition(entry.Root, entry.Humanoid, velocity, origin, speed, character, coinContainer)
            aim += part.Position - entry.Root.Position
            local blocked = raycast(origin, aim, character, coinContainer)
            if not blocked or blocked.Instance:IsDescendantOf(entry.Character) then
              local screenDistance = (Vector2.new(projected.X, projected.Y) - center).Magnitude / math.max(1, math.min(center.X, center.Y))
              local score = screenDistance + math.min(entry.Distance / 100, 1) * 0.18 - math.clamp((14 - entry.Distance) / 14, 0, 1) * 0.8
              if mode == "Nearest" then
                score = entry.Distance
              end
              local priority = sheriff and 0 or 1
              if not bestPriority or priority < bestPriority or priority == bestPriority and score < bestScore then
                bestPriority, bestScore = priority, score
                preferred = { Entry = entry, Aim = aim, Origin = origin, Speed = speed, TravelTime = flightTime }
              end
            end
          end
        end
      end
    end
    return preferred
  end
  local function tryThrow(knife, data)
    local events = knife:FindFirstChild("Events")
    local remote = events and events:FindFirstChild("KnifeThrown")
    local handle = knife:FindFirstChild("Handle")
    if not remote or not remote:IsA("RemoteEvent") or not handle or not handle:IsA("BasePart") then
      return false
    end
    if (data.Aim - handle.Position).Magnitude < 1 then
      return false
    end
    -- Native KnifeClient sends the equipped Handle CFrame and a target CFrame.
    -- The server owns the projectile and its hits; no separate hit remote is sent.
    remote:FireServer(handle.CFrame, CFrame.new(data.Aim))
    return true
  end
  local function getChargeDuration(knife)
    -- KnifeClient uses ThrowSpeed as charge time, then locks both attacks for
    -- twice that duration measured from the start of the charge.
    local charge = tonumber(knife:GetAttribute("ThrowSpeed"))
    if not charge or charge ~= charge or charge <= 0 or charge == math.huge then
      return nil
    end
    return charge
  end
  local function cancelThrow()
    Combat.PendingThrow = nil
    Combat.NextThrowAt = 0
  end
  local function updateThrow()
    local pending = Combat.PendingThrow
    if not pending then
      return
    end
    if
      Player.Character ~= pending.Character
      or pending.Knife.Parent ~= pending.Character
      or pending.Automatic and not Combat.AutoThrow
      or not pending.Automatic and API.Get("ManualKnifeThrow") ~= true
    then
      cancelThrow()
      return
    end
    local character, _, root, knife, profiles = getContext(true)
    if character ~= pending.Character or knife ~= pending.Knife or not profiles or character:GetAttribute("Zombie") == true then
      cancelThrow()
      return
    end
    if os.clock() < pending.ReleaseAt then
      return
    end
    Combat.PendingThrow = nil
    -- Target motion, visibility and Handle.CFrame can change during the charge.
    local selected = chooseThrow(character, root, knife, profiles)
    if selected then
      tryThrow(knife, selected)
    end
  end
  function Combat:Update()
    if self.Destroyed or Runtime.ShuttingDown or not API.IsActive() then
      cancelThrow()
      return
    end
    updateThrow()
    if self.AutoAttack and not self.PendingThrow then
      local now = os.clock()
      if now - self.LastStabAt >= 0.85 and now >= self.NextThrowAt then
        local character, _, root, knife, profiles = getContext()
        if character and knife and profiles then
          local target = chooseMelee(character, root, knife, profiles)
          if target and tryStab(knife) then
            self.LastStabAt = os.clock()
          end
        end
      end
    end
    if self.AutoThrow then
      self:ThrowManual(true)
    end
  end
  function Combat:ThrowManual(automatic)
    local now = os.clock()
    if self.Destroyed or Runtime.ShuttingDown or not API.IsActive() or self.PendingThrow or now < self.NextThrowAt or now - self.LastStabAt < 0.4 then
      return false
    end
    local character, _, root, knife, profiles = getContext(true)
    if not character or not knife or not profiles or character:GetAttribute("Zombie") == true then
      return false
    end
    local events = knife:FindFirstChild("Events")
    local remote = events and events:FindFirstChild("KnifeThrown")
    local handle = knife:FindFirstChild("Handle")
    if not remote or not remote:IsA("RemoteEvent") or not handle or not handle:IsA("BasePart") then
      return false
    end
    if not chooseThrow(character, root, knife, profiles) then
      return false
    end
    local charge = getChargeDuration(knife)
    if not charge then
      return false
    end
    now = os.clock()
    self.NextThrowAt = now + charge * 2
    self.PendingThrow = {
      Character = character,
      Knife = knife,
      ReleaseAt = now + charge,
      Automatic = automatic == true,
    }
    return true
  end
  function Combat:SetAutoAttack(value) self.AutoAttack = value == true end
  function Combat:SetAutoThrow(value)
    self.AutoThrow = value == true
    if not self.AutoThrow and self.PendingThrow and self.PendingThrow.Automatic then
      cancelThrow()
    end
  end
  function Combat:SetAttackTargets(mode)
    if mode == "All" or mode == "Sheriff/Hero" or mode == "Innocent" then
      self.AttackTargets = mode
    end
  end
  function Combat:SetThrowTargets(mode)
    if mode == "Auto" or mode == "Sheriff/Hero" or mode == "Innocent" or mode == "Nearest" then
      self.ThrowTargets = mode
    end
  end
  function Combat:Destroy()
    self.Destroyed = true
    cancelThrow()
    self.AutoAttack = false
    self.AutoThrow = false
    self.RoleData = nil
    table.clear(self.Motion)
  end
  Runtime:Track(RunService.Heartbeat:Connect(function()
    if Combat.Destroyed or Runtime.ShuttingDown or os.clock() < (Combat.NextUpdateAt or 0) then
      return
    end
    Combat.NextUpdateAt = os.clock() + 0.05
    local ok, err = pcall(function() Combat:Update() end)
    if not ok then
      warn("[Exodus MM2] Murder Combat: " .. tostring(err))
    end
  end))
  Runtime:OnShutdown(function() Combat:Destroy() end)
  return Combat
end
local Module = { create = create }
function Module.setup() return true end
Module.__contract = { provides = { "setup", "create" }, requires = {} }
return Module
