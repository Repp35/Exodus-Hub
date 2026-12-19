-- Startup execution harness for indeed/validate.py (STARTUP group).
-- Generated per run: validate.py substitutes the __PLACEHOLDER__ bodies
-- with the real loader source and the real dist/index.json +
-- dist/runtime.json from disk (the bundle loader is instrumented with an
-- execution counter so the self-update handoff can be asserted).
-- Only the Roblox/executor environment is stubbed; every hub module --
-- loader, core, UI, universal, games -- executes for real, as in game.
-- task runs on a virtual-time scheduler; Heartbeat:Wait advances it, so
-- tweens/present complete without real frames and the 10s update poll
-- stays parked. No network: request serves the dist bodies from disk.

local function jsonDecode(_, text)
  local pos, len = 1, #text
  local parseValue
  local function skip()
    while pos <= len and text:sub(pos, pos):match("%s") do
      pos += 1
    end
  end
  local function parseString()
    pos += 1
    local out = {}
    while pos <= len do
      local c = text:sub(pos, pos)
      if c == '"' then
        pos += 1
        return table.concat(out)
      elseif c == "\\" then
        local e = text:sub(pos + 1, pos + 1)
        pos += 2
        if e == "n" then
          out[#out + 1] = "\n"
        elseif e == "t" then
          out[#out + 1] = "\t"
        elseif e == "r" then
          out[#out + 1] = "\r"
        elseif e == "b" then
          out[#out + 1] = "\b"
        elseif e == "f" then
          out[#out + 1] = "\f"
        elseif e == "u" then
          local code = tonumber(text:sub(pos, pos + 3), 16) or 0
          pos += 4
          if code >= 0xD800 and code <= 0xDBFF and text:sub(pos, pos + 1) == "\\u" then
            local lo = tonumber(text:sub(pos + 2, pos + 5), 16) or 0
            pos += 6
            code = 0x10000 + (code - 0xD800) * 0x400 + (lo - 0xDC00)
          end
          out[#out + 1] = utf8.char(code)
        else
          out[#out + 1] = e
        end
      else
        out[#out + 1] = c
        pos += 1
      end
    end
    error("unterminated JSON string")
  end
  parseValue = function()
    skip()
    local c = text:sub(pos, pos)
    if c == "{" then
      pos += 1
      local t = {}
      skip()
      if text:sub(pos, pos) == "}" then
        pos += 1
        return t
      end
      while true do
        skip()
        local k = parseString()
        skip()
        pos += 1
        t[k] = parseValue()
        skip()
        local d = text:sub(pos, pos)
        pos += 1
        if d == "}" then
          break
        end
      end
      return t
    elseif c == "[" then
      pos += 1
      local t = {}
      skip()
      if text:sub(pos, pos) == "]" then
        pos += 1
        return t
      end
      while true do
        t[#t + 1] = parseValue()
        skip()
        local d = text:sub(pos, pos)
        pos += 1
        if d == "]" then
          break
        end
      end
      return t
    elseif c == '"' then
      return parseString()
    elseif text:sub(pos, pos + 3) == "true" then
      pos += 4
      return true
    elseif text:sub(pos, pos + 4) == "false" then
      pos += 5
      return false
    elseif text:sub(pos, pos + 3) == "null" then
      pos += 4
      return nil
    else
      local num = text:match("^%-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
      pos += #num
      return tonumber(num)
    end
  end
  return parseValue()
end

-- Environment stubs: Roblox + executor only. No hub module is stubbed.
local function typed(kind, t, mt)
  mt = mt or {}
  mt.__type = kind
  return setmetatable(t, mt)
end
local function typeofStub(v)
  local mt = getmetatable(v)
  if type(mt) == "table" and mt.__type then
    return mt.__type
  end
  return type(v)
end

local Vector2, Vector3, UDim, UDim2, Color3, CFrame
Vector2 = {
  new = function(x, y)
    return typed("Vector2", { X = x or 0, Y = y or 0 }, {
      __add = function(a, b)
        return Vector2.new(a.X + b.X, a.Y + b.Y)
      end,
      __sub = function(a, b)
        return Vector2.new(a.X - b.X, a.Y - b.Y)
      end,
      __mul = function(a, b)
        if type(a) == "number" then
          a, b = b, a
        end
        return Vector2.new(a.X * b, a.Y * b)
      end,
      __div = function(a, b)
        return Vector2.new(a.X / b, a.Y / b)
      end,
      __eq = function(a, b)
        return a.X == b.X and a.Y == b.Y
      end,
      __index = function(self, k)
        if k == "Magnitude" then
          return math.sqrt(self.X ^ 2 + self.Y ^ 2)
        end
        if k == "Unit" then
          local m = math.sqrt(self.X ^ 2 + self.Y ^ 2)
          return m > 0 and Vector2.new(self.X / m, self.Y / m) or Vector2.new(0, 0)
        end
        if k == "Dot" then
          return function(_, o)
            return self.X * o.X + self.Y * o.Y
          end
        end
        if k == "Lerp" then
          return function(_, o, a)
            return Vector2.new(self.X + (o.X - self.X) * a, self.Y + (o.Y - self.Y) * a)
          end
        end
        return nil
      end,
    })
  end,
}
Vector3 = {
  new = function(x, y, z)
    return typed("Vector3", { X = x or 0, Y = y or 0, Z = z or 0 }, {
      __add = function(a, b)
        return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
      end,
      __sub = function(a, b)
        return Vector3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
      end,
      __mul = function(a, b)
        if type(a) == "number" then
          a, b = b, a
        end
        if type(b) == "number" then
          return Vector3.new(a.X * b, a.Y * b, a.Z * b)
        end
        return Vector3.new(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
      end,
      __div = function(a, b)
        return Vector3.new(a.X / b, a.Y / b, a.Z / b)
      end,
      __unm = function(a)
        return Vector3.new(-a.X, -a.Y, -a.Z)
      end,
      __eq = function(a, b)
        return a.X == b.X and a.Y == b.Y and a.Z == b.Z
      end,
      __index = function(self, k)
        if k == "Magnitude" then
          return math.sqrt(self.X ^ 2 + self.Y ^ 2 + self.Z ^ 2)
        end
        if k == "Unit" then
          local m = math.sqrt(self.X ^ 2 + self.Y ^ 2 + self.Z ^ 2)
          return m > 0 and Vector3.new(self.X / m, self.Y / m, self.Z / m) or Vector3.new(0, 0, 0)
        end
        if k == "Dot" then
          return function(_, o)
            return self.X * o.X + self.Y * o.Y + self.Z * o.Z
          end
        end
        if k == "Cross" then
          return function(_, o)
            return Vector3.new(self.Y * o.Z - self.Z * o.Y, self.Z * o.X - self.X * o.Z, self.X * o.Y - self.Y * o.X)
          end
        end
        if k == "Lerp" then
          return function(_, o, a)
            return Vector3.new(self.X + (o.X - self.X) * a, self.Y + (o.Y - self.Y) * a, self.Z + (o.Z - self.Z) * a)
          end
        end
        return nil
      end,
    })
  end,
}
Vector3.zero = Vector3.new(0, 0, 0)
Vector3.one = Vector3.new(1, 1, 1)
Vector2.zero = Vector2.new(0, 0)
Vector2.one = Vector2.new(1, 1)
UDim = {
  new = function(s, o)
    return typed("UDim", { Scale = s or 0, Offset = o or 0 }, {
      __add = function(a, b)
        return UDim.new(a.Scale + b.Scale, a.Offset + b.Offset)
      end,
      __sub = function(a, b)
        return UDim.new(a.Scale - b.Scale, a.Offset - b.Offset)
      end,
    })
  end,
}
UDim2 = {
  new = function(a, b, c, d)
    if typeofStub(a) == "UDim" then
      return typed("UDim2", { X = a, Y = b }, UDim2._mt)
    end
    return typed("UDim2", { X = UDim.new(a or 0, b or 0), Y = UDim.new(c or 0, d or 0) }, UDim2._mt)
  end,
  fromOffset = function(x, y)
    return UDim2.new(0, x or 0, 0, y or 0)
  end,
  fromScale = function(x, y)
    return UDim2.new(x or 0, 0, y or 0, 0)
  end,
}
UDim2._mt = {
  __add = function(a, b)
    return UDim2.new(a.X + b.X, a.Y + b.Y)
  end,
  __sub = function(a, b)
    return UDim2.new(a.X - b.X, a.Y - b.Y)
  end,
  __index = function(self, k)
    if k == "Width" then
      return self.X
    end
    if k == "Height" then
      return self.Y
    end
    if k == "Lerp" then
      return function(_, o, a)
        return UDim2.new(
          self.X.Scale + (o.X.Scale - self.X.Scale) * a,
          self.X.Offset + (o.X.Offset - self.X.Offset) * a,
          self.Y.Scale + (o.Y.Scale - self.Y.Scale) * a,
          self.Y.Offset + (o.Y.Offset - self.Y.Offset) * a
        )
      end
    end
    return nil
  end,
}
Color3 = {
  new = function(r, g, b)
    return typed("Color3", { R = r or 0, G = g or 0, B = b or 0 }, Color3._mt)
  end,
  fromRGB = function(r, g, b)
    return Color3.new((r or 0) / 255, (g or 0) / 255, (b or 0) / 255)
  end,
  fromHSV = function(h, s, v)
    h = (h or 0) % 1
    s, v = s or 0, v or 0
    local c = v * s
    local x = c * (1 - math.abs((h * 6) % 2 - 1))
    local m = v - c
    local sector = math.floor(h * 6) % 6
    local rgb = { { c, x, 0 }, { x, c, 0 }, { 0, c, x }, { 0, x, c }, { x, 0, c }, { c, 0, x } }
    local channels = rgb[sector + 1]
    return Color3.new(channels[1] + m, channels[2] + m, channels[3] + m)
  end,
  fromHex = function()
    return Color3.new(1, 1, 1)
  end,
}
Color3._mt = {
  __index = function(self, k)
    if k == "Lerp" then
      return function(_, o, a)
        return Color3.new(self.R + (o.R - self.R) * a, self.G + (o.G - self.G) * a, self.B + (o.B - self.B) * a)
      end
    end
    if k == "ToHex" then
      return function()
        return "ffffff"
      end
    end
    if k == "ToHSV" then
      return function()
        local max = math.max(self.R, self.G, self.B)
        local min = math.min(self.R, self.G, self.B)
        local delta = max - min
        local hue = 0
        if delta > 0 then
          if max == self.R then
            hue = ((self.G - self.B) / delta) % 6
          elseif max == self.G then
            hue = (self.B - self.R) / delta + 2
          else
            hue = (self.R - self.G) / delta + 4
          end
          hue /= 6
        end
        return hue, max > 0 and delta / max or 0, max
      end
    end
    return nil
  end,
}
CFrame = {
  new = function(...)
    local a = { ... }
    local pos = Vector3.new(0, 0, 0)
    if typeofStub(a[1]) == "Vector3" then
      pos = a[1]
    elseif type(a[1]) == "number" then
      pos = Vector3.new(a[1], a[2] or 0, a[3] or 0)
    end
    return typed(
      "CFrame",
      { Position = pos, LookVector = Vector3.new(0, 0, -1), RightVector = Vector3.new(1, 0, 0), UpVector = Vector3.new(0, 1, 0) },
      CFrame._mt
    )
  end,
  lookAt = function(eye)
    return CFrame.new(eye)
  end,
  Angles = function()
    return CFrame.new()
  end,
  fromEulerAnglesXYZ = function()
    return CFrame.new()
  end,
}
CFrame._mt = {
  __mul = function(a, b)
    if typeofStub(b) == "Vector3" then
      return a.Position + b
    end
    return CFrame.new(a.Position + (b.Position or Vector3.zero))
  end,
  __index = function(self, k)
    if k == "Inverse" then
      return function()
        return CFrame.new(-self.Position)
      end
    end
    if k == "Lerp" then
      return function(_, o, a)
        return CFrame.new(self.Position:Lerp(o.Position, a))
      end
    end
    if k == "PointToWorldSpace" or k == "PointToObjectSpace" then
      return function(_, v)
        return v
      end
    end
    if k == "VectorToWorldSpace" or k == "VectorToObjectSpace" then
      return function(_, v)
        return v
      end
    end
    if k == "GetComponents" then
      return function()
        return self.Position.X, self.Position.Y, self.Position.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1
      end
    end
    return nil
  end,
}

local enumTypes = {}
local Enum = setmetatable({}, {
  __index = function(_, typeName)
    if not enumTypes[typeName] then
      local items = {}
      local enumType
      enumType = typed("Enum", { Name = typeName }, {
        __index = function(_, itemName)
          if not items[itemName] then
            items[itemName] = typed("EnumItem", { Name = itemName, Value = 0 })
            rawset(items[itemName], "EnumType", enumType)
          end
          return items[itemName]
        end,
      })
      enumTypes[typeName] = enumType
    end
    return enumTypes[typeName]
  end,
})

local pumpRef = nil
local function signal()
  local handlers = {}
  local sig = typed("RBXScriptSignal", {})
  local mt = getmetatable(sig)
  mt.__index = function(_, k)
    if k == "Connect" then
      return function(_, fn)
        local conn = typed("RBXScriptConnection", { Connected = true })
        getmetatable(conn).__index = function(_, ck)
          if ck == "Disconnect" then
            return function()
              conn.Connected = false
            end
          end
          return nil
        end
        handlers[#handlers + 1] = { fn = fn, conn = conn }
        return conn
      end
    end
    if k == "Once" then
      return function(_, fn)
        local conn
        conn = sig:Connect(function(...)
          conn:Disconnect()
          fn(...)
        end)
        return conn
      end
    end
    if k == "Wait" then
      return function()
        -- A frame wait advances virtual time: deferred tween completions
        -- and delays run, exactly what a real frame would unblock.
        if pumpRef then
          pumpRef(1)
        end
        return 1 / 60
      end
    end
    if k == "Fire" then
      return function(_, ...)
        for _, h in ipairs(handlers) do
          if h.conn.Connected then
            h.fn(...)
          end
        end
      end
    end
    return nil
  end
  return sig
end

-- Virtual-time task scheduler: spawn/defer/delay queue coroutines, wait
-- yields. pump() runs them in wake order up to a virtual-time budget, so
-- frame loops and the 10s update poll stay parked instead of spinning.
local scheduler = { now = 0, queue = {}, seq = 0, managed = {} }
local function schedule(fn, delay, ...)
  scheduler.seq += 1
  local entry = { wake = scheduler.now + (delay or 0), seq = scheduler.seq, co = coroutine.create(fn), args = { ... }, started = false }
  scheduler.managed[entry.co] = true
  scheduler.queue[#scheduler.queue + 1] = entry
  return entry
end
local taskStub = {}
function taskStub.spawn(fn, ...)
  if type(fn) == "thread" then
    return fn
  end
  return schedule(fn, 0, ...).co
end
function taskStub.defer(fn, ...)
  return schedule(fn, 0, ...).co
end
function taskStub.delay(seconds, fn, ...)
  return schedule(fn, seconds or 0, ...).co
end
function taskStub.wait(seconds)
  local co = coroutine.running()
  if not scheduler.managed[co] then
    return seconds or 0
  end
  return coroutine.yield(seconds or 0)
end
function taskStub.cancel(thread)
  for _, entry in ipairs(scheduler.queue) do
    if entry.co == thread then
      entry.cancelled = true
    end
  end
end
local function pump(budgetSeconds, maxSteps)
  local deadline = scheduler.now + (budgetSeconds or 5)
  local steps = 0
  while steps < (maxSteps or 100000) do
    local best, bestIndex = nil, nil
    for i, entry in ipairs(scheduler.queue) do
      if not entry.cancelled and entry.wake <= deadline then
        if not best or entry.wake < best.wake or (entry.wake == best.wake and entry.seq < best.seq) then
          best, bestIndex = entry, i
        end
      end
    end
    if not best then
      break
    end
    table.remove(scheduler.queue, bestIndex)
    scheduler.now = math.max(scheduler.now, best.wake)
    steps += 1
    local ok, yielded
    if best.started then
      ok, yielded = coroutine.resume(best.co, scheduler.now)
    else
      best.started = true
      ok, yielded = coroutine.resume(best.co, table.unpack(best.args))
    end
    if not ok then
      error(yielded, 0)
    end
    if coroutine.status(best.co) == "suspended" then
      best.wake = scheduler.now + (tonumber(yielded) or 0)
      scheduler.seq += 1
      best.seq = scheduler.seq
      scheduler.queue[#scheduler.queue + 1] = best
    end
  end
  return steps
end
pumpRef = pump
local function resetScheduler()
  scheduler = { now = 0, queue = {}, seq = 0, managed = {} }
end

local instanceDefaults = {
  Visible = true,
  Enabled = true,
  Active = false,
  Selectable = true,
  ClipsDescendants = false,
  AutoButtonColor = true,
  Modal = false,
  Text = "",
  TextSize = 14,
  TextWrapped = false,
  RichText = false,
  BackgroundTransparency = 0,
  TextTransparency = 0,
  ImageTransparency = 0,
  BorderSizePixel = 1,
  ZIndex = 1,
  LayoutOrder = 0,
  Rotation = 0,
  Transparency = 0,
  FillTransparency = 0.5,
  OutlineTransparency = 0,
  Health = 100,
  MaxHealth = 100,
  WalkSpeed = 16,
  JumpPower = 50,
  JumpHeight = 7.2,
  FieldOfView = 70,
  Brightness = 2,
  ClockTime = 12,
  Gravity = 196.2,
  DisplayOrder = 0,
  ResetOnSpawn = true,
  IgnoreGuiInset = false,
  CanvasSize = nil,
  ScrollBarThickness = 6,
  Thickness = 1,
  AnchorPoint = nil,
  Size = nil,
  Position = nil,
}
local eventNames = {}
for _, name in ipairs({
  "Changed",
  "AncestryChanged",
  "ChildAdded",
  "ChildRemoved",
  "DescendantAdded",
  "DescendantRemoving",
  "Destroying",
  "MouseEnter",
  "MouseLeave",
  "MouseMoved",
  "MouseButton1Click",
  "MouseButton1Down",
  "MouseButton1Up",
  "MouseButton2Click",
  "Activated",
  "InputBegan",
  "InputChanged",
  "InputEnded",
  "Focused",
  "FocusLost",
  "Heartbeat",
  "RenderStepped",
  "Stepped",
  "PreRender",
  "PreSimulation",
  "PostSimulation",
  "PlayerAdded",
  "PlayerRemoving",
  "CharacterAdded",
  "CharacterRemoving",
  "Died",
  "Touched",
  "TouchEnded",
  "AnimationPlayed",
  "Completed",
  "Loaded",
  "GetPropertyChangedSignal",
  "TeleportInitFailed",
  "Idled",
  "LastInputTypeChanged",
  "TouchTap",
  "TouchLongPress",
  "TouchPan",
  "TouchPinch",
  "TouchRotate",
  "TouchSwipe",
  "GamepadConnected",
  "GamepadDisconnected",
  "PromptTriggered",
  "PromptButtonHoldBegan",
  "PromptButtonHoldEnded",
  "Triggered",
  "AnimationStopped",
  "KeyframeReached",
  "MarkerReached",
  "Stopped",
  "Ended",
  "DidLoop",
  "Seeking",
  "PropertyChanged",
}) do
  eventNames[name] = true
end

local Instance
local function newInstance(className, parent)
  local props = { ClassName = className, Name = className, Parent = nil, _children = {}, _signals = {}, _attributes = {} }
  local inst = typed("Instance", props)
  local mt = getmetatable(inst)
  local function children()
    return props._children
  end
  mt.__newindex = function(self, k, v)
    if k == "Parent" then
      local old = rawget(props, "Parent")
      if old then
        local siblings = old._children
        for i, child in ipairs(siblings) do
          if child == self then
            table.remove(siblings, i)
            break
          end
        end
      end
      rawset(props, "Parent", v)
      if v then
        v._children[#v._children + 1] = self
      end
    else
      rawset(props, k, v)
    end
  end
  mt.__index = function(self, k)
    local v = rawget(props, k)
    if v ~= nil then
      return v
    end
    if k == "IsA" then
      return function(_, class)
        return class == className or class == "Instance" or class == "GuiObject" or class == "BasePart" or class == "PVInstance"
      end
    end
    if k == "GetChildren" then
      return function()
        return table.clone(children())
      end
    end
    if k == "GetDescendants" then
      return function()
        local out = {}
        local function walk(node)
          for _, child in ipairs(node._children) do
            out[#out + 1] = child
            walk(child)
          end
        end
        walk(self)
        return out
      end
    end
    if k == "FindFirstChild" then
      return function(_, name, recursive)
        for _, child in ipairs(children()) do
          if child.Name == name then
            return child
          end
        end
        if recursive then
          for _, child in ipairs(self:GetDescendants()) do
            if child.Name == name then
              return child
            end
          end
        end
        return nil
      end
    end
    if k == "FindFirstChildOfClass" or k == "FindFirstChildWhichIsA" then
      return function(_, class, recursive)
        for _, child in ipairs(children()) do
          if child.ClassName == class then
            return child
          end
        end
        if recursive then
          for _, child in ipairs(self:GetDescendants()) do
            if child.ClassName == class then
              return child
            end
          end
        end
        return nil
      end
    end
    if k == "WaitForChild" then
      return function(_, name)
        local found = self:FindFirstChild(name)
        if found then
          return found
        end
        local created = newInstance("Folder", self)
        created.Name = name
        return created
      end
    end
    if k == "IsDescendantOf" then
      return function(_, ancestor)
        local node = rawget(props, "Parent")
        while node do
          if node == ancestor then
            return true
          end
          node = node.Parent
        end
        return false
      end
    end
    if k == "Destroy" then
      return function()
        self.Parent = nil
      end
    end
    if k == "Clone" then
      return function()
        local copy = newInstance(className)
        for key, value in pairs(props) do
          if key ~= "_children" and key ~= "_signals" and key ~= "Parent" then
            copy[key] = value
          end
        end
        for _, child in ipairs(children()) do
          local childCopy = child:Clone()
          childCopy.Parent = copy
        end
        return copy
      end
    end
    if k == "GetPropertyChangedSignal" then
      return function(_, name)
        if not rawget(props, "_signals")[name] then
          rawget(props, "_signals")[name] = signal()
        end
        return rawget(props, "_signals")[name]
      end
    end
    if k == "GetAttributeChangedSignal" then
      return function(_, name)
        local signals = rawget(props, "_signals")
        local key = "attr:" .. tostring(name)
        if not signals[key] then
          signals[key] = signal()
        end
        return signals[key]
      end
    end
    if k == "FindFirstAncestor" then
      return function(_, name)
        local node = rawget(props, "Parent")
        while node do
          if node.Name == name then
            return node
          end
          node = node.Parent
        end
        return nil
      end
    end
    if k == "FindFirstAncestorOfClass" or k == "FindFirstAncestorWhichIsA" then
      return function(_, class)
        local node = rawget(props, "Parent")
        while node do
          if node.ClassName == class then
            return node
          end
          node = node.Parent
        end
        return nil
      end
    end
    if k == "IsAncestorOf" then
      return function(_, other)
        local node = other and other.Parent
        while node do
          if node == self then
            return true
          end
          node = node.Parent
        end
        return false
      end
    end
    if k == "GetFullName" then
      return function()
        return rawget(props, "Name")
      end
    end
    if k == "ClearAllChildren" then
      return function()
        for _, child in ipairs(table.clone(children())) do
          child.Parent = nil
        end
      end
    end
    if k == "GetTags" then
      return function()
        return {}
      end
    end
    if k == "SetAttribute" then
      return function(_, name, value)
        rawget(props, "_attributes")[name] = value
      end
    end
    if k == "GetAttribute" then
      return function(_, name)
        return rawget(props, "_attributes")[name]
      end
    end
    if k == "GetAttributes" then
      return function()
        return table.clone(rawget(props, "_attributes"))
      end
    end
    if k == "AddTag" or k == "RemoveTag" then
      return function() end
    end
    if k == "HasTag" then
      return function()
        return false
      end
    end
    if eventNames[k] or k:match("Changed$") or k:match("Added$") or k:match("Removed$") then
      local signals = rawget(props, "_signals")
      if not signals[k] then
        signals[k] = signal()
      end
      return signals[k]
    end
    if k == "AbsoluteSize" then
      return Vector2.new(1280, 720)
    end
    if k == "AbsolutePosition" then
      return Vector2.new(0, 0)
    end
    if k == "AbsoluteRotation" then
      return 0
    end
    if k == "TextBounds" then
      return Vector2.new(#tostring(rawget(props, "Text") or "") * 7, rawget(props, "TextSize") or 14)
    end
    if k == "Size" or k == "Position" or k == "CanvasSize" then
      return UDim2.new(0, 0, 0, 0)
    end
    if k == "AnchorPoint" then
      return Vector2.new(0, 0)
    end
    if k == "CFrame" then
      return CFrame.new()
    end
    if k == "Position3" or k == "Velocity" or k == "AssemblyLinearVelocity" then
      return Vector3.zero
    end
    if k == "Color" or k == "BackgroundColor3" or k == "TextColor3" or k == "FillColor" or k == "OutlineColor" or k == "ImageColor3" or k == "BorderColor3" then
      return Color3.new(1, 1, 1)
    end
    if instanceDefaults[k] ~= nil then
      return instanceDefaults[k]
    end
    return nil
  end
  if parent then
    inst.Parent = parent
  end
  return inst
end
Instance = {
  new = function(className, parent)
    return newInstance(className, parent)
  end,
}

-- Boot scenarios. Every boot runs the real loader.luau against the real
-- dist bundle with only the Roblox/executor environment stubbed above:
-- loader, core, UI, universal and the selected game all execute, exactly
-- as in game. Nothing from the hub is stubbed or skipped.
local INDEX_BODY = __INDEX_BODY__
local RUNTIME_BODY = __RUNTIME_BODY__
local LOADER_SOURCE = __LOADER_SOURCE__
local EXPECTED_PROFILE = __EXPECTED_PROFILE__
local BUNDLE_REVISION = __BUNDLE_REVISION__

local function fail(message)
  print("EXODUS_STARTUP_FAIL " .. tostring(message))
  error(message, 0)
end

local function boot(options)
  options = options or {}
  resetScheduler()
  local warnings = {}

  local camera = newInstance("Camera")
  camera.ViewportSize = Vector2.new(1280, 720)
  camera.CFrame = CFrame.new(Vector3.new(0, 5, 10))
  function camera:WorldToViewportPoint()
    return Vector3.new(640, 360, 10), true
  end
  function camera:ViewportPointToRay()
    return { Origin = Vector3.zero, Direction = Vector3.new(0, 0, -1) }
  end
  local workspaceStub = newInstance("Workspace")
  workspaceStub.CurrentCamera = camera
  workspaceStub.Gravity = 196.2
  function workspaceStub:Raycast()
    return nil
  end
  function workspaceStub:GetServerTimeNow()
    return os.time()
  end

  local character = newInstance("Model")
  character.Name = "validate"
  local humanoid = newInstance("Humanoid", character)
  local rootPart = newInstance("Part", character)
  rootPart.Name = "HumanoidRootPart"
  local head = newInstance("Part", character)
  head.Name = "Head"
  character.PrimaryPart = rootPart
  local playerGui = newInstance("PlayerGui")
  local localPlayer = newInstance("Player")
  localPlayer.Name = "validate"
  localPlayer.DisplayName = "validate"
  localPlayer.UserId = 1
  localPlayer.Character = character
  playerGui.Parent = localPlayer
  function localPlayer:GetMouse()
    return { X = 640, Y = 360, Move = signal(), Button1Down = signal(), Button1Up = signal() }
  end

  local httpService = newInstance("HttpService")
  function httpService:JSONDecode(body)
    local value = jsonDecode(nil, body)
    -- Scenario variants of the served bundle (broken/missing bundle
    -- loader) are applied here, at the transport boundary.
    if type(value) == "table" and type(value.modules) == "table" then
      if options.removeBundleLoader then
        value.modules.loader = nil
      elseif options.bundleLoaderSource then
        value.modules.loader = options.bundleLoaderSource
      end
    end
    return value
  end
  function httpService:GenerateGUID()
    return "validate-guid"
  end
  function httpService:JSONEncode()
    return "{}"
  end
  function httpService:GetAsync()
    error("no network in validate")
  end
  function httpService:UrlEncode(s)
    return tostring(s)
  end

  local tweenService = newInstance("TweenService")
  function tweenService:Create(inst, info, props)
    local tween = { Completed = signal(), PlaybackState = Enum.PlaybackState.Begin }
    function tween:Play()
      for k, v in pairs(props or {}) do
        inst[k] = v
      end
      self.PlaybackState = Enum.PlaybackState.Completed
      taskStub.defer(function()
        tween.Completed:Fire(Enum.PlaybackState.Completed)
      end)
    end
    function tween:Cancel() end
    function tween:Pause() end
    return tween
  end
  function tweenService:GetValue(alpha)
    return alpha
  end

  local runService = newInstance("RunService")
  runService.Heartbeat = signal()
  runService.RenderStepped = signal()
  runService.Stepped = signal()
  runService.PreRender = signal()
  runService.PreSimulation = signal()
  runService.PostSimulation = signal()
  function runService:IsStudio()
    return false
  end
  function runService:IsRunning()
    return true
  end
  function runService:BindToRenderStep() end
  function runService:UnbindFromRenderStep() end

  local userInput = newInstance("UserInputService")
  userInput.InputBegan = signal()
  userInput.InputChanged = signal()
  userInput.InputEnded = signal()
  userInput.WindowFocused = signal()
  userInput.WindowFocusReleased = signal()
  userInput.TouchEnabled = false
  userInput.KeyboardEnabled = true
  userInput.MouseEnabled = true
  userInput.GamepadEnabled = false
  function userInput:GetMouseLocation()
    return Vector2.new(640, 360)
  end
  function userInput:IsKeyDown()
    return false
  end
  function userInput:IsMouseButtonPressed()
    return false
  end
  function userInput:GetFocusedTextBox()
    return nil
  end

  local players = newInstance("Players")
  players.LocalPlayer = localPlayer
  players.PlayerAdded = signal()
  players.PlayerRemoving = signal()
  function players:GetPlayers()
    return { localPlayer }
  end
  function players:GetPlayerFromCharacter()
    return localPlayer
  end

  local textService = newInstance("TextService")
  function textService:GetTextSize(text, size)
    return Vector2.new(#tostring(text) * (size or 14) * 0.5, size or 14)
  end
  function textService:GetTextBoundsAsync()
    return Vector2.new(100, 14)
  end

  local guiService = newInstance("GuiService")
  function guiService:GetGuiInset()
    return Vector2.new(0, 36), Vector2.new(0, 0)
  end
  function guiService:IsTenFootInterface()
    return false
  end

  local collectionService = newInstance("CollectionService")
  function collectionService:GetTagged()
    return {}
  end
  collectionService.TagAdded = signal()
  collectionService.TagRemoved = signal()
  function collectionService:GetInstanceAddedSignal()
    return signal()
  end
  function collectionService:GetInstanceRemovedSignal()
    return signal()
  end

  local services = {
    HttpService = httpService,
    Players = players,
    Workspace = workspaceStub,
    RunService = runService,
    TweenService = tweenService,
    UserInputService = userInput,
    TextService = textService,
    GuiService = guiService,
    CollectionService = collectionService,
    CoreGui = newInstance("CoreGui"),
    Lighting = newInstance("Lighting"),
    ReplicatedStorage = newInstance("ReplicatedStorage"),
    ReplicatedFirst = newInstance("ReplicatedFirst"),
    StarterGui = newInstance("StarterGui"),
    StarterPlayer = newInstance("StarterPlayer"),
    SoundService = newInstance("SoundService"),
    TeleportService = newInstance("TeleportService"),
    MarketplaceService = newInstance("MarketplaceService"),
    ContextActionService = newInstance("ContextActionService"),
    ProximityPromptService = newInstance("ProximityPromptService"),
    PhysicsService = newInstance("PhysicsService"),
    Debris = newInstance("Debris"),
    Stats = newInstance("Stats"),
    LogService = newInstance("LogService"),
    ScriptContext = newInstance("ScriptContext"),
  }
  local gameStub = newInstance("DataModel")
  gameStub.PlaceId = __PLACE_ID__
  gameStub.GameId = __GAME_ID__
  gameStub.JobId = "validate"
  gameStub.Workspace = workspaceStub
  function gameStub:GetService(name)
    if not services[name] then
      services[name] = newInstance(name)
    end
    return services[name]
  end
  function gameStub:HttpGet()
    error("no network in validate")
  end
  function gameStub:IsLoaded()
    return true
  end
  function gameStub:BindToClose() end

  local globals = setmetatable({}, { __index = _G })
  if options.loaderRevision ~= nil then
    globals.ExodusLoaderRevision = options.loaderRevision
  end
  local env = setmetatable({
    _G = globals,
    game = gameStub,
    workspace = workspaceStub,
    script = newInstance("LocalScript"),
    task = taskStub,
    request = function(opts)
      local url = opts.Url or ""
      if url:find("dist/index.json", 1, true) then
        return { StatusCode = 200, Body = INDEX_BODY }
      end
      if url:find("dist/runtime.json", 1, true) then
        return { StatusCode = 200, Body = RUNTIME_BODY }
      end
      return { StatusCode = 404, Body = "not found" }
    end,
    loadstring = loadstring,
    setfenv = setfenv,
    getfenv = getfenv,
    warn = function(...)
      local parts = {}
      for i = 1, select("#", ...) do
        parts[i] = tostring(select(i, ...))
      end
      warnings[#warnings + 1] = table.concat(parts, " ")
    end,
    Instance = Instance,
    Vector2 = Vector2,
    Vector3 = Vector3,
    UDim = UDim,
    UDim2 = UDim2,
    Color3 = Color3,
    CFrame = CFrame,
    Enum = Enum,
    typeof = typeofStub,
    UserSettings = function()
      return {
        GetService = function(_, name)
          return newInstance(name)
        end,
      }
    end,
    settings = function()
      return {
        GetService = function(_, name)
          return newInstance(name)
        end,
      }
    end,
    FontFace = {
      new = function(family, weight, style)
        return typed("FontFace", { Family = family, Weight = weight, Style = style })
      end,
    },
    TweenInfo = {
      new = function(t)
        return { Time = t or 1 }
      end,
    },
    BrickColor = {
      new = function()
        return { Color = Color3.new(1, 1, 1), Name = "White" }
      end,
    },
    NumberRange = {
      new = function(a, b)
        return { Min = a or 0, Max = b or a or 0 }
      end,
    },
    NumberSequence = {
      new = function()
        return { Keypoints = {} }
      end,
    },
    NumberSequenceKeypoint = {
      new = function(t, v)
        return { Time = t, Value = v }
      end,
    },
    ColorSequence = {
      new = function()
        return { Keypoints = {} }
      end,
    },
    ColorSequenceKeypoint = {
      new = function(t, c)
        return { Time = t, Value = c }
      end,
    },
    Rect = {
      new = function(a, b)
        return { Min = a or Vector2.zero, Max = b or Vector2.zero }
      end,
    },
    Random = {
      new = function()
        return {
          NextNumber = function(_, a)
            return a or 0
          end,
          NextInteger = function(_, a)
            return a or 0
          end,
          NextUnitVector = function()
            return Vector3.new(0, 0, -1)
          end,
        }
      end,
    },
    DateTime = {
      now = function()
        return { UnixTimestamp = os.time(), UnixTimestampMillis = os.time() * 1000 }
      end,
      fromUnixTimestamp = function(t)
        return { UnixTimestamp = t }
      end,
    },
    Font = {
      new = function()
        return {}
      end,
      fromEnum = function()
        return {}
      end,
    },
    Ray = {
      new = function(o, d)
        return { Origin = o, Direction = d }
      end,
    },
    Region3 = {
      new = function()
        return {}
      end,
    },
    Faces = {
      new = function()
        return {}
      end,
    },
    Axes = {
      new = function()
        return {}
      end,
    },
    PhysicalProperties = {
      new = function()
        return {}
      end,
    },
    OverlapParams = {
      new = function()
        return {}
      end,
    },
    RaycastParams = {
      new = function()
        return {}
      end,
    },
    CatalogSearchParams = {
      new = function()
        return {}
      end,
    },
    SharedTable = {
      new = function()
        return {}
      end,
    },
    buffer = buffer,
    tick = function()
      return os.clock()
    end,
    time = function()
      return scheduler.now
    end,
    elapsedTime = function()
      return scheduler.now
    end,
    wait = function(s)
      return taskStub.wait(s)
    end,
    spawn = function(fn, ...)
      return taskStub.spawn(fn, ...)
    end,
    delay = function(s, fn, ...)
      return taskStub.delay(s, fn, ...)
    end,
  }, { __index = _G })

  local chunk, compileError = loadstring(LOADER_SOURCE, "loader")
  if not chunk then
    fail("loader.luau does not compile: " .. tostring(compileError))
  end
  setfenv(chunk, env)
  local ok, result = xpcall(chunk, function(e)
    return debug.traceback(tostring(e), 2)
  end)
  if not ok then
    fail("loader error: " .. tostring(result))
  end
  pump(5)
  local session = globals.ExodusSession
  if not session or not session.active then
    local detail = warnings[#warnings] or "no session after loader start"
    fail("hub did not start: " .. detail)
  end
  if session.phase ~= "ready" then
    fail("session phase is '" .. tostring(session.phase) .. "', expected 'ready'")
  end
  if not session.profile or session.profile.id ~= EXPECTED_PROFILE then
    fail("profile selection picked '" .. tostring(session.profile and session.profile.id) .. "', expected '" .. EXPECTED_PROFILE .. "'")
  end
  return env, globals, session, warnings
end

-- 1) Old (cached) loader + new bundle: hands off to the bundle loader
-- exactly once, marks its revision, whole hub comes up ready.
local env, globals, session = boot({ loaderRevision = "old-cached-revision" })
if globals.__exodusLoaderExecutions ~= 1 then
  fail("bundle loader executed " .. tostring(globals.__exodusLoaderExecutions) .. " time(s), expected exactly 1 (self-update handoff, no loop)")
end
if globals.ExodusLoaderRevision ~= BUNDLE_REVISION then
  fail("loader revision marker is " .. tostring(globals.ExodusLoaderRevision) .. ", expected the bundle revision")
end

-- Standardized outline: every theme surface (plus saturated extremes)
-- gets a border at or above the target contrast, on the correct side
-- (dark surface -> lighter outline, light surface -> darker outline).
do
  local theme = session.import("ui/theme")
  local samples = {}
  for name, color in pairs(theme.COLORS) do
    samples[name] = color
  end
  samples.white = Color3.new(1, 1, 1)
  samples.black = Color3.new(0, 0, 0)
  samples.pureRed = Color3.new(1, 0, 0)
  samples.pureBlue = Color3.new(0, 0, 1)
  samples.midGray = Color3.fromRGB(128, 128, 128)
  for name, background in pairs(samples) do
    for strength = 0, 2 do
      local border = theme.borderColor(background, strength)
      local ratio = theme.contrastRatio(background, border)
      if ratio < theme.STROKE.contrast[strength] - 0.01 then
        fail(
          "outline contrast for "
            .. name
            .. " strength "
            .. strength
            .. " is "
            .. string.format("%.2f", ratio)
            .. ", target "
            .. theme.STROKE.contrast[strength]
        )
      end
      local surfaceLum, borderLum = theme.luminance(background), theme.luminance(border)
      if (surfaceLum <= 0.1833) ~= (borderLum > surfaceLum) then
        fail("outline for " .. name .. " is on the wrong side of its surface")
      end
    end
  end
end

-- Top-level import of every module in the bundle through the session's
-- own import, loader included (importing it boots the hub again, closing
-- the previous session, as an update would).
local bundle = jsonDecode(nil, RUNTIME_BODY)
local ids = {}
for id in pairs(bundle.modules) do
  ids[#ids + 1] = id
end
table.sort(ids)
local failures = {}
for _, id in ipairs(ids) do
  local imported, moduleOrError = pcall(session.import, id)
  if not imported then
    failures[#failures + 1] = id .. ": " .. tostring(moduleOrError):match("[^\n]+")
  elseif type(moduleOrError) ~= "table" then
    failures[#failures + 1] = id .. ": did not return a table"
  end
end
if #failures > 0 then
  for i = 1, math.min(#failures, 20) do
    print("EXODUS_STARTUP_FAIL import " .. failures[i])
  end
  fail(#failures .. " module(s) failed top-level import")
end
pump(5)
local rebooted = globals.ExodusSession
if not rebooted or not rebooted.active or rebooted.phase ~= "ready" then
  fail("hub did not come back ready after importing the loader module")
end

-- 2) Bundle loader does not compile: current loader keeps running, warns.
local _, brokenGlobals, _, brokenWarnings = boot({
  loaderRevision = "old-cached-revision",
  bundleLoaderSource = "this is not luau (((((",
})
local warned = false
for _, line in ipairs(brokenWarnings) do
  if line:find("não compilou", 1, true) then
    warned = true
  end
end
if not warned then
  fail("uncompilable bundle loader did not warn before falling back")
end
if brokenGlobals.ExodusLoaderRevision ~= BUNDLE_REVISION then
  fail("fallback did not mark the bundle revision (would warn every poll)")
end

-- 3) Bundle without a loader module: same fallback.
local _, missingGlobals, _, missingWarnings = boot({
  loaderRevision = "old-cached-revision",
  removeBundleLoader = true,
})
warned = false
for _, line in ipairs(missingWarnings) do
  if line:find("sem loader executável", 1, true) then
    warned = true
  end
end
if not warned then
  fail("missing bundle loader did not warn before falling back")
end
if missingGlobals.ExodusLoaderRevision ~= BUNDLE_REVISION then
  fail("missing-loader fallback did not mark the bundle revision")
end

print("EXODUS_STARTUP_OK profile=" .. EXPECTED_PROFILE .. " modules=" .. #ids)
