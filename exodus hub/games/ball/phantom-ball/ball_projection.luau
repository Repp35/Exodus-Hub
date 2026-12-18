-- [[ compatibility view over the common ball snapshot ]]
--!optimize 2
local Projection = {}
function Projection.teardown() end
function Projection.getParrySnapshot(value, localTarget, needVelocity, minimumServerTime)
  if value and type(minimumServerTime) == "number" and type(value.serverTime) == "number" and value.serverTime < minimumServerTime then
    return nil
  end
  return value
end
return Projection
