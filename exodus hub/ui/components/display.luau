--!optimize 2
-- @modules uidisplay

local Components = {}

function Components.setup() return true end
function Components.install(context)
  local kit = context.kit
  local components = context.components
  local C = context.C
  local TEXT = context.TEXT
  local inst = context.inst
  local text = context.text
  local control = context.control

  local bind = context.bind
  local read = context.read
  local finite = context.finite
  function components.label(parent, definition)
    definition = definition or {}
    definition = table.clone(definition)
    definition.kind = "label"
    local handle = control(parent, definition, 24)
    handle.Root.BackgroundTransparency = 1
    local outline = handle.Root:FindFirstChildOfClass("UIStroke")
    if outline then
      outline:Destroy()
    end
    local label = kit.typography(handle.Root, definition.title or definition.text, "body", { Size = UDim2.fromScale(1, 1) })
    function handle.setText(value) label.Text = tostring(value) end
    return handle
  end
  function components.readout(parent, definition)
    local handle = control(parent, definition, 40)
    local value = text(handle.Root, "", {
      Name = "Value",
      RichText = true,
      Position = UDim2.fromOffset(12, 10),
      Size = UDim2.new(1, -24, 0, 20),
      TextSize = TEXT.body,
      TextWrapped = true,
      TextTruncate = Enum.TextTruncate.None,
      TextYAlignment = Enum.TextYAlignment.Top,
    })
    local lastWidth, lastText, lastFont, lastTextSize
    local function resize()
      local scale, ancestor = 1, handle.Root
      while ancestor do
        local transform = ancestor:FindFirstChildOfClass("UIScale")
        if transform then
          scale *= transform.Scale
        end
        ancestor = ancestor.Parent
      end
      local width = math.max(40, handle.Root.AbsoluteSize.X / math.max(0.01, scale) - 24)
      if width == lastWidth and value.Text == lastText and value.Font == lastFont and value.TextSize == lastTextSize then
        return
      end
      lastWidth, lastText, lastFont, lastTextSize = width, value.Text, value.Font, value.TextSize
      local bounds = game:GetService("TextService"):GetTextSize(value.Text:gsub("<[^>]->", ""), value.TextSize, value.Font, Vector2.new(width, 100000))
      local height = math.max(20, math.ceil(bounds.Y))
      value.Size = UDim2.new(1, -24, 0, height)
      handle.Root.Size = UDim2.new(1, -8, 0, height + 20)
    end
    function handle.setValue(nextValue)
      local content = tostring(nextValue or "")
      if value.Text ~= content then
        value.Text = content
        resize()
      end
    end
    handle.scope.connect(handle.Root:GetPropertyChangedSignal("AbsoluteSize"), resize)
    return handle
  end
  function components.progressBar(parent, definition)
    definition = definition or {}
    local handle = control(parent, definition, 8)
    handle.Root.ClipsDescendants = true
    local fill = inst("Frame", { Name = "Fill", BackgroundColor3 = definition.color or C.accent, Size = UDim2.fromScale(0, 1), ZIndex = 8 }, handle.Root)
    kit.corner(fill)
    local value
    function handle.setValue(nextValue)
      nextValue = math.clamp(finite(nextValue) or 0, 0, 1)
      if nextValue == value then
        return
      end
      value = nextValue
      handle.motion.play(fill, "control", { Size = UDim2.fromScale(value, 1) })
    end
    function handle.getValue() return value end
    handle.setValue(read(definition.key, definition.value))
    bind(handle, definition.key, handle.setValue)
    return handle
  end
  function components.paragraph(parent, definition)
    definition = definition or {}
    local handle = control(parent, definition, 70)
    local heading =
      kit.typography(handle.Root, definition.title or "", "control", { Name = "Title", Position = UDim2.fromOffset(14, 10), Size = UDim2.new(1, -28, 0, 20) })
    local body = kit.typography(handle.Root, definition.text or definition.description or "", "description", {
      Position = UDim2.fromOffset(14, 34),
      Size = UDim2.new(1, -28, 0, 30),
      TextWrapped = true,
      TextTruncate = Enum.TextTruncate.None,
      TextYAlignment = Enum.TextYAlignment.Top,
      TextColor3 = C.subtext,
    })
    local function resize()
      local width = math.max(40, handle.Root.AbsoluteSize.X)
      local scale = 1
      local ancestor = handle.Root
      while ancestor do
        local transform = ancestor:FindFirstChildOfClass("UIScale")
        if transform then
          scale *= transform.Scale
        end
        ancestor = ancestor.Parent
      end
      width = math.max(40, width / math.max(0.01, scale) - 28)
      local top = heading.Text ~= "" and 34 or 12
      heading.Visible = heading.Text ~= ""
      local bounds = game:GetService("TextService"):GetTextSize(body.Text, body.TextSize, body.Font, Vector2.new(width, 100000))
      local height = math.max(18, math.ceil(bounds.Y))
      body.Position, body.Size = UDim2.fromOffset(14, top), UDim2.new(1, -28, 0, height)
      handle.Root.Size = UDim2.new(1, -8, 0, top + height + 12)
    end
    function handle.setText(value)
      body.Text = tostring(value)
      resize()
    end
    function handle.setTitle(value)
      heading.Text = tostring(value)
      resize()
    end
    handle.scope.connect(handle.Root:GetPropertyChangedSignal("AbsoluteSize"), resize)
    resize()
    return handle
  end
  function components.alert(parent, definition)
    local handle = components.paragraph(parent, definition)
    local tone = ({ info = C.accent, success = C.green, warning = Color3.fromRGB(234, 179, 8), error = C.red })[definition.severity or "info"] or C.accent
    local stripe = inst("Frame", { Size = UDim2.new(0, 3, 1, -20), Position = UDim2.fromOffset(4, 10), BackgroundColor3 = tone, ZIndex = 8 }, handle.Root)
    kit.corner(stripe, 2)
    handle.Root.Title.TextColor3 = tone
    return handle
  end
  function components.divider(parent, definition)
    local handle = components.label(parent, definition or {})
    handle.Root.Size = UDim2.new(1, -8, 0, 1)
    handle.Root.BackgroundTransparency = 0
    handle.Root.BackgroundColor3 = C.border
    return handle
  end
end
Components.__contract = { component = true, provides = { "setup", "install" }, requires = {} }
return Components
