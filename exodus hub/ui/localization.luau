-- [[ localization ]]
--!optimize 2
-- @modules uilocalization

local Locale = {}
local locale = "mixed"
local dictionaries = {}
local changedEvent
local fields = { title = true, description = true, text = true, placeholder = true, label = true, onText = true, offText = true }
function Locale.setup(deps)
  Locale.teardown()
  changedEvent = deps.Events.create("Localization")
  return true
end
function Locale.teardown()
  if changedEvent then
    changedEvent.clear()
  end
  return true
end
function Locale.resolve(preference, systemLocale)
  local value = tostring(preference or "auto"):lower():gsub("_", "-")
  if value == "mixed" then
    return "mixed"
  end
  if value == "auto" then
    value = tostring(systemLocale or "pt-BR"):lower()
  end
  return value:sub(1, 2) == "pt" and "pt-BR" or "en-US"
end
function Locale.configure(preference, catalogs)
  local service = game:GetService("LocalizationService")
  local ok, system = pcall(function() return service.RobloxLocaleId end)
  local nextLocale = Locale.resolve(preference, ok and system or nil)
  local nextDictionaries = {}
  for _, catalog in ipairs(catalogs or {}) do
    for language, entries in pairs(catalog) do
      nextDictionaries[language] = nextDictionaries[language] or {}
      for key, value in pairs(entries) do
        assert(type(key) == "string" and type(value) == "string", "Invalid translation entry")
        nextDictionaries[language][key] = value
      end
    end
  end
  local changed = locale ~= nextLocale
  locale, dictionaries = nextLocale, nextDictionaries
  if changed then
    changedEvent.emit()
  end
  return locale
end
function Locale.getLocale() return locale end
function Locale.translate(value, description)
  if type(value) ~= "string" then
    return value
  end
  local language = locale == "mixed" and description and "pt-BR" or locale
  return (dictionaries[language] or {})[value] or value
end
function Locale.localize(value)
  local seen = {}
  local function copy(item)
    if type(item) ~= "table" or typeof(item) == "EnumItem" then
      return item
    end
    if seen[item] then
      return seen[item]
    end
    local result = {}
    seen[item] = result
    for key, child in pairs(item) do
      result[key] = fields[key] and type(child) == "string" and Locale.translate(child, key == "description") or copy(child)
    end
    return result
  end
  return copy(value)
end
function Locale.observe(callback) return changedEvent.connect(callback) end
Locale.__contract = {
  access = {
    methods = { configure = "infrastructure.write", resolve = "ui.use", getLocale = "ui.use", translate = "ui.use", localize = "ui.use", observe = "ui.use" },
  },
  provides = { "setup", "teardown", "resolve", "configure", "getLocale", "translate", "localize", "observe" },
  requires = { Events = "events" },
  requiresMethods = { Events = { "create" } },
}
return Locale
