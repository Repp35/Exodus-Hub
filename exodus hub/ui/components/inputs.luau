-- [[ inputs ]]
--!optimize 2
-- @modules uiinputs

-- module
local Components = {}

-- configuration
local CONFIG = { INPUT_WIDTH = 62 }

-- setup
function Components.setup() return true end

-- components
function Components.install(context)
  local drags = context.drags
  local kit = context.kit
  local Theme = context.Theme
  local Runtime = context.Runtime
  local UIS = context.UIS
  local components = context.components
  local options = context.options
  local C = context.C
  local FONT = context.FONT
  local TEXT = context.TEXT
  local inst = context.inst
  local text = context.text
  local control = context.control
  local title = context.title
  local button = context.button
  local commit = context.commit
  local bind = context.bind
  local read = context.read
  local finite = context.finite
  function components.textInput(parent, definition)
    definition = definition or {}
    local height = definition.description and Theme.CARD_H + 22 or Theme.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 76, height)
    local input = inst("TextBox", {
      Name = "Input",
      Size = UDim2.fromOffset(CONFIG.INPUT_WIDTH, 30),
      Position = UDim2.new(1, -76, 0.5, -15),
      BackgroundColor3 = C.inputBg,
      TextColor3 = C.text,
      TextSize = TEXT.control,
      Font = FONT.strong,
      ClearTextOnFocus = false,
      PlaceholderText = definition.placeholder or "",
      ZIndex = 11,
    }, handle.Root)
    kit.corner(input)
    local border = kit.stroke(input)
    local value
    function handle.setValue(nextValue)
      value = nextValue
      if UIS:GetFocusedTextBox() == input then
        return
      end
      input.Text = tostring(definition.format and definition.format(value) or value or "")
    end
    function handle.getValue() return value end
    function handle.setText(nextText) input.Text = tostring(nextText) end
    function handle.getText() return input.Text end
    handle.scope.connect(input.Focused, function() input:SetAttribute("ExodusBorderHover", 2) end)
    handle.scope.connect(input.FocusLost, function(enterPressed)
      input:SetAttribute("ExodusBorderHover", 0)
      local nextValue = input.Text
      if definition.parse then
        nextValue = definition.parse(input.Text)
      end
      if definition.numeric then
        nextValue = finite(input.Text)
        if nextValue then
          nextValue = math.clamp(nextValue, definition.min or 0, definition.max or math.huge)
          nextValue = nextValue / (definition.displayScale or 1)
        end
      end
      if nextValue ~= nil and commit(handle, definition, nextValue) then
        value = nextValue
      end
      handle.setValue(read(definition.key, value))
      if definition.onSubmit then
        definition.onSubmit(input.Text, enterPressed)
      end
    end)
    handle.setValue(read(definition.key, definition.value))
    bind(handle, definition.key, handle.setValue)
    return handle
  end
  components.number = function(parent, definition)
    local copy = table.clone(definition)
    copy.numeric = true
    copy.format = function(value) return tostring((finite(value) or 0) * (definition.displayScale or 1)) end
    return components.textInput(parent, copy)
  end
  function components.tagList(parent, definition)
    definition = definition or {}
    local handle = control(parent, definition, 118)
    title(handle, definition, 0, 24)
    local tagKinds = {
      { value = "any", label = "Qualquer" },
      { value = "player", label = "Player" },
      { value = "npc", label = "NPC" },
      { value = "item", label = "Item" },
      { value = "part", label = "Part" },
    }
    local selectedKind = definition.tagKind or "any"
    local input = inst("TextBox", {
      Name = "TagInput",
      Size = UDim2.new(1, -190, 0, 30),
      Position = UDim2.fromOffset(10, 30),
      BackgroundColor3 = C.inputBg,
      TextColor3 = C.text,
      TextSize = TEXT.control,
      Font = FONT.body,
      ClearTextOnFocus = false,
      PlaceholderText = definition.placeholder or "Nome exato, por exemplo: ball",
      ZIndex = 11,
    }, handle.Root)
    kit.corner(input)
    kit.stroke(input)
    local kindButton = button(handle.Root, "Qualquer", {
      Name = "TagKind",
      Size = UDim2.fromOffset(72, 30),
      Position = UDim2.new(1, -174, 0, 30),
      TextSize = 10,
      ZIndex = 12,
    })
    local add = button(
      handle.Root,
      "Salvar",
      { Name = "Add", Size = UDim2.fromOffset(82, 30), Position = UDim2.new(1, -92, 0, 30), TextSize = 11, ZIndex = 12, BackgroundColor3 = C.accent }
    )
    local function refreshKind()
      for _, kind in ipairs(tagKinds) do
        if kind.value == selectedKind then
          kindButton.Text = kind.label
          return
        end
      end
      selectedKind = "any"
      kindButton.Text = "Qualquer"
    end
    handle.scope.connect(kindButton.Activated, function()
      local index = 1
      for position, kind in ipairs(tagKinds) do
        if kind.value == selectedKind then
          index = position
          break
        end
      end
      selectedKind = tagKinds[index % #tagKinds + 1].value
      refreshKind()
    end)
    local list = inst("ScrollingFrame", {
      Name = "Tags",
      Size = UDim2.new(1, -20, 0, 48),
      Position = UDim2.fromOffset(10, 66),
      BackgroundTransparency = 1,
      CanvasSize = UDim2.new(),
      AutomaticCanvasSize = Enum.AutomaticSize.X,
      ScrollingDirection = Enum.ScrollingDirection.X,
      ScrollBarThickness = 2,
      ScrollBarImageColor3 = C.accent,
      ClipsDescendants = true,
      Active = true,
      ZIndex = 10,
    }, handle.Root)
    inst("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, list)
    local buttons = {}
    local function snapshot()
      local value = read(definition.key, {})
      return type(value) == "table" and value or {}
    end
    local function rebuild()
      for _, item in ipairs(buttons) do
        item:Destroy()
      end
      table.clear(buttons)
      for index, tag in ipairs(snapshot()) do
        local label = tostring(tag.name or "")
        if label ~= "" then
          local tagIndex = index
          local item = button(
            list,
            "× " .. label,
            { Name = "Tag" .. tagIndex, Size = UDim2.fromOffset(math.clamp(#label * 7 + 28, 64, 150), 28), TextSize = 10, ZIndex = 12 }
          )
          buttons[#buttons + 1] = item
          handle.scope.connect(item.Activated, function()
            local nextValue = {}
            for valueIndex, value in ipairs(snapshot()) do
              if valueIndex ~= tagIndex then
                nextValue[#nextValue + 1] = value
              end
            end
            if commit(handle, definition, nextValue) then
              rebuild()
            end
          end)
        end
      end
    end
    local function addTag()
      local name = input.Text:gsub("^%s+", ""):gsub("%s+$", "")
      if name == "" then
        return
      end
      local nextValue = snapshot()
      for _, tag in ipairs(nextValue) do
        if string.lower(tostring(tag.name or "")) == string.lower(name) then
          input.Text = ""
          return
        end
      end
      nextValue[#nextValue + 1] = { name = name, kind = selectedKind, enabled = true }
      if commit(handle, definition, nextValue) then
        input.Text = ""
        rebuild()
      end
    end
    handle.scope.connect(add.Activated, addTag)
    handle.scope.connect(input.FocusLost, function(enterPressed)
      if enterPressed then
        addTag()
      end
    end)
    handle.setValue = rebuild
    handle.getValue = snapshot
    bind(handle, definition.key, rebuild)
    refreshKind()
    rebuild()
    return handle
  end
  function components.color(parent, definition)
    definition = definition or {}
    local height = definition.description and Theme.CARD_H + 22 or Theme.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 64, height)
    local swatch = inst("TextButton", {
      Name = "ColorSwatch",
      Size = UDim2.fromOffset(34, 30),
      Position = UDim2.new(1, -52, 0.5, -15),
      BackgroundColor3 = C.accent,
      Text = "",
      AutoButtonColor = false,
      ZIndex = 12,
    }, handle.Root)
    kit.corner(swatch, 8)
    kit.stroke(swatch, C.text, 1)
    local value
    local function colorFromValue(nextValue)
      if typeof(nextValue) == "Color3" then
        return nextValue
      end
      if type(nextValue) == "table" then
        return Color3.new(
          math.clamp(tonumber(nextValue.r) or 1, 0, 1),
          math.clamp(tonumber(nextValue.g) or 1, 0, 1),
          math.clamp(tonumber(nextValue.b) or 1, 0, 1)
        )
      end
      return C.accent
    end
    function handle.setValue(nextValue)
      value = nextValue
      swatch.BackgroundColor3 = colorFromValue(nextValue)
    end
    function handle.getValue() return value end
    handle.scope.connect(swatch.Activated, function()
      if not handle.enabled or kit.suspended or not kit.openColorModal then
        return
      end
      kit.openColorModal(value or read(definition.key), function(nextValue)
        if options.write and options.write(definition.key, nextValue) ~= false then
          handle.setValue(read(definition.key, nextValue))
        end
      end)
    end)
    handle.setValue(read(definition.key, definition.value))
    bind(handle, definition.key, handle.setValue)
    return handle
  end
  function components.slider(parent, definition)
    definition = definition or {}
    local minimum, maximum = finite(definition.min) or 0, finite(definition.max) or 100
    local step = finite(definition.increment or definition.step) or 1
    assert(maximum > minimum and step > 0, "slider requires max > min and increment > 0")
    local height = definition.compact and Theme.CARD_H or (definition.description and 88 or 68)
    local handle = control(parent, definition, height)
    title(handle, definition, 72, math.min(height - 24, 70))
    local label = text(handle.Root, "", {
      Name = "Value",
      Size = UDim2.fromOffset(68, 20),
      Position = UDim2.new(1, -82, 0, 5),
      TextSize = TEXT.caption,
      TextXAlignment = Enum.TextXAlignment.Right,
    })
    local track = inst(
      "Frame",
      { Name = "Track", Size = UDim2.new(1, -28, 0, 6), Position = UDim2.new(0, 14, 1, -17), BackgroundColor3 = C.inputBg, ZIndex = 8 },
      handle.Root
    )
    kit.corner(track, Theme.RADIUS.pill)
    local fill = inst("Frame", { Name = "Fill", BackgroundColor3 = C.accent, Size = UDim2.new(), ZIndex = 9 }, track)
    kit.corner(fill, Theme.RADIUS.pill)
    local knob =
      inst("Frame", { Name = "Thumb", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(14, 14), BackgroundColor3 = C.text, ZIndex = 10 }, track)
    kit.corner(knob, Theme.RADIUS.pill)
    local hit = button(
      handle.Root,
      "",
      { Name = "SliderHitbox", Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 1, -28), BackgroundTransparency = 1, ZIndex = 11 }
    )
    hit.NextSelectionLeft, hit.NextSelectionRight = hit, hit
    local value
    local function normalize(nextValue)
      return math.clamp(minimum + math.floor(((finite(nextValue) or minimum) - minimum) / step + 0.5) * step, minimum, maximum)
    end
    function handle.setValue(nextValue)
      value = normalize(nextValue)
      local alpha = (value - minimum) / (maximum - minimum)
      fill.Size = UDim2.fromScale(alpha, 1)
      knob.Position = UDim2.new(alpha, 0, 0.5, 0)
      label.Text = tostring(math.floor(value * 1000 + 0.5) / 1000) .. (definition.valueName and " " .. definition.valueName or "")
    end
    function handle.getValue() return value end
    local function change(nextValue)
      local normalized = normalize(nextValue)
      if normalized ~= value and commit(handle, definition, normalized) then
        handle.setValue(normalized)
      end
    end
    local cancelDrag = Runtime.bindDrag(handle.scope, hit, function(input)
      if handle.enabled and track.AbsoluteSize.X > 0 then
        change(minimum + math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1) * (maximum - minimum))
      end
    end, function() return handle.enabled and not kit.suspended end)
    drags[cancelDrag] = true
    handle.scope.add(function() drags[cancelDrag] = nil end)
    handle.scope.connect(hit.InputBegan, function(input)
      if input.KeyCode == Enum.KeyCode.Left or input.KeyCode == Enum.KeyCode.DPadLeft then
        change(value - step)
      end
      if input.KeyCode == Enum.KeyCode.Right or input.KeyCode == Enum.KeyCode.DPadRight then
        change(value + step)
      end
    end)
    handle.setValue(read(definition.key, definition.value))
    bind(handle, definition.key, handle.setValue)
    return handle
  end
end

-- contract
Components.__contract = { component = true, provides = { "setup", "install" }, requires = {} }

return Components
