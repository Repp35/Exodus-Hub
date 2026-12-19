-- [[ ui/native/mouse_lock: draggable native mouse-lock button ]]
--!optimize 2
-- mouseLock.create(scope, playerGui, definition) -> handle
-- { setOptions({ visible, active, locked, scale, x, y, vibration }),
--   isAlive(), destroy() }
-- definition: name?, layer?, onActivate() -> false to veto,
-- onMove(xFraction, yFraction). Anchors next to the touch JumpButton,
-- cross-fades the on/off artwork, fades out on destroy.

local Motion = import("ui/motion")
local State = import("ui/state")
local Kit = import("ui/kit")
local Native = {}
local OFF = "rbxasset://textures/ui/mouseLock_off@2x.png"
local ON = "rbxasset://textures/ui/mouseLock_on@2x.png"
local function instance(kind, properties, parent)
  local object = Instance.new(kind)
  for key, value in pairs(properties) do
    object[key] = value
  end
  object.Parent = parent
  return object
end
function Native.create(scope, parent, definition)
  scope = scope.child()
  local motion = Motion.create(scope)
  local input = game:GetService("UserInputService")
  local options, jump, jumpScope, haptic = {}, nil, nil, nil
  local start, origin, held, dragged, retired
  local diameter, positionTarget, sizeTarget
  local gui = instance("ScreenGui", {
    Name = definition.name or "NativeMouseLock",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
  }, nil)
  local area = instance("Frame", { Name = "Controls", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Active = false }, gui)
  -- The hitbox consumes the entire button, including its transparent pixels.
  local button = instance("ImageButton", {
    Name = "MouseLockButton",
    BackgroundTransparency = 1,
    AutoButtonColor = false,
    Active = true,
    Selectable = false,
    Image = "",
    Size = UDim2.fromOffset(0, 0),
    Visible = false,
    ZIndex = 10,
  }, area)
  local art = instance("CanvasGroup", {
    BackgroundTransparency = 1,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromScale(1, 1),
    GroupTransparency = 1,
    ZIndex = 10,
  }, button)
  local offImage = instance("ImageLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Image = OFF, ZIndex = 10 }, art)
  local onImage = offImage:Clone()
  onImage.Image, onImage.ImageTransparency = ON, 1
  onImage.Parent = art
  scope.add(State.mountLayer(scope, gui, parent, definition.layer or 0))
  gui.Parent = parent
  local function geometry()
    local size = area.AbsoluteSize
    return size, math.max(0, size.X - (diameter or 0)), math.max(0, size.Y - (diameter or 0))
  end
  local function position(x, y)
    local _, maxX, maxY = geometry()
    local target = UDim2.fromOffset(math.clamp(x, 0, maxX), math.clamp(y, 0, maxY))
    if target == positionTarget then
      return
    end
    local previous = positionTarget
    positionTarget = target
    if held or not previous or not button.Visible then
      button.Position = target
    else
      motion.play(button, "feedback", { Position = target })
    end
  end
  local function layout()
    if not scope.alive then
      return
    end
    local view = area.AbsoluteSize
    if view.X <= 0 or view.Y <= 0 then
      return
    end
    local responsive = math.clamp(math.min(view.X, view.Y) / 600, 0.85, 1.5)
    local nativeSize = jump and jump.Parent and jump.AbsoluteSize.X * 0.65 or 56 * responsive
    diameter = math.clamp(nativeSize * (options.scale or 1), 24, math.max(24, math.min(view.X, view.Y)))
    local size = UDim2.fromOffset(diameter, diameter)
    if size ~= sizeTarget then
      if not sizeTarget then
        button.Size = size
      else
        motion.play(button, "feedback", { Size = size })
      end
      sizeTarget = size
    end
    if held then
      return
    end
    if options.x ~= nil and options.y ~= nil then
      position(options.x * math.max(0, view.X - diameter), options.y * math.max(0, view.Y - diameter))
    elseif jump and jump.Parent then
      local at = jump.AbsolutePosition - area.AbsolutePosition
      position(at.X - diameter - 12 * responsive, at.Y + (jump.AbsoluteSize.Y - diameter) / 2)
    else
      position(view.X - diameter - 152 * responsive, view.Y - diameter - 50 * responsive)
    end
  end
  local function findJump()
    local touchGui = parent:FindFirstChild("TouchGui")
    local candidate = touchGui and touchGui:FindFirstChild("JumpButton", true)
    candidate = candidate and candidate:IsA("GuiObject") and candidate or nil
    if candidate == jump then
      return
    end
    if jumpScope then
      jumpScope.destroy()
    end
    jump = candidate
    if jump then
      jumpScope = scope.child()
      jumpScope.connect(jump:GetPropertyChangedSignal("AbsolutePosition"), layout)
      jumpScope.connect(jump:GetPropertyChangedSignal("AbsoluteSize"), layout)
      jumpScope.connect(jump.AncestryChanged, findJump)
    end
    layout()
  end
  local function finish(event)
    if not held or event and event ~= held then
      return
    end
    local moved = dragged
    held, start, origin = nil, nil, nil
    if moved and definition.onMove then
      local _, maxX, maxY = geometry()
      definition.onMove(maxX > 0 and button.Position.X.Offset / maxX or 0, maxY > 0 and button.Position.Y.Offset / maxY or 0)
    end
    scope.defer(function()
      dragged = false
    end)
  end
  Kit.drag(scope, button, function(event)
    if not held then
      held, start, origin, dragged = event, event.Position, button.Position, false
      return
    end
    local delta = event.Position - start
    if not dragged and delta.X * delta.X + delta.Y * delta.Y < 36 then
      return
    end
    dragged = true
    position(origin.X.Offset + delta.X, origin.Y.Offset + delta.Y)
  end, function()
    return options.visible == true and not options.locked
  end)
  scope.connect(input.InputEnded, finish)
  scope.connect(input.WindowFocusReleased, function()
    finish(nil)
  end)
  scope.connect(button.Activated, function()
    if dragged or not options.visible or not definition.onActivate then
      return
    end
    if definition.onActivate() == false then
      return
    end
  end)
  scope.connect(area:GetPropertyChangedSignal("AbsoluteSize"), layout)
  scope.connect(parent.DescendantAdded, function(item)
    if item.Name == "JumpButton" then
      findJump()
    end
  end)
  scope.connect(parent.DescendantRemoving, function(item)
    if item == jump then
      scope.defer(findJump)
    end
  end)
  local buttonRevision = 0
  local handle = {}
  function handle.setOptions(value)
    if not scope.alive then
      return
    end
    if value.locked or not value.visible then
      finish(nil)
    end
    local previous = options
    options = value
    button.Active = value.visible == true
    layout()
    if value.active ~= previous.active then
      motion.play(offImage, "feedback", { ImageTransparency = value.active and 1 or 0 })
      motion.play(onImage, "feedback", { ImageTransparency = value.active and 0 or 1 })
      if previous.active ~= nil and value.visible and value.vibration then
        pcall(function()
          if not haptic then
            haptic = instance("HapticEffect", { Type = Enum.HapticEffectType.UIClick }, button)
          end
          haptic:Play()
        end)
      end
    end
    if value.visible ~= previous.visible then
      buttonRevision += 1
      local revision = buttonRevision
      if value.visible then
        button.Visible = true
      end
      motion.group(art, "feedback", { GroupTransparency = value.visible and 0 or 1 }, function()
        if buttonRevision == revision then
          button.Visible = value.visible == true
        end
      end)
    end
  end

  function handle.destroy()
    if retired then
      return
    end
    retired = true
    scope.destroy()
    button.Active = false
    if haptic then
      pcall(function()
        haptic:Stop()
      end)
    end
    local retirement = import("core/lifetime").scope()
    local fade = Motion.create(retirement)
    retirement.add(function()
      gui:Destroy()
    end)
    fade.group(art, "feedback", { GroupTransparency = 1 })
    retirement.delay(0.2, retirement.destroy)
  end
  function handle.isAlive()
    return not retired and scope.alive and gui.Parent ~= nil
  end
  findJump()
  return handle
end
return Native
