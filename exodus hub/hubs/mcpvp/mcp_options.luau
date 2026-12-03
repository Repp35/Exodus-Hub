-- [[ mcpoptions ]]
--!optimize 2
local Options = {}
Options.__config = {
  legacy = { "MCAimStrength", "MCAimSide", "MCCritJump", "MCCombatStartHits", "MCCombatStartWindow", "MCFreeControls", "MCAutoApple", "MCAutoAppleBallVisible", "MCAutoAppleBallScale", "MCAutoAppleBallSquare", "MCAutoAppleBallX", "MCAutoAppleBallY", "MCAutoAppleKeybind" },
  defaults = {
    MCAimLock = true,
    MCAimAssist = true,
    MCAutoPotion = true,
    MCAutoStrength = true,
    MCAutoSpeed = true,
    MCAutoEscape = true,
    MCAutoCrit = true,
    MCAutoSword = true,
    MCAutoMace = false,
    MCMaceWindSwap = true,
    MCAutoPearl = true,
    MCCrystalHighRiskRadius = 3,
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
    MCAutoCrit = "boolean",
    MCAutoSword = "boolean",
    MCAutoMace = "boolean",
    MCMaceWindSwap = "boolean",
    MCAutoPearl = "boolean",
    MCCrystalHighRiskRadius = "rate",
    MCAutoRefill = "boolean",
    MCAutoTotem = "boolean",
  },
}
Options.__config.constraints = {
  MCCrystalHighRiskRadius = { min = 1, max = 6 },
}
Options.tuning = {
  focusRangeBlocks = 5,
  assistRangeBlocks = 24,
  lookAwaySeconds = 3,
  attackIdleSeconds = 5,
  retaliationSeconds = 2.5,
  pursuitResumeSeconds = 3,
  pursuitScreenMargin = 0.15,
  pearlLandingRadiusBlocks = 1.25,
  pearlMaxFlight = 3,
  pursuitMaxFlight = 3,
  autoPearlMaxFlight = 1.5,
  autoPearlDecisionSeconds = 0.2,
  autoPearlChaseSeconds = 2.5,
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
    "MCFreeControls",
    "MCAdvancedSettings",
    "MCAutoApple",
    "MCAutoAppleBallVisible",
    "MCAutoAppleBallScale",
    "MCAutoAppleBallSquare",
    "MCAutoAppleBallX",
    "MCAutoAppleBallY",
    "MCAutoAppleKeybind",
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
