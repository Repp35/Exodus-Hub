-- [[ ui/native/ability: clone/edit the game's native ability button ]]
--!optimize 2
-- ability.create(scope, ability, options?) -> handle { original, clone,
-- scope, setState(active, mobile), isAlive(), destroy() } | nil
--   options: name, animations ({Bind, Unbind}), miniAllowed {read, observe},
--   onPress(input). The clone replaces the original in ability.Interface;
--   destroying restores references and the original's visibility.
-- ability.createStateIndicator(scope, button) -> { setState(active), destroy() }
-- ability.editButton(scope, button) -> { setState(active), destroy() }
-- ability.reveal(ability)

local Motion = import("ui/motion")
local Theme = import("ui/theme")
local Ability = {}
local function create(scope, ability, options)
  options = options or {}
  local interface = ability and ability.Interface
  local original = interface and interface.MobileUIAbilityFrame
  local sourceButton = interface and interface.MobileUIAbilityButton
  local sourceImage = interface and interface.MobileUIAbilityImage
  if
    not original
    or not original.Parent
    or not sourceButton
    or not sourceImage
    or not sourceButton:IsA("ImageButton")
    or not sourceButton:IsDescendantOf(original)
    or not sourceImage:IsDescendantOf(original)
  then
    return nil
  end
  local clone = original:Clone()
  scope.add(clone)
  clone.Name = options.name or original.Name
  for _, item in ipairs(clone:GetDescendants()) do
    if item:IsA("LuaSourceContainer") then
      item:Destroy()
    end
  end
  local function counterpart(item)
    if item == original then
      return clone
    end
    local path, node = {}, item
    while node and node ~= original do
      table.insert(path, 1, node.Name)
      node = node.Parent
    end
    if node ~= original then
      return nil
    end
    local target = clone
    for _, name in ipairs(path) do
      target = target and target:FindFirstChild(name)
    end
    return target
  end
  local button, image = counterpart(sourceButton), counterpart(sourceImage)
  if not button or not image then
    scope.remove(clone)
    return nil
  end
  local references, replacements = {}, {}
  local wasVisible = original.Visible
  scope.add(function()
    for key, value in pairs(references) do
      if interface[key] == replacements[key] then
        interface[key] = value
      end
    end
    if original.Parent then
      original.Visible = wasVisible
    end
  end)
  for key, value in pairs(interface) do
    if typeof(value) == "Instance" and (value == original or value:IsDescendantOf(original)) then
      local target = counterpart(value)
      if target then
        references[key], replacements[key], interface[key] = value, target, target
      end
    end
  end
  image.Image, image.Visible = "", false
  for _, item in ipairs(clone:GetDescendants()) do
    if item:IsA("TextLabel") or item:IsA("TextButton") then
      item.Text = ""
    end
  end
  local state = button:FindFirstChild("Label")
  if not state or not state:IsA("TextLabel") then
    state = Instance.new("TextLabel")
    Theme.applyFont(state, "strong")
    state.Parent = button
  end
  state.Name = "DynamicState"
  state.BackgroundTransparency = 1
  state.AnchorPoint = Vector2.new(0.5, 0.5)
  state.Position = UDim2.fromScale(0.5, 0.5)
  state.Size = UDim2.fromScale(0.8, 0.5)
  state.TextScaled = true
  state.TextColor3 = Theme.COLORS.text
  state.Text = "OFF"
  state.ZIndex, state.Visible = button.ZIndex + 5, true
  local animations = options.animations
  local function animate(method)
    if animations then
      pcall(animations[method], animations, button)
    end
  end
  local function connect(signal, callback)
    return scope.connect(signal, callback)
  end
  scope.add(function()
    animate("Unbind")
  end)
  clone.Visible = false
  clone.Parent = original.Parent
  original.Visible = false
  animate("Bind")
  for _, property in ipairs({ "Size", "Position", "AnchorPoint", "Rotation", "LayoutOrder" }) do
    connect(original:GetPropertyChangedSignal(property), function()
      if clone.Parent then
        clone[property] = original[property]
      end
    end)
  end
  for _, property in ipairs({ "Size", "Position", "AnchorPoint", "Rotation" }) do
    connect(sourceButton:GetPropertyChangedSignal(property), function()
      if clone.Parent then
        animate("Unbind")
        button[property] = sourceButton[property]
        animate("Bind")
      end
    end)
  end
  local requestedMobile = false
  local allowed = options.miniAllowed
  local motion = Motion.create(scope)
  local visibilityRevision = 0
  local function refreshVisibility()
    local shown = requestedMobile and (not allowed or not allowed.read or allowed.read() ~= false)
    visibilityRevision += 1
    local revision = visibilityRevision
    if shown then
      clone.Visible = true
      motion.fade(clone, "feedback", 0)
    elseif clone.Visible then
      motion.fade(clone, "feedback", 1, function()
        if visibilityRevision == revision and clone.Parent then
          clone.Visible = false
        end
      end)
    end
  end
  if allowed and allowed.observe then
    scope.add(allowed.observe(refreshVisibility))
  end
  if options.onPress then
    connect(button.InputBegan, function(input)
      if clone.Visible then
        options.onPress(input)
      end
    end)
  end
  local handle = { original = original, clone = clone, scope = scope }
  local destroyed = false
  scope.add(function()
    destroyed = true
  end)
  function handle.isAlive()
    return scope.alive
  end
  function handle.setState(active, mobile)
    if destroyed then
      return
    end
    original.Visible = false
    requestedMobile = mobile == true
    refreshVisibility()
    state.Text = active and "ON" or "OFF"
    state.TextColor3 = Theme.COLORS.text
    image.Image, image.Visible = "", false
    local color = active and Color3.fromRGB(24, 157, 73) or Color3.fromRGB(180, 34, 46)
    motion.play(button, "feedback", { ImageColor3 = button.ImageColor3:Lerp(color, 0.65) })
    if button.BackgroundTransparency < 1 then
      motion.play(button, "feedback", { BackgroundColor3 = button.BackgroundColor3:Lerp(color, 0.65) })
    end
  end
  function handle.destroy()
    scope.destroy()
  end
  scope.connect(clone.Destroying, function()
    scope.forget(clone)
    scope.destroy()
  end)
  return handle
end
function Ability.create(scope, ability, options)
  scope = scope.child()
  local ok, handle = pcall(create, scope, ability, options)
  if not ok or not handle then
    scope.destroy()
  end
  if not ok then
    error(handle, 0)
  end
  return handle
end
-- Adds a non-interactive status to an existing game button without replacing it.
function Ability.createStateIndicator(scope, button)
  assert(button and button:IsA("GuiButton"), "GuiButton required")
  scope = scope.child()
  local label = Instance.new("TextLabel")
  label.Name = "ExodusNativeState"
  label.BackgroundTransparency = 1
  label.Size = UDim2.fromScale(0.8, 0.35)
  label.Position = UDim2.fromScale(0.5, 0.5)
  label.AnchorPoint = Vector2.new(0.5, 0.5)
  Theme.applyFont(label, "strong")
  label.TextScaled = true
  label.TextStrokeTransparency = 0.2
  label.Active = false
  label.ZIndex = button.ZIndex + 5
  label.Parent = button
  scope.add(label)
  local motion = Motion.create(scope)
  local handle = {}
  function handle.setState(active)
    if scope.alive then
      label.Text = active and "ON" or "OFF"
      motion.play(label, "feedback", { TextColor3 = active and Color3.fromRGB(60, 230, 115) or Color3.fromRGB(255, 100, 100) })
    end
  end
  function handle.destroy()
    scope.destroy()
  end
  scope.connect(label.Destroying, function()
    scope.forget(label)
    scope.destroy()
  end)
  handle.setState(false)
  return handle
end

-- Edits the original game control in place; never clones or replaces its input handlers.
function Ability.editButton(scope, button)
  assert(button and button:IsA("GuiButton"), "GuiButton required")
  scope = scope.child()
  local wasColor, wasTransparency = button.BackgroundColor3, button.BackgroundTransparency
  local imageButton = button:IsA("ImageButton") and button or nil
  local wasImageColor = imageButton and imageButton.ImageColor3
  local caption = button:FindFirstChild("AbilityName", true)
  if not (caption and caption:IsA("TextLabel")) then
    caption = nil
  end
  local existing = caption ~= nil
  if not caption then
    caption = Instance.new("TextLabel")
    caption.Name = "ExodusDynamicParry"
    caption.BackgroundTransparency = 1
    caption.AnchorPoint = Vector2.new(0.5, 0.5)
    caption.Position = UDim2.fromScale(0.5, 0.5)
    caption.Size = UDim2.fromScale(0.8, 0.58)
    Theme.applyFont(caption, "strong")
    caption.TextScaled = true
    caption.TextWrapped = true
    caption.TextStrokeTransparency = 0.45
    caption.Active = false
    caption.ZIndex = button.ZIndex + 2
    caption.Parent = button
    scope.add(caption)
  end
  local oldText, oldTextColor, oldVisible = caption.Text, caption.TextColor3, caption.Visible
  local motion = Motion.create(scope)
  local destroyed = false
  local handle = {}
  function handle.setState(active)
    if destroyed or not scope.alive or not button.Parent then
      return
    end
    local color = active and Color3.fromRGB(24, 157, 73) or Color3.fromRGB(180, 34, 46)
    motion.play(button, "feedback", { BackgroundColor3 = color, BackgroundTransparency = math.min(wasTransparency, 0.3) })
    if imageButton then
      motion.play(imageButton, "feedback", { ImageColor3 = color })
    end
    caption.Text = active and "DYNAMIC\nON" or "DYNAMIC\nOFF"
    caption.TextColor3 = Theme.COLORS.text
    caption.Visible = true
  end
  scope.add(function()
    destroyed = true
    if button.Parent then
      button.BackgroundColor3 = wasColor
      button.BackgroundTransparency = wasTransparency
      if imageButton then
        imageButton.ImageColor3 = wasImageColor
      end
    end
    if existing and caption.Parent then
      caption.Text, caption.TextColor3, caption.Visible = oldText, oldTextColor, oldVisible
    end
  end)
  function handle.destroy()
    scope.destroy()
  end
  scope.connect(button.Destroying, function()
    scope.destroy()
  end)
  handle.setState(false)
  return handle
end

function Ability.reveal(ability)
  local frame = ability and ability.Interface and ability.Interface.MobileUIAbilityFrame
  if frame and frame.Parent then
    frame.Visible = true
  end
end
return Ability
