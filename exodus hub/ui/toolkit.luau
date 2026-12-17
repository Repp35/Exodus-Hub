-- [[ toolkit ]]
--!optimize 2
-- @modules uikit

-- module
local UIKit = {}
local Theme
local Runtime
local Icons
local Appearance
local InputMode
local Events
local Primitives
local Localization
local Installers = {}
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

-- configuration

-- setup
function UIKit.configure(installers) Installers = table.clone(installers) end
function UIKit.setup(deps)
  Theme, Runtime, Icons, Appearance = deps.Theme.tokens, deps.Runtime, deps.Icons, deps.Appearance
  InputMode, Localization, Events, Primitives = deps.InputMode, deps.Localization, deps.Events, deps.Primitives
  return true
end

-- helpers
local function finite(value)
  local number = tonumber(value)
  return number and number == number and number > -math.huge and number < math.huge and number or nil
end
local function choiceValue(choice)
  if type(choice) == "table" then
    return choice.value
  end
  return choice
end
local function equal(left, right)
  if left == right then
    return true
  end
  if type(left) ~= "table" or type(right) ~= "table" then
    return false
  end
  for key, value in pairs(left) do
    if right[key] ~= value then
      return false
    end
  end
  for key, value in pairs(right) do
    if left[key] ~= value then
      return false
    end
  end
  return true
end
local function choiceLabel(choice, localize)
  local value = type(choice) == "table" and (choice.label or choice.value) or choice
  return tostring(localize ~= false and Localization and Localization.translate(value) or value)
end
local function keyName(value)
  if value == Enum.KeyCode.Unknown then
    return "—"
  end
  local names = {
    MouseButton1 = "M1",
    MouseButton2 = "M2",
    MouseButton3 = "M3",
    ButtonA = "A",
    ButtonB = "B",
    ButtonX = "X",
    ButtonY = "Y",
    ButtonL1 = "L1",
    ButtonR1 = "R1",
    ButtonL2 = "L2",
    ButtonR2 = "R2",
    ButtonL3 = "L3",
    ButtonR3 = "R3",
    DPadUp = "↑",
    DPadDown = "↓",
    DPadLeft = "←",
    DPadRight = "→",
    PageUp = "PgUp",
    PageDown = "PgDn",
    Insert = "Ins",
    Delete = "Del",
    LeftControl = "Ctrl",
    RightControl = "RCtrl",
    LeftShift = "LShift",
    RightShift = "RShift",
  }

  local name = typeof(value) == "EnumItem" and value.Name or tostring(value or "—")
  return names[name] or name
end

