-- [[ ui/components/mini: floating mini ball / panel button ]]
--!optimize 2
-- Definition fields are documented in ui/floating.luau (mini declarations);
-- this factory also accepts the raw component fields: text/title, value,
-- color/onColor/offColor, onText/offText, textSize/onTextSize/offTextSize,
-- size, shape, panel, action, draggable, locked/lockKey (position
-- lock, not component locked), movable/movableKey, invisibleKey,
-- scaleKey, squareKey, visible,
-- position, isBlocked(point), onActivate/onPress/onRelease/onDragEnd/
-- onScaleChanged, key. Invisible minis stay Active/clickable and may be
-- dragged when movable; movable=false still clicks, never drags.
-- Handle: Root, Header, Button, scope, setValue/getValue, setVisible,
-- setInvisible/getInvisible, setEnabled, setLocked/isLocked,
-- setMovable/isMovable, setColor, setText,
-- setSize/setDimensions/setShape/setAppearance/getScale, setPosition,
-- pulse/click (no-ops, kept for compatibility), isDragging, destroy.

local Mini = {}
local function surface(context, parent, definition)
  local inst, kit, T = context.inst, context.kit, context.T
  if not definition.panel then
    -- One root object containing the whole mini (button, text,
    -- outline, blur). The button is inset by the outline thickness
    -- so the border stroke (half outside the button) stays inside
    -- the CanvasGroup root and is never clipped.
    local size = definition.size or context.Spec.CLASH_SIZE
    local root = inst("CanvasGroup", {
      Name = definition.name or "MiniUI",
      Size = UDim2.fromOffset(size, size),
      Position = UDim2.fromOffset(-size - 40, 0),
      BackgroundTransparency = 1,
      GroupTransparency = 0,
      Active = false,
      Visible = false,
      ZIndex = 8,
    }, parent)
    local button = inst("TextButton", {
      Name = "Button",
      Size = UDim2.new(1, -2, 1, -2),
      Position = UDim2.fromOffset(1, 1),
      BackgroundColor3 = T.MiniButtonOff,
      BackgroundTransparency = 0,
      TextTransparency = 0,
      Text = "",
      TextColor3 = T.MiniText,
      TextSize = definition.textSize or 14,
      Font = context.Spec.FONT.strong,
      Active = true,
      ZIndex = 8,
    }, root)
    local radius = kit.corner(button, T.Radius.Pill)
    local outline = kit.stroke(button) -- on the button: follows its shape
    kit.blur(button)
    return root, button, button, radius, outline
  end
  local root = inst("CanvasGroup", {
    Name = definition.name or "MiniPanel",
    Active = false,
    Visible = false,
    GroupTransparency = 0,
    Size = UDim2.fromOffset(context.Spec.MINI_W, context.Spec.MINI_H),
    BackgroundColor3 = T.MiniPanel,
    ZIndex = 15,
  }, parent)
  local radius = kit.corner(root, T.Radius.MiniPanel)
  local outline = kit.stroke(root) -- CanvasGroup surface: generic outer outline
  kit.blur(root)
  local header = inst("Frame", {
    Size = UDim2.new(1, 0, 0.22, 0),
    BackgroundColor3 = T.MiniHeader,
    BackgroundTransparency = T.Transparency.MiniHeader,
    ZIndex = 16,
  }, root)
  kit.corner(header, T.Radius.MiniPanel)
  kit.blur(header)
  kit.blur(inst("Frame", {
    Size = UDim2.new(1, 0, 0, 12),
    Position = UDim2.new(0, 0, 1, -12),
    BackgroundColor3 = T.MiniHeader,
    BackgroundTransparency = T.Transparency.MiniHeader,
    ZIndex = 16,
  }, header))
  inst("TextLabel", {
    Size = UDim2.new(1, -16, 1, 0),
    Position = UDim2.fromOffset(8, 0),
    BackgroundTransparency = 1,
    Text = definition.title or "Ação",
    TextColor3 = T.Text,
    TextTransparency = T.Transparency.SecondaryText,
    TextScaled = true,
    TextXAlignment = Enum.TextXAlignment.Center,
    Font = context.Spec.FONT.strong,
    ZIndex = 17,
  }, header)
  local button = inst("TextButton", {
    Name = "ActionButton",
    Size = UDim2.new(1, -12, 0.78, -8),
    Position = UDim2.new(0, 6, 0.22, 3),
    BackgroundColor3 = T.MiniButtonOff,
    Text = "OFF",
    TextColor3 = T.MiniText,
    TextScaled = true,
    Font = context.Spec.FONT.strong,
    ZIndex = 16,
  }, root)
  kit.corner(button, T.Radius.MiniButton)
  inst("UITextSizeConstraint", { MaxTextSize = 30, MinTextSize = 12 }, button)
  return root, button, header, radius, outline
