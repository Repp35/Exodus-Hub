-- [[ core/compose: montagem da árvore de páginas ]]
-- Junta jogo, universal e sistema (core/system_pages) na ordem de
-- navegação, gera os controles de Mini UI que ninguém declarou e
-- deriva a árvore de organização. Declaração entra, árvore pronta sai;
-- keys/defaults gerados aqui são os mesmos que o bootstrap registra.
--!optimize 2

local SystemPages = import("core/system_pages")

local Compose = {}

-- Joined components: a host component may declare
-- with = { { kind = "color", key = ..., default = ... }, ... } compact
-- parts inside its card (contract and compatible kinds in ui/kit).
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
Compose.copy = copy

local function sectionsOf(page)
  local sections = table.clone(page.sections or {})
  for _, block in ipairs(page.blocks or {}) do
    for _, section in ipairs(block.sections or {}) do
      sections[#sections + 1] = section
    end
  end
  return sections
end

-- Every mini gets invisible/movable config keys: declared ones are kept
-- (e.g. MM2 ManualShootMurderInvisible), absent ones are derived from the
-- sanitized id/prefix. Bootstrap registers the generated defaults
-- (invisible=false, movable=true) before the schema is built; composition
-- and floating derive the same names, so the keys always agree.
local function miniKeyBase(mini)
  local base = tostring(mini.id or mini.prefix or ""):gsub("[^%w_]", "")
  return base ~= "" and base or "Mini"
end
Compose.miniKeyBase = miniKeyBase

function Compose.deriveMiniKeys(mini)
  if type(mini) ~= "table" then
    return mini
  end
  local base = miniKeyBase(mini)
  if type(mini.invisibleKey) ~= "string" or mini.invisibleKey == "" then
    mini.invisibleKey = base .. "MiniInvisible"
  end
  if type(mini.movableKey) ~= "string" or mini.movableKey == "" then
    mini.movableKey = base .. "MiniMovable"
  end
  if type(mini.transparencyKey) ~= "string" or mini.transparencyKey == "" then
    mini.transparencyKey = base .. "MiniTransparency"
  end
  return mini
end

local function miniLockKey(mini)
  return mini.lockKey or mini.scaleKey and mini.scaleKey .. "Locked" or nil
end
Compose.miniLockKey = miniLockKey

-- Flattened view of one page's components (inline children included),
-- mirroring ui/pages identity/parent rules, for composition decisions.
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
-- Top-level entry (in its section list) containing the owner's last
-- descendant, so inserting after it lands past the whole subtree.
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
local function combineVisibleWhen(first, second)
  if first == nil or first == second then
    return second or first
  end
  if second == nil then
    return first
  end
  return function(api)
    local function check(value)
      if type(value) == "function" then
        return value(api) == true
      end
      return type(value) == "string" and api ~= nil and api.config ~= nil and api.config.get(value) == true
    end
    return check(first) and check(second)
  end
end
-- Restrictions a generated mini control inherits from the mini/its owner.
local function inheritRestrictions(control, mini, owner)
  control.mobileOnly = mini.mobileOnly or owner.mobileOnly or nil
  control.desktopOnly = mini.desktopOnly or owner.desktopOnly or nil
  control.abilityOnly = mini.abilityOnly or owner.abilityOnly or nil
  control.requiresCapability = mini.requiresCapability or owner.requiresCapability
  control.visibleWhen = combineVisibleWhen(mini.visibleWhen, owner.visibleWhen)
  control.api = mini.api or owner.api
  return control
end

-- Native mini controls that are not declared anywhere on the page yet, in
-- display order. Panel minis have no square shape to configure. A mini
-- declaration may override titles/descriptions/order per role
-- (controlTitles/controlDescriptions/controlOrder; description false =
-- none) and the generated group's title/description
-- (groupTitle/groupDescription) so each page reads as designed while
-- every mini still exposes the same complete config set.
local function nativeMiniControls(mini, owner, declared)
  local byRole = {}
  local function add(role, control)
    if control.key and not declared[control.key] then
      declared[control.key] = true
      local titles, descriptions = mini.controlTitles or {}, mini.controlDescriptions or {}
      if titles[role] then
        control.title = titles[role]
      end
      if descriptions[role] ~= nil then
        control.description = descriptions[role] or nil
      end
      byRole[role] = inheritRestrictions(control, mini, owner)
    end
  end
  if mini.visibleKey and owner.key ~= mini.visibleKey then
    add(
      "visible",
      { kind = "toggle", title = "Mostrar Mini UI", description = "Mostra o botão flutuante.", key = mini.visibleKey, default = mini.visibleDefault == true }
    )
  end
  if mini.scaleKey then
    add("scale", {
      kind = "slider",
      title = "Tamanho da Mini UI",
      description = "Ajusta o tamanho desta Mini UI.",
      key = mini.scaleKey,
      default = mini.scaleDefault or 1,
      min = 0.5,
      max = 2,
      step = 0.05,
      increment = 0.05,
      valueName = "x",
    })
  end
  if mini.squareKey and not mini.panel then
    add("square", {
      kind = "toggle",
      title = "Formato quadrado",
      description = "Alterna entre formato redondo e quadrado.",
      key = mini.squareKey,
      default = mini.squareDefault ~= false,
    })
  end
  add("invisible", {
    kind = "toggle",
    title = "Mini UI invisível",
    description = "O botão some, mas continua clicável no mesmo lugar.",
    key = mini.invisibleKey,
    default = false,
  })
  add("transparency", {
    kind = "slider",
    title = "Transparência da Mini UI",
    description = "Quanto o fundo da Mini UI deixa o jogo aparecer.",
    key = mini.transparencyKey,
    default = 0,
    min = 0,
    max = 0.9,
    step = 0.05,
    increment = 0.05,
    valueName = "",
  })
  add("movable", {
    kind = "toggle",
    title = "Permitir mover",
    description = "Permite arrastar a Mini UI para outra posição.",
    key = mini.movableKey,
    default = true,
  })
  add(
    "lock",
    { kind = "toggle", title = "Travar posição", description = "Fixa a posição sem desativar o botão.", key = miniLockKey(mini), default = false }
  )
  local controls = {}
  for _, role in ipairs(mini.controlOrder or { "visible", "scale", "square", "invisible", "transparency", "movable", "lock" }) do
    if byRole[role] then
      controls[#controls + 1] = byRole[role]
      byRole[role] = nil
    end
  end
  for _, role in ipairs({ "visible", "scale", "square", "invisible", "transparency", "movable", "lock" }) do
    if byRole[role] then
      controls[#controls + 1] = byRole[role]
    end
  end
  return controls
end

-- The component that owns a mini: its visibleKey control, else the
-- key/option control, else the action control, else the parent of an
-- already-declared native control (panel minis whose scale row hangs off
-- the action toggle). Returns page, entries, owner entry.
local function findMiniOwner(pages, mini)
  local nativeKeys = {}
  for _, key in ipairs({ mini.scaleKey, mini.invisibleKey, mini.squareKey, miniLockKey(mini), mini.visibleKey, mini.transparencyKey }) do
    if key then
      nativeKeys[#nativeKeys + 1] = key
    end
  end
  local matchers = {
    function(component)
      return mini.visibleKey ~= nil and component.key == mini.visibleKey
    end,
    function(component)
      return component.key ~= nil and (component.key == mini.key or component.key == mini.option)
    end,
    function(component)
      return type(mini.action) == "string" and component.action == mini.action
    end,
  }
  for _, matches in ipairs(matchers) do
    for _, page in ipairs(pages) do
      local entries = pageEntries(page)
      for _, entry in ipairs(entries) do
        if matches(entry.component) then
          return page, entries, entry
        end
      end
    end
  end
  for _, key in ipairs(nativeKeys) do
    for _, page in ipairs(pages) do
      local entries = pageEntries(page)
      for _, entry in ipairs(entries) do
        local parent = entry.parent
        if entry.component.key == key and parent and not (parent.component.kind == "group" and tostring(parent.component.id):sub(1, 8) == "mini-ui-") then
          return page, entries, parent
        end
      end
    end
  end
  return nil
end

-- When the owner already has disclosure children, the native mini
-- controls that nobody declared join as a "Mini UI" group that is the
-- owner's LAST child. Owners without children keep the old behavior
-- (addMiniLocks below, no group). Exception: an undeclared mini
-- visibility toggle is an always-visible companion of the feature it
-- serves, not fine tuning of the owner, so for a top-level owner it
-- is generated as a section child immediately below the owner --
-- before the owner's other companions and before any other option,
-- never after another option's subtree or at the end of the section
-- (same shape as a declared "Mini X UI" toggle) -- and the group
-- hangs off it instead. The owner's collapsible children render
-- inside the owner, above the mini toggle.
local function addMiniGroups(pages, minis)
  for _, mini in ipairs(minis) do
    Compose.deriveMiniKeys(mini)
    local page, entries, owner = findMiniOwner(pages, mini)
    if owner then
      local hasChildren, hasSectionChildren = false, false
      for _, entry in ipairs(entries) do
        if entry.parent == owner then
          hasChildren = true
          if not entry.inlineParent then
            hasSectionChildren = true
          end
        end
      end
      do
        local declared, ids = {}, {}
        for _, entry in ipairs(entries) do
          if entry.component.key then
            declared[entry.component.key] = true
          end
          if entry.component.id then
            ids[entry.component.id] = true
          end
        end
        local controls = nativeMiniControls(mini, owner.component, declared)
        local visibleControl
        if (hasSectionChildren or not hasChildren) and not owner.inlineParent and not owner.parent then
          for index, control in ipairs(controls) do
            if mini.visibleKey and control.key == mini.visibleKey then
              visibleControl = table.remove(controls, index)
              visibleControl.sectionChild = true
              break
            end
          end
        end
        if visibleControl or #controls > 0 then
          local group
          if #controls > 0 then
            local id, suffix = "mini-ui-" .. miniKeyBase(mini), 2
            while ids[id] do
              id = "mini-ui-" .. miniKeyBase(mini) .. "-" .. suffix
              suffix += 1
            end
            group = inheritRestrictions({
              kind = "group",
              id = id,
              title = mini.groupTitle or "Mini UI",
              description = mini.groupDescription == nil and "Botão flutuante desta função." or mini.groupDescription or nil,
              children = controls,
            }, mini, owner.component)
          end
          if group and not visibleControl and not hasSectionChildren and owner.component.children and #owner.component.children > 0 then
            owner.component.children[#owner.component.children + 1] = group
          else
            if group then
              local component = owner.component
              if visibleControl then
                group.parentKey = mini.visibleKey
              elseif component.key then
                group.parentKey = component.key
              elseif component.kind == "group" and component.id then
                group.parentId = component.id
              elseif type(component.action) == "string" then
                group.parentAction = component.action
              elseif component.id then
                group.parentId = component.id
              end
            end
            -- A generated mini toggle goes right after its owner;
            -- only the group-only shape (mini toggle already
            -- declared, group collapses inside it) waits for the
            -- owner's last descendant so it stays the last child.
            local slot = visibleControl and owner or lastDescendantSlot(entries, owner)
            local insertAt = slot.topIndex + 1
            if visibleControl then
              table.insert(slot.section.components, insertAt, visibleControl)
              insertAt += 1
            end
            if group then
              table.insert(slot.section.components, insertAt, group)
            end
          end
          -- Panel minis (absorbDeclared): declared native controls
          -- (size/width/height/lock hanging off the owner) join the
          -- generated group, so every adjustment lives in one group.
          if group and mini.absorbDeclared then
            local absorbKeys = {}
            for _, key in ipairs({ mini.scaleKey, mini.widthKey, mini.heightKey, miniLockKey(mini) }) do
              if key then
                absorbKeys[key] = true
              end
            end
            local at = 1
            for _, entry in ipairs(entries) do
              local component = entry.component
              if entry.parent == owner and not entry.inlineParent and component.key and absorbKeys[component.key] then
                for index, candidate in ipairs(entry.section.components) do
                  if candidate == component then
                    table.remove(entry.section.components, index)
                    break
                  end
                end
                component.parentKey, component.parentId, component.parentAction, component.sectionChild = nil, nil, nil, nil
                table.insert(group.children, at, component)
                at += 1
              end
            end
          end
        end
      end
    end
  end
end

-- Mini balls declare scaleKey/visibleKey; each lock key gets a generated
-- toggle (default false, registered by bootstrap) when no declaration and
-- no Mini UI group already provides it: next to its scale/visibility
-- control, or in the settings mini group when the mini has no row of its
-- own. Declared lock toggles are never duplicated.
local function addMiniLocks(pages, minis)
  local declared = {}
  for _, page in ipairs(pages) do
    for _, entry in ipairs(pageEntries(page)) do
      if entry.component.key then
        declared[entry.component.key] = true
      end
    end
  end
  local remaining = {}
  for _, mini in ipairs(minis) do
    local lockKey = miniLockKey(mini)
    if lockKey and not declared[lockKey] then
      local inserted = false
      for _, page in ipairs(pages) do
        if inserted then
          break
        end
        local entries = pageEntries(page)
        local scaleEntry, visibleEntry
        for _, entry in ipairs(entries) do
          if mini.scaleKey and entry.component.key == mini.scaleKey and entry.parent then
            scaleEntry = scaleEntry or entry
          end
          if mini.visibleKey and entry.component.key == mini.visibleKey then
            visibleEntry = visibleEntry or entry
          end
        end
        local anchor, parentFields
        if scaleEntry then
          anchor = scaleEntry.parent
          parentFields = {
            parentKey = scaleEntry.component.parentKey,
            parentId = scaleEntry.component.parentId,
            parentAction = scaleEntry.component.parentAction,
          }
        elseif visibleEntry then
          anchor = visibleEntry
          parentFields = { parentKey = mini.visibleKey }
        end
        if anchor then
          local control = inheritRestrictions({
            kind = "toggle",
            title = "Travar posição",
            description = "Fixa a posição sem desativar o botão.",
            key = lockKey,
            default = false,
          }, mini, anchor.component)
          for field, value in pairs(parentFields) do
            control[field] = value
          end
          local slot = lastDescendantSlot(entries, anchor)
          table.insert(slot.section.components, slot.topIndex + 1, control)
          inserted = true
        end
      end
      if inserted then
        declared[lockKey] = true
      else
        remaining[#remaining + 1] = mini
      end
    end
  end
  table.sort(remaining, function(a, b)
    return miniLockKey(a) < miniLockKey(b)
  end)
  for _, page in ipairs(pages) do
    for _, section in ipairs(sectionsOf(page)) do
      for _, component in ipairs(table.clone(section.components or {})) do
        if component.key == "MiniUIsAllowed" then
          for _, mini in ipairs(remaining) do
            local caption = mini.title or mini.label or mini.id or mini.prefix or miniLockKey(mini):gsub("Locked$", "")
            local control = inheritRestrictions({
              kind = "toggle",
              title = "Travar " .. caption,
              description = "Fixa a posição sem desativar o botão.",
              key = miniLockKey(mini),
              default = false,
              parentKey = component.key,
              mobileOnly = true,
            }, mini, component)
            control.mobileOnly = true
            section.components[#section.components + 1] = control
          end
          remaining = {}
        end
      end
    end
  end
end

-- The hub organization tree: hub -> pages -> blocks -> sections ->
-- components, derived from the declarations on every compose. It exists
-- whether or not anything draws it: indent, cascade order and the
-- optional tree guides all read this one structure.
-- OWNER RULE: hierarchy is visual/structural organization ONLY, never
-- a functional dependency. Turning a parent off (its value, or
-- enabled=false) does not turn off, lock, dim or hide its children;
-- every child stays editable and its value counts. Collapsing via
-- the ^ is screen organization; a declaration's own enabled/locked
-- apply to itself (locked without lockedChildren only keeps the
-- disclosure shut). The child model: a normal child and a section
-- child are both children of what is above them, with the same
-- visual; the only difference is that the section child is always
-- visible while the normal child collapses under the parent's ^.
-- Normal child = disclosure (parentKey/parentId/parentAction or
-- inline children: grouped under the parent's ^, shown/hidden only
-- by that collapse) -- fine tuning that may be tucked away. Section
-- child (`sectionChild = true`) = always-visible child, placed
-- right after what it serves: the option immediately above, or the
-- whole group/section above when it serves the set rather than one
-- option (its parent may be the conjunto). Position is the
-- meaning, so a section child never sits after an unrelated option:
-- it reads as a child of whatever is above it. The choice between
-- the two is only "always visible, or may it collapse?": important
-- companions (e.g. a feature's Mini UI toggle) stay visible right
-- below their owner; fine tuning collapses. (`under = "<key>"` is
-- the older always-visible form with an explicit parent key.) Each
-- definition is annotated with `hierarchy` (level, indent, relation,
-- parent identity, order, sibling position, guide state) so the UI
-- never recomputes parentage. `under` and parent* are mutually
-- exclusive; validation rejects the combination.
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

function Compose.tree(pages)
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
      identity = definition and identityOf(definition) or nil,
    }
    if parent then
      parent.children[#parent.children + 1] = result
    end
    return result
  end
  local root = node("hub", nil, nil, "root")
  for _, page in ipairs(pages or {}) do
    local pageNode = node("page", page, root)
    page.hierarchy = { level = 0, indent = 0, relation = "page", order = pageNode.order }
    for blockIndex, block in ipairs(blocksOf(page)) do
      local blockNode = node("block", block, pageNode)
      for sectionIndex, section in ipairs(block.sections or {}) do
        local sectionNode = node("section", section, blockNode)
        section.hierarchy = { level = 0, indent = 0, relation = "section", order = sectionNode.order }
        -- Flatten inline children, mirroring ui/pages.
        local flat = {}
        local function walk(components, inlineParent, path)
          for index, component in ipairs(components or {}) do
            local entry = { component = component, inlineParent = inlineParent }
            flat[#flat + 1] = entry
            if component.children and #component.children > 0 then
              if not identityOf(component) then
                component.id = page.id .. ":s" .. sectionIndex .. path .. "." .. index
              end
              walk(component.children, entry, path .. "." .. index)
            end
          end
        end
        walk(section.components, nil, "")
        local byIdentity = {}
        for _, entry in ipairs(flat) do
          local identity = identityOf(entry.component)
          entry.identity = identity
          if identity and not byIdentity[identity] then
            byIdentity[identity] = entry
          end
        end
        for _, entry in ipairs(flat) do
          local component = entry.component
          local disclosureParent = parentIdentityOf(component) or entry.inlineParent and entry.inlineParent.identity or nil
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
        -- Sibling position among same-parent, same-relation children.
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
          -- Guide state per indent level: whether that ancestor is the
          -- last of its siblings (its vertical line stops at the branch).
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

-- gameOwner/universalOwner: { declaration, api } or nil (universal is a
-- game like any other, always present). Game pages first (declaration
-- order), then Universal (universal sections
-- + game additions), Configurações, Informações. Each page/section/
-- component/mini is annotated with its owner's api for the UI to call
-- action/onChange/text/visibleWhen with the right capabilities.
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
      minis[#minis + 1] = annotate(Compose.deriveMiniKeys(copy(mini)), api)
    end
  end

  local universalSections, additions, universalPages = {}, {}, {}
  if universalOwner then
    local declaration, api = universalOwner.declaration, universalOwner.api
    collectMinis(declaration, api)
    for _, section in ipairs(declaration.sections or {}) do
      universalSections[#universalSections + 1] = annotate(copy(section), api)
    end
    for _, page in ipairs(declaration.pages or {}) do
      if page.id == "indeed" then
        for _, section in ipairs(page.sections or {}) do
          universalSections[#universalSections + 1] = annotate(copy(section), api)
        end
      else
        -- Extra universal pages (e.g. Utilidades) sit right after the
        -- Universal host page in the nav, before Configurações.
        universalPages[#universalPages + 1] = annotate(copy(page), api)
      end
    end
  end
  if gameOwner then
    local declaration = gameOwner.declaration
    collectMinis(declaration, gameOwner.api)
    local gamePages = {}
    for _, page in ipairs(declaration.pages or {}) do
      gamePages[#gamePages + 1] = annotate(copy(page), gameOwner.api)
    end
    for index = #gamePages, 1, -1 do
      table.insert(pages, 1, gamePages[index])
    end
    for _, section in ipairs(declaration.sections or {}) do
      additions[#additions + 1] = annotate(copy(section), gameOwner.api)
    end
    for _, addition in ipairs(declaration.additions or {}) do
      assert(addition.page == nil or addition.page == "indeed", "Only universal extensions are supported")
      additions[#additions + 1] =
        annotate({ title = addition.sectionTitle or addition.title, column = 1, components = copy(addition.components or {}) }, gameOwner.api)
    end
  end

  local seen = {}
  for _, page in ipairs(pages) do
    assert(page.id and not seen[page.id], "Duplicate page: " .. tostring(page.id))
    seen[page.id] = true
  end
  for _, page in ipairs(SystemPages.system.pages) do
    assert(not seen[page.id], "Duplicate page: " .. tostring(page.id))
    seen[page.id] = true
    local composed = annotate(copy(page), systemApi)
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
  -- Annotate nested sections/components with the page owner's api.
  local function annotateComponents(components, api)
    for _, component in ipairs(components or {}) do
      component.api = component.api or api
      annotateComponents(component.children, component.api)
      annotateComponents(component.with, component.api)
    end
  end
  for _, page in ipairs(pages) do
    for _, section in ipairs(sectionsOf(page)) do
      section.api = section.api or page.api
      annotateComponents(section.components, section.api)
    end
  end
  yieldWork()
  addMiniGroups(pages, minis)
  yieldWork()
  addMiniLocks(pages, minis)
  yieldWork()
  -- The organization tree is built last, over the final declarations
  -- (generated mini groups included), and always exists.
  local tree = Compose.tree(pages)
  return pages, minis, tree
end

return Compose
