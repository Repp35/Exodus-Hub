-- [[ ui/floating: mini balls, occluder layer, primary ability, assists ]]
--!optimize 2
--
-- Mini declaration (declarations.minis / miniBalls, or handle.createMini):
-- { id (or prefix), key/option (config toggle), title/label/text, icon?,
--   color/onColor/offColor (Color3 | theme color name), onText/offText,
--   textSize/onTextSize/offTextSize, size, shape = "square"|"round",
--   panel, pulse, locked, action (function(api, active) | action name),
--   onActivate/onPress/onRelease (function(api, ...) | action name),
--   read (function(api) | control name), value, modeKey ("Hold" = press/
--   release), visibleKey, invisibleKey, movableKey, transparencyKey,
--   squareKey, scaleKey, lockKey, xKey, yKey, widthKey, heightKey,
--   defaultX, offsetY, mobileOnly. Invisible/movable/transparency
--   apply only when the declaration names the key -- nothing is
--   derived from the id. Minis always clamp inside the viewport.
--   ability (availability gate), visible }
-- floating.create(ctx) -> { add(definition) -> mini handle, sync(instant?),
-- layout(), applyVisibility(rules), refreshAbilities(),
-- setPrimaryActive(v), showPrimary(v), hideAll(), suspend(), resume(instant?),
-- refs }
-- suspend() gates every automatic re-show (assists poll, state
-- observe, sync) while the window presents/closes; resume() lifts
-- the gate and syncs once.
-- ctx: kit, api, state, scope, screenGui, playerGui, responsiveScale,
-- viewport(), desktop(), initializing(), minis, miniOccluder
-- ({screen, panel} game GUI that must cover minis), inputDefinition,
-- availability(name) -> boolean, visibility() -> { [visibleKey] = bool },
-- write(key, value), notify(message, important).

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local State = import("ui/state")
local Locale = import("ui/localization")

local Floating = {}

