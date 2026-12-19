-- [[ ui/markers: world markers (ESP) and pointer drag ]]
--!optimize 2
--
-- Stateless construction helpers: ESP label/billboard/highlight plus
-- the two drag primitives (pointer drag bound to a target's bounds,
-- dragging a target by its handle). Nothing here knows about cards,
-- components or config; ui/kit re-exports these as Kit.markers /
-- Kit.drag / Kit.makeDraggable, which is the surface consumers use.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local State = import("ui/state")
local UIS = game:GetService("UserInputService")

local Markers = {}
local T = Theme.current

-- Pointer drag bound to a target's bounds (sliders, minis, color square).
function Markers.drag(scope, target, onChange, canStart)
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

-- World markers (ESP labels/highlights).
function Markers.label(name, parent)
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
function Markers.billboard(name, adornee, parent)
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
function Markers.highlight(esp, name, adornee, color)
  local highlight = Instance.new("Highlight")
  highlight:SetAttribute("UIComponent", true)
  highlight.Name = name
  highlight.Adornee = adornee
  highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
  highlight.FillColor = color
  highlight.FillTransparency = esp.FillTransparency
  highlight.OutlineColor = color
  highlight.OutlineTransparency = esp.OutlineTransparency
  highlight.Parent = adornee
  return highlight
end
function Markers.destroy(marker)
  if not marker then
    return
  end
  if marker.Gui then
    pcall(function()
      marker.Gui:Destroy()
    end)
  end
  if marker.Highlight then
    pcall(function()
      marker.Highlight:Destroy()
    end)
  end
end

-- Drag a target by handle(s) with threshold + viewport clamp.
-- opts: onDragEnd(), onDragMove(), canDrag(input) -> boolean,
-- coordinateScale() -> number, viewport() -> Vector2.
-- Returns isDragging() (true while dragging and until release settles).
function Markers.makeDraggable(scope, handles, target, opts)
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

return Markers
