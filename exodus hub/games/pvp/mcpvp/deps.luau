-- [[ games/pvp/mcpvp/deps ]]
--!optimize 2
-- Monta, a partir da api pública, o objeto de dependências que os módulos do
-- MCPvP esperam (nomes antigos). Utils/Lifetime/Options são adaptadores
-- locais; o resto são os módulos irmãos importados por id.
local Deps = {}
local NAMES = {
  Actions = "action",
  Aim = "aim",
  Apple = "apple",
  AttackClock = "attackclock",
  Ballistics = "ballistics",
  Bridge = "bridge",
  Combat = "combat",
  Controls = "controls",
  Cycle = "itemcycle",
  Geometry = "geometry",
  Input = "input",
  Inventory = "inventory",
  Layouts = "layouts",
  Mace = "mace",
  Melee = "melee",
  Mining = "mining",
  Motion = "motion",
  Native = "native",
  Navigator = "pursuit",
  Organizer = "organizer",
  Pearl = "auto_pearl",
  Prediction = "motion",
  Shield = "shield",
  Spear = "spear",
  Supplies = "supplies",
  Survival = "survival",
  Target = "target",
  Units = "units",
  World = "world",
}
function Deps.build(api)
  local Runtime = api.import("universal/runtime")
  local deps = {}
  for name, file in pairs(NAMES) do
    deps[name] = api.import("games/pvp/mcpvp/" .. file)
  end
  deps.Utils = {
    getConfigValue = function(key)
      return api.config.get(key)
    end,
    getLocalPlayer = function()
      return api.player
    end,
    getWorkspace = function()
      return game:GetService("Workspace")
    end,
    isActive = function()
      return api.isActive()
    end,
    recordError = function(scope, message)
      api.log(scope, message)
    end,
  }
  deps.Lifetime = {
    scope = function()
      return Runtime.childScope(api.scope)
    end,
  }
  local gameOptions = api.import("games/pvp/mcpvp/options")
  deps.Options = {
    tuning = gameOptions.tuning,
    get = function(key)
      return api.config.get(key)
    end,
    isEnabled = function(key)
      return api.config.get(key) == true
    end,
    observe = function(keys, callback)
      return Runtime.observe(api, keys, callback)
    end,
  }
  deps.Noclip = api.import("universal/noclip")
  return deps
end
return Deps
