-- [[ ui/control: component shell -- card, title/description,
-- disclosure, joined `with` parts, locked/enabled ]]
--!optimize 2
--
-- Control.install(context) fills the shell into a kit session:
-- kit.control/title/hitbox/withWidth/attachDisclosure/
-- attachWithParts/isLocked, mirrored on context for ui/components/*.
-- Context carries the kit primitives/services the shell builds from
-- plus desktop, the shared controlOwners registry (instance/feedback
-- primitives must find the owner of a nested button, so the registry
-- is shared, but only the shell registers into it) and captureOwner()
-- (the capture session itself stays in ui/kit). No animations: every
-- state change applies instantly to its final state.
--
-- Locked components: declaration locked=true (lockedChildren=true lets
-- the disclosure open; default false). Hierarchy is organization only:
-- a parent's value/enabled never disables, locks or hides its
-- disclosure children (the ^ stays usable on a disabled parent; only
-- an explicit locked without lockedChildren keeps the disclosure
-- shut, and a child's own enabled/locked apply to itself). A locked
-- component is dimmed, has no hover/press, and cannot be changed by
-- click, hitbox, shortcut, keybind/shortcut capture, slider/dropdown/
-- input/color/selection/toggle/button or custom action; setEnabled
-- never unlocks it. kit.isLocked(handle) /
-- Control.isLockedDefinition(definition) expose the state
-- (Pages.validate / disclosure owners consult these; ui/kit
-- re-exports the statics as Kit.*).
-- Joined components: a host declaration may carry
--   with = { { kind = "color", key = ..., default = ... }, ... }
-- compact parts rendered right-aligned inside the host card, each with
-- its own key/config. Compatible part kinds: color/colorPicker,
-- toggle, checkbox, keybind, button/click, input/textInput, number
-- (1-3 parts; shortcutKey only on toggle/checkbox/button/keybind
-- parts; parts take no children/with/parent*/mobileOnly/desktopOnly/
-- visibleWhen/description -- they inherit the host's restrictions).
-- Compatible hosts: row (empty host: title/description only), label,
-- group, button, toggle, checkbox, keybind, slider, input, number,
-- dropdown, segmented, selection, multiSelect, rate_selector, color.
-- Host locked/disabled propagates to parts; a part's own locked only
-- locks that part. Host shortcut/children/disclosure keep working.
-- The config schema walks `with` parts like `children` (key+default),
-- so a part default registers its key; Pages.validate and
-- indeed/validate.py mirror this contract.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local Locale = import("ui/localization")
local UIS = game:GetService("UserInputService")

local Control = {}
local T, FONT, TEXT = Theme.current, Spec.FONT, Spec.TEXT

-- Locked / joined-component contract, shared with validation.
function Control.isLockedDefinition(definition)
  return type(definition) == "table" and definition.locked == true
end
Control.WITH_PART_KINDS = {
  color = true,
  colorPicker = true,
  toggle = true,
  checkbox = true,
  keybind = true,
  button = true,
  click = true,
  input = true,
  textInput = true,
  number = true,
}
Control.WITH_HOST_KINDS = {
  row = true,
  label = true,
  group = true,
  button = true,
  click = true,
  toggle = true,
  off_on = true,
  checkbox = true,
  keybind = true,
  keybind_selector = true,
  slider = true,
  scroll = true,
  input = true,
  textInput = true,
  number = true,
  dropdown = true,
  multiSelect = true,
  segmented = true,
  selection = true,
  tabs = true,
  rate_selector = true,
  color = true,
  colorPicker = true,
}

