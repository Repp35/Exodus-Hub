-- [[ spam ]]
--!optimize 2

-- state
local Spam = {}

-- helpers
function Spam.gap(mode, cps, cpf, ms, tuning, clash, frameDuration)
  local nativeGap = clash and (tonumber(tuning.ClashTapGap) or 0.035) or (tonumber(tuning.InputMinGap) or 1 / 15)
  if mode == "Auto" then
    return nativeGap + 0.0001
  end
  local value, gap
  if mode == "CPS" then
    value = tonumber(cps)
    gap = value and value > 0 and 1 / value
  elseif mode == "CPF" then
    value = tonumber(cpf)
    gap = value and value > 0 and (frameDuration or 1 / 60) / value
  elseif mode == "MS" then
    value = tonumber(ms)
    gap = value and value > 0 and value / 1000
  end
  if not gap or gap ~= gap or gap == math.huge then
    return math.huge
  end
  return math.max(nativeGap + 0.0001, tonumber(tuning.WireInputMinGap) or 0.02, gap)
end

-- manual
function Spam.create(utils)
  local instance = {}
  function instance.setManualSpamActive(value)
    return utils and utils.setConfig({ BlitzSpam = value == true }) or false
  end
  function instance.isManualSpamActive()
    return utils and utils.getConfigValue("BlitzSpam") == true or false
  end
  return instance
end

-- module
return Spam
