-- [[ kit ]]
--!optimize 2

-- state
local Theme = import("ui/theme/theme")
local Spec = import("ui/foundation/spec")
local State = import("ui/foundation/state")
local Icons = import("ui/theme/icons")
local Locale = import("ui/foundation/localization")
local Control = import("ui/kit/control")
local Markers = import("ui/kit/markers")
local Dragging = import("ui/kit/dragging")
local Primitives = import("ui/kit/primitives")
local Actions = import("ui/kit/actions")
local Kit = {}
local T, FONT, TEXT = Theme.current, Spec.FONT, Spec.TEXT

-- finite
local function finite(value)
  local number = tonumber(value)
  return number and number == number and number > -math.huge and number < math.huge and number or nil
end

-- exports
Kit.finite = finite

-- equal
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

-- apply
local classProperties = {
  GroupTransparency = { "CanvasGroup" },
  Image = { "ImageLabel", "ImageButton" },
  ImageColor3 = { "ImageLabel", "ImageButton" },
  ImageTransparency = { "ImageLabel", "ImageButton" },
  Text = { "TextLabel", "TextButton", "TextBox" },
  TextColor3 = { "TextLabel", "TextButton", "TextBox" },
  TextTransparency = { "TextLabel", "TextButton", "TextBox" },
  PlaceholderColor3 = { "TextBox" },
  PlaceholderText = { "TextBox" },
  ScrollBarImageColor3 = { "ScrollingFrame" },
  ScrollBarImageTransparency = { "ScrollingFrame" },
}
function Kit.apply(object, goals, onComplete)
  if object then
    for key, value in pairs(goals) do
      local classes = classProperties[key]
      local valid = classes == nil
      if classes then
        for _, class in ipairs(classes) do
          if object:IsA(class) then
            valid = true
            break
          end
        end
      end
      if valid then
        object[key] = value
      end
    end
  end
  if onComplete then
    onComplete()
  end
end
function Kit.applyTransparency(root, alpha, onComplete)
  if root and root:IsA("CanvasGroup") then
    root.GroupTransparency = alpha
  elseif root then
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

-- choices
function Kit.choiceValue(choice)
  return type(choice) == "table" and choice.value or choice
end
function Kit.choiceLabel(choice, localize)
  local value = type(choice) == "table" and (choice.label or choice.value) or choice
  return tostring(localize ~= false and Locale.translate(value) or value)
end

-- keys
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

-- color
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

-- exports
Kit.isVisible = State.isVisible
Kit.isLockedDefinition = Control.isLockedDefinition
Kit.WITH_PART_KINDS = Control.WITH_PART_KINDS
Kit.WITH_HOST_KINDS = Control.WITH_HOST_KINDS
Kit.markers = {
  label = Markers.label,
  billboard = Markers.billboard,
  highlight = Markers.highlight,
  destroy = Markers.destroy,
}
Kit.drag = Dragging.drag
Kit.makeDraggable = Dragging.makeDraggable

-- create
function Kit.create(options)
  local scope = assert(options.scope, "kit scope required")
  local api, state = options.api, assert(options.state, "kit state required")
  local desktop = options.desktop == true
  local inputMode = options.inputMode or State.inputMode()
  local bindings, components, drags, feedback = {}, {}, {}, {}
  local context
  local controlOwners = setmetatable({}, { __mode = "k" })
  local popup = {}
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
    modal = nil,
  }
  kit.apply, kit.applyTransparency = Kit.apply, Kit.applyTransparency
  kit.icon = Icons.create
  kit.markers = Kit.markers
  kit.drag = Kit.drag
  kit.makeDraggable = Kit.makeDraggable
  kit.isVisible = State.isVisible
  kit.finite, kit.equal, kit.keyName, kit.keyBinding, kit.colorValue = finite, equal, Kit.keyName, Kit.keyBinding, Kit.colorValue
  kit.choiceValue, kit.choiceLabel = Kit.choiceValue, Kit.choiceLabel

  -- mode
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
    return (context.constructing or scope).child()
  end
  function kit.notify(...)
    if options.notify then
      return options.notify(...)
    end
  end

  -- state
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

  -- context
  context = {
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
    desktop = desktop,
    inputMode = inputMode,
    kitScope = scope,
    controlOwners = controlOwners,
    feedback = feedback,
    drags = drags,
    popup = popup,
    captureOwner = function()
      return context.capture and context.capture.owner
    end,
    bind = bind,
    read = read,
    write = kit.write,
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
  Primitives.install(context)
  Actions.install(context)
  Control.install(context)

  -- components
  for _, component in ipairs({
    import("ui/components/actions"),
    import("ui/components/editors"),
    import("ui/components/choice"),
    import("ui/components/display"),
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

  -- wrapping
  for name, factory in pairs(components) do
    if type(factory) == "function" and name:sub(1, 2) ~= "__" then
      components[name] = function(parent, definition)
        assert(scope.alive and parent, "Component parent and live kit required")
        definition = table.clone(definition or {})
        definition.kind = definition.kind or name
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
        local previousOwner = context.constructing
        local owner = (previousOwner or scope).child()
        context.constructing = owner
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
        context.constructing = previousOwner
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
