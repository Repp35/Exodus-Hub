-- [[ ui/components/mini: floating mini ball / panel button ]]
--!optimize 2
-- Definition fields are documented in ui/floating.luau (mini declarations);
-- this factory also accepts the raw component fields: text/title, value,
-- color/onColor/offColor, onText/offText, textSize/onTextSize/offTextSize,
-- size, shape, panel, action, pulse, draggable, locked/lockKey (position
-- lock, not component locked), movable/movableKey, invisibleKey,
-- allowOffscreen (boolean | () -> boolean), scaleKey, squareKey, visible,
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
  local inst, kit, C = context.inst, context.kit, context.C
  if not definition.panel then
    local size = definition.size or context.Theme.CLASH_SIZE
    local button = inst("TextButton", {
      Name = definition.name or "MiniUI",
      Size = UDim2.fromOffset(size, size),
      Position = UDim2.fromOffset(-size - 40, 0),
      BackgroundColor3 = context.Theme.opaqueSurface(C.surface),
      BackgroundTransparency = 1,
      TextTransparency = 1,
      Text = "",
      TextColor3 = C.text,
      TextSize = definition.textSize or 14,
      Font = context.Theme.FONT.strong,
      Active = true,
      Visible = false,
      ZIndex = 8,
    }, parent)
    local radius = kit.corner(button, 999)
    -- The ball starts fully transparent for its entrance fade, so
    -- kit.corner skips the outline; add it explicitly, hidden until
    -- the fade brings it in with everything else.
    kit.outline(button, 1)
    local icon
    if definition.icon then
      icon = inst("ImageLabel", {
        Name = "Icon",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(0.55, 0.55),
        BackgroundTransparency = 1,
        Image = definition.icon,
        ImageColor3 = Color3.new(1, 1, 1),
        ScaleType = Enum.ScaleType.Fit,
        ZIndex = 9,
      }, button)
    end
    return button, button, button, radius, icon
  end
  local root = inst("CanvasGroup", {
    Name = definition.name or "MiniPanel",
    Visible = false,
    GroupTransparency = 1,
    Size = UDim2.fromOffset(context.Theme.MINI_W, context.Theme.MINI_H),
    -- Transparent glass over the game, like the notification.
    BackgroundColor3 = context.Theme.opaqueSurface(C.surface),
    BackgroundTransparency = 0,
    ZIndex = 15,
  }, parent)
  local radius = kit.corner(root, 14)
  kit.corner(
    inst("Frame", {
      Size = UDim2.new(1, 8, 1, 8),
      Position = UDim2.fromOffset(-4, -4),
      BackgroundColor3 = C.bg,
      BackgroundTransparency = 0.92,
      ZIndex = 14,
    }, root),
    18,
    true
  )
  local header = inst("Frame", {
    Size = UDim2.new(1, 0, 0.22, 0),
    BackgroundColor3 = context.Theme.opaqueSurface(C.card),
    BackgroundTransparency = 0,
    ZIndex = 16,
  }, root)
  kit.corner(header, 14)
  inst("Frame", {
    Size = UDim2.new(1, 0, 0, 12),
    Position = UDim2.new(0, 0, 1, -12),
    BackgroundColor3 = C.card,
    BackgroundTransparency = 1,
    ZIndex = 16,
  }, header)
  kit.corner(inst("Frame", { Size = UDim2.new(0.5, 0, 0, 2), Position = UDim2.new(0.25, 0, 0, 0), BackgroundColor3 = C.border, ZIndex = 17 }, header), 1, true)
  inst("TextLabel", {
    Size = UDim2.new(1, -16, 1, 0),
    Position = UDim2.fromOffset(8, 0),
    BackgroundTransparency = 1,
    Text = definition.title or "Ação",
    TextColor3 = C.text,
    TextTransparency = 0.35,
    TextScaled = true,
    TextXAlignment = Enum.TextXAlignment.Center,
    Font = context.Theme.FONT.strong,
    ZIndex = 17,
  }, header)
  local button = inst("TextButton", {
    Name = "ActionButton",
    Size = UDim2.new(1, -12, 0.78, -8),
    Position = UDim2.new(0, 6, 0.22, 3),
    BackgroundColor3 = context.Theme.opaqueSurface(C.surface),
    BackgroundTransparency = 0,
    Text = "OFF",
    TextColor3 = C.text,
    TextScaled = true,
    Font = context.Theme.FONT.strong,
    ZIndex = 16,
  }, root)
  kit.corner(button, 10)
  inst("UITextSizeConstraint", { MaxTextSize = 30, MinTextSize = 12 }, button)
  return root, button, header, radius
