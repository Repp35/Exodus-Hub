--!optimize 2
-- [[ shootmurder ]]
local AIM_PARTS = { "UpperTorso", "Head", "HumanoidRootPart" }
local function create(API)
  local Players, Player, Runtime, Match = API.Roblox.Players, API.Player, API.Runtime, API.Services.Match
  local random = Random.new()
  local Shoot = {
    ManualEnabled = false,
    AutoEnabled = false,
    ManualAccuracy = 100,
    AutoAccuracy = 100,
    WaitForKnife = false,
    NextShotAt = 0,
    Destroyed = false,
  }
  -- The local role is not checked on purpose: manual/auto shoot is attempted
  -- whenever a Murderer is known and a gun is available (same as before).
  function Shoot:TryShoot(automatic)
    if self.Destroyed or Runtime.ShuttingDown or not API.IsActive() or os.clock() < self.NextShotAt then
      return false
    end
    local profiles = Match:GetPlayerData()
    local character, humanoid, root = profiles and Match:AliveCharacter(Player, profiles[Player.Name])
    if not character then
      return false
    end
    local murderer, murdererCharacter
    for _, target in ipairs(Players:GetPlayers()) do
      local profile = target ~= Player and profiles[target.Name]
      if type(profile) == "table" and profile.Role == "Murderer" then
        murdererCharacter = Match:AliveCharacter(target, profile)
        if murdererCharacter then
          murderer = target
          break
        end
      end
    end
    if not murderer then
      return false
    end
    -- Legit: only shoot once the knife is actually equipped, not in the backpack.
    if self.WaitForKnife and not Match:EquippedWeapon(murderer, "Knife") then
      return false
    end
    local gun = Match:FindWeapon(Player, "Gun")
    local remote = gun and gun:FindFirstChild("Shoot")
    if not gun or gun:GetAttribute("Disabled") == true or not remote or not remote:IsA("RemoteEvent") then
      return false
    end
    -- Confirm a clear line before equipping, so auto shoot does not reveal
    -- the Sheriff by pulling the gun out with no shot available.
    local _, _, container = Match:GetRoundContext()
    local aim, aimPart
    for _, name in ipairs(AIM_PARTS) do
      local part = murdererCharacter:FindFirstChild(name)
      if part and part:IsA("BasePart") and Match:ClearRay(root.Position + Vector3.new(0, 1.2, 0), part, { character, gun, container }) then
        aim, aimPart = part.Position, part
        break
      end
    end
    if aim and aimPart then
      -- Lead the target: from far away the position we see is already stale
      -- by our ping when the server resolves the shot, so a moving Murderer
      -- was missed. Predict with the part velocity over the ping window.
      local ping = 0
      pcall(function()
        ping = Player:GetNetworkPing()
      end)
      local velocity = aimPart.AssemblyLinearVelocity
      aim += Vector3.new(velocity.X, 0, velocity.Z) * math.clamp(ping, 0, 0.5)
    end
    if not aim then
      return false
    end
    if gun.Parent ~= character then
      humanoid:EquipTool(gun)
      if gun.Parent ~= character then
        return false
      end
    end
    local attachment = root:FindFirstChild("GunRaycastAttachment") or gun:FindFirstChild("GunRaycastAttachment", true)
    local handle = gun:FindFirstChild("Handle")
    local origin = attachment and attachment:IsA("Attachment") and attachment.WorldCFrame
      or handle and handle:IsA("BasePart") and handle.CFrame
      or root.CFrame * CFrame.new(0, 1.2, 0)
    local accuracy = math.clamp(automatic and self.AutoAccuracy or self.ManualAccuracy, 0, 100)
    if accuracy < 100 then
      local offset = Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-1, 1), random:NextNumber(-1, 1))
      aim += (offset.Magnitude > 0.001 and offset.Unit or Vector3.xAxis) * ((100 - accuracy) / 100 * 3)
    end
    -- Cooldown is set on the attempt, not on success, so a refused shot
    -- does not retry every tick.
    self.NextShotAt = os.clock() + math.clamp(tonumber(gun:GetAttribute("FireCooldown")) or 0.3, 0.1, 5)
    local fired, fireError = pcall(function()
      remote:FireServer(origin, CFrame.new(aim))
    end)
    if not fired then
      warn("[Exodus MM2] Shoot Murder FireServer: " .. debug.traceback(tostring(fireError), 2))
    end
    return fired
  end
  function Shoot:SetManualEnabled(enabled)
    self.ManualEnabled = enabled == true
  end
  function Shoot:SetAutoEnabled(enabled)
    self.AutoEnabled = enabled == true
  end
  function Shoot:SetWaitForKnife(enabled)
    self.WaitForKnife = enabled == true
  end
  function Shoot:SetManualAccuracy(value)
    self.ManualAccuracy = math.clamp(tonumber(value) or 100, 0, 100)
  end
  function Shoot:SetAutoAccuracy(value)
    self.AutoAccuracy = math.clamp(tonumber(value) or 100, 0, 100)
  end
  function Shoot:Destroy()
    self.Destroyed, self.ManualEnabled, self.AutoEnabled = true, false, false
  end
  local nextUpdateAt = 0
  Runtime:Track(API.Roblox.RunService.Heartbeat:Connect(function()
    if not Shoot.AutoEnabled or os.clock() < nextUpdateAt then
      return
    end
    nextUpdateAt = os.clock() + 0.05
    local ok, err = pcall(function()
      Shoot:TryShoot(true)
    end)
    if not ok then
      warn("[Exodus MM2] Shoot Murder: " .. tostring(err))
    end
  end))
  Runtime:OnShutdown(function()
    Shoot:Destroy()
  end)
  return Shoot
end
return { create = create }
