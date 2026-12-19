-- [[ compose ]]
--!optimize 2

-- state
local Structure = import("core/compose/structure")
local Minis = import("core/compose/minis")
local Tree = import("core/compose/tree")
local SystemPages = import("core/pages/system_pages")
local Compose = {}

-- compose
function Compose.compose(gameOwner, universalOwner, systemApi)
  local yieldWork = systemApi and systemApi.yieldWork or function() end
  local pages, minis = {}, {}
  local function annotate(value, api)
    if type(value) == "table" then
      value.api = api
    end
    return value
  end
  local function collectMinis(declaration, api)
    for _, mini in ipairs(declaration.minis or declaration.miniBalls or {}) do
      minis[#minis + 1] = annotate(Minis.deriveKeys(Structure.copy(mini)), api)
    end
  end
  local universalSections, additions, universalPages = {}, {}, {}
  if universalOwner then
    local declaration, api = universalOwner.declaration, universalOwner.api
    collectMinis(declaration, api)
    for _, section in ipairs(declaration.sections or {}) do
      universalSections[#universalSections + 1] = annotate(Structure.copy(section), api)
    end
    for _, page in ipairs(declaration.pages or {}) do
      if page.id == "indeed" then
        for _, section in ipairs(page.sections or {}) do
          universalSections[#universalSections + 1] = annotate(Structure.copy(section), api)
        end
      else
        universalPages[#universalPages + 1] = annotate(Structure.copy(page), api)
      end
    end
  end
  if gameOwner then
    local declaration = gameOwner.declaration
    collectMinis(declaration, gameOwner.api)
    local gamePages = {}
    for _, page in ipairs(declaration.pages or {}) do
      gamePages[#gamePages + 1] = annotate(Structure.copy(page), gameOwner.api)
    end
    for index = #gamePages, 1, -1 do
      table.insert(pages, 1, gamePages[index])
    end
    for _, section in ipairs(declaration.sections or {}) do
      additions[#additions + 1] = annotate(Structure.copy(section), gameOwner.api)
    end
    for _, addition in ipairs(declaration.additions or {}) do
      assert(addition.page == nil or addition.page == "indeed", "Only universal extensions are supported")
      additions[#additions + 1] =
        annotate({ title = addition.sectionTitle or addition.title, column = 1, components = Structure.copy(addition.components or {}) }, gameOwner.api)
    end
  end

  -- pages
  local seen = {}
  for _, page in ipairs(pages) do
    assert(page.id and not seen[page.id], "Duplicate page: " .. tostring(page.id))
    seen[page.id] = true
  end
  for _, page in ipairs(SystemPages.system.pages) do
    assert(not seen[page.id], "Duplicate page: " .. tostring(page.id))
    seen[page.id] = true
    local composed = annotate(Structure.copy(page), systemApi)
    if composed.id == "indeed" then
      composed.sections = universalSections
      for _, section in ipairs(additions) do
        composed.sections[#composed.sections + 1] = section
      end
    end
    pages[#pages + 1] = composed
    if composed.id == "indeed" then
      for _, page in ipairs(universalPages) do
        pages[#pages + 1] = page
      end
    end
  end
  local function annotateComponents(components, api)
    for _, component in ipairs(components or {}) do
      component.api = component.api or api
      annotateComponents(component.children, component.api)
      annotateComponents(component.with, component.api)
    end
  end
  for _, page in ipairs(pages) do
    for _, section in ipairs(Structure.sectionsOf(page)) do
      section.api = section.api or page.api
      annotateComponents(section.components, section.api)
    end
  end
  yieldWork()
  Minis.addGroups(pages, minis)
  yieldWork()
  Minis.addLocks(pages, minis)
  yieldWork()
  local tree = Tree.build(pages)
  return pages, minis, tree
end

return Compose
