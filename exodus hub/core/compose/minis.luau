-- [[ minis ]]
--!optimize 2

-- state
local Structure = import("core/compose/structure")
local Minis = {}

-- keys
local function miniKeyBase(mini)
  local base = tostring(mini.id or mini.prefix or ""):gsub("[^%w_]", "")
  return base ~= "" and base or "Mini"
end
function Minis.deriveKeys(mini)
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

-- restrictions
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
local function inheritRestrictions(control, mini, owner)
  control.mobileOnly = mini.mobileOnly or owner.mobileOnly or nil
  control.desktopOnly = mini.desktopOnly or owner.desktopOnly or nil
  control.abilityOnly = mini.abilityOnly or owner.abilityOnly or nil
  control.requiresCapability = mini.requiresCapability or owner.requiresCapability
  control.visibleWhen = combineVisibleWhen(mini.visibleWhen, owner.visibleWhen)
  control.api = mini.api or owner.api
  return control
end

-- controls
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

-- owner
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
      local entries = Structure.pageEntries(page)
      for _, entry in ipairs(entries) do
        if matches(entry.component) then
          return page, entries, entry
        end
      end
    end
  end
  for _, key in ipairs(nativeKeys) do
    for _, page in ipairs(pages) do
      local entries = Structure.pageEntries(page)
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

-- groups
function Minis.addGroups(pages, minis)
  for _, mini in ipairs(minis) do
    Minis.deriveKeys(mini)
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
            local slot = visibleControl and owner or Structure.lastDescendantSlot(entries, owner)
            local insertAt = slot.topIndex + 1
            if visibleControl then
              table.insert(slot.section.components, insertAt, visibleControl)
              insertAt += 1
            end
            if group then
              table.insert(slot.section.components, insertAt, group)
            end
          end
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

-- locks
function Minis.addLocks(pages, minis)
  local declared = {}
  for _, page in ipairs(pages) do
    for _, entry in ipairs(Structure.pageEntries(page)) do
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
        local entries = Structure.pageEntries(page)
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
          local slot = Structure.lastDescendantSlot(entries, anchor)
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
    for _, section in ipairs(Structure.sectionsOf(page)) do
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

return Minis
