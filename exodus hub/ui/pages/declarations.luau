-- [[ declarations ]]
--!optimize 2

-- state
local Kit = import("ui/kit/kit")
local Declarations = {}

-- keys
local function actionKey(action)
  return "action:" .. action
end
local function groupKey(id)
  return "group:" .. id
end
local function identity(definition)
  return definition.key
    or definition.kind == "group" and groupKey(definition.id)
    or type(definition.action) == "string" and actionKey(definition.action)
    or definition.id and groupKey(definition.id)
end
local function parentKeyOf(definition)
  return definition.parentKey or definition.parentId and groupKey(definition.parentId) or definition.parentAction and actionKey(definition.parentAction)
end
local function flatten(components, pageId, path)
  local result = {}
  for index, source in ipairs(components or {}) do
    local definition = table.clone(source)
    local children = definition.children
    definition.children = nil
    result[#result + 1] = definition
    if children and #children > 0 then
      if not identity(definition) then
        definition.id = pageId .. ":" .. path .. "." .. index
      end
      local parent = identity(definition)
      for _, child in ipairs(flatten(children, pageId, path .. "." .. index)) do
        if not parentKeyOf(child) then
          child.parentKey = parent
        end
        result[#result + 1] = child
      end
    end
  end
  return result
end
local function pageBlocks(page)
  local result = {}
  if not page.blocks or #(page.sections or {}) > 0 then
    result[1] = page
  end
  for _, block in ipairs(page.blocks or {}) do
    result[#result + 1] = block
  end
  return result
end

-- validation
local WITH_PART_FORBIDDEN = {
  children = true,
  with = true,
  parentKey = true,
  parentId = true,
  parentAction = true,
  under = true,
  sectionChild = true,
  mobileOnly = true,
  desktopOnly = true,
  visibleWhen = true,
  description = true,
}
local WITH_SHORTCUT_PART_KINDS = { toggle = true, checkbox = true, button = true, click = true, keybind = true }
local function validateLocked(definition, pageId)
  assert(definition.locked == nil or type(definition.locked) == "boolean", "locked must be a boolean in " .. pageId)
  assert(definition.lockedChildren == nil or type(definition.lockedChildren) == "boolean", "lockedChildren must be a boolean in " .. pageId)
  assert(definition.lockedChildren ~= true or definition.locked == true, "lockedChildren requires locked = true in " .. pageId)
end
local function validateWith(definition, pageId, pageKeys)
  if definition.with == nil then
    return
  end
  assert(Kit.WITH_HOST_KINDS[definition.kind], "Component kind cannot host `with` parts: " .. tostring(definition.kind) .. " in " .. pageId)
  assert(type(definition.with) == "table" and #definition.with >= 1 and #definition.with <= 3, "`with` needs 1-3 parts in " .. pageId)
  local count = 0
  for _ in pairs(definition.with) do
    count += 1
  end
  assert(count == #definition.with, "`with` must be a plain list of parts in " .. pageId)
  for _, part in ipairs(definition.with) do
    assert(type(part) == "table", "`with` part must be a table in " .. pageId)
    assert(Kit.WITH_PART_KINDS[part.kind], "Invalid joined `with` part kind: " .. tostring(part.kind) .. " in " .. pageId)
    validateLocked(part, pageId)
    for field in pairs(WITH_PART_FORBIDDEN) do
      assert(part[field] == nil, "`with` part cannot declare " .. field .. " in " .. pageId)
    end
    assert(
      part.shortcutKey == nil or WITH_SHORTCUT_PART_KINDS[part.kind],
      "shortcutKey is not allowed on a " .. tostring(part.kind) .. " `with` part in " .. pageId
    )
    if part.key ~= nil then
      assert(type(part.key) == "string" and part.key ~= "", "`with` part key must be a non-empty string in " .. pageId)
      assert(
        part.key ~= definition.key and part.key ~= definition.shortcutKey and part.key ~= part.shortcutKey,
        "Duplicate `with` part key in " .. pageId .. ": " .. part.key
      )
      assert(not pageKeys[part.key], "Duplicate UI key/action in " .. pageId .. ": " .. part.key)
      pageKeys[part.key] = true
    end
  end
end

-- validate
function Declarations.validate(definitions, kit)
  assert(type(definitions) == "table" and #definitions > 0, "UI pages must be a non-empty ordered list")
  local ids, normal = {}, 0
  for _, page in ipairs(definitions) do
    assert(type(page.id) == "string" and page.id ~= "" and not ids[page.id], "UI page id must be unique")
    assert(type(page.title) == "string", "UI page requires a title: " .. page.id)
    assert(type(page.sections) == "table" or type(page.blocks) == "table", "UI page requires sections or blocks: " .. page.id)
    assert(page.transition == nil or page.transition == "top", "UI page transition must be \"top\": " .. page.id)
    ids[page.id] = true
    if not page.utility then
      normal += 1
    end
    local pageKeys = {}
    for _, block in ipairs(pageBlocks(page)) do
      assert(block == page or block.blocks == nil, "Page blocks cannot contain nested blocks")
      assert(type(block.title) == "string", "Page block requires a title: " .. page.id)
      assert((block.columns or 1) == 1 or (block.columns or 1) == 2, "UI block columns must be 1 or 2: " .. page.id)
      assert(type(block.sections) == "table", "Page block requires sections")
      local keys, parents, groups, childCounts = {}, {}, {}, {}
      for _, section in ipairs(block.sections) do
        assert((section.column or 1) >= 1 and (section.column or 1) <= (block.columns or 1), "Invalid column in " .. page.id)
        for _, definition in ipairs(flatten(section.components, page.id, "s")) do
          assert(
            definition.kind == "custom" or type(kit.Components[definition.kind]) == "function",
            "Unknown UI component: " .. tostring(definition.kind) .. " in " .. page.id
          )
          if definition.kind == "group" then
            assert(type(definition.id) == "string" and definition.id ~= "", "UI group requires an id")
            assert(not definition.key and not definition.action, "UI groups have no feature key or action")
            groups[groupKey(definition.id)] = true
          end
          for _, key in ipairs({
            identity(definition) or false,
            definition.key and type(definition.action) == "string" and actionKey(definition.action) or false,
          }) do
            if key then
              assert(not pageKeys[key], "Duplicate UI key/action in " .. page.id .. ": " .. key)
              keys[key], pageKeys[key] = true, true
            end
          end
          validateLocked(definition, page.id)
          validateWith(definition, page.id, pageKeys)
          assert(definition.under == nil or type(definition.under) == "string" and definition.under ~= "", "`under` must be a non-empty key in " .. page.id)
          assert(definition.under == nil or not parentKeyOf(definition), "`under` and parentKey/parentId/parentAction are mutually exclusive in " .. page.id)
          assert(definition.sectionChild == nil or type(definition.sectionChild) == "boolean", "`sectionChild` must be a boolean in " .. page.id)
          assert(
            definition.sectionChild ~= true or (definition.under == nil and not parentKeyOf(definition)),
            "`sectionChild` and parent*/under are mutually exclusive in " .. page.id
          )
          if definition.under then
            parents[identity(definition) or definition] = definition.under
            childCounts[definition.under] = (childCounts[definition.under] or 0) + 1
          end
          local parent = parentKeyOf(definition)
          if parent then
            local count = (definition.parentKey and 1 or 0) + (definition.parentAction and 1 or 0) + (definition.parentId and 1 or 0)
            assert(count == 1, "UI component requires one parent")
            parents[identity(definition) or definition] = parent
            childCounts[parent] = (childCounts[parent] or 0) + 1
            if definition.key and type(definition.action) == "string" then
              parents[actionKey(definition.action)] = parent
            end
          end
        end
      end
      for key in pairs(groups) do
        assert(childCounts[key], "UI group requires children: " .. key)
      end
      for key, parent in pairs(parents) do
        local visited, depth = { [key] = true }, 0
        while parent do
          depth += 1
          assert(keys[parent] and not visited[parent] and depth <= 5, "Missing, cyclic, cross-block or too-deep parent in " .. page.id)
          visited[parent], parent = true, parents[parent]
        end
      end
    end
  end
  assert(normal > 0, "UI needs at least one primary page")
  return true
end

-- exports
Declarations.actionKey = actionKey
Declarations.groupKey = groupKey
Declarations.identity = identity
Declarations.parentKeyOf = parentKeyOf
Declarations.flatten = flatten
Declarations.pageBlocks = pageBlocks

return Declarations