function Control.install(context)
  local kit, api, desktop = context.kit, context.api, context.desktop
  local controlOwners = context.controlOwners
  local inst, button = context.inst, context.button
  local read, bind, commit, shortcut = context.read, context.bind, context.commit, context.shortcut
  local finite, colorValue, keyBinding = context.finite, context.colorValue, context.keyBinding

  -- Locked state of a handle/instance, including a locked ancestor card
  -- (joined `with` parts and controls nested inside a card). Disclosure
  -- children are NOT locked by their owner: crossing the "Children"
  -- container ui/pages builds is the hierarchy boundary, and locked
  -- applies to the declaration itself only (lockedChildren governs
  -- whether the disclosure may open at all, nothing past it).
  function kit.isLocked(handle)
    if type(handle) == "table" and handle.locked then
      return true
    end
    local current = type(handle) == "table" and handle.Root or handle
    while current do
      if current.Name == "Children" then
        return false
      end
      local owner = controlOwners[current]
      if owner and owner.locked then
        return true
      end
      current = current.Parent
    end
    return false
  end
  context.isLocked = kit.isLocked

  -- Joined-component (`with`) layout: compact parts cluster right-aligned
  -- inside the host card, left of the host's own right-side control.
  local function partWidth(part)
    local width = ({ color = 24, colorPicker = 24, toggle = 44, checkbox = 28, keybind = 44, input = 60, textInput = 60, number = 60 })[part.kind] or 44
    if part.kind == "button" or part.kind == "click" then
      width = math.clamp(#tostring(part.title or part.text or "") * 7 + 18, 44, 112)
    end
    if desktop and part.shortcutKey and (part.kind == "toggle" or part.kind == "checkbox" or part.kind == "button" or part.kind == "click") then
      width += 46
    end
    return width
  end
  local function withWidth(definition)
    local parts = definition and definition.with
    if type(parts) ~= "table" or #parts == 0 then
      return 0
    end
    local width = 6 * #parts
    for _, part in ipairs(parts) do
      width += partWidth(part)
    end
    return width
  end
  kit.withWidth = withWidth
  local function withLayout(definition)
    local kind = definition.kind
    if kind == "toggle" or kind == "off_on" then
      return desktop and definition.shortcutKey and 114 or 70, nil
    elseif kind == "checkbox" then
      return desktop and definition.shortcutKey and 114 or 52, nil
    elseif kind == "keybind" or kind == "keybind_selector" or desktop and (kind == "button" or kind == "click") and definition.shortcutKey then
      return 70, nil
    elseif kind == "input" or kind == "textInput" or kind == "number" then
      return definition.fullWidth and 14 or 82, definition.fullWidth and 6 or nil
    elseif kind == "color" or kind == "colorPicker" then
      return 106, nil
    elseif kind == "slider" or kind == "scroll" then
      return 88, 4
    elseif kind == "dropdown" or kind == "multiSelect" or kind == "segmented" or kind == "selection" or kind == "tabs" or kind == "rate_selector" then
      return 14, 0
    end
    return 14, nil
  end

  -- Control shell: original card (transparency 0.1, gradient stroke,
  -- hover/press brightens the stroke). Locked remains only as a basic
  -- API guard; it has no new visual of its own.
  local function control(parent, definition, height, class)
    definition = definition or {}
    assert(not definition.desktopOnly or desktop, "Desktop-only UI is unavailable in mobile mode")
    assert(not definition.mobileOnly or not desktop, "Mobile-only UI is unavailable in desktop mode")
    -- One root object containing the whole component (background,
    -- outline, text, controls): state applies to this root only.
    local root = inst(class or "CanvasGroup", {
      Name = definition.name or definition.key or definition.id or definition.kind or "Control",
      Size = definition.size or UDim2.new(1, -8, 0, height),
      BackgroundColor3 = T.Element,
      BackgroundTransparency = Theme.TRANSPARENCY.Element,
      ZIndex = 6,
    }, parent)
    kit.corner(root, Theme.RADIUS.Card)
    kit.blur(root)
    local border = kit.stroke(root)
    local childScope = kit.childScope()
    local locked = definition.locked == true
    local handle = {
      Root = root,
      Border = border,
      scope = childScope,
      enabled = true,
      locked = locked,
      lockedChildren = locked and definition.lockedChildren == true,
    }
    childScope.add(root)
    childScope.connect(root.Destroying, childScope.destroy)
    local activeTargets = {}
    local function paintCard()
      if definition.kind == "label" or definition.kind == "divider" then
        return
      end
      local strength = 0
      for _, value in pairs(activeTargets) do
        strength = math.max(strength, value)
      end
      root:SetAttribute("ExodusBorderHover", strength)
    end
    function handle.attachFeedback(target)
      -- Children answer for themselves: only the card surface and
      -- a button row's hitbox may paint the card. Clicking the
      -- toggle/^/selector must not shrink or lighten the card.
      local isButtonRow = definition.kind == "button" or definition.kind == "click"
      if target ~= root and not (isButtonRow and target.Name == "CardHitbox") then
        return
      end
      kit.feedback(childScope, target, function(active, pressed)
        if definition.kind == "label" or definition.kind == "divider" then
          return
        end
        activeTargets[target] = active and (pressed and 2 or 1) or nil
        paintCard()
      end, function()
        return handle.enabled and not handle.locked
      end)
    end
    controlOwners[root] = handle
    handle.attachFeedback(root)
    childScope.add(function()
      controlOwners[root] = nil
    end)
    local function nearestOwner(object)
      local current = object
      while current do
        if controlOwners[current] then
          return controlOwners[current]
        end
        if current == root then
          return nil
        end
        current = current.Parent
      end
      return nil
    end
    function handle.setEnabled(enabled)
      handle.enabled = enabled == true
      local effective = handle.enabled and not handle.locked
      -- The disclosure ^ is screen organization, not part of this
      -- control's own state: a disabled (enabled=false) parent must
      -- not trap its children shut. Only an explicit locked without
      -- lockedChildren closes it. Disclosure children themselves are
      -- sibling rows under ui/pages, never descendants of this card,
      -- so nothing below reaches them.
      local disclosureUsable = not handle.locked or handle.lockedChildren == true
      root.Active = effective or handle.__hasDisclosure == true and disclosureUsable or handle.enabled and handle.lockedChildren == true
      if not effective and context.captureOwner() == handle then
        kit.cancelCapture()
      end
      for _, descendant in ipairs(root:GetDescendants()) do
        local value
        if descendant.Name == "Disclosure" then
          value = disclosureUsable
        elseif not handle.enabled then
          value = false
        else
          local owner = nearestOwner(descendant)
          if owner and owner ~= handle then
            value = owner.enabled and not owner.locked
          else
            value = effective
          end
        end
        if descendant:IsA("GuiButton") then
          descendant.Active, descendant.Selectable = value, value
        end
        if descendant:IsA("TextBox") then
          descendant.TextEditable, descendant.Selectable = value, value
        end
      end
      -- Disabled/locked reads as one treatment everywhere: the card
      -- dims into transparency instantly. Label/divider rows are
      -- text, not controls.
      if definition.kind ~= "label" and definition.kind ~= "divider" then
        kit.applyTransparency(root, effective and 0 or Theme.TRANSPARENCY.Disabled)
      end
    end
    function handle.setVisible(visible)
      root.Visible = visible == true
    end
    function handle.destroy()
      childScope.destroy()
    end
    function handle.isAlive()
      return childScope.alive
    end
    if definition.enabled == false or locked then
      handle.setEnabled(definition.enabled ~= false)
    end
    return handle
  end
  kit.control = control

  local function title(handle, definition, rightSpace, height)
    rightSpace = (rightSpace or 0) + withWidth(definition)
    local root = handle.Root
    local hasDescription = type(definition.description) == "string" and definition.description ~= ""
    local caption = kit.typography(root, Locale.translate(definition.title or definition.text), "control", {
      Name = "Title",
      Position = UDim2.fromOffset(14, hasDescription and 5 or 0),
      Size = UDim2.new(1, -(28 + (rightSpace or 0)), 0, hasDescription and 18 or height),
    })
    local description
    if hasDescription then
      description = kit.typography(root, Locale.translate(definition.description, true), "description", {
        Name = "Description",
        Position = UDim2.fromOffset(14, definition.expandedDescription and 42 or 26),
        Size = UDim2.new(1, -(28 + (definition.expandedDescription and 0 or (rightSpace or 0))), 0, height - (definition.expandedDescription and 48 or 30)),
        TextWrapped = true,
        TextTruncate = Enum.TextTruncate.None,
        TextYAlignment = Enum.TextYAlignment.Top,
      })
    end
    return caption, description
  end
  kit.title = title

  local function hitbox(handle, callback, height)
    local root = button(handle.Root, "", {
      Name = "CardHitbox",
      Size = UDim2.new(1, 0, height and 0 or 1, height or 0),
      BackgroundTransparency = 1,
      ZIndex = 10,
    })
    handle.scope.connect(root.Activated, function()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return
      end
      callback()
    end)
    return root
  end
  kit.hitbox = hitbox
  context.control, context.title, context.hitbox, context.withWidth = control, title, hitbox, withWidth

  function kit.attachDisclosure(handle, toggle, definition)
    local wholeRow = definition.kind == "group"
    local headerOnly = definition.kind == "slider"
      or definition.kind == "dropdown"
      or definition.kind == "multiSelect"
      or definition.kind == "scroll"
      or definition.kind == "segmented"
      or definition.kind == "tabs"
      or definition.kind == "rate_selector"
      or definition.fullWidth
    local target = button(handle.Root, "", {
      Name = "Disclosure",
      Position = UDim2.fromOffset(0, 0),
      Size = wholeRow and UDim2.fromScale(1, 1) or (headerOnly and UDim2.fromOffset(40, 28) or UDim2.new(0, 40, 1, 0)),
      BackgroundTransparency = 1,
      AutoButtonColor = false,
      ZIndex = 14,
    })
    local icon = kit.icon(target, "chevron", { Size = UDim2.fromOffset(14, 14), Position = UDim2.new(0, 20, 0.5, 0) })
    for _, name in ipairs({ "Title", "Description" }) do
      local label = handle.Root:FindFirstChild(name)
      if label then
        label.Position += UDim2.fromOffset(30, 0)
        label.Size -= UDim2.fromOffset(30, 0)
      end
    end
    handle.attachFeedback(target)
    -- Organization, not state: the ^ works on a disabled parent too
    -- (its children stay reachable/editable and their values count);
    -- only locked without lockedChildren keeps it shut. Re-assert
    -- Active here because setEnabled may have run before the
    -- disclosure existed.
    handle.__hasDisclosure = true
    local disclosureUsable = not handle.locked or handle.lockedChildren == true
    target.Active, target.Selectable = disclosureUsable, disclosureUsable
    if disclosureUsable then
      handle.Root.Active = true
    end
    handle.scope.connect(target.Activated, function()
      if (not handle.locked or handle.lockedChildren) and not kit.isBlocked(handle) then
        toggle()
      end
    end)
    return icon
  end
  context.attachDisclosure = kit.attachDisclosure

  -- Joined components: compact `with` parts inside the host card. Each
  -- part is a real handle (own key/config, own locked/enabled) registered
  -- as a control owner, so commit/feedback/shortcut guards apply to it;
  -- host locked/disabled propagates through part.locked/setEnabled.
  local function attachWithParts(handle, definition)
    if handle.__withParts or type(definition.with) ~= "table" or #definition.with == 0 then
      return
    end
    assert(Control.WITH_HOST_KINDS[definition.kind], "Component kind cannot host `with` parts: " .. tostring(definition.kind))
    assert(#definition.with <= 3, "At most 3 joined `with` parts per component")
    handle.__withParts = {}
    local rightOffset, topY = withLayout(definition)
    local clusterWidth = withWidth(definition) - 6
    local cluster = inst("Frame", {
      Name = "WithParts",
      Size = UDim2.fromOffset(clusterWidth, 28),
      Position = topY and UDim2.new(1, -(rightOffset + clusterWidth), 0, topY) or UDim2.new(1, -(rightOffset + clusterWidth), 0.5, -14),
      BackgroundTransparency = 1,
      Active = false,
      ZIndex = 20,
    }, handle.Root)
    local x = 0
    for _, partDefinition in ipairs(definition.with) do
      local part = table.clone(partDefinition)
      assert(Control.WITH_PART_KINDS[part.kind], "Invalid joined `with` part kind: " .. tostring(part.kind))
      local width = partWidth(part)
      local slot = inst("CanvasGroup", {
        Name = "WithPart_" .. part.kind,
        Size = UDim2.fromOffset(width, 28),
        Position = UDim2.fromOffset(x, 0),
        BackgroundTransparency = 1,
        Active = false,
        ZIndex = 20,
      }, cluster)
      x += width + 6
      local partScope = handle.scope.child()
      local ownLocked = part.locked == true
      local partHandle = {
        Root = slot,
        scope = partScope,
        enabled = part.enabled ~= false,
        locked = ownLocked or handle.locked == true,
        lockedChildren = false,
        definition = part,
      }
      partHandle.attachFeedback = function(target)
        handle.attachFeedback(target)
      end
      controlOwners[slot] = partHandle
      partScope.add(function()
        controlOwners[slot] = nil
      end)
      handle.__withParts[#handle.__withParts + 1] = partHandle
      local capKind = part.kind == "toggle" or part.kind == "checkbox" or part.kind == "button" or part.kind == "click"
      local contentX = desktop and part.shortcutKey and capKind and 46 or 0
      local contentWidth = width - contentX
      if contentX > 0 then
        shortcut(partHandle, part.shortcutKey, -width)
      end
      local function usable()
        return partHandle.enabled and not partHandle.locked and not kit.isLocked(partHandle) and not kit.isBlocked(partHandle)
      end
      if part.kind == "color" or part.kind == "colorPicker" then
        local swatch = button(slot, "", {
          Name = "Color",
          Size = UDim2.fromOffset(contentWidth, 24),
          Position = UDim2.fromOffset(contentX, 2),
          ZIndex = 21,
        })
        local swatchCorner = swatch:FindFirstChildOfClass("UICorner")
        if swatchCorner then
          swatchCorner.CornerRadius = UDim.new(0, 6)
        end
        local value
        function partHandle.setValue(nextValue)
          value = colorValue(nextValue)
          swatch.BackgroundColor3 = Color3.new(value.r, value.g, value.b)
        end
        function partHandle.getValue()
          return table.clone(value)
        end
        partScope.connect(swatch.Activated, function()
          if not usable() then
            return
          end
          kit.openColorModal(value, function(color)
            if commit(partHandle, part, color) then
              partHandle.setValue(color)
            else
              return false
            end
          end)
        end)
        partHandle.setValue(read(part.key, part.value or part.default or part.color))
        bind(partHandle, part.key, partHandle.setValue)
      elseif part.kind == "toggle" or part.kind == "checkbox" then
        local checkbox = part.kind == "checkbox"
        local custom = part.color ~= nil
        local tint = part.color or (checkbox and T.CheckboxOn or T.ToggleToggled)
        local track = inst("Frame", {
          Size = checkbox and UDim2.fromOffset(28, 28) or UDim2.fromOffset(40, 24),
          Position = UDim2.fromOffset(contentX, checkbox and 0 or 2),
          BackgroundColor3 = checkbox and T.CheckboxOff or T.ToggleSlider,
          Active = false,
          ZIndex = 21,
        }, slot)
        kit.corner(track, checkbox and Theme.RADIUS.Checkbox or Theme.RADIUS.Pill)
        kit.stroke(track)
        local thumb
        if checkbox then
          thumb =
            inst("CanvasGroup", { Name = "Checkmark", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 22 }, track)
          kit.icon(thumb, "check", { Size = UDim2.fromOffset(18, 18) }).ImageColor3 = T.Checkmark
        else
          thumb =
            inst("Frame", { Size = UDim2.fromOffset(18, 18), BackgroundColor3 = T.ToggleThumb, BackgroundTransparency = 0, Active = false, ZIndex = 22 }, track)
          kit.corner(thumb, Theme.RADIUS.Pill)
        end
        local value
        local function thumbPosition(on)
          local margin = 3 * (track.Size.Y.Offset / 24)
          local x = on and (track.Size.X.Offset - thumb.Size.X.Offset - margin) or margin
          return UDim2.new(0, x, 0.5, -thumb.Size.Y.Offset / 2)
        end
        function partHandle.setValue(nextValue)
          nextValue = nextValue == true
          if value == nextValue then
            return
          end
          local first = value == nil
          value = nextValue
          local thumbColor, thumbTransparency = T.ToggleThumb, 0
          local trackTransparency = 0
          if first then
            track.BackgroundColor3 = value and tint or (checkbox and T.CheckboxOff or T.ToggleSlider)
            track.BackgroundTransparency = trackTransparency
            if checkbox then
              thumb.GroupTransparency = value and 0 or 1
            else
              thumb.Position = thumbPosition(value)
              thumb.BackgroundColor3, thumb.BackgroundTransparency = thumbColor, thumbTransparency
            end
            return
          end
          kit.apply(track, {
            BackgroundColor3 = value and tint or (checkbox and T.CheckboxOff or T.ToggleSlider),
            BackgroundTransparency = trackTransparency,
          })
          if checkbox then
            kit.apply(thumb, { GroupTransparency = value and 0 or 1 })
          else
            kit.apply(thumb, { Position = thumbPosition(value), BackgroundColor3 = thumbColor, BackgroundTransparency = thumbTransparency })
          end
        end
        function partHandle.getValue()
          return value
        end
        function partHandle.activate()
          if not usable() then
            return false
          end
          local requested = not value
          if commit(partHandle, part, requested) then
            partHandle.setValue(requested)
            return true
          end
          return false
        end
        local hit = button(slot, "", {
          Name = "PartHitbox",
          Size = UDim2.fromOffset(contentWidth, 28),
          Position = UDim2.fromOffset(contentX, 0),
          BackgroundTransparency = 1,
          ZIndex = 23,
        })
        partScope.connect(hit.Activated, partHandle.activate)
        partHandle.setValue(read(part.key, part.value ~= nil and part.value or part.default))
        bind(partHandle, part.key, partHandle.setValue)
      elseif part.kind == "button" or part.kind == "click" then
        local item = button(slot, part.title or part.text or "", {
          Name = "PartButton",
          Size = UDim2.fromOffset(contentWidth, 28),
          Position = UDim2.fromOffset(contentX, 0),
          ZIndex = 21,
        })
        function partHandle.activate()
          if not usable() then
            return false
          end
          local callback = kit.resolveCallback(part, "onClick")
          if part.confirm then
            local modal = type(part.confirm) == "table" and table.clone(part.confirm) or {}
            modal.title = modal.title or part.title
            modal.onConfirm = function()
              return not callback or callback(api) ~= false
            end
            kit.openModal(modal)
            return true
          end
          if callback then
            return callback(api) ~= false
          end
          return true
        end
        partScope.connect(item.Activated, partHandle.activate)
        function partHandle.setText(nextText)
          item.Text = tostring(Locale.translate(nextText))
        end
      elseif part.kind == "keybind" then
        shortcut(partHandle, part.shortcutKey or part.key, -width)
        function partHandle.activate()
          if not usable() then
            return false
          end
          local callback = kit.resolveCallback(part, "onClick")
          if callback then
            return callback(api) ~= false
          end
          return true
        end
        function partHandle.getValue()
          return keyBinding(read(part.key, part.default))
        end
      elseif part.kind == "input" or part.kind == "textInput" or part.kind == "number" then
        if part.kind == "number" then
          part.numeric = true
        end
        local input = inst("TextBox", {
          Name = "Input",
          Selectable = true,
          Active = true,
          Size = UDim2.fromOffset(contentWidth, 28),
          Position = UDim2.fromOffset(contentX, 0),
          BackgroundColor3 = T.Input,
          TextColor3 = T.Text,
          TextSize = TEXT.control,
          Font = FONT.strong,
          ClearTextOnFocus = false,
          PlaceholderText = part.placeholder or "",
          PlaceholderColor3 = T.InputPlaceholder,
          ZIndex = 21,
        }, slot)
        kit.corner(input)
        kit.stroke(input)
        kit.focusable(partScope, input)
        local value
        local function display(nextValue)
          if part.kind == "number" and not part.format then
            return tostring((finite(nextValue) or 0) * (part.displayScale or 1))
          end
          return tostring(part.format and part.format(nextValue) or (nextValue == nil and "" or nextValue))
        end
        function partHandle.setValue(nextValue)
          value = nextValue
          if UIS:GetFocusedTextBox() ~= input then
            input.Text = display(value)
          end
        end
        function partHandle.getValue()
          return value
        end
        partScope.connect(input.FocusLost, function(enterPressed)
          if not usable() then
            partHandle.setValue(read(part.key, value))
            return
          end
          local nextValue = input.Text
          if part.parse then
            nextValue = part.parse(input.Text)
          end
          if part.numeric then
            nextValue = finite(input.Text)
            if nextValue then
              nextValue = math.clamp(nextValue, part.min or 0, part.max or math.huge) / (part.displayScale or 1)
            end
          end
          local valid, reason = nextValue ~= nil, nil
          if valid and part.validate then
            valid, reason = part.validate(nextValue)
          end
          if valid and commit(partHandle, part, nextValue) then
            value = nextValue
          elseif reason then
            kit.notify(tostring(reason), true)
          end
          partHandle.setValue(read(part.key, value))
          if part.onSubmit then
            part.onSubmit(input.Text, enterPressed)
          end
        end)
        partHandle.setValue(read(part.key, part.value ~= nil and part.value or part.default))
        bind(partHandle, part.key, partHandle.setValue)
      end
      function partHandle.setEnabled(enabled)
        partHandle.enabled = enabled == true and part.enabled ~= false
        local effective = partHandle.enabled and not partHandle.locked
        if not effective and context.captureOwner() == partHandle then
          kit.cancelCapture()
        end
        slot.Active = effective
        kit.applyTransparency(slot, effective and 0 or Theme.TRANSPARENCY.Disabled)
        for _, descendant in ipairs(slot:GetDescendants()) do
          if descendant:IsA("GuiButton") then
            descendant.Active, descendant.Selectable = effective, effective
          end
          if descendant:IsA("TextBox") then
            descendant.TextEditable, descendant.Selectable = effective, effective
          end
        end
      end
      function partHandle.setVisible(visible)
        slot.Visible = visible == true
      end
      function partHandle.destroy()
        partScope.destroy()
      end
      function partHandle.isAlive()
        return partScope.alive
      end
      partHandle.setEnabled(part.enabled ~= false)
      if part.shortcutKey then
        kit.attach(part, partHandle)
      end
    end
  end
  kit.attachWithParts = attachWithParts
  context.attachWithParts = attachWithParts
end

return Control
