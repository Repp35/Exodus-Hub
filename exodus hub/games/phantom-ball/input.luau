-- [[ input ]]
--!optimize 2

-- state
local Input = {}
local values = { manual = false, automatic = false, dynamic = false }
local changed

-- helpers
local function set(key, value)
  value = value == true
  if values[key] == value then
    return false
  end
  values[key] = value
  changed.emit()
  return true
end
function Input.setup(api)
  local deps = api.import("games/phantom-ball/deps").build(api)
  changed = deps.Events.create("Phantom.Input", deps.Utils.recordError)
  return true
end
function Input.teardown()
  for key in pairs(values) do
    values[key] = false
  end
  if changed then
    changed.clear()
  end
  return true
end
function Input.isManualSpamActive()
  return values.manual
end
function Input.isAutoSpamActive()
  return values.automatic
end
function Input.isDynamicSpamActive()
  return values.dynamic
end
function Input.isSpamActive()
  return values.manual or values.automatic or values.dynamic
end
function Input.setManualSpamActive(value)
  return set("manual", value)
end
function Input.setAutoSpamActive(value)
  return set("automatic", value)
end
function Input.setDynamicSpamActive(value)
  return set("dynamic", value)
end
function Input.stopAllSpam()
  local didChange = Input.isSpamActive()
  for key in pairs(values) do
    values[key] = false
  end
  if didChange then
    changed.emit()
  end
  return true
end
function Input.observeSpam(callback)
  return changed.connect(callback)
end
function Input.normalizeSpamRate(value, fallback)
  local number = tonumber(value) or tonumber(fallback) or 0
  return number == number and number < math.huge and math.max(0, number) or 0
end

return Input
