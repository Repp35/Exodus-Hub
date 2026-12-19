-- [[ deflect_geometry ]]
--!optimize 2

-- state
local Geometry = {}

-- create
function Geometry.create(T, Rules)
  local instance = {}
  function instance.clashReach(separation)
    return Rules.clashReach(separation)
  end
  function instance.clashContactRadius(separation)
    return Rules.clashContactRadius(separation)
  end
  function instance.observedRange(speed)
    local minimum = math.clamp(speed * (T.ClashMinLegTime or 0.035) * 0.1, 0.45, 3)
    local maximum = math.min(T.ClashDistance, speed * T.ClashTimeout * 0.5 + T.BodyRadius + T.BallRadius)
    return minimum, maximum
  end
  return instance
end

-- module
return Geometry
