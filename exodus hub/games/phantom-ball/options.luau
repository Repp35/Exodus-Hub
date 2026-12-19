-- [[ options ]]
--!optimize 2

-- state
local Options = {}

-- helpers
function Options.migrateConfig(data)
  local changed = false
  if data.AutoSpam == nil and type(data.AutoClash) == "boolean" then
    data.AutoSpam = data.AutoClash
    changed = true
  end
  if data.AutoParryFactor08Applied ~= true then
    data.AutoParryWindowFactor, data.AutoParryFactor08Applied, changed = 0.25, true, true
  elseif tonumber(data.AutoParryWindowFactor) == 0.8 then
    data.AutoParryWindowFactor, changed = 0.25, true
  end
  if data.AutoParryFactor03Applied ~= true then
    if tonumber(data.AutoParryWindowFactor) == 0.25 then
      data.AutoParryWindowFactor = 0.3
    end
    data.AutoParryFactor03Applied, changed = true, true
  end
  if data.ClickMethod == "Game" then
    data.ClickMethod, changed = "Deflect", true
  end
  if data.AutoParryLabFactorApplied ~= true then
    if data.AutoParryWindowFactor == nil or data.AutoParryWindowFactor == 0.3 or data.AutoParryWindowFactor == 0.45 then
      data.AutoParryWindowFactor = 0.4
    end
    data.AutoParryLabFactorApplied, changed = true, true
  end
  for _, key in ipairs({
    "AutoClash",
    "AutoClashActivationMs",
    "AutoClashDeactivationMs",
    "ClashMaxDistance",
    "AutoSpamClashPrediction",
    "AutoSpamPredictionMargin",
    "ClashGrace",
    "ClashMaxAge",
  }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  return changed
end

return Options
