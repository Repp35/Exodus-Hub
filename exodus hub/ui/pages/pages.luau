-- [[ pages ]]
--!optimize 2

-- state
local Theme = import("ui/theme/theme")
local Spec = import("ui/foundation/spec")
local Locale = import("ui/foundation/localization")
local Declarations = import("ui/pages/declarations")
local Pages = {}
local flatten, pageBlocks = Declarations.flatten, Declarations.pageBlocks
local identity, parentKeyOf = Declarations.identity, Declarations.parentKeyOf
local groupKey, actionKey = Declarations.groupKey, Declarations.actionKey

-- code
Pages.validate = Declarations.validate

-- create
function Pages.create(kit, parent, definitions, context)
  context = context or {}
  Declarations.validate(definitions, kit)
  local inst, read = kit.instance, kit.read
  local panelWidth, panelHeight = Spec.PANEL_W, Spec.PANEL_H
  local width = panelWidth - Spec.PAD * 2
  local height = panelHeight - Spec.TITLE_H - 70
  local edge = math.min(10, math.max(0, Spec.PAD - Spec.DRAG_EDGE - 2))
  local frameWidth = width + edge * 2
  local origin = UDim2.fromOffset(Spec.PAD - edge, Spec.TITLE_H + Spec.PAD)
  local registry, normal, rows, bindings, readouts = {}, {}, {}, {}, {}
  local readoutRows, sections, blocks = {}, {}, {}
  local active, returnId = nil, nil
  local alive = true
  local controller = {}
  local lifetime = kit.scope.child()
  local bleed = Spec.CONTROL_BLEED
  local refreshDisclosure

  -- disclosure
  local function disclosureLocked(owner)
    local locked = owner.definition.locked == true or owner.handle and owner.handle.locked == true
    local lockedChildren = owner.definition.lockedChildren == true or owner.handle and owner.handle.lockedChildren == true
    return locked and not lockedChildren
  end
  local function isExpanded(owner)
    if disclosureLocked(owner) then
      return false
    end
    if owner.localExpanded ~= nil then
      return owner.localExpanded
    end
    local saved = read("ExpandedControls")
    if type(saved) == "table" and type(saved[owner.disclosureId]) == "boolean" then
      return saved[owner.disclosureId]
    end
    return owner.definition.childrenExpanded == true
  end
  local function list(listParent, gap)
    return inst("UIListLayout", {
      SortOrder = Enum.SortOrder.LayoutOrder,
      Padding = UDim.new(0, gap or Spec.CARD_GAP),
      HorizontalAlignment = Enum.HorizontalAlignment.Center,
    }, listParent)
  end
  local function stack(stackParent, name, row)
    local root =
      inst("Frame", { Name = name, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, ZIndex = 6 }, stackParent)
    list(root, row and math.max(0, Spec.CARD_GAP - bleed) or math.max(0, Spec.CARD_GAP - bleed * 2))
    if row then
      inst("UIPadding", { PaddingTop = UDim.new(0, bleed), PaddingBottom = UDim.new(0, bleed) }, root)
    end
    return root
  end
  local function included(definition)
    if definition.requiresCapability and not (context.capabilities and context.capabilities[definition.requiresCapability]) then
      return false
    end
    if definition.touchOnly and not context.touchEnabled then
      return false
    end
    return not (context.desktop and definition.mobileOnly) and not (not context.desktop and definition.desktopOnly)
  end
  local function createCustom(row, definition)
    local handle = kit.control(row, definition, definition.height or Spec.CARD_H)
    if definition.title then
      kit.title(handle, definition, 0, definition.height or Spec.CARD_H)
    end
    local customApi = table.clone(context.api or {})
    customApi.ui = { kit = kit, theme = Theme, spec = Spec, components = kit.Components }
    local result = definition.create(customApi, handle.Root)
    if type(result) == "function" then
      handle.scope.add(result)
    elseif type(result) == "table" then
      for key, value in pairs(result) do
        if handle[key] == nil then
          handle[key] = value
        end
      end
      if result.destroy then
        handle.scope.add(result, result.destroy)
      end
    end
    handle.setValue = handle.setValue or function() end
    return handle
  end

  -- pages
  for _, definition in ipairs(definitions) do
    local root = inst("CanvasGroup", {
      GroupTransparency = 1,
      Name = "Page_" .. definition.id,
      Size = UDim2.fromOffset(frameWidth, height),
      Position = origin,
      BackgroundTransparency = 1,
      Visible = false,
      ClipsDescendants = true,
      ZIndex = 6,
    }, parent)
    local page = { Root = root, definition = definition, columns = {}, rows = {}, disclosures = {}, scrolls = {} }
    registry[definition.id] = page
    if not definition.utility then
      normal[#normal + 1] = definition.id
    end

    -- scroll
    local scroll = inst("ScrollingFrame", {
      Name = "PageScroll",
      Size = UDim2.fromScale(1, 1),
      BackgroundTransparency = 1,
      CanvasSize = UDim2.new(),
      AutomaticCanvasSize = Enum.AutomaticSize.Y,
      ScrollBarThickness = Spec.SCROLLBAR,
      ScrollBarImageColor3 = Theme.current.Scrollbar,
      ScrollingDirection = Enum.ScrollingDirection.Y,
      ClipsDescendants = true,
      Active = true,
      ZIndex = 6,
    }, root)
    inst("UIPadding", { PaddingBottom = UDim.new(0, Spec.CARD_GAP) }, scroll)
    list(scroll, Spec.BLOCK_GAP)
    page.scrolls[1] = scroll
    scroll.ScrollBarImageTransparency = 0.55
    page.empty = kit.typography(root, "Nada por aqui", "description", {
      Name = "EmptyState",
      AnchorPoint = Vector2.new(0.5, 0.5),
      Position = UDim2.fromScale(0.5, 0.5),
      Size = UDim2.fromOffset(220, 20),
      TextXAlignment = Enum.TextXAlignment.Center,
      Visible = false,
      ZIndex = 7,
    })

    -- blocks
    local keyed, pending = {}, {}
    for blockIndex, block in ipairs(pageBlocks(definition)) do
      if included(block) then
        local columnCount = context.compactColumns and 1 or (block.columns or 1)
        local pageWidth = columnCount == 1 and math.min(width, Spec.SINGLE_COLUMN_W) or width
        local columnWidth = (pageWidth - Spec.GAP * (columnCount - 1)) / columnCount
        local blockRoot = inst(
          "Frame",
          { Name = "Block" .. blockIndex, Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, LayoutOrder = blockIndex, ZIndex = 6 },
          scroll
        )
        local heading = kit.heading(blockRoot, block, "page", Enum.TextXAlignment.Center)
        heading.Name = "BlockHeading"
        heading.Size = UDim2.fromOffset(width, 0)
        heading.Position = UDim2.fromOffset(edge, 0)
        local columns = {}
        local record = { root = blockRoot, heading = heading, columns = columns, columnCount = columnCount }
        blocks[#blocks + 1] = record
        local function layoutBlock()
          local scale = math.max(0.01, root.AbsoluteSize.X / frameWidth)
          local top = math.ceil(heading.AbsoluteSize.Y / scale) + 4
          local contentHeight = 0
          for column, frame in ipairs(columns) do
            frame.Position = UDim2.fromOffset(edge + (width - pageWidth) / 2 + (column - 1) * (columnWidth + Spec.GAP), top)
            if frame.Visible then
              contentHeight = math.max(contentHeight, frame.AbsoluteSize.Y / scale)
            end
          end
          blockRoot.Size = UDim2.new(1, 0, 0, top + math.ceil(contentHeight))
        end
        record.layout = layoutBlock
        for column = 1, columnCount do
          local frame = inst("Frame", {
            Name = "Column" .. column,
            Size = UDim2.fromOffset(columnWidth, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            ZIndex = 6,
          }, blockRoot)
          inst("UIPadding", {
            PaddingLeft = UDim.new(0, 2),
            PaddingRight = UDim.new(0, 6),
            PaddingTop = UDim.new(0, 4),
            PaddingBottom = UDim.new(0, Spec.CARD_GAP),
          }, frame)
          list(frame, math.max(0, Spec.CARD_GAP - bleed * 2))
          columns[column] = frame
          page.columns[#page.columns + 1] = frame
          lifetime.connect(frame:GetPropertyChangedSignal("AbsoluteSize"), layoutBlock)
          lifetime.connect(frame:GetPropertyChangedSignal("Visible"), layoutBlock)
        end
        lifetime.connect(heading:GetPropertyChangedSignal("AbsoluteSize"), layoutBlock)
        lifetime.connect(root:GetPropertyChangedSignal("AbsoluteSize"), layoutBlock)
        layoutBlock()

        -- sections
        for sectionIndex, section in ipairs(block.sections) do
          if included(section) then
            local sectionRoot = stack(columns[context.compactColumns and 1 or section.column or 1], "Section" .. sectionIndex)
            sections[sectionRoot] = {}
            sectionRoot.LayoutOrder = sectionIndex
            if section.title or section.description then
              local sectionHeading = kit.heading(sectionRoot, section, "section")
              sectionHeading.LayoutOrder = 0
              sections[sectionRoot].heading = sectionHeading
              sections[sectionRoot].contentOnly = #(section.components or {}) == 0
            end
            for index, source in ipairs(flatten(section.components, definition.id, "s" .. sectionIndex)) do
              if included(source) then
                local options = table.clone(source)
                options.toast = options.toast == true
                options.expandedDescription = context.desktop and options.desktopExpanded == true or options.expandedDescription
                if not context.desktop then
                  options.shortcutKey = nil
                end
                local row = stack(sectionRoot, "Row_" .. tostring(source.key or source.action or index), true)
                if source.sectionChild == true then
                  local rowPadding = row:FindFirstChildOfClass("UIPadding")
                  if rowPadding then
                    rowPadding.PaddingLeft = UDim.new(0, 12)
                  end
                end
                row.LayoutOrder = index
                local ok, handle = pcall(function()
                  if options.kind ~= "readout" and options.kind ~= "divider" and options.kind ~= "progressBar" and options.kind ~= "display" then
                    local caption = options.title or options.text
                    assert(type(caption) == "string" and caption:match("%S"), "Component text is missing")
                  end
                  local control = options.kind == "custom" and createCustom(row, options) or kit.Components[options.kind](row, options)
                  assert(control and control.Root and control.Root.Parent == row, "Component did not mount")
                  return control
                end)
                if not ok then
                  local reason = handle
                  for _, child in ipairs(row:GetChildren()) do
                    if child:IsA("GuiObject") then
                      child:Destroy()
                    end
                  end
                  handle = kit.Components.readout(row, { kind = "readout" })
                  handle.setValue("Erro: " .. tostring(source.title or source.key or source.kind) .. " não carregou.")
                  if context.onError then
                    context.onError(source.key or source.info or source.kind, reason, source.title or source.text or "componente")
                  end
                end
                handle.Root.LayoutOrder = 0
                local entry = {
                  Root = row,
                  handle = handle,
                  definition = source,
                  parentKey = parentKeyOf(source),
                  sectionChild = source.sectionChild == true,
                  hierarchy = source.hierarchy,
                }
                if source.action and handle.getValue and handle.setValue then
                  local setValue = handle.setValue
                  handle.setValue = function(value)
                    setValue(value)
                    if entry.children and refreshDisclosure then
                      refreshDisclosure(entry)
                    end
                  end
                end
                sections[sectionRoot][#sections[sectionRoot] + 1] = entry
                rows[#rows + 1] = entry
                page.rows[#page.rows + 1] = entry
                if source.info then
                  readouts[source.info] = handle
                  readoutRows[source.info] = entry
                end
                if source.kind == "group" then
                  keyed[groupKey(source.id)] = entry
                end
                if source.key then
                  keyed[source.key] = entry
                  bindings[source.key] = handle
                end
                if type(source.action) == "string" then
                  keyed[actionKey(source.action)] = entry
                end
                if identity(source) and not keyed[identity(source)] then
                  keyed[identity(source)] = entry
                end
                if entry.parentKey then
                  pending[#pending + 1] = entry
                end
                if ok and (handle.enabled == false or handle.locked) then
                  handle.setEnabled(handle.enabled)
                end
                if ok then
                  kit.attach(options, handle)
                  if context.onComponent then
                    context.onComponent(source, handle)
                  end
                end
                if context.yieldWork then
                  context.yieldWork()
                end
              end
            end
          end
        end
      end
    end

    -- pending
    for _, entry in ipairs(pending) do
      local owner = keyed[entry.parentKey]
      if not owner then
        entry.standalone = true
        continue
      end
      if not owner.children then
        owner.disclosureId = definition.id .. "/" .. identity(owner.definition)
        owner.disclosureIcon = kit.attachDisclosure(owner.handle, function()
          if disclosureLocked(owner) then
            return
          end
          local expanded = not isExpanded(owner)
          local saved = table.clone(read("ExpandedControls") or {})
          saved[owner.disclosureId] = expanded
          if kit.writePatch({ ExpandedControls = saved }) == false then
            owner.localExpanded = expanded
          end
          if refreshDisclosure then
            refreshDisclosure(owner)
          end
        end, owner.definition)
        owner.childRows = {}
        page.disclosures[#page.disclosures + 1] = owner
        owner.children = inst("CanvasGroup", {
          Name = "Children",
          Size = UDim2.new(1, -12, 0, 0),
          BackgroundTransparency = 1,
          GroupTransparency = 1,
          Visible = false,
          ClipsDescendants = true,
          LayoutOrder = 1,
          ZIndex = 6,
        }, owner.Root)
        owner.childContent = stack(owner.children, "Content")
        local layout = owner.childContent:FindFirstChildOfClass("UIListLayout")
        lifetime.connect(layout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
          if refreshDisclosure then
            refreshDisclosure(owner)
          end
        end)
      end
      owner.childRows[#owner.childRows + 1] = entry
      entry.Root.Parent = owner.childContent
    end
    page.keyed = keyed
  end

  -- navigation
  local function settle()
    for id, page in pairs(registry) do
      page.Root.Visible = id == active
      page.Root.Position = origin
      page.Root.ZIndex = 6
      page.Root.GroupTransparency = id == active and 0 or 1
    end
  end
  local function notify()
    if context.onNavigate then
      context.onNavigate(controller.state())
    end
  end
  function controller.state()
    local index = table.find(normal, active)
    return {
      id = active,
      title = Locale.translate(registry[active].definition.title),
      index = index,
      count = #normal,
      utility = index == nil,
      transitioning = false,
    }
  end
  local utilityOrder = {}
  for _, id in ipairs(context.utilityOrder or {}) do
    if registry[id] and registry[id].definition.utility then
      utilityOrder[#utilityOrder + 1] = id
    end
  end
  for id, page in pairs(registry) do
    if page.definition.utility and not table.find(utilityOrder, id) then
      utilityOrder[#utilityOrder + 1] = id
    end
  end
  function controller.cascade() end
  function controller.select(id, animated)
    assert(registry[id], "Unknown UI page: " .. tostring(id))
    if not alive or kit.suspended or (id == active and animated ~= false) then
      return
    end
    kit.dismiss()
    local oldNormal, nextNormal = table.find(normal, active), table.find(normal, id)
    if oldNormal and not nextNormal and registry[id].definition.utility then
      returnId = active
    end
    active = id
    settle()
    notify()
  end
  function controller.step(direction)
    local index = table.find(normal, active)
    if index then
      local target = math.clamp(index + direction, 1, #normal)
      if target ~= index then
        controller.select(normal[target], true)
      end
    end
  end
  function controller.toggle(id)
    if active == id then
      controller.select(returnId or normal[1])
    else
      controller.select(id)
    end
  end

  -- resize
  function controller.resize()
    if not alive then
      return
    end
    for _, page in pairs(registry) do
      page.Root.Size = UDim2.fromOffset(frameWidth, height)
      page.Root.Position = origin
    end
    for _, record in ipairs(blocks) do
      record.heading.Size = UDim2.fromOffset(width, 0)
      record.layout()
    end
  end
  local function disclosureHeight(owner)
    local layout = owner.childContent:FindFirstChildOfClass("UIListLayout")
    local total, count = 0, 0
    for _, entry in ipairs(owner.childRows) do
      if entry.Root.Parent == owner.childContent and entry.Root.Visible then
        local rowHeight = entry.handle.Root.Visible and entry.handle.Root.Size.Y.Offset or 0
        local nested = entry.children and isExpanded(entry) and disclosureHeight(entry) or 0
        if nested > 0 then
          if rowHeight > 0 then
            rowHeight += Spec.CARD_GAP - bleed
          end
          rowHeight += nested
        end
        if rowHeight > 0 then
          if count > 0 then
            total += layout.Padding.Offset
          end
          total += rowHeight + bleed * (nested > 0 and 1 or 2)
          count += 1
        end
      end
    end
    return total
  end
  refreshDisclosure = function(owner)
    local expanded = isExpanded(owner)
    owner.disclosureIcon.Rotation = expanded and 180 or 0
    local targetHeight = expanded and disclosureHeight(owner) or 0
    if owner.expanded == expanded and owner.targetHeight == targetHeight then
      return
    end
    local padding = owner.Root:FindFirstChildOfClass("UIPadding")
    padding.PaddingBottom = UDim.new(0, expanded and 0 or bleed)
    owner.expanded, owner.targetHeight = expanded, targetHeight
    owner.children.Size = UDim2.new(1, -12, 0, targetHeight)
    owner.children.GroupTransparency = expanded and 0 or 1
    owner.children.Visible = expanded
    owner.childContent.Position = UDim2.fromOffset(0, 0)
  end

  -- refresh
  function controller.refresh()
    local layoutChanged = false
    for _, entry in ipairs(rows) do
      local definition = entry.definition
      local visible = entry.available ~= false and (not definition.abilityOnly or not context.abilitiesEnabled or context.abilitiesEnabled())
      if definition.visibleWhen ~= nil then
        if type(definition.visibleWhen) == "function" then
          local ok, result = pcall(definition.visibleWhen, context.api)
          visible = visible and ok and result == true
        else
          visible = visible and read(definition.visibleWhen) == true
        end
      end
      if entry.shown ~= visible then
        layoutChanged = true
        entry.shown = visible
        entry.Root.Visible = visible
      end
    end
    if layoutChanged then
      for root, entries in pairs(sections) do
        local visible = entries.contentOnly == true
        for _, entry in ipairs(entries) do
          visible = visible or entry.shown == true
        end
        root.Visible = visible
      end
      for _, page in pairs(registry) do
        local occupied = {}
        for _, entry in ipairs(page.rows) do
          if entry.shown and (not entry.parentKey or entry.standalone) then
            local column = entry.Root.Parent and entry.Root.Parent.Parent
            occupied[column] = true
          end
        end
        for root, entries in pairs(sections) do
          if entries.contentOnly then
            occupied[root.Parent] = true
          end
        end
        for _, column in ipairs(page.columns) do
          column.Visible = occupied[column] == true
        end
      end
    end
    for _, page in pairs(registry) do
      local anyShown = false
      for _, entry in ipairs(page.rows) do
        if entry.shown ~= false then
          anyShown = true
          break
        end
      end
      if page.empty and page.empty.Visible ~= not anyShown then
        page.empty.Visible = not anyShown
        page.empty.TextTransparency = Theme.TRANSPARENCY.DescriptionText
      end
      for _, owner in ipairs(page.disclosures) do
        refreshDisclosure(owner)
      end
    end
  end

  -- access
  function controller.get(id)
    return registry[id]
  end
  function controller.getControl(key)
    return bindings[key]
  end
  function controller.getReadout(key)
    return readouts[key]
  end
  function controller.setReadout(key, value)
    local entry = assert(readoutRows[key], "Missing information component: " .. tostring(key))
    entry.available = type(value) == "string" and value:match("%S") ~= nil
    if entry.available then
      entry.handle.setValue(value)
    end
  end
  function controller.snapshot()
    local snapshot = { page = active, returnId = returnId, scroll = {} }
    for id, page in pairs(registry) do
      snapshot.scroll[id] = {}
      for index, column in ipairs(page.scrolls) do
        snapshot.scroll[id][index] = column.CanvasPosition
      end
    end
    return snapshot
  end
  function controller.restore(snapshot)
    if not snapshot then
      return
    end
    if snapshot.page and registry[snapshot.page] then
      controller.select(snapshot.page, false)
    end
    if snapshot.returnId and registry[snapshot.returnId] then
      returnId = snapshot.returnId
    end
    for id, columns in pairs(snapshot.scroll or {}) do
      if registry[id] then
        for index, position in ipairs(columns) do
          if registry[id].scrolls[index] and typeof(position) == "Vector2" then
            registry[id].scrolls[index].CanvasPosition = position
          end
        end
      end
    end
  end

  -- teardown
  function controller.suspend()
    settle()
    for _, page in pairs(registry) do
      for _, owner in ipairs(page.disclosures) do
        owner.expanded, owner.targetHeight = nil, nil
        refreshDisclosure(owner)
      end
    end
  end
  function controller.destroy()
    if not alive then
      return
    end
    alive = false
    lifetime.destroy()
    kit.scope.remove(controller.destroy)
    for _, page in pairs(registry) do
      for _, entry in ipairs(page.rows) do
        entry.handle.destroy()
      end
      page.Root:Destroy()
    end
  end
  lifetime.add(kit.observe(controller.refresh))
  kit.scope.add(controller.destroy)
  controller.select(context.initialPage or normal[1], false)
  controller.refresh()
  return controller
end

return Pages
