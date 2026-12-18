--!optimize 2
-- [[ coin service ]]
local function create(API)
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
      -- Coins may sit deeper in the map (tagged CoinVisual, no container).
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
return { create = create }
