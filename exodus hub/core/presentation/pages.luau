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
local function sectionsOf(page)
  local sections = table.clone(page.sections or {})
  for _, block in ipairs(page.blocks or {}) do
    for _, section in ipairs(block.sections or {}) do
      sections[#sections + 1] = section
    end
  end
  return sections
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
    page.sections[#page.sections + 1] = { title = addition.sectionTitle, column = 1, components = copy(addition.components or {}) }
  end
  local parents, parentOrder, captions, emitted = {}, {}, {}, {}
  local explicitLocks = {}
  for scaleKey, lockKey in pairs(miniLocks) do
    explicitLocks[lockKey] = scaleKey
  end
  for _, page in ipairs(result) do
    for _, section in ipairs(sectionsOf(page)) do
      for _, component in ipairs(section.components or {}) do
        local scaleKey = explicitLocks[component.key]
        if scaleKey then
          emitted[scaleKey] = true
        end
      end
    end
  end
  for _, mini in ipairs(definition.miniBalls or {}) do
    if mini.scaleKey and mini.visibleKey then
      parents[mini.scaleKey] = mini.visibleKey
      parentOrder[#parentOrder + 1] = mini.scaleKey
      captions[mini.scaleKey] = mini.title or mini.label or mini.id
    end
  end
  local function lockControl(key, parentKey, source, title)
    emitted[key] = true
    return {
      kind = "toggle",
      title = title or "Travar posição",
      description = "Fixa a posição sem desativar o botão.",
      key = miniLocks[key],
      parentKey = parentKey,
      parentAction = not parentKey and source.parentAction or nil,
      mobileOnly = source.mobileOnly,
      desktopOnly = source.desktopOnly,
      requiresCapability = source.requiresCapability,
      abilityOnly = source.abilityOnly,
      visibleWhen = source.visibleWhen,
    }
  end
  for _, page in ipairs(result) do
    for _, section in ipairs(sectionsOf(page)) do
      local anchors, scaleControls = {}, {}
      for index, component in ipairs(section.components or {}) do
        scaleControls[component.key or component] = true
        if miniLocks[component.key] and not emitted[component.key] and (component.parentKey or component.parentAction) then
          local last = index
          for nextIndex = index + 1, #section.components do
            local sibling = section.components[nextIndex]
            if sibling.parentKey == component.parentKey and sibling.parentAction == component.parentAction then
              last = nextIndex
            end
          end
          anchors[last] = anchors[last] or {}
          anchors[last][#anchors[last] + 1] = component
        end
      end
      local components = {}
      for index, component in ipairs(section.components or {}) do
        components[#components + 1] = component
        for _, source in ipairs(anchors[index] or {}) do
          if not emitted[source.key] then
            components[#components + 1] = lockControl(source.key, source.parentKey, source)
          end
        end
        for _, key in ipairs(parentOrder) do
          local parentKey = parents[key]
          if component.key == parentKey and miniLocks[key] and not emitted[key] and not scaleControls[key] then
            components[#components + 1] = lockControl(key, parentKey, component)
          end
        end
      end
      section.components = components
    end
  end
  -- Native replacements and Mini UIs without a visibility row still expose
  -- their individual lock through the shared settings group.
  local remaining = {}
  for key in pairs(miniLocks) do
    if not emitted[key] then
      remaining[#remaining + 1] = key
    end
  end
  table.sort(remaining)
  for _, page in ipairs(result) do
    for _, section in ipairs(sectionsOf(page)) do
      for _, component in ipairs(table.clone(section.components or {})) do
        if component.key == "MiniUISettings" then
          for _, key in ipairs(remaining) do
            local caption = captions[key] or key:gsub("Scale$", "")
            section.components[#section.components + 1] = lockControl(key, component.key, component, "Travar " .. caption)
          end
        end
      end
    end
  end
  return result
end
function UIConfig.migrateConfig(data)
  local changed = false
  for _, key in ipairs({ "MiniUISquare", "MiniUIRoundDefaultRestored" }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  return changed
end
UIConfig.pages = pages
UIConfig.__config = {
  schema = {
    InterfaceLanguage = "text",
    MobileNotifications = "boolean",
    DesktopNotifications = "boolean",
    DesktopShortcutNotifications = "boolean",
    CornerNotifications = "boolean",
    ForcePCUI = "boolean",
    MiniUIScale = "miniScale",
    MiniUIsAllowed = "boolean",
    MiniUISettings = "boolean",
    MiniUILocked = "boolean",
    CameraSensitivity = "rate",
    BtnX = "position",
    BtnY = "position",
    PanelX = "position",
    PanelY = "position",
  },
  defaults = {
    InterfaceLanguage = "mixed",
    MobileNotifications = true,
    DesktopNotifications = true,
    DesktopShortcutNotifications = true,
    CornerNotifications = true,
    ForcePCUI = false,
    MiniUIScale = 1,
    MiniUIsAllowed = true,
    MiniUISettings = false,
    MiniUILocked = false,
    CameraSensitivity = 1,
  },
  constraints = { InterfaceLanguage = { choices = { "mixed", "auto", "pt-BR", "en-US" } }, CameraSensitivity = { min = 0, max = 10 } },
}
UIConfig.__contract =
  { access = { methods = { configure = "infrastructure.write" } }, provides = { "configure", "getPages", "migrateConfig" }, data = { "pages" }, requires = {} }
return UIConfig
