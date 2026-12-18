--!optimize 2
-- Auto retains the 40 CPS baseline; the native client may accept less.
local Rate = {}
function Rate.setup() return true end
function Rate.gap(mode, cps, cpf, ms, tuning, clash, frameDuration)
  if mode == "Auto" then
    return 1 / 40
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
  return math.max(tonumber(tuning.WireInputMinGap) or 0.02, gap)
end
Rate.__contract = { provides = { "setup", "gap" }, requires = {} }
return Rate
