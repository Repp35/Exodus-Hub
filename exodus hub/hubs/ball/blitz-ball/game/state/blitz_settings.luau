--!optimize 2
-- Shared Blitz configuration snapshot; changes have one application route.
local Settings = {}
function Settings.setup() return true end
function Settings.create(scope, utils)
  local current = {}
  local keys = {
    AP = "BlitzAutoParry",
    AutoSpam = "BlitzAutoSpam",
    Spam = "BlitzSpam",
  }
  local function refresh()
    for name, key in pairs(keys) do
      current[name] = utils.getConfigValue(key) == true
    end
    current.rateMode = utils.getConfigValue("BlitzSpamRateMode")
    current.cps = utils.getConfigValue("BlitzCPS")
    current.cpf = utils.getConfigValue("BlitzCPF")
    current.ms = utils.getConfigValue("BlitzMS")
    current.duelPanel = utils.getConfigValue("BlitzManualUIOnDuel") == true
    current.distanceInfo = utils.getConfigValue("BlitzClashDistanceVisible") == true
  end
  refresh()
  scope.add(utils.observeConfig(refresh))
  return current
end
Settings.__contract = { provides = { "setup", "create" }, requires = {} }
return Settings
