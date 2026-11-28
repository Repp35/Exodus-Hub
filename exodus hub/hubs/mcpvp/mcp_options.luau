-- [[ mcpoptions ]]
--!optimize 2
local Options = {}
Options.__config = {
  legacy = { "MCAimStrength" },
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
    MCCritJump = true,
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
    MCCritJump = "boolean",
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
  if data.MCAimStrength == nil then
    return false
  end
  data.MCAimStrength = nil
  return true
end
Options.__contract = { provides = { "setup", "migrateConfig" }, data = { "tuning" }, requires = {} }
return Options
