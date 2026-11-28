-- [[ mcpoptions ]]
--!optimize 2
local Options = {}
Options.__config = {
  legacy = { "MCAimStrength", "MCCritJump", "MCAutoApple", "MCCombatStartHits", "MCCombatStartWindow" },
  defaults = {
    MCAimLock = true,
    MCAimSide = false,
    MCAimAssist = true,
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
    MCAimLock = "boolean",
    MCAimSide = "boolean",
    MCAimAssist = "boolean",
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
}
Options.tuning = {
  focusRangeBlocks = 5,
  assistRangeBlocks = 6,
  lookAwaySeconds = 12,
  targetRetentionRangeBlocks = 16,
  pearlReengageSeconds = 2,
  pearlRetrySeconds = 3,
  pearlDepartureSeconds = 0.25,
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
  local changed = false
  for _, key in ipairs({
    "MCAimStrength",
    "MCCritJump",
    "MCAutoApple",
    "MCCombatStartHits",
    "MCCombatStartWindow",
    "MCAdvancedSettings",
    "MCAppleBallVisible",
    "MCAppleBallScale",
    "MCAppleBallSquare",
    "MCAppleBallX",
    "MCAppleBallY",
  }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  return changed
end
Options.__contract = { provides = { "setup", "migrateConfig" }, data = { "tuning" }, requires = {} }
return Options
