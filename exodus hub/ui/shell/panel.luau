-- [[ panel ]]
--!optimize 2

-- state
local Theme = import("ui/theme/theme")
local Spec = import("ui/foundation/spec")
local Header = import("ui/shell/header")
local Navigation = import("ui/shell/navigation")
local Locale = import("ui/foundation/localization")
local RunService = game:GetService("RunService")
local Panel = {}
local T = Theme.current

-- install
function Panel.install(env)
  local kit, refs, state, buildScope = env.kit, env.refs, env.state, env.buildScope
  local instance, brand, declarations, api = env.instance, env.brand, env.declarations, env.api
  local handle, notifySystem, write, viewport = env.handle, env.notifySystem, env.write, env.viewport
  local panelW, panelH, yieldWork, inputMode = env.panelW, env.panelH, env.yieldWork, env.inputMode
  local inst = kit.instance

  -- dragging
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
  local function setPanel(open)
    if env.closing() or instance.initializing or not refs.configPanel.Parent or not refs.floatingButton.Parent then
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
      instance.updateResponsiveScale()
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
    if not env.closing() and not instance.initializing then
      setPanel(not instance.panelOpen)
    end
  end
  instance.toggle = togglePanel

  -- floating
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
  refs.floatingOutline = kit.stroke(refs.floatingButton, nil, nil, nil, "edge")
  kit.feedback(buildScope, refs.floatingButton, function(active, pressed)
    refs.floatingButton:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
  end, function()
    return not env.closing()
  end)
  local btnDragging = makeDrag(refs.floatingButton, refs.floatingRoot, {
    onDragEnd = function()
      write("BtnX", refs.floatingRoot.Position.X.Offset)
      write("BtnY", refs.floatingRoot.Position.Y.Offset)
    end,
    canDrag = function()
      return not env.closing() and state.get("FloatingButtonMovable") ~= false and state.get("FloatingButtonLocked") ~= true
    end,
  })
  local function applyFloatingInvisible()
    refs.floatingRoot.GroupTransparency = state.get("FloatingButtonInvisible") == true and 1 or 0
  end
  applyFloatingInvisible()
  buildScope.connect(refs.floatingButton.Activated, function()
    if not btnDragging() then
      togglePanel()
    end
  end)

  -- panel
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
  kit.stroke(refs.configPanel)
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
    local visible = refs.configPanel.Visible and refs.screenGui.Enabled and not env.closing()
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

  -- header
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
      return instance.panelOpen and not env.closing() and not kit.suspended
    end,
  })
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

  -- navigation
  local nav = Navigation.create({
    kit = kit,
    scope = buildScope,
    api = api,
    panel = refs.configPanel,
    screenGui = refs.screenGui,
    headerButton = headerButton,
    inputMode = inputMode,
    pages = function()
      return instance.pages
    end,
    panelOpen = function()
      return instance.panelOpen
    end,
    closing = env.closing,
    keyCapture = function()
      return instance.keyCapture
    end,
    toggle = togglePanel,
  })
  nav.addHeaderButtons(declarations.headerButtons)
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
  kit.stroke(kill)
  kit.feedback(buildScope, kill, function(active, pressed)
    kill:SetAttribute("ExodusBorderHover", active and (pressed and 2 or 1) or 0)
  end)
  buildScope.connect(kill.Activated, function()
    if api.onClose then
      api.onClose()
    else
      handle.close(function()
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
  kit.stroke(reload)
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
  nav.mountPageControls()
  env.setPanel, env.togglePanel = setPanel, togglePanel
  env.header, env.nav, env.headerButton = header, nav, headerButton
  env.applyFloatingInvisible = applyFloatingInvisible
  env.floatingSize, env.floatingOpenSize = floatingSize, floatingOpenSize
  env.floatingTransparency, env.floatingRadius = floatingTransparency, floatingRadius
end

return Panel
