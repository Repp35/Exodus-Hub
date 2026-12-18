--!optimize 2
local Runtime = {}
function Runtime.setup() return true end
function Runtime.bind() return { mode = "blitz-ball" } end
function Runtime.createAPI(loaded)
  local combat = loaded.blitzcombat
  return {
    getUIConfig = function() return loaded.gameui.definition end,
    observeState = loaded.utils.observeConfig,
    readouts = {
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
    },
    controls = { onBlitzStop = combat.stop, setManualSpam = combat.setManualSpam, isManualSpamActive = combat.isManualSpamActive },
  }
end
Runtime.__contract = { provides = { "setup", "bind", "createAPI" }, requires = {} }
return Runtime
