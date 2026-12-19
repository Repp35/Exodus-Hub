-- [[ ui/kit: construction primitives, control shell, bindings, capture ]]
--!optimize 2
--
-- kit.create(options) -> kit. options: scope, parent (window ScreenGui),
-- api, state (ui/state adapter), desktop, inputMode, reducedMotion,
-- notify(message, important, event), choices(source), onCapture(active),
-- miniScale/miniLocked/miniAllowed ({read, observe}), abilitiesEnabled(),
-- write(key, value) override (ability gate), validateShortcut(key, binding).
-- Components live in ui/components/* and install into kit.Components;
-- every component handle is { Root, scope, motion, enabled, locked,
-- lockedChildren, setEnabled, setVisible, destroy, isAlive, setValue?,
-- getValue?, activate?, ... }.
-- Locked components: declaration locked=true (lockedChildren=true lets the
-- disclosure open; default false). A locked component is dimmed with a
-- padlock badge, has no hover/press, and cannot be changed by click,
-- hitbox, shortcut, keybind/shortcut capture, slider/dropdown/input/
-- color/selection/toggle/button or custom action; setEnabled never
-- unlocks it. kit.isLocked(handle) / Kit.isLockedDefinition(definition)
-- expose the state (Pages.validate / disclosure owners consult these).
-- Joined components: a host declaration may carry
--   with = { { kind = "color", key = ..., default = ... }, ... }
-- compact parts rendered right-aligned inside the host card, each with
-- its own key/config. Compatible part kinds: color/colorPicker, toggle,
-- checkbox, keybind, button/click, input/textInput, number (1-3 parts;
-- shortcutKey only on toggle/checkbox/button/keybind parts; parts take
-- no children/with/parent*/mobileOnly/desktopOnly/visibleWhen/
-- description -- they inherit the host's restrictions). Compatible hosts:
-- row (empty host: title/description only), label, group, button, toggle,
-- checkbox, keybind, slider, input, number, dropdown, segmented,
-- selection, multiSelect, rate_selector, color. Host locked/disabled
-- propagates to parts; a part's own locked only locks that part. Host
-- shortcut/children/disclosure keep working. The config schema walks
-- `with` parts like `children` (key+default), so a part default registers
-- its key; Pages.validate and indeed/validate.py mirror this contract.
-- This is also the api.ui surface handed to kind="custom" components,
-- together with ui/motion, ui/theme (color) and ui/spec (fixed UI).

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local Motion = import("ui/motion")
local State = import("ui/state")
local Icons = import("ui/icons")
local Blur = import("ui/blur")
local Locale = import("ui/localization")
local UIS = game:GetService("UserInputService")

local Kit = {}
local T, FONT, TEXT = Theme.current, Spec.FONT, Spec.TEXT

local function finite(value)
  local number = tonumber(value)
  return number and number == number and number > -math.huge and number < math.huge and number or nil
end
Kit.finite = finite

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
Kit.equal = equal

function Kit.choiceValue(choice)
  return type(choice) == "table" and choice.value or choice
end

function Kit.choiceLabel(choice, localize)
  local value = type(choice) == "table" and (choice.label or choice.value) or choice
  return tostring(localize ~= false and Locale.translate(value) or value)
end

