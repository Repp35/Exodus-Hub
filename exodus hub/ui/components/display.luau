-- [[ ui/components/display: display, label, readout, paragraph, alert,
-- divider, progressBar ]]
--!optimize 2
-- display fields: title?, text (string | function(api) -> string, polled),
-- info (readout key fed by pages.setReadout), description.
-- readout: rich-text value card (info). paragraph/alert: title + wrapped
-- body, alert severity = info|success|warning|error. progressBar: key,
-- value 0..1, color.

local Display = {}
local TextService = game:GetService("TextService")

function Display.install(context)
  local kit, components, Theme, C, TEXT, inst, text = context.kit, context.components, context.Theme, context.C, context.TEXT, context.inst, context.text
  local control, bind, read, finite = context.control, context.bind, context.read, context.finite
  local Locale = import("ui/localization")

  local function scaleOf(root)
    local scale, ancestor = 1, root
    while ancestor do
      local transform = ancestor:FindFirstChildOfClass("UIScale")
      if transform then
        scale *= transform.Scale
      end
      ancestor = ancestor.Parent
    end
    return math.max(0.01, scale)
  end

  function components.label(parent, definition)
    definition = table.clone(definition or {})
    definition.kind = "label"
    local joined = type(definition.with) == "table" and #definition.with > 0
    local handle = control(parent, definition, joined and 44 or 24)
    handle.Root.BackgroundTransparency = 1
    local outline = handle.Root:FindFirstChildOfClass("UIStroke")
    if outline then
      outline:Destroy()
    end
    local label = kit.typography(handle.Root, Locale.translate(definition.title or definition.text), "body", {
      Size = UDim2.new(1, joined and -(kit.withWidth(definition) + 8) or 0, 1, 0),
    })
    function handle.setText(value)
      label.Text = tostring(value)
    end
    return handle
  end

  function components.readout(parent, definition)
    definition = definition or {}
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
    local lastWidth, lastText, laidOut = nil, nil, false
    local function resize()
      local width = math.max(40, handle.Root.AbsoluteSize.X / scaleOf(handle.Root) - 24)
      if width == lastWidth and value.Text == lastText then
        return
      end
      lastWidth, lastText = width, value.Text
      local bounds = TextService:GetTextSize(value.Text:gsub("<[^>]->", ""), value.TextSize, value.Font, Vector2.new(width, 100000))
      local height = math.max(20, math.ceil(bounds.Y))
      value.Size = UDim2.new(1, -24, 0, height)
      if laidOut then
        handle.motion.play(handle.Root, "feedback", { Size = UDim2.new(1, -8, 0, height + 20) })
      else
        laidOut = true
        handle.Root.Size = UDim2.new(1, -8, 0, height + 20)
      end
    end
    function handle.setValue(nextValue)
      local content = tostring(nextValue or "")
      if value.Text ~= content then
        value.Text = content
        resize()
      end
    end
    function handle.getValue()
      return value.Text
    end
    handle.scope.connect(handle.Root:GetPropertyChangedSignal("AbsoluteSize"), resize)
    if type(definition.text) == "string" then
      handle.setValue(Locale.translate(definition.text))
    end
    return handle
  end

  -- SPEC display: title + live text. A function text is polled twice a
  -- second; a string is static. With info, pages.setReadout feeds it.
  function components.display(parent, definition)
    definition = definition or {}
    if definition.title == nil and type(definition.text) ~= "function" then
      return components.readout(parent, definition)
    end
    local handle = control(parent, definition, 56)
    local caption = kit.typography(handle.Root, Locale.translate(definition.title or ""), "control", {
      Name = "Title",
      Position = UDim2.fromOffset(14, 8),
      Size = UDim2.new(1, -28, 0, 18),
    })
    caption.Visible = definition.title ~= nil
    local body = kit.typography(handle.Root, "", "description", {
      Name = "Value",
      Position = UDim2.fromOffset(14, definition.title and 28 or 10),
      Size = UDim2.new(1, -28, 0, 20),
      TextWrapped = true,
      TextTruncate = Enum.TextTruncate.None,
      TextYAlignment = Enum.TextYAlignment.Top,
      TextColor3 = C.text,
      TextTransparency = Theme.SUBTEXT_TRANSPARENCY,
    })
    local laidOut = false
    local function resize()
      local width = math.max(40, handle.Root.AbsoluteSize.X / scaleOf(handle.Root) - 28)
      local bounds = TextService:GetTextSize(body.Text, body.TextSize, body.Font, Vector2.new(width, 100000))
      local height = math.max(16, math.ceil(bounds.Y))
      body.Size = UDim2.new(1, -28, 0, height)
      local target = UDim2.new(1, -8, 0, (definition.title and 28 or 10) + height + 10)
      if laidOut then
        handle.motion.play(handle.Root, "feedback", { Size = target })
      else
        laidOut = true
        handle.Root.Size = target
      end
    end
    function handle.setValue(nextValue)
      local content = tostring(nextValue or "")
      if body.Text ~= content then
        body.Text = content
        resize()
      end
    end
    function handle.setText(nextValue)
      handle.setValue(nextValue)
    end
    function handle.getValue()
      return body.Text
    end
    handle.scope.connect(handle.Root:GetPropertyChangedSignal("AbsoluteSize"), resize)
    if type(definition.text) == "function" then
      local function poll()
        local ok, result = pcall(definition.text, context.api)
        if ok then
          handle.setValue(result)
        end
      end
      poll()
      context.every(handle.scope, 0.5, poll)
    elseif type(definition.text) == "string" then
      handle.setValue(Locale.translate(definition.text))
    end
    resize()
    return handle
  end

  function components.progressBar(parent, definition)
    definition = definition or {}
    local handle = control(parent, definition, 8)
    handle.Root.ClipsDescendants = true
    local fill = inst("Frame", {
      Name = "Fill",
      BackgroundColor3 = definition.color or C.toggleOn,
      BackgroundTransparency = definition.color and 0 or Theme.GLASS.on,
      Size = UDim2.fromScale(0, 1),
      ZIndex = 8,
    }, handle.Root)
    kit.corner(fill)
    kit.stroke(fill)
    local value
    function handle.setValue(nextValue)
      nextValue = math.clamp(finite(nextValue) or 0, 0, 1)
      if nextValue == value then
        return
      end
      value = nextValue
      handle.motion.play(fill, "control", { Size = UDim2.fromScale(value, 1) })
    end
    function handle.getValue()
      return value
    end
    handle.setValue(read(definition.key, definition.value ~= nil and definition.value or definition.default))
    bind(handle, definition.key, handle.setValue)
    return handle
  end

  function components.paragraph(parent, definition)
    definition = definition or {}
    local handle = control(parent, definition, 70)
    local heading = kit.typography(handle.Root, Locale.translate(definition.title or ""), "control", {
      Name = "Title",
      Position = UDim2.fromOffset(14, 10),
      Size = UDim2.new(1, -28, 0, 20),
    })
    local body = kit.typography(handle.Root, Locale.translate(definition.text or definition.description or "", true), "description", {
      Name = "Body",
      Position = UDim2.fromOffset(14, 34),
      Size = UDim2.new(1, -28, 0, 30),
      TextWrapped = true,
      TextTruncate = Enum.TextTruncate.None,
      TextYAlignment = Enum.TextYAlignment.Top,
      TextColor3 = C.text,
      TextTransparency = Theme.SUBTEXT_TRANSPARENCY,
    })
    local laidOut = false
    local function resize()
      local width = math.max(40, handle.Root.AbsoluteSize.X / scaleOf(handle.Root) - 28)
      local top = heading.Text ~= "" and 34 or 12
      heading.Visible = heading.Text ~= ""
      local bounds = TextService:GetTextSize(body.Text, body.TextSize, body.Font, Vector2.new(width, 100000))
      local height = math.max(18, math.ceil(bounds.Y))
      body.Size = UDim2.new(1, -28, 0, height)
      if laidOut then
        handle.motion.play(body, "feedback", { Position = UDim2.fromOffset(14, top) })
        handle.motion.play(handle.Root, "feedback", { Size = UDim2.new(1, -8, 0, top + height + 12) })
      else
        laidOut = true
        body.Position = UDim2.fromOffset(14, top)
        handle.Root.Size = UDim2.new(1, -8, 0, top + height + 12)
      end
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
    definition = definition or {}
    local handle = components.paragraph(parent, definition)
    local tone = ({ info = C.border, success = C.green, warning = C.warning, error = C.red })[definition.severity or "info"] or C.border
    local stripe = inst("Frame", { Size = UDim2.new(0, 3, 1, -20), Position = UDim2.fromOffset(4, 10), BackgroundColor3 = tone, ZIndex = 8 }, handle.Root)
    kit.corner(stripe, 2)
    handle.Root:FindFirstChild("Title").TextColor3 = tone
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

return Display
