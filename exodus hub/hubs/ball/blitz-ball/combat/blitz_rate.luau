--!optimize 2
-- Schedule accepted presses against the native input and clash tap gaps.
local Rate = {}
function Rate.setup() return true end
function Rate.gap(mode, cps, cpf, ms, tuning, clash, frameDuration)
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
Rate.__contract = { provides = { "setup", "gap" }, requires = {} }
return Rate
