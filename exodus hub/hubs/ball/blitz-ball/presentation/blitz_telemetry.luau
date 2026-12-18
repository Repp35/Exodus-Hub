--!optimize 2
-- Blitz readouts are UI data, not part of the combat engine.
local Telemetry = {}
function Telemetry.setup() return true end
function Telemetry.create(combat)
  local readouts = {
    {
      id = "blitz-ap",
      key = "BlitzAPInfoVisible",
      anchor = Vector2.new(1, 0.5),
      position = UDim2.new(1, 0, 0.5, 0),
      read = function()
        local state = combat.getStatus()
        return string.format("AP sent: %d CPS\nAP max: %d CPS", state.apCps, state.apMaxCps)
      end,
    },
    {
      id = "blitz-spam",
      key = "BlitzSpamInfoVisible",
      anchor = Vector2.new(0, 0.5),
      position = UDim2.new(0, 0, 0.5, 0),
      read = function() return string.format("Spam sent: %d CPS", combat.getStatus().spamCps) end,
    },
    {
      id = "blitz-distance",
      key = "BlitzClashDistanceVisible",
      anchor = Vector2.new(0.5, 0),
      position = UDim2.new(0.5, 0, 0, 35),
      read = function()
        local state = combat.getStatus()
        if not state.distance then
          return "Clash distance unavailable"
        end
        local label = state.clash and "Distance" or "Last distance"
        local start = state.startDistance and string.format("\nFirst sample: %.1f studs", state.startDistance) or ""
        return string.format("%s: %.1f studs%s", label, state.distance, start)
      end,
    },
    {
      id = "blitz-travel",
      key = "BlitzTravelVisible",
      anchor = Vector2.new(0.5, 1),
      position = UDim2.new(0.5, 0, 1, -20),
      read = function()
        local state = combat.getStatus()
        local function ms(value) return value and string.format("%.0f ms", value * 1000) or "unavailable" end
        local current = state.legElapsed and string.format("Current leg (%s): %s\n", state.legToPlayer and "to you" or "away", ms(state.legElapsed)) or ""
        return current
          .. "Last incoming leg: "
          .. ms(state.incomingTime)
          .. "\nPrevious incoming: "
          .. ms(state.previousIncomingTime)
          .. "\nLast outgoing leg: "
          .. ms(state.outgoingTime)
          .. "\nPrevious outgoing: "
          .. ms(state.previousOutgoingTime)
          .. "\nObserved estimates"
      end,
    },
    {
      id = "blitz-gates",
      key = "BlitzGateVisible",
      anchor = Vector2.new(0, 0.5),
      position = UDim2.new(0, 0, 0.5, 35),
      read = function()
        local state = combat.getStatus()
        return "Auto Spam: "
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
      end,
    },
    {
      id = "blitz-ball",
      key = "BlitzBallInfoVisible",
      anchor = Vector2.new(0.5, 0),
      position = UDim2.new(0.5, 0, 0, 0),
      read = function()
        local state = combat.getStatus()
        return state.ballSpeed and string.format("Ball speed: %.0f\nClash: %s", state.ballSpeed, state.clash and "active" or "inactive")
          or "Ball data unavailable"
      end,
    },
  }
  return readouts
end
Telemetry.__contract = { provides = { "setup", "create" }, requires = {} }
return Telemetry
