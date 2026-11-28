-- [[ MM2 ESP data provider ]]
--!optimize 2
-- @modules mm2esp

local function create(API)
  local Services = API.Roblox
  local Player = API.Player
  local Runtime = API.Runtime
  local MatchService = API.Services.Match
  local CoinService = API.Services.Coin
  local Drops = API.Services.Drops
  local UniversalESP = API.UniversalESP
  local Workspace = Services.Workspace
  local sourceConnection
  local ESP = {
    Enabled = false,
    ShowIdentity = true,
    ShowUsername = true,
    ShowSelf = true,
    ShowDistance = true,
    Filters = {
      Murderer = true,
      Sheriff = true,
      Innocent = true,
      Player = true,
      Self = true,
      CandyCoin = false,
      Gun = true,
    },
  }

  local function roleCategory(role)
    if role == "Murderer" then
      return "Murderer"
    end
    if role == "Sheriff" or role == "Hero" then
      return "Sheriff"
    end
    if role == "Innocent" then
      return "Innocent"
    end
    return "Player"
  end
  local function roleRelation(localRole, targetRole)
    if not localRole or not targetRole then
      return "unknown"
    end
    if localRole == targetRole then
      return "ally"
    end
    if localRole == "Murderer" or targetRole == "Murderer" then
      return "enemy"
    end
    return "unknown"
  end
  local function alive(target, profile)
    if type(profile) == "table" then
      return MatchService:IsAlive(target, profile)
    end
    local character = target and target.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    return character ~= nil and character:IsDescendantOf(Workspace) and humanoid ~= nil and humanoid.Health > 0
  end
  local function coinAdornee(part)
    local visual = part and part:FindFirstChild("CoinVisual")
    if visual and (visual:IsA("Model") or visual:IsA("BasePart")) then
      return visual
    end
    return part
  end
  local function gunTargets(result, heldRoots)
    for _, item in ipairs(Drops:GetAll()) do
      local part = item
      if item:IsA("Model") then
        part = item.PrimaryPart or item:FindFirstChildWhichIsA("BasePart", true)
      end
      if part and part:IsDescendantOf(Workspace) then
        local held = false
        local parent = part
        while parent and parent ~= Workspace do
          if heldRoots[parent] then
            held = true
            break
          end
          parent = parent.Parent
        end
        if not held then
          result[#result + 1] = { id = "gun:" .. tostring(part), adornee = part, kind = "item", label = "Arma", priority = 80 }
        end
      end
    end
  end
  local function targets()
    if not ESP.Enabled then
      return {}
    end
    local result = {}
    local roleData = MatchService:GetPlayerData() or {}
    local localProfile = roleData[Player.Name]
    local localRole = type(localProfile) == "table" and localProfile.Role or nil
    for _, target in ipairs(Services.Players:GetPlayers()) do
      local profile = roleData[target.Name]
      if alive(target, profile) then
        local role = type(profile) == "table" and profile.Role or nil
        local category = roleCategory(role)
        local selfTarget = target == Player
        local enabled = selfTarget and ESP.Filters.Self or ESP.Filters[category] or (not role and ESP.Filters.Player)
        if enabled then
          result[#result + 1] = {
            id = "player:" .. tostring(target.UserId),
            player = target,
            adornee = target.Character,
            kind = "player",
            role = role,
            label = selfTarget and "Você" or target.DisplayName,
            relation = roleRelation(localRole, role),
            priority = selfTarget and 100 or 90,
          }
        end
      end
    end
    local inRound, _, container = MatchService:GetRoundContext()
    if inRound and ESP.Filters.CandyCoin and container then
      for _, part in ipairs(CoinService:GetCollectableParts(container)) do
        local kind = CoinService:GetKind(part)
        local adornee = coinAdornee(part)
        if kind and adornee then
          result[#result + 1] =
            { id = "coin:" .. tostring(part), adornee = adornee, kind = "item", label = kind == "candy" and "Candy" or "Coin", priority = 70 }
        end
      end
    end
    if ESP.Filters.Gun then
      local heldRoots = {}
      for _, target in ipairs(Services.Players:GetPlayers()) do
        if target.Character then
          heldRoots[target.Character] = true
        end
        local backpack = target:FindFirstChildOfClass("Backpack")
        if backpack then
          heldRoots[backpack] = true
        end
      end
      gunTargets(result, heldRoots)
    end
    return result
  end
  if UniversalESP and UniversalESP.registerSource then
    sourceConnection = UniversalESP.registerSource("mm2", { suppress = { player = true }, getTargets = targets })
  end
  function ESP:SetEnabled(value)
    self.Enabled = value == true
    if UniversalESP and UniversalESP.setEnabled then
      UniversalESP.setEnabled(self.Enabled)
    end
    return true
  end
  function ESP:Start() return self:SetEnabled(true) end
  function ESP:Stop()
    self.Enabled = false
    if UniversalESP and UniversalESP.setEnabled then
      UniversalESP.setEnabled(false)
    end
    return true
  end
  function ESP:SetFilter(filter, enabled)
    if self.Filters[filter] == nil then
      return false
    end
    self.Filters[filter] = enabled == true
    return true
  end
  function ESP:SetShowSelf(enabled)
    self.ShowSelf = enabled == true
    self.Filters.Self = self.ShowSelf
    return true
  end
  function ESP:Destroy()
    self:Stop()
    if sourceConnection then
      sourceConnection.Disconnect()
      sourceConnection = nil
    end
  end
  Runtime:OnShutdown(function() ESP:Destroy() end)
  return ESP
end

local Module = { create = create }
function Module.setup() return true end
Module.__contract = { provides = { "setup", "create" }, requires = {} }
return Module
