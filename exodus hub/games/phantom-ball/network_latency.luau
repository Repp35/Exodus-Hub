-- [[ network_latency ]]
--!optimize 2

-- state
local Latency = {}
local player
local jitter = 0
local pingSamples, pingIndex, pingSum, pingSampleAt, pingRaw = {}, 0, 0, nil, nil

-- config
local config = {
  PING_SAMPLE_INTERVAL = 0.1,
  PING_SAMPLE_COUNT = 8,
}

-- helpers
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
function Latency.getLocalPing()
  return player and player:GetNetworkPing() or nil
end
function Latency.getAveragePing()
  local time = os.clock()
  if pingSampleAt == nil or time < pingSampleAt or time - pingSampleAt >= config.PING_SAMPLE_INTERVAL then
    pingSampleAt = time
    local value = Latency.getLocalPing()
    if finite(value) and value >= 0 then
      jitter = jitter * 0.8 + math.abs(value - (pingRaw or value)) * 0.2
      pingRaw = value
      if #pingSamples < config.PING_SAMPLE_COUNT then
        pingSamples[#pingSamples + 1] = value
      else
        pingIndex = pingIndex % config.PING_SAMPLE_COUNT + 1
        pingSum -= pingSamples[pingIndex]
        pingSamples[pingIndex] = value
      end
      pingSum += value
    end
  end
  return #pingSamples > 0 and pingSum / #pingSamples or 0, pingRaw, #pingSamples
end
function Latency.getJitter()
  Latency.getAveragePing()
  return jitter
end
function Latency.teardown()
  player, jitter = nil, 0
  pingSamples, pingIndex, pingSum, pingSampleAt, pingRaw = {}, 0, 0, nil, nil
end
function Latency.setup(api)
  local deps = api.import("games/phantom-ball/deps").build(api)
  Latency.teardown()
  player = deps.Utils.getLocalPlayer()
  return true
end

-- module
return Latency