end
function Mini.install(context)
  function context.components.mini(parent, definition)
    definition = definition or {}
    local kit, C = context.kit, context.C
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
    local root, button, header, radius, icon = surface(context, parent, definition)
    -- Universal outline on every mini surface: ball, panel root and
    -- header, and the panel action button (kit.outline reuses the
    -- stroke kit.corner already added where the surface was opaque).
    local buttonOutline = kit.outline(button)
    if definition.panel then
      kit.outline(root)
      kit.outline(header)
    end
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
        motion.play(groupScale, "control", { Scale = scale })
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
    local clickScale
    if actionButton then
      clickScale = button == root and groupScale or context.inst("UIScale", { Scale = 1 }, button)
    end
    local current, shown, invisible, revision = nil, false, false, 0
    -- Configurable background transparency (native mini control);
    -- solid by default (owner), transparency only via its slider.
    -- Text/icon stay solid either way.
    local transparency = math.clamp(tonumber(definition.transparency) or 0, 0, 0.95)
    function handle.setTransparency(value)
      transparency = math.clamp(tonumber(value) or 0, 0, 0.95)
      if definition.panel then
        root.BackgroundTransparency = transparency
        header.BackgroundTransparency = transparency
        button.BackgroundTransparency = transparency
      elseif shown and not invisible then
        button.BackgroundTransparency = transparency
      end
    end
    function handle.getTransparency()
      return transparency
    end
    local requestedVisible = false
    local shape
    local width = definition.panel and context.Theme.MINI_W or (definition.size or context.Theme.CLASH_SIZE)
    local height = definition.panel and context.Theme.MINI_H or width
    local target = definition.position or UDim2.fromOffset(14, 160)
    local hiddenX = definition.panel and ((workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.X or 1920) + 30) or -width - 40
    root.Position = UDim2.fromOffset(hiddenX, target.Y.Offset)
    -- Neutral by default (owner): on is the mid lavender-gray fill
    -- (opaque twin, minis live outside the menu), off the dark
    -- surface; only explicit definition colors hue a mini.
    local tintCustom = definition.color ~= nil or definition.onColor ~= nil
    local tint = definition.color or definition.onColor or context.Theme.opaqueSurface(C.toggleOn)
    local offColor = definition.offColor or (actionButton and definition.color) or context.Theme.opaqueSurface(C.surface)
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
      local textColor = C.text
      if immediate then
        button.BackgroundColor3, button.TextColor3 = color, textColor
        buttonOutline.Color = context.Theme.outline(color)
      else
        motion.play(button, "control", { BackgroundColor3 = color, TextColor3 = textColor })
        motion.play(buttonOutline, "control", { Color = context.Theme.outline(color) })
      end
    end
    function handle.pulse()
      local pressed = definition.panel and UDim2.new(1, -14, 0.78, -12) or UDim2.fromOffset(width - 6, height - 6)
      local restored = definition.panel and UDim2.new(1, -12, 0.78, -8) or UDim2.fromOffset(width, height)
      motion.play(button, "press", { Size = pressed }, function()
        motion.play(button, "feedback", { Size = restored })
      end)
    end
    function handle.click()
      if not clickScale then
        return
      end
      local factor = clickScale == groupScale and groupFactor or 1
      motion.play(clickScale, "press", { Scale = 0.9 * factor }, function()
        motion.play(clickScale, "feedback", { Scale = 1.04 * factor }, function()
          motion.play(clickScale, "control", { Scale = factor })
        end)
      end)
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
      tint, tintCustom = value, true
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
      sizeScale = width / (definition.size or context.Theme.CLASH_SIZE)
      motion.play(root, "feedback", { Size = UDim2.fromOffset(width, height) })
      paint(false)
    end
    function handle.setSize(value)
      assert(type(value) == "number" and value == value and math.abs(value) < math.huge, "Invalid Mini UI size")
      value = math.clamp(value, 28, 384)
      handle.setDimensions(value, definition.panel and value * context.Theme.MINI_H / context.Theme.MINI_W or value)
    end
    function handle.setShape(value)
      assert(value == "square" or value == "round", "Mini UI shape must be square or round")
      if shape == value or definition.panel then
        return
      end
      shape = value
      motion.play(radius, "control", { CornerRadius = shape == "round" and UDim.new(0.5, 0) or UDim.new(0.25, 0) })
    end
    function handle.setAppearance(scale, square)
      scale = math.clamp(tonumber(scale) or 1, 0.5, 2)
      handle.setShape(square == true and "square" or "round")
      if definition.panel then
        handle.setDimensions(context.Theme.MINI_W * scale, context.Theme.MINI_H * scale)
      else
        handle.setSize((definition.size or context.Theme.CLASH_SIZE) * scale)
      end
    end
    local function fade(value, instant)
      local alpha = value and not invisible and 0 or 1
      local preset = instant and 0 or "panel"
      if definition.panel then
        return motion.group(root, preset, { GroupTransparency = alpha })
      end
      if icon then
        motion.play(icon, preset, { ImageTransparency = alpha })
      end
      -- The outline is part of the object: it fades with everything
      -- else, same preset/time, never on its own schedule.
      motion.play(buttonOutline, preset, { Transparency = alpha == 0 and 0.25 or 1 })
      return motion.play(button, preset, {
        TextTransparency = alpha,
        BackgroundTransparency = value and not invisible and transparency or 1,
      })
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
    if definition.transparencyKey then
      local function refreshTransparency()
        handle.setTransparency(context.read(definition.transparencyKey, 0))
      end
      context.bind(handle, definition.transparencyKey, refreshTransparency)
      refreshTransparency()
    end
    if definition.invisibleKey then
      local function refreshInvisible()
        handle.setInvisible(context.read(definition.invisibleKey, false) == true)
      end
      context.bind(handle, definition.invisibleKey, refreshInvisible)
      refreshInvisible()
    end
    function handle.setPosition(position, offscreenX)
      if target == position and hiddenX == offscreenX then
        return
      end
      target, hiddenX = position, offscreenX or hiddenX
      if shown then
        motion.play(root, "feedback", { Position = target })
      else
        root.Position = UDim2.fromOffset(hiddenX, target.Y.Offset)
      end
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
      if value then
        root.Visible = true
      end
      -- Instant is for the global hub fade: snap to the resting
      -- state so the one global fade is the only animation.
      motion.play(root, instant and 0 or "panel", { Position = value and target or UDim2.fromOffset(hiddenX, target.Y.Offset) })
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
    if definition.draggable ~= false then
      kit.drag(scope, header, function(input)
        if not dragStart then
          dragStart, initial, dragged = input.Position, root.Position, false
          return
        end
        local delta = input.Position - dragStart
        if delta.X * delta.X + delta.Y * delta.Y < context.Theme.DRAG_THRESHOLD_SQ and not dragged then
          return
        end
        dragged = true
        local scale = math.max(0.01, root.AbsoluteSize.X / math.max(1, root.Size.X.Offset))
        local view = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or parent.AbsoluteSize
        local x, y = initial.X.Offset + delta.X / scale, initial.Y.Offset + delta.Y / scale
        local allowOffscreen = definition.allowOffscreen
        if type(allowOffscreen) == "function" then
          allowOffscreen = allowOffscreen() == true
        elseif allowOffscreen == nil then
          local ok, value = pcall(context.read, "AllowOffscreenUI", false)
          allowOffscreen = ok and value == true
        end
        if not allowOffscreen then
          x = math.clamp(x, 0, math.max(0, view.X / scale - root.Size.X.Offset))
          y = math.clamp(y, 0, math.max(0, view.Y / scale - root.Size.Y.Offset))
        end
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