local KEY_NAMES = {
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
function Kit.keyName(value)
  if value == nil or value == Enum.KeyCode.Unknown then
    return "—"
  end
  local name = typeof(value) == "EnumItem" and value.Name or tostring(value)
  return KEY_NAMES[name] or name
end

-- Normalize a keybind value/default: EnumItem stays, "F" -> Enum.KeyCode.F.
function Kit.keyBinding(value)
  if typeof(value) == "EnumItem" then
    return value
  end
  if type(value) == "string" and value ~= "" then
    local ok, key = pcall(function()
      return Enum.KeyCode[value]
    end)
    if ok and key then
      return key
    end
  end
  return Enum.KeyCode.Unknown
end

-- Normalize a color value/default to { r, g, b, a } in 0..1. Accepts
-- Color3, { r, g, b, a } and the SPEC array form { 255, 0, 0 }.
function Kit.colorValue(value)
  if typeof(value) == "Color3" then
    return { r = value.R, g = value.G, b = value.B, a = 1 }
  end
  value = type(value) == "table" and value or {}
  local array = value[1] ~= nil
  local function channel(named, index)
    local raw = finite(array and value[index] or value[named])
    if raw == nil then
      return 1
    end
    if array and raw > 1 then
      raw /= 255
    end
    return math.clamp(raw, 0, 1)
  end
  return { r = channel("r", 1), g = channel("g", 2), b = channel("b", 3), a = channel("a", 4) }
end

Kit.isVisible = State.isVisible

-- Locked / joined-component contract, shared with validation.
function Kit.isLockedDefinition(definition)
  return type(definition) == "table" and definition.locked == true
end
Kit.WITH_PART_KINDS = {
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
Kit.WITH_HOST_KINDS = {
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

-- Pointer drag bound to a target's bounds (sliders, minis, color square).
function Kit.drag(scope, target, onChange, canStart)
  local owner
  local function release()
    owner = nil
  end
  local function available()
    return target.Parent ~= nil and State.isVisible(target) and (not canStart or canStart())
  end
  local function startsOnTarget(input)
    local point, position, size = input.Position, target.AbsolutePosition, target.AbsoluteSize
    if point.X < position.X or point.Y < position.Y or point.X > position.X + size.X or point.Y > position.Y + size.Y then
      return false
    end
    local gui = target:FindFirstAncestorOfClass("PlayerGui") or target:FindFirstAncestorOfClass("CoreGui")
    if not gui then
      return true
    end
    local ok, objects = pcall(function()
      return gui:GetGuiObjectsAtPosition(point.X, point.Y)
    end)
    if not ok or type(objects) ~= "table" or #objects == 0 then
      return true
    end
    for _, object in ipairs(objects) do
      if object == target or object:IsDescendantOf(target) then
        return true
      end
      if object:IsA("GuiButton") and object.Active and not target:IsDescendantOf(object) then
        return false
      end
    end
    return true
  end
  scope.connect(UIS.InputBegan, function(input)
    if owner or not available() then
      return
    end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
      return
    end
    if startsOnTarget(input) then
      owner = input
      onChange(input)
    end
  end)
  scope.connect(UIS.InputChanged, function(input)
    if not owner then
      return
    end
    if not available() or owner.UserInputState == Enum.UserInputState.End or owner.UserInputState == Enum.UserInputState.Cancel then
      release()
      return
    end
    if owner.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement then
      if not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
        release()
        return
      end
      onChange(input)
    elseif input == owner then
      onChange(input)
    end
  end)
  scope.connect(UIS.InputEnded, function(input)
    if input == owner then
      release()
    end
  end)
  scope.connect(UIS.WindowFocusReleased, release)
  scope.add(release)
  return release
end

-- World markers (ESP labels/highlights), animated through ui/motion.
local markerScopes = setmetatable({}, { __mode = "k" })
Kit.markers = {}
function Kit.markers.label(name, parent)
  local label = Instance.new("TextLabel")
  label.Name = name
  label.BackgroundTransparency = 1
  label.BorderSizePixel = 0
  Spec.applyFont(label, "strong")
  label.TextColor3 = T.Text
  label.TextTruncate = Enum.TextTruncate.None
  label.TextWrapped = false
  label.TextXAlignment = Enum.TextXAlignment.Center
  label.TextYAlignment = Enum.TextYAlignment.Center
  label.Parent = parent
  return label
end
function Kit.markers.billboard(name, adornee, parent)
  local gui = Instance.new("BillboardGui")
  gui.Name = name
  gui.Adornee = adornee
  gui.AlwaysOnTop = true
  gui.LightInfluence = 0
  gui.MaxDistance = 0
  gui.Size = UDim2.fromOffset(260, 24)
  gui.Parent = parent
  return gui
end
function Kit.markers.highlight(esp, name, adornee, color)
  local highlight = Instance.new("Highlight")
  highlight:SetAttribute("UIComponent", true)
  highlight.Name = name
  highlight.Adornee = adornee
  highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
  highlight.FillColor = color
  highlight.FillTransparency = 1
  highlight.OutlineColor = color
  highlight.OutlineTransparency = 1
  highlight.Parent = adornee
  local scope = import("core/lifetime").scope()
  markerScopes[highlight] = scope
  Motion.create(scope).play(highlight, 0.18, { FillTransparency = esp.FillTransparency, OutlineTransparency = esp.OutlineTransparency })
  return highlight
end
function Kit.markers.destroy(marker)
  if not marker then
    return
  end
  local gui, highlight = marker.Gui, marker.Highlight
  local scope = import("core/lifetime").scope()
  local motion = Motion.create(scope)
  if gui and gui.Parent then
    for _, label in ipairs(gui:GetDescendants()) do
      if label:IsA("TextLabel") then
        motion.play(label, 0.16, { TextTransparency = 1 })
      end
    end
  end
  if highlight and highlight.Parent then
    motion.play(highlight, 0.16, { FillTransparency = 1, OutlineTransparency = 1 })
  end
  scope.delay(0.18, function()
    if gui then
      pcall(function()
        gui:Destroy()
      end)
    end
    if highlight then
      pcall(function()
        highlight:Destroy()
      end)
    end
    if highlight and markerScopes[highlight] then
      markerScopes[highlight].destroy()
      markerScopes[highlight] = nil
    end
    scope.destroy()
  end)
end

-- Drag a target by handle(s) with threshold + viewport clamp.
-- opts: onDragEnd(), onDragMove(), canDrag(input) -> boolean,
-- coordinateScale() -> number, viewport() -> Vector2.
-- Returns isDragging() (true while dragging and until release settles).
function Kit.makeDraggable(scope, handles, target, opts)
  opts = opts or {}
  handles = typeof(handles) == "Instance" and { handles } or handles
  local activeHandle, dragInput, dragOffX, dragOffY = nil, nil, 0, 0
  local state, wasDragged, startX, startY = "Idle", false, 0, 0
  for _, handle in ipairs(handles) do
    scope.connect(handle.InputBegan, function(input)
      if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
        return
      end
      if not State.isVisible(handle) or opts.canDrag and not opts.canDrag(input) then
        return
      end
      if state ~= "Idle" then
        return
      end
      activeHandle = handle
      state, wasDragged, dragInput = "Pressed", false, input
      local abs, anchor = target.AbsolutePosition, target.AnchorPoint
      dragOffX, dragOffY = input.Position.X - abs.X - target.AbsoluteSize.X * anchor.X, input.Position.Y - abs.Y - target.AbsoluteSize.Y * anchor.Y
      startX, startY = input.Position.X, input.Position.Y
    end)
  end
  scope.connect(UIS.InputChanged, function(input)
    if state == "Idle" or not dragInput then
      return
    end
    if not activeHandle or not State.isVisible(activeHandle) or opts.canDrag and not opts.canDrag(input) then
      state, dragInput, wasDragged, activeHandle = "Idle", nil, false, nil
      return
    end
    local isMouseDrag = dragInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement
    local isTouchDrag = dragInput.UserInputType == Enum.UserInputType.Touch and input == dragInput
    if not isMouseDrag and not isTouchDrag then
      return
    end
    local dx, dy = input.Position.X - startX, input.Position.Y - startY
    if state == "Pressed" and dx * dx + dy * dy >= Spec.DRAG_THRESHOLD_SQ then
      state, wasDragged = "Dragging", true
    end
    if state == "Dragging" then
      local camera = workspace.CurrentCamera
      local vp = opts.viewport and opts.viewport() or camera and camera.ViewportSize or Vector2.new(1920, 1080)
      local sz = target.AbsoluteSize
      local scale = math.max(opts.coordinateScale and opts.coordinateScale() or 1, 0.01)
      local parent = target.Parent
      local origin = parent and parent:IsA("GuiObject") and parent.AbsolutePosition or Vector2.zero
      local anchor = target.AnchorPoint
      local x, y = input.Position.X - dragOffX - sz.X * anchor.X, input.Position.Y - dragOffY - sz.Y * anchor.Y
      x = math.clamp(x, 0, math.max(0, vp.X - sz.X))
      y = math.clamp(y, 0, math.max(0, vp.Y - sz.Y))
      target.Position = UDim2.fromOffset((x + sz.X * anchor.X - origin.X) / scale, (y + sz.Y * anchor.Y - origin.Y) / scale)
      if opts.onDragMove then
        opts.onDragMove()
      end
    end
  end)
  local function releaseDrag()
    if state == "Idle" then
      return
    end
    state, dragInput, activeHandle = "Idle", nil, nil
    if wasDragged and opts.onDragEnd then
      opts.onDragEnd()
    end
    scope.defer(function()
      if state == "Idle" then
        wasDragged = false
      end
    end)
  end
  scope.add(function()
    state, dragInput, wasDragged, activeHandle = "Idle", nil, false, nil
  end)
  scope.connect(UIS.InputEnded, function(input)
    if input == dragInput then
      releaseDrag()
    end
  end)
  scope.connect(UIS.WindowFocusReleased, releaseDrag)
  for _, handle in ipairs(handles) do
    scope.connect(handle:GetPropertyChangedSignal("Visible"), function()
      if activeHandle == handle and not handle.Visible then
        releaseDrag()
      end
    end)
  end
  return function()
    return state == "Dragging" or wasDragged
  end
end

function Kit.create(options)
  local scope = assert(options.scope, "kit scope required")
  local api, state = options.api, assert(options.state, "kit state required")
  local desktop = options.desktop == true
  local inputMode = options.inputMode or State.inputMode()
  local bindings, components, drags, feedback = {}, {}, {}, {}
  local controlOwners = setmetatable({}, { __mode = "k" })
  local popup, capture, capturedInput = {}, nil, nil
  local shortcuts, actionHandles, states = {}, {}, {}
  local changedListeners = {}
  local constructing
  local kit = {
    Theme = Theme,
    Spec = Spec,
    Components = components,
    scope = scope,
    parent = options.parent,
    api = api,
    state = state,
    suspended = false,
    confirming = false,
    modal = nil, -- { scope, close, root, depth } while a modal is open
  }
  local motions = {}
  function kit.createMotion(lifetime)
    local owned = Motion.create(lifetime, { reduced = options.reducedMotion })
    motions[owned] = true
    lifetime.add(function()
      motions[owned] = nil
    end)
    return owned
  end
  kit.motion = kit.createMotion(scope)
  kit.icon = Icons.create
  kit.markers = Kit.markers
  kit.drag = Kit.drag
  kit.makeDraggable = Kit.makeDraggable
  kit.isVisible = State.isVisible
  kit.finite, kit.equal, kit.keyName, kit.keyBinding, kit.colorValue = finite, equal, Kit.keyName, Kit.keyBinding, Kit.colorValue
  kit.choiceValue, kit.choiceLabel = Kit.choiceValue, Kit.choiceLabel

  function kit.isDesktop()
    return desktop
  end
  function kit.getInputMode()
    return inputMode
  end
  function kit.isBlocked(handle)
    if not kit.suspended then
      return false
    end
    -- Suspension only exists while a modal owns it. A suspended kit
    -- with no live modal (open/close threw halfway, modal root was
    -- destroyed) is an invisible blocker on every toggle: heal it
    -- here instead of staying stuck until restart.
    local modal = kit.modal
    if not modal or not modal.scope.alive or modal.presented and (not modal.root or not modal.root.Parent) then
      kit.modal = nil
      kit.resume()
      return false
    end
    local root = type(handle) == "table" and handle.Root or handle
    return not (root and modal.root and (root == modal.root or root:IsDescendantOf(modal.root)))
  end
  -- Locked state of a handle/instance, including a locked ancestor card.
  -- Disclosure children of a locked owner are not locked by the owner
  -- (lockedChildren governs whether they may open at all).
  function kit.isLocked(handle)
    if type(handle) == "table" and handle.locked then
      return true
    end
    local current = type(handle) == "table" and handle.Root or handle
    while current do
      local owner = controlOwners[current]
      if owner and owner.locked then
        return true
      end
      if current.Name == "Children" and current.Parent and controlOwners[current.Parent] and controlOwners[current.Parent].locked then
        return false
      end
      current = current.Parent
    end
    return false
  end
  kit.isLockedDefinition = Kit.isLockedDefinition
  function kit.getPopupLayer()
    return kit.modal and Spec.SCREEN_LAYERS.modal + (kit.modal.depth or 0) + 0.5 or Spec.SCREEN_LAYERS.popup
  end
  function kit.getFocusRoot()
    if popup.root and popup.root.Parent then
      return popup.root
    end
    if kit.modal and kit.modal.root and kit.modal.root.Parent then
      return kit.modal.root
    end
    return options.parent
  end
  function kit.childScope()
    return (constructing or scope).child()
  end
  function kit.notify(...)
    if options.notify then
      return options.notify(...)
    end
  end

  local function read(key, fallback)
    return state.get(key, fallback)
  end
  kit.read = read
  function kit.write(key, value)
    if options.write then
      return options.write(key, value)
    end
    return state.set(key, value)
  end
  function kit.writePatch(patch)
    return state.setPatch(patch)
  end

  function kit.observe(callback)
    changedListeners[callback] = true
    local subscription = { Connected = true }
    function subscription:Disconnect()
      if self.Connected then
        self.Connected = false
        changedListeners[callback] = nil
      end
    end
    scope.add(subscription)
    return subscription
  end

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
  kit.bind = bind

  function kit.refresh(changes)
    if changes then
      for key in pairs(changes) do
        local listeners = bindings[key]
        if listeners then
          for refresh, handle in pairs(listeners) do
            if handle.scope.alive then
              refresh(read(key))
            end
          end
        end
      end
    else
      for key, listeners in pairs(bindings) do
        for refresh, handle in pairs(listeners) do
          if handle.scope.alive then
            refresh(read(key))
          end
        end
      end
    end
    for listener in pairs(changedListeners) do
      listener(changes)
    end
  end
  scope.add(state.observe(kit.refresh))

  function kit.instance(class, properties, parent)
    local object = Instance.new(class)
    local ok, reason = pcall(function()
      if object:IsA("GuiObject") then
        object.BorderSizePixel = 0
        object.AutoLocalize = false
      end
      if object:IsA("GuiButton") then
        object.AutoButtonColor = false
      end
      for key, value in pairs(properties or {}) do
        if key == "Font" and (typeof(value) == "FontFace" or typeof(value) == "Font") then
          object.FontFace = value
        elseif key ~= "Parent" then
          object[key] = value
        end
      end
      object.Parent = parent or properties and properties.Parent
    end)
    if not ok then
      object:Destroy()
      error(reason, 0)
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
    -- Every button answers the pointer the moment it lands: scale
    -- down on press, spring back on release/leave, and grow a touch
    -- under gamepad selection so focus is always visible. Hitboxes
    -- that cover a whole card are excluded -- the card itself scales.
    if
      class == "TextButton"
      and object.Name ~= "CardHitbox"
      and object.Name ~= "SpamButton"
      and object.Name ~= "ExodusFloatingButton"
      and object.Name ~= "SliderHitbox"
      and object.Name ~= "Disclosure"
      and object.Name ~= "PageInputShield"
      and object.Name ~= "ModalBlocker"
    then
      local pressScale = Instance.new("UIScale")
      pressScale.Name, pressScale.Scale, pressScale.Parent = "PressScale", 1, object
      local held, focused = false, false
      local function paintScale()
        local target = held and Theme.EFFECTS.ButtonPressScale or focused and Theme.EFFECTS.HoverScale or 1
        kit.motion.play(pressScale, held and "press" or "feedback", { Scale = target })
      end
      scope.connect(object.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
          held = true
          paintScale()
        end
      end)
      scope.connect(object.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
          held = false
          paintScale()
        end
      end)
      if object.MouseLeave then
        scope.connect(object.MouseLeave, function()
          if held then
            held = false
            paintScale()
          end
        end)
      end
      if object.SelectionGained then
        scope.connect(object.SelectionGained, function()
          focused = true
          object:SetAttribute("ExodusBorderHover", 2)
          paintScale()
        end)
        scope.connect(object.SelectionLost, function()
          focused = false
          if object:GetAttribute("ExodusBorderHover") == 2 then
            object:SetAttribute("ExodusBorderHover", 0)
          end
          paintScale()
        end)
      end
    end
    return object
  end
  local inst = kit.instance
  kit.inst = inst

  -- Original outline: only where kit.stroke is called. Automatic
  -- strokes carry the animated hue gradient from the original
  -- appearance module; explicit colors stay plain.
  local function observeVisibility(object, callback)
    local function visible()
      local current = object
      while current and current:IsA("GuiObject") do
        if not current.Visible then
          return false
        end
        current = current.Parent
      end
      return true
    end
    local connections = {}
    local current = object
    while current and current:IsA("GuiObject") do
      connections[#connections + 1] = current:GetPropertyChangedSignal("Visible"):Connect(function()
        callback(visible())
      end)
      current = current.Parent
    end
    callback(visible())
    return {
      Disconnect = function()
        for _, connection in ipairs(connections) do
          connection:Disconnect()
        end
      end,
    }
  end
  function kit.borderColor(background)
    return Theme.borderColor(background)
  end
  function kit.interactionColor(background, pressed)
    return Theme.interactionColor(background, pressed)
  end
  function kit.corner(root, radius)
    return inst("UICorner", { CornerRadius = UDim.new(0, radius or Theme.RADIUS.Control) }, root)
  end
  function kit.stroke(root, color, thickness, light)
    local surface = root
    if root:IsA("CanvasGroup") then
      local inset = thickness or Theme.OUTLINE.Thickness
      surface = inst("Frame", {
        Name = "Outline",
        BackgroundTransparency = 1,
        Active = false,
        Position = UDim2.fromOffset(inset, inset),
        Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
        ZIndex = Spec.LAYERS.outline,
      }, root)
      local radius = root:FindFirstChildOfClass("UICorner")
      kit.corner(surface, radius and math.max(0, radius.CornerRadius.Offset - inset) or Theme.RADIUS.Control)
    end
    local automatic = color == nil or color == T.ElementBorder
    local line = inst("UIStroke", {
      Color = automatic and Theme.borderColor(root.BackgroundColor3) or color,
      Thickness = thickness or Theme.OUTLINE.Thickness,
      ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, surface)
    if root:IsA("CanvasGroup") then
      -- Nested inside the group: ui/motion syncs marked outlines
      -- with the group fade; start at the group's current alpha so
      -- the outline never flashes over a still-faded surface.
      line:SetAttribute("ExodusGroupOutline", true)
      line.Transparency = root.GroupTransparency
    else
      line.Transparency = 0
    end
    if automatic then
      line.Color = Color3.new(1, 1, 1)
      local gradient = inst("UIGradient", { Rotation = Theme.OUTLINE.GradientRotation }, line)
      local lifetime = scope.child()
      local animationMotion = kit.createMotion(lifetime)
      local animation
      local shown, playing = false, false
      local function refreshAnimation()
        local nextPlaying = shown and line.Transparency < 1
        if nextPlaying == playing then
          return
        end
        playing = nextPlaying
        if playing then
          animation = animationMotion.play(gradient, {
            duration = Theme.OUTLINE.GradientDuration,
            style = Enum.EasingStyle.Sine,
            direction = Enum.EasingDirection.InOut,
            repeatCount = -1,
            reverses = true,
          }, { Rotation = Theme.OUTLINE.GradientRotationAnimated })
        elseif animation then
          animationMotion.cancel(animation)
          animation = nil
        end
      end
      lifetime.add(observeVisibility(root, function(visible)
        shown = visible
        refreshAnimation()
      end))
      lifetime.connect(line:GetPropertyChangedSignal("Transparency"), refreshAnimation)
      local function updateOutline()
        gradient.Color = Theme.borderGradient(root.BackgroundColor3, root:GetAttribute("ExodusBorderHover") or 0)
      end
      updateOutline()
      lifetime.connect(root:GetPropertyChangedSignal("BackgroundColor3"), updateOutline)
      lifetime.connect(root:GetAttributeChangedSignal("ExodusBorderHover"), updateOutline)
      lifetime.connect(line.Destroying, lifetime.destroy)
      lifetime.connect(root.Destroying, lifetime.destroy)
    end
    return line
  end

  -- Backdrop blur behind a transparent surface (ui/blur). The
  -- surface transparency itself is never changed by this.
  function kit.blur(surface)
    return Blur.apply(surface, scope)
  end

  local function text(parent, value, properties)
    local props = {
      BackgroundTransparency = 1,
      Text = tostring(value or ""),
      TextColor3 = T.Text,
      TextSize = TEXT.body,
      Font = FONT.label,
      TextXAlignment = Enum.TextXAlignment.Left,
      TextTruncate = Enum.TextTruncate.AtEnd,
      ZIndex = 8,
    }
    for key, property in pairs(properties or {}) do
      props[key] = property
    end
    return inst("TextLabel", props, parent)
  end
  kit.text = text

  function kit.typography(parent, value, role, properties)
    local style = assert(Spec.TYPOGRAPHY[role], "Unknown text role: " .. tostring(role))
    local transparency = Theme.TRANSPARENCY[role:sub(1, 1):upper() .. role:sub(2) .. "Text"]
    local props = { TextColor3 = T.Text, TextTransparency = transparency, TextSize = style.size, Font = style.font }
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
    inst("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, Spec.HEADING_GAP) }, root)
    inst("UIPadding", { PaddingTop = UDim.new(0, Spec.HEADING_TOP), PaddingBottom = UDim.new(0, Spec.HEADING_BOTTOM) }, root)
    for index, field in ipairs({ "title", "description" }) do
      local value = definition[field]
      if type(value) == "string" and value:match("%S") then
        local text = Locale.translate(value, field == "description")
        if field == "title" and role == "section" then
          text = text:upper()
        end
        local label = kit.typography(root, text, field == "title" and role or "description", {
          Name = field == "title" and "Title" or "Description",
          LayoutOrder = index,
          TextXAlignment = alignment or Enum.TextXAlignment.Left,
          Size = UDim2.new(1, 0, 0, 0),
          AutomaticSize = Enum.AutomaticSize.Y,
          TextWrapped = true,
          TextTruncate = Enum.TextTruncate.None,
          TextYAlignment = Enum.TextYAlignment.Top,
        })
        if field == "title" and role == "section" then
          -- Accent bar riding the section title, Fluent-style.
          local bar = inst("Frame", {
            Name = "SectionAccent",
            Size = UDim2.fromOffset(3, 12),
            Position = UDim2.fromOffset(-9, 1),
            BackgroundColor3 = T.SectionAccent,
            ZIndex = 7,
          }, label)
          kit.corner(bar, Theme.RADIUS.Pill)
        end
      end
    end
    if role == "page" and definition.title then
      local layout = root:FindFirstChildOfClass("UIListLayout")
      if layout then
        layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
      end
      local underline = inst("Frame", {
        Name = "PageAccent",
        Size = UDim2.fromOffset(36, 3),
        BackgroundColor3 = T.SectionAccent,
        LayoutOrder = 3,
        ZIndex = 7,
      }, root)
      kit.corner(underline, Theme.RADIUS.Pill)
    end
    return root
  end

  local function button(parent, label, properties)
    local props = {
      Text = tostring(Locale.translate(label)),
      TextColor3 = T.Text,
      TextSize = TEXT.control,
      Font = FONT.strong,
      BackgroundColor3 = T.Input,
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
      if type(props.BackgroundTransparency) == "number" and props.BackgroundTransparency > 0 then
        kit.blur(root)
      end
      -- Hover/press fill for every real button, derived from its
      -- resting color through the theme interaction logic. The
      -- resting color is captured when the pointer arrives, so a
      -- button repainted by its owner (swatch, primary action)
      -- always returns to its current color.
      local resting
      kit.feedback(scope, root, function(active, pressed)
        if active and not resting then
          resting = root.BackgroundColor3
        end
        local target = active and kit.interactionColor(resting or root.BackgroundColor3, pressed) or resting
        if target then
          kit.motion.play(root, "hover", { BackgroundColor3 = target })
        end
        if not active then
          resting = nil
        end
      end)
    end
    return root
  end
  kit.button = button

  -- Hover/press feedback. paint(active, pressed); returns refresh, reset.
  function kit.feedback(lifetime, target, paint, enabled)
    local hovered, held = false, nil
    local function lockedTarget()
      if target.Name == "Disclosure" then
        local owner = target.Parent and controlOwners[target.Parent]
        if owner and owner.locked and owner.lockedChildren then
          return false
        end
      end
      return kit.isLocked(target)
    end
    local function refresh()
      local allowed = not kit.isBlocked(target) and not lockedTarget() and (not enabled or enabled())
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
    lifetime.add(function()
      feedback[release] = nil
    end)
    lifetime.connect(target.Destroying, function()
      feedback[release] = nil
    end)
    lifetime.connect(target.MouseEnter, function()
      hovered = true
      refresh()
    end)
    lifetime.connect(target.MouseLeave, function()
      hovered = false
      refresh()
    end)
    lifetime.connect(target.InputBegan, function(input)
      if held or kit.isBlocked(target) or lockedTarget() or (enabled and not enabled()) then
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

  -- Focus transition for text inputs: original border hover strength.
  function kit.focusable(lifetime, input, motion)
    local resting = input.BackgroundColor3
    lifetime.connect(input.Focused, function()
      if not kit.isLocked(input) then
        input:SetAttribute("ExodusBorderHover", 2)
        motion.play(input, "feedback", { BackgroundColor3 = T.InputFocused })
      end
    end)
    lifetime.connect(input.FocusLost, function()
      input:SetAttribute("ExodusBorderHover", 0)
      motion.play(input, "feedback", { BackgroundColor3 = resting })
    end)
    if input.SelectionGained then
      lifetime.connect(input.SelectionGained, function()
        input:SetAttribute("ExodusBorderHover", 2)
      end)
      lifetime.connect(input.SelectionLost, function()
        if not UIS:GetFocusedTextBox() then
          input:SetAttribute("ExodusBorderHover", 0)
        end
      end)
    end
  end

  -- Keybind capture ---------------------------------------------------------
  function kit.isCapturing(input)
    return capture ~= nil or (input ~= nil and capturedInput == input)
  end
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
      pcall(popup.close)
      return true
    end
    if kit.modal then
      pcall(kit.modal.close, false)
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
  -- Cancel every kit-owned tween without pausing: the global
  -- close/reload fade then owns every transparency it animates.
  function kit.cancelMotions()
    for owned in pairs(motions) do
      pcall(owned.cancelAll)
    end
  end
  -- Suspend/resume never throw: a dismiss/pause/refresh failure must
  -- not leave kit.suspended stuck with no modal to close it.
  function kit.suspend()
    kit.suspended = true
    pcall(kit.dismiss)
    for owned in pairs(motions) do
      pcall(owned.pause)
    end
  end
  function kit.resumeMotions()
    for owned in pairs(motions) do
      pcall(owned.resume)
    end
  end
  function kit.resume()
    kit.suspended = false
    kit.resumeMotions()
    pcall(kit.refresh)
  end
  function kit.destroy()
    if kit.modal then
      pcall(kit.modal.close, false)
    end
    kit.suspended = false
    pcall(kit.dismiss)
    scope.destroy()
  end
  scope.add(kit.dismiss)
  scope.connect(UIS.InputBegan, function(input)
    if not capture then
      if (kit.modal or popup.close) and not UIS:GetFocusedTextBox() and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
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
    local root = inst(class or "Frame", {
      Name = definition.name or definition.key or definition.id or definition.kind or "Control",
      Size = definition.size or UDim2.new(1, -8, 0, height),
      BackgroundColor3 = T.Element,
      BackgroundTransparency = Theme.TRANSPARENCY.Element,
      ZIndex = 6,
    }, parent)
    kit.corner(root, Theme.RADIUS.Card)
    kit.blur(root)
    local border = kit.stroke(root)
    local cardScale = inst("UIScale", { Name = "CardScale", Scale = 1 }, root)
    local childScope = kit.childScope()
    local locked = definition.locked == true
    local handle = {
      Root = root,
      Border = border,
      scope = childScope,
      motion = kit.createMotion(childScope),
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
      -- The whole card answers: fill lifts on hover, deepens and
      -- sinks a touch on press, settles back on release.
      handle.motion.play(root, "hover", {
        BackgroundColor3 = strength == 2 and T.Pressed or strength == 1 and T.ElementHover or T.Element,
      })
      handle.motion.play(cardScale, strength == 2 and "press" or "feedback", {
        Scale = strength == 2 and Theme.EFFECTS.PressScale or 1,
      })
    end
    function handle.attachFeedback(target)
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
      root.Active = effective or handle.enabled and handle.lockedChildren
      if not effective and capture and capture.owner == handle then
        kit.cancelCapture()
      end
      for _, descendant in ipairs(root:GetDescendants()) do
        local value
        if descendant.Name == "Disclosure" and handle.lockedChildren then
          value = handle.enabled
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
      -- desaturates into transparency, animated, and comes back the
      -- same way. Label/divider rows are text, not controls.
      if definition.kind ~= "label" and definition.kind ~= "divider" then
        handle.motion.fade(root, "feedback", effective and 0 or Theme.TRANSPARENCY.Disabled)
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
    local scale = handle.Root:FindFirstChild("CardScale") or inst("UIScale", { Scale = 1 }, handle.Root)
    handle.scope.connect(root.Activated, function()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return
      end
      handle.motion.play(scale, "press", { Scale = Theme.EFFECTS.PressScale }, function()
        handle.motion.play(scale, "pop", { Scale = 1 })
      end)
      callback()
    end)
    return root
  end
  kit.hitbox = hitbox

  -- Resolve a definition callback: function(api, value) or action name in
  -- api.actions / api.controls. Returns the callback or nil.
  function kit.resolveCallback(definition, field)
    local callback = definition[field or "onClick"] or definition.action
    if type(callback) == "function" then
      return callback
    end
    if type(callback) == "string" and api then
      local found = (api.actions and api.actions[callback]) or (api.controls and api.controls[callback])
      assert(found, "Unknown action: " .. callback)
      return found
    end
    return nil
  end

  local function actionContext()
    local context = { desktop = desktop, notify = kit.notify }
    if options.actionContext then
      for key, value in pairs(options.actionContext()) do
        context[key] = value
      end
    end
    return context
  end
  kit.actionContext = actionContext

  local function actionTable(definition)
    if type(definition.action) ~= "string" or not api then
      return nil
    end
    local found = (api.actions and api.actions[definition.action]) or (api.controls and api.controls[definition.action])
    return type(found) == "table" and found or nil
  end

  function kit.getStateOf(definition)
    local getState = definition.getState
    if type(getState) == "function" then
      return getState(api)
    end
    if type(getState) == "string" and states[getState] then
      return states[getState](api)
    end
    if definition.action and type(definition.action) == "string" and states[definition.action] then
      return states[definition.action](api)
    end
    local action = actionTable(definition)
    if action and type(action.state) == "function" then
      return action.state(api, actionContext())
    end
    return nil
  end
  function kit.hasState(definition)
    if definition.getState ~= nil or (type(definition.action) == "string" and states[definition.action] ~= nil) then
      return true
    end
    local action = actionTable(definition)
    return action ~= nil and type(action.state) == "function"
  end
  function kit.setStates(nextStates)
    states = nextStates or {}
  end

  -- Write a component value: config first (verified), then onChange.
  local function commit(handle, definition, value)
    if not handle.enabled or handle.locked or definition.locked or kit.isLocked(handle) or (kit.isBlocked(handle) and not kit.confirming) then
      return false
    end
    if definition.key then
      if kit.write(definition.key, value) == false then
        kit.notify("Unable to update " .. tostring(definition.title or definition.key), true)
        return false
      end
      if not equal(read(definition.key), value) then
        return false
      end
    end
    local onChange = definition.onChange
    if type(onChange) == "string" then
      onChange = kit.resolveCallback(definition, "onChange")
    end
    if type(onChange) == "function" then
      local result = onChange(api, value)
      if result == false and not definition.key then
        return false
      end
    end
    -- Declarative action protocol: { onToggle(api, enabled, context) }.
    local action = actionTable(definition)
    if action and type(action.onToggle) == "function" then
      if action.onToggle(api, value, actionContext()) == false then
        return false
      end
    elseif type(definition.action) == "string" and not definition.key and not onChange then
      local callback = kit.resolveCallback(definition, "action")
      if type(callback) == "function" and callback(api, value) == false then
        return false
      end
    end
    return true
  end
  kit.commit = commit

  local function shortcut(handle, key, xOffset, topAligned)
    if not key or not desktop then
      return
    end
    local cap = button(handle.Root, Kit.keyName(Kit.keyBinding(read(key))), {
      Name = "Shortcut_" .. key,
      Position = topAligned and UDim2.new(1, xOffset or -108, 0, 10) or UDim2.new(1, xOffset or -108, 0.5, -13),
      Size = UDim2.fromOffset(40, 26),
      BackgroundColor3 = T.Keybind,
      TextSize = 11,
      ZIndex = 12,
    })
    local function paint(value)
      cap.Text = Kit.keyName(Kit.keyBinding(value))
      handle.motion.play(cap, "feedback", { BackgroundColor3 = T.Keybind, TextColor3 = T.Text })
    end
    bind(handle, key, paint)
    handle.scope.connect(cap.Activated, function()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return
      end
      kit.cancelCapture()
      cap.Text = "..."
      handle.motion.play(cap, "feedback", { BackgroundColor3 = T.Accent, TextColor3 = T.Text })
      if inputMode == "gamepad" then
        kit.notify("Pressione um botão do controle. B cancela a captura.", false, { category = "system" })
      end
      capture = {
        restore = function()
          if cap.Parent then
            paint(read(key))
          end
        end,
        owner = handle,
        pick = function(value)
          if not handle.enabled or handle.locked or kit.isLocked(handle) then
            return
          end
          local ok, reason = kit.validateShortcut(key, value)
          if not ok then
            kit.notify(reason or "Shortcut already assigned", true, { category = "system" })
            return
          end
          if kit.write(key, value) ~= false then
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
    return cap
  end
  kit.shortcut = shortcut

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
    handle.scope.connect(target.Activated, function()
      if handle.enabled and (not handle.locked or handle.lockedChildren) and not kit.isBlocked(handle) then
        toggle()
      end
    end)
    return icon
  end

  -- Shortcut registry -------------------------------------------------------
  function kit.attach(definition, handle)
    if definition.shortcutKey then
      local entry = { definition = definition, handle = handle }
      if definition.shortcutPriority == 0 then
        table.insert(shortcuts, 1, entry)
      else
        shortcuts[#shortcuts + 1] = entry
      end
      handle.scope.add(function()
        local index = table.find(shortcuts, entry)
        if index then
          table.remove(shortcuts, index)
        end
      end)
    end
    if type(definition.action) == "string" then
      actionHandles[definition.action] = handle
      handle.scope.add(function()
        if actionHandles[definition.action] == handle then
          actionHandles[definition.action] = nil
        end
      end)
    end
  end

  function kit.validateShortcut(key, binding)
    if binding == Enum.KeyCode.Unknown then
      return true
    end
    for _, entry in ipairs(shortcuts) do
      if entry.definition.shortcutKey ~= key and Kit.keyBinding(read(entry.definition.shortcutKey)) == binding then
        return false, "Atalho já usado: " .. tostring(entry.definition.title or entry.definition.shortcutKey)
      end
    end
    if options.validateShortcut then
      return options.validateShortcut(key, binding)
    end
    return true
  end

  function kit.triggerShortcut(binding, priorityOnly)
    if binding == nil or binding == Enum.KeyCode.Unknown then
      return false
    end
    for _, entry in ipairs(shortcuts) do
      local definition, handle = entry.definition, entry.handle
      if (not priorityOnly or definition.shortcutPriority == 0) and Kit.keyBinding(read(definition.shortcutKey)) == binding then
        if handle.locked or definition.locked or kit.isLocked(handle) then
          return false
        end
        if definition.abilityOnly and options.abilitiesEnabled and not options.abilitiesEnabled() then
          return false
        end
        if not handle.activate or not handle.activate() then
          return false
        end
        if not definition.silentShortcut then
          local message = tostring(Locale.translate(definition.title or definition.key or "Option"))
          if definition.kind == "toggle" or definition.kind == "checkbox" then
            message = message .. " " .. (handle.getValue() and "On" or "Off")
          end
          kit.notify(message, false, { category = "shortcut", topic = definition.action or definition.key })
        end
        return true
      end
    end
    return false
  end

  function kit.refreshStates()
    for name, readState in pairs(states) do
      local handle = actionHandles[name]
      if handle and handle.setValue then
        handle.setValue(readState(api))
      end
    end
  end

  -- Modal / color (lazy: modal and color import nothing from kit) ----------
  function kit.openModal(definition, renderBody)
    return import("ui/modal").open(kit, definition, renderBody)
  end
  function kit.confirm(definition)
    definition = table.clone(definition or {})
    definition.title = definition.title or "Confirmar ação"
    definition.actions = definition.actions
      or {
        { id = "cancel", label = "Cancelar" },
        { id = "confirm", label = definition.confirmText or "Confirmar", primary = true },
      }
    definition.confirmText = nil
    return kit.openModal(definition)
  end
  function kit.openColorModal(initial, onCommit)
    return components.__openColorModal(initial, onCommit)
  end

  -- Joined components: compact `with` parts inside the host card. Each
  -- part is a real handle (own key/config, own locked/enabled) registered
  -- as a control owner, so commit/feedback/shortcut guards apply to it;
  -- host locked/disabled propagates through part.locked/setEnabled.
  local function attachWithParts(handle, definition)
    if handle.__withParts or type(definition.with) ~= "table" or #definition.with == 0 then
      return
    end
    assert(Kit.WITH_HOST_KINDS[definition.kind], "Component kind cannot host `with` parts: " .. tostring(definition.kind))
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
      assert(Kit.WITH_PART_KINDS[part.kind], "Invalid joined `with` part kind: " .. tostring(part.kind))
      local width = partWidth(part)
      local slot = inst("Frame", {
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
        motion = handle.motion,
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
          value = Kit.colorValue(nextValue)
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
          handle.motion.play(track, "control", {
            BackgroundColor3 = value and tint or (checkbox and T.CheckboxOff or T.ToggleSlider),
            BackgroundTransparency = trackTransparency,
          })
          if checkbox then
            handle.motion.group(thumb, "control", { GroupTransparency = value and 0 or 1 })
          else
            handle.motion.play(thumb, "control", { Position = thumbPosition(value), BackgroundColor3 = thumbColor, BackgroundTransparency = thumbTransparency })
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
          return Kit.keyBinding(read(part.key, part.default))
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
        kit.focusable(partScope, input, handle.motion)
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
        if not effective and capture and capture.owner == partHandle then
          kit.cancelCapture()
        end
        slot.Active = effective
        handle.motion.fade(slot, "feedback", effective and 0 or Theme.TRANSPARENCY.Disabled)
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

  -- Components --------------------------------------------------------------
  local context = {
    kit = kit,
    api = api,
    state = state,
    options = options,
    components = components,
    Theme = Theme,
    Spec = Spec,
    C = Theme.COLORS,
    T = T,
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
    write = kit.write,
    drags = drags,
    isLocked = kit.isLocked,
    popup = popup,
    finite = finite,
    equal = equal,
    choiceValue = Kit.choiceValue,
    choiceLabel = Kit.choiceLabel,
    keyName = Kit.keyName,
    keyBinding = Kit.keyBinding,
    colorValue = Kit.colorValue,
    scope = kit.childScope,
    every = function(lifetime, interval, callback)
      return State.every(lifetime, interval, callback)
    end,
  }
  kit.context = context
  for _, component in ipairs({
    import("ui/components/toggle"),
    import("ui/components/slider"),
    import("ui/components/input"),
    import("ui/components/dropdown"),
    import("ui/components/selection"),
    import("ui/components/color"),
    import("ui/components/display"),
    import("ui/components/keybind"),
    import("ui/components/mini"),
  }) do
    component.install(context)
  end
  components.tabs = components.segmented
  components.selection = components.segmented
  components.click = components.button
  components.scroll = components.slider
  components.off_on = components.toggle
  components.input = components.textInput
  components.color = components.colorPicker
  components.display = components.display or components.readout
  components.keybind_selector = function(parent, definition)
    assert(desktop, "Keybind controls are unavailable in mobile mode; enable PC UI in settings")
    return components.button(parent, definition)
  end
  -- Wrap factories: one child scope per component, failures clean up.
  for name, factory in pairs(components) do
    if type(factory) == "function" and name:sub(1, 2) ~= "__" then
      components[name] = function(parent, definition)
        assert(scope.alive and parent, "Component parent and live kit required")
        definition = table.clone(definition or {})
        definition.kind = definition.kind or name
        -- Legacy colorEditable is a joined color part (same config key).
        local syntheticColorKey
        if name ~= "mini" and definition.colorEditable and definition.colorKey then
          syntheticColorKey = definition.colorKey
          local parts = table.clone(definition.with or {})
          local exists = false
          for _, part in ipairs(parts) do
            exists = exists or part.key == syntheticColorKey
          end
          if not exists then
            parts[#parts + 1] = {
              kind = "color",
              key = syntheticColorKey,
              default = definition.colorDefault or definition.color,
              onChange = definition.onColorChange,
            }
          end
          definition.with, definition.colorEditable, definition.colorKey = parts, nil, nil
        end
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
          if name ~= "mini" then
            if handle.locked == nil then
              handle.locked = definition.locked == true
              handle.lockedChildren = handle.locked and definition.lockedChildren == true
            end
            attachWithParts(handle, definition)
            if syntheticColorKey and handle.setColor then
              handle.setColor(read(syntheticColorKey))
              bind(handle, syntheticColorKey, handle.setColor)
            end
            if handle.activate and not handle.__activateWrapped then
              handle.__activateWrapped = true
              local activate = handle.activate
              handle.activate = function(...)
                if handle.locked or kit.isLocked(handle) then
                  return false
                end
                return activate(...)
              end
            end
            if handle.__withParts and not handle.__withSetEnabledWrapped then
              handle.__withSetEnabledWrapped = true
              local setEnabled = handle.setEnabled
              handle.setEnabled = function(enabled)
                setEnabled(enabled)
                for _, part in ipairs(handle.__withParts) do
                  part.setEnabled(enabled)
                end
              end
            end
          end
          handle.setEnabled(definition.enabled ~= false)
          return handle
        end)
        constructing = previousOwner
        if not ok then
          owner.destroy()
          error(result, 0)
        end
        result.scope.add(function()
          owner.destroy()
        end)
        result.isAlive = result.isAlive or function()
          return result.scope.alive
        end
        return result
      end
    end
  end

  return kit
end

return Kit
