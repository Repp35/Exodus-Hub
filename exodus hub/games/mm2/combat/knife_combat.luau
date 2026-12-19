-- [[ knife_combat ]]
--!optimize 2

-- tuning
local MELEE_RANGE = 7
local THROW_MAX_RANGE = 240
local KNIFE_SPEED = 96
local STAB_COOLDOWN = 0.85

-- targeting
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
  local throwJoint, throwBase, throwGeneration = nil, nil, 0
  local function accepted(role, mode)
    if mode == "Sheriff/Hero" then
      return role == "Sheriff" or role == "Hero"
    end
    if mode == "Innocent" then
      return role == "Innocent"
    end
    return role == "Sheriff" or role == "Hero" or role == "Innocent"
  end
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

  -- melee
  local function melee(character, root, knife, profiles)
    local hitbox = API.Features.Hitbox
    local extra = hitbox and hitbox.Enabled and hitbox.Extra or 0
    local origin, best, shortest = originOf(root, knife), nil, MELEE_RANGE + extra * 0.5
    for _, entry in ipairs(targets(root, profiles, Combat.AttackTargets)) do
      local targetPart = extra > 0 and entry.Root or entry.Torso
      local delta = targetPart.Position - origin
      local distance = delta.Magnitude
      if
        distance > 0
        and distance <= shortest
        and root.CFrame.LookVector:Dot(delta.Unit) >= 0.6
        and Match:ClearRay(origin, targetPart, { character, knife })
      then
        best, shortest = entry, distance
      end
    end
    if best then
      knife:Activate()
      Combat.LastStabAt = os.clock()
    end
  end

  -- throw
  local function chooseThrow(character, root, knife, profiles)
    local camera = Workspace.CurrentCamera
    if not camera then
      return nil
    end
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
          and Match:ClearRay(camera.CFrame.Position, entry.Torso, { character, knife })
          and Match:ClearRay(origin, entry.Torso, { character, knife })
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
    local ok = pcall(function()
      remote:FireServer(handle.CFrame, CFrame.new(aim))
    end)
    if ok then
      local character = knife.Parent
      local humanoid = character and character:FindFirstChildOfClass("Humanoid")
      local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
      local animation = knife:FindFirstChild("ThrowAnimation", true) or knife:FindFirstChild("Throw", true)
      local played = false
      if animator and animation and animation:IsA("Animation") then
        played = pcall(function()
          animator:LoadAnimation(animation):Play(0.05)
        end)
      end
      if not played and character then
        local arm = character:FindFirstChild("RightUpperArm")
        local torso = character:FindFirstChild("Torso")
        local joint = arm and arm:FindFirstChild("RightShoulder") or torso and torso:FindFirstChild("Right Shoulder")
        if joint and joint:IsA("Motor6D") then
          throwGeneration += 1
          local generation = throwGeneration
          if throwJoint and throwJoint.Parent and throwBase then
            throwJoint.C0 = throwBase
          end
          throwJoint, throwBase = joint, joint.C0
          task.spawn(function()
            local base = throwBase
            local raised = base * CFrame.Angles(math.rad(-75), 0, 0)
            local started = os.clock()
            while throwGeneration == generation and joint.Parent and os.clock() - started < 0.24 do
              local elapsed = os.clock() - started
              local amount = elapsed < 0.09 and elapsed / 0.09 or math.clamp((0.24 - elapsed) / 0.15, 0, 1)
              joint.C0 = base:Lerp(raised, amount)
              task.wait()
            end
            if throwGeneration == generation then
              if joint.Parent then
                joint.C0 = base
              end
              throwJoint, throwBase = nil, nil
            end
          end)
        end
      end
    end
    return ok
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
    local charge = tonumber(knife:GetAttribute("ThrowSpeed"))
    charge = charge and charge > 0 and charge <= 5 and math.clamp(charge, 0, 1.5) or 0
    self.NextThrowAt = now + math.max(charge, 0.45)
    if charge == 0 then
      local fired = fireThrow(knife, aim)
      if not fired then
        self.NextThrowAt = 0
      end
      return fired
    end
    self.PendingThrow = { Character = character, Knife = knife, ReleaseAt = now + charge, Automatic = automatic == true }
    return true
  end

  -- update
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

  -- toggles
  function Combat:SetAutoAttack(value)
    self.AutoAttack = value == true
  end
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
    throwGeneration += 1
    if throwJoint and throwJoint.Parent and throwBase then
      throwJoint.C0 = throwBase
    end
    throwJoint, throwBase = nil, nil
  end

  -- loop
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
  Runtime:OnShutdown(function()
    Combat:Destroy()
  end)
  return Combat
end

-- module
return { create = create }
