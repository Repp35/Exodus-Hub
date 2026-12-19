-- [[ tree ]]
--!optimize 2

-- state
local Structure = import("core/compose/structure")
local Tree = {}

-- blocks
local function blocksOf(page)
  local result = {}
  if not page.blocks or #(page.sections or {}) > 0 then
    result[1] = page
  end
  for _, block in ipairs(page.blocks or {}) do
    result[#result + 1] = block
  end
  return result
end

-- build
function Tree.build(pages)
  local order = 0
  local function node(kind, definition, parent, relation)
    order += 1
    local result = {
      kind = kind,
      definition = definition,
      parent = parent,
      children = {},
      relation = relation or kind,
      depth = parent and parent.depth + 1 or 0,
      order = order,
      identity = definition and Structure.identityOf(definition) or nil,
    }
    if parent then
      parent.children[#parent.children + 1] = result
    end
    return result
  end
  local root = node("hub", nil, nil, "root")

  -- walk
  for _, page in ipairs(pages or {}) do
    local pageNode = node("page", page, root)
    page.hierarchy = { level = 0, indent = 0, relation = "page", order = pageNode.order }
    for blockIndex, block in ipairs(blocksOf(page)) do
      local blockNode = node("block", block, pageNode)
      for sectionIndex, section in ipairs(block.sections or {}) do
        local sectionNode = node("section", section, blockNode)
        section.hierarchy = { level = 0, indent = 0, relation = "section", order = sectionNode.order }
        local flat = {}
        local function walk(components, inlineParent, path)
          for index, component in ipairs(components or {}) do
            local entry = { component = component, inlineParent = inlineParent }
            flat[#flat + 1] = entry
            if component.children and #component.children > 0 then
              if not Structure.identityOf(component) then
                component.id = page.id .. ":s" .. sectionIndex .. path .. "." .. index
              end
              walk(component.children, entry, path .. "." .. index)
            end
          end
        end
        walk(section.components, nil, "")
        local byIdentity = {}
        for _, entry in ipairs(flat) do
          local identity = Structure.identityOf(entry.component)
          entry.identity = identity
          if identity and not byIdentity[identity] then
            byIdentity[identity] = entry
          end
        end
        for _, entry in ipairs(flat) do
          local component = entry.component
          local disclosureParent = Structure.parentIdentityOf(component) or entry.inlineParent and entry.inlineParent.identity or nil
          if disclosureParent then
            entry.relation, entry.parentEntry = "disclosure", byIdentity[disclosureParent]
          elseif type(component.under) == "string" then
            entry.relation, entry.parentEntry = "under", byIdentity[component.under]
          elseif component.sectionChild == true then
            entry.relation, entry.parentEntry = "sectionChild", nil
          else
            entry.relation = "component"
          end
        end
        local function levelOf(entry, seen)
          if entry.level then
            return entry.level
          end
          if not entry.parentEntry or seen[entry] then
            entry.level = entry.relation == "component" and 0 or 1
            return entry.level
          end
          seen[entry] = true
          entry.level = math.min(8, levelOf(entry.parentEntry, seen) + 1)
          return entry.level
        end
        local function indentOf(entry, seen)
          if entry.indent then
            return entry.indent
          end
          if entry.relation == "sectionChild" then
            entry.indent = 1
            return entry.indent
          end
          if entry.relation ~= "under" or seen[entry] then
            entry.indent = entry.parentEntry and indentOf(entry.parentEntry, seen) or 0
            if entry.relation == "under" then
              entry.indent += 1
            end
            return entry.indent
          end
          seen[entry] = true
          entry.indent = indentOf(entry.parentEntry, seen) + 1
          return entry.indent
        end
        for _, entry in ipairs(flat) do
          levelOf(entry, {})
          indentOf(entry, {})
        end
        local siblingGroups = {}
        for _, entry in ipairs(flat) do
          local groupKey = tostring(entry.parentEntry) .. "/" .. entry.relation
          siblingGroups[groupKey] = siblingGroups[groupKey] or {}
          local group = siblingGroups[groupKey]
          group[#group + 1] = entry
          entry.siblingIndex = #group
        end
        for _, group in pairs(siblingGroups) do
          for _, entry in ipairs(group) do
            entry.siblingCount = #group
            entry.isLast = entry.siblingIndex == #group
          end
        end
        for _, entry in ipairs(flat) do
          local parentNode = entry.parentEntry and entry.parentEntry.node or sectionNode
          entry.node = node("component", entry.component, parentNode, entry.relation)
          entry.node.level, entry.node.indent = entry.level, entry.indent
          local guides, current = {}, entry
          while current and current.relation == "under" do
            guides[current.indent] = current.isLast == true
            current = current.parentEntry
          end
          entry.component.hierarchy = {
            level = entry.level,
            indent = entry.indent,
            relation = entry.relation,
            parent = entry.parentEntry and entry.parentEntry.identity or entry.component.under,
            order = entry.node.order,
            siblingIndex = entry.siblingIndex,
            siblingCount = entry.siblingCount,
            isLast = entry.isLast == true,
            guides = guides,
          }
        end
      end
    end
  end

  -- index
  root.byIdentity = {}
  local function index(current)
    if current.identity and not root.byIdentity[current.identity] then
      root.byIdentity[current.identity] = current
    end
    for _, child in ipairs(current.children) do
      index(child)
    end
  end
  index(root)
  return root
end

return Tree
