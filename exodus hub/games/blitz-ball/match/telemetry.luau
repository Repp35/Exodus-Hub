-- [[ telemetry ]]
--!optimize 2

-- state
local Telemetry = {}

-- validation
local function finite(v)
  return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- create
function Telemetry.createStats()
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

  -- snapshot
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
  function result.resetSnapshot()
    leg = nil
  end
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

-- create
local function lines(text)
  return string.split(text, "\n")
end
function Telemetry.create(combat)
  local readouts = {
    {
      id = "blitz-ap",
      key = "BlitzAPInfoVisible",
      anchor = Vector2.new(1, 0.5),
      position = UDim2.new(1, 0, 0.5, 0),
      lines = function()
        local state = combat.getStatus()
        return lines(string.format("AP sent: %d CPS\nAP max: %d CPS", state.apCps, state.apMaxCps))
      end,
    },
    {
      id = "blitz-spam",
      key = "BlitzSpamInfoVisible",
      anchor = Vector2.new(0, 0.5),
      position = UDim2.new(0, 0, 0.5, 0),
      lines = function()
        return lines(string.format("Spam sent: %d CPS", combat.getStatus().spamCps))
      end,
    },
    {
      id = "blitz-distance",
      key = "BlitzClashDistanceVisible",
      anchor = Vector2.new(0.5, 0),
      position = UDim2.new(0.5, 0, 0, 35),
      lines = function()
        local state = combat.getStatus()
        if not state.distance then
          return lines("Clash distance unavailable")
        end
        local label = state.clash and "Distance" or "Last distance"
        local start = state.startDistance and string.format("\nFirst sample: %.1f studs", state.startDistance) or ""
        return lines(string.format("%s: %.1f studs%s", label, state.distance, start))
      end,
    },
    {
      id = "blitz-travel",
      key = "BlitzTravelVisible",
      anchor = Vector2.new(0.5, 1),
      position = UDim2.new(0.5, 0, 1, -20),
      lines = function()
        local state = combat.getStatus()
        local function ms(value)
          return value and string.format("%.0f ms", value * 1000) or "unavailable"
        end
        local current = state.legElapsed and string.format("Current leg (%s): %s\n", state.legToPlayer and "to you" or "away", ms(state.legElapsed)) or ""
        return lines(
          current
            .. "Last incoming leg: "
            .. ms(state.incomingTime)
            .. "\nPrevious incoming: "
            .. ms(state.previousIncomingTime)
            .. "\nLast outgoing leg: "
            .. ms(state.outgoingTime)
            .. "\nPrevious outgoing: "
            .. ms(state.previousOutgoingTime)
            .. "\nObserved estimates"
        )
      end,
    },
    {
      id = "blitz-gates",
      key = "BlitzGateVisible",
      anchor = Vector2.new(0, 0.5),
      position = UDim2.new(0, 0, 0.5, 35),
      lines = function()
        local state = combat.getStatus()
        return lines(
          "Auto Spam: "
            .. (state.autoActive and "ON" or "OFF")
            .. "\nGate: "
            .. (state.autoGate or "waiting for state")
            .. (state.autoDistance and string.format("\nDistance: %.1f | pre-clash: %.1f-%.1f", state.autoDistance, state.autoRangeMin, state.autoRangeMax) or "")
            .. "\nLast activation gate: "
            .. (state.lastActivation or "not triggered")
            .. "\nLast deactivation gate: "
            .. (state.lastDeactivation or "not triggered")
            .. "\nDynamic Parry: "
            .. (state.dynamicActive and "ON" or "OFF")
            .. "\nDynamic deactivation gate: "
            .. (state.dynamicGate or "inactive")
            .. (state.autoInputGate and "\nInput: " .. state.autoInputGate or "")
        )
      end,
    },
    {
      id = "blitz-ball",
      key = "BlitzBallInfoVisible",
      anchor = Vector2.new(0.5, 0),
      position = UDim2.new(0.5, 0, 0, 0),
      lines = function()
        local state = combat.getStatus()
        return lines(
          state.ballSpeed and string.format("Ball speed: %.0f\nClash: %s", state.ballSpeed, state.clash and "active" or "inactive") or "Ball data unavailable"
        )
      end,
    },
  }
  return readouts
end

-- module
return Telemetry