function Floating.create(ctx)
  local kit, api, state, scope = ctx.kit, ctx.api, ctx.state, ctx.scope
  local entries, order, automatic = {}, {}, {}
  local suspended = false
  local assists -- forward: resume() recomputes visibility rules
  local controller = { refs = {} }
  local miniParent = ctx.screenGui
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
    return ancestor ~= nil
  end
  local function occluded(position)
    if not panelVisible() or not position then
      return false
    end
    local origin, size = occludingPanel.AbsolutePosition, occludingPanel.AbsoluteSize
    return position.X >= origin.X and position.Y >= origin.Y and position.X < origin.X + size.X and position.Y < origin.Y + size.Y
  end

  if ctx.miniOccluder then
    local definition = ctx.miniOccluder
    miniParent = kit.instance("ScreenGui", {
      Name = "ExodusMiniLayer",
      ResetOnSpawn = false,
      IgnoreGuiInset = true,
      ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
      Enabled = ctx.screenGui.Enabled,
      DisplayOrder = Spec.DISPLAY_ORDER - 1,
    })
    miniParent:SetAttribute("ExodusLayer", true)
    miniParent.Parent = ctx.playerGui
    local layerScope = scope.child()
    local scale = kit.instance("UIScale", { Scale = ctx.responsiveScale.Scale, Parent = miniParent })
    layerScope.connect(ctx.responsiveScale:GetPropertyChangedSignal("Scale"), function()
      scale.Scale = ctx.responsiveScale.Scale
    end)
    local watched
    local function refreshLayer()
      if not layerScope.alive then
        return
      end
      miniParent.Enabled = ctx.screenGui.Enabled
      local covered = panelVisible()
      miniParent.DisplayOrder = covered and math.max(-2147483648, occludingScreen.DisplayOrder - 1) or Spec.DISPLAY_ORDER - 1
    end
    local function bindScreen()
      if not layerScope.alive then
        return
      end
      if watched then
        watched.destroy()
        watched = nil
      end
      occludingScreen = ctx.playerGui:FindFirstChild(definition.screen)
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
    layerScope.connect(ctx.screenGui:GetPropertyChangedSignal("Enabled"), refreshLayer)
    layerScope.connect(ctx.playerGui.ChildAdded, function(child)
      if child.Name == definition.screen then
        bindScreen()
      end
    end)
    layerScope.connect(ctx.playerGui.ChildRemoved, function(child)
      if child == occludingScreen then
        bindScreen()
      end
    end)
    layerScope.add(function()
      miniParent:Destroy()
    end)
    bindScreen()
  end

  local function call(callback, ...)
    if type(callback) == "string" then
      callback = (api.actions and api.actions[callback]) or (api.controls and api.controls[callback])
    end
    if type(callback) == "table" and type(callback.onToggle) == "function" then
      callback = callback.onToggle
    end
    if type(callback) == "function" then
      local ok, accepted, reason = pcall(callback, api, ...)
      if not ok then
        ctx.notify(tostring(accepted), true)
        return false
      end
      if accepted == false then
        if reason ~= nil then
          ctx.notify(tostring(reason), true)
        end
        return false
      end
    end
    return true
  end
  controller.call = call

  local function readKey(key, fallback)
    if not key then
      return fallback
    end
    local value = state.get(key, fallback)
    return value == nil and fallback or value
  end

  local function refresh(entry, instant)
    local d, handle = entry.definition, entry.handle
    if d.read then
      local readFn = type(d.read) == "function" and d.read or api.controls and api.controls[d.read]
      if readFn then
        handle.setValue(readFn(api) == true)
      end
    elseif d.key or d.option then
      handle.setValue(state.get(d.key or d.option) == true)
    end
    if d.scaleKey or d.squareKey then
      handle.setAppearance(d.scaleKey and state.get(d.scaleKey) or 1, d.squareKey and state.get(d.squareKey) ~= false or not d.squareKey and d.shape ~= "round")
    end
    local visible = (not d.visibleKey and d.visible ~= false) or state.get(d.visibleKey) == true or automatic[d.visibleKey] == true
    if d.mobileOnly == true and ctx.desktop() then
      visible = false
    end
    if d.ability and ctx.availability then
      visible = visible and ctx.availability(d.ability) == true
    end
    if not ctx.initializing() and not suspended then
      handle.setVisible(visible, instant)
    end
    handle.setInvisible(d.invisibleKey ~= nil and readKey(d.invisibleKey, false) == true)
    handle.setMovable(d.movableKey == nil or readKey(d.movableKey, true) ~= false)
    if handle.setTransparency then
      handle.setTransparency(d.transparencyKey and readKey(d.transparencyKey, 0) or 0)
    end
  end

  function controller.add(definition)
    assert(type(definition) == "table", "Mini UI definition required")
    local d = table.clone(definition)
    local id = assert(d.id or d.prefix, "Mini UI id required")
    assert(not entries[id], "Duplicate Mini UI: " .. id)
    local function color(value)
      return type(value) == "string" and Theme.COLORS[value] or value
    end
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
    handle = kit.Components.mini(miniParent, {
      isBlocked = occluded,
      name = "Mini_" .. id,
      text = Locale.translate(caption),
      title = Locale.translate(d.title),
      icon = d.icon,
      description = d.description,
      value = d.value,
      color = color(d.color),
      onColor = color(d.onColor),
      offColor = color(d.offColor),
      onText = d.onText and Locale.translate(d.onText) or (action and Locale.translate(caption) or nil),
      offText = d.offText and Locale.translate(d.offText) or (action and Locale.translate(caption) or nil),
      textSize = d.textSize,
      onTextSize = d.onTextSize,
      offTextSize = d.offTextSize,
      pulse = d.pulse == true,
      panel = d.panel == true,
      action = action == true,
      draggable = false,
      lockKey = d.lockKey or d.scaleKey and d.scaleKey .. "Locked",
      locked = d.locked,
      movableKey = d.movableKey,
      movable = d.movableKey == nil or readKey(d.movableKey, true) ~= false,
      invisibleKey = d.invisibleKey,
      allowOffscreen = false,
      size = d.size,
      shape = d.shape,
      visible = false,
      onScaleChanged = function()
        if entry then
          entry.layout()
        end
      end,
      onActivate = function()
        if d.modeKey and state.get(d.modeKey) == "Hold" then
          return
        end
        if d.key or d.option then
          local key = d.key or d.option
          ctx.write(key, state.get(key) ~= true)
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
        if d.modeKey and state.get(d.modeKey) == "Hold" then
          call(d.action, true)
        elseif d.onPress then
          call(d.onPress, input)
        end
        if entries[id] then
          refresh(entries[id])
        end
      end,
      onRelease = function(input)
        if d.modeKey and state.get(d.modeKey) == "Hold" then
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
          state.setPatch({ [d.xKey] = position.X.Offset, [d.yKey] = position.Y.Offset })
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
      controller.refs[id] = nil
    end)
    controller.refs[id] = handle.Root
    handle.isDragging = kit.makeDraggable(handle.scope, handle.Header, handle.Root, {
      onDragEnd = function()
        if d.xKey and d.yKey then
          state.setPatch({ [d.xKey] = handle.Root.Position.X.Offset, [d.yKey] = handle.Root.Position.Y.Offset })
        end
      end,
      coordinateScale = function()
        return ctx.responsiveScale.Scale
      end,
      viewport = ctx.viewport,
      canDrag = function(input)
        return handle.isMovable()
          and not handle.isLocked()
          and not occluded(input and input.Position or handle.Root.AbsolutePosition + handle.Root.AbsoluteSize / 2)
      end,
    })
    function entry.layout()
      -- Layout/sync never fights a live drag: the dragged
      -- position is the truth until release saves it.
      if handle.isDragging and handle.isDragging() then
        return
      end
      local factor = math.clamp(d.scaleKey and tonumber(state.get(d.scaleKey)) or 1, 0.5, 2)
      local multiplier = handle.getScale()
      local size = math.clamp((d.size or Spec.CLASH_SIZE) * factor, 28, 384) * multiplier
      local scale = math.max(0.01, ctx.responsiveScale.Scale)
      local view = ctx.viewport() / scale
      local index = table.find(order, entry) or 1
      local x = d.xKey and state.get(d.xKey) or nil
      local y = d.yKey and state.get(d.yKey) or nil
      local width, height = size, size
      local defaultX, defaultY, offscreen = 14, 0, -size - 40
      if d.panel then
        width = math.min(Spec.MINI_W * factor * multiplier * (d.widthKey and state.get(d.widthKey) or 1), view.X)
        height = math.min(Spec.MINI_H * factor * multiplier * (d.heightKey and state.get(d.heightKey) or 1), view.Y)
        defaultX, defaultY, offscreen = view.X - width - 14, view.Y / 2 - height / 2, view.X + 30
        handle.setDimensions(width / multiplier, height / multiplier)
      elseif d.defaultX then
        defaultX, defaultY = d.defaultX, view.Y / 2 + (d.offsetY or 0)
      else
        local gap, rows = size + 8, math.ceil(#order / 2)
        defaultX = 14 + ((index - 1) % 2) * gap
        defaultY = (view.Y - rows * gap) / 2 + math.floor((index - 1) / 2) * gap
      end
      local targetX = math.clamp(x or defaultX, 0, math.max(0, view.X - width))
      local targetY = math.clamp(y or defaultY, 0, math.max(0, view.Y - height))
      local target = UDim2.fromOffset(targetX, targetY)
      handle.setPosition(target, offscreen)
    end
    entry.layout()
    refresh(entry)
    return handle
  end

  for _, definition in ipairs(ctx.minis or {}) do
    controller.add(definition)
  end

  function controller.sync(instant)
    if suspended then
      return
    end
    for _, entry in ipairs(order) do
      refresh(entry, instant)
      entry.layout()
    end
  end
  function controller.layout()
    if suspended then
      return
    end
    for _, entry in ipairs(order) do
      entry.layout()
    end
  end
  function controller.applyVisibility(rules)
    automatic = rules or {}
    controller.sync()
  end
  function controller.refreshAbilities(instant)
    for _, entry in ipairs(order) do
      if entry.definition.ability then
        refresh(entry, instant)
      end
    end
  end
  function controller.hideAll()
    suspended = true
    for _, entry in ipairs(order) do
      entry.handle.setVisible(false)
    end
  end
  -- Gate every automatic re-show without touching shown state or
  -- position while the window presents/closes.
  function controller.suspend()
    suspended = true
  end
  function controller.resume(instant)
    suspended = false
    if assists then
      assists(instant)
    end
    controller.sync(instant)
  end
  function controller.setPrimaryActive(value)
    local primary = ctx.inputDefinition and ctx.inputDefinition.primary
    call(primary and primary.write, value == true)
    controller.sync()
  end
  function controller.showPrimary(value)
    local primary = ctx.inputDefinition and ctx.inputDefinition.primary
    if primary and primary.visibleKey then
      state.set(primary.visibleKey, value == true)
    end
  end

  -- Assists: automatic floating visibility + read-binding polling.
  assists = function(instant)
    if suspended then
      return
    end
    controller.refreshAbilities(instant)
    local rules = not ctx.desktop() and ctx.visibility and ctx.visibility() or {}
    local changed = false
    for key, visible in pairs(rules) do
      if automatic[key] ~= visible then
        changed = true
      end
    end
    for key in pairs(automatic) do
      if rules[key] == nil then
        changed = true
      end
    end
    if changed then
      automatic = rules
      controller.sync()
    end
    for _, entry in ipairs(order) do
      if entry.definition.read then
        refresh(entry, instant)
      end
    end
  end
  State.every(scope, 0.1, assists)
  scope.add(state.observe(function()
    if suspended then
      return
    end
    automatic = {}
    assists()
    controller.sync()
  end))
  scope.connect(ctx.responsiveScale:GetPropertyChangedSignal("Scale"), controller.layout)
  assists()
  return controller
end

return Floating
