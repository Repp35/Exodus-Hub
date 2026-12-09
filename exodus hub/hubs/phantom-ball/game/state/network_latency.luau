-- [[ Latency ]]
--!optimize 2

local Latency = {}
local player
local pingSamples, pingIndex, pingSum, pingSampleAt, pingRaw = {}, 0, 0, nil, nil
local CONFIG = { PING_SAMPLE_INTERVAL = 0.25, PING_SAMPLE_COUNT = 8 }
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
function Latency.getLocalPing() return player and player:GetNetworkPing() or nil end
function Latency.getAveragePing()
  local time = os.clock()
  if pingSampleAt == nil or time < pingSampleAt or time - pingSampleAt >= CONFIG.PING_SAMPLE_INTERVAL then
    pingSampleAt = time
    local value = Latency.getLocalPing()
    if finite(value) and value >= 0 then
      pingRaw = value
      if #pingSamples < CONFIG.PING_SAMPLE_COUNT then
        pingSamples[#pingSamples + 1] = value
      else
        pingIndex = pingIndex % CONFIG.PING_SAMPLE_COUNT + 1
        pingSum -= pingSamples[pingIndex]
        pingSamples[pingIndex] = value
      end
      pingSum += value
    end
  end
  return #pingSamples > 0 and pingSum / #pingSamples or 0, pingRaw, #pingSamples
end
function Latency.teardown()
  player = nil
  pingSamples, pingIndex, pingSum, pingSampleAt, pingRaw = {}, 0, 0, nil, nil
end
function Latency.setup(deps)
  Latency.teardown()
  player = deps.Utils.getLocalPlayer()
  return true
end

Latency.__contract =
  { provides = { "setup", "teardown", "getLocalPing", "getAveragePing" }, requires = { Utils = "utils" }, requiresMethods = { Utils = { "getLocalPlayer" } } }

return Latency
