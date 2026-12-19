-- [[ ui/pages: mounts page declarations into the window panel ]]
--!optimize 2
--
-- Page declaration: { id, title, description?, icon?, columns = 1|2,
-- utility?, transition? = "top" (enters from above, leaves back up; the
-- page it returns to enters from below), blocks? = { { title,
-- description?, columns, sections } },
-- sections = { { title?, description?, column?, components = { ... } } } }
-- A declared 2-column block with visible content in only one column
-- collapses to a centered single column until the other column fills.
-- Component declaration: { kind, title, description?, key?, default?,
-- value?, shortcutKey?, parentKey?/parentId?/parentAction? or children =
-- { ... } (disclosure, nested inline), under? = "<key>" (independent
-- child: always visible/editable, structurally below its parent in the
-- hub tree; mutually exclusive with parent*), childrenExpanded?,
-- visibleWhen?
-- (config key | function(api) -> boolean), abilityOnly?, mobileOnly?,
-- desktopOnly?, touchOnly?, requiresCapability?, info? (readout key),
-- enabled?, locked?/lockedChildren? (locked disclosure children stay
-- shut unless lockedChildren), with? = { compact joined parts, 1-3;
-- contract in ui/kit }, ...kind fields (see ui/components/*) }.
-- pages.create(kit, parent, definitions, ctx) -> controller { select(id,
-- animated?, direction?), step(dir), toggle(id), state(), refresh(),
-- resize(panelWidth, panelHeight), suspend(), snapshot(), restore(s),
-- getControl(key), getReadout(info), setReadout(info, text), destroy() }.
-- ctx: api, desktop, touchEnabled, capabilities, compactColumns,
-- panelWidth/panelHeight (initial panel size), tree (core/pages
-- organization tree; declarations carry its `hierarchy` annotation),
-- yieldWork,
-- onError(name, reason, title), onNavigate(state), abilitiesEnabled(),
-- initialPage.
-- Row/section/column visibility animates as a cascade (headings before
-- rows showing, rows in reverse before headings hiding); disclosure
-- children are born from their parent row and collapse back into it.
-- Visible flips only at fade ends.

local Theme = import("ui/theme")
local Locale = import("ui/localization")
local Kit = import("ui/kit")

local Pages = {}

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

-- Flatten inline children into the section list with parentKey set.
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

-- Locked / joined-component contract, mirrored from ui/kit
-- (Kit.WITH_PART_KINDS / Kit.WITH_HOST_KINDS): 1-3 parts of compatible
-- kinds on a compatible host; parts inherit the host's restrictions, so
-- they declare no children/with/parent*/mobileOnly/desktopOnly/
-- visibleWhen/description, and shortcutKey only rides toggle/checkbox/
-- button/click/keybind parts. Part keys join the page key set, so a part
-- key duplicated on the page (or equal to the host key/shortcutKey or
-- its own shortcutKey) is rejected like any duplicate component key.
local WITH_PART_FORBIDDEN = {
  children = true,
  with = true,
  parentKey = true,
  parentId = true,
  parentAction = true,
  under = true,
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

function Pages.validate(definitions, kit)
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

function Pages.create(kit, parent, definitions, context)
  context = context or {}
  Pages.validate(definitions, kit)
  local T, inst, read = Theme, kit.instance, kit.read
  local panelWidth = tonumber(context.panelWidth) or T.PANEL_W
  local panelHeight = tonumber(context.panelHeight) or T.PANEL_H
  local width = panelWidth - T.PAD * 2
  local height = panelHeight - T.TITLE_H - 60
  local edge = math.min(10, math.max(0, T.PAD - T.DRAG_EDGE - 2))
  local frameWidth = width + edge * 2
  local origin = UDim2.fromOffset(T.PAD - edge, T.TITLE_H + T.PAD)
  local registry, normal, rows, bindings, readouts = {}, {}, {}, {}, {}
  local readoutRows, sections, blocks = {}, {}, {}
  -- Centered content: proportional to the panel, capped, never full width.
  local function singleColumnWidth()
    return math.min(width, math.max(260, math.min(T.SINGLE_COLUMN_W, math.floor(width * 0.8))))
  end
  local active, returnId, generation = nil, nil, 0
  local tweens, transitioning, alive = {}, false, true
  local controller = {}
  local lifetime = kit.scope.child()
  local motion = kit.createMotion(lifetime)
  local bleed = T.CONTROL_BLEED
  local refreshDisclosure

  -- A locked owner without lockedChildren never expands: saved
  -- ExpandedControls / childrenExpanded / local state cannot open it
  -- (kit.attachDisclosure already refuses the click; this keeps the
  -- rendered state shut too). lockedChildren=true opens normally.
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
      Padding = UDim.new(0, gap or T.CARD_GAP),
      HorizontalAlignment = Enum.HorizontalAlignment.Center,
    }, listParent)
  end
  local function stack(stackParent, name, row)
    local root =
      inst("Frame", { Name = name, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, ZIndex = 6 }, stackParent)
    list(root, row and math.max(0, T.CARD_GAP - bleed) or math.max(0, T.CARD_GAP - bleed * 2))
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
    local handle = kit.control(row, definition, definition.height or T.CARD_H)
    if definition.title then
      kit.title(handle, definition, 0, definition.height or T.CARD_H)
    end
    local customApi = table.clone(context.api or {})
    customApi.ui = { kit = kit, motion = kit.motion, theme = Theme, components = kit.Components }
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
    local scroll = inst("ScrollingFrame", {
      Name = "PageScroll",
      Size = UDim2.fromScale(1, 1),
      BackgroundTransparency = 1,
      CanvasSize = UDim2.new(),
      AutomaticCanvasSize = Enum.AutomaticSize.Y,
      ScrollBarThickness = T.SCROLLBAR,
      ScrollBarImageColor3 = T.COLORS.placeholder,
      ScrollingDirection = Enum.ScrollingDirection.Y,
      ClipsDescendants = true,
      Active = true,
      ZIndex = 6,
    }, root)
    inst("UIPadding", { PaddingBottom = UDim.new(0, T.CARD_GAP) }, scroll)
    list(scroll, T.BLOCK_GAP)
    page.scrolls[1] = scroll
    local keyed, pending = {}, {}
    for blockIndex, block in ipairs(pageBlocks(definition)) do
      if included(block) then
        local columnCount = context.compactColumns and 1 or (block.columns or 1)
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
        -- occupied[column] is maintained by refresh(); a 2-column block with
        -- content on one side only becomes a centered single column.
        local record = { root = blockRoot, heading = heading, columns = columns, columnCount = columnCount, occupied = {}, single = columnCount == 1 }
        blocks[#blocks + 1] = record
        local function layoutBlock(animate)
          -- Setting column/block sizes fires AbsoluteSizeChanged, which
          -- calls back here; without a guard a size feedback loop (e.g.
          -- hierarchy guides) recurses until the engine errors.
          if record.layouting then
            record.layoutAgain = animate or record.layoutAgain
            return
          end
          record.layouting = true
          local occupiedCount, occupiedColumn = 0, nil
          for column = 1, columnCount do
            if record.occupied[column] then
              occupiedCount += 1
              occupiedColumn = column
            end
          end
          local single = columnCount == 1 or occupiedCount == 1
          local pageWidth = single and singleColumnWidth() or width
          local columnWidth = single and pageWidth or (pageWidth - T.GAP * (columnCount - 1)) / columnCount
          local scale = math.max(0.01, root.AbsoluteSize.X / frameWidth)
          local top = math.ceil(heading.AbsoluteSize.Y / scale) + 4
          local contentHeight = 0
          local modeChanged = record.single ~= single
          record.single = single
          if animate and modeChanged then
            record.layoutGeneration = (record.layoutGeneration or 0) + 1
            record.animating = 0
          end
          local layoutGeneration = record.layoutGeneration
          for column, frame in ipairs(columns) do
            local x
            if single then
              x = edge + (width - pageWidth) / 2
              if columnCount == 2 and column ~= occupiedColumn then
                -- Park the empty column on its own side, out of the way.
                x = edge + (column - 1) * (width - columnWidth)
              end
            else
              x = edge + (column - 1) * (columnWidth + T.GAP)
            end
            local position = UDim2.fromOffset(x, top)
            local size = UDim2.fromOffset(columnWidth, 0)
            if animate and modeChanged and frame.Visible then
              record.animating = (record.animating or 0) + 1
              record.layoutTween = motion.play(frame, "control", { Position = position, Size = size }, function()
                if record.layoutGeneration ~= layoutGeneration then
                  return
                end
                record.animating -= 1
                if record.animating <= 0 then
                  record.animating = nil
                  layoutBlock()
                end
              end)
            elseif not record.animating or record.animating <= 0 then
              frame.Position, frame.Size = position, size
            end
            if frame.Visible then
              contentHeight = math.max(contentHeight, frame.AbsoluteSize.Y / scale)
            end
          end
          blockRoot.Size = UDim2.new(1, 0, 0, top + math.ceil(contentHeight))
          record.layouting = false
          if record.layoutAgain ~= nil then
            local again = record.layoutAgain
            record.layoutAgain = nil
            layoutBlock(again)
          end
        end
        record.layout = layoutBlock
        for column = 1, columnCount do
          local frame = inst("Frame", {
            Name = "Column" .. column,
            Size = UDim2.fromOffset(singleColumnWidth(), 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            ZIndex = 6,
          }, blockRoot)
          inst("UIPadding", {
            PaddingLeft = UDim.new(0, 2),
            PaddingRight = UDim.new(0, 6),
            PaddingTop = UDim.new(0, 4),
            PaddingBottom = UDim.new(0, T.CARD_GAP),
          }, frame)
          list(frame, math.max(0, T.CARD_GAP - bleed * 2))
          columns[column] = frame
          page.columns[#page.columns + 1] = frame
          lifetime.connect(frame:GetPropertyChangedSignal("AbsoluteSize"), layoutBlock)
          lifetime.connect(frame:GetPropertyChangedSignal("Visible"), layoutBlock)
        end
        lifetime.connect(heading:GetPropertyChangedSignal("AbsoluteSize"), layoutBlock)
        lifetime.connect(root:GetPropertyChangedSignal("AbsoluteSize"), layoutBlock)
        layoutBlock()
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
                -- Hierarchy comes from the core tree annotation; the
                -- fallback only covers declarations that never went
                -- through composition.
                local hierarchy = source.hierarchy
                  or { level = source.under and 1 or 0, indent = source.under and 1 or 0, relation = source.under and "under" or "component", order = index }
                local entry = { Root = row, handle = handle, definition = source, parentKey = parentKeyOf(source), hierarchy = hierarchy }
                -- Visual indent: independent children indent by their tree
                -- level; disclosure children indent one step inside their
                -- parent's container (nesting accumulates). The indent is
                -- SYMMETRIC: the width shrinks by TWICE the indent and the
                -- row's centered UIListLayout centers the narrower card on
                -- the parent's center -- smaller and centered, never
                -- shifted right. No left padding: padding + centered list
                -- double-shifts the card (the crooked child, +indent/2).
                local visualIndent = hierarchy.relation == "disclosure" and T.HIERARCHY_INDENT or (hierarchy.indent or 0) * T.HIERARCHY_INDENT
                if visualIndent > 0 then
                  local indent = visualIndent
                  local cardSize = handle.Root.Size
                  -- Children read a little smaller as a WHOLE: card
                  -- height, text and the inner control (toggle track,
                  -- thumb, joined parts, shortcut cap) all scale by the
                  -- same factor. Shrinking only the card left the toggle
                  -- at parent size, giant inside the narrower row.
                  -- Offsets scale, scale-components stay, so right-edge
                  -- anchoring (Position 1,-x) keeps the control inside
                  -- the centered child card. Stroke weight is the
                  -- hub standard and never scales.
                  local childScale = T.CHILD_SCALE[hierarchy.relation] or 1
                  handle.childScale = childScale
                  local function scaled(udim)
                    return UDim2.new(udim.X.Scale, udim.X.Offset * childScale, udim.Y.Scale, udim.Y.Offset * childScale)
                  end
                  for _, descendant in ipairs(handle.Root:GetDescendants()) do
                    if descendant:IsA("GuiObject") then
                      descendant.Size = scaled(descendant.Size)
                      descendant.Position = scaled(descendant.Position)
                      if descendant:IsA("TextLabel") or descendant:IsA("TextButton") or descendant:IsA("TextBox") then
                        descendant.TextSize = math.max(9, descendant.TextSize * childScale)
                      end
                    elseif descendant:IsA("UIPadding") then
                      for _, side in ipairs({ "PaddingLeft", "PaddingRight", "PaddingTop", "PaddingBottom" }) do
                        descendant[side] = UDim.new(descendant[side].Scale, descendant[side].Offset * childScale)
                      end
                    elseif descendant:IsA("UICorner") then
                      local radius = descendant.CornerRadius
                      if radius.Offset < T.RADIUS.pill then
                        descendant.CornerRadius = UDim.new(radius.Scale, radius.Offset * childScale)
                      end
                    elseif descendant:IsA("UIListLayout") then
                      descendant.Padding = UDim.new(descendant.Padding.Scale, descendant.Padding.Offset * childScale)
                    end
                  end
                  handle.Root.Size = UDim2.new(cardSize.X.Scale, cardSize.X.Offset - indent * 2, cardSize.Y.Scale, cardSize.Y.Offset * childScale)
                  if hierarchy.relation == "under" then
                    -- Tree guides (folder lines), drawn only when
                    -- ShowHierarchyLines is on; the tree itself always
                    -- exists. One vertical per indent level plus the
                    -- branch into this card; a last child's vertical
                    -- stops at its branch.
                    entry.guides = {}
                    -- Guides hang off the card with negative offsets:
                    -- the row is a UIListLayout, so a guide parented to
                    -- it becomes a list item and stretches the row.
                    local function guide(size, position)
                      local line = inst("Frame", {
                        Name = "HierarchyGuide",
                        Size = size,
                        Position = position,
                        BackgroundColor3 = T.COLORS.border,
                        BackgroundTransparency = 1,
                        BorderSizePixel = 0,
                        Active = false,
                        Selectable = false,
                        Visible = false,
                        ZIndex = 5,
                      }, handle.Root)
                      entry.guides[#entry.guides + 1] = line
                      return line
                    end
                    local rowHeight = handle.Root.Size.Y.Offset + bleed * 2
                    for level = 1, hierarchy.indent do
                      local x = (level - 1) * T.HIERARCHY_INDENT + 8 - indent
                      local last = hierarchy.guides and hierarchy.guides[level]
                      guide(UDim2.fromOffset(1, last and rowHeight / 2 or rowHeight), UDim2.fromOffset(x, -bleed))
                    end
                    guide(
                      UDim2.fromOffset(indent - ((hierarchy.indent - 1) * T.HIERARCHY_INDENT + 8), 1),
                      UDim2.fromOffset((hierarchy.indent - 1) * T.HIERARCHY_INDENT + 8 - indent, rowHeight / 2 - bleed)
                    )
                  end
                end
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
    for _, entry in ipairs(pending) do
      local owner = keyed[entry.parentKey]
      assert(owner, "Visible child requires a visible parent: " .. entry.parentKey)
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
        owner.children = inst("Frame", {
          Name = "Children",
          Size = UDim2.new(1, -8, 0, 0),
          BackgroundTransparency = 1,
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
    -- Child text column: a parent row's text sits at 14 + 30 (chevron
    -- reserve, kit.attachDisclosure); a child has no chevron, so its
    -- text landed at 14 * scale, glued to the card edge and out of the
    -- parent's text column -- the row read crooked. Shift child
    -- Title/Description so the text column lines up with the parent's
    -- (scaled), card indent showing the hierarchy instead. Children
    -- that own disclosure children already got the chevron shift.
    for _, entry in ipairs(page.rows) do
      local relation = entry.hierarchy and entry.hierarchy.relation
      if (relation == "under" or relation == "disclosure") and not entry.children then
        local childScale = entry.handle.childScale or 1
        local visualIndent = relation == "disclosure" and T.HIERARCHY_INDENT or (entry.hierarchy.indent or 0) * T.HIERARCHY_INDENT
        -- Card inset from the parent card's left edge (disclosure
        -- children sit in a container offset by the card margin).
        local inset = visualIndent + (relation == "disclosure" and 4 or 0)
        local shift = math.max(0, 44 - inset - 14 * childScale)
        -- A described child's text block hugs the top while the
        -- control centers on the card; nudge the block down so the
        -- two read centered together.
        local drop = entry.handle.Root:FindFirstChild("Description") and 5 * childScale or 0
        for _, name in ipairs({ "Title", "Description" }) do
          local label = entry.handle.Root:FindFirstChild(name)
          if label then
            label.Position += UDim2.fromOffset(shift, drop)
            label.Size -= UDim2.fromOffset(shift, 0)
          end
        end
      end
    end
    page.keyed = keyed
  end

  local shield = inst("TextButton", {
    Name = "PageInputShield",
    Size = UDim2.fromOffset(frameWidth, height),
    Position = origin,
    BackgroundTransparency = 1,
    Text = "",
    AutoButtonColor = false,
    Visible = false,
    ZIndex = 20,
  }, parent)
  local function cancel()
    generation += 1
    for _, tween in ipairs(tweens) do
      motion.cancel(tween)
    end
    tweens = {}
  end
  local function settle()
    for id, page in pairs(registry) do
      page.Root.Visible = id == active
      page.Root.Position = origin
      page.Root.GroupTransparency = id == active and 0 or 1
    end
    transitioning = false
    shield.Visible = false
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
      transitioning = transitioning,
    }
  end
  function controller.select(id, animated, directionOverride)
    assert(registry[id], "Unknown UI page: " .. tostring(id))
    if not alive or kit.suspended or (id == active and animated ~= false) then
      return
    end
    kit.dismiss()
    cancel()
    local old = active
    local oldIndex, nextIndex = table.find(normal, old), table.find(normal, id)
    local direction = directionOverride and (directionOverride < 0 and -1 or 1)
      or (oldIndex and nextIndex and (nextIndex < oldIndex and -1 or 1) or (oldIndex and 1 or -1))
    if oldIndex and not nextIndex then
      returnId = old
    end
    -- transition="top" pages drop in from above and leave back up; the page
    -- underneath moves the opposite way on the same vertical axis.
    local incomingTop = registry[id].definition.transition == "top"
    local outgoingTop = old and registry[old].definition.transition == "top"
    local vertical = incomingTop or outgoingTop
    local enterOffset, exitOffset
    if incomingTop then
      enterOffset, exitOffset = -T.PAGE_TOP_OFFSET, T.PAGE_TOP_OFFSET
    elseif outgoingTop then
      enterOffset, exitOffset = T.PAGE_TOP_OFFSET, -T.PAGE_TOP_OFFSET
    end
    local outgoing = old and registry[old].Root
    for _, page in pairs(registry) do
      if page.Root ~= outgoing and page.Root ~= registry[id].Root then
        page.Root.Visible = false
      end
    end
    active = id
    if not outgoing or animated == false or outgoing == registry[id].Root then
      settle()
      notify()
      return
    end
    transitioning = true
    shield.Visible = true
    notify()
    local revision = generation
    local incoming = registry[active].Root
    if not incoming.Visible then
      incoming.Position = vertical and UDim2.fromOffset(origin.X.Offset, origin.Y.Offset + enterOffset)
        or UDim2.fromOffset(origin.X.Offset + T.PAGE_OFFSET * direction, origin.Y.Offset)
      incoming.GroupTransparency = 1
    end
    incoming.Visible = true
    local exit = motion.group(outgoing, "page", {
      GroupTransparency = 1,
      Position = vertical and UDim2.fromOffset(origin.X.Offset, origin.Y.Offset + exitOffset)
        or UDim2.fromOffset(origin.X.Offset - T.PAGE_OFFSET * direction, origin.Y.Offset),
    })
    if exit then
      tweens[#tweens + 1] = exit
    end
    local enter = motion.group(incoming, "page", { GroupTransparency = 0, Position = origin }, function()
      if alive and revision == generation then
        tweens = {}
        settle()
        notify()
      end
    end)
    if enter then
      tweens[#tweens + 1] = enter
    end
    lifetime.delay(0.8, function()
      if alive and revision == generation and transitioning then
        cancel()
        settle()
        notify()
      end
    end)
  end
  function controller.step(direction)
    local index = table.find(normal, active)
    if index then
      local target = math.clamp(index + direction, 1, #normal)
      if target ~= index then
        controller.select(normal[target], true, direction)
      end
    end
  end
  -- Idempotent utility toggle: pressing again returns to the page the
  -- utility was opened from, even mid-transition.
  function controller.toggle(id)
    if active == id then
      controller.select(returnId or normal[1])
    else
      controller.select(id)
    end
  end

  function controller.resize(nextPanelWidth, nextPanelHeight)
    if not alive then
      return
    end
    panelWidth = tonumber(nextPanelWidth) or panelWidth
    panelHeight = tonumber(nextPanelHeight) or panelHeight
    width = math.max(0, panelWidth - T.PAD * 2)
    height = math.max(0, panelHeight - T.TITLE_H - 60)
    frameWidth = width + edge * 2
    for _, page in pairs(registry) do
      page.Root.Size = UDim2.fromOffset(frameWidth, height)
      if not transitioning then
        page.Root.Position = origin
      end
    end
    shield.Size = UDim2.fromOffset(frameWidth, height)
    shield.Position = origin
    for _, record in ipairs(blocks) do
      record.heading.Size = UDim2.fromOffset(width, 0)
      motion.cancel(record.layoutTween)
      record.animating = nil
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
            rowHeight += T.CARD_GAP - bleed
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

  refreshDisclosure = function(owner, immediate)
    local expanded = isExpanded(owner)
    local rotation = expanded and 180 or 0
    if immediate then
      owner.disclosureIcon.Rotation = rotation
    elseif owner.disclosureIcon.Rotation ~= rotation then
      owner.handle.motion.play(owner.disclosureIcon, "feedback", { Rotation = rotation })
    end
    local targetHeight = expanded and disclosureHeight(owner) or 0
    if not immediate and owner.expanded == expanded and owner.targetHeight == targetHeight then
      return
    end
    local padding = owner.Root:FindFirstChildOfClass("UIPadding")
    padding.PaddingBottom = UDim.new(0, expanded and 0 or bleed)
    owner.expanded, owner.targetHeight = expanded, targetHeight
    owner.revision = (owner.revision or 0) + 1
    local revision = owner.revision
    if owner.disclosureTween then
      motion.cancel(owner.disclosureTween)
      owner.disclosureTween = nil
    end
    if owner.disclosureSlide then
      motion.cancel(owner.disclosureSlide)
      owner.disclosureSlide = nil
    end
    if owner.disclosureCascade then
      owner.disclosureCascade.cancel()
      owner.disclosureCascade = nil
    end
    -- Rows cascade out of / back into the parent: the child content slides
    -- (its Position is not layout-managed) while each visible row fades in
    -- order, or out in reverse order. Row Positions are UIListLayout-owned
    -- and are never tweened.
    local rowNodes = {}
    for _, entry in ipairs(owner.childRows) do
      if entry.shown ~= false then
        rowNodes[#rowNodes + 1] = { root = entry.Root, hide = false }
      end
    end
    if immediate then
      owner.children.Size = UDim2.new(1, -8, 0, targetHeight)
      owner.children.Visible = expanded
      owner.childContent.Position = UDim2.fromOffset(0, 0)
      for _, node in ipairs(rowNodes) do
        motion.fade(node.root, 0, expanded and 0 or 1)
      end
      return
    end
    if expanded then
      if not owner.children.Visible then
        owner.childContent.Position = UDim2.fromOffset(0, -14)
        for _, node in ipairs(rowNodes) do
          motion.fade(node.root, 0, 1)
        end
      end
      owner.children.Visible = true
    end
    owner.disclosureSlide = motion.play(owner.childContent, "control", { Position = UDim2.fromOffset(0, expanded and 0 or -14) })
    local pending = 2
    local function finish()
      if not alive or revision ~= owner.revision then
        return
      end
      pending -= 1
      if pending > 0 then
        return
      end
      owner.children.Size = UDim2.new(1, -8, 0, targetHeight)
      owner.children.Visible = expanded
      owner.disclosureTween, owner.disclosureSlide, owner.disclosureCascade = nil, nil, nil
    end
    owner.disclosureCascade = motion.cascade(rowNodes, {
      direction = expanded and "in" or "out",
      preset = "cascade",
      settleOnCancel = true,
      onComplete = finish,
    })
    owner.disclosureTween = motion.play(owner.children, "control", { Size = UDim2.new(1, -8, 0, targetHeight) }, finish)
    if not owner.disclosureTween then
      finish()
    end
    lifetime.delay(1, function()
      if alive and revision == owner.revision and pending > 0 then
        motion.cancel(owner.disclosureTween)
        if owner.disclosureCascade then
          owner.disclosureCascade.cancel()
        end
        pending = 1
        finish()
      end
    end)
  end

  -- Section/column visibility cascades with row fades: headings before
  -- rows when showing, rows in reverse before headings when hiding, and
  -- containers only hide after the cascade so nothing vanishes dry.
  local desiredVisible, containerShown, pendingHides = {}, {}, {}
  local refreshCascades, refreshedOnce = {}, false
  local function flushHides()
    for root in pairs(pendingHides) do
      if desiredVisible[root] == false then
        root.Visible = false
      end
    end
    pendingHides = {}
  end

  local guidesShown = nil
  local function refreshGuides(immediate)
    local shown = read("ShowHierarchyLines") == true
    if guidesShown == shown and not immediate then
      return
    end
    guidesShown = shown
    for _, entry in ipairs(rows) do
      for _, line in ipairs(entry.guides or {}) do
        if shown then
          line.Visible = true
        end
        if immediate then
          line.BackgroundTransparency = shown and 0.45 or 1
          line.Visible = shown
        else
          motion.play(line, "feedback", { BackgroundTransparency = shown and 0.45 or 1 }, function()
            if guidesShown == shown then
              line.Visible = shown
            end
          end)
        end
      end
    end
  end

  function controller.refresh()
    local immediate = not refreshedOnce
    refreshGuides(immediate)
    refreshedOnce = true
    local showing, hiding = {}, {}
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
        entry.shown = visible
        if immediate then
          entry.Root.Visible = visible
          motion.fade(entry.Root, 0, visible and 0 or 1)
        elseif visible then
          showing[#showing + 1] = entry
        else
          hiding[#hiding + 1] = entry
        end
      end
    end
    if immediate or #showing > 0 or #hiding > 0 then
      local sectionVisible, occupiedColumns = {}, {}
      for root, entries in pairs(sections) do
        local visible = entries.contentOnly == true
        for _, entry in ipairs(entries) do
          visible = visible or entry.shown == true
        end
        sectionVisible[root] = visible
        if visible then
          occupiedColumns[root.Parent] = true
        end
      end
      local headingsShowing, headingsHiding = {}, {}
      local function container(root, visible, heading)
        desiredVisible[root] = visible
        if visible then
          root.Visible = true
          pendingHides[root] = nil
        end
        if containerShown[root] ~= visible then
          containerShown[root] = visible
          if heading then
            if immediate then
              motion.fade(heading, 0, visible and 0 or 1)
            elseif visible then
              headingsShowing[#headingsShowing + 1] = heading
            else
              headingsHiding[#headingsHiding + 1] = heading
            end
          end
          if not visible then
            pendingHides[root] = true
          end
        end
      end
      for root, visible in pairs(sectionVisible) do
        container(root, visible, sections[root].heading)
      end
      for _, page in pairs(registry) do
        for _, column in ipairs(page.columns) do
          container(column, occupiedColumns[column] == true)
        end
      end
      for _, record in ipairs(blocks) do
        local changed = false
        for column, frame in ipairs(record.columns) do
          local occupied = occupiedColumns[frame] == true
          if record.occupied[column] ~= occupied then
            record.occupied[column] = occupied
            changed = true
          end
        end
        if changed then
          record.layout(not immediate)
        end
      end
      if immediate then
        flushHides()
      elseif #showing + #hiding + #headingsShowing + #headingsHiding > 0 then
        for _, cascade in ipairs(refreshCascades) do
          cascade.cancel()
        end
        refreshCascades = {}
        flushHides()
        local pending = (#showing + #headingsShowing > 0 and 1 or 0) + (#hiding + #headingsHiding > 0 and 1 or 0)
        local function cascadeDone()
          pending -= 1
          if pending <= 0 then
            flushHides()
          end
        end
        table.sort(showing, function(a, b)
          return (a.hierarchy.order or 0) < (b.hierarchy.order or 0)
        end)
        table.sort(hiding, function(a, b)
          return (a.hierarchy.order or 0) < (b.hierarchy.order or 0)
        end)
        if #showing + #headingsShowing > 0 then
          local nodes = {}
          for _, heading in ipairs(headingsShowing) do
            nodes[#nodes + 1] = { root = heading, hide = false }
          end
          for _, entry in ipairs(showing) do
            nodes[#nodes + 1] = { root = entry.Root }
          end
          refreshCascades[#refreshCascades + 1] = motion.cascade(nodes, { direction = "in", settleOnCancel = true, onComplete = cascadeDone })
        end
        if #hiding + #headingsHiding > 0 then
          -- Exit order is the reverse of this list: rows last-to-first,
          -- then their headings.
          local nodes = {}
          for _, heading in ipairs(headingsHiding) do
            nodes[#nodes + 1] = { root = heading, hide = false }
          end
          for _, entry in ipairs(hiding) do
            nodes[#nodes + 1] = { root = entry.Root }
          end
          refreshCascades[#refreshCascades + 1] = motion.cascade(nodes, { direction = "out", settleOnCancel = true, onComplete = cascadeDone })
        end
      else
        flushHides()
      end
    end
    for _, page in pairs(registry) do
      for _, owner in ipairs(page.disclosures) do
        refreshDisclosure(owner, owner.expanded == nil)
      end
    end
  end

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
  function controller.suspend()
    cancel()
    settle()
    if #refreshCascades > 0 then
      for _, cascade in ipairs(refreshCascades) do
        cascade.cancel()
      end
      refreshCascades = {}
      flushHides()
      for _, entry in ipairs(rows) do
        entry.Root.Visible = entry.shown == true
        motion.fade(entry.Root, 0, entry.shown and 0 or 1)
      end
    end
    for _, page in pairs(registry) do
      for _, owner in ipairs(page.disclosures) do
        refreshDisclosure(owner, true)
      end
    end
  end
  function controller.destroy()
    if not alive then
      return
    end
    alive = false
    cancel()
    lifetime.destroy()
    kit.scope.remove(controller.destroy)
    for _, page in pairs(registry) do
      for _, entry in ipairs(page.rows) do
        entry.handle.destroy()
      end
      page.Root:Destroy()
    end
    shield:Destroy()
  end
  lifetime.add(kit.observe(controller.refresh))
  kit.scope.add(controller.destroy)
  controller.select(context.initialPage or normal[1], false)
  controller.refresh()
  return controller
end

return Pages
