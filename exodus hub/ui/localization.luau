-- [[ ui/localization: mixed/pt-BR/en-US dictionaries over declarations ]]
--!optimize 2
--
-- configure(preference, catalogs): preference is a config value
-- ("mixed" | "auto" | "pt-BR" | "en-US"); catalogs is a list of
-- { ["pt-BR"] = { [source] = translation }, ["en-US"] = { ... } }.
-- "mixed" keeps titles as authored and translates descriptions to pt-BR
-- (the hub's authored mix). localize(declaration) deep-copies a declaration
-- translating title/description/text/placeholder/label/onText/offText.
-- observe(fn) fires when the effective locale changes (window rebuilds).

local Locale = {}
local locale = "mixed"
local dictionaries = {}
local listeners = {}
local fields = { title = true, description = true, text = true, placeholder = true, label = true, onText = true, offText = true }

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
  local ok, system = pcall(function()
    return service.RobloxLocaleId
  end)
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
    for listener in pairs(listeners) do
      listener(locale)
    end
  end
  return locale
end

function Locale.getLocale()
  return locale
end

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

function Locale.observe(callback)
  listeners[callback] = true
  local subscription = { Connected = true }
  function subscription:Disconnect()
    if self.Connected then
      self.Connected = false
      listeners[callback] = nil
    end
  end
  return subscription
end

return Locale
