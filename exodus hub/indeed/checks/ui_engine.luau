-- Small Roblox boundary fixture for executing the real UI in the Luau CLI.
-- Geometry and tween timing are deterministic. Exodus APIs are not mocked.
return function(engine)
  local signal, node, services, player, workspace = engine.signal, engine.node, engine.services, engine.player, engine.workspace
  local game, task, Enum = engine.game, engine.task, engine.Enum
  local Vector2, UDim, UDim2, Color3 = engine.Vector2, engine.UDim, engine.UDim2, engine.Color3
  local fixture = { queueTasks = true }
  local clock, scheduled = 0, {}
  local function enqueue(delay, callback, ...)
    local thread = coroutine.create(callback)
    if fixture.queueTasks then
      scheduled[#scheduled + 1] = { due = clock + delay, thread = thread, args = table.pack(...) }
    end
    return thread
  end
  local function advance(seconds)
    clock += seconds
    for _ = 1, 10000 do
      local index = nil
      for i, item in ipairs(scheduled) do
        if item.due <= clock and (not index or item.due < scheduled[index].due) then
          index = i
        end
      end
      if not index then
        return
      end
      local item = table.remove(scheduled, index)
      if coroutine.status(item.thread) ~= "dead" then
        local ok, reason = coroutine.resume(item.thread, table.unpack(item.args, 1, item.args.n))
        if not ok then
          fixture.warn("Deferred callback: " .. debug.traceback(item.thread, tostring(reason), 0))
        end
      end
    end
    error("Fixture scheduler did not settle")
  end
  task.defer = function(callback, ...) return enqueue(0, callback, ...) end
  task.spawn = task.defer
  task.delay = enqueue
  task.cancel = coroutine.close

  local vector2 = {}
  local function vectorXY(x, y) return setmetatable({ X = x or 0, Y = y or 0, __kind = "Vector2" }, vector2) end
  function vector2.__add(a, b) return vectorXY(a.X + b.X, a.Y + b.Y) end
  function vector2.__sub(a, b) return vectorXY(a.X - b.X, a.Y - b.Y) end
  function vector2.__div(a, b) return vectorXY(a.X / b, a.Y / b) end
  function vector2.__mul(a, b) return vectorXY(a.X * b, a.Y * b) end
  function vector2.__eq(a, b) return a.X == b.X and a.Y == b.Y end
  Vector2.new, Vector2.zero = vectorXY, vectorXY()

  function UDim.new(scale, offset) return { Scale = scale or 0, Offset = offset or 0, __kind = "UDim" } end
  local dimensions = {}
  function UDim2.new(xs, xo, ys, yo) return setmetatable({ X = UDim.new(xs, xo), Y = UDim.new(ys, yo), __kind = "UDim2" }, dimensions) end
  function UDim2.fromScale(x, y) return UDim2.new(x, 0, y, 0) end
  function UDim2.fromOffset(x, y) return UDim2.new(0, x, 0, y) end
  function dimensions.__add(a, b) return UDim2.new(a.X.Scale + b.X.Scale, a.X.Offset + b.X.Offset, a.Y.Scale + b.Y.Scale, a.Y.Offset + b.Y.Offset) end
  function dimensions.__sub(a, b) return UDim2.new(a.X.Scale - b.X.Scale, a.X.Offset - b.X.Offset, a.Y.Scale - b.Y.Scale, a.Y.Offset - b.Y.Offset) end
  function dimensions.__eq(a, b) return a.X.Scale == b.X.Scale and a.X.Offset == b.X.Offset and a.Y.Scale == b.Y.Scale and a.Y.Offset == b.Y.Offset end

  local fixtureTypes = setmetatable({}, { __mode = "k" })
  local function engineValue(kind, fields, methods)
    local value = newproxy(true)
    getmetatable(value).__index = function(_, key) return fields[key] or methods[key] end
    fixtureTypes[value] = kind
    return value
  end
  local function fixtureTypeof(value) return fixtureTypes[value] or engine.typeof(value) end

  local color = {}
  function color:Lerp(other, amount)
    return Color3.new(self.R + (other.R - self.R) * amount, self.G + (other.G - self.G) * amount, self.B + (other.B - self.B) * amount)
  end
  function color:ToHSV()
    local maximum, minimum = math.max(self.R, self.G, self.B), math.min(self.R, self.G, self.B)
    local delta = maximum - minimum
    if delta == 0 then
      return 0, 0, maximum
    end
    local hue
    if maximum == self.R then
      hue = (self.G - self.B) / delta
    elseif maximum == self.G then
      hue = 2 + (self.B - self.R) / delta
    else
      hue = 4 + (self.R - self.G) / delta
    end
    return (hue / 6) % 1, delta / maximum, maximum
  end
  function Color3.new(r, g, b) return engineValue("Color3", { R = r or 0, G = g or 0, B = b or 0 }, color) end
  function Color3.fromRGB(r, g, b) return Color3.new(r / 255, g / 255, b / 255) end
  function Color3.fromHSV(h, s, v)
    local function channel(n)
      local k = (n + h * 6) % 6
      return v - v * s * math.max(0, math.min(k, 4 - k, 1))
    end
    return Color3.new(channel(5), channel(3), channel(1))
  end

  local classes = {
    ScreenGui = "LayerCollector",
    BillboardGui = "LayerCollector",
    LayerCollector = "GuiBase2d",
    CanvasGroup = "GuiObject",
    Frame = "GuiObject",
    ScrollingFrame = "GuiObject",
    TextLabel = "GuiObject",
    TextBox = "GuiObject",
    TextButton = "GuiButton",
    ImageLabel = "GuiObject",
    ImageButton = "GuiButton",
    GuiButton = "GuiObject",
    GuiObject = "GuiBase2d",
  }
  local knownSignals = {
    "Activated",
    "AncestryChanged",
    "Changed",
    "ChildAdded",
    "ChildRemoved",
    "DescendantAdded",
    "DescendantRemoving",
    "Destroying",
    "FocusLost",
    "Focused",
    "InputBegan",
    "InputChanged",
    "InputEnded",
    "MouseButton1Click",
    "MouseEnter",
    "MouseLeave",
  }
  local instanceMethods, instanceMeta = {}, {}
  local Instance = {}
  local function getSignal(signals, key)
    if not signals[key] then
      signals[key] = signal()
    end
    return signals[key]
  end
  function Instance.new(class)
    local props = {
      ClassName = class,
      Name = class,
      Visible = true,
      Enabled = true,
      Active = false,
      Text = "",
      Image = "",
      BackgroundColor3 = Color3.new(1, 1, 1),
      BackgroundTransparency = 0,
      TextTransparency = 0,
      ImageTransparency = 0,
      ScrollBarImageTransparency = 0,
      GroupTransparency = 0,
      Transparency = 0,
      AbsoluteSize = Vector2.new(640, 400),
      AbsolutePosition = Vector2.zero,
      AbsoluteContentSize = Vector2.new(320, 20),
      AbsoluteCanvasSize = Vector2.new(640, 400),
      AbsoluteWindowSize = Vector2.new(640, 400),
      Position = UDim2.new(),
      Size = UDim2.new(),
      CanvasPosition = Vector2.zero,
      AnchorPoint = Vector2.zero,
      Padding = UDim.new(),
      PaddingBottom = UDim.new(),
      PaddingTop = UDim.new(),
      ZIndex = 1,
      LayoutOrder = 0,
      TextSize = 14,
      Font = Enum.Font.SourceSans,
      Rotation = 0,
      Scale = 1,
      DisplayOrder = 0,
    }
    for _, key in ipairs(knownSignals) do
      props[key] = signal()
    end
    return setmetatable({ props = props, children = {}, attributes = {}, signals = {}, attributeSignals = {}, __kind = "Instance" }, instanceMeta)
  end
  function instanceMethods:IsA(class)
    local candidate = self.ClassName
    while candidate do
      if candidate == class then
        return true
      end
      candidate = classes[candidate]
    end
    return class == "Instance"
  end
  function instanceMethods:GetChildren() return table.clone(self.children) end
  function instanceMethods:GetDescendants()
    local descendants = {}
    local function visit(parent)
      for _, child in ipairs(parent.children) do
        descendants[#descendants + 1] = child
        visit(child)
      end
    end
    visit(self)
    return descendants
  end
  function instanceMethods:FindFirstChild(name, recursive)
    for _, child in ipairs(recursive and self:GetDescendants() or self.children) do
      if child.Name == name then
        return child
      end
    end
    return nil
  end
  function instanceMethods:FindFirstChildOfClass(class)
    for _, child in ipairs(self.children) do
      if child.ClassName == class then
        return child
      end
    end
    return nil
  end
  function instanceMethods:FindFirstAncestorOfClass(class)
    local parent = self.Parent
    while parent do
      if parent.ClassName == class then
        return parent
      end
      parent = parent.Parent
    end
    return nil
  end
  function instanceMethods:IsDescendantOf(ancestor)
    local parent = self.Parent
    while parent do
      if parent == ancestor then
        return true
      end
      parent = parent.Parent
    end
    return false
  end
  function instanceMethods:GetPropertyChangedSignal(key) return getSignal(self.signals, key) end
  function instanceMethods:GetAttribute(key) return self.attributes[key] end
  function instanceMethods:GetAttributeChangedSignal(key) return getSignal(self.attributeSignals, key) end
  function instanceMethods:SetAttribute(key, value)
    if self.attributes[key] ~= value then
      self.attributes[key] = value
      if self.attributeSignals[key] then
        self.attributeSignals[key]:Fire()
      end
    end
  end
  function instanceMeta.__index(self, key)
    local props = rawget(self, "props")
    if props[key] ~= nil then
      return props[key]
    end
    return instanceMethods[key] or instanceMethods.FindFirstChild(self, key)
  end
  function instanceMeta.__newindex(self, key, value)
    if key == "Parent" then
      assert(not rawget(self, "parentLocked"), "The Parent property of " .. self.Name .. " is locked")
      assert(not value or fixtureTypeof(value) == "Instance" and not rawget(value, "parentLocked"), "Invalid instance parent")
    end
    local props = self.props
    local previous = props[key]
    if previous == value then
      return
    end
    props[key] = value
    if key == "Parent" then
      if previous then
        table.remove(previous.children, assert(table.find(previous.children, self)))
        previous.ChildRemoved:Fire(self)
      end
      if value then
        value.children[#value.children + 1] = self
        value.ChildAdded:Fire(self)
      end
      self.AncestryChanged:Fire(self, value)
    end
    if self.signals[key] then
      self.signals[key]:Fire()
    end
    self.Changed:Fire(key)
  end
  function instanceMethods:Destroy()
    if rawget(self, "destroying") then
      return
    end
    rawset(self, "destroying", true)
    self.Destroying:Fire()
    for _, child in ipairs(self:GetChildren()) do
      child:Destroy()
    end
    self.Parent = nil
    rawset(self, "parentLocked", true)
  end

  local playerGui = Instance.new("PlayerGui")
  function player:WaitForChild(name) return assert(self:FindFirstChild(name), "Missing fixture child " .. name) end
  function player:FindFirstChild(name) return name == "PlayerGui" and playerGui or nil end
  function player:FindFirstChildOfClass(class) return class == "PlayerGui" and playerGui or nil end
  workspace.CurrentCamera = node("Camera")
  workspace.CurrentCamera.ViewportSize = Vector2.new(1280, 800)
  local heartbeat = services.RunService.Heartbeat
  function heartbeat:Wait()
    advance(1 / 60)
    self:Fire(1 / 60)
    return 1 / 60
  end
  local textService = game:GetService("TextService")
  function textService:GetTextSize(text, size, _, bounds)
    local width = #text * size * 0.55
    return Vector2.new(math.min(width, bounds.X), size * math.max(1, math.ceil(width / math.max(1, bounds.X))))
  end
  local assets = game:GetService("ContentProvider")
  function assets:PreloadAsync(_, callback)
    if callback then
      callback("fixture", Enum.AssetFetchStatus.Success)
    end
  end
  local actions = game:GetService("ContextActionService")
  local boundActions = {}
  function actions:BindAction(name, callback, ...) boundActions[name] = callback end
  actions.BindActionAtPriority = actions.BindAction
  function actions:UnbindAction(name) boundActions[name] = nil end
  local tweens = game:GetService("TweenService")
  function tweens:Create(object, _, goals)
    local tween = { Completed = signal(), PlaybackState = Enum.PlaybackState.Begin }
    local version = 0
    function tween:Play()
      version += 1
      local epoch = version
      self.PlaybackState = Enum.PlaybackState.Playing
      task.defer(function()
        if epoch ~= version then
          return
        end
        for key, value in pairs(goals) do
          object[key] = value
        end
        self.PlaybackState = Enum.PlaybackState.Completed
        self.Completed:Fire(self.PlaybackState)
      end)
    end
    function tween:Cancel()
      version += 1
      self.PlaybackState = Enum.PlaybackState.Cancelled
      self.Completed:Fire(self.PlaybackState)
    end
    function tween.Completed:Wait()
      advance(0)
      return tween.PlaybackState
    end
    return tween
  end
  fixture.warnings = {}
  function fixture.warn(message) fixture.warnings[#fixture.warnings + 1] = tostring(message) end
  fixture.instance = Instance
  fixture.typeof = fixtureTypeof
  fixture.advance = advance
  fixture.playerGui = playerGui
  fixture.heartbeat = heartbeat
  return fixture
end
