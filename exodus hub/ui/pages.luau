-- [[ ui/pages: mounts page declarations into the window panel ]]
--!optimize 2
--
-- Page declaration: { id, title, description?, icon?, columns = 1|2,
-- utility?, blocks? = { { title,
-- description?, columns, sections } },
-- sections = { { title?, description?, column?, components = { ... } } } }
-- Fixed panel geometry: single column 360 wide centered, two
-- columns 250 each; blocks never collapse or resize.
-- Component declaration: { kind, title, description?, key?, default?,
-- value?, shortcutKey?, parentKey?/parentId?/parentAction? or children =
-- { ... } (disclosure, nested inline), under? = "<key>" (independent
-- child: always visible/editable, structurally below its parent in the
-- hub tree but visually a normal child row, same size as its parent,
-- no indent/scale/guides; mutually exclusive with parent*),
-- sectionChild = true (child of the option above it, or of the
-- whole group/section above it -- e.g. an option serving every
-- option in that group; placed after what it serves, indented
-- like a child, and ALWAYS VISIBLE: the only difference from a
-- normal child is that it never collapses under the ^ disclosure;
-- real children may still parentKey onto it; mutually exclusive
-- with parent*/under),
-- childrenExpanded?,
-- visibleWhen?
-- (config key | function(api) -> boolean), abilityOnly?, mobileOnly?,
-- desktopOnly?, touchOnly?, requiresCapability?, info? (readout key),
-- enabled?, locked?/lockedChildren? (locked disclosure children stay
-- shut unless lockedChildren), with? = { compact joined parts, 1-3;
-- contract in ui/kit }, ...kind fields (see ui/components/*) }.
-- OWNER RULE: hierarchy (parentKey/parentId/parentAction, inline
-- children, under, sectionChild) is visual/structural organization
-- ONLY, never a functional dependency. Turning the parent off (its
-- value, or enabled=false) does not turn off, lock, dim or hide the
-- child: the child stays editable and its value counts. Collapsing
-- via the ^ is screen organization and stays; a declaration's own
-- enabled/locked apply to itself (locked without lockedChildren is
-- the one explicit exception, and it only keeps the disclosure shut).
-- Nothing here may read a parent's value/state to gate a child --
-- visibleWhen/abilityOnly/shown are per-declaration, and a child
-- whose parent is filtered out at mount (mobileOnly/desktopOnly/
-- capability) renders standalone in its section instead of vanishing.
-- pages.create(kit, parent, definitions, ctx) -> controller { select(id,
-- animated?, direction?), step(dir), toggle(id), state(), refresh(),
-- resize(panelWidth, panelHeight), suspend(), snapshot(), restore(s),
-- getControl(key), getReadout(info), setReadout(info, text), destroy() }.
-- ctx: api, desktop, touchEnabled, capabilities, compactColumns,
-- utilityOrder (utility page ids left-to-right as in the header),
-- panelWidth/panelHeight (initial panel size), tree (core/pages
-- organization tree; declarations carry its `hierarchy` annotation),
-- yieldWork,
-- onError(name, reason, title), onNavigate(state), abilitiesEnabled(),
-- initialPage.
-- Directional navigation model (spatial, Fluent-style): normal
-- pages live on a horizontal strip in declaration order; utility
-- pages (config/info) live on a layer above, reached from the
-- header, ordered left-to-right as their header buttons are.
--   normal -> normal: slide horizontally with the order.
--   normal -> utility: the utility drops in from the top (it came
--     from the header), pushing the normal page down and out.
--   utility -> utility: slide horizontally with header order.
--   utility -> normal: the utility sheet dismisses downward and
--     the normal page rises back from below.
-- Page crossfade (long, overlapping) carries the entrance. Row
-- visibility fades on "control"; disclosure children fade long
-- and slide -10y on "surface" while the container height tweens
-- on the same preset, all starting together.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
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

function Pages.create(kit, parent, definitions, context)
  context = context or {}
  Pages.validate(definitions, kit)
  local inst, read = kit.instance, kit.read
  -- Fixed 540x380 panel; any panelWidth/panelHeight passed in is
  -- ignored so saved sizes can never stretch the layout.
  local panelWidth, panelHeight = Spec.PANEL_W, Spec.PANEL_H
  local width = panelWidth - Spec.PAD * 2
  -- Content ends well above the footer separator (footer line at
  -- panelHeight - PAD - 34): origin Y + height leaves an 8px gap,
  -- so no component ever covers the separation line.
  local height = panelHeight - Spec.TITLE_H - 70
  local edge = math.min(10, math.max(0, Spec.PAD - Spec.DRAG_EDGE - 2))
  local frameWidth = width + edge * 2
  local origin = UDim2.fromOffset(Spec.PAD - edge, Spec.TITLE_H + Spec.PAD)
  local registry, normal, rows, bindings, readouts = {}, {}, {}, {}, {}
  local readoutRows, sections, blocks = {}, {}, {}
  local active, returnId, generation = nil, nil, 0
  local tweens, transitioning, alive = {}, false, true
  local controller = {}
  local lifetime = kit.scope.child()
  local motion = kit.createMotion(lifetime)
  local bleed = Spec.CONTROL_BLEED
  local refreshDisclosure

  -- A locked owner without lockedChildren never expands: saved
  -- ExpandedControls / childrenExpanded / local state cannot open it
  -- (kit.attachDisclosure already refuses the click; this keeps the
  -- rendered state shut too). lockedChildren=true opens normally.
  -- This is the ONLY state that gates a disclosure: the owner's
  -- value and enabled=false never do (hierarchy is organization).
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
    customApi.ui = { kit = kit, motion = kit.motion, theme = Theme, spec = Spec, components = kit.Components }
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
    -- Scrollbar only shows itself while scrolling, then rests faint.
    scroll.ScrollBarImageTransparency = 0.55
    local scrollRevision = 0
    lifetime.connect(scroll:GetPropertyChangedSignal("CanvasPosition"), function()
      scrollRevision += 1
      local revision = scrollRevision
      motion.play(scroll, "feedback", { ScrollBarImageTransparency = 0 })
      lifetime.delay(0.9, function()
        if revision == scrollRevision then
          motion.play(scroll, "control", { ScrollBarImageTransparency = 0.55 })
        end
      end)
    end)
    page.empty = kit.typography(root, "Nada por aqui", "description", {
      Name = "EmptyState",
      AnchorPoint = Vector2.new(0.5, 0.5),
      Position = UDim2.fromScale(0.5, 0.5),
      Size = UDim2.fromOffset(220, 20),
      TextXAlignment = Enum.TextXAlignment.Center,
      Visible = false,
      ZIndex = 7,
    })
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
                  -- Visual child of the section: same indent a
                  -- disclosure child gets, always active/visible.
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
                -- Hierarchy annotation is structural data only: a
                -- child (disclosure or `under`) renders exactly like
                -- its parent -- same width, height, text and control,
                -- no indent, scale or guide lines.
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
                  -- Re-apply the disabled treatment to the whole
                  -- card (joined parts included), not just its shell.
                  -- Disclosure children are sibling rows attached
                  -- below, never descendants of the card, so a
                  -- disabled/locked parent cannot dim or trap them.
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
    for _, entry in ipairs(pending) do
      local owner = keyed[entry.parentKey]
      if not owner then
        -- The parent declaration exists (Pages.validate checked it)
        -- but was filtered out at mount (mobileOnly/desktopOnly/
        -- requiresCapability, or its section/block was). Hierarchy
        -- is organization only, so the child does not vanish or
        -- crash the page with its parent: it stays standalone in
        -- its section, fully editable.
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
      page.Root.ZIndex = 6
      -- Instant group set through motion so nested outlines/blur
      -- land at their resting transparency with the page.
      motion.group(page.Root, 0, { GroupTransparency = id == active and 0 or 1 })
    end
    transitioning = false
    shield.Visible = false
    shield.Active = false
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

  -- No row cascade: the page crossfade + directional slide is the
  -- entrance. Rows fading in behind it made pages read as dry.
  function controller.cascade() end

  function controller.select(id, animated, directionOverride)
    assert(registry[id], "Unknown UI page: " .. tostring(id))
    if not alive or kit.suspended or (id == active and animated ~= false) then
      return
    end
    kit.dismiss()
    cancel()
    local old = active
    local oldNormal, nextNormal = table.find(normal, old), table.find(normal, id)
    local oldUtility, nextUtility = table.find(utilityOrder, old), table.find(utilityOrder, id)
    if oldNormal and nextUtility then
      returnId = old
    end
    -- Spatial vector from the old page to the new one.
    local enterX, enterY, exitX, exitY = 0, 0, 0, 0
    if oldNormal and nextNormal then
      local direction = directionOverride and (directionOverride < 0 and -1 or 1) or (nextNormal < oldNormal and -1 or 1)
      enterX, exitX = Spec.PAGE_OFFSET * direction, -Spec.PAGE_OFFSET * direction
    elseif oldUtility and nextUtility then
      local direction = nextUtility < oldUtility and -1 or 1
      enterX, exitX = Spec.PAGE_OFFSET * direction, -Spec.PAGE_OFFSET * direction
    elseif nextUtility then
      -- From the header: drops in from above, old page pushed down.
      enterY, exitY = -Spec.PAGE_OFFSET_Y, Spec.PAGE_OFFSET_Y * 0.55
    elseif oldUtility then
      -- Sheet dismisses downward; normal page rises from below.
      enterY, exitY = Spec.PAGE_OFFSET_Y * 0.7, Spec.PAGE_OFFSET_Y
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
    shield.Active = true
    notify()
    local revision = generation
    local incoming = registry[active].Root
    if not incoming.Visible then
      incoming.Position = UDim2.fromOffset(origin.X.Offset + enterX, origin.Y.Offset + enterY)
      incoming.GroupTransparency = 1
    end
    incoming.Visible = true
    incoming.ZIndex = 7
    outgoing.ZIndex = 6
    local exit = motion.group(outgoing, "page", {
      GroupTransparency = 1,
      Position = UDim2.fromOffset(origin.X.Offset + exitX, origin.Y.Offset + exitY),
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
    lifetime.delay(Spec.MOTION.page.duration * 1.6 + 0.25, function()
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

  function controller.resize()
    -- Panel is fixed 540x380; resize is kept as an API no-op that
    -- reasserts the original geometry.
    if not alive then
      return
    end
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
    if immediate then
      owner.children.Size = UDim2.new(1, -12, 0, targetHeight)
      owner.children.GroupTransparency = expanded and 0 or 1
      owner.children.Visible = expanded
      owner.childContent.Position = UDim2.fromOffset(0, 0)
      return
    end
    if expanded then
      if not owner.children.Visible then
        owner.childContent.Position = UDim2.fromOffset(0, -10)
      end
      owner.children.Visible = true
    end
    owner.disclosureSlide = motion.play(owner.childContent, "surface", { Position = UDim2.fromOffset(0, expanded and 0 or -10) })
    local function finish()
      if not alive or revision ~= owner.revision then
        return
      end
      owner.children.Size = UDim2.new(1, -12, 0, targetHeight)
      owner.children.GroupTransparency = expanded and 0 or 1
      owner.children.Visible = expanded
      owner.disclosureTween, owner.disclosureSlide = nil, nil
    end
    -- Size, slide and a long fade share the surface preset and
    -- start together: children never pop in/out dry.
    owner.disclosureTween =
      motion.group(owner.children, "surface", { Size = UDim2.new(1, -12, 0, targetHeight), GroupTransparency = expanded and 0 or 1 }, finish)
    if not owner.disclosureTween then
      finish()
    else
      lifetime.delay(Spec.MOTION.surface.duration * 1.6 + 0.25, function()
        if alive and revision == owner.revision and owner.disclosureTween then
          motion.cancel(owner.disclosureTween)
          finish()
        end
      end)
    end
  end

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
        entry.visibilityRevision = (entry.visibilityRevision or 0) + 1
        local revision = entry.visibilityRevision
        if visible then
          entry.Root.Visible = true
        end
        motion.fade(
          entry.Root,
          visible and "control" or "exit",
          visible and (entry.handle.enabled and not entry.handle.locked and 0 or Theme.TRANSPARENCY.Disabled) or 1,
          function()
            if alive and revision == entry.visibilityRevision then
              entry.Root.Visible = visible
            end
          end
        )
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
        if not anyShown then
          page.empty.TextTransparency = 1
          motion.play(page.empty, "control", { TextTransparency = Theme.TRANSPARENCY.DescriptionText })
        end
      end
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
    for _, entry in ipairs(rows) do
      if entry.shown ~= false and entry.handle.enabled and not entry.handle.locked then
        motion.fade(entry.Root, 0, 0)
      end
    end
    settle()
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
