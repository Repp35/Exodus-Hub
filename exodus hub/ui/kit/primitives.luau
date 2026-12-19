-- [[ primitives ]]
--!optimize 2

-- state
local Theme = import("ui/theme/theme")
local Spec = import("ui/foundation/spec")
local Locale = import("ui/foundation/localization")
local UIS = game:GetService("UserInputService")
local Primitives = {}
local T, FONT, TEXT = Theme.current, Spec.FONT, Spec.TEXT

-- install
function Primitives.install(context)
  local kit, scope = context.kit, context.kitScope
  local controlOwners, feedback = context.controlOwners, context.feedback

  -- instance
  function kit.instance(class, properties, parent)
    local object = Instance.new(class)
    local ok, reason = pcall(function()
      if object:IsA("GuiObject") then
        object.BorderSizePixel = 0
        object.AutoLocalize = false
      end
      if object:IsA("GuiButton") then
        object.AutoButtonColor = false
      end
      if (class == "Frame" or class == "CanvasGroup" or class == "ImageLabel" or class == "TextLabel") and not (properties and properties.Active ~= nil) then
        object.Active = false
      end
      for key, value in pairs(properties or {}) do
        if key == "Font" and (typeof(value) == "FontFace" or typeof(value) == "Font") then
          object.FontFace = value
        elseif key ~= "Parent" then
          object[key] = value
        end
      end
      object.Parent = parent or properties and properties.Parent
    end)
    if not ok then
      object:Destroy()
      error(reason, 0)
    end
    if object:IsA("GuiButton") or object:IsA("TextBox") then
      local ancestor = parent
      while ancestor do
        local owner = controlOwners[ancestor]
        if owner then
          owner.attachFeedback(object)
          break
        end
        ancestor = ancestor.Parent
      end
    end
    if class == "TextButton" and object.SelectionGained then
      scope.connect(object.SelectionGained, function()
        object:SetAttribute("ExodusBorderHover", 2)
      end)
      scope.connect(object.SelectionLost, function()
        if object:GetAttribute("ExodusBorderHover") == 2 then
          object:SetAttribute("ExodusBorderHover", 0)
        end
      end)
    end
    return object
  end
  local inst = kit.instance
  kit.inst, context.inst = inst, inst

  -- surface
  function kit.borderColor(background)
    return Theme.borderColor(background)
  end
  function kit.interactionColor(background, pressed)
    return Theme.interactionColor(background, pressed)
  end
  function kit.corner(root, radius)
    return inst("UICorner", { CornerRadius = UDim.new(0, radius or Theme.RADIUS.Control) }, root)
  end
  function kit.stroke(root, color, thickness, light, kind)
    local outer = kind == "edge" or (kind == nil and root:IsA("CanvasGroup"))
    local width = thickness or Theme.OUTLINE.Thickness
    local surface = root
    if root:IsA("CanvasGroup") then
      local inset = width
      surface = inst("Frame", {
        Name = "Outline",
        BackgroundTransparency = 1,
        Active = false,
        Position = UDim2.fromOffset(inset, inset),
        Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
        ZIndex = Spec.LAYERS.outline,
      }, root)
      local radius = root:FindFirstChildOfClass("UICorner")
      kit.corner(surface, radius and math.max(0, radius.CornerRadius.Offset - inset) or Theme.RADIUS.Control)
    end
    local automatic = true
    local line = inst("UIStroke", {
      Color = automatic and Theme.borderColor(root.BackgroundColor3, outer) or color,
      Thickness = width,
      ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, surface)
    if root:IsA("CanvasGroup") then
      line.Transparency = 0
    else
      line.Transparency = 0
    end
    if automatic then
      line.Color = Color3.new(1, 1, 1)
      local gradient = inst("UIGradient", { Rotation = Theme.OUTLINE.GradientRotation }, line)
      local lifetime = scope.child()
      local function updateOutline()
        gradient.Color = Theme.borderGradient(root.BackgroundColor3, root:GetAttribute("ExodusBorderHover") or 0, outer)
      end
      updateOutline()
      lifetime.connect(root:GetPropertyChangedSignal("BackgroundColor3"), updateOutline)
      lifetime.connect(root:GetAttributeChangedSignal("ExodusBorderHover"), updateOutline)
      lifetime.connect(line.Destroying, lifetime.destroy)
      lifetime.connect(root.Destroying, lifetime.destroy)
    end
    return line
  end
  function kit.blur(surface)
    return Theme.blur(surface, scope)
  end

  -- text
  local function text(parent, value, properties)
    local props = {
      BackgroundTransparency = 1,
      Text = tostring(value or ""),
      TextColor3 = T.Text,
      TextSize = TEXT.body,
      Font = FONT.label,
      TextXAlignment = Enum.TextXAlignment.Left,
      TextTruncate = Enum.TextTruncate.AtEnd,
      ZIndex = 8,
    }
    for key, property in pairs(properties or {}) do
      props[key] = property
    end
    return inst("TextLabel", props, parent)
  end
  kit.text = text
  function kit.typography(parent, value, role, properties)
    local style = assert(Spec.TYPOGRAPHY[role], "Unknown text role: " .. tostring(role))
    local transparency = Theme.TRANSPARENCY[role:sub(1, 1):upper() .. role:sub(2) .. "Text"]
    local props = { TextColor3 = T.Text, TextTransparency = transparency, TextSize = style.size, Font = style.font }
    for key, property in pairs(properties or {}) do
      props[key] = property
    end
    return text(parent, value, props)
  end
  function kit.heading(parent, definition, role, alignment)
    local root = inst("Frame", {
      Name = "Heading",
      Size = UDim2.new(1, -8, 0, 0),
      AutomaticSize = Enum.AutomaticSize.Y,
      BackgroundTransparency = 1,
      ZIndex = 7,
    }, parent)
    inst("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, Spec.HEADING_GAP) }, root)
    inst("UIPadding", { PaddingTop = UDim.new(0, Spec.HEADING_TOP), PaddingBottom = UDim.new(0, Spec.HEADING_BOTTOM) }, root)
    for index, field in ipairs({ "title", "description" }) do
      local value = definition[field]
      if type(value) == "string" and value:match("%S") then
        local text = Locale.translate(value, field == "description")
        if field == "title" and role == "section" then
          text = text:upper()
        end
        local label = kit.typography(root, text, field == "title" and role or "description", {
          Name = field == "title" and "Title" or "Description",
          LayoutOrder = index,
          TextXAlignment = alignment or Enum.TextXAlignment.Left,
          Size = UDim2.new(1, 0, 0, 0),
          AutomaticSize = Enum.AutomaticSize.Y,
          TextWrapped = true,
          TextTruncate = Enum.TextTruncate.None,
          TextYAlignment = Enum.TextYAlignment.Top,
        })
        if field == "title" and role == "section" then
          local bar = inst("Frame", {
            Name = "SectionAccent",
            Size = UDim2.fromOffset(2, 11),
            Position = UDim2.fromOffset(-9, 1),
            BackgroundColor3 = T.SectionAccent,
            BackgroundTransparency = 0.3,
            ZIndex = 7,
          }, label)
          kit.corner(bar, Theme.RADIUS.Pill)
        end
      end
    end
    return root
  end
  local function button(parent, label, properties)
    local props = {
      Text = tostring(Locale.translate(label)),
      TextColor3 = T.Text,
      TextSize = TEXT.control,
      Font = FONT.strong,
      BackgroundColor3 = T.Input,
      ZIndex = 10,
      Selectable = true,
    }
    for key, value in pairs(properties or {}) do
      props[key] = value
    end
    local root = inst("TextButton", props, parent)
    kit.corner(root)
    if props.BackgroundTransparency ~= 1 then
      kit.stroke(root)
      if type(props.BackgroundTransparency) == "number" and props.BackgroundTransparency > 0 then
        kit.blur(root)
      end
      kit.feedback(scope, root, function(active, pressed)
        root:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
      end)
    end
    return root
  end
  kit.button = button

  -- feedback
  function kit.feedback(lifetime, target, paint, enabled)
    local hovered, held = false, nil
    local function lockedTarget()
      if target.Name == "Disclosure" then
        local owner = target.Parent and controlOwners[target.Parent]
        if owner and owner.locked and owner.lockedChildren then
          return false
        end
      end
      return kit.isLocked(target)
    end
    local function refresh()
      local allowed = not kit.isBlocked(target) and not lockedTarget() and (not enabled or enabled())
      paint(allowed and (hovered or held ~= nil), allowed and held ~= nil)
    end
    local function reset()
      hovered, held = false, nil
      refresh()
    end
    local function release(input)
      if held == input then
        if held.UserInputType == Enum.UserInputType.Touch then
          hovered = false
        end
        held = nil
        refresh()
      end
    end
    feedback[release] = reset
    lifetime.add(function()
      feedback[release] = nil
    end)
    lifetime.connect(target.Destroying, function()
      feedback[release] = nil
    end)
    lifetime.connect(target.MouseEnter, function()
      hovered = true
      refresh()
    end)
    lifetime.connect(target.MouseLeave, function()
      hovered = false
      refresh()
    end)
    lifetime.connect(target.InputBegan, function(input)
      if held or kit.isBlocked(target) or lockedTarget() or (enabled and not enabled()) then
        return
      end
      if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        if input.UserInputType == Enum.UserInputType.Touch then
          hovered = false
        end
        held = input
        refresh()
      end
    end)
    return refresh, reset
  end
  scope.connect(UIS.InputEnded, function(input)
    for release in pairs(feedback) do
      release(input)
    end
  end)
  scope.connect(UIS.WindowFocusReleased, function()
    for _, reset in pairs(feedback) do
      reset()
    end
  end)
  context.text, context.button = text, button
end

return Primitives
