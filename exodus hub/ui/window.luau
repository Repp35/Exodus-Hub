-- [[ ui/window: the hub window. Bootstrap entry point. ]]
--!optimize 2
--
-- window.create(declarations, api) -> handle (built hidden; call present()
-- after everything else is running, per the lifecycle rule).
--
-- declarations: {
--   name/title, author, version, icon (asset id | uri),
--   pages = { page declarations } (see ui/pages),
--   minis/miniBalls = { mini declarations } (see ui/floating),
--   headerButtons = { { id, icon, page } | { id, icon, onClick(api) } },
--   input = { primary = { bindingKey, modeKey, read, write, visibleKey },
--             reserved = { { enabledKey, bindingKey } } },
--   abilityKeys = { [configKey] = abilityName },
--   miniOccluder = { screen, panel },
--   readouts = { { id, key, anchor, position, read(api) -> string } },
--   information = { snapshot(api) -> { [infoKey] = text } },
--   translations / translationCatalogs, defaults (UI config fallbacks),
--   effectsEnabled (boolean | function(api)), reducedMotion, closeText,
--   beforePresent(),
-- }
-- api (core/bootstrap): config { get, set, observe, observeAll? }, scope,
-- player, services, env, import, log, isActive, notify?, plus UI wiring:
-- choices(source), availability(name) -> ok, reason, conditionsEnabled(),
-- visibility() -> rules, states { [name] = fn(api) }, actions/controls
-- { [name] = fn(api, ...) }, desktop/miniScale/miniLocked/miniAllowed
-- ({read, observe}), capabilities, yieldWork(), onStateChanged(fn),
-- onClose(), onReload(restore), onError(source, reason).
--
-- handle: present(), closeAnimated(done), notify(title, body, opts),
-- toast(message, important, event, duration), persistent(...), toggle(),
-- setIcon(image), openModal(definition), confirm(definition),
-- createMini(definition), getControl(key), setReadout(info, text),
-- snapshot(), restore(snapshot), isInputCaptured(), destroy(),
-- kit, pages, markers, native { ability, mouseLock }.
-- closeAnimated animates panel/button/minis/notifications out, then calls
-- done (session teardown + destroy happen after, never before).
-- System config read here: PanelWidth/PanelHeight (640x460, edge-resizable,
-- persisted on resize end), HubToggleKey (RightShift; opens/closes the
-- panel, mouse/gamepad bindings allowed), HubHideCompletely (closing via
-- the key also hides button+minis; only the key restores them and reopens
-- the panel; event notifications stay), AllowOffscreenUI (panel/button
-- may be dragged partly or fully offscreen instead of clamped).

local Theme = import("ui/theme")
local State = import("ui/state")
local Kit = import("ui/kit")
local Pages = import("ui/pages")
local Header = import("ui/header")
local Floating = import("ui/floating")
local Notify = import("ui/notify")
local Locale = import("ui/localization")
local C = Theme.COLORS
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Window = {}

