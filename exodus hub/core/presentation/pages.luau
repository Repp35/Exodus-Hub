-- [[ deterministic page composition ]]
--!optimize 2
-- @modules uiconfig
local UIConfig = {}
local pages = {}
local fragments = {}
local function copy(value)
  if type(value) ~= "table" then
    return value
  end
  local result = {}
  for key, item in pairs(value) do
    result[key] = copy(item)
  end
  return result
end
function UIConfig.configure(definitions, universal, shared)
  pages = copy(definitions)
  fragments = copy(shared or {})
  for _, page in ipairs(pages) do
    if page.id == "indeed" then
      page.sections = copy(universal or {})
    end
  end
  UIConfig.pages = pages
end
function UIConfig.getPages(definition)
  definition = definition or {}
  local result, own, host, byId = {}, {}, {}, {}
  local requestedShared = {}
  for _, shared in ipairs(definition.sharedSections or {}) do
    requestedShared[shared.id] = true
  end
  for _, page in ipairs(pages) do
    host[page.id] = true
  end
  for _, page in ipairs(definition.pages or {}) do
    assert(not own[page.id] and not host[page.id], "Duplicate game page: " .. tostring(page.id))
    own[page.id] = copy(page)
    byId[page.id] = own[page.id]
  end
  for _, id in ipairs(definition.pageOrder or {}) do
    assert(own[id], "Unknown or repeated game page: " .. tostring(id))
    result[#result + 1], own[id] = own[id], nil
  end
  for _, page in ipairs(definition.pages or {}) do
    if own[page.id] then
      result[#result + 1], own[page.id] = own[page.id], nil
    end
  end
  for _, page in ipairs(pages) do
    local value = copy(page)
    result[#result + 1], byId[value.id] = value, value
  end
  if fragments.esp and not requestedShared.esp then
    local universalPage = assert(byId.indeed, "Universal page is unavailable")
    universalPage.sections = universalPage.sections or {}
    universalPage.sections[#universalPage.sections + 1] = copy(fragments.esp)
  end
  for _, addition in ipairs(definition.additions or {}) do
    assert(addition.page == "indeed" and addition.sectionTitle, "Only named universal extensions are supported")
    local page = assert(byId[addition.page], "Unknown extension page")
    page.sections[#page.sections + 1] = { title = addition.sectionTitle, column = 2, components = copy(addition.components or {}) }
  end
  for _, shared in ipairs(definition.sharedSections or {}) do
    assert(type(shared) == "table" and type(shared.id) == "string", "Invalid shared UI fragment")
    local fragment = assert(fragments[shared.id], "Unknown shared UI fragment: " .. shared.id)
    local page = assert(byId[shared.page or "indeed"], "Unknown shared UI page")
    local section = copy(fragment)
    section.title = shared.title or section.title
    if shared.parentKey and type(section.components) == "table" then
      for _, component in ipairs(section.components) do
        if component.key == section.rootKey then
          component.parentKey = shared.parentKey
        end
      end
    end
    page.sections[#page.sections + 1] = section
  end
  return result
end
function UIConfig.migrateConfig(data)
  local changed = false
  for _, key in ipairs({ "MiniUISquare", "MiniUIRoundDefaultRestored", "AntiLagFloorCull", "AntiLagRemoveSwordSounds" }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  local migration = {
    ESPEnabled = "UniversalESPEnabled",
    ESPShowIdentity = "UniversalESPShowDisplayName",
    ESPShowUsername = "UniversalESPShowUsername",
    ESPShowSelf = "UniversalESPShowSelf",
    ESPShowDistance = "UniversalESPShowDistance",
  }
  for oldKey, newKey in pairs(migration) do
    if data[oldKey] ~= nil and data[newKey] == nil then
      data[newKey], changed = data[oldKey], true
    end
  end
  return changed
end
UIConfig.pages = pages
UIConfig.__config = {
  schema = {
    MobileNotifications = "boolean",
    DesktopNotifications = "boolean",
    DesktopShortcutNotifications = "boolean",
    CornerNotifications = "boolean",
    ForcePCUI = "boolean",
    MiniUIScale = "miniScale",
    CameraSensitivity = "rate",
    BtnX = "position",
    BtnY = "position",
    PanelX = "position",
    PanelY = "position",
  },
  defaults = {
    MobileNotifications = true,
    DesktopNotifications = true,
    DesktopShortcutNotifications = true,
    CornerNotifications = true,
    ForcePCUI = false,
    MiniUIScale = 1,
    CameraSensitivity = 1,
  },
  constraints = { CameraSensitivity = { min = 0, max = 10 } },
}
UIConfig.__contract =
  { access = { methods = { configure = "infrastructure.write" } }, provides = { "configure", "getPages", "migrateConfig" }, data = { "pages" }, requires = {} }
return UIConfig