-- library
local function create(options, scope)
  local inputMode = options.inputMode or InputMode.get()
  local desktop = inputMode ~= "touch"
  if type(options.desktop) == "boolean" then
    desktop = options.desktop
  end
  local motion = Runtime.motion(scope, options.reducedMotion)
  local C, FONT, TEXT = Theme.COLORS, Theme.FONT, Theme.TEXT
  local bindings, components, drags = {}, {}, {}
  local changedEvent = Events.create("UI bindings")
  scope.add(changedEvent.clear)
  local feedback = {}
  local visibilityNodes = {}
  local controlOwners = setmetatable({}, { __mode = "k" })
  local popup, capture, capturedInput = {}, nil, nil
  local modalScope, modalClose, modalRoot
  local constructing
  local kit = { icon = Icons.create, Theme = Theme, Components = components, scope = scope, motion = motion, suspended = false }
  function kit.isBlocked(handle)
    local root = type(handle) == "table" and handle.Root or handle
    return kit.suspended and not (modalRoot and root and (root == modalRoot or root:IsDescendantOf(modalRoot)))
  end
  function kit.isDesktop() return desktop end
  function kit.getInputMode() return inputMode end
  function kit.getPopupLayer() return modalScope and Theme.SCREEN_LAYERS.modal + (modalScope.modalDepth or 0) + 0.5 or Theme.SCREEN_LAYERS.popup end
  function kit.getFocusRoot()
    if popup.root and popup.root.Parent then
      return popup.root
    end
    if modalRoot and modalRoot.Parent then
      return modalRoot
    end
    return options.parent
  end
  local motions = { [motion] = true }
  function kit.createMotion(lifetime)
    local owned = Runtime.motion(lifetime, options.reducedMotion)
    motions[owned] = true
    lifetime.add(function() motions[owned] = nil end)
    return owned
  end
  local function read(key, fallback)
    local value
    if key and options.read then
      value = options.read(key)
    end
    if value == nil then
      return fallback
    end
    return value
  end
  kit.read = read
  function kit.observe(callback) return changedEvent.connect(callback) end
  -- Share ancestor subscriptions across outlines. Hidden pages stop their
  -- repeating tweens without a per-frame visibility scan or losing their phase.
  local observeVisibility
  observeVisibility = function(object, callback)
    local entry = visibilityNodes[object]
    if not entry then
      local lifetime = scope.child()
      entry = { listeners = {}, visible = false, parentVisible = false }
      visibilityNodes[object] = entry
      local parentConnection
      local function refresh()
        local visible = entry.parentVisible and (not object:IsA("GuiObject") or object.Visible) and (not object:IsA("LayerCollector") or object.Enabled)
        if visible == entry.visible then
          return
        end
        entry.visible = visible
        for listener in pairs(entry.listeners) do
          listener(visible)
        end
      end
      local function bindParent()
        if parentConnection then
          parentConnection:Disconnect()
          parentConnection = nil
        end
        if object.Parent then
          parentConnection = observeVisibility(object.Parent, function(visible)
            entry.parentVisible = visible
            refresh()
          end)
        else
          entry.parentVisible = object == game
          refresh()
        end
      end
      lifetime.connect(object:GetPropertyChangedSignal("Parent"), bindParent)
      if object:IsA("GuiObject") then
        lifetime.connect(object:GetPropertyChangedSignal("Visible"), refresh)
      elseif object:IsA("LayerCollector") then
        lifetime.connect(object:GetPropertyChangedSignal("Enabled"), refresh)
      end
      lifetime.add(function()
        visibilityNodes[object] = nil
        if parentConnection then
          parentConnection:Disconnect()
        end
      end)
      entry.destroy = lifetime.destroy
      bindParent()
    end
    entry.listeners[callback] = true
    callback(entry.visible)
    local connection = {}
    function connection:Disconnect()
      entry.listeners[callback] = nil
      if not next(entry.listeners) then
        entry.destroy()
      end
    end
    return connection
  end
  function kit.instance(class, properties, parent)
    local object = Primitives.instance(class, properties, parent)
    if constructing and not constructing.root then
      constructing.root = object
      constructing.add(object)
    end
    if object:IsA("GuiButton") or object:IsA("TextBox") then
      local ancestor = parent
      while ancestor do
        local owner = controlOwners[ancestor]
        if owner then
          owner.attachFeedback(object)
          break
        end
        ancestor = ancestor.Parent
      end
    end
    return object
  end
  local inst = kit.instance
  function kit.interactionColor(background, pressed) return Appearance.interactionColor(background, pressed) end
  function kit.borderColor(background) return Appearance.borderColor(background) end
  function kit.corner(root, radius) return inst("UICorner", { CornerRadius = UDim.new(0, radius or Theme.RADIUS.control) }, root) end
  function kit.stroke(root, color, thickness, light)
    local surface = root
    if root:IsA("CanvasGroup") then
      local inset = thickness or 1
      surface = inst("Frame", {
        Name = "Outline",
        BackgroundTransparency = 1,
        Active = false,
        Position = UDim2.fromOffset(inset, inset),
        Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
        ZIndex = Theme.LAYERS.outline,
      }, root)
      local radius = root:FindFirstChildOfClass("UICorner")
      kit.corner(surface, radius and math.max(0, radius.CornerRadius.Offset - inset) or Theme.RADIUS.control)
    end
    local automatic = color == nil or color == C.border
    local function outlineColor() return Appearance.borderColor(root.BackgroundColor3, light) end
    local line =
      inst("UIStroke", { Color = automatic and outlineColor() or color, Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, surface)
    line.Transparency = 0
    if automatic then
      line.Color = Color3.new(1, 1, 1)
      local gradient = inst("UIGradient", { Rotation = 20 }, line)
      local animation =
        game:GetService("TweenService"):Create(gradient, TweenInfo.new(8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = 40 })
      local lifetime = scope.child()
      local shown, playing = false, false
      local function refreshAnimation()
        local nextPlaying = shown and line.Transparency < 1
        if nextPlaying == playing then
          return
        end
        playing = nextPlaying
        if playing then
          animation:Play()
        else
          animation:Pause()
        end
      end
      lifetime.add(observeVisibility(root, function(visible)
        shown = visible
        refreshAnimation()
      end))
      lifetime.connect(line:GetPropertyChangedSignal("Transparency"), refreshAnimation)
      local function updateOutline() gradient.Color = Appearance.borderGradient(root.BackgroundColor3, root:GetAttribute("ExodusBorderHover") or 0) end
      updateOutline()
      lifetime.connect(root:GetPropertyChangedSignal("BackgroundColor3"), updateOutline)
      lifetime.connect(root:GetAttributeChangedSignal("ExodusBorderHover"), updateOutline)
      lifetime.connect(line.Destroying, lifetime.destroy)
      lifetime.connect(root.Destroying, lifetime.destroy)
      lifetime.add(function() animation:Cancel() end)
    end
    return line
  end
  local function text(parent, value, properties)
    local props = {
      BackgroundTransparency = 1,
      Text = tostring(value or ""),
      TextColor3 = C.text,
      TextSize = TEXT.body,
      Font = FONT.label,
      TextXAlignment = Enum.TextXAlignment.Left,
      TextTruncate = Enum.TextTruncate.AtEnd,
      ZIndex = 8,
    }

    for key, value in pairs(properties or {}) do
      props[key] = value
    end
    return inst("TextLabel", props, parent)
  end
  function kit.typography(parent, value, role, properties)
    local style = assert(Theme.TYPOGRAPHY[role], "Unknown text role: " .. tostring(role))
    local props = { TextColor3 = style.color, TextTransparency = style.transparency, TextSize = style.size, Font = style.font }
    for key, property in pairs(properties or {}) do
      props[key] = property
    end
    return text(parent, value, props)
  end
  function kit.heading(parent, definition, role, alignment)
    local root = inst("Frame", {
      Name = "Heading",
      Size = UDim2.new(1, -8, 0, 0),
      AutomaticSize = Enum.AutomaticSize.Y,
      BackgroundTransparency = 1,
      ZIndex = 7,
    }, parent)
    inst("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, root)
    inst("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 10) }, root)
    for index, field in ipairs({ "title", "description" }) do
      local value = definition[field]
      if type(value) == "string" and value:match("%S") then
        kit.typography(root, Localization.translate(value, field == "description"), field == "title" and role or "description", {
          Name = field == "title" and "Title" or "Description",
          LayoutOrder = index,
          TextXAlignment = alignment or Enum.TextXAlignment.Left,
          Size = UDim2.new(1, 0, 0, 0),
          AutomaticSize = Enum.AutomaticSize.Y,
          TextWrapped = true,
          TextTruncate = Enum.TextTruncate.None,
          TextYAlignment = Enum.TextYAlignment.Top,
        })
      end
    end
    return root
  end
  function kit.isCapturing(input) return capture ~= nil or (input ~= nil and capturedInput == input) end
  function kit.cancelCapture()
    local pending = capture
    capture = nil
    if pending then
      pending.restore()
      if options.onCapture then
        options.onCapture(false)
      end
    end
  end
  function kit.back()
    if capture then
      kit.cancelCapture()
      return true
    end
    if popup.close then
      popup.close()
      return true
    end
    if modalClose then
      modalClose(false)
      return true
    end
    return false
  end
  function kit.dismiss()
    for _, reset in pairs(feedback) do
      reset()
    end
    for cancel in pairs(drags) do
      cancel()
    end
    if popup.close then
      popup.close()
    end
    kit.cancelCapture()
  end
  function kit.suspend()
    kit.suspended = true
    kit.dismiss()
    for owned in pairs(motions) do
      owned.pause()
    end
  end
  function kit.resume()
    kit.suspended = false
    for owned in pairs(motions) do
      owned.resume()
    end
    kit.refresh()
  end
  function kit.destroy()
    if modalClose then
      modalClose(false)
    end
    kit.dismiss()
    scope.destroy()
  end
  scope.add(kit.dismiss)
  local function bind(handle, key, refresh)
    if not key then
      return
    end
    local listeners = bindings[key] or {}
    bindings[key] = listeners
    listeners[refresh] = handle
    handle.scope.add(function()
      listeners[refresh] = nil
      if not next(listeners) then
        bindings[key] = nil
      end
    end)
  end
  local function refreshKey(key, listeners)
    if listeners then
      for refresh, handle in pairs(listeners) do
        if handle.scope.alive then
          refresh(read(key))
        end
      end
    end
  end
  function kit.refresh(changes)
    if changes then
      for key in pairs(changes) do
        refreshKey(key, bindings[key])
      end
    else
      for key, listeners in pairs(bindings) do
        refreshKey(key, listeners)
      end
    end
    changedEvent.emit(changes)
  end
  if options.observe then
    scope.add(options.observe(kit.refresh))
  end
  scope.connect(UIS.InputBegan, function(input)
    if not capture then
      if (modalScope or popup.close) and not UIS:GetFocusedTextBox() and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
        capturedInput = input
        kit.back()
      end
      return
    end
    local binding
    if input.UserInputType == Enum.UserInputType.Keyboard or input.UserInputType.Name:match("^Gamepad") then
      if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
        capturedInput = input
        kit.cancelCapture()
        return
      end
      if input.KeyCode == Enum.KeyCode.ButtonStart or input.KeyCode == Enum.KeyCode.ButtonSelect or input.KeyCode == Enum.KeyCode.Menu then
        return
      end
      if input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Delete then
        binding = Enum.KeyCode.Unknown
      elseif input.KeyCode ~= Enum.KeyCode.Unknown then
        binding = input.KeyCode
      end
    elseif
      input.UserInputType == Enum.UserInputType.MouseButton1
      or input.UserInputType == Enum.UserInputType.MouseButton2
      or input.UserInputType == Enum.UserInputType.MouseButton3
    then
      binding = input.UserInputType
    end
    if binding then
      capturedInput = input
      local pending = capture
      kit.cancelCapture()
      pending.pick(binding)
    end
  end)
  scope.connect(UIS.WindowFocusReleased, kit.cancelCapture)
  function kit.feedback(lifetime, target, paint, enabled)
    local hovered, held = false, nil
    local function refresh()
      local allowed = not kit.isBlocked(target) and (not enabled or enabled())
      paint(allowed and (hovered or held ~= nil), allowed and held ~= nil)
    end
    local function reset()
      hovered, held = false, nil
      refresh()
    end
    local function release(input)
      if held == input then
        if held.UserInputType == Enum.UserInputType.Touch then
          hovered = false
        end
        held = nil
        refresh()
      end
    end
    feedback[release] = reset
    lifetime.add(function() feedback[release] = nil end)
    lifetime.connect(target.MouseEnter, function()
      hovered = true
      refresh()
    end)
    lifetime.connect(target.MouseLeave, function()
      hovered = false
      refresh()
    end)
    lifetime.connect(target.InputBegan, function(input)
      if held or kit.isBlocked(target) or (enabled and not enabled()) then
        return
      end
      if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        if input.UserInputType == Enum.UserInputType.Touch then
          hovered = false
        end
        held = input
        refresh()
      end
    end)
    return refresh, reset
  end
  scope.connect(UIS.InputEnded, function(input)
    for release in pairs(feedback) do
      release(input)
    end
  end)
  scope.connect(UIS.WindowFocusReleased, function()
    for _, reset in pairs(feedback) do
      reset()
    end
  end)
  function kit.childScope() return (constructing or scope).child() end
  local function control(parent, definition, height, class)
    definition = definition or {}
    assert(not definition.desktopOnly or desktop, "Desktop-only UI is unavailable in mobile mode")
    assert(not definition.mobileOnly or not desktop, "Mobile-only UI is unavailable in desktop mode")
    local root = inst(class or "Frame", {
      Name = definition.name or definition.key or definition.kind or "Control",
      Size = definition.size or UDim2.new(1, -8, 0, height),
      BackgroundColor3 = C.card,
      BackgroundTransparency = 0.1,
      ZIndex = 6,
    }, parent)
    kit.corner(root, Theme.RADIUS.card)
    local border = kit.stroke(root)
    local childScope = kit.childScope()
    local childMotion = kit.createMotion(childScope)
    local handle = { Root = root, Border = border, scope = childScope, motion = childMotion, enabled = true }
    childScope.add(root)
    childScope.connect(root.Destroying, childScope.destroy)
    local activeTargets = {}
    function handle.attachFeedback(target)
      kit.feedback(childScope, target, function(active, pressed)
        if definition.kind == "label" or definition.kind == "divider" then
          return
        end
        activeTargets[target] = active and (pressed and 2 or 1) or nil
        local strength = 0
        for _, value in pairs(activeTargets) do
          strength = math.max(strength, value)
        end
        root:SetAttribute("ExodusBorderHover", strength)
      end, function() return handle.enabled end)
    end
    controlOwners[root] = handle
    handle.attachFeedback(root)
    childScope.add(function() controlOwners[root] = nil end)
    function handle.setEnabled(enabled)
      handle.enabled = enabled == true
      root.Active = handle.enabled
      if not handle.enabled and capture and capture.owner == handle then
        kit.cancelCapture()
      end
      for _, descendant in ipairs(root:GetDescendants()) do
        if descendant:IsA("GuiButton") then
          descendant.Active = handle.enabled
          descendant.Selectable = handle.enabled
        end
        if descendant:IsA("TextBox") then
          descendant.TextEditable = handle.enabled
        end
      end
    end
    function handle.setVisible(visible) root.Visible = visible == true end
    function handle.destroy() childScope.destroy() end
    function handle.isAlive() return childScope.alive end
    if definition.enabled == false then
      handle.setEnabled(false)
    end
    return handle
  end
  local function title(handle, definition, rightSpace, height)
    definition = table.clone(definition)
    definition.title = Localization.translate(definition.title)
    definition.text = Localization.translate(definition.text)
    definition.description = Localization.translate(definition.description, true)
    local root = handle.Root
    local hasDescription = definition.description and definition.description ~= ""
    local caption = kit.typography(root, definition.title or definition.text, "control", {
      Name = "Title",
      Position = UDim2.fromOffset(14, hasDescription and 5 or 0),
      Size = UDim2.new(1, -(28 + (rightSpace or 0)), 0, hasDescription and 18 or height),
    })
    local description
    if hasDescription then
      description = kit.typography(root, definition.description, "description", {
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
  local function button(parent, label, properties)
    local props = {
      Text = tostring(Localization.translate(label)),
      TextColor3 = C.text,
      TextSize = TEXT.control,
      Font = FONT.strong,
      BackgroundColor3 = C.inputBg,
      ZIndex = 10,
      Selectable = true,
    }

    for key, value in pairs(properties or {}) do
      props[key] = value
    end
    local root = inst("TextButton", props, parent)
    kit.corner(root)
    if props.BackgroundTransparency ~= 1 then
      kit.stroke(root)
    end
    return root
  end
  function kit.openModal(definition)
    assert(scope.alive, "Toolkit is destroyed")
    definition = definition or {}
    local previous = { close = modalClose, root = modalRoot, scope = modalScope }
    kit.suspend()
    local owner = (modalScope or scope).child()
    modalScope = owner
    local playerGui = options.parent and options.parent.Parent
    if not playerGui then
      modalScope = nil
      owner.destroy()
      kit.resume()
      return nil
    end
    local closed, presented, busy = false, false, false
    local function closeModal(confirmed)
      if closed then
        return
      end
      closed = true
      owner.destroy()
      if definition.onClose then
        definition.onClose(confirmed == true)
      end
    end
    modalClose = closeModal
    owner.add(function()
      local notify = presented and not closed
      closed = true
      if modalScope == owner then
        if previous.scope and previous.scope.alive then
          modalScope, modalClose, modalRoot = previous.scope, previous.close, previous.root
          for owned in pairs(motions) do
            owned.resume()
          end
        else
          modalScope, modalClose, modalRoot = nil, nil, nil
          if scope.alive then
            kit.resume()
          end
        end
      end
      if notify and definition.onClose then
        definition.onClose(false)
      end
    end)
    local ok, result = xpcall(function()
      local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(800, 600)
      local width = math.min(definition.width or 420, math.max(definition.minWidth or 280, viewport.X - 24))
      local height = definition.height or (definition.render and 280 or 200)
      local portal = inst("ScreenGui", {
        Name = definition.name or "ExodusModal",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = Theme.DISPLAY_ORDER,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
      }, playerGui)
      owner.add(portal)
      local depth = previous.scope and (previous.scope.modalDepth or 0) + 1 or 0
      owner.modalDepth = depth
      owner.add(Runtime.mountLayer(portal, playerGui, Theme.SCREEN_LAYERS.modal + depth))
      local backdrop = inst("TextButton", {
        Name = "ModalBlocker",
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = definition.overlayTransparency or 0.35,
        Text = "",
        Active = true,
        ZIndex = 1,
      }, portal)
      local panel = inst("CanvasGroup", {
        Name = "Panel",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = C.card,
        BackgroundTransparency = 0.02,
        ZIndex = 3,
      }, portal)
      modalRoot = panel
      inst("UIScale", { Scale = math.min(1, math.max(0.1, (viewport.X - 24) / width), math.max(0.1, (viewport.Y - 24) / height)) }, panel)
      if definition.blur ~= false then
        -- Newer clients provide backdrop blur for 2D UI. Keep a scene blur
        -- fallback for executors/clients that do not expose this modifier.
        local created, modifier = pcall(Instance.new, "UIBlur")
        local supported = false
        if created then
          owner.add(modifier)
          supported = pcall(function()
            modifier.Strength = Enum.UIBlurStrength.Heavy
            modifier.Color = Color3.new(1, 1, 1)
            modifier.Transparency = 1
            modifier.Parent = backdrop
          end)
          if not supported then
            owner.remove(modifier)
          end
        end
        if not supported then
          local blur = Instance.new("BlurEffect")
          owner.add(blur)
          blur.Name, blur.Size = "ExodusModalBlur", definition.blurSize or 18
          blur.Parent = game:GetService("Lighting")
        end
      end
      owner.connect(backdrop.Activated, function()
        if modalScope == owner and definition.dismissOnOutside == true then
          closeModal(false)
        end
      end)
      kit.corner(panel, Theme.RADIUS.panel)
      kit.stroke(panel)
      kit.typography(panel, definition.title or "Modal", "page", {
        Name = "Title",
        Position = UDim2.fromOffset(18, 14),
        Size = UDim2.new(1, -80, 0, 30),
        TextSize = TEXT.title,
        Font = FONT.strong,
        ZIndex = 5,
      })
      local close = button(panel, "", { Name = "Close", Position = UDim2.new(1, -48, 0, 12), Size = UDim2.fromOffset(32, 30), TextSize = 20, ZIndex = 6 })
      kit.icon(close, "close", { Size = UDim2.fromOffset(14, 14) })
      owner.connect(close.Activated, function() closeModal(false) end)
      local content = inst("ScrollingFrame", {
        CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = Theme.SCROLLBAR,
        ScrollBarImageColor3 = C.accent,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        BorderSizePixel = 0,
        Name = "Content",
        Position = UDim2.fromOffset(18, 54),
        Size = UDim2.new(1, -36, 1, -122),
        BackgroundTransparency = 1,
        ZIndex = 4,
      }, panel)
      local handle = { scope = owner, close = closeModal, content = content, panel = panel, kit = kit, controls = {} }
      function handle.getValues()
        local values = {}
        for id, control in pairs(handle.controls) do
          if control.getValue then
            values[id] = control.getValue()
          end
        end
        return values
      end
      local contentLayout
      if definition.description or definition.components then
        inst("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, content)
        contentLayout = inst(
          "UIListLayout",
          { Padding = UDim.new(0, Theme.CARD_GAP), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center },
          content
        )
        if definition.description then
          kit.typography(content, definition.description, "description", {
            Name = "Description",
            Size = UDim2.new(1, -8, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            TextWrapped = true,
            TextTruncate = Enum.TextTruncate.None,
            TextYAlignment = Enum.TextYAlignment.Top,
            LayoutOrder = 0,
            ZIndex = 5,
          })
        end
        for index, component in ipairs(definition.components or {}) do
          local id = component.id or component.key or tostring(index)
          assert(not handle.controls[id], "Duplicate modal control: " .. id)
          local draft = table.clone(component)
          if component.live ~= true then
            if draft.value == nil and draft.key then
              draft.value = read(draft.key)
            end
            draft.key = nil
          end
          local control = assert(kit.Components[component.kind], "Unknown modal component")(content, draft)
          control.Root.LayoutOrder = index
          handle.controls[id] = control
          owner.add(control, control.destroy)
        end
      end
      local actions = definition.actions
        or {
          { id = "cancel", label = "Cancelar" },
          { id = "confirm", label = "Concluir", primary = true },
        }
      local slot = math.max(1, math.floor((width - 36 - (#actions - 1) * 8) / math.max(1, #actions)))
      local actionWidths, totalWidth = {}, math.max(0, #actions - 1) * 8
      for index, action in ipairs(actions) do
        actionWidths[index] = math.min(action.width or 112, slot)
        totalWidth += actionWidths[index]
      end
      local actionX = width - 18 - totalWidth
      for index, action in ipairs(actions) do
        local size, x = actionWidths[index], actionX
        actionX += size + 8
        local item = button(panel, action.label or action.id, {
          Name = "Action_" .. tostring(action.id),
          Position = UDim2.new(0, x, 1, -52),
          Size = UDim2.fromOffset(size, 34),
          BackgroundColor3 = action.primary and C.accent or C.inputBg,
          ZIndex = 6,
        })
        owner.connect(item.Activated, function()
          if modalScope ~= owner or busy then
            return
          end
          busy, item.Active = true, false
          local ok, accepted = pcall(function()
            local result = definition.onAction and definition.onAction(action.id, closeModal, handle)
            if not owner.alive then
              return false
            end
            if result ~= false and action.primary and definition.onConfirm then
              result = definition.onConfirm(handle.getValues(), handle)
            end
            return result
          end)
          busy = false
          if not owner.alive then
            return
          end
          item.Active = true
          if not ok then
            if options.notify then
              options.notify(tostring(accepted), true)
            end
            return
          end
          if accepted ~= false then
            closeModal(action.primary == true)
          end
        end)
      end
      if definition.render then
        definition.render(content, handle)
      end
      local function resize()
        if not owner.alive then
          return
        end
        local camera = workspace.CurrentCamera
        local view = camera and camera.ViewportSize or viewport
        if contentLayout and definition.height == nil and not definition.render then
          height = math.clamp(
            contentLayout.AbsoluteContentSize.Y + 130,
            definition.minHeight or 170,
            math.max(definition.minHeight or 170, math.min(520, view.Y - 32))
          )
          panel.Size = UDim2.fromOffset(width, height)
        end
        panel:FindFirstChildOfClass("UIScale").Scale = math.max(0.1, math.min(1, (view.X - 24) / width, (view.Y - 24) / height))
      end
      if contentLayout then
        owner.connect(contentLayout:GetPropertyChangedSignal("AbsoluteContentSize"), resize)
      end
      if workspace.CurrentCamera then
        owner.connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), resize)
      end
      resize()
      owner.defer(resize)
      presented = true
      return handle
    end, function(reason) return debug.traceback(tostring(reason), 2) end)
    if not ok then
      owner.destroy()
      error(result, 0)
    end
    return result
  end
  local function hsvColor(hue, saturation, value) return Color3.fromHSV(math.clamp(hue, 0, 1), math.clamp(saturation, 0, 1), math.clamp(value, 0, 1)) end
  local function safeHSV(value)
    local colorValue = typeof(value) == "Color3" and value or Color3.new(1, 1, 1)
    local ok, hue, saturation, brightness = pcall(function() return colorValue:ToHSV() end)
    if not ok then
      return 0, 0, 1
    end
    return hue, saturation, brightness
  end
  local function colorValue(value)
    if type(value) ~= "table" then
      value = { r = 1, g = 1, b = 1, a = 1 }
    end
    return Color3.new(math.clamp(tonumber(value.r) or 1, 0, 1), math.clamp(tonumber(value.g) or 1, 0, 1), math.clamp(tonumber(value.b) or 1, 0, 1)),
      math.clamp(tonumber(value.a) or 1, 0, 1)
  end
  function kit.openColorModal(initial, onCommit)
    local originalColor, originalAlpha = colorValue(initial)
    local hue, saturation, brightness = safeHSV(originalColor)
    local alpha, current = originalAlpha, nil
    return kit.openModal({
      title = "Cor",
      width = 410,
      height = 414,
      minWidth = 410,
      minHeight = 414,
      actions = {
        { id = "cancel", label = "Cancelar", width = 120 },
        { id = "confirm", label = "Concluir", width = 120, primary = true },
      },
      onAction = function(id)
        if id == "confirm" and onCommit then
          kit.confirming = true
          local ok, accepted = pcall(onCommit, current())
          kit.confirming = false
          if not ok then
            error(accepted, 0)
          end
          return accepted
        end
      end,
      render = function(_, modal)
        local panel, scope = modal.panel, modal.scope
        local panelWidth = panel.Size.X.Offset
        local previewOld = inst(
          "Frame",
          { Name = "Previous", Position = UDim2.new(1, -116, 0, 58), Size = UDim2.fromOffset(42, 22), BackgroundColor3 = originalColor, ZIndex = 5 },
          panel
        )
        local previewNew = inst(
          "Frame",
          { Name = "Current", Position = UDim2.new(1, -70, 0, 58), Size = UDim2.fromOffset(42, 22), BackgroundColor3 = originalColor, ZIndex = 5 },
          panel
        )
        kit.corner(previewOld, 6)
        kit.corner(previewNew, 6)
        kit.stroke(previewOld)
        kit.stroke(previewNew)
        local hueTrack = inst("Frame", {
          Name = "Hue",
          Position = UDim2.fromOffset(18, 270),
          Size = UDim2.new(1, -36, 0, 14),
          BackgroundColor3 = Color3.new(1, 1, 1),
          Active = true,
          ZIndex = 6,
        }, panel)
        kit.corner(hueTrack, 7)
        local spectrum = {}
        for index = 0, 6 do
          spectrum[#spectrum + 1] = ColorSequenceKeypoint.new(index / 6, hsvColor(index / 6, 1, 1))
        end
        inst("UIGradient", { Color = ColorSequence.new(spectrum) }, hueTrack)
        text(panel, "Matiz", { Position = UDim2.fromOffset(18, 246), Size = UDim2.new(1, -36, 0, 18), TextColor3 = C.subtext, ZIndex = 5 })
        local square = inst("Frame", {
          Name = "SaturationValue",
          Position = UDim2.fromOffset(18, 58),
          Size = UDim2.fromOffset(230, 180),
          BackgroundColor3 = hsvColor(hue, 1, 1),
          Active = true,
          ZIndex = 7,
        }, panel)
        local white = inst("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0, ZIndex = 8 }, square)
        local _whiteGradient = inst("UIGradient", {
          Color = ColorSequence.new(Color3.new(1, 1, 1)),
          Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
          Rotation = 0,
        }, white)
        local black = inst("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0, ZIndex = 9 }, square)
        inst("UIGradient", {
          Color = ColorSequence.new(Color3.new(0, 0, 0)),
          Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }),
          Rotation = 90,
        }, black)
        kit.corner(square, 5)
        local squareCursor = inst(
          "Frame",
          { Name = "Cursor", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(12, 12), BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 11 },
          square
        )
        kit.corner(squareCursor, 6)
        kit.stroke(squareCursor, Color3.new(0, 0, 0), 2)
        local hueCursor = inst(
          "Frame",
          { Name = "Cursor", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(8, 22), BackgroundColor3 = C.text, ZIndex = 12 },
          hueTrack
        )
        kit.corner(hueCursor, 4)
        kit.stroke(hueCursor, C.inputBg, 1)
        local hex = inst("TextBox", {
          Name = "Hex",
          Text = "",
          ClearTextOnFocus = false,
          PlaceholderText = "#RRGGBB",
          Position = UDim2.fromOffset(264, 120),
          Size = UDim2.fromOffset(math.max(40, panelWidth - 282), 32),
          BackgroundColor3 = C.inputBg,
          TextColor3 = C.text,
          TextSize = TEXT.body,
          Font = FONT.strong,
          ZIndex = 10,
        }, panel)
        kit.corner(hex)
        kit.stroke(hex)
        local opacityTrack = inst("Frame", {
          Name = "Opacity",
          Position = UDim2.fromOffset(18, 324),
          Size = UDim2.fromOffset(panelWidth - 36, 18),
          BackgroundColor3 = Color3.new(1, 1, 1),
          Active = true,
          ZIndex = 6,
        }, panel)
        kit.corner(opacityTrack, 9)
        kit.stroke(opacityTrack)
        local opacityGradient = inst("UIGradient", {
          Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, originalColor), ColorSequenceKeypoint.new(1, originalColor) }),
          Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }),
        }, opacityTrack)
        local opacityCursor = inst(
          "Frame",
          { Name = "Cursor", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(18, 26), BackgroundColor3 = C.text, ZIndex = 8 },
          opacityTrack
        )
        kit.corner(opacityCursor, 9)
        kit.stroke(opacityCursor, Color3.new(0, 0, 0), 1)
        local opacityText =
          text(panel, "Opacidade", { Position = UDim2.fromOffset(18, 298), Size = UDim2.new(1, -36, 0, 20), TextColor3 = C.subtext, ZIndex = 5 })
        current = function()
          local c = hsvColor(hue, saturation, brightness)
          return { r = c.R, g = c.G, b = c.B, a = alpha }, c
        end
        local function refresh()
          local _, c = current()
          square.BackgroundColor3 = hsvColor(hue, 1, 1)
          previewNew.BackgroundColor3 = c
          previewNew.BackgroundTransparency = 1 - alpha
          if UIS:GetFocusedTextBox() ~= hex then
            hex.Text = "#" .. c:ToHex():upper()
          end
          squareCursor.Position = UDim2.fromScale(saturation, 1 - brightness)
          hueCursor.Position = UDim2.new(hue, 0, 0.5, 0)
          opacityCursor.Position = UDim2.new(alpha, 0, 0.5, 0)
          opacityText.Text = string.format("Opacidade  %d%%", math.floor(alpha * 100 + 0.5))
          opacityGradient.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, c), ColorSequenceKeypoint.new(1, c) })
        end
        scope.connect(hex.FocusLost, function()
          local value = hex.Text:gsub("#", "")
          if value:match("^%x%x%x%x%x%x$") then
            hue, saturation, brightness = Color3.fromHex(value):ToHSV()
          end
          hex.Text = "#" .. hsvColor(hue, saturation, brightness):ToHex():upper()
          refresh()
        end)
        local function drag(target, callback)
          Runtime.bindDrag(scope, target, function(input) callback(input.Position) end)
        end
        drag(square, function(position)
          local p, s = square.AbsolutePosition, square.AbsoluteSize
          saturation = math.clamp((position.X - p.X) / math.max(1, s.X), 0, 1)
          brightness = 1 - math.clamp((position.Y - p.Y) / math.max(1, s.Y), 0, 1)
          refresh()
        end)
        drag(hueTrack, function(position)
          local p, size = hueTrack.AbsolutePosition, hueTrack.AbsoluteSize
          hue = math.clamp((position.X - p.X) / math.max(1, size.X), 0, 1)
          refresh()
        end)
        drag(opacityTrack, function(position)
          local p, s = opacityTrack.AbsolutePosition, opacityTrack.AbsoluteSize
          alpha = math.clamp((position.X - p.X) / math.max(1, s.X), 0, 1)
          refresh()
        end)
        refresh()
      end,
    })
  end
  local function hitbox(handle, callback, height)
    local root = button(handle.Root, "", {
      Name = "CardHitbox",
      Size = UDim2.new(1, 0, height and 0 or 1, height or 0),
      BackgroundTransparency = 1,
      ZIndex = 10,
    })
    local scale = inst("UIScale", { Scale = 1 }, handle.Root)
    handle.scope.connect(root.Activated, function()
      if not handle.enabled or kit.isBlocked(handle) then
        return
      end
      handle.motion.play(scale, "press", { Scale = 0.97 }, function() handle.motion.play(scale, "feedback", { Scale = 1 }) end)
      callback()
    end)
    return root
  end
  local function commit(handle, definition, value)
    if not handle.enabled or kit.isBlocked(handle) and not kit.confirming then
      return false
    end
    if definition.key and options.write and options.write(definition.key, value) == false then
      if options.notify then
        options.notify("Unable to update " .. tostring(definition.title or definition.key), true)
      end
      return false
    end
    if definition.key and options.read and not equal(options.read(definition.key), value) then
      return false
    end
    local result
    if definition.onChange then
      result = definition.onChange(value)
    end
    if result == false and not definition.key then
      return false
    end
    return true
  end
  local function shortcut(handle, key, xOffset, topAligned)
    if not key or not desktop then
      return
    end
    local cap = button(handle.Root, keyName(read(key)), {
      Name = "Shortcut_" .. key,
      Position = topAligned and UDim2.new(1, xOffset or -108, 0, 10) or UDim2.new(1, xOffset or -108, 0.5, -13),
      Size = UDim2.fromOffset(40, 26),
      BackgroundColor3 = C.btnDark,
      TextSize = 11,
      ZIndex = 12,
    })
    local function paint(value) cap.Text = keyName(value) end
    bind(handle, key, paint)
    handle.scope.connect(cap.Activated, function()
      if not handle.enabled or kit.isBlocked(handle) then
        return
      end
      kit.cancelCapture()
      cap.Text = "..."
      if inputMode == "gamepad" and options.notify then
        options.notify("Pressione um botão do controle. B cancela a captura.", false, { category = "system" })
      end
      capture = {
        restore = function()
          if cap.Parent then
            paint(read(key))
          end
        end,
        owner = handle,
        pick = function(value)
          if options.validateShortcut then
            local ok, reason = options.validateShortcut(key, value)
            if not ok then
              if options.notify then
                options.notify(reason or "Shortcut already assigned", true, { category = "system" })
              end
              return
            end
          end
          if not options.write or options.write(key, value) ~= false then
            paint(value)
          end
        end,
      }

      if options.onCapture then
        options.onCapture(true)
      end
    end)
    handle.scope.add(function()
      if capture and capture.owner == handle then
        kit.cancelCapture()
      end
    end)
  end
  local context = {
    scope = kit.childScope,
    drags = drags,
    kit = kit,
    Theme = Theme,
    Runtime = Runtime,
    UIS = UIS,
    RunService = RunService,
    options = options,
    components = components,
    C = C,
    FONT = FONT,
    TEXT = TEXT,
    inst = inst,
    text = text,
    control = control,
    title = title,
    button = button,
    hitbox = hitbox,
    commit = commit,
    shortcut = shortcut,
    bind = bind,
    read = read,
    finite = finite,
    choiceValue = choiceValue,
    choiceLabel = choiceLabel,
    keyName = keyName,
    popup = popup,
  }

  for _, installer in ipairs(Installers) do
    local previous = table.clone(components)
    installer.install(context)
    for name, factory in pairs(previous) do
      assert(components[name] == factory, "Component already registered: " .. name)
    end
    for name, factory in pairs(components) do
      assert(type(name) == "string" and type(factory) == "function", "Invalid component factory")
      if not previous[name] then
        components[name] = function(parent, definition)
          assert(scope.alive and parent, "Component parent and live toolkit required")
          definition = table.clone(definition or {})
          definition.kind = definition.kind or name
          local previousOwner = constructing
          local owner = (previousOwner or scope).child()
          constructing = owner
          local ok, result = pcall(function()
            local handle = factory(parent, definition)
            assert(type(handle) == "table" and handle.Root and handle.scope, "Invalid component handle: " .. name)
            assert(
              type(handle.setEnabled) == "function" and type(handle.setVisible) == "function" and type(handle.destroy) == "function",
              "Incomplete component lifecycle: " .. name
            )
            handle.setEnabled(definition.enabled ~= false)
            return handle
          end)
          constructing = previousOwner
          if not ok then
            owner.destroy()
            error(result, 0)
          end
          result.scope.add(function() owner.destroy() end)
          result.isAlive = result.isAlive or function() return result.scope.alive end
          return result
        end
      end
    end
  end
  components.tabs = components.segmented
  components.click = components.button
  components.scroll = components.slider
  components.off_on = components.toggle
  components.keybind_selector = function(parent, definition)
    assert(desktop, "Keybind controls are unavailable in mobile mode; enable PC UI in settings")
    return components.button(parent, definition)
  end
  return kit
end

function UIKit.create(options)
  options = options or {}
  local scope = options.scope and options.scope.child() or Runtime.scope()
  local ok, result = xpcall(function() return create(options, scope) end, function(reason) return debug.traceback(tostring(reason), 2) end)
  if not ok then
    scope.destroy()
    error(result, 0)
  end
  return result
end

-- contract
UIKit.__contract = {
  access = { methods = { configure = "infrastructure.write" } },
  provides = { "configure", "setup", "create" },
  requires = {
    Primitives = "uiprimitives",
    Events = "events",
    Localization = "uilocalization",
    InputMode = "uiinputmode",
    Theme = "uitheme",
    Appearance = "uiappearance",
    Runtime = "uiruntime",
    Icons = "uiicons",
  },
  requiresData = { Theme = { "tokens" } },
  requiresMethods = {
    Primitives = { "instance" },
    Events = { "create" },
    Localization = { "translate" },
    InputMode = { "get" },
    Appearance = { "borderColor", "interactionColor", "borderGradient" },
    Runtime = { "scope", "motion", "isVisible", "bindDrag", "mountLayer" },
    Icons = { "create" },
  },
}

return UIKit
