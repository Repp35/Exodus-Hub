-- [[ floating ]]
--!optimize 2
-- @modules uifloating

local Controller = {}
function Controller.setup() return true end
function Controller.create(context)
  local utils, controls = context.deps.State, context.deps.Controls
  local entries, order, automatic = {}, {}, {}
  local controller = {}
  local miniParent = context.refs.screenGui
  local occludingPanel, occludingScreen
  local function panelVisible()
    if not occludingPanel or not occludingScreen or not occludingScreen.Enabled then
      return false
    end
    local ancestor = occludingPanel
    while ancestor and ancestor ~= occludingScreen do
      if ancestor:IsA("GuiObject") and not ancestor.Visible then
        return false
      end
      ancestor = ancestor.Parent
    end
    if not ancestor then
      return false
    end
    return true
  end
  local function occluded(position)
    if not panelVisible() then
      return false
    end
    local origin, size = occludingPanel.AbsolutePosition, occludingPanel.AbsoluteSize
    return position.X >= origin.X and position.Y >= origin.Y and position.X < origin.X + size.X and position.Y < origin.Y + size.Y
  end
  if context.miniOccluder then
    local definition = context.miniOccluder
    miniParent = context.inst("ScreenGui", {
      Name = "ExodusMiniLayer",
      ResetOnSpawn = false,
      IgnoreGuiInset = true,
      ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
      Enabled = context.refs.screenGui.Enabled,
      DisplayOrder = context.theme.DISPLAY_ORDER - 1,
    })
    miniParent:SetAttribute("ExodusLayer", true)
    miniParent.Parent = context.playerGui
    local layerScope = context.scope.child()
    local scale = context.inst("UIScale", { Scale = context.refs.responsiveScale.Scale, Parent = miniParent })
    layerScope.connect(context.refs.responsiveScale:GetPropertyChangedSignal("Scale"), function() scale.Scale = context.refs.responsiveScale.Scale end)
    local watched
    local function refreshLayer()
      if not layerScope.alive then
        return
      end
      miniParent.Enabled = context.refs.screenGui.Enabled
      local covered = panelVisible()
      miniParent.DisplayOrder = covered and math.max(-2147483648, occludingScreen.DisplayOrder - 1) or context.theme.DISPLAY_ORDER - 1
    end
    local function bindScreen()
      if not layerScope.alive then
        return
      end
      if watched then
        watched.destroy()
        watched = nil
      end
      occludingScreen = context.playerGui:FindFirstChild(definition.screen)
      occludingPanel = occludingScreen and occludingScreen:FindFirstChild(definition.panel, true)
      if occludingScreen and occludingScreen:IsA("ScreenGui") then
        watched = layerScope.child()
        watched.connect(occludingScreen:GetPropertyChangedSignal("Enabled"), refreshLayer)
        watched.connect(occludingScreen:GetPropertyChangedSignal("DisplayOrder"), refreshLayer)
        watched.connect(occludingScreen.DescendantAdded, function(child)
          if child.Name == definition.panel then
            layerScope.defer(bindScreen)
          end
        end)
        watched.connect(occludingScreen.DescendantRemoving, function(child)
          if child == occludingPanel then
            layerScope.defer(bindScreen)
          end
        end)
        local ancestor = occludingPanel
        while ancestor and ancestor ~= occludingScreen do
          if ancestor:IsA("GuiObject") then
            watched.connect(ancestor:GetPropertyChangedSignal("Visible"), refreshLayer)
          end
          ancestor = ancestor.Parent
        end
      else
        occludingPanel, occludingScreen = nil, nil
      end
      refreshLayer()
    end
    layerScope.connect(context.refs.screenGui:GetPropertyChangedSignal("Enabled"), refreshLayer)
    layerScope.connect(context.playerGui.ChildAdded, function(child)
      if child.Name == definition.screen then
        bindScreen()
      end
    end)
    layerScope.connect(context.playerGui.ChildRemoved, function(child)
      if child == occludingScreen then
        bindScreen()
      end
    end)
    layerScope.add(function() miniParent:Destroy() end)
    bindScreen()
  end
  local function call(name, ...)
    local callback = type(name) == "function" and name or name and controls[name]
    if callback then
      local ok, accepted, reason = pcall(callback, ...)
      if not ok then
        context.notifications.toast(tostring(accepted), true)
        return false
      end
      if accepted == false then
        if reason ~= nil then
          context.notifications.toast(tostring(reason), true)
        end
        return false
      end
    end
    return true
  end
  local function refresh(entry)
    local d, handle = entry.definition, entry.handle
    if d.read and controls[d.read] then
      handle.setValue(controls[d.read]())
    elseif d.key or d.option then
      handle.setValue(utils.getConfigValue(d.key or d.option) == true)
    end
    if d.scaleKey or d.squareKey then
      handle.setAppearance(
        d.scaleKey and utils.getConfigValue(d.scaleKey) or 1,
        d.squareKey and utils.getConfigValue(d.squareKey) ~= false or not d.squareKey and d.shape ~= "round"
      )
    end
    local visible = (not d.visibleKey and d.visible ~= false) or utils.getConfigValue(d.visibleKey) == true or automatic[d.visibleKey] == true
    if d.mobileOnly == true and context.state.desktop then
      visible = false
    end
    if d.ability then
      visible = visible and context.deps.Model.getAvailability(d.ability) == true
    end
    if not context.state.initializing then
      handle.setVisible(visible)
    end
    handle.setInvisible(d.invisibleKey and utils.getConfigValue(d.invisibleKey) == true)
  end
  function controller.add(definition)
    assert(type(definition) == "table", "Mini UI definition required")
    local d = table.clone(definition)
    local id = assert(d.id or d.prefix, "Mini UI id required")
    assert(not entries[id], "Duplicate Mini UI: " .. id)
    local function color(value) return type(value) == "string" and context.theme.COLORS[value] or value end
    local function nonempty(...)
      for _, value in ipairs({ ... }) do
        if type(value) == "string" and value:match("%S") then
          return value
        end
      end
      return "Mini UI"
    end
    d.title = nonempty(d.title or "", d.label or "", d.text or "", id)
    local caption = nonempty(d.text or "", d.label or "", d.title)
    local action = d.action and not d.key and not d.read
    local handle, entry
    handle = context.kit.Components.mini(miniParent, {
      isBlocked = occluded,
      name = "Mini_" .. id,
      text = caption,
      description = d.description,
      value = d.value,
      color = color(d.color),
      onColor = color(d.onColor),
      offColor = color(d.offColor),
      onText = d.onText or (action and caption or nil),
      offText = d.offText or (action and caption or nil),
      textSize = d.textSize,
      onTextSize = d.onTextSize,
      offTextSize = d.offTextSize,
      pulse = d.pulse == true,
      panel = d.panel == true,
      action = action == true,
      title = d.title,
      draggable = false,
      lockKey = d.lockKey or d.scaleKey and d.scaleKey .. "Locked",
      locked = d.locked,
      size = d.size,
      shape = d.shape,
      visible = false,
      onScaleChanged = function()
        if entry then
          entry.layout()
        end
      end,
      onActivate = function()
        if d.modeKey and utils.getConfigValue(d.modeKey) == "Hold" then
          return
        end
        if d.key or d.option then
          local key = d.key or d.option
          context.setConfigValue(key, utils.getConfigValue(key) ~= true)
        elseif d.action then
          call(d.action, not handle.getValue())
        end
        if d.onActivate then
          call(d.onActivate, not handle.getValue())
        end
        if entries[id] then
          refresh(entries[id])
        end
      end,
      onPress = function(input)
        if d.modeKey and utils.getConfigValue(d.modeKey) == "Hold" then
          call(d.action, true)
        elseif d.onPress then
          call(d.onPress, input)
        end
        if entries[id] then
          refresh(entries[id])
        end
      end,
      onRelease = function(input)
        if d.modeKey and utils.getConfigValue(d.modeKey) == "Hold" then
          call(d.action, false)
        elseif d.onRelease then
          call(d.onRelease, input)
        end
        if entries[id] then
          refresh(entries[id])
        end
      end,
      onDragEnd = function(position)
        if d.xKey and d.yKey then
          utils.setConfig({ [d.xKey] = position.X.Offset, [d.yKey] = position.Y.Offset })
        end
      end,
    })
    entry = { definition = d, handle = handle }
    entries[id], order[#order + 1] = entry, entry
    handle.scope.add(function()
      entries[id] = nil
      local index = table.find(order, entry)
      if index then
        table.remove(order, index)
      end
      context.refs[id] = nil
      local ref = table.find(context.miniBallRefs, id)
      if ref then
        table.remove(context.miniBallRefs, ref)
      end
    end)
    context.refs[id] = handle.Root
    context.miniBallRefs[#context.miniBallRefs + 1] = id
    handle.isDragging = context.makeDraggable(
      handle.Header,
      handle.Root,
      function()
        if d.xKey and d.yKey then
          utils.setConfig({ [d.xKey] = handle.Root.Position.X.Offset, [d.yKey] = handle.Root.Position.Y.Offset })
        end
      end,
      false,
      nil,
      nil,
      handle.scope,
      function(input) return not handle.isLocked() and not occluded(input and input.Position or handle.Root.AbsolutePosition + handle.Root.AbsoluteSize / 2) end
    )
    function entry.layout()
      local factor = math.clamp(d.scaleKey and tonumber(utils.getConfigValue(d.scaleKey)) or 1, 0.5, 2)
      local multiplier = handle.getScale()
      local size = math.clamp((d.size or context.theme.CLASH_SIZE) * factor, 28, 384) * multiplier
      local scale = math.max(0.01, context.refs.responsiveScale.Scale)
      local raw = context.viewport()
      local view = raw / scale
      local index = table.find(order, entry) or 1
      local x = d.xKey and utils.getConfigValue(d.xKey) or nil
      local y = d.yKey and utils.getConfigValue(d.yKey) or nil
      local width, height = size, size
      local defaultX, defaultY, offscreen = 14, 0, -size - 40
      if d.panel then
        width = math.min(context.theme.MINI_W * factor * multiplier * (d.widthKey and utils.getConfigValue(d.widthKey) or 1), view.X)
        height = math.min(context.theme.MINI_H * factor * multiplier * (d.heightKey and utils.getConfigValue(d.heightKey) or 1), view.Y)
        defaultX, defaultY, offscreen = view.X - width - 14, view.Y / 2 - height / 2, view.X + 30
        handle.setDimensions(width / multiplier, height / multiplier)
      elseif d.defaultX then
        defaultX, defaultY = d.defaultX, view.Y / 2 + (d.offsetY or 0)
      else
        local gap, rows = size + 8, math.ceil(#order / 2)
        defaultX = 14 + ((index - 1) % 2) * gap
        defaultY = (view.Y - rows * gap) / 2 + math.floor((index - 1) / 2) * gap
      end
      local target = UDim2.fromOffset(math.clamp(x or defaultX, 0, math.max(0, view.X - width)), math.clamp(y or defaultY, 0, math.max(0, view.Y - height)))
      handle.setPosition(target, offscreen)
    end
    entry.layout()
    refresh(entry)
    return handle
  end
  context.miniBallRefs = {}
  for _, definition in ipairs(context.miniBalls or {}) do
    controller.add(definition)
  end
  function controller.sync()
    for _, entry in ipairs(order) do
      refresh(entry)
      entry.layout()
    end
  end
  function controller.layout()
    for _, entry in ipairs(order) do
      entry.layout()
    end
  end
  function controller.applyVisibility(rules)
    automatic = rules or {}
    controller.sync()
  end
  function controller.refreshAbilities()
    for _, entry in ipairs(order) do
      if entry.definition.ability then
        refresh(entry)
      end
    end
  end
  function controller.setPrimaryActive(value)
    context.state.primaryActive = value == true
    local primary = context.inputDefinition.primary
    call(primary and primary.write, value == true)
    controller.sync()
  end
  function controller.showPrimary(value)
    local primary = context.inputDefinition.primary
    if primary and primary.visibleKey then
      utils.setConfig({ [primary.visibleKey] = value == true })
    end
  end
  function controller.applyMiniScale() controller.layout() end
  local function pollReadBindings()
    if not context.scope.alive then
      return
    end
    for _, entry in ipairs(order) do
      if entry.definition.read then
        refresh(entry)
      end
    end
    context.scope.delay(0.1, pollReadBindings)
  end
  context.scope.delay(0.1, pollReadBindings)
  context.scope.connect(context.refs.responsiveScale:GetPropertyChangedSignal("Scale"), controller.layout)
  return controller
end
Controller.__contract = { provides = { "setup", "create" }, requires = {} }
return Controller
