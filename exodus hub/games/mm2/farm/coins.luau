-- [[ coins ]]
--!optimize 2

-- coins
local function createCoins(API)
  local Coin = {}
  function Coin:NormalizeKind(value)
    if type(value) ~= "string" then
      return nil
    end
    local normalized = string.lower(value)
    if normalized == "coin" or normalized == "candy" then
      return normalized
    end
    return nil
  end
  function Coin:GetKind(part)
    if not part then
      return nil
    end
    return self:NormalizeKind(part:GetAttribute("CoinType"))
      or self:NormalizeKind(part.Name)
      or ((part:GetAttribute("CoinID") ~= nil or part:HasTag("CoinVisual") or part:FindFirstChild("CoinVisual")) and "coin" or nil)
  end
  function Coin:IsCollectable(part, container)
    if not part or not container or not part:IsA("BasePart") or not part.Parent or not part:IsDescendantOf(container) then
      return false
    end
    if part:GetAttribute("Collected") or part:GetAttribute("Delete") then
      return false
    end
    local visual = part:FindFirstChild("CoinVisual")
    if visual and (visual:GetAttribute("Collected") or visual:GetAttribute("Delete")) then
      return false
    end
    return self:GetKind(part) ~= nil
  end

  -- scan
  function Coin:GetCollectableParts(container)
    local parts = {}
    if not container then
      return parts
    end
    for _, instance in ipairs(container:GetChildren()) do
      if instance:IsA("BasePart") and self:IsCollectable(instance, container) then
        parts[#parts + 1] = instance
      end
    end
    if #parts == 0 then
      for _, instance in ipairs(API.Roblox.CollectionService:GetTagged("CoinVisual")) do
        if instance:IsA("BasePart") and self:IsCollectable(instance, container) then
          parts[#parts + 1] = instance
        end
      end
    end
    return parts
  end
  return Coin
end

-- nearest
local function createNearest(API)
  local coinService = API.Services.Coin
  local Map = {}
  function Map:GetCoinContainer()
    local active, _, container = API.Services.Match:GetRoundContext()
    return active and container and container.Parent and container or nil
  end
  function Map:GetNearestCoin(container, position, retryAfter, passedCoins, filter)
    if not container or not container.Parent or not API.Util.IsFiniteVector3(position) then
      return nil, math.huge
    end
    retryAfter = retryAfter or {}
    local now = os.clock()
    local nearest, nearestDistance, nearestPosition = nil, math.huge, nil
    for _, coin in ipairs(coinService:GetCollectableParts(container)) do
      if
        coin:IsA("BasePart")
        and (retryAfter[coin] or 0) <= now
        and (not passedCoins or (passedCoins[coin] or 0) <= now)
        and coinService:IsCollectable(coin, container)
      then
        local coinPosition = coin.Position
        if API.Util.IsFiniteVector3(coinPosition) and (not filter or filter(coin, coinPosition)) then
          local distance = (position - coinPosition).Magnitude
          if distance < nearestDistance then
            nearest, nearestDistance, nearestPosition = coin, distance, coinPosition
          end
        end
      end
    end
    return nearest, nearestDistance, nearestPosition
  end
  return Map
end

-- module
return { createCoins = createCoins, createNearest = createNearest }
