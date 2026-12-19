-- [[ structure ]]
--!optimize 2

-- state
local Structure = {}

-- copy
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
Structure.copy = copy

-- sections
local function sectionsOf(page)
  local sections = table.clone(page.sections or {})
  for _, block in ipairs(page.blocks or {}) do
    for _, section in ipairs(block.sections or {}) do
      sections[#sections + 1] = section
    end
  end
  return sections
end
Structure.sectionsOf = sectionsOf

-- identity
local function identityOf(component)
  local identity = component.key
    or component.kind == "group" and component.id and "group:" .. component.id
    or type(component.action) == "string" and "action:" .. component.action
    or component.id and "group:" .. component.id
  return identity or nil
end
local function parentIdentityOf(component)
  local parent = component.parentKey or component.parentId and "group:" .. component.parentId or component.parentAction and "action:" .. component.parentAction
  return parent or nil
end
Structure.identityOf = identityOf
Structure.parentIdentityOf = parentIdentityOf

-- entries
local function pageEntries(page)
  local entries = {}
  for _, section in ipairs(sectionsOf(page)) do
    local function walk(components, inlineParent, topIndex)
      for index, component in ipairs(components or {}) do
        local explicitParent = parentIdentityOf(component)
        local entry = {
          component = component,
          section = section,
          topIndex = topIndex or index,
          inlineParent = inlineParent,
          identity = identityOf(component),
          parentIdentity = explicitParent or inlineParent and inlineParent.identity or nil,
          order = #entries + 1,
        }
        entries[#entries + 1] = entry
        if component.children then
          walk(component.children, entry, entry.topIndex)
        end
      end
    end
    walk(section.components, nil, nil)
  end
  local byIdentity = {}
  for _, entry in ipairs(entries) do
    if entry.identity and not byIdentity[entry.identity] then
      byIdentity[entry.identity] = entry
    end
  end
  for _, entry in ipairs(entries) do
    if entry.parentIdentity then
      entry.parent = byIdentity[entry.parentIdentity]
    end
  end
  return entries
end
local function isDescendant(entry, owner)
  local current = entry.parent
  while current do
    if current == owner then
      return true
    end
    current = current.parent
  end
  return false
end
local function lastDescendantSlot(entries, owner)
  local last = owner
  for _, entry in ipairs(entries) do
    if entry.order > last.order and isDescendant(entry, owner) then
      last = entry
    end
  end
  while last.inlineParent do
    last = last.inlineParent
  end
  return last
end
Structure.pageEntries = pageEntries
Structure.lastDescendantSlot = lastDescendantSlot

return Structure
