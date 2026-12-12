-- [[ Phantom Ball input activation state ]]
--!optimize 2
local InputState = {}
local values = { manual = false, automatic = false, dynamic = false }
local changed
local function set(key, value)
  value = value == true
  if values[key] == value then
    return false
  end
  values[key] = value
  changed.emit()
  return true
end
function InputState.setup(deps)
  changed = deps.Events.create("Phantom.InputState", deps.Utils.recordError)
  return true
end
function InputState.teardown()
  for key in pairs(values) do
    values[key] = false
  end
  if changed then
    changed.clear()
  end
  return true
end
function InputState.isManualSpamActive() return values.manual end
function InputState.isAutoSpamActive() return values.automatic end
function InputState.isDynamicSpamActive() return values.dynamic end
function InputState.isSpamActive() return values.manual or values.automatic or values.dynamic end
function InputState.setManualSpamActive(value) return set("manual", value) end
function InputState.setAutoSpamActive(value) return set("automatic", value) end
function InputState.setDynamicSpamActive(value) return set("dynamic", value) end
function InputState.stopAllSpam()
  local didChange = InputState.isSpamActive()
  for key in pairs(values) do
    values[key] = false
  end
  if didChange then
    changed.emit()
  end
  return true
end
function InputState.observeSpam(callback) return changed.connect(callback) end
function InputState.normalizeSpamRate(value, fallback)
  local number = tonumber(value) or tonumber(fallback) or 0
  return number == number and number < math.huge and math.max(0, number) or 0
end
InputState.__contract = {
  access = {
    default = "internal.read",
    methods = {
      setManualSpamActive = "manual.input.write",
      setAutoSpamActive = "combat.runtime",
      setDynamicSpamActive = "combat.runtime",
      stopAllSpam = "input.stop",
    },
  },
  provides = {
    "setup",
    "teardown",
    "isManualSpamActive",
    "isAutoSpamActive",
    "isDynamicSpamActive",
    "isSpamActive",
    "setManualSpamActive",
    "setAutoSpamActive",
    "setDynamicSpamActive",
    "stopAllSpam",
    "observeSpam",
    "normalizeSpamRate",
  },
  requires = { Events = "events", Utils = "utils" },
  requiresMethods = { Events = { "create" }, Utils = { "recordError" } },
}
return InputState
