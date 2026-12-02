-- [[ deterministic page composition ]]
--!optimize 2
-- @modules uiconfig
local UIConfig = {}
local pages = {}
local miniLocks = {}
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
function UIConfig.configure(definitions, universal, locks)
  miniLocks = copy(locks or {})
  pages = copy(definitions)
  for _, page in ipairs(pages) do
    if page.id == "indeed" then
      page.sections = copy(universal or {})
    end
  end
  UIConfig.pages = pages
end
function UIConfig.getPages(definition)
  definition = definition or {}
  local result, own, host = {}, {}, {}
  for _, page in ipairs(pages) do
    host[page.id] = true
  end
  for _, page in ipairs(definition.pages or {}) do
    assert(not own[page.id] and not host[page.id], "Duplicate game page: " .. tostring(page.id))
    own[page.id] = copy(page)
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
  local byId = {}
  for _, page in ipairs(pages) do
    local value = copy(page)
    result[#result + 1], byId[value.id] = value, value
  end
  for _, addition in ipairs(definition.additions or {}) do
    assert(addition.page == "indeed" and addition.sectionTitle, "Only named universal extensions are supported")
    local page = assert(byId[addition.page], "Unknown extension page")
    local separate = {}
    for _, component in ipairs(copy(addition.components or {})) do
      local owner
      if component.parentKey then
        for _, section in ipairs(page.sections) do
          for _, candidate in ipairs(section.components or {}) do
            if candidate.key == component.parentKey then
              owner = section
              break
            end
          end
          if owner then
            break
          end
        end
      end
      if owner then
        owner.components[#owner.components + 1] = component
      else
        separate[#separate + 1] = component
      end
    end
    if #separate > 0 then
      page.sections[#page.sections + 1] = { title = addition.sectionTitle, column = 1, components = separate }
    end
  end
  -- Each Mini UI owns the same three appearance controls, beside its visibility switch.
  local minis, appearanceKeys = {}, {}
  for _, mini in ipairs(definition.miniBalls or {}) do
    if not mini.panel and mini.visibleKey and mini.scaleKey and mini.squareKey then
      minis[mini.visibleKey] = mini
      appearanceKeys[mini.scaleKey], appearanceKeys[mini.squareKey] = true, true
      if miniLocks[mini.scaleKey] then
        appearanceKeys[miniLocks[mini.scaleKey]] = true
      end
    end
  end
  for _, page in ipairs(result) do
    for _, section in ipairs(page.sections or {}) do
      local components = {}
      for _, component in ipairs(section.components or {}) do
        if not appearanceKeys[component.key] then
          components[#components + 1] = component
          local mini = minis[component.key]
          if mini then
            local function child(kind, title, key)
              return {
                kind = kind,
                title = title,
                key = key,
                parentKey = component.key,
                mobileOnly = mini.mobileOnly ~= false,
                desktopOnly = component.desktopOnly,
                abilityOnly = component.abilityOnly,
                requiresCapability = component.requiresCapability,
              }
            end
            local lock = miniLocks[mini.scaleKey]
            if lock then
              components[#components + 1] = child("toggle", "Fixar posição", lock)
            end
            components[#components + 1] = child("toggle", "Formato quadrado", mini.squareKey)
            local size = child("slider", "Tamanho", mini.scaleKey)
            size.min, size.max, size.increment, size.valueName = 0.5, 2, 0.05, "x"
            components[#components + 1] = size
          end
        end
      end
      section.components = components
    end
  end
  return result
end
function UIConfig.migrateConfig(data)
  local changed = false
  for _, key in ipairs({
    "MiniUISquare",
    "MiniUIRoundDefaultRestored",
    "AntiLagFloorCull",
    "AntiLagRemoveSwordSounds",
    "MiniUISettings",
    "MiniUILocked",
    "MiniUIScale",
  }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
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
    MiniUILocked = "boolean",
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
    MiniUILocked = false,
    CameraSensitivity = 1,
  },
  constraints = { CameraSensitivity = { min = 0, max = 10 } },
}
UIConfig.__contract =
  { access = { methods = { configure = "infrastructure.write" } }, provides = { "configure", "getPages", "migrateConfig" }, data = { "pages" }, requires = {} }
return UIConfig
