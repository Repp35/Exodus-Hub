-- [[ mcpoptions ]]
--!optimize 2
local Options = {}
local read, utils
Options.__config = {
  legacy = { "MCAimStrength", "MCAimLock", "MCAimAssist" },
  defaults = {
    MCSwordAimMode = "lock",
    MCSwordAimStrength = 1,
    MCSwordFocus = 5,
    MCSwordAssistRange = 6,
    MCSwordForget = 3,
    MCAutoPotion = true,
    MCAutoStrength = true,
    MCAutoSpeed = true,
    MCAutoEscape = true,
    MCAutoCrit = true,
    MCAutoSword = true,
    MCAutoPearl = true,
    MCAutoRefill = true,
    MCAutoTotem = true,
  },
  schema = {
    MCSwordAimMode = "text",
    MCSwordAimStrength = "rate",
    MCSwordFocus = "rate",
    MCSwordAssistRange = "rate",
    MCSwordForget = "rate",
    MCAutoPotion = "boolean",
    MCAutoStrength = "boolean",
    MCAutoSpeed = "boolean",
    MCAutoEscape = "boolean",
    MCAutoCrit = "boolean",
    MCAutoSword = "boolean",
    MCAutoPearl = "boolean",
    MCAutoRefill = "boolean",
    MCAutoTotem = "boolean",
  },
  constraints = {
    MCSwordAimMode = { choices = { "none", "assist", "lock" } },
    MCSwordAimStrength = { min = 0.2, max = 2 },
    MCSwordFocus = { min = 3, max = 12 },
    MCSwordAssistRange = { min = 3, max = 12 },
    MCSwordForget = { min = 0.5, max = 5 },
  },
}
Options.tuning = {
  focusRangeBlocks = 5,
  assistRangeBlocks = 6,
  lookAwaySeconds = 3,
  retaliationSeconds = 2.5,
  pursuitResumeSeconds = 3,
  pursuitScreenMargin = 0.15,
  pearlTargetHeightBlocks = 2,
  pearlLandingRadiusBlocks = 1.25,
  pearlMaxFlight = 6,
  pearlLobRangeBlocks = 32,
  pearlLowPitchDegrees = 8,
}
function Options.teardown()
  read, utils = nil, nil
end
function Options.setup(deps)
  read, utils = deps.Read, deps.Utils
  return true
end
function Options.cycleAim()
  local modes = { "none", "assist", "lock" }
  local index = table.find(modes, read.get("MCSwordAimMode")) or 1
  return utils.setConfig({ MCSwordAimMode = modes[index % #modes + 1] })
end
function Options.migrateConfig(data)
  local changed = false
  if data.MCAimLock ~= nil or data.MCAimAssist ~= nil then
    data.MCSwordAimMode = data.MCSwordAimMode or (data.MCAimLock and "lock" or data.MCAimAssist and "assist" or "none")
    data.MCAimLock, data.MCAimAssist = nil, nil
    changed = true
  end
  if data.MCAimStrength ~= nil then
    data.MCAimStrength = nil
    changed = true
  end
  return changed
end
Options.__contract = {
  provides = { "setup", "teardown", "migrateConfig", "cycleAim" },
  data = { "tuning" },
  requires = { Read = "options", Utils = "utils" },
  requiresMethods = { Read = { "get" }, Utils = { "setConfig" } },
}
return Options
