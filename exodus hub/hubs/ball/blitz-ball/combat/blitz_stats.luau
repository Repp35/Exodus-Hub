--!optimize 2
local Stats = {}
function Stats.setup() return true end
function Stats.create()
  local ap, spam = {}, {}
  local apMax = 0
  local function prune(samples, now)
    while samples[1] and samples[1] <= now - 1 do
      table.remove(samples, 1)
    end
  end
  local result = {}
  function result.record(mode)
    local now = os.clock()
    local samples = mode == "AP" and ap or spam
    prune(samples, now)
    samples[#samples + 1] = now
    if mode == "AP" then
      apMax = math.max(apMax, #ap)
    end
  end
  function result.read()
    local now = os.clock()
    prune(ap, now)
    prune(spam, now)
    return { apCps = #ap, apMaxCps = apMax, spamCps = #spam }
  end
  return result
end
Stats.__contract = { provides = { "setup", "create" }, requires = {} }
return Stats
