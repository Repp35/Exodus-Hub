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
--   closeText,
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
-- Visual behavior: fixed 540x380 panel (saved PanelWidth/
-- PanelHeight/MenuTransparency are ignored; no resize), panel
-- background transparency 0.03 with backdrop blur behind every
-- transparent surface. Panel particles are ambient decoration,
-- not UI animation. No animations anywhere: panel open/close,
-- present() and close/reload all land instantly on their final
-- state; the floating button shrinks while the panel is open
-- (text/icon opaque). Close/reload run their action immediately.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local State = import("ui/state")
local Kit = import("ui/kit")
local Pages = import("ui/pages")
local Header = import("ui/header")
local Floating = import("ui/floating")
local Notify = import("ui/notify")
local Logo = import("ui/logo")
local Locale = import("ui/localization")
local T = Theme.current
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TextService = game:GetService("TextService")
local RunService = game:GetService("RunService")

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
    local panelW, panelH = Spec.PANEL_W, Spec.PANEL_H
    local inst
    refs.screenGui = Instance.new("ScreenGui")
    refs.screenGui.Name = "ExodusUISystem"
    refs.screenGui.Enabled = false
    refs.screenGui.DisplayOrder = Spec.DISPLAY_ORDER
    refs.screenGui.ResetOnSpawn = false
    refs.screenGui.IgnoreGuiInset = true
    refs.screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    refs.screenGui.Parent = playerGui
    buildScope.add(refs.screenGui)
    buildScope.add(State.mountLayer(buildScope, refs.screenGui, playerGui, Spec.SCREEN_LAYERS.window))

    local yieldWork = api.yieldWork or function() end
    local kit = Kit.create({
      scope = buildScope,
      parent = refs.screenGui,
      api = api,
      state = state,
      desktop = desktop,
      inputMode = inputMode,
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
    kit.setStates(api.states)
    inst = kit.instance

    refs.responsiveScale = inst("UIScale", { Scale = 1 }, refs.screenGui)
    local compactColumns = viewport().X < 600
    local function updateResponsiveScale()
      local size = viewport()
      if current == instance and presented and not closing and (size.X < 600) ~= compactColumns then
        rebuild()
        return
      end
      refs.responsiveScale.Scale = math.min(1, math.max(0.1, math.min((size.X - 20) / panelW, (size.Y - 20) / panelH)))
      local scale = refs.responsiveScale.Scale
      local objects = { refs.configPanel, refs.floatingRoot }
      if instance.floating then
        for _, root in pairs(instance.floating.refs) do
          objects[#objects + 1] = root
        end
      end
      for _, object in ipairs(objects) do
        if object and object.Parent and object.Visible then
          local pos, dimensions = object.AbsolutePosition, object.AbsoluteSize
          if object == refs.configPanel or object == refs.floatingRoot or pos.X + dimensions.X > 0 then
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

    local function makeDrag(handles, target, opts)
      opts = opts or {}
      return kit.makeDraggable(buildScope, handles, target, {
        onDragEnd = opts.onDragEnd,
        canDrag = opts.canDrag,
        coordinateScale = function()
          return refs.responsiveScale.Scale
        end,
        viewport = viewport,
      })
    end

    -- Floating button + panel ---------------------------------------------
    -- Saved positions (hub config): panel and floating button restore
    -- where they were left, clamped into the current viewport so a
    -- resolution change never loses them offscreen.
    -- Floating button appearance (Configurações): size, shape and
    -- transparency are the user's, applied live; the outline and
    -- blur follow the chosen shape/transparency because they live
    -- on the button object itself.
    local function floatingSize()
      return math.clamp(tonumber(state.get("FloatingButtonSize")) or Spec.BTN_SIZE, 36, 72)
    end
    local function floatingOpenSize()
      return floatingSize() * 44 / Spec.BTN_SIZE
    end
    local function floatingTransparency()
      return math.clamp(tonumber(state.get("FloatingButtonTransparency")) or Theme.TRANSPARENCY.FloatingButton, 0, 0.85)
    end
    local function floatingRadius()
      local shape = state.get("FloatingButtonShape")
      if shape == "square" then
        return 4
      elseif shape == "rounded" then
        return math.floor(floatingSize() * 0.28 + 0.5)
      end
      return Theme.RADIUS.Pill
    end
    local function btnPos()
      local size = floatingSize()
      local x, y = state.get("BtnX"), state.get("BtnY")
      if type(x) == "number" and type(y) == "number" then
        local view = viewport()
        return UDim2.new(0, math.clamp(x, 0, math.max(0, view.X - size)), 0, math.clamp(y, 0, math.max(0, view.Y - size)))
      end
      return UDim2.new(1, -(size + 14), 0.5, -size / 2)
    end
    local function panelPos()
      local x, y = state.get("PanelX"), state.get("PanelY")
      if type(x) == "number" and type(y) == "number" then
        local view = viewport()
        return UDim2.new(0, math.clamp(x, 0, math.max(0, view.X - panelW)), 0, math.clamp(y, 0, math.max(0, view.Y - panelH)))
      end
      return UDim2.new(0.5, -panelW / 2, 0.5, -panelH / 2)
    end

    -- Panel open/close is instant: final state immediately. The
    -- floating button shrinks while open; text/icon stay opaque.
    local function setPanel(open)
      if closing or instance.initializing or not refs.configPanel.Parent or not refs.floatingButton.Parent then
        return false
      end
      instance.panelOpen = open
      kit.dismiss()
      if instance.pages then
        instance.pages.suspend()
      end
      refs.panelScale.Scale = 1
      refs.configPanel.GroupTransparency = 0
      if open then
        refs.configPanel.Visible = true
        updateResponsiveScale()
        local openSize = floatingOpenSize()
        refs.floatingRoot.Size = UDim2.fromOffset(openSize, openSize)
        refs.floatingButton.BackgroundTransparency = math.min(0.85, floatingTransparency() + 0.5)
      else
        refs.configPanel.Visible = false
        local size = floatingSize()
        refs.floatingRoot.Size = UDim2.fromOffset(size, size)
        refs.floatingButton.BackgroundTransparency = floatingTransparency()
      end
      return true
    end
    local function togglePanel()
      if not closing and not instance.initializing then
        setPanel(not instance.panelOpen)
      end
    end
    instance.toggle = togglePanel

    -- One root object containing the whole floating button
    -- (background, outline, text, icon). The button is inset by
    -- the outline thickness so its border stroke stays inside
    -- the CanvasGroup root and is never clipped.
    refs.floatingRoot = inst("CanvasGroup", {
      Name = "ExodusFloatingButton",
      Visible = false,
      Size = UDim2.fromOffset(floatingSize(), floatingSize()),
      Position = btnPos(),
      BackgroundTransparency = 1,
      GroupTransparency = 0,
      Active = false,
      ZIndex = 10,
    }, refs.screenGui)
    refs.floatingButton = inst("TextButton", {
      Name = "Button",
      Size = UDim2.new(1, -2, 1, -2),
      Position = UDim2.fromOffset(1, 1),
      BackgroundColor3 = T.FloatingButton,
      BackgroundTransparency = floatingTransparency(),
      Text = brand.name:sub(1, 1),
      TextColor3 = T.Text,
      TextTransparency = 0,
      TextSize = 26,
      Font = Enum.Font.GothamBold,
      Active = true,
      ZIndex = 10,
    }, refs.floatingRoot)
    refs.floatingCorner = kit.corner(refs.floatingButton, floatingRadius())
    kit.blur(refs.floatingButton)
    -- Outline on the button object itself, so it follows the
    -- button's shape (circle/rounded/square). Stroking the square
    -- root drew a square outline around the circular button.
    refs.floatingOutline = kit.stroke(refs.floatingButton, nil, nil, nil, "edge")
    kit.feedback(buildScope, refs.floatingButton, function(active, pressed)
      refs.floatingButton:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
    end, function()
      return not closing
    end)
    local btnDragging = makeDrag(refs.floatingButton, refs.floatingRoot, {
      onDragEnd = function()
        write("BtnX", refs.floatingRoot.Position.X.Offset)
        write("BtnY", refs.floatingRoot.Position.Y.Offset)
      end,
      canDrag = function()
        return not closing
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
      BackgroundColor3 = T.Panel,
      BackgroundTransparency = Theme.TRANSPARENCY.Panel,
      GroupTransparency = 0,
      Visible = false,
      ZIndex = Spec.LAYERS.panel,
      ClipsDescendants = true,
    }, refs.screenGui)
    refs.panelScale = inst("UIScale", { Scale = 1 }, refs.configPanel)
    kit.corner(refs.configPanel, Theme.RADIUS.Panel)
    kit.blur(refs.configPanel)
    kit.stroke(refs.configPanel) -- CanvasGroup surface: generic outer outline

    -- Panel particles: ambient dots rising and fading inside the
    -- panel. Not UI animation -- every state change stays instant;
    -- the dots themselves drift on their own clock while the panel
    -- is visible, pause while it is hidden, and never take input.
    refs.particleLayer = inst("Frame", {
      Name = "ParticleLayer",
      Size = UDim2.new(1, 0, 1, 0),
      BackgroundTransparency = 1,
      Active = false,
      ZIndex = 4,
      ClipsDescendants = true,
    }, refs.configPanel)
    local particles = {}
    local function spawnParticle()
      if not refs.particleLayer.Parent then
        return
      end
      local P = Theme.EFFECTS.Particles
      local isFar = math.random() < P.FarChance
      local size = isFar and math.random(P.FarSizeMin, P.FarSizeMax) or math.random(P.NearSizeMin, P.NearSizeMax)
      local startX = math.random()
      local transparency = isFar and Theme.TRANSPARENCY.ParticleFar or Theme.TRANSPARENCY.ParticleNear
      local dot = inst("Frame", {
        Size = UDim2.new(0, size, 0, size),
        Position = UDim2.new(startX, 0, 1, 0),
        BackgroundColor3 = Theme.PARTICLE_COLORS[math.random(1, #Theme.PARTICLE_COLORS)],
        BackgroundTransparency = transparency,
        Active = false,
        ZIndex = 4,
      }, refs.particleLayer)
      kit.corner(dot, Theme.RADIUS.Pill)
      particles[dot] = {
        elapsed = 0,
        duration = isFar and math.random(P.FarDurationMin, P.FarDurationMax) or math.random(P.NearDurationMin, P.NearDurationMax),
        startX = startX,
        endX = math.clamp(startX + (math.random() - 0.5) * P.Drift, 0, 1),
        transparency = transparency,
      }
    end
    local particleScope
    local function refreshParticles()
      local visible = refs.configPanel.Visible and refs.screenGui.Enabled and not closing
      if visible == (particleScope ~= nil) then
        return
      end
      if particleScope then
        particleScope.destroy()
        particleScope = nil
        return
      end
      local owner = buildScope.child()
      particleScope = owner
      local function emit()
        spawnParticle()
        owner.delay(math.random() * 0.6 + 0.15, emit)
      end
      owner.delay(math.random() * 0.6 + 0.15, emit)
      local particleAccum = 0
      owner.connect(RunService.Heartbeat, function(dt)
        particleAccum += dt
        if particleAccum < 1 / 30 then
          return
        end
        dt, particleAccum = particleAccum, 0
        for dot, particle in pairs(particles) do
          particle.elapsed += dt
          local t = particle.elapsed / particle.duration
          if t >= 1 or not dot.Parent then
            particles[dot] = nil
            dot:Destroy()
          else
            dot.Position = UDim2.new(particle.startX + (particle.endX - particle.startX) * t, 0, 1 - 1.1 * t, 0)
            dot.BackgroundTransparency = particle.transparency + (1 - particle.transparency) * t
          end
        end
      end)
    end
    buildScope.connect(refs.configPanel:GetPropertyChangedSignal("Visible"), refreshParticles)
    buildScope.connect(refs.screenGui:GetPropertyChangedSignal("Enabled"), refreshParticles)
    refreshParticles()
    buildScope.add(function()
      table.clear(particles)
    end)

    yieldWork()
    refs.titleBar = inst("Frame", { Size = UDim2.new(1, 0, 0, Spec.TITLE_H), BackgroundColor3 = T.TitleBar, Active = true, ZIndex = 6 }, refs.configPanel)
    kit.corner(refs.titleBar, Theme.RADIUS.TitleBar)
    local header = Header.create(kit, refs.titleBar, brand, buildScope)
    header.setWidth(panelW)
    instance.header = header
    local dragHandles = { header.title }
    local edge = Spec.DRAG_EDGE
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
        return instance.panelOpen and not closing and not kit.suspended
      end,
    })

    local headerActive = {}
    local function headerButton(name, layoutOrder, icon, zIndex)
      local item = inst("TextButton", {
        Name = name,
        Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = T.HeaderButton,
        BackgroundTransparency = Theme.TRANSPARENCY.HeaderButton,
        Text = "",
        ZIndex = zIndex or 9,
        LayoutOrder = layoutOrder,
      }, header.buttons)
      kit.corner(item, Theme.RADIUS.HeaderButton)
      kit.blur(item)
      kit.stroke(item)
      if icon then
        kit.icon(item, icon)
      end
      kit.feedback(buildScope, item, function(active, pressed)
        item:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
      end)
      return item
    end
    local minimize = headerButton("MinimizePanel", 4, "minimize", 7)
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

    inst("Frame", {
      Name = "FooterLine",
      Size = UDim2.new(1, -28, 0, 1),
      Position = UDim2.new(0, 14, 1, -Spec.PAD - 34),
      BackgroundColor3 = T.Divider,
      BackgroundTransparency = Theme.TRANSPARENCY.Divider,
      ZIndex = 6,
    }, refs.configPanel)
    local kill = inst("TextButton", {
      Name = "CloseWindow",
      Size = UDim2.new(0, 124, 0, 26),
      Position = UDim2.new(1, -Spec.PAD - 124, 1, -Spec.PAD - 26),
      BackgroundColor3 = T.CloseButton,
      BackgroundTransparency = Theme.TRANSPARENCY.CloseButton,
      Text = Locale.translate(declarations.closeText or "Fechar"),
      TextColor3 = T.CloseButtonText,
      TextSize = 11,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
    }, refs.configPanel)
    kit.corner(kill, Theme.RADIUS.CloseButton)
    kit.blur(kill)
    kit.stroke(kill) -- generic outline
    kit.feedback(buildScope, kill, function(active, pressed)
      kill:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
    end)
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
      Size = UDim2.new(0, 124, 0, 26),
      Position = UDim2.new(1, -Spec.PAD - 256, 1, -Spec.PAD - 26),
      BackgroundColor3 = T.ReloadButton,
      BackgroundTransparency = Theme.TRANSPARENCY.ReloadButton,
      Text = Locale.translate("Reiniciar"),
      TextColor3 = T.Text,
      TextSize = 11,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
      Visible = type(api.onReload) == "function",
    }, refs.configPanel)
    kit.corner(reload, Theme.RADIUS.ReloadButton)
    kit.blur(reload)
    kit.stroke(reload) -- generic outline
    kit.feedback(buildScope, reload, function(active, pressed)
      reload:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
    end)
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
      Size = UDim2.new(0, 32, 0, 26),
      Position = UDim2.new(0, Spec.PAD, 1, -Spec.PAD - 26),
      BackgroundColor3 = T.PageButton,
      BackgroundTransparency = Theme.TRANSPARENCY.HeaderButton,
      Text = "",
      TextColor3 = T.Text,
      TextSize = 20,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
    }, refs.configPanel)
    local pageLabel = inst("TextLabel", {
      Name = "PageLabel",
      Size = UDim2.new(0, 82, 0, 26),
      Position = UDim2.new(0, Spec.PAD + 34, 1, -Spec.PAD - 26),
      BackgroundTransparency = 1,
      Text = "",
      TextColor3 = T.Text,
      TextSize = 9,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
    }, refs.configPanel)
    local nextPage = inst("TextButton", {
      Name = "NextPage",
      Size = UDim2.new(0, 32, 0, 26),
      Position = UDim2.new(0, Spec.PAD + 118, 1, -Spec.PAD - 26),
      BackgroundColor3 = T.PageButton,
      BackgroundTransparency = Theme.TRANSPARENCY.HeaderButton,
      Text = "",
      TextColor3 = T.Text,
      TextSize = 20,
      Font = Enum.Font.GothamBold,
      ZIndex = 7,
    }, refs.configPanel)
    kit.corner(previous, Theme.RADIUS.PageButton)
    kit.corner(nextPage, Theme.RADIUS.PageButton)
    kit.blur(previous)
    kit.blur(nextPage)
    kit.stroke(previous)
    kit.stroke(nextPage)
    for _, item in ipairs({ previous, nextPage }) do
      kit.feedback(buildScope, item, function(active, pressed)
        item:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
      end, function()
        return item.Active
      end)
    end
    local previousIcon = kit.icon(previous, "chevron", { Rotation = 90 })
    local nextIcon = kit.icon(nextPage, "chevron", { Rotation = -90 })
    local lastNavIndex
    local function updateNavigation(navState)
      local label = navState.utility and navState.title or tostring(navState.index) .. "/" .. tostring(navState.count) .. " " .. navState.title
      if pageLabel.Text ~= label then
        pageLabel.Text = label
        pageLabel.Position = UDim2.new(0, Spec.PAD + 34, 1, -Spec.PAD - 26)
        pageLabel.TextTransparency = 0
      end
      lastNavIndex = navState.index or lastNavIndex
      for _, item in ipairs({ previous, nextPage }) do
        item.Visible = not navState.utility
        item.BackgroundTransparency = Theme.TRANSPARENCY.HeaderButton
      end
      previous.Active = navState.index ~= nil and navState.index > 1
      previous.Selectable = previous.Active
      nextPage.Active = navState.index ~= nil and navState.index < navState.count
      nextPage.Selectable = nextPage.Active
      previousIcon.ImageTransparency = previous.Active and 0 or Theme.TRANSPARENCY.DisabledIcon
      nextIcon.ImageTransparency = nextPage.Active and 0 or Theme.TRANSPARENCY.DisabledIcon
      for _, entry in ipairs(pageButtons) do
        local isActive = navState.id == entry.page
        if headerActive[entry.button] ~= isActive then
          headerActive[entry.button] = isActive
          entry.button.BackgroundColor3 = isActive and T.HeaderButtonActive or T.HeaderButton
          entry.button.BackgroundTransparency = isActive and 0 or Theme.TRANSPARENCY.HeaderButton
        end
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
    local utilityOrder = {}
    for _, definition in ipairs(declarations.headerButtons or {}) do
      if definition.page then
        utilityOrder[#utilityOrder + 1] = definition.page
      end
    end
    yieldWork()
    instance.pages = Pages.create(kit, refs.configPanel, pageDefs, {
      utilityOrder = utilityOrder,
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
    yieldWork()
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
    instance.floating.suspend()
    updateResponsiveScale()

    -- Information overlay + readout details --------------------------------
    if declarations.readouts and #declarations.readouts > 0 then
      local gui = inst("ScreenGui", {
        Name = "ExodusInformationOverlay",
        DisplayOrder = Spec.DISPLAY_ORDER,
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
      }, playerGui)
      buildScope.add(gui)
      buildScope.add(State.mountLayer(buildScope, gui, playerGui, Spec.SCREEN_LAYERS.information))
      refs.informationGui = gui
      local entries = {}
      for _, definition in ipairs(declarations.readouts) do
        local label = inst("TextLabel", {
          Name = definition.id,
          Size = UDim2.fromOffset(1, 1),
          AnchorPoint = definition.anchor,
          Position = definition.position,
          BackgroundColor3 = T.Readout,
          Text = "",
          TextColor3 = T.Text,
          TextSize = 14,
          Font = Spec.FONT.label,
          TextXAlignment = Enum.TextXAlignment.Left,
          TextYAlignment = Enum.TextYAlignment.Top,
          TextTransparency = 1,
          BackgroundTransparency = 1,
          Active = false,
          Visible = false,
          ZIndex = 100,
        }, gui)
        kit.corner(label, Theme.RADIUS.Readout)
        kit.blur(label)
        inst("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5) }, label)
        entries[#entries + 1] = { label = label, definition = definition, shown = false }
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
          local shown = text ~= "" and not closing
          if entry.shown ~= shown then
            entry.shown = shown
            label.Position = definition.position
            label.TextTransparency = shown and 0 or 1
            label.BackgroundTransparency = shown and Theme.TRANSPARENCY.Readout or 1
            label.Visible = shown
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
      if
        (input.KeyCode == Enum.KeyCode.ButtonSelect or input.KeyCode == Enum.KeyCode.Menu)
        and not closing
        and not instance.keyCapture
        and not kit.isCapturing(input)
        and not kit.suspended
        and not kit.modal
        and not UIS:GetFocusedTextBox()
        and not GuiService.MenuIsOpen
      then
        togglePanel()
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
    local lastFocusScan = 0
    State.every(buildScope, 0, function()
      -- Cheap path every frame; the descendant scan inside refreshFocus
      -- only matters while gamepad-navigating with a bad selection.
      if not controllerNavigation or not instance.panelOpen then
        refreshFocus()
        return
      end
      local selected = GuiService.SelectedObject
      if selected and selected.Selectable and selected.Active and visibleIn(selected) then
        refreshFocus()
        return
      end
      local now = os.clock()
      if now - lastFocusScan >= 0.25 then
        lastFocusScan = now
        refreshFocus()
      end
    end)
    buildScope.add(function()
      setNavigation(false)
      local selected = GuiService.SelectedObject
      if selected and selected:IsDescendantOf(refs.screenGui) then
        GuiService.SelectedObject = previousSelection and previousSelection.Parent and previousSelection or nil
      end
    end)

    -- Sync on config / external state ---------------------------------------
    buildScope.add(state.observe(function()
      instance.floating.sync()
      kit.refreshStates()
      local manual = readPrimary()
      if instance.primaryActive ~= manual then
        instance.primaryActive = manual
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
      if
        changes
        and (changes.FloatingButtonSize ~= nil or changes.FloatingButtonShape ~= nil or changes.FloatingButtonTransparency ~= nil)
        and refs.floatingRoot
        and refs.floatingRoot.Visible
      then
        local size = instance.panelOpen and floatingOpenSize() or floatingSize()
        local current = refs.floatingRoot.Size.X.Offset
        if current ~= size then
          local delta = (current - size) / 2
          local pos = refs.floatingRoot.Position
          refs.floatingRoot.Position = UDim2.fromOffset(pos.X.Offset + delta, pos.Y.Offset + delta)
          write("BtnX", refs.floatingRoot.Position.X.Offset)
          write("BtnY", refs.floatingRoot.Position.Y.Offset)
          refs.floatingRoot.Size = UDim2.fromOffset(size, size)
        end
        refs.floatingCorner.CornerRadius = UDim.new(0, floatingRadius())
        refs.floatingButton.BackgroundTransparency = instance.panelOpen and math.min(0.85, floatingTransparency() + 0.5) or floatingTransparency()
      end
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
      Size = UDim2.fromScale(0.68, 0.68),
      BackgroundTransparency = 1,
      BorderSizePixel = 0,
      ImageColor3 = Color3.new(1, 1, 1),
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
      local function apply(value, tint)
        floatingIcon.Image, floatingIcon.Visible = value or "", value ~= nil
        floatingIcon.ImageColor3 = tint or Color3.new(1, 1, 1)
        floatingIcon.ImageTransparency = 0
        refs.floatingButton.Text = value and "" or brand.name:sub(1, 1)
        header.setIcon(value, tint)
      end
      -- Default mark is the ghost logo (original colors, no tint);
      -- the letter only appears when the logo asset cannot resolve.
      -- setIcon(nil) returns here, not to the letter.
      local function applyDefault()
        apply(Logo.resolve())
      end
      if not iconPending then
        applyDefault()
        return
      end
      applyDefault()
      floatingIcon.Image, header.icon.Image = image, image
      local failed, ready = false, false
      local function success()
        if ready or failed or generation ~= iconGeneration or not buildScope.alive then
          return
        end
        ready, iconPending = true, false
        apply(image, T.Icon)
        floatingIcon.ImageTransparency, header.icon.ImageTransparency = 0, 0
      end
      local function failure()
        if failed or generation ~= iconGeneration or not buildScope.alive then
          return
        end
        failed, iconPending = true, false
        applyDefault()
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
    yieldWork()
    setIcon(iconOverride and configuredIcon or declarations.icon)

    -- Present: appears directly at final size/position, no
    -- entrance animation; minis sync right after.
    function instance.present(beforePresent)
      if not buildScope.alive or closing then
        return false
      end
      if beforePresent then
        beforePresent()
      end
      local button = refs.floatingRoot
      local size = floatingSize()
      button.Size = UDim2.fromOffset(size, size)
      button.GroupTransparency = 0
      button.Visible = true
      refs.screenGui.Enabled = true
      updateResponsiveScale()
      instance.initializing = false
      instance.floating.resume()
      return true
    end

    -- Close/reload are the same thing and run immediately: no
    -- waiting. done() fires exactly once; the action --
    -- teardown or reload -- runs right after it.
    local retired, retireDone, retireCallbacks = false, false, {}
    function instance.closeAnimated(done)
      done = done or function() end
      if retireDone then
        pcall(done)
        return
      end
      retireCallbacks[#retireCallbacks + 1] = done
      if retired then
        return
      end
      retired = true
      pcall(kit.cancelCapture)
      pcall(instance.releaseHeld)
      if instance.floating then
        instance.floating.suspend()
      end
      instance.panelOpen = false
      pcall(notifySystem.exitAll)
      retireDone = true
      local callbacks = retireCallbacks
      retireCallbacks = {}
      for _, callback in ipairs(callbacks) do
        pcall(callback)
      end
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
    closing = true
    if not pcall(current.closeAnimated, done) then
      pcall(done)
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
