--!optimize 2
local Runtime = {}
function Runtime.setup() return true end
function Runtime.bind() return { mode = "blitz-ball" } end
function Runtime.createAPI(loaded)
  local combat = loaded.blitzcombat
  return {
    getUIConfig = function() return loaded.gameui.definition end,
    observeState = loaded.utils.observeConfig,
    readouts = loaded.blitztelemetry.create(combat),
    controls = { setManualSpam = combat.setManualSpam, isManualSpamActive = combat.isManualSpamActive },
    miniVisibility = {
      BlitzMiniSpamVisible = function() return loaded.utils.getConfigValue("BlitzManualUIOnDuel") == true and combat.getStatus().duel == true end,
    },
  }
end
Runtime.__contract = { provides = { "setup", "bind", "createAPI" }, requires = {} }
return Runtime
