-- [[ mcpoptions ]]
--!optimize 2
local Options = {}
Options.__config = {
  legacy = { "MCAimStrength", "MCCritJump" },
  defaults = {
    MCAimLock = true,
    MCAimSide = false,
    MCAimAssist = true,
    MCAutoPotion = true,
    MCAutoStrength = true,
    MCAutoSpeed = true,
    MCAutoEscape = true,
    MCAutoApple = false,
    MCAutoCrit = true,
    MCCombatStartHits = 2,
    MCCombatStartWindow = 1.5,
    MCAutoSword = true,
    MCAutoPearl = true,
    MCAutoRefill = true,
    MCAutoTotem = true,
  },
  constraints = {
    MCCombatStartHits = { min = 2, max = 5, choices = { 2, 3, 4, 5 } },
    MCCombatStartWindow = { min = 0.5, max = 3 },
  },
  schema = {
    MCAimLock = "boolean",
    MCAimSide = "boolean",
    MCAimAssist = "boolean",
    MCAutoPotion = "boolean",
    MCAutoStrength = "boolean",
    MCAutoSpeed = "boolean",
    MCAutoEscape = "boolean",
    MCAutoApple = "boolean",
    MCAutoCrit = "boolean",
    MCCombatStartHits = "rate",
    MCCombatStartWindow = "rate",
    MCAutoSword = "boolean",
    MCAutoPearl = "boolean",
    MCAutoRefill = "boolean",
    MCAutoTotem = "boolean",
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
function Options.setup() return true end
function Options.migrateConfig(data)
  local changed = data.MCAimStrength ~= nil or data.MCCritJump ~= nil
  data.MCAimStrength, data.MCCritJump = nil, nil
  return changed
end
Options.__contract = { provides = { "setup", "migrateConfig" }, data = { "tuning" }, requires = {} }
return Options
