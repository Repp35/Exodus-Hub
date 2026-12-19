-- [[ ui/kit: construction primitives, bindings, capture; kit.create ]]
--!optimize 2
--
-- Primitives every surface builds from (instance, the one generic
-- outline, instant apply/applyTransparency, text, layout helpers)
-- plus the per-window session kit.create wires: state bindings,
-- keybind capture, shortcut registry, commit, modal glue and the
-- component factories (ui/components/* install into kit.Components).
-- The component shell (card, title/description, disclosure, joined
-- `with` parts, locked/enabled) is ui/control; world markers and
-- pointer drag are ui/markers. Both are re-exported here, so the
-- Kit.* / kit.* surface consumers already use does not change.
-- kit.create(options) -> kit. options: scope, parent (window ScreenGui),
-- api, state (ui/state adapter), desktop, inputMode,
-- notify(message, important, event), choices(source), onCapture(active),
-- miniScale/miniLocked/miniAllowed ({read, observe}), abilitiesEnabled(),
-- write(key, value) override (ability gate), validateShortcut(key, binding).
-- Every component handle is { Root, scope, enabled, locked,
-- lockedChildren, setEnabled, setVisible, destroy, isAlive, setValue?,
-- getValue?, activate?, ... }.
-- This is also the api.ui surface handed to kind="custom" components,
-- together with ui/theme (color) and ui/spec (fixed UI). No animations:
-- every state change applies instantly to its final state.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local State = import("ui/state")
local Icons = import("ui/icons")
local Blur = import("ui/blur")
local Locale = import("ui/localization")
local Control = import("ui/control")
local Markers = import("ui/markers")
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

-- Instant state application: there are no animations. Every state
-- change lands on its final values immediately, in one place.
function Kit.apply(object, goals, onComplete)
  if object then
    for key, value in pairs(goals) do
      -- GroupTransparency exists only on CanvasGroup; writing it
      -- to a Frame/TextButton root errors and takes startup down.
      if key ~= "GroupTransparency" or object:IsA("CanvasGroup") then
        object[key] = value
      end
    end
  end
  if onComplete then
    onComplete()
  end
end
-- Instant transparency of a whole root object (CanvasGroup carries
-- background, outline, text and children together).
function Kit.applyTransparency(root, alpha, onComplete)
  if root and root:IsA("CanvasGroup") then
    root.GroupTransparency = alpha
  elseif root then
    -- Lone label/button/image root: dim its own text/image only.
    -- BackgroundTransparency is never written here -- a layout
    -- container's resting 1 must not become an opaque background.
    for _, field in ipairs({ "TextTransparency", "TextStrokeTransparency", "ImageTransparency" }) do
      pcall(function()
        root[field] = alpha
      end)
    end
  end
  if onComplete then
    onComplete()
  end
end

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

-- Shell statics and markers/drag live in ui/control and ui/markers;
-- re-exported so the Kit.* surface does not change. Kit.markers keeps
-- exactly the marker constructors (drag is Kit.drag, not a marker).
Kit.isLockedDefinition = Control.isLockedDefinition
Kit.WITH_PART_KINDS = Control.WITH_PART_KINDS
Kit.WITH_HOST_KINDS = Control.WITH_HOST_KINDS
Kit.markers = {
  label = Markers.label,
  billboard = Markers.billboard,
  highlight = Markers.highlight,
  destroy = Markers.destroy,
}
Kit.drag = Markers.drag
Kit.makeDraggable = Markers.makeDraggable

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
  kit.apply, kit.applyTransparency = Kit.apply, Kit.applyTransparency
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
      -- Non-interactive surfaces never sink input: a full-screen
      -- layer or an outline frame over a button must not eat the
      -- click meant for it. Explicit Active in properties wins.
      if (class == "Frame" or class == "CanvasGroup" or class == "ImageLabel" or class == "TextLabel") and not (properties and properties.Active ~= nil) then
        object.Active = false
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
    -- Interaction feedback is outline-only: gamepad selection
    -- strengthens the generic outline, nothing scales or lightens.
    if class == "TextButton" and object.SelectionGained then
      scope.connect(object.SelectionGained, function()
        object:SetAttribute("ExodusBorderHover", 2)
      end)
      scope.connect(object.SelectionLost, function()
        if object:GetAttribute("ExodusBorderHover") == 2 then
          object:SetAttribute("ExodusBorderHover", 0)
        end
      end)
    end
    return object
  end
  local inst = kit.instance
  kit.inst = inst

  -- ONE outline system (theme Outline): the same thickness,
  -- gradient algorithm and behavior on a component and on the
  -- outer border of a surface. A CanvasGroup root is a surface by
  -- construction; a floating surface that is not a CanvasGroup
  -- passes kind = "edge". The only difference: the outer border
  -- is a little less bright. The system never needs to know what
  -- the surface or component is. Interaction (hover/press)
  -- brightens only this outline, never the fill.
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
  function kit.stroke(root, color, thickness, light, kind)
    local outer = kind == "edge" or (kind == nil and root:IsA("CanvasGroup"))
    local width = thickness or Theme.OUTLINE.Thickness
    local surface = root
    if root:IsA("CanvasGroup") then
      local inset = width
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
    local automatic = true -- one generic algorithm; color arg kept for API compatibility and ignored
    local line = inst("UIStroke", {
      Color = automatic and Theme.borderColor(root.BackgroundColor3, outer) or color,
      Thickness = width,
      ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, surface)
    if root:IsA("CanvasGroup") then
      -- Inside the root object: the group transparency carries the
      -- outline with everything else in the root.
      line.Transparency = 0
    else
      line.Transparency = 0
    end
    if automatic then
      line.Color = Color3.new(1, 1, 1)
      local gradient = inst("UIGradient", { Rotation = Theme.OUTLINE.GradientRotation }, line)
      local lifetime = scope.child()
      local function updateOutline()
        gradient.Color = Theme.borderGradient(root.BackgroundColor3, root:GetAttribute("ExodusBorderHover") or 0, outer)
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
            Size = UDim2.fromOffset(2, 11),
            Position = UDim2.fromOffset(-9, 1),
            BackgroundColor3 = T.SectionAccent,
            BackgroundTransparency = 0.3,
            ZIndex = 7,
          }, label)
          kit.corner(bar, Theme.RADIUS.Pill)
        end
      end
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
      -- Hover/press changes only the generic outline.
      kit.feedback(scope, root, function(active, pressed)
        root:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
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
  function kit.focusable(lifetime, input)
    lifetime.connect(input.Focused, function()
      if not kit.isLocked(input) then
        input:SetAttribute("ExodusBorderHover", 2)
      end
    end)
    lifetime.connect(input.FocusLost, function()
      input:SetAttribute("ExodusBorderHover", 0)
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
  function kit.suspend()
    kit.suspended = true
    pcall(kit.dismiss)
  end
  function kit.resume()
    kit.suspended = false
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
      cap:SetAttribute("ExodusBorderHover", 0)
    end
    bind(handle, key, paint)
    handle.scope.connect(cap.Activated, function()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return
      end
      kit.cancelCapture()
      cap.Text = "..."
      cap:SetAttribute("ExodusBorderHover", 2)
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
    button = button,
    desktop = desktop,
    controlOwners = controlOwners,
    captureOwner = function()
      return capture and capture.owner
    end,
    commit = commit,
    shortcut = shortcut,
    bind = bind,
    read = read,
    write = kit.write,
    drags = drags,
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
  Control.install(context)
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
            kit.attachWithParts(handle, definition)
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
