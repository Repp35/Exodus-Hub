--!optimize 2
-- @modules mm2coin
-- [[ coinservice ]]

local function create(API)

  -- services
  local CoinService = {}

  -- cointypes
  function CoinService:NormalizeKind(value)
    if type(value) ~= "string" then
      return nil
    end
    local normalized = string.lower(value)
    if normalized == "candy" then
      return "candy"
    end
    if normalized == "coin" then
      return "coin"
    end
    return nil
  end
  function CoinService:GetKind(part)
    if not part then
      return nil
    end
    local kind = self:NormalizeKind(part:GetAttribute("CoinType")) or self:NormalizeKind(part.Name)
    if kind then
      return kind
    end
    -- CoinID is an individual ID in the current CoinVisualizer, not a type.
    if part:GetAttribute("CoinID") ~= nil or part:FindFirstChild("CoinVisual") then
      return "coin"
    end
    return nil
  end

  -- eligibility
  function CoinService:IsCollectable(part, container)
    if not part or not part:IsA("BasePart") or not part.Parent or not container then
      return false
    end
    if not part:IsDescendantOf(container) or part:GetAttribute("Collected") then
      return false
    end
    local kind = self:GetKind(part)
    if not kind then
      return false
    end
    local visual = part:FindFirstChild("CoinVisual")
    if visual then
      if visual:GetAttribute("Delete") or visual:GetAttribute("Collected") then
        return false
      end
    end
    return true
  end

  -- enumeration
  function CoinService:GetCollectableParts(container)
    local parts = {}
    if not container then
      return parts
    end
    for _, instance in ipairs(container:GetChildren()) do
      if instance:IsA("BasePart") and self:IsCollectable(instance, container) then
        table.insert(parts, instance)
      end
    end
    return parts
  end
  return CoinService
end
local Module = { create = create }
function Module.setup() return true end
Module.__contract = { provides = { "setup", "create" }, requires = {} }
return Module
