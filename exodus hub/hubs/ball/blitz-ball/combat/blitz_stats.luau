--!optimize 2
local Stats = {}
function Stats.setup() return true end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end
function Stats.create()
  local ap, spam = {}, {}
  local apMax = 0
  local leg, incoming, previousIncoming, outgoing, previousOutgoing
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
  function result.snapshot(s, uid)
    if not s.active then
      leg = nil
      return
    end
    if not leg or leg.round ~= s.r or leg.number ~= s.l or leg.target ~= s.target then
      if leg and leg.round == s.r then
        local nextStart = finite(s.launched) and s.launched <= s.t and s.launched or s.t
        local elapsed = nextStart - leg.start
        if finite(elapsed) and elapsed >= 0 and elapsed <= 120 then
          if leg.target == uid then
            previousIncoming, incoming = incoming, elapsed
          else
            previousOutgoing, outgoing = outgoing, elapsed
          end
        end
      end
      local start = finite(s.launched) and s.launched <= s.t and s.launched or s.t
      leg = { round = s.r, number = s.l, target = s.target, start = start, mine = s.target == uid }
    end
    leg.lastUpdate = s.t
  end
  function result.resetSnapshot() leg = nil end
  function result.read()
    local now = os.clock()
    prune(ap, now)
    prune(spam, now)
    local serverNow = workspace:GetServerTimeNow()
    local elapsed = leg and serverNow - leg.start
    if not leg or serverNow - leg.lastUpdate > 0.45 or not finite(elapsed) or elapsed < 0 or elapsed > 120 then
      elapsed = nil
    end
    return {
      apCps = #ap,
      apMaxCps = apMax,
      spamCps = #spam,
      legElapsed = elapsed,
      legToPlayer = leg and leg.mine or false,
      incomingTime = incoming,
      previousIncomingTime = previousIncoming,
      outgoingTime = outgoing,
      previousOutgoingTime = previousOutgoing,
    }
  end
  return result
end
Stats.__contract = { provides = { "setup", "create" }, requires = {} }
return Stats
