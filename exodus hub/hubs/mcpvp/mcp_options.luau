-- [[ mcpoptions ]]
--!optimize 2
local Options = {}
Options.__config = {
  legacy = { "MCAimStrength", "MCAimSide", "MCCritJump", "MCCombatStartHits", "MCCombatStartWindow" },
  defaults = {
    MCAimLock = true,
    MCAimAssist = true,
    MCAutoPotion = true,
    MCAutoStrength = true,
    MCAutoSpeed = true,
    MCAutoEscape = true,
    MCAutoApple = false,
    MCAutoCrit = true,
    MCAutoSword = true,
    MCAutoMace = false,
    MCMaceChest = true,
    MCMaceWindSwap = true,
    MCAutoPearl = true,
    MCAutoRefill = true,
    MCAutoTotem = true,
  },
  schema = {
    MCAimLock = "boolean",
    MCAimAssist = "boolean",
    MCAutoPotion = "boolean",
    MCAutoStrength = "boolean",
    MCAutoSpeed = "boolean",
    MCAutoEscape = "boolean",
    MCAutoApple = "boolean",
    MCAutoCrit = "boolean",
    MCAutoSword = "boolean",
    MCAutoMace = "boolean",
    MCMaceChest = "boolean",
    MCMaceWindSwap = "boolean",
    MCAutoPearl = "boolean",
    MCAutoRefill = "boolean",
    MCAutoTotem = "boolean",
  },
}
Options.tuning = {
  focusRangeBlocks = 5,
  assistRangeBlocks = 6,
  lookAwaySeconds = 3,
  attackIdleSeconds = 5,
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
    "MCAimSide",
    "MCCritJump",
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
