--!optimize 2
-- @modules mm2pickup
-- [[ autogunpickup ]]
-- Touch remoto na arma caída, de qualquer distância. Nunca anda até ela.

local function create(API)
  local Services, Player, Runtime, Util = API.Roblox, API.Player, API.Runtime, API.Util
  local Match, Drops = API.Services.Match, API.Services.Drops
  local Workspace = Services.Workspace
  local SCAN_INTERVAL, THROW_REACH = 0.12, 70
  local SAFE_GUN, SAFE_PLAYER = 45, 40

  local Pickup = { Enabled = false, Busy = false, SafetyEnabled = false }
  local thread, generation, nextAttemptAt, lastErrorAt = nil, 0, 0, 0
  local retryAfter = setmetatable({}, { __mode = "k" })
  local touching = nil

  local function getTouchFunction()
    local ok, touchFunction = pcall(function() return firetouchinterest end)
    return ok and type(touchFunction) == "function" and touchFunction or nil
  end
  local function reportError(context, message)
    if os.clock() - lastErrorAt < 5 then
      return
    end
    lastErrorAt = os.clock()
    warn("[Exodus MM2] Auto Pick Up Gun recuperando após erro em " .. context .. ": " .. tostring(message))
  end
  -- Sem role data ou sendo Murderer, não pega. Morto também não.
  local function context()
    local active = Match:GetRoundContext()
    local character = Player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if
      not active
      or not character
      or not character:IsDescendantOf(Workspace)
      or not humanoid
      or humanoid.Health <= 0
      or not root
      or not root:IsA("BasePart")
      or Player:GetAttribute("Alive") == false
    then
      return false
    end
    local data = Match:GetPlayerData()
    local mine = data and data[Player.Name]
    if type(mine) ~= "table" or type(mine.Role) ~= "string" or mine.Role == "" or mine.Role == "Murderer" or mine.Dead == true or mine.Killed == true then
      return false
    end
    return true, root, data
  end
  local function nearestGun(root)
    local nearest, nearestPart, nearestDistance = nil, nil, math.huge
    for _, gun in ipairs(Drops:GetAll()) do
      local part = Drops:GetPart(gun)
      if part and part.Parent and (retryAfter[gun] or 0) <= os.clock() then
        local distance = (root.Position - part.Position).Magnitude
        if distance < nearestDistance then
          nearest, nearestPart, nearestDistance = gun, part, distance
        end
      end
    end
    return nearest, nearestPart
  end
  local function murdererRoot(data)
    for name, profile in pairs(data) do
      if name ~= Player.Name and type(profile) == "table" and profile.Role == "Murderer" then
        local target = Services.Players:FindFirstChild(name)
        local character = target and target.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if root and root:IsA("BasePart") and root:IsDescendantOf(Workspace) and Match:IsAlive(target, profile) then
          return root
        end
      end
    end
    return nil
  end
  -- Safety legível: Murderer perto da arma, perto de você, ou vendo a arma
  -- dentro do alcance de arremesso = não toca.
  local function isSafe(root, part, data)
    if not Pickup.SafetyEnabled then
      return true
    end
    local threat = murdererRoot(data)
    if not threat then
      return true
    end
    if (threat.Position - part.Position).Magnitude < SAFE_GUN or (threat.Position - root.Position).Magnitude < SAFE_PLAYER then
      return false
    end
    if (threat.Position - part.Position).Magnitude < THROW_REACH then
      local params = RaycastParams.new()
      params.FilterType = Enum.RaycastFilterType.Exclude
      params.FilterDescendantsInstances = { Player.Character, threat.Parent }
      params.RespectCanCollide = true
      local origin = threat.Position + Vector3.new(0, 1.5, 0)
      local ok, obstruction = pcall(function() return Workspace:Raycast(origin, part.Position - origin, params) end)
      if ok and not obstruction then
        return false
      end
    end
    return true
  end
  local function releaseTouch()
    if touching then
      pcall(touching.touch, touching.root, touching.part, 1)
      touching = nil
    end
  end
  local function tryPickup()
    if Pickup.Busy or os.clock() < nextAttemptAt then
      return
    end
    local active, root, data = context()
    if not active or Match:FindWeapon(Player, "Gun") then
      return
    end
    local gun, part = nearestGun(root)
    if not gun or not isSafe(root, part, data) then
      return
    end
    local touch = getTouchFunction()
    if not touch then
      reportError("touch", "firetouchinterest indisponível")
      nextAttemptAt = os.clock() + 2
      return
    end
    Pickup.Busy = true
    local ok, err = pcall(function()
      if not Pickup.Enabled or not gun.Parent or not part.Parent then
        return
      end
      touching = { touch = touch, root = root, part = part }
      touch(root, part, 0)
      Services.RunService.Heartbeat:Wait()
    end)
    releaseTouch()
    Pickup.Busy = false
    retryAfter[gun] = os.clock() + 0.8
    nextAttemptAt = os.clock() + (ok and 0.4 or 1)
    if not ok then
      reportError("coleta", err)
    end
  end

  function Pickup:SetSafetyEnabled(enabled)
    self.SafetyEnabled = enabled == true
    return self.SafetyEnabled
  end
  function Pickup:Start()
    if self.Enabled or Runtime.ShuttingDown then
      return
    end
    self.Enabled = true
    generation += 1
    nextAttemptAt = 0
    local gen = generation
    thread = task.spawn(function()
      while self.Enabled and generation == gen and not Runtime.ShuttingDown do
        local ok, err = xpcall(tryPickup, Util.FormatError)
        if not ok then
          reportError("ciclo", err)
        end
        task.wait(SCAN_INTERVAL)
      end
      if generation == gen then
        thread = nil
      end
    end)
  end
  function Pickup:Stop()
    self.Enabled = false
    generation += 1
    releaseTouch()
    if thread then
      pcall(task.cancel, thread)
      thread = nil
    end
    self.Busy = false
  end
  Runtime:OnShutdown(function() Pickup:Stop() end)
  return Pickup
end
local Module = { create = create }
function Module.setup() return true end
Module.__contract = { provides = { "setup", "create" }, requires = {} }
return Module
