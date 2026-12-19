--!optimize 2
-- [[ autofarm ]]
-- Deita o personagem pra ficar dentro do chão e faz tween de moeda em moeda.

local function create(API)
  local Services, Player, Runtime, Util = API.Roblox, API.Player, API.Runtime, API.Util
  local Match, Map, Coin = API.Services.Match, API.Services.Map, API.Services.Coin
  local TOUCH_DISTANCE, PASS_THROUGH = 3.5, 1.5
  local AVOID_COIN, AVOID_PLAYER = 45, 40

  local Farm = { Enabled = false, Farming = false, Speed = 40, AvoidMurderer = false, BagFull = false, ResetWhenBagFull = false }
  Farm.PassedCoins = setmetatable({}, { __mode = "k" })
  local thread, generation, tween = nil, 0, nil
  local lyingCharacter, lyingHumanoid, savedState, noclipLease = nil, nil, nil, false
  local activationCharacter, activationCFrame = nil, nil
  local bagResetThread, collectionSerial, lastErrorAt = nil, 0, 0
  local threatRoot, threatAt = nil, 0

  local function getTouchFunction()
    local touchFunction = API.envGet and API.envGet("firetouchinterest")
    local ok = type(touchFunction) == "function"
    return ok and type(touchFunction) == "function" and touchFunction or nil
  end
  local function reportError(context, message)
    if os.clock() - lastErrorAt < 5 then
      return
    end
    lastErrorAt = os.clock()
    warn("[Exodus MM2] Auto Farm recuperando após erro em " .. context .. ": " .. tostring(message))
  end
  local function profile()
    local data = Match:GetPlayerData()
    local mine = data and data[Player.Name]
    return type(mine) == "table" and mine or nil, data
  end
  local function hasRole()
    local mine = profile()
    return mine ~= nil and type(mine.Role) == "string" and mine.Role ~= "" and mine.Dead ~= true and mine.Killed ~= true
  end
  local function murdererRoot()
    if not Farm.AvoidMurderer then
      return nil
    end
    if os.clock() < threatAt then
      return threatRoot and threatRoot.Parent and threatRoot or nil
    end
    threatAt, threatRoot = os.clock() + 0.2, nil
    local mine, data = profile()
    if not data or (mine and mine.Role == "Murderer") then
      return nil
    end
    for name, other in pairs(data) do
      if name ~= Player.Name and type(other) == "table" and other.Role == "Murderer" then
        local target = Services.Players:FindFirstChild(name)
        local character = target and target.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if root and root:IsA("BasePart") and Match:IsAlive(target, other) then
          threatRoot = root
          return root
        end
      end
    end
    return nil
  end
  local function nearMurderer(position, distance)
    local root = murdererRoot()
    return root ~= nil and Util.IsFiniteVector3(position) and (root.Position - position).Magnitude < distance
  end
  -- Contexto válido: rodada ativa, vivo, com papel e CoinContainer.
  local function context()
    if Player:GetAttribute("Alive") == false or not hasRole() then
      return false
    end
    local active, character, humanoid, root, container = Match:GetContext()
    if not active or not container or not container.Parent then
      return false
    end
    return true, character, humanoid, root, container
  end

  -- Deitar dentro do chão (comportamento intencional) e levantar.
  local function setNoclip(on)
    local noclip = API.Features.Noclip
    if not noclip then
      return
    end
    if on and not noclipLease then
      noclipLease = noclip:Acquire(Farm) == true
    elseif not on and noclipLease then
      noclipLease = false
      noclip:Release(Farm)
    end
  end
  local function hold(root, humanoid)
    pcall(function()
      root.AssemblyLinearVelocity = Vector3.zero
      root.AssemblyAngularVelocity = Vector3.zero
      local gravity = root:FindFirstChild("FarmGravity")
      if gravity and gravity:IsA("BodyPosition") then
        gravity.Position = root.Position
      end
      if humanoid.Parent then
        humanoid.PlatformStand = true
      end
    end)
  end
  local function lieDown(character, humanoid, root)
    if Farm.Farming and lyingCharacter == character then
      return true
    end
    if humanoid.Health <= 0 or not Util.IsFiniteVector3(root.Position) then
      return false
    end
    lyingCharacter, lyingHumanoid = character, humanoid
    savedState =
      { humanoid.PlatformStand, humanoid:GetStateEnabled(Enum.HumanoidStateType.FallingDown), humanoid:GetStateEnabled(Enum.HumanoidStateType.Ragdoll) }
    Farm.Farming = true
    local old = root:FindFirstChild("FarmGravity")
    if old then
      old:Destroy()
    end
    local gravity = Instance.new("BodyPosition")
    gravity.Name, gravity.MaxForce = "FarmGravity", Vector3.new(0, math.huge, 0)
    gravity.D, gravity.P, gravity.Position = 1000, 10000, root.Position
    gravity.Parent = root
    root.CFrame = (root.CFrame - Vector3.new(0, 2.5, 0)) * CFrame.Angles(math.rad(90), 0, 0)
    humanoid.PlatformStand = true
    humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
    humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
    setNoclip(true)
    return true
  end
  local function standUp()
    local wasFarming, character, humanoid, saved = Farm.Farming, lyingCharacter, lyingHumanoid, savedState
    Farm.Farming, lyingCharacter, lyingHumanoid, savedState = false, nil, nil, nil
    if tween then
      pcall(function()
        tween.cancelled = true
      end)
      tween = nil
    end
    setNoclip(false)
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if root then
      local gravity = root:FindFirstChild("FarmGravity")
      if gravity then
        pcall(function()
          gravity:Destroy()
        end)
      end
      pcall(function()
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        if wasFarming then
          root.CFrame = root.CFrame * CFrame.Angles(math.rad(-90), 0, 0) + Vector3.new(0, 2.5, 0)
        end
      end)
    end
    if humanoid and humanoid.Parent and saved then
      pcall(function()
        humanoid.PlatformStand = saved[1]
        humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, saved[2])
        humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, saved[3])
      end)
    end
  end

  local function touch(root, coin)
    local touchFunction = getTouchFunction()
    if touchFunction and root.Parent and coin.Parent then
      pcall(touchFunction, root, coin, 0)
      pcall(touchFunction, root, coin, 1)
    end
  end
  local function collect(coin, character, humanoid, root, container, coinPosition)
    if not lieDown(character, humanoid, root) then
      return
    end
    local serial = collectionSerial
    local target = coinPosition - Vector3.new(0, 2.5, 0)
    local approach = target - root.Position
    if approach.Magnitude > 0.001 then
      target += approach.Unit * PASS_THROUGH
    end
    if not Util.IsFiniteVector3(target) then
      return
    end
    local speed = math.clamp(tonumber(Farm.Speed) or 40, 5, 100)
    local duration = math.max((target - root.Position).Magnitude / speed, 1 / 60)
    -- Manual linear move (no TweenService outside ui/motion): lying down,
    -- sliding through the floor from coin to coin at Farm.Speed.
    local fromCFrame = root.CFrame
    local toCFrame = CFrame.new(target) * CFrame.Angles(math.rad(90), 0, 0)
    local moveStarted = os.clock()
    tween = { cancelled = false }
    local move = tween
    task.spawn(function()
      while not move.cancelled and root.Parent do
        local alpha = math.min((os.clock() - moveStarted) / duration, 1)
        root.CFrame = fromCFrame:Lerp(toCFrame, alpha)
        if alpha >= 1 then
          move.completed = true
          break
        end
        Services.RunService.Heartbeat:Wait()
      end
    end)
    local deadline = os.clock() + duration + 0.5
    while
      Farm.Enabled
      and Farm.Farming
      and not Farm.BagFull
      and Player.Character == character
      and humanoid.Health > 0
      and root.Parent
      and os.clock() < deadline
    do
      hold(root, humanoid)
      if nearMurderer(root.Position, AVOID_PLAYER) or nearMurderer(coinPosition, AVOID_COIN) then
        break
      end
      if not coin.Parent or not Coin:IsCollectable(coin, container) or collectionSerial ~= serial then
        break
      end
      if (root.Position - coinPosition).Magnitude <= TOUCH_DISTANCE and (Farm.PassedCoins[coin] or 0) <= os.clock() then
        touch(root, coin)
      end
      if tween.completed then
        break
      end
      Services.RunService.Heartbeat:Wait()
    end
    local completed = tween.completed == true
    tween.cancelled = true
    tween = nil
    if Farm.Enabled and Farm.Farming and coin.Parent and Coin:IsCollectable(coin, container) then
      if (root.Position - coinPosition).Magnitude <= TOUCH_DISTANCE then
        touch(root, coin)
      end
      if completed then
        -- Pode continuar visível enquanto o servidor processa; tenta de novo depois.
        Farm.PassedCoins[coin] = os.clock() + 2
      end
    end
  end

  -- Bolsa cheia: mata o personagem (só Innocent) se configurado.
  local function resetForFullBag()
    if bagResetThread or not Farm.Enabled or not Farm.BagFull or not Farm.ResetWhenBagFull or Runtime.ShuttingDown then
      return
    end
    local mine = profile()
    local character, humanoid = Player.Character, nil
    humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not mine or mine.Role ~= "Innocent" or not humanoid then
      return
    end
    bagResetThread = task.spawn(function()
      task.wait(0.5)
      bagResetThread = nil
      local now = profile()
      if
        Farm.Enabled
        and Farm.BagFull
        and Farm.ResetWhenBagFull
        and now
        and now.Role == "Innocent"
        and Player.Character == character
        and humanoid.Parent
        and humanoid.Health > 0
      then
        local ok, err = pcall(function()
          humanoid.Health = 0
        end)
        if not ok then
          reportError("reset da bolsa cheia", err)
        end
      end
    end)
  end
  function Farm:SetResetWhenBagFull(enabled)
    self.ResetWhenBagFull = enabled == true
    if not self.ResetWhenBagFull and bagResetThread then
      pcall(task.cancel, bagResetThread)
      bagResetThread = nil
    elseif self.ResetWhenBagFull then
      resetForFullBag()
    end
  end

  -- Remotes com retry: se ainda não replicaram, liga quando aparecerem.
  local bound = {}
  local function bindRemote(name, callback)
    local current = bound[name]
    if current and current.Parent then
      return
    end
    local remote = Match:GetRemote({ name }, "RemoteEvent")
    if remote then
      bound[name] = remote
      Runtime:Track(remote.OnClientEvent:Connect(callback))
    end
  end
  Runtime:TrackTask(task.spawn(function()
    while not Runtime.ShuttingDown do
      bindRemote("CoinCollected", function(_, count, maximum)
        collectionSerial += 1
        count, maximum = tonumber(count), tonumber(maximum)
        if count and maximum and maximum > 0 and count >= maximum then
          Farm.BagFull = true
          standUp()
          resetForFullBag()
        end
      end)
      for _, name in ipairs({ "RoundStart", "CoinsStarted", "RoundEndFade" }) do
        bindRemote(name, function()
          Farm.BagFull = false
          table.clear(Farm.PassedCoins)
          if name == "RoundEndFade" then
            standUp()
          end
        end)
      end
      task.wait(1)
    end
  end))
  Runtime:Track(Player.CharacterAdded:Connect(standUp))
  Runtime:Track(Player:GetAttributeChangedSignal("Alive"):Connect(function()
    if Player:GetAttribute("Alive") == false then
      standUp()
    end
  end))

  local function setInvisicam(on)
    local invisicam = API.Features.Invisicam
    if invisicam and type(invisicam.SetSource) == "function" then
      pcall(invisicam.SetSource, invisicam, "AutoFarm", on)
    end
  end
  function Farm:Start()
    if self.Enabled or Runtime.ShuttingDown then
      return
    end
    local character = Player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    activationCharacter = character
    activationCFrame = root and root:IsA("BasePart") and root.CFrame or nil
    self.Enabled = true
    generation += 1
    local gen, passedContainer = generation, nil
    table.clear(self.PassedCoins)
    setInvisicam(true)
    thread = task.spawn(function()
      while self.Enabled and generation == gen and not Runtime.ShuttingDown do
        local ok, err = xpcall(function()
          local active, char, humanoid, rootPart, container = context()
          if active and not self.Farming and rootPart then
            -- Last real position inside the round: Stop returns here, never
            -- the (possibly lobby) spot where the toggle was flipped.
            activationCharacter, activationCFrame = char, rootPart.CFrame
          end
          if not active or self.BagFull or nearMurderer(rootPart and rootPart.Position, AVOID_PLAYER) then
            standUp()
            task.wait(0.15)
            return
          end
          if passedContainer ~= container then
            passedContainer = container
            table.clear(self.PassedCoins)
          end
          local coin, _, coinPosition = Map:GetNearestCoin(container, rootPart.Position, nil, self.PassedCoins, function(_, position)
            return not nearMurderer(position, AVOID_COIN)
          end)
          if coin and coinPosition then
            collect(coin, char, humanoid, rootPart, container, coinPosition)
          elseif self.Farming then
            hold(rootPart, humanoid)
            task.wait(0.15)
          else
            task.wait(0.15)
          end
        end, Util.FormatError)
        if not ok then
          reportError("ciclo", err)
          task.wait(0.15)
        end
      end
      if generation == gen then
        thread = nil
      end
    end)
    resetForFullBag()
  end
  function Farm:Stop(restoreActivationPosition)
    self.Enabled = false
    generation += 1
    if thread then
      pcall(task.cancel, thread)
      thread = nil
    end
    if bagResetThread then
      pcall(task.cancel, bagResetThread)
      bagResetThread = nil
    end
    standUp()
    setInvisicam(false)
    if restoreActivationPosition == true and activationCharacter and activationCFrame and Player.Character == activationCharacter then
      local humanoid = activationCharacter:FindFirstChildOfClass("Humanoid")
      local root = activationCharacter:FindFirstChild("HumanoidRootPart")
      if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
        pcall(function()
          root.CFrame = activationCFrame
          root.AssemblyLinearVelocity = Vector3.zero
          root.AssemblyAngularVelocity = Vector3.zero
        end)
      end
    end
    activationCharacter, activationCFrame = nil, nil
  end
  Runtime:OnShutdown(function()
    Farm:Stop(false)
  end)
  return Farm
end
return { create = create }
