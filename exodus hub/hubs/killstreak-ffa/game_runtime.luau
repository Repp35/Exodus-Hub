--!optimize 2
local Runtime = {}
function Runtime.setup() return true end
function Runtime.bind() return { mode = "killstreak-ffa" } end
function Runtime.createAPI(loaded)
  return {
    getUIConfig = function() return loaded.gameui.definition end,
    resetState = loaded.ffaattack.reset,
    controls = { onStopPvP = loaded.ffaattack.stopPvP },
  }
end
Runtime.__contract = { provides = { "setup", "bind", "createAPI" }, requires = {} }
return Runtime