function Window.create(declarations, api)
  declarations = declarations or {}
  assert(api and api.config and api.scope, "window.create(declarations, api) requires api.config and api.scope")
  local scope = api.scope.child()
  local state = State.create(api, declarations.defaults)
  local brand = { name = declarations.name or declarations.title or "Exodus", author = declarations.author or "", version = declarations.version }
  local abilityKeys = declarations.abilityKeys or {}
  local inputDefinition = declarations.input or {}
  local current, presented, closing, destroyed = nil, false, false, false
  local hubHidden = false
  local function hubBinding()
    return Kit.keyBinding(state.get("HubToggleKey", Enum.KeyCode.RightShift))
  end
  local function allowOffscreen()
    return state.get("AllowOffscreenUI", false) == true
  end
  local iconOverride, configuredIcon = false, nil
  local rebuildQueued = false

  local function availability(name)
    if api.availability then
      return api.availability(name)
    end
    return true
  end
  local function conditionsEnabled()
    if api.conditionsEnabled then
      return api.conditionsEnabled()
    end
    return true
  end

  local notifySystem = Notify.create({
    scope = scope.child(),
    api = api,
    state = state,
    desktop = function()
      return current and current.desktop or State.inputMode() ~= "touch"
    end,
    reducedMotion = declarations.reducedMotion,
  })

  local function write(key, value)
    if value == true and abilityKeys[key] then
      local available, reason = availability(abilityKeys[key])
      if not available then
        notifySystem.toast(reason)
        return false
      end
    end
    return state.set(key, value)
  end

  local catalogs = {}
  for _, catalog in ipairs(declarations.translationCatalogs or api.translationCatalogs or {}) do
    catalogs[#catalogs + 1] = catalog
  end
  if declarations.translations then
    catalogs[#catalogs + 1] = declarations.translations
  end
  Locale.configure(state.get("InterfaceLanguage", "mixed"), catalogs)

  local function configSource(key, fallback)
    return {
      read = function()
        return state.get(key, fallback)
      end,
      observe = function(callback)
        return state.observe(function(changes)
          if not changes or changes[key] ~= nil then
            callback()
          end
        end)
      end,
    }
  end

  local handle = { markers = Kit.markers }
  local build, rebuild

  local function viewport()
    local camera = workspace.CurrentCamera
    return camera and camera.ViewportSize or Vector2.new(1920, 1080)
  end

  build = function(preview)
    local buildScope = scope.child()
    local inputMode = State.inputMode()
    local deviceDesktop = preview and preview.deviceDesktop
    if type(deviceDesktop) ~= "boolean" then
      deviceDesktop = inputMode ~= "touch"
    end
    local forcedDesktop = api.desktop and api.desktop.read() == true or state.get("ForcePCUI") == true
    local desktop = forcedDesktop or deviceDesktop
    local playerGui = assert(api.player, "api.player required"):WaitForChild("PlayerGui")
    local instance = {
      scope = buildScope,
      desktop = desktop,
      deviceDesktop = deviceDesktop,
      inputMode = inputMode,
      panelOpen = false,
      initializing = true,
      keyCapture = false,
      primaryActive = false,
      manualHoldInput = nil,
      refs = {},
    }
    local refs = instance.refs
    local function panelDimension(key, fallback, minimum)
      local value = tonumber(state.get(key, fallback)) or fallback
      return math.clamp(math.floor(value), minimum, 4000)
    end
    local panelW = panelDimension("PanelWidth", Theme.PANEL_W, Theme.PANEL_MIN_W)
    local panelH = panelDimension("PanelHeight", Theme.PANEL_H, Theme.PANEL_MIN_H)
    local resizeActive = false
    local hubToggle, endResize
    local inst
    refs.screenGui = Instance.new("ScreenGui")
    refs.screenGui.Name = "ExodusUISystem"
    refs.screenGui.Enabled = false
    refs.screenGui.DisplayOrder = Theme.DISPLAY_ORDER
    refs.screenGui.ResetOnSpawn = false
    refs.screenGui.IgnoreGuiInset = true
    refs.screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    refs.screenGui.Parent = playerGui
    buildScope.add(refs.screenGui)
    buildScope.add(State.mountLayer(buildScope, refs.screenGui, playerGui, Theme.SCREEN_LAYERS.window))

    local kitRef, validatingHub = nil, false
    local kit = Kit.create({
      validateShortcut = function(key, binding)
        if binding == nil or binding == Enum.KeyCode.Unknown then
          return true
        end
        if key == "HubToggleKey" then
          -- kit.validateShortcut already rejects bindings used by a
          -- registered shortcut before delegating here; re-check through
          -- the closure (guarded against recursion) when available.
          if kitRef and not validatingHub then
            validatingHub = true
            local ok, reason = kitRef.validateShortcut(key, binding)
            validatingHub = false
            return ok, reason
          end
          return true
        end
        if binding == hubBinding() then
          return false, "Atalho já usado: tecla do hub"
        end
        return true
      end,
      scope = buildScope,
      parent = refs.screenGui,
      api = api,
      state = state,
      desktop = desktop,
      inputMode = inputMode,
      reducedMotion = declarations.reducedMotion,
      notify = function(...)
        return notifySystem.toast(...)
      end,
      choices = api.choices,
      write = write,
      abilitiesEnabled = conditionsEnabled,
      onCapture = function(active)
        instance.keyCapture = active
      end,
      miniScale = api.miniScale or configSource("MiniUIScale", 1),
      miniLocked = api.miniLocked or configSource("MiniUILocked", false),
      miniAllowed = api.miniAllowed or configSource("MiniUIsAllowed", true),
      actionContext = function()
        return {
          desktop = desktop,
          setPrimaryActive = function(value)
            if instance.floating then
              instance.floating.setPrimaryActive(value)
            end
          end,
          showPrimary = function(value)
            if instance.floating then
              instance.floating.showPrimary(value)
            end
          end,
        }
      end,
    })
    instance.kit = kit
    kitRef = kit
    kit.setStates(api.states)
    inst = kit.instance
    local motion = kit.motion

    refs.responsiveScale = inst("UIScale", { Scale = 1 }, refs.screenGui)
    local compactColumns = viewport().X < 600
    local function updateResponsiveScale()
      if resizeActive then
        return
      end
      local size = viewport()
      if current == instance and presented and not closing and (size.X < 600) ~= compactColumns then
        rebuild()
        return
      end
      refs.responsiveScale.Scale = math.min(1, math.max(0.1, math.min((size.X - 20) / panelW, (size.Y - 20) / panelH)))
      local scale = refs.responsiveScale.Scale
      local objects = { refs.configPanel, refs.floatingButton }
      if instance.floating then
        for _, root in pairs(instance.floating.refs) do
          objects[#objects + 1] = root
        end
      end
      for _, object in ipairs(objects) do
        if object and object.Parent and object.Visible and not allowOffscreen() then
          local pos, dimensions = object.AbsolutePosition, object.AbsoluteSize
          if object == refs.configPanel or object == refs.floatingButton or pos.X + dimensions.X > 0 then
            local x = math.clamp(pos.X, 0, math.max(0, size.X - dimensions.X))
            local y = math.clamp(pos.Y, 0, math.max(0, size.Y - dimensions.Y))
            if x ~= pos.X or y ~= pos.Y then
              object.Position = UDim2.fromOffset(x / scale, y / scale)
            end
          end
        end
      end
    end
    instance.updateResponsiveScale = updateResponsiveScale
    local cameraConnection
    local function bindCamera()
      if cameraConnection then
        buildScope.remove(cameraConnection)
      end
      local camera = workspace.CurrentCamera
      cameraConnection = camera and buildScope.connect(camera:GetPropertyChangedSignal("ViewportSize"), updateResponsiveScale) or nil
      updateResponsiveScale()
    end
    buildScope.connect(workspace:GetPropertyChangedSignal("CurrentCamera"), bindCamera)
    bindCamera()

    -- Pointer drag for panel/button. kit.makeDraggable always clamps to the
    -- viewport; this one honors AllowOffscreenUI (partial/total offscreen).
    local function makeDrag(handles, target, opts)
      handles = typeof(handles) == "Instance" and { handles } or handles
      local dragState, wasDragged, dragInput = "Idle", false, nil
      local startInput, startAbs = Vector2.zero, Vector2.zero
      for _, handle in ipairs(handles) do
        buildScope.connect(handle.InputBegan, function(input)
          if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
          end
          if dragState ~= "Idle" or not kit.isVisible(handle) or (opts.canDrag and not opts.canDrag(input)) then
            return
          end
          dragState, wasDragged, dragInput = "Pressed", false, input
          startInput, startAbs = input.Position, target.AbsolutePosition
        end)
      end
      buildScope.connect(UIS.InputChanged, function(input)
        if dragState == "Idle" or not dragInput then
          return
        end
        local isMouse = dragInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement
        local isTouch = dragInput.UserInputType == Enum.UserInputType.Touch and input == dragInput
        if not isMouse and not isTouch then
          return
        end
        if opts.canDrag and not opts.canDrag(input) then
          dragState, dragInput = "Idle", nil
          return
        end
        local dx, dy = input.Position.X - startInput.X, input.Position.Y - startInput.Y
        if dragState == "Pressed" and dx * dx + dy * dy >= Theme.DRAG_THRESHOLD_SQ then
          dragState, wasDragged = "Dragging", true
        end
        if dragState == "Dragging" then
          local scale = math.max(refs.responsiveScale.Scale, 0.01)
          local pos = Vector2.new(startAbs.X + dx, startAbs.Y + dy)
          if not allowOffscreen() then
            local vp, sz = viewport(), target.AbsoluteSize
            pos = Vector2.new(math.clamp(pos.X, 0, math.max(0, vp.X - sz.X)), math.clamp(pos.Y, 0, math.max(0, vp.Y - sz.Y)))
          end
          target.Position = UDim2.fromOffset(pos.X / scale, pos.Y / scale)
          if opts.onDragMove then
            opts.onDragMove()
          end
        end
      end)
      local function release()
        if dragState == "Idle" then
          return
        end
        dragState, dragInput = "Idle", nil
        if wasDragged and opts.onDragEnd then
          opts.onDragEnd()
        end
        buildScope.defer(function()
          if dragState == "Idle" then
            wasDragged = false
          end
        end)
      end
      buildScope.connect(UIS.InputEnded, function(input)
        if input == dragInput then
          release()
        end
      end)
      buildScope.connect(UIS.WindowFocusReleased, release)
      buildScope.add(function()
        dragState, dragInput, wasDragged = "Idle", nil, false
      end)
      return function()
        return dragState == "Dragging" or wasDragged
      end
    end

    -- Floating button + panel ---------------------------------------------
    -- Saved positions (hub config): panel and floating button restore
    -- where they were left, clamped into the current viewport so a
    -- resolution change never loses them offscreen.
    local function btnPos()
      local x, y = state.get("BtnX"), state.get("BtnY")
      if type(x) == "number" and type(y) == "number" then
        local view = viewport()
        return UDim2.new(0, math.clamp(x, 0, math.max(0, view.X - Theme.BTN_SIZE)), 0, math.clamp(y, 0, math.max(0, view.Y - Theme.BTN_SIZE)))
      end
      return UDim2.new(1, -70, 0.5, -28)
    end
    local function panelPos()
      local x, y = state.get("PanelX"), state.get("PanelY")
      if type(x) == "number" and type(y) == "number" then
        local view = viewport()
        return UDim2.new(0, math.clamp(x, 0, math.max(0, view.X - panelW)), 0, math.clamp(y, 0, math.max(0, view.Y - panelH)))
      end
      return UDim2.new(0.5, -panelW / 2, 0.5, -panelH / 2)
    end

    local particles = {}
    local refreshParticles -- forward: setPanel calls it, defined with the layer below
    -- Particles read as 3D depth: depth 0 (far) .. 1 (near) drives size,
    -- opacity and speed together, all drifting up with a slight coherent
    -- lean. Slow, with real presence once the field fades in.
    local function spawnParticle(startY)
      if not refs.particleLayer or not refs.particleLayer.Parent then
        return
      end
      local depth = math.random() ^ 1.4
      local size = 2 + depth * 4
      local dot = inst("Frame", {
        Size = UDim2.new(0, size, 0, size),
        Position = UDim2.new(math.random(), 0, startY or 1, 0),
        BackgroundColor3 = Theme.PARTICLE_COLORS[math.random(1, #Theme.PARTICLE_COLORS)],
        BackgroundTransparency = 0.55 - depth * 0.45,
        ZIndex = 4,
      }, refs.particleLayer)
      kit.corner(dot, 999, true)
      local duration = (16 - depth * 7 + math.random() * 2) * ((startY or 1) + 0.1) / 1.1
      local endX = math.clamp(dot.Position.X.Scale + 0.03 + depth * 0.07 + (math.random() - 0.5) * 0.03, 0, 1)
      local travel
      travel = motion.play(dot, duration, { Position = UDim2.new(endX, 0, -0.1, 0), BackgroundTransparency = 1 }, function()
        particles[travel] = nil
        dot:Destroy()
      end)
      if not travel then
        dot:Destroy()
        return
      end
      particles[travel] = true
    end

    local panelTween, btnTween, hubCascade, buttonRestPos
    local function cancelHubCascade()
      if hubCascade then
        hubCascade.cancel()
        hubCascade = nil
      end
    end
    -- Panel open/close are exact mirrors: same size/transparency path in
    -- reverse, no offset in only one direction. Interrupting mid-flight
    -- reverses from the current state along the same path.
    local function setPanel(open)
      if closing or instance.initializing or not refs.configPanel.Parent or not refs.floatingButton.Parent then
        return false
      end
      if endResize then
        endResize(true)
      end
      cancelHubCascade()
      instance.panelOpen = open
      motion.cancel(panelTween)
      motion.cancel(btnTween)
      kit.dismiss()
      if instance.pages then
        instance.pages.suspend()
      end
      if open then
        if not refs.configPanel.Visible then
          refs.configPanel.GroupTransparency = 1
          refs.configPanel.Size = UDim2.fromOffset(panelW * 0.97, panelH * 0.97)
        end
        refs.configPanel.Visible = true
        updateResponsiveScale()
        panelTween = motion.group(refs.configPanel, "panel", { Size = UDim2.fromOffset(panelW, panelH), GroupTransparency = 0 })
        btnTween = motion.play(refs.floatingButton, "control", {
          BackgroundTransparency = 0.6,
          TextTransparency = 0.6,
          Size = UDim2.fromOffset(44, 44),
        })
        if refs.floatingIcon then
          motion.play(refs.floatingIcon, "control", { ImageTransparency = 0.6 })
        end
        if refs.floatingOutline then
          motion.play(refs.floatingOutline, "control", { Transparency = 0.6 })
        end
      else
        local done = false
        panelTween = motion.group(refs.configPanel, "panel", { Size = UDim2.fromOffset(panelW * 0.97, panelH * 0.97), GroupTransparency = 1 }, function()
          if not done and not instance.panelOpen then
            done = true
            refs.configPanel.Visible = false
            refs.configPanel.Size = UDim2.fromOffset(panelW, panelH)
            refs.configPanel.GroupTransparency = 0
          end
        end)
        btnTween = motion.play(refs.floatingButton, "control", {
          BackgroundTransparency = Theme.GLASS.outside,
          TextTransparency = 0,
          Size = UDim2.fromOffset(Theme.BTN_SIZE, Theme.BTN_SIZE),
        })
        if refs.floatingIcon then
          motion.play(refs.floatingIcon, "control", { ImageTransparency = 0 })
        end
        if refs.floatingOutline then
          motion.play(refs.floatingOutline, "control", { Transparency = 0.25 })
        end
      end
      if refreshParticles then
        refreshParticles()
      end
      return true
    end
    local function togglePanel()
      if not closing and not instance.initializing and not hubHidden then
        setPanel(not instance.panelOpen)
      end
    end
    instance.toggle = togglePanel

    refs.floatingButton = inst("TextButton", {
      Name = "ExodusFloatingButton",
      Visible = false,
      Size = UDim2.fromOffset(Theme.BTN_SIZE * 0.7, Theme.BTN_SIZE * 0.7),
      Position = btnPos(),
      -- Transparent glass over the game, like the notification; the
      -- logo on top stays fully legible.
      BackgroundColor3 = C.bg,
      BackgroundTransparency = 1,
      Text = "",
      TextColor3 = C.text,
      TextTransparency = 1,
      TextSize = 26,
      Font = Theme.FONT.strong,
      Active = true,
      ZIndex = 10,
    }, refs.screenGui)
    kit.corner(refs.floatingButton, 999)
    -- Starts fully transparent for the entrance fade, so kit.corner
    -- skips the outline; add the universal one explicitly, hidden
    -- until the fade brings it in with everything else.
    refs.floatingOutline = kit.outline(refs.floatingButton, 1)
    local btnDragging = makeDrag(refs.floatingButton, refs.floatingButton, {
      onDragEnd = function()
        buttonRestPos = refs.floatingButton.Position
        write("BtnX", refs.floatingButton.Position.X.Offset)
        write("BtnY", refs.floatingButton.Position.Y.Offset)
      end,
      canDrag = function()
        return not closing and not hubHidden
      end,
    })
    buildScope.connect(refs.floatingButton.Activated, function()
      if not btnDragging() then
        togglePanel()
      end
    end)

    refs.configPanel = inst("CanvasGroup", {
      Name = "ExodusPanel",
      Active = true,
      Size = UDim2.fromOffset(panelW, panelH),
      Position = panelPos(),
      BackgroundColor3 = C.bg,
      -- The panel is solid base color, as it always was; only the
      -- owner's MenuTransparency slider (default 0) thins it.
      BackgroundTransparency = math.clamp(tonumber(state.get("MenuTransparency")) or Theme.PANEL_TRANSPARENCY, 0, 0.6),
      GroupTransparency = 0,
      Visible = false,
      ZIndex = Theme.LAYERS.panel,
      ClipsDescendants = true,
    }, refs.screenGui)
    kit.corner(refs.configPanel, 16)
    refs.panelOutline = kit.outline(refs.configPanel)
    refs.particleLayer = inst("CanvasGroup", {
      Name = "ParticleLayer",
      Size = UDim2.new(1, 0, 1, 0),
      BackgroundTransparency = 1,
      GroupTransparency = 1,
      ZIndex = 4,
      ClipsDescendants = true,
    }, refs.configPanel)
    local particleScope
    refreshParticles = function()
      local visible = refs.configPanel.Visible and refs.screenGui.Enabled and not closing
      if visible == (particleScope ~= nil) then
        return
      end
      if particleScope then
        particleScope.destroy()
        particleScope = nil
      end
      if not visible then
        -- Closing resets the field: particles vanish with the panel and
        -- the next opening starts empty again.
        for tween in pairs(particles) do
          tween:Cancel()
        end
        table.clear(particles)
        for _, dot in ipairs(refs.particleLayer:GetChildren()) do
          dot:Destroy()
        end
        refs.particleLayer.GroupTransparency = 1
        return
      end
      local owner = buildScope.child()
      particleScope = owner
      -- Particles only appear after the UI has been open a while: wait,
      -- then fade the whole field in gradually.
      owner.delay(2.5, function()
        motion.group(refs.particleLayer, 3, { GroupTransparency = 0 })
        local function effectsOn()
          local enabled = declarations.effectsEnabled
          return enabled == nil or enabled == true or type(enabled) == "function" and enabled(api)
        end
        -- Seed the field across the panel so it has presence as it
        -- fades in, instead of only creeping up from the bottom edge.
        if effectsOn() then
          for _ = 1, 16 do
            spawnParticle(math.random())
          end
        end
        local function emit()
          if effectsOn() then
            spawnParticle()
          end
          owner.delay(0.4 + math.random() * 0.35, emit)
        end
        emit()
      end)
    end
    buildScope.connect(refs.configPanel:GetPropertyChangedSignal("Visible"), refreshParticles)
    buildScope.connect(refs.screenGui:GetPropertyChangedSignal("Enabled"), refreshParticles)
    refreshParticles()
    buildScope.add(function()
      table.clear(particles)
    end)

    refs.titleBar = inst("Frame", { Size = UDim2.new(1, 0, 0, Theme.TITLE_H), BackgroundColor3 = C.header, Active = true, ZIndex = 6 }, refs.configPanel)
    -- No outline on the nav band: the panel already outlines the
    -- top/sides, and a band outline would draw a line under the nav.
    kit.corner(refs.titleBar, 16, true)
    local header = Header.create(kit, refs.titleBar, brand, buildScope)
    header.setWidth(panelW)
    instance.header = header
    local dragHandles = { header.title }
    local edge = Theme.DRAG_EDGE
    for _, border in ipairs({
      { "Top", UDim2.new(), UDim2.new(1, 0, 0, edge) },
      { "Bottom", UDim2.new(0, 0, 1, -edge), UDim2.new(1, 0, 0, edge) },
      { "Left", UDim2.fromOffset(0, edge), UDim2.new(0, edge, 1, -edge * 2) },
      { "Right", UDim2.new(1, -edge, 0, edge), UDim2.new(0, edge, 1, -edge * 2) },
    }) do
      dragHandles[#dragHandles + 1] = inst("Frame", {
        Name = "PanelDrag" .. border[1],
        Position = border[2],
        Size = border[3],
        BackgroundTransparency = 1,
        Active = true,
        Selectable = false,
        ZIndex = 20,
      }, refs.configPanel)
    end
    makeDrag(dragHandles, refs.configPanel, {
      onDragEnd = function()
        state.setPatch({ PanelX = refs.configPanel.Position.X.Offset, PanelY = refs.configPanel.Position.Y.Offset })
      end,
      canDrag = function()
        return instance.panelOpen and not closing and not hubHidden and not kit.suspended and not resizeActive
      end,
    })

    -- Windows-style edge/corner resize. The pointer must move past a small
    -- threshold or hold briefly before the resize captures it, so plain
    -- clicks and title drags are untouched. Size persists only at the end.
    local resize = nil
    local function canResize()
      return instance.panelOpen
        and not closing
        and not instance.initializing
        and not hubHidden
        and not kit.suspended
        and not kit.modal
        and refs.screenGui.Enabled
    end
    endResize = function(persist)
      if not resize then
        return
      end
      local captured = resize.captured and resize.changed
      if resize.holdThread then
        buildScope.remove(resize.holdThread)
      end
      resize, resizeActive = nil, false
      if captured and persist then
        state.setPatch({
          PanelWidth = panelW,
          PanelHeight = panelH,
          PanelX = refs.configPanel.Position.X.Offset,
          PanelY = refs.configPanel.Position.Y.Offset,
        })
        updateResponsiveScale()
      end
    end
    local function applyResize(input)
      local scale = math.max(refs.responsiveScale.Scale, 0.01)
      local vp = viewport()
      local dx = (input.Position.X - resize.startInput.X) / scale
      local dy = (input.Position.Y - resize.startInput.Y) / scale
      local maxW = math.max(Theme.PANEL_MIN_W, math.floor((vp.X - 20) / scale))
      local maxH = math.max(Theme.PANEL_MIN_H, math.floor((vp.Y - 20) / scale))
      local newW = math.clamp(resize.startW + resize.dirX * dx, Theme.PANEL_MIN_W, maxW)
      local newH = math.clamp(resize.startH + resize.dirY * dy, Theme.PANEL_MIN_H, maxH)
      local posX, posY = resize.startPos.X, resize.startPos.Y
      if resize.dirX == -1 then
        posX = resize.startPos.X + (resize.startW - newW)
      end
      if resize.dirY == -1 then
        posY = resize.startPos.Y + (resize.startH - newH)
      end
      if not allowOffscreen() then
        local limitX, limitY = vp.X / scale, vp.Y / scale
        posX = math.clamp(posX, 0, math.max(0, limitX - newW))
        posY = math.clamp(posY, 0, math.max(0, limitY - newH))
        if resize.dirX == -1 then
          newW = math.max(Theme.PANEL_MIN_W, resize.startPos.X + resize.startW - posX)
        end
        if resize.dirY == -1 then
          newH = math.max(Theme.PANEL_MIN_H, resize.startPos.Y + resize.startH - posY)
        end
      end
      newW, newH = math.floor(newW + 0.5), math.floor(newH + 0.5)
      posX, posY = math.floor(posX + 0.5), math.floor(posY + 0.5)
      if newW == panelW and newH == panelH and posX == refs.configPanel.Position.X.Offset and posY == refs.configPanel.Position.Y.Offset then
        return
      end
      panelW, panelH = newW, newH
      resize.changed = true
      refs.configPanel.Size = UDim2.fromOffset(panelW, panelH)
      refs.configPanel.Position = UDim2.fromOffset(posX, posY)
      header.setWidth(panelW)
      if instance.pages then
        instance.pages.resize(panelW, panelH)
      end
    end
    local function captureResize()
      if not resize or resize.captured then
        return
      end
      resize.captured, resizeActive = true, true
      motion.cancel(panelTween)
      refs.configPanel.GroupTransparency = 0
      refs.panelOutline.Transparency = 0.25
      kit.dismiss()
    end
    local corner = Theme.RESIZE_CORNER
    local resizeEdge = Theme.RESIZE_EDGE
    for _, spec in ipairs({
      { "Top", 0, -1, UDim2.fromOffset(corner, 0), UDim2.new(1, -corner * 2, 0, resizeEdge) },
      { "Bottom", 0, 1, UDim2.new(0, corner, 1, -resizeEdge), UDim2.new(1, -corner * 2, 0, resizeEdge) },
      { "Left", -1, 0, UDim2.fromOffset(0, corner), UDim2.new(0, resizeEdge, 1, -corner * 2) },
      { "Right", 1, 0, UDim2.new(1, -resizeEdge, 0, corner), UDim2.new(0, resizeEdge, 1, -corner * 2) },
      { "TopLeft", -1, -1, UDim2.new(), UDim2.fromOffset(corner, corner) },
      { "TopRight", 1, -1, UDim2.new(1, -corner, 0, 0), UDim2.fromOffset(corner, corner) },
      { "BottomLeft", -1, 1, UDim2.new(0, 0, 1, -corner), UDim2.fromOffset(corner, corner) },
      { "BottomRight", 1, 1, UDim2.new(1, -corner, 1, -corner), UDim2.fromOffset(corner, corner) },
    }) do
      local handle = inst("Frame", {
        Name = "PanelResize" .. spec[1],
        Position = spec[4],
        Size = spec[5],
        BackgroundTransparency = 1,
        Active = true,
        Selectable = false,
        ZIndex = 21,
      }, refs.configPanel)
      local dirX, dirY = spec[2], spec[3]
      buildScope.connect(handle.InputBegan, function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
          return
        end
        if resize or not canResize() then
          return
        end
        local scale = math.max(refs.responsiveScale.Scale, 0.01)
        local abs = refs.configPanel.AbsolutePosition
        resize = {
          input = input,
          dirX = dirX,
          dirY = dirY,
          startInput = input.Position,
          startW = panelW,
          startH = panelH,
          startPos = Vector2.new(abs.X / scale, abs.Y / scale),
          captured = false,
        }
        resize.holdThread = buildScope.delay(Theme.RESIZE_HOLD, function()
          if resize and resize.input == input and canResize() then
            captureResize()
          end
        end)
      end)
    end
    buildScope.connect(UIS.InputChanged, function(input)
      if not resize then
        return
      end
      local isMouse = resize.input.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement
      local isTouch = resize.input.UserInputType == Enum.UserInputType.Touch and input == resize.input
      if not isMouse and not isTouch then
        return
      end
      if not canResize() then
        endResize(true)
        return
      end
      if not resize.captured then
        local dx, dy = input.Position.X - resize.startInput.X, input.Position.Y - resize.startInput.Y
        if dx * dx + dy * dy < Theme.RESIZE_THRESHOLD * Theme.RESIZE_THRESHOLD then
          return
        end
        captureResize()
      end
      applyResize(input)
    end)
    buildScope.connect(UIS.InputEnded, function(input)
      if resize and input == resize.input then
        endResize(true)
      end
    end)
    buildScope.connect(UIS.WindowFocusReleased, function()
      endResize(true)
    end)

    local function headerButton(name, layoutOrder, icon)
      local item = inst("TextButton", {
        Name = name,
        Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = C.btnDark,
        BackgroundTransparency = Theme.GLASS.raised,
        Text = "",
        ZIndex = 9,
        LayoutOrder = layoutOrder,
      }, header.buttons)
      kit.corner(item, 8)
      if icon then
        kit.icon(item, icon)
      end
      kit.feedback(buildScope, item, function(active, pressed)
        motion.play(item, "feedback", { BackgroundColor3 = active and C.cardHover or C.btnDark })
      end)
      return item
    end
    local minimize = headerButton("MinimizePanel", 4, "minimize")
    buildScope.connect(minimize.Activated, function()
      if instance.panelOpen then
        togglePanel()
      end
    end)
    local pageButtons = {}
    for index, definition in ipairs(declarations.headerButtons or {}) do
      local item = headerButton("Header_" .. tostring(definition.id or index), index, definition.icon)
      buildScope.connect(item.Activated, function()
        if definition.page then
          instance.pages.toggle(definition.page)
        elseif definition.onClick then
          definition.onClick(api)
        elseif definition.action then
          local callback = kit.resolveCallback(definition, "onClick")
          if callback then
            callback(api)
          end
        end
      end)
      pageButtons[#pageButtons + 1] = { button = item, page = definition.page }
    end

    local kill = inst("TextButton", {
      Name = "CloseWindow",
      Size = UDim2.new(0, 96, 0, 24),
      Position = UDim2.new(1, -Theme.PAD - 96, 1, -Theme.PAD - 24),
      BackgroundColor3 = C.redDark,
      Text = Locale.translate(declarations.closeText or "Fechar"),
      TextColor3 = C.text,
      TextSize = 12,
      Font = Theme.FONT.strong,
      ZIndex = 7,
    }, refs.configPanel)
    kit.corner(kill, 8)
    buildScope.connect(kill.Activated, function()
      if api.onClose then
        api.onClose()
      else
        handle.closeAnimated(function()
          handle.destroy()
        end)
      end
    end)
    local reload = inst("TextButton", {
      Name = "ReloadWindow",
      Size = UDim2.new(0, 96, 0, 24),
      Position = UDim2.new(1, -Theme.PAD - 198, 1, -Theme.PAD - 24),
      BackgroundColor3 = C.btnBlue,
      Text = Locale.translate("Reiniciar"),
      TextColor3 = C.text,
      TextSize = 12,
      Font = Theme.FONT.strong,
      ZIndex = 7,
      Visible = type(api.onReload) == "function",
    }, refs.configPanel)
    kit.corner(reload, 8)
    buildScope.connect(reload.Activated, function()
      if api.onReload then
        local ok, reason = api.onReload(function(message)
          warn("[Exodus Reload] " .. tostring(message))
        end)
        if ok == false and reason then
          notifySystem.toast(tostring(reason), true)
        end
      end
    end)

    local previous = inst("TextButton", {
      Name = "PreviousPage",
      Size = UDim2.new(0, 30, 0, 24),
      Position = UDim2.new(0, Theme.PAD, 1, -Theme.PAD - 24),
      BackgroundColor3 = C.btnDark,
      Text = "",
      ZIndex = 7,
    }, refs.configPanel)
    local pageLabel = inst("TextLabel", {
      Name = "PageLabel",
      Size = UDim2.new(0, 82, 0, 24),
      Position = UDim2.new(0, Theme.PAD + 32, 1, -Theme.PAD - 24),
      BackgroundTransparency = 1,
      Text = "",
      TextColor3 = C.text,
      TextTransparency = 0,
      TextSize = 10,
      Font = Theme.FONT.strong,
      ZIndex = 7,
    }, refs.configPanel)
    local nextPage = inst("TextButton", {
      Name = "NextPage",
      Size = UDim2.new(0, 30, 0, 24),
      Position = UDim2.new(0, Theme.PAD + 116, 1, -Theme.PAD - 24),
      BackgroundColor3 = C.btnDark,
      Text = "",
      ZIndex = 7,
    }, refs.configPanel)
    kit.corner(previous, 8)
    kit.corner(nextPage, 8)
    local previousIcon = kit.icon(previous, "chevron", { Rotation = 90 })
    local nextIcon = kit.icon(nextPage, "chevron", { Rotation = -90 })
    local navRevision = 0
    local function updateNavigation(navState)
      navRevision += 1
      local revision = navRevision
      local label = navState.utility and navState.title or tostring(navState.index) .. "/" .. tostring(navState.count) .. " " .. navState.title
      if pageLabel.Text ~= label then
        local first = pageLabel.Text == ""
        pageLabel.Text = label
        if not first then
          pageLabel.TextTransparency = 0.6
          motion.play(pageLabel, "feedback", { TextTransparency = 0 })
        end
      end
      local navVisible = not navState.utility
      for _, navButton in ipairs({ previous, nextPage }) do
        if navVisible then
          navButton.Visible = true
        end
        motion.play(navButton, "feedback", { BackgroundTransparency = navVisible and Theme.GLASS.raised or 1 }, function()
          if navRevision == revision and not navVisible then
            navButton.Visible = false
          end
        end)
      end
      previous.Active = navState.index ~= nil and navState.index > 1
      previous.Selectable = previous.Active
      nextPage.Active = navState.index ~= nil and navState.index < navState.count
      nextPage.Selectable = nextPage.Active
      motion.fade(previousIcon, "feedback", navVisible and (previous.Active and 0 or 0.7) or 1)
      motion.fade(nextIcon, "feedback", navVisible and (nextPage.Active and 0 or 0.7) or 1)
      for _, entry in ipairs(pageButtons) do
        motion.play(entry.button, "feedback", {
          BackgroundColor3 = navState.id == entry.page and C.cardHover or C.btnDark,
          BackgroundTransparency = navState.id == entry.page and Theme.GLASS.hover or Theme.GLASS.raised,
        })
      end
    end
    buildScope.connect(previous.Activated, function()
      instance.pages.step(-1)
    end)
    buildScope.connect(nextPage.Activated, function()
      instance.pages.step(1)
    end)

    -- Pages + floating ------------------------------------------------------
    local pageDefs = Locale.localize(declarations.pages or {})
    if #pageDefs == 0 then
      pageDefs = { { id = "__empty", title = "", columns = 1, sections = {} } }
    end
    instance.pages = Pages.create(kit, refs.configPanel, pageDefs, {
      api = api,
      desktop = desktop,
      touchEnabled = UIS.TouchEnabled == true,
      capabilities = api.capabilities or {},
      compactColumns = compactColumns,
      panelWidth = panelW,
      panelHeight = panelH,
      tree = declarations.tree,
      yieldWork = api.yieldWork,
      abilitiesEnabled = conditionsEnabled,
      onNavigate = updateNavigation,
      onError = function(name, reason, title)
        state.recordError("UI." .. tostring(name), reason)
        notifySystem.toast("Falha ao carregar " .. tostring(title) .. ".", true)
      end,
    })
    instance.pages.resize(panelW, panelH)
    instance.floating = Floating.create({
      kit = kit,
      api = api,
      state = state,
      scope = buildScope,
      screenGui = refs.screenGui,
      playerGui = playerGui,
      responsiveScale = refs.responsiveScale,
      viewport = viewport,
      desktop = function()
        return desktop
      end,
      initializing = function()
        return instance.initializing
      end,
      minis = declarations.minis or declarations.miniBalls or {},
      miniOccluder = declarations.miniOccluder,
      inputDefinition = inputDefinition,
      availability = function(name)
        return availability(name) == true
      end,
      visibility = api.visibility,
      write = write,
      notify = function(message, important)
        return notifySystem.toast(message, important)
      end,
    })
    updateResponsiveScale()

    -- Information overlay + readout details --------------------------------
    if declarations.readouts and #declarations.readouts > 0 then
      local gui = inst("ScreenGui", {
        Name = "ExodusInformationOverlay",
        DisplayOrder = Theme.DISPLAY_ORDER,
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Global,
      }, playerGui)
      buildScope.add(gui)
      buildScope.add(State.mountLayer(buildScope, gui, playerGui, Theme.SCREEN_LAYERS.information))
      refs.informationGui = gui
      local entries = {}
      for _, definition in ipairs(declarations.readouts) do
        local label = inst("TextLabel", {
          Name = definition.id,
          Size = UDim2.fromOffset(1, 1),
          AnchorPoint = definition.anchor,
          Position = definition.position,
          -- Information overlay sits outside the menu: opaque.
          BackgroundColor3 = Theme.opaqueSurface(C.surface),
          Text = "",
          TextColor3 = C.text,
          TextSize = 14,
          Font = Theme.FONT.label,
          TextXAlignment = Enum.TextXAlignment.Left,
          TextYAlignment = Enum.TextYAlignment.Top,
          TextTransparency = 1,
          BackgroundTransparency = 1,
          Visible = false,
          ZIndex = 100,
        }, gui)
        kit.corner(label, 8)
        inst("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5) }, label)
        entries[#entries + 1] = { label = label, definition = definition, shown = false, revision = 0 }
      end
      local function refreshReadouts()
        for _, entry in ipairs(entries) do
          local label, definition = entry.label, entry.definition
          local text = ""
          if state.get(definition.key) == true then
            local ok, value = pcall(definition.read, api)
            if ok then
              text = tostring(value or "")
              entry.failed = false
            elseif not entry.failed then
              state.recordError("Readout." .. definition.id, value)
              entry.failed = true
            end
          end
          if label.Text ~= text and text ~= "" then
            label.Text = text
            local bounds = TextService:GetTextSize(text, label.TextSize, label.Font, Vector2.new(1000, 1000))
            label.Size = UDim2.fromOffset(math.ceil(bounds.X) + 16, math.ceil(bounds.Y) + 10)
          end
          local shown = text ~= "" and not closing and not hubHidden
          if entry.shown ~= shown then
            entry.shown = shown
            entry.revision += 1
            local revision = entry.revision
            if shown then
              label.Visible = true
            end
            motion.play(label, "control", { TextTransparency = shown and 0 or 1, BackgroundTransparency = shown and 0 or 1 }, function()
              if revision == entry.revision and label.Parent then
                label.Visible = shown
              end
            end)
          end
        end
      end
      State.every(buildScope, 0.05, function()
        if not closing then
          refreshReadouts()
        end
      end)
      buildScope.add(state.observe(refreshReadouts))
      refreshReadouts()
      instance.refreshReadouts = refreshReadouts
    end
    if declarations.information and declarations.information.snapshot then
      local previous, reported, snapshotFailure = {}, {}, nil
      local function refreshDetails()
        local ok, values = pcall(declarations.information.snapshot, api)
        if not ok or type(values) ~= "table" then
          local reason = ok and ("Expected a table from information.snapshot, got " .. type(values)) or tostring(values)
          if snapshotFailure ~= reason then
            snapshotFailure = reason
            state.recordError("UI.Information", reason)
          end
          return
        end
        snapshotFailure = nil
        local changed = false
        local function render(key, value)
          if (previous[key] ~= value or reported[key]) and instance.pages.getReadout(key) then
            local rendered, reason = pcall(instance.pages.setReadout, key, value)
            if not rendered and not reported[key] then
              warn("[Exodus Readout] " .. tostring(reason))
            end
            reported[key] = not rendered
            changed = changed or rendered
          end
        end
        for key, value in pairs(values) do
          render(key, value)
        end
        for key in pairs(previous) do
          if values[key] == nil then
            render(key, nil)
          end
        end
        previous = table.clone(values)
        if changed then
          instance.pages.refresh()
        end
      end
      refreshDetails()
      State.every(buildScope, 0.5, function()
        if instance.panelOpen then
          refreshDetails()
        end
      end)
    end

    -- Input: shortcuts, primary hold, gamepad navigation -------------------
    local primary = inputDefinition.primary
    local function controlFn(name)
      if type(name) == "function" then
        return name
      end
      return name and api.controls and api.controls[name]
    end
    local function writePrimary(value)
      local writeFn = primary and controlFn(primary.write)
      if writeFn then
        writeFn(api, value)
      end
    end
    local function readPrimary()
      local readFn = primary and controlFn(primary.read)
      return readFn and readFn(api) == true or false
    end
    instance.readPrimary = readPrimary
    local function inputBinding(input)
      if input.UserInputType == Enum.UserInputType.Keyboard or input.UserInputType.Name:match("^Gamepad") then
        return input.KeyCode
      end
      if
        input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.MouseButton2
        or input.UserInputType == Enum.UserInputType.MouseButton3
      then
        return input.UserInputType
      end
      return nil
    end
    local function isKey(input, binding)
      return input and binding and Kit.keyBinding(binding) ~= Enum.KeyCode.Unknown and inputBinding(input) == Kit.keyBinding(binding)
    end
    buildScope.connect(UIS.InputBegan, function(input, gameProcessed)
      local gamepad = input.UserInputType.Name:match("^Gamepad") ~= nil
      local binding = inputBinding(input)
      local hubKey = binding ~= nil and binding ~= Enum.KeyCode.Unknown and binding == hubBinding()
      local mouseBinding = binding == Enum.UserInputType.MouseButton1
        or binding == Enum.UserInputType.MouseButton2
        or binding == Enum.UserInputType.MouseButton3
      if
        (hubKey or input.KeyCode == Enum.KeyCode.ButtonSelect or input.KeyCode == Enum.KeyCode.Menu)
        and not closing
        and not instance.keyCapture
        and not kit.isCapturing(input)
        and not kit.suspended
        and not kit.modal
        and not UIS:GetFocusedTextBox()
        and not GuiService.MenuIsOpen
        and not (hubKey and mouseBinding and gameProcessed)
      then
        hubToggle()
        return
      end
      if instance.panelOpen and gamepad and not instance.keyCapture then
        if input.KeyCode == Enum.KeyCode.ButtonB and not UIS:GetFocusedTextBox() and not kit.isCapturing(input) then
          if not kit.back() then
            togglePanel()
          end
        end
        return
      end
      if
        gameProcessed
        or kit.suspended
        or GuiService.MenuIsOpen
        or gamepad and GuiService.SelectedObject ~= nil
        or instance.keyCapture
        or kit.isCapturing(input)
        or UIS:GetFocusedTextBox()
        or (not desktop and not gamepad)
        or not inputBinding(input)
        or closing
      then
        return
      end
      for _, reserved in ipairs(inputDefinition.reserved or {}) do
        if state.get(reserved.enabledKey) == true and isKey(input, state.get(reserved.bindingKey)) then
          return
        end
      end
      if kit.triggerShortcut(inputBinding(input), true) then
        return
      elseif primary and isKey(input, state.get(primary.bindingKey)) then
        if state.get(primary.modeKey) == "Hold" then
          if not instance.manualHoldInput then
            instance.manualHoldInput = input
            writePrimary(true)
          end
        else
          writePrimary(not readPrimary())
        end
      else
        kit.triggerShortcut(inputBinding(input))
      end
    end)
    local function releaseHeld()
      if instance.manualHoldInput then
        instance.manualHoldInput = nil
        writePrimary(false)
      end
    end
    instance.releaseHeld = releaseHeld
    buildScope.connect(UIS.InputEnded, function(input)
      local held = instance.manualHoldInput
      if held and (held == input or (inputBinding(held) and inputBinding(held) == inputBinding(input))) then
        releaseHeld()
      end
    end)
    buildScope.connect(UIS.WindowFocusReleased, releaseHeld)
    buildScope.connect(UIS.GamepadDisconnected, releaseHeld)
    buildScope.add(releaseHeld)

    local previousSelection = GuiService.SelectedObject
    local function visibleIn(object)
      if not object or not object.Parent then
        return false
      end
      local root = kit.getFocusRoot() or refs.screenGui
      local ancestor = object
      while ancestor and ancestor ~= root do
        if ancestor:IsA("GuiObject") and not ancestor.Visible then
          return false
        end
        ancestor = ancestor.Parent
      end
      return ancestor == root
    end
    local savedNavigation = {}
    for _, property in ipairs({ "GuiNavigationEnabled", "AutoSelectGuiEnabled" }) do
      local ok, value = pcall(function()
        return GuiService[property]
      end)
      if ok then
        savedNavigation[property] = value
      end
    end
    local navigationOwned = false
    local function setNavigation(value)
      if value == navigationOwned then
        return
      end
      navigationOwned = value
      for property, previous in pairs(savedNavigation) do
        pcall(function()
          GuiService[property] = value and true or previous
        end)
      end
    end
    local controllerNavigation = inputMode == "gamepad"
    buildScope.connect(UIS.LastInputTypeChanged, function(kind)
      controllerNavigation = kind.Name:match("^Gamepad") ~= nil
    end)
    local function refreshFocus()
      local selected = GuiService.SelectedObject
      local navigating = instance.panelOpen
        and not closing
        and refs.screenGui.Enabled
        and controllerNavigation
        and not GuiService.MenuIsOpen
        and not UIS:GetFocusedTextBox()
      setNavigation(navigating)
      if navigating then
        if not visibleIn(selected) or not selected.Selectable or not selected.Active then
          local focusRoot = kit.getFocusRoot()
          local panel = focusRoot and focusRoot ~= refs.screenGui and focusRoot or refs.configPanel
          for _, item in ipairs(panel:GetDescendants()) do
            if (item:IsA("GuiButton") or item:IsA("TextBox")) and item.Selectable and item.Active and visibleIn(item) then
              GuiService.SelectedObject = item
              break
            end
          end
        end
      elseif selected and selected:IsDescendantOf(refs.screenGui) then
        GuiService.SelectedObject = nil
      end
    end
    State.every(buildScope, 0, refreshFocus)
    buildScope.add(function()
      setNavigation(false)
      local selected = GuiService.SelectedObject
      if selected and selected:IsDescendantOf(refs.screenGui) then
        GuiService.SelectedObject = previousSelection and previousSelection.Parent and previousSelection or nil
      end
    end)

    -- Sync on config / external state ---------------------------------------
    buildScope.add(state.observe(function(changes)
      if not hubHidden then
        instance.floating.sync()
      end
      kit.refreshStates()
      local manual = readPrimary()
      if instance.primaryActive ~= manual then
        instance.primaryActive = manual
      end
      if changes and (changes.PanelWidth ~= nil or changes.PanelHeight ~= nil) and not resizeActive then
        local nextW = panelDimension("PanelWidth", Theme.PANEL_W, Theme.PANEL_MIN_W)
        local nextH = panelDimension("PanelHeight", Theme.PANEL_H, Theme.PANEL_MIN_H)
        if nextW ~= panelW or nextH ~= panelH then
          panelW, panelH = nextW, nextH
          motion.cancel(panelTween)
          refs.configPanel.Size = UDim2.fromOffset(panelW, panelH)
          if instance.panelOpen then
            refs.configPanel.GroupTransparency = 0
            refs.panelOutline.Transparency = 0.25
          end
          header.setWidth(panelW)
          instance.pages.resize(panelW, panelH)
          updateResponsiveScale()
        end
      end
      if changes and changes.AllowOffscreenUI == false then
        updateResponsiveScale()
      end
      if changes and changes.MenuTransparency ~= nil then
        motion.play(refs.configPanel, "feedback", {
          BackgroundTransparency = math.clamp(tonumber(changes.MenuTransparency) or Theme.PANEL_TRANSPARENCY, 0, 0.6),
        })
      end
    end))
    if api.onStateChanged then
      local disconnect = api.onStateChanged(function()
        if buildScope.alive then
          local manual = readPrimary()
          if instance.primaryActive ~= manual then
            instance.primaryActive = manual
            instance.floating.setPrimaryActive(manual)
          end
          kit.refreshStates()
        end
      end)
      if disconnect then
        buildScope.add(disconnect)
      end
    end

    -- Rebuild triggers: language, desktop forcing, input mode --------------
    buildScope.add(Locale.observe(function()
      if current == instance and presented then
        rebuild()
      end
    end))
    buildScope.add(state.observe(function(changes)
      if not changes or changes.InterfaceLanguage ~= nil then
        Locale.configure(state.get("InterfaceLanguage", "mixed"), catalogs)
      end
      if changes and changes.ForcePCUI ~= nil and current == instance and presented then
        rebuild()
      end
    end))
    if api.desktop and api.desktop.observe then
      buildScope.add(api.desktop.observe(function()
        if current == instance and presented then
          rebuild()
        end
      end))
    end
    local function updateInputMode()
      if not buildScope.alive or current ~= instance or not presented or instance.keyCapture then
        return
      end
      local nextMode = State.inputMode()
      if nextMode == instance.inputMode then
        return
      end
      local previousMode = instance.inputMode
      instance.inputMode = nextMode
      if (previousMode == "touch") ~= (nextMode == "touch") then
        rebuild()
      end
    end
    for _, property in ipairs({ "PreferredInput", "KeyboardEnabled", "MouseEnabled", "TouchEnabled", "GamepadEnabled" }) do
      local ok, signal = pcall(function()
        return UIS:GetPropertyChangedSignal(property)
      end)
      if ok and signal then
        buildScope.connect(signal, updateInputMode)
      end
    end
    buildScope.connect(UIS.LastInputTypeChanged, updateInputMode)

    -- Icon ------------------------------------------------------------------
    local floatingIcon = inst("ImageLabel", {
      Name = "HubIcon",
      AnchorPoint = Vector2.new(0.5, 0.5),
      Position = UDim2.fromScale(0.5, 0.5),
      Size = UDim2.fromScale(0.6, 0.6),
      BackgroundTransparency = 1,
      ImageColor3 = Theme.LOGO_TINT,
      ScaleType = Enum.ScaleType.Fit,
      Visible = false,
      ZIndex = 11,
    }, refs.floatingButton)
    refs.floatingIcon = floatingIcon
    local iconGeneration, iconPending = 0, false
    local function setIcon(image)
      if type(image) == "number" or type(image) == "string" and image:match("^%d+$") then
        image = "rbxassetid://" .. tostring(image)
      end
      if image == "" then
        image = nil
      end
      iconGeneration += 1
      iconPending = type(image) == "string" and image ~= ""
      local generation = iconGeneration
      -- The dark-blue filter is for the ghost logo only; a custom
      -- declared icon keeps its own colors.
      local tint = image ~= nil and image == kit.logo() and Theme.LOGO_TINT or Color3.new(1, 1, 1)
      local function apply(value)
        floatingIcon.Image, floatingIcon.Visible = value or "", value ~= nil
        floatingIcon.ImageColor3, header.icon.ImageColor3 = tint, tint
        floatingIcon.ImageTransparency = refs.floatingButton.TextTransparency
        refs.floatingButton.Text = ""
        header.setIcon(value)
      end
      apply(nil)
      if not iconPending then
        return
      end
      floatingIcon.Image, header.icon.Image = image, image
      local failed, ready = false, false
      local function success()
        if ready or failed or generation ~= iconGeneration or not buildScope.alive then
          return
        end
        ready, iconPending = true, false
        apply(image)
        if instance.initializing then
          header.icon.ImageTransparency = 0
          return
        end
        floatingIcon.ImageTransparency, header.icon.ImageTransparency = 1, 1
        motion.play(floatingIcon, "control", { ImageTransparency = refs.floatingButton.TextTransparency })
        motion.play(header.icon, "control", { ImageTransparency = 0 })
      end
      local function failure()
        if failed or generation ~= iconGeneration or not buildScope.alive then
          return
        end
        failed, iconPending = true, false
        apply(nil)
        state.recordError("UI.Icon", "Image failed to load: " .. image)
        notifySystem.toast("Ícone: não foi possível carregar a imagem.", true)
      end
      buildScope.defer(function()
        if generation ~= iconGeneration or not buildScope.alive then
          return
        end
        local ok = pcall(function()
          game:GetService("ContentProvider"):PreloadAsync({ floatingIcon, header.icon }, function(_, status)
            if status == Enum.AssetFetchStatus.Success then
              success()
            else
              failure()
            end
          end)
        end)
        if not ok then
          failure()
        elseif floatingIcon.IsLoaded then
          success()
        end
      end)
      buildScope.delay(8, function()
        if buildScope.alive and generation == iconGeneration and not ready then
          failure()
        end
      end)
    end
    instance.setIcon = setIcon
    setIcon(iconOverride and configuredIcon or declarations.icon or Theme.ICON or kit.logo())

    -- Hub hide/restore + present/close --------------------------------------
    -- Entrance order is button -> minis (panel opens on top of that); exit
    -- is the exact reverse: minis -> panel -> button, same paths reversed.
    local function buttonExitGoals()
      local rest = buttonRestPos or refs.floatingButton.Position
      return {
        Position = rest + UDim2.fromOffset(0, 12),
        Size = UDim2.fromOffset(Theme.BTN_SIZE * 0.7, Theme.BTN_SIZE * 0.7),
        BackgroundTransparency = 1,
        TextTransparency = 1,
      }
    end
    local function buttonNode(delay, goals, exitGoals)
      return {
        root = refs.floatingButton,
        delay = delay,
        fade = false,
        hide = false,
        goals = goals,
        from = exitGoals,
        children = {
          {
            root = floatingIcon,
            delay = delay,
            fade = false,
            hide = false,
            goals = { ImageTransparency = goals.TextTransparency },
            from = { ImageTransparency = exitGoals.TextTransparency },
          },
          {
            -- Outline rests at the universal subtle transparency,
            -- fades out with the button (exit goal 1).
            root = refs.floatingOutline,
            delay = delay,
            fade = false,
            hide = false,
            goals = { Transparency = math.max(0.25, goals.TextTransparency or 0) },
            from = { Transparency = math.max(0.25, exitGoals.TextTransparency or 0) },
          },
        },
      }
    end
    local function panelNode(delay)
      return {
        root = refs.configPanel,
        delay = delay,
        preset = "panel",
        from = { Size = UDim2.fromOffset(panelW * 0.97, panelH * 0.97), GroupTransparency = 1 },
        goals = { Size = UDim2.fromOffset(panelW, panelH), GroupTransparency = 0 },
      }
    end
    local function miniNode(delay, show)
      return {
        delay = delay,
        duration = Theme.MOTION.panel.duration,
        action = function()
          if show then
            instance.floating.sync()
            if instance.hiddenMiniRoots then
              for root in pairs(instance.hiddenMiniRoots) do
                if root.Parent then
                  root.Visible = true
                end
              end
              instance.hiddenMiniRoots = nil
            end
          else
            instance.floating.hideAll()
          end
        end,
      }
    end
    local function infoNodes(delay)
      local nodes = {}
      if refs.informationGui then
        for _, label in ipairs(refs.informationGui:GetChildren()) do
          if label:IsA("TextLabel") and label.Visible then
            nodes[#nodes + 1] = {
              root = label,
              delay = delay,
              fade = false,
              hide = false,
              goals = {},
              from = { TextTransparency = 1, BackgroundTransparency = 1 },
            }
          end
        end
      end
      return nodes
    end
    local function exitCascade(done)
      -- Closing is everything together, one preset, no stagger:
      -- minis, panel, info and button leave at the same time.
      local nodes = { miniNode(0, false) }
      if refs.configPanel.Visible then
        nodes[#nodes + 1] = panelNode(0)
      end
      for _, node in ipairs(infoNodes(0)) do
        nodes[#nodes + 1] = node
      end
      nodes[#nodes + 1] = buttonNode(0, {}, buttonExitGoals())
      local finished, cascade = false, nil
      local function finish()
        if not finished then
          finished = true
          if hubCascade == cascade then
            hubCascade = nil
          end
          if done then
            pcall(done)
          end
        end
      end
      local okCascade, result = pcall(motion.cascade, nodes, { direction = "out", preset = "panel", onComplete = finish })
      if okCascade then
        cascade = result
        hubCascade = cascade
        buildScope.delay(Theme.MOTION.panel.duration + 0.25, finish)
      else
        finish()
      end
    end

    local function hideHub()
      if hubHidden or closing or instance.initializing then
        return
      end
      hubHidden = true
      instance.panelOpen = false
      if endResize then
        endResize(true)
      end
      cancelHubCascade()
      motion.cancel(panelTween)
      motion.cancel(btnTween)
      kit.dismiss()
      instance.releaseHeld()
      if instance.pages then
        instance.pages.suspend()
      end
      buttonRestPos = buttonRestPos or refs.floatingButton.Position
      instance.hiddenMiniRoots = {}
      for _, root in pairs(instance.floating.refs) do
        if root.Visible then
          instance.hiddenMiniRoots[root] = true
        end
      end
      if instance.refreshReadouts then
        instance.refreshReadouts()
      end
      exitCascade(function()
        if hubHidden and not closing then
          -- Notifications live on their own layer and stay; everything
          -- else (panel, button, minis) is gone until the hub key.
          refs.screenGui.Enabled = false
        end
      end)
    end

    local function restoreHub()
      if not hubHidden or closing or instance.initializing then
        return
      end
      hubHidden = false
      instance.panelOpen = true
      cancelHubCascade()
      motion.cancel(panelTween)
      motion.cancel(btnTween)
      kit.dismiss()
      if instance.pages then
        instance.pages.suspend()
      end
      if not refs.screenGui.Enabled and instance.hiddenMiniRoots then
        for root in pairs(instance.hiddenMiniRoots) do
          root.Visible = false
        end
      end
      refs.screenGui.Enabled = true
      refs.floatingButton.Visible = true
      refs.configPanel.Visible = true
      refs.configPanel.GroupTransparency = 1
      refs.configPanel.Size = UDim2.fromOffset(panelW * 0.97, panelH * 0.97)
      updateResponsiveScale()
      local rest = buttonRestPos or refs.floatingButton.Position
      hubCascade = motion.cascade({
        buttonNode(0, {
          Position = rest,
          Size = UDim2.fromOffset(44, 44),
          BackgroundTransparency = 0.6,
          TextTransparency = 0.6,
        }, buttonExitGoals()),
        panelNode(0.08),
        miniNode(0.16, true),
      }, {
        direction = "in",
        preset = "panel",
        onComplete = function()
          hubCascade = nil
        end,
      })
      if instance.refreshReadouts then
        instance.refreshReadouts()
      end
      refreshParticles()
    end

    hubToggle = function()
      if closing or destroyed or instance.initializing then
        return
      end
      if hubHidden then
        restoreHub()
      elseif instance.panelOpen and state.get("HubHideCompletely", false) == true then
        hideHub()
      else
        togglePanel()
      end
    end
    instance.hubToggle = hubToggle

    function instance.present(beforePresent)
      while iconPending and buildScope.alive do
        RunService.Heartbeat:Wait()
      end
      if not buildScope.alive or closing then
        return false
      end
      if beforePresent then
        beforePresent()
      end
      local button = refs.floatingButton
      if hubHidden then
        -- Rebuilt while completely hidden: stay hidden, the key restores.
        button.Size = UDim2.fromOffset(Theme.BTN_SIZE, Theme.BTN_SIZE)
        button.Visible = true
        button.BackgroundTransparency, button.TextTransparency = Theme.GLASS.outside, 0
        floatingIcon.ImageTransparency = 0
        refs.floatingOutline.Transparency = 0.25
        buttonRestPos = button.Position
        instance.initializing = false
        instance.floating.sync()
        instance.hiddenMiniRoots = {}
        for _, root in pairs(instance.floating.refs) do
          if root.Visible then
            instance.hiddenMiniRoots[root] = true
          end
        end
        return true
      end
      button.Size = UDim2.fromOffset(Theme.BTN_SIZE, Theme.BTN_SIZE)
      button.Visible = true
      RunService.Heartbeat:Wait()
      if not buildScope.alive then
        return false
      end
      updateResponsiveScale()
      buttonRestPos = button.Position
      local exitGoals = buttonExitGoals()
      button.Position, button.Size = exitGoals.Position, exitGoals.Size
      button.BackgroundTransparency, button.TextTransparency = 1, 1
      floatingIcon.ImageTransparency = 1
      refs.floatingOutline.Transparency = 1
      refs.screenGui.Enabled = true
      instance.initializing = false
      local finished = false
      hubCascade = motion.cascade({
        buttonNode(0, {
          Position = buttonRestPos,
          Size = UDim2.fromOffset(Theme.BTN_SIZE, Theme.BTN_SIZE),
          BackgroundTransparency = Theme.GLASS.outside,
          TextTransparency = 0,
        }, exitGoals),
        miniNode(0.14, true),
      }, {
        direction = "in",
        preset = "panel",
        onComplete = function()
          hubCascade = nil
          finished = true
        end,
      })
      refreshParticles()
      while not finished and hubCascade and buildScope.alive and not closing do
        RunService.Heartbeat:Wait()
      end
      if not buildScope.alive then
        return false
      end
      if not hubHidden then
        instance.floating.sync()
      end
      refreshParticles()
      return true
    end

    function instance.closeAnimated(done)
      done = done or function() end
      -- Animation first, over everything: an open modal closes and
      -- suspended motions resume so the exit actually plays instead
      -- of snapping or hanging; every step is guarded and done
      -- always fires.
      if kit.modal then
        pcall(kit.modal.close, false)
      end
      pcall(kit.resumeMotions)
      if instance.initializing or not refs.screenGui.Enabled then
        pcall(done)
        return
      end
      pcall(kit.dismiss)
      pcall(instance.releaseHeld)
      if endResize then
        pcall(endResize, true)
      end
      pcall(cancelHubCascade)
      pcall(motion.cancel, panelTween)
      pcall(motion.cancel, btnTween)
      instance.panelOpen = false
      buttonRestPos = buttonRestPos or refs.floatingButton.Position
      exitCascade(done)
    end

    if preview and preview.snapshot then
      instance.pages.restore(preview.snapshot)
    end
    return instance
  end

  rebuild = function(reset)
    if rebuildQueued or destroyed or closing or not current then
      return
    end
    rebuildQueued = true
    local wasOpen, snapshot, deviceDesktop = current.panelOpen, current.pages.snapshot(), current.deviceDesktop
    scope.defer(function()
      rebuildQueued = false
      if destroyed or closing or not current then
        return
      end
      local old = current
      old.scope.destroy()
      local ok, instance = pcall(build, { snapshot = not reset and snapshot or nil, open = wasOpen, deviceDesktop = deviceDesktop })
      if not ok then
        warn("[Exodus] Falha ao atualizar interface: " .. tostring(instance))
        return
      end
      current = instance
      handle.kit, handle.pages = instance.kit, instance.pages
      instance.present(nil)
      if wasOpen and not instance.panelOpen then
        instance.toggle()
      end
    end)
  end
  handle.rebuild = rebuild

  local ok, instance = pcall(build, nil)
  if not ok then
    scope.destroy()
    error(instance, 0)
  end
  current = instance
  handle.kit, handle.pages = instance.kit, instance.pages

  function handle.present()
    if presented then
      return true
    end
    local beforePresent = declarations.beforePresent or api.beforePresent
    local shown = current.present(beforePresent)
    presented = shown == true
    return shown
  end

  function handle.closeAnimated(done)
    done = done or function() end
    if closing then
      pcall(done)
      return
    end
    closing = true
    -- Notifications and window animate out together; done fires
    -- once, guaranteed by the safety delay even if a part throws
    -- or its tween never completes.
    local pending, finished = 2, false
    local function finish()
      if not finished then
        finished = true
        pcall(done)
      end
    end
    local function step()
      pending -= 1
      if pending <= 0 then
        finish()
      end
    end
    scope.delay(Theme.MOTION.panel.duration + 0.8, finish)
    if not pcall(notifySystem.exitAll, step) then
      step()
    end
    if not pcall(current.closeAnimated, step) then
      step()
    end
  end

  function handle.destroy()
    if destroyed then
      return
    end
    destroyed = true
    scope.destroy()
  end

  function handle.notify(title, body, opts)
    return notifySystem.show(title, body, opts)
  end
  function handle.toast(...)
    return notifySystem.toast(...)
  end
  function handle.persistent(...)
    return notifySystem.persistent(...)
  end
  function handle.toggle()
    return current.toggle()
  end
  function handle.setIcon(image)
    assert(image == nil or type(image) == "string" or type(image) == "number", "Icon must be an asset id or image URI")
    configuredIcon, iconOverride = image, true
    if current then
      current.setIcon(image)
    end
    return true
  end
  function handle.openModal(definition, renderBody)
    return current.kit.openModal(definition, renderBody)
  end
  function handle.confirm(definition)
    return current.kit.confirm(definition)
  end
  function handle.createMini(definition)
    return current.floating.add(definition)
  end
  function handle.getControl(key)
    return current.pages.getControl(key)
  end
  function handle.setReadout(info, value)
    return current.pages.setReadout(info, value)
  end
  function handle.snapshot()
    return current.pages.snapshot()
  end
  function handle.restore(snapshot)
    return current.pages.restore(snapshot)
  end
  function handle.isInputCaptured()
    return current ~= nil and (current.keyCapture == true or current.panelOpen == true or current.kit.suspended == true)
  end
  handle.native = { ability = import("ui/native/ability"), mouseLock = import("ui/native/mouse_lock") }
  return handle
end

return Window
