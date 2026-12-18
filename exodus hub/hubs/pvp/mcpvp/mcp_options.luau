-- [[ mcpoptions ]]
--!optimize 2
local Options = {}
Options.__config = {
  legacy = {
    "MCMaceWindSwap",
    "MCAimStrength",
    "MCAimSide",
    "MCCritJump",
    "MCCombatStartHits",
    "MCCombatStartWindow",
    "MCFreeControls",
    "MCAutoApple",
    "MCAutoAppleBallVisible",
    "MCAutoAppleBallScale",
    "MCAutoAppleBallSquare",
    "MCAutoAppleBallX",
    "MCAutoAppleBallY",
    "MCAutoAppleKeybind",
    "MCCrystalHighRiskRadius",
  },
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
    MCAutoPearl = true,
    MCAutoRefill = true,
    MCAutoTotem = true,
    MCTotemNoInventory = false,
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
    MCAutoPearl = "boolean",
    MCAutoRefill = "boolean",
    MCAutoTotem = "boolean",
    MCTotemNoInventory = "boolean",
  },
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
  autoPearlChaseSeconds = 2.5,
}
function Options.setup() return true end
function Options.migrateConfig(data)
  local changed = false
  for _, key in ipairs({
    "MCMaceWindSwap",
    "MCAimStrength",
    "MCAimSide",
    "MCCritJump",
    "MCCombatStartHits",
    "MCCombatStartWindow",
    "MCFreeControls",
    "MCAdvancedSettings",
    "MCCrystalHighRiskRadius",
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
