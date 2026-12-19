-- [[ options ]]
--!optimize 2

-- state
local Options = {}

-- code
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

-- helpers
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

return Options
