--!optimize 2
-- @modules mm2combat
-- [[ murdercombat ]]
local MELEE_RANGE = 7
local THROW_MAX_RANGE = 240
local KNIFE_SPEED = 96 -- projectile speed from the game dump; straight line, no gravity
local STAB_COOLDOWN = 0.85
local function create(API)
  local Players, Workspace = API.Roblox.Players, API.Roblox.Workspace
  local Player, Runtime, Match = API.Player, API.Runtime, API.Services.Match
  local Combat = {
    AutoAttack = false,
    AutoThrow = false,
    AttackTargets = "All",
    ThrowTargets = "Auto",
    LastStabAt = -math.huge,
    NextThrowAt = 0,
    PendingThrow = nil,
    Destroyed = false,
  }
  local function accepted(role, mode)
    if mode == "Sheriff/Hero" then
      return role == "Sheriff" or role == "Hero"
    end
    if mode == "Innocent" then
      return role == "Innocent"
    end
    return role == "Sheriff" or role == "Hero" or role == "Innocent" -- All / Auto / Nearest
  end
  -- Local context with the knife equipped. Melee requires the Murderer role;
  -- throwing does not check the local role on purpose (same as before).
  local function context(requireMurderer)
    local profiles = Match:GetPlayerData()
    local mine = profiles and profiles[Player.Name]
    if not profiles or requireMurderer and (type(mine) ~= "table" or mine.Role ~= "Murderer") then
      return nil
    end
    local character, humanoid, root = Match:AliveCharacter(Player, mine)
    local knife = character and Match:FindWeapon(Player, "Knife")
    if not knife or knife:GetAttribute("Disabled") == true then
      return nil
    end
    if knife.Parent ~= character then
      humanoid:EquipTool(knife)
      if knife.Parent ~= character then
        return nil
      end
    end
    return character, root, knife, profiles
  end
  local function targets(root, profiles, mode)
    local list = {}
    for _, target in ipairs(Players:GetPlayers()) do
      local profile = target ~= Player and profiles[target.Name]
      if type(profile) == "table" and accepted(profile.Role, mode) then
        local character, _, targetRoot = Match:AliveCharacter(target, profile)
        if character then
          local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso") or targetRoot
          list[#list + 1] = {
            Character = character,
            Root = targetRoot,
            Torso = torso,
            Role = profile.Role,
            Distance = (targetRoot.Position - root.Position).Magnitude,
          }
        end
      end
    end
    return list
  end
  local function originOf(root, knife)
    local handle = knife:FindFirstChild("Handle")
    return handle and handle:IsA("BasePart") and handle.Position or root.Position + Vector3.new(0, 1.5, 0)
  end
  local function melee(character, root, knife, profiles)
    local _, _, container = Match:GetRoundContext()
    local origin, best, shortest = originOf(root, knife), nil, MELEE_RANGE
    for _, entry in ipairs(targets(root, profiles, Combat.AttackTargets)) do
      if entry.Distance > 0 and entry.Distance <= shortest and Match:ClearRay(origin, entry.Torso, { character, container }) then
        best, shortest = entry, entry.Distance
      end
    end
    if best then
      -- Activate runs the native KnifeClient attack window; its Handle.Touched
      -- callback is what reports the hit, so no remote needs validating here.
      knife:Activate()
      Combat.LastStabAt = os.clock()
    end
  end
  -- Best throw target: a visible Sheriff/Hero always wins and ignores the
  -- camera cone; otherwise the smallest angle inside the cone (or the
  -- nearest target in Nearest mode). Aim leads horizontal motion only.
  local function chooseThrow(character, root, knife, profiles)
    local camera = Workspace.CurrentCamera
    if not camera then
      return nil
    end
    local _, _, container = Match:GetRoundContext()
    local origin = originOf(root, knife)
    local cone = math.rad(math.clamp(tonumber(API.Get("KnifeCone")) or 35, 5, 85))
    local best, bestKey
    for _, entry in ipairs(targets(root, profiles, Combat.ThrowTargets)) do
      if entry.Distance <= THROW_MAX_RANGE then
        local offset = entry.Torso.Position - camera.CFrame.Position
        local angle = offset.Magnitude > 0.001 and math.acos(math.clamp(camera.CFrame.LookVector:Dot(offset.Unit), -1, 1)) or 0
        local sheriff = entry.Role == "Sheriff" or entry.Role == "Hero"
        local _, onScreen = camera:WorldToViewportPoint(entry.Torso.Position)
        if
          onScreen
          and (angle <= cone or sheriff)
          and Match:ClearRay(camera.CFrame.Position, entry.Torso, { character, container })
          and Match:ClearRay(origin, entry.Torso, { character, container })
        then
          local velocity = entry.Root.AssemblyLinearVelocity
          local aim = entry.Torso.Position + Vector3.new(velocity.X, 0, velocity.Z) * (entry.Distance / KNIFE_SPEED)
          local key = (sheriff and 0 or 1e6) + (Combat.ThrowTargets == "Nearest" and entry.Distance or angle)
          if not bestKey or key < bestKey then
            best, bestKey = aim, key
          end
        end
      end
    end
    return best
  end
  local function fireThrow(knife, aim)
    local events = knife:FindFirstChild("Events")
    local remote = events and events:FindFirstChild("KnifeThrown")
    local handle = knife:FindFirstChild("Handle")
    if not remote or not remote:IsA("RemoteEvent") or not handle or not handle:IsA("BasePart") or (aim - handle.Position).Magnitude < 1 then
      return false
    end
    -- Native KnifeClient sends the equipped Handle CFrame and a target CFrame.
    remote:FireServer(handle.CFrame, CFrame.new(aim))
    return true
  end
  local function cancelThrow()
    Combat.PendingThrow = nil
    Combat.NextThrowAt = 0
  end
  function Combat:ThrowManual(automatic)
    local now = os.clock()
    if self.Destroyed or Runtime.ShuttingDown or not API.IsActive() or self.PendingThrow or now < self.NextThrowAt or now - self.LastStabAt < 0.4 then
      return false
    end
    local character, root, knife, profiles = context(false)
    if not character or character:GetAttribute("Zombie") == true then
      return false
    end
    local aim = chooseThrow(character, root, knife, profiles)
    if not aim then
      return false
    end
    -- ThrowSpeed is the projectile velocity (96) in the dump, not a charge
    -- time. Only a small value can be a charge duration, and even then the
    -- wait is capped so a velocity value can never stall the throw.
    local charge = tonumber(knife:GetAttribute("ThrowSpeed"))
    charge = charge and charge > 0 and charge <= 5 and math.clamp(charge, 0, 1.5) or 0
    self.NextThrowAt = now + math.max(charge * 2, 1)
    if charge == 0 then
      return fireThrow(knife, aim)
    end
    self.PendingThrow = { Character = character, Knife = knife, ReleaseAt = now + charge, Automatic = automatic == true }
    return true
  end
  local function update()
    if Combat.Destroyed or Runtime.ShuttingDown or not API.IsActive() then
      cancelThrow()
      return
    end
    local pending = Combat.PendingThrow
    if pending then
      local stillWanted = pending.Automatic and Combat.AutoThrow or not pending.Automatic and API.Get("ManualKnifeThrow") == true
      if Player.Character ~= pending.Character or pending.Knife.Parent ~= pending.Character or not stillWanted then
        cancelThrow()
      elseif os.clock() >= pending.ReleaseAt then
        Combat.PendingThrow = nil
        local character, root, knife, profiles = context(false)
        local aim = character == pending.Character and knife == pending.Knife and chooseThrow(character, root, knife, profiles)
        if aim then
          fireThrow(knife, aim)
        end
      end
    end
    if Combat.AutoAttack and not Combat.PendingThrow and os.clock() - Combat.LastStabAt >= STAB_COOLDOWN and os.clock() >= Combat.NextThrowAt then
      local character, root, knife, profiles = context(true)
      if character then
        melee(character, root, knife, profiles)
      end
    end
    if Combat.AutoThrow then
      Combat:ThrowManual(true)
    end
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
    self.Destroyed, self.AutoAttack, self.AutoThrow = true, false, false
    cancelThrow()
  end
  local nextUpdateAt = 0
  Runtime:Track(API.Roblox.RunService.Heartbeat:Connect(function()
    if os.clock() < nextUpdateAt then
      return
    end
    nextUpdateAt = os.clock() + 0.05
    local ok, err = pcall(update)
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
