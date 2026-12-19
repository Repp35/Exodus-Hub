-- [[ ui/components/mini: floating mini ball / panel button ]]
--!optimize 2
-- Definition fields are documented in ui/floating.luau (mini declarations);
-- this factory also accepts the raw component fields: text/title, value,
-- color/onColor/offColor, onText/offText, textSize/onTextSize/offTextSize,
-- size, shape, panel, action, pulse, draggable, locked/lockKey (position
-- lock, not component locked), movable/movableKey, invisibleKey,
-- scaleKey, squareKey, visible,
-- position, isBlocked(point), onActivate/onPress/onRelease/onDragEnd/
-- onScaleChanged, key. Invisible minis stay Active/clickable and may be
-- dragged when movable; movable=false still clicks, never drags.
-- Handle: Root, Header, Button, scope, setValue/getValue, setVisible,
-- setInvisible/getInvisible, setEnabled, setLocked/isLocked,
-- setMovable/isMovable, setColor, setText,
-- setSize/setDimensions/setShape/setAppearance/getScale, setPosition,
-- pulse, click, isDragging, destroy.

local Mini = {}
local function surface(context, parent, definition)
  local inst, kit, T = context.inst, context.kit, context.T
  if not definition.panel then
    -- One root object containing the whole mini (button, text,
    -- outline, blur): animation applies to the root only.
    local size = definition.size or context.Spec.CLASH_SIZE
    local root = inst("CanvasGroup", {
      Name = definition.name or "MiniUI",
      Size = UDim2.fromOffset(size, size),
      Position = UDim2.fromOffset(-size - 40, 0),
      BackgroundTransparency = 1,
      GroupTransparency = 1,
      Active = false,
      Visible = false,
      ZIndex = 8,
    }, parent)
    local button = inst("TextButton", {
      Name = "Button",
      Size = UDim2.fromScale(1, 1),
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
    local outline = kit.stroke(root)
    kit.blur(button)
    return root, button, button, radius, outline
  end
  local root = inst("CanvasGroup", {
    Name = definition.name or "MiniPanel",
    Active = false,
    Visible = false,
    GroupTransparency = 1,
    Size = UDim2.fromOffset(context.Spec.MINI_W, context.Spec.MINI_H),
    BackgroundColor3 = T.MiniPanel,
    ZIndex = 15,
  }, parent)
  local radius = kit.corner(root, T.Radius.MiniPanel)
  kit.corner(
    inst("Frame", {
      Size = UDim2.new(1, 8, 1, 8),
      Position = UDim2.fromOffset(-4, -4),
      BackgroundColor3 = T.MiniGlow,
      BackgroundTransparency = T.Transparency.MiniGlow,
      ZIndex = 14,
    }, root),
    T.Radius.MiniGlow
  )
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
    local motion = kit.createMotion(scope)
    local root, button, header, radius, outline = surface(context, parent, definition)
    scope.add(root)
    local handle = { Root = root, Header = header, Button = button, scope = scope, enabled = true }
    local groupScale = context.inst("UIScale", { Name = "MiniScale", Scale = 1 }, root)
    local groupFactor, scaleReady = 1, false
    function handle.getScale()
      return groupFactor
    end
    local function refreshScale()
      local source = context.options.miniScale
      local scale = source and source.read and context.finite(source.read()) or 1
      scale = math.clamp(scale or 1, 0.5, 2)
      if groupFactor ~= scale then
        groupFactor = scale
        if scaleReady then
          motion.play(groupScale, "control", { Scale = scale })
        else
          groupScale.Scale = scale
        end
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
    scaleReady = true
    local current, shown, invisible, revision = nil, false, false, 0
    -- Kept for handle compatibility; minis have no transparency control.
    function handle.setTransparency() end
    function handle.getTransparency()
      return 0
    end
    local requestedVisible = false
    local shape
    local width = definition.panel and context.Spec.MINI_W or (definition.size or context.Spec.CLASH_SIZE)
    local height = definition.panel and context.Spec.MINI_H or width
    local target = definition.position or UDim2.fromOffset(14, 160)
    -- Entrance/exit travel is a short 12px rise/sink with the fade,
    -- never a flight in from off-screen: the mini is born at its
    -- final size, transparent, just below its resting place.
    local function offsetPosition()
      return UDim2.new(target.X.Scale, target.X.Offset, target.Y.Scale, target.Y.Offset + 12)
    end
    root.Position = offsetPosition()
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
    local function paint(immediate)
      button.Text = current and onText or offText
      if not definition.panel then
        button.TextSize = (current and (definition.onTextSize or definition.textSize or 14) or (definition.offTextSize or definition.textSize or 14))
          * sizeScale
      end
      local color = current and tint or offColor
      if immediate or not root.Visible then
        button.BackgroundColor3 = color
      else
        motion.play(button, "control", { BackgroundColor3 = color })
      end
    end
    function handle.pulse()
      button:SetAttribute("ExodusBorderHover", 2)
      task.delay(0.14, function()
        if button.Parent then
          button:SetAttribute("ExodusBorderHover", 0)
        end
      end)
    end
    function handle.click()
      handle.pulse()
    end
    function handle.setValue(value)
      value = value == true
      if current == value then
        return
      end
      local first = current == nil
      current = value
      paint(first)
      if definition.panel and not first then
        handle.pulse()
      end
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
      paint(false)
    end
    function handle.setDimensions(x, y)
      assert(type(x) == "number" and x == x and math.abs(x) < math.huge and type(y) == "number" and y == y and math.abs(y) < math.huge, "Invalid Mini UI size")
      x, y = math.max(1, x), math.max(1, y)
      if x == width and y == height then
        return
      end
      width, height = x, y
      sizeScale = width / (definition.size or context.Spec.CLASH_SIZE)
      if root.Visible then
        motion.play(root, "feedback", { Size = UDim2.fromOffset(width, height) })
      else
        root.Size = UDim2.fromOffset(width, height)
      end
      paint(false)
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
      if root.Visible then
        motion.play(radius, "control", { CornerRadius = shape == "round" and UDim.new(0.5, 0) or UDim.new(0.25, 0) })
      else
        radius.CornerRadius = shape == "round" and UDim.new(0.5, 0) or UDim.new(0.25, 0)
      end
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
    local function fade(value, instant)
      local alpha = value and not invisible and 0 or 1
      local preset = instant and 0 or "surface"
      return motion.group(root, preset, { GroupTransparency = alpha })
    end
    function handle.setInvisible(value)
      value = value == true
      if value == invisible then
        return
      end
      invisible = value
      if shown then
        fade(true)
      end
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
    -- offscreenX is accepted for call compatibility only: minis no
    -- longer park off-screen, they fade/rise in place.
    function handle.setPosition(position, _offscreenX)
      if target == position then
        return
      end
      target = position
      if shown and not (handle.isDragging and handle.isDragging()) then
        motion.play(root, "feedback", { Position = target })
      elseif not root.Visible then
        root.Position = offsetPosition()
      end
      -- Mid-exit (visible but not shown): leave the running exit
      -- alone; the new target applies on the next entrance.
    end
    function handle.setVisible(value, instant)
      requestedVisible = value == true
      local allowed = context.options.miniAllowed
      value = requestedVisible and (not allowed or not allowed.read or allowed.read() ~= false)
      if shown == value then
        return
      end
      shown, revision = value, revision + 1
      local version = revision
      if value and not root.Visible then
        -- Fresh entrance: start transparent at the short offset.
        -- Interrupting an exit skips this snap, so reversing
        -- mid-fade never jumps in position, size or opacity.
        root.Position = offsetPosition()
        root.GroupTransparency = 1
        root.Visible = true
      end
      -- Instant is for the global hub fade: snap to the resting
      -- state so the one global fade is the only animation.
      -- Position and fade share the surface preset and start
      -- together, both on the root object.
      motion.play(root, instant and 0 or "surface", { Position = value and target or offsetPosition() })
      local tween = fade(value, instant)
      local function complete()
        if revision == version and root.Parent then
          root.Visible = value
        end
      end
      if tween then
        local connection
        connection = scope.connect(tween.Completed, function(state)
          scope.remove(connection)
          if state == Enum.PlaybackState.Completed then
            complete()
          end
        end)
        -- Safety: an entrance/exit spring that never lands must
        -- not leave the mini stuck invisible or half-faded.
        scope.delay(context.Spec.MOTION.surface.duration * 2 + 0.3, function()
          if revision == version and root.Parent then
            root.GroupTransparency = value and not invisible and 0 or 1
            if value and not (handle.isDragging and handle.isDragging()) then
              root.Position = target
            end
            complete()
          end
        end)
      else
        complete()
      end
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
      motion.play(button, "feedback", { TextTransparency = handle.enabled and 0 or 0.45 })
    end
    function handle.setText(value)
      onText, offText = tostring(value), tostring(value)
      paint(false)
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
          motion.cancelProperty(root, "Position")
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
