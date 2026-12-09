-- [[ compatibility view over the common ball snapshot ]]
--!optimize 2
local Projection = {}
function Projection.setup() return true end
function Projection.teardown() end
function Projection.getParrySnapshot(value, localTarget, needVelocity, minimumServerTime)
  if value and type(minimumServerTime) == "number" and type(value.serverTime) == "number" and value.serverTime < minimumServerTime then
    return nil
  end
  return value
end
Projection.__contract = { provides = { "setup", "teardown", "getParrySnapshot" }, requires = {}, access = { references = { "getParrySnapshot" } } }
return Projection