end
function Mini.install(context)
  function context.components.mini(parent, definition)
    definition = definition or {}
    local kit, T = context.kit, context.T
    local actionButton = definition.action == true
      or (
        definition.action == nil
        and definition.key == nil
        and definition.value == nil
        and definition.onActivate ~= nil
        and definition.onText == nil
        and definition.offText == nil
      )
    local scope = context.scope()
    local root, button, header, radius, outline = surface(context, parent, definition)
    scope.add(root)
    local handle = { Root = root, Header = header, Button = button, scope = scope, enabled = true }
    local groupScale = context.inst("UIScale", { Name = "MiniScale", Scale = 1 }, root)
    local groupFactor = 1
    function handle.getScale()
      return groupFactor
    end
    local function refreshScale()
      local source = context.options.miniScale
      local scale = source and source.read and context.finite(source.read()) or 1
      scale = math.clamp(scale or 1, 0.5, 2)
      if groupFactor ~= scale then
        groupFactor = scale
        groupScale.Scale = scale
        if definition.onScaleChanged then
          definition.onScaleChanged()
        end
      end
    end
    local source = context.options.miniScale
    if source and source.observe then
      scope.add(source.observe(refreshScale))
    end
    refreshScale()
    local current, shown, invisible, revision = nil, false, false, 0
    -- Background transparency (the "Transparência da Mini UI" slider):
    -- only the fundo lets the game show through; text and outline stay.
    -- Blur mirrors BackgroundTransparency on its own. Base values are
    -- captured so panel header keeps its resting transparency under it.
    local baseButton, baseRoot, baseHeader = button.BackgroundTransparency, root.BackgroundTransparency, header.BackgroundTransparency
    local transparency = 0
    function handle.setTransparency(value)
      transparency = math.clamp(tonumber(value) or 0, 0, 0.9)
      button.BackgroundTransparency = 1 - (1 - baseButton) * (1 - transparency)
      if definition.panel then
        root.BackgroundTransparency = 1 - (1 - baseRoot) * (1 - transparency)
        header.BackgroundTransparency = 1 - (1 - baseHeader) * (1 - transparency)
      end
    end
    function handle.getTransparency()
      return transparency
    end
    local requestedVisible = false
    local shape
    local width = definition.panel and context.Spec.MINI_W or (definition.size or context.Spec.CLASH_SIZE)
    local height = definition.panel and context.Spec.MINI_H or width
    local target = definition.position or UDim2.fromOffset(14, 160)
    root.Position = target
    local tint = definition.color or definition.onColor or T.MiniButtonOn
    local offColor = definition.offColor or (actionButton and definition.color) or T.MiniButtonOff
    local caption = definition.text or definition.title or ""
    local onText = definition.onText or (actionButton and caption or (caption ~= "" and caption .. "\nON" or "ON"))
    local offText = definition.offText or (actionButton and caption or (caption ~= "" and caption .. "\nOFF" or "OFF"))
    local dragStart, initial, dragged, held
    local locked, localLocked, globalLocked = false, definition.locked == true, false
    local lockKey = definition.lockKey or definition.scaleKey and definition.scaleKey .. "Locked"
    function handle.setLocked(value)
      locked = value == true
      handle.locked = locked
      if locked then
        dragStart, initial, dragged = nil, nil, false
      end
    end
    function handle.isLocked()
      return locked
    end
    local function refreshLock()
      localLocked = lockKey and context.read(lockKey, definition.locked == true) == true or not lockKey and definition.locked == true
      handle.setLocked(localLocked or globalLocked)
    end
    if lockKey then
      context.bind(handle, lockKey, refreshLock)
    end
    local lockSource = context.options.miniLocked
    if lockSource then
      local function refreshGlobalLock()
        globalLocked = lockSource.read and lockSource.read() == true
        refreshLock()
      end
      if lockSource.observe then
        scope.add(lockSource.observe(refreshGlobalLock))
      end
      refreshGlobalLock()
    end
    refreshLock()
    local movable = definition.movable ~= false
    function handle.setMovable(value)
      movable = value ~= false
      if not movable then
        dragStart, initial, dragged = nil, nil, false
      end
    end
    function handle.isMovable()
      return movable
    end
    if definition.movableKey then
      local function refreshMovable()
        handle.setMovable(context.read(definition.movableKey, definition.movable ~= false) ~= false)
      end
      context.bind(handle, definition.movableKey, refreshMovable)
      refreshMovable()
    end
    local sizeScale = 1
    local function paint()
      button.Text = current and onText or offText
      if not definition.panel then
        button.TextSize = (current and (definition.onTextSize or definition.textSize or 14) or (definition.offTextSize or definition.textSize or 14))
          * sizeScale
      end
      button.BackgroundColor3 = current and tint or offColor
    end
    function handle.pulse() end -- no animations: nothing to pulse
    function handle.click() end
    function handle.setValue(value)
      value = value == true
      if current == value then
        return
      end
      current = value
      paint()
    end
    function handle.getValue()
      return current
    end
    function handle.setColor(value)
      assert(typeof(value) == "Color3", "Mini UI color must be Color3")
      tint = value
      if actionButton then
        offColor = value
      end
      paint()
    end
    function handle.setDimensions(x, y)
      assert(type(x) == "number" and x == x and math.abs(x) < math.huge and type(y) == "number" and y == y and math.abs(y) < math.huge, "Invalid Mini UI size")
      x, y = math.max(1, x), math.max(1, y)
      if x == width and y == height then
        return
      end
      width, height = x, y
      sizeScale = width / (definition.size or context.Spec.CLASH_SIZE)
      root.Size = UDim2.fromOffset(width, height)
      paint()
    end
    function handle.setSize(value)
      assert(type(value) == "number" and value == value and math.abs(value) < math.huge, "Invalid Mini UI size")
      value = math.clamp(value, 28, 384)
      handle.setDimensions(value, definition.panel and value * context.Spec.MINI_H / context.Spec.MINI_W or value)
    end
    function handle.setShape(value)
      assert(value == "square" or value == "round", "Mini UI shape must be square or round")
      if shape == value or definition.panel then
        return
      end
      shape = value
      radius.CornerRadius = shape == "round" and UDim.new(0.5, 0) or UDim.new(0.25, 0)
    end
    function handle.setAppearance(scale, square)
      scale = math.clamp(tonumber(scale) or 1, 0.5, 2)
      handle.setShape(square == true and "square" or "round")
      if definition.panel then
        handle.setDimensions(context.Spec.MINI_W * scale, context.Spec.MINI_H * scale)
      else
        handle.setSize((definition.size or context.Spec.CLASH_SIZE) * scale)
      end
    end
    local function applyTransparency()
      root.GroupTransparency = shown and not invisible and 0 or 1
    end
    function handle.setInvisible(value)
      value = value == true
      if value == invisible then
        return
      end
      invisible = value
      applyTransparency()
    end
    function handle.getInvisible()
      return invisible
    end
    if definition.invisibleKey then
      local function refreshInvisible()
        handle.setInvisible(context.read(definition.invisibleKey, false) == true)
      end
      context.bind(handle, definition.invisibleKey, refreshInvisible)
      refreshInvisible()
    end
    -- offscreenX is accepted for call compatibility only.
    function handle.setPosition(position, _offscreenX)
      target = position
      if not (handle.isDragging and handle.isDragging()) then
        root.Position = target
      end
    end
    function handle.setVisible(value)
      requestedVisible = value == true
      local allowed = context.options.miniAllowed
      value = requestedVisible and (not allowed or not allowed.read or allowed.read() ~= false)
      shown, revision = value, revision + 1
      if value and not (handle.isDragging and handle.isDragging()) then
        root.Position = target
      end
      applyTransparency()
      root.Visible = value
      if not value and held then
        held = nil
        if definition.onRelease then
          definition.onRelease()
        end
      end
    end
    function handle.setEnabled(value)
      handle.enabled = value == true
      button.Active, button.Selectable = handle.enabled, handle.enabled
      button.TextTransparency = handle.enabled and 0 or 0.45
    end
    function handle.setText(value)
      onText, offText = tostring(value), tostring(value)
      paint()
    end
    function handle.isDragging()
      return dragged == true
    end
    local function available()
      return handle.enabled and not kit.isBlocked(handle) and shown
    end
    -- Hover/press changes only the generic outline.
    kit.feedback(scope, button, function(active, pressed)
      button:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
    end, function()
      return available()
    end)
    if definition.draggable ~= false then
      kit.drag(scope, header, function(input)
        if not dragStart then
          dragStart, initial, dragged = input.Position, root.Position, false
          return
        end
        local delta = input.Position - dragStart
        if delta.X * delta.X + delta.Y * delta.Y < context.Spec.DRAG_THRESHOLD_SQ and not dragged then
          return
        end
        dragged = true
        local scale = math.max(0.01, root.AbsoluteSize.X / math.max(1, root.Size.X.Offset))
        local view = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or parent.AbsoluteSize
        local x, y = initial.X.Offset + delta.X / scale, initial.Y.Offset + delta.Y / scale
        x = math.clamp(x, 0, math.max(0, view.X / scale - root.Size.X.Offset))
        y = math.clamp(y, 0, math.max(0, view.Y / scale - root.Size.Y.Offset))
        root.Position = UDim2.fromOffset(x, y)
        target = root.Position
      end, function()
        return available() and not locked and movable
      end)
    end
    local blockedPress = false
    scope.connect(button.InputBegan, function(input)
      blockedPress = definition.isBlocked and definition.isBlocked(input.Position) or false
      if blockedPress then
        return
      end
      if available() and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
        held = input
        if definition.onPress then
          definition.onPress(input)
        end
      end
    end)
    local function release(input)
      if held and (input == nil or input == held) then
        held = nil
        if definition.onRelease then
          definition.onRelease(input)
        end
      end
      if not input or input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
        if dragStart and dragged and definition.onDragEnd then
          definition.onDragEnd(root.Position)
        end
        dragStart, initial = nil, nil
      end
    end
    scope.connect(game:GetService("UserInputService").InputEnded, release)
    scope.connect(game:GetService("UserInputService").WindowFocusReleased, function()
      release(nil)
    end)
    scope.connect(button.Activated, function(input)
      if blockedPress or definition.isBlocked and definition.isBlocked(input and input.Position or root.AbsolutePosition + root.AbsoluteSize / 2) then
        return
      end
      if not available() or handle.isDragging() then
        return
      end
      if definition.key then
        local value = not current
        if not context.commit(handle, definition, value) then
          return
        end
        handle.setValue(value)
      end
      if actionButton then
        handle.click()
      elseif definition.pulse then
        handle.pulse()
      end
      if definition.onActivate then
        definition.onActivate()
      end
    end)
    function handle.destroy()
      release(nil)
      scope.destroy()
    end
    handle.setShape(definition.shape or "square")
    local allowed = context.options.miniAllowed
    if allowed and allowed.observe then
      scope.add(allowed.observe(function()
        handle.setVisible(requestedVisible)
      end))
    end
    if definition.key then
      handle.setValue(context.read(definition.key, definition.value))
      context.bind(handle, definition.key, handle.setValue)
    else
      handle.setValue(definition.value)
    end
    if definition.scaleKey or definition.squareKey then
      local function appearance()
        handle.setAppearance(context.read(definition.scaleKey, 1), context.read(definition.squareKey, true))
      end
      if definition.scaleKey then
        context.bind(handle, definition.scaleKey, appearance)
      end
      if definition.squareKey then
        context.bind(handle, definition.squareKey, appearance)
      end
      appearance()
    end
    handle.setVisible(definition.visible ~= false)
    scope.connect(root.Destroying, function()
      release(nil)
      -- The instance is already being destroyed by Roblox or its parent.
      scope.forget(root)
      scope.destroy()
    end)
    return handle
  end
end
return Mini
