--!optimize 2
-- @modules mm2map
-- [[ map service: coin container and nearest coin ]]
local function create(API)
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
    for _, coin in ipairs(container:GetChildren()) do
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
local Module = { create = create }
function Module.setup() return true end
Module.__contract = { provides = { "setup", "create" }, requires = {} }
return Module
