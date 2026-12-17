-- [[ window ]]
--!optimize 2
-- @modules uiwindow

-- module
local Controller = {}

-- configuration

-- setup
function Controller.setup() return true end

-- controller
function Controller.create(context)
  local Utils = context.deps.State
  local UIState = context.state
  local CONFIG = context.theme
  local C = context.theme.COLORS
  local PW = context.theme.PANEL_W
  local PH = context.theme.PANEL_H
  local TITLE_H = context.theme.TITLE_H
  local PAD = context.theme.PAD
  local BTN_SIZE = context.theme.BTN_SIZE
  local PARTICLE_COLORS = context.theme.PARTICLE_COLORS
  local inst = context.inst
  local corner = context.corner
  local stroke = context.stroke
  local twPlay = context.twPlay
  local safeCancel = context.safeCancel
  local trackConn = context.trackConn
  local untrackConn = context.untrackConn
  local safeDisconnect = context.safeDisconnect
  local makeDraggable = context.makeDraggable
  local makeBtn = context.makeBtn
  local particles = {}
  local function btnPos()
    local config = Utils.getConfig()
    local x, y = config.BtnX, config.BtnY
    if type(x) == "number" and type(y) == "number" then
      return UDim2.new(0, x, 0, y)
    end
    return UDim2.new(1, -70, 0.5, -28)
  end
  local function panelPos()
    local config = Utils.getConfig()
    local x, y = config.PanelX, config.PanelY
    if type(x) == "number" and type(y) == "number" then
      return UDim2.new(0, x, 0, y)
    end
    return UDim2.new(0.5, -PW / 2, 0.5, -PH / 2)
  end
  local function spawnParticle()
    if not context.refs.particleLayer or not context.refs.particleLayer.Parent then
      return
    end
    local isFar = math.random() < 0.6
    local size = isFar and math.random(2, 3) or math.random(4, 6)
    local startTrans = isFar and 0.5 or 0.2
    local color = PARTICLE_COLORS[math.random(1, #PARTICLE_COLORS)]
    local dot = inst("Frame", {
      Size = UDim2.new(0, size, 0, size),
      Position = UDim2.new(math.random(), 0, 1, 0),
      BackgroundColor3 = color,
      BackgroundTransparency = startTrans,
      ZIndex = 4,
      Parent = context.refs.particleLayer,
    })
    corner(dot, 999)
    local dur = isFar and math.random(5, 9) or math.random(3, 5)
    local endX = math.clamp(dot.Position.X.Scale + (math.random() - 0.5) * 0.15, 0, 1)
    local travel
    travel = context.motion.play(dot, dur, {
      Position = UDim2.new(endX, 0, -0.1, 0),
      BackgroundTransparency = 1,
    }, function()
      particles[travel] = nil
      dot:Destroy()
    end)
    if not travel then
      dot:Destroy()
      return
    end
    particles[travel] = true
  end
  local function togglePanel()
    if
      UIState.closing
      or UIState.initializing
      or not context.refs.configPanel
      or not context.refs.configPanel.Parent
      or not context.refs.floatingButton
      or not context.refs.floatingButton.Parent
    then
      return
    end
    UIState.panelOpen = not UIState.panelOpen
    safeCancel(UIState.panelTween)
    safeCancel(UIState.btnTween)
    if context.kit then
      context.kit.dismiss()
    end
    if context.pages then
      context.pages.suspend()
    end
    if UIState.panelOpen then
      if not context.refs.configPanel.Visible then
        context.refs.configPanel.GroupTransparency = 1
        context.refs.configPanel.Size = UDim2.new(0, PW * 0.97, 0, PH * 0.97)
      end
      context.refs.configPanel.Visible = true
      context.updateResponsiveScale()
      UIState.panelTween = twPlay(context.refs.configPanel, "panel", { Size = UDim2.new(0, PW, 0, PH), GroupTransparency = 0 })
      UIState.btnTween = twPlay(context.refs.floatingButton, "control", { BackgroundTransparency = 0.6, TextTransparency = 0, Size = UDim2.new(0, 44, 0, 44) })
    else
      UIState.panelTween = twPlay(context.refs.configPanel, "panel", { Size = UDim2.new(0, PW * 0.97, 0, PH * 0.97), GroupTransparency = 1 })
      UIState.btnTween =
        twPlay(context.refs.floatingButton, "control", { BackgroundTransparency = 0.1, TextTransparency = 0, Size = UDim2.new(0, BTN_SIZE, 0, BTN_SIZE) })
      if UIState.panelTween then
        local conn
        conn = trackConn(UIState.panelTween.Completed:Connect(function()
          if not UIState.panelOpen then
            context.refs.configPanel.Visible = false
            context.refs.configPanel.Size = UDim2.new(0, PW, 0, PH)
            context.refs.configPanel.GroupTransparency = 0
          end
          safeDisconnect(conn)
          untrackConn(conn)
        end))
      else
        context.refs.configPanel.Visible = false
        context.refs.configPanel.Size = UDim2.new(0, PW, 0, PH)
        context.refs.configPanel.GroupTransparency = 0
      end
    end
  end
  context.refs.floatingButton = inst("TextButton", {
    Name = "ExodusFloatingButton",
    Visible = false,
    AutoLocalize = false,
    Size = UDim2.fromOffset(BTN_SIZE * 0.7, BTN_SIZE * 0.7),
    Position = btnPos(),
    BackgroundColor3 = C.header,
    BackgroundTransparency = 1,
    Text = context.brand.name:sub(1, 1),
    TextColor3 = C.text,
    TextTransparency = 1,
    TextSize = 26,
    Font = Enum.Font.GothamBold,
    Active = true,
    ZIndex = 10,
    Parent = context.refs.screenGui,
  })
  corner(context.refs.floatingButton, 999)
  context.refs.floatingButtonStroke = context.kit.stroke(context.refs.floatingButton, nil, 2, true)
  context.refs.floatingButtonStroke.Transparency = 1
  trackConn(
    context.refs.floatingButton
      :GetPropertyChangedSignal("BackgroundTransparency")
      :Connect(function() context.refs.floatingButtonStroke.Transparency = context.refs.floatingButton.BackgroundTransparency end)
  )
  UIState.btnIsDragging = makeDraggable(context.refs.floatingButton, context.refs.floatingButton, function()
    context.setConfigValue("BtnX", context.refs.floatingButton.Position.X.Offset)
    context.setConfigValue("BtnY", context.refs.floatingButton.Position.Y.Offset)
  end)
  trackConn(context.refs.floatingButton.Activated:Connect(function()
    if UIState.btnIsDragging() then
      return
    end
    togglePanel()
  end))
  context.refs.configPanel = inst("CanvasGroup", {
    Name = "ExodusPanel",
    Active = true,
    Size = UDim2.new(0, PW, 0, PH),
    Position = panelPos(),
    BackgroundColor3 = C.bg,
    BackgroundTransparency = 0.03,
    GroupTransparency = 0,
    Visible = false,
    ZIndex = context.theme.LAYERS.panel,
    ClipsDescendants = true,
    Parent = context.refs.screenGui,
  })
  corner(context.refs.configPanel, 16)
  stroke(context.refs.configPanel, nil, 1.5)
  context.refs.particleLayer = inst("Frame", {
    Name = "ParticleLayer",
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    ZIndex = 4,
    ClipsDescendants = true,
    Parent = context.refs.configPanel,
  })
  local particlePanel = context.refs.configPanel
  local particleScope
  local function refreshParticles()
    local visible = particlePanel.Visible and context.refs.screenGui.Enabled and not UIState.closing
    if visible == (particleScope ~= nil) then
      return
    end
    if particleScope then
      particleScope.destroy()
      particleScope = nil
    end
    for tween in pairs(particles) do
      if visible then
        tween:Play()
      else
        tween:Pause()
      end
    end
    if visible then
      local owner = context.scope.child()
      particleScope = owner
      local function emit()
        if not context.options.effectsEnabled or context.options.effectsEnabled() then
          spawnParticle()
        end
        owner.delay(math.random() * 0.6 + 0.15, emit)
      end
      owner.delay(math.random() * 0.6 + 0.15, emit)
    end
  end
  context.scope.connect(particlePanel:GetPropertyChangedSignal("Visible"), refreshParticles)
  context.scope.connect(context.refs.screenGui:GetPropertyChangedSignal("Enabled"), refreshParticles)
  context.scope.add(function() table.clear(particles) end)
  refreshParticles()
  context.refs.titleBar = inst("Frame", {
    Size = UDim2.new(1, 0, 0, TITLE_H),
    BackgroundColor3 = C.header,
    Active = true,
    ZIndex = 6,
    Parent = context.refs.configPanel,
  })
  corner(context.refs.titleBar, 16)
  local header = context.deps.Header.create(context, context.refs.titleBar)
  local dragHandles = { header.title }
  local edge = CONFIG.DRAG_EDGE
  local borders = {
    { "Top", UDim2.new(), UDim2.new(1, 0, 0, edge) },
    { "Bottom", UDim2.new(0, 0, 1, -edge), UDim2.new(1, 0, 0, edge) },
    { "Left", UDim2.fromOffset(0, edge), UDim2.new(0, edge, 1, -edge * 2) },
    { "Right", UDim2.new(1, -edge, 0, edge), UDim2.new(0, edge, 1, -edge * 2) },
  }
  for _, border in ipairs(borders) do
    dragHandles[#dragHandles + 1] = inst("Frame", {
      Name = "PanelDrag" .. border[1],
      Position = border[2],
      Size = border[3],
      BackgroundTransparency = 1,
      Active = true,
      Selectable = false,
      ZIndex = 20,
      Parent = context.refs.configPanel,
    })
  end
  makeDraggable(
    dragHandles,
    context.refs.configPanel,
    function() Utils.setConfig({ PanelX = context.refs.configPanel.Position.X.Offset, PanelY = context.refs.configPanel.Position.Y.Offset }) end,
    false,
    nil,
    nil,
    nil,
    function() return not context.kit.suspended end
  )
  context.refs.minimizeButton = inst("TextButton", {
    Name = "MinimizePanel",
    Size = UDim2.new(0, 30, 0, 30),
    Position = UDim2.new(1, -PAD - 30, 0.5, -15),
    BackgroundColor3 = C.btnDark,
    BackgroundTransparency = 0.3,
    Text = "",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 14,
    Font = Enum.Font.GothamBold,
    ZIndex = 7,
    Parent = header.buttons,
  })
  context.refs.minimizeButton.LayoutOrder = 4
  corner(context.refs.minimizeButton, 8)
  stroke(context.refs.minimizeButton, nil, 1)
  context.kit.icon(context.refs.minimizeButton, "minimize")
  trackConn(context.refs.minimizeButton.MouseEnter:Connect(function() twPlay(context.refs.minimizeButton, "feedback", { BackgroundTransparency = 0 }) end))
  trackConn(context.refs.minimizeButton.MouseLeave:Connect(function() twPlay(context.refs.minimizeButton, "feedback", { BackgroundTransparency = 0.3 }) end))
  trackConn(context.refs.minimizeButton.Activated:Connect(function()
    if UIState.panelOpen then
      togglePanel()
    end
  end))
  local pageButtons = {}
  for index, definition in ipairs(context.options.headerButtons or {}) do
    local item = inst("TextButton", {
      Name = "Header_" .. tostring(definition.id or index),
      Size = UDim2.fromOffset(30, 30),
      BackgroundColor3 = C.btnDark,
      BackgroundTransparency = 0.3,
      Text = "",
      ZIndex = 9,
      LayoutOrder = index,
      Parent = header.buttons,
    })
    corner(item, 8)
    stroke(item, nil, 1)
    context.kit.icon(item, definition.icon)
    trackConn(item.Activated:Connect(function()
      if definition.page then
        context.pages.toggle(definition.page)
      elseif definition.onClick then
        definition.onClick()
      end
    end))
    pageButtons[#pageButtons + 1] = { button = item, page = definition.page }
  end
  context.refs.killBtn = inst("TextButton", {
    Size = UDim2.new(0, 124, 0, 26),
    Position = UDim2.new(1, -PAD - 124, 1, -PAD - 26),
    BackgroundColor3 = C.redDark,
    BackgroundTransparency = 0.15,
    Text = context.options.closeText or "Fechar",
    TextColor3 = Color3.fromRGB(255, 200, 200),
    TextSize = 11,
    Font = Enum.Font.GothamBold,
    ZIndex = 7,
    Parent = context.refs.configPanel,
  })
  corner(context.refs.killBtn, 6)
  stroke(context.refs.killBtn, nil, 1)
  trackConn(context.refs.killBtn.Activated:Connect(function() context.lifecycle.animateClose("close") end))
  context.refs.reloadButton = makeBtn("Reiniciar", 0, 0, 124, 26, context.refs.configPanel, C.btnBlue)
  context.refs.reloadButton.Name = "ReloadWindow"
  context.refs.reloadButton.Visible = type(context.deps.Controls.onReload) == "function"
  context.refs.reloadButton.Position = UDim2.new(1, -PAD - 256, 1, -PAD - 26)
  context.refs.reloadButton.TextSize = 11
  trackConn(context.refs.reloadButton.Activated:Connect(function() context.lifecycle.animateClose("reload") end))
  local previous = inst("TextButton", {
    Name = "PreviousPage",
    Size = UDim2.new(0, 32, 0, 26),
    Position = UDim2.new(0, PAD, 1, -PAD - 26),
    BackgroundColor3 = C.btnDark,
    Text = "",
    TextColor3 = C.text,
    TextSize = 20,
    Font = Enum.Font.GothamBold,
    ZIndex = 7,
    Parent = context.refs.configPanel,
  })
  local pageLabel = inst("TextLabel", {
    Name = "PageLabel",
    Size = UDim2.new(0, 82, 0, 26),
    Position = UDim2.new(0, PAD + 34, 1, -PAD - 26),
    BackgroundTransparency = 1,
    Text = "",
    TextColor3 = C.text,
    TextSize = 9,
    Font = Enum.Font.GothamBold,
    ZIndex = 7,
    Parent = context.refs.configPanel,
  })
  local nextPage = inst("TextButton", {
    Name = "NextPage",
    Size = UDim2.new(0, 32, 0, 26),
    Position = UDim2.new(0, PAD + 118, 1, -PAD - 26),
    BackgroundColor3 = C.btnDark,
    Text = "",
    TextColor3 = C.text,
    TextSize = 20,
    Font = Enum.Font.GothamBold,
    ZIndex = 7,
    Parent = context.refs.configPanel,
  })
  corner(previous, 6)
  corner(nextPage, 6)
  local previousIcon = context.kit.icon(previous, "chevron", { Rotation = 90 })
  local nextIcon = context.kit.icon(nextPage, "chevron", { Rotation = -90 })
  local function updateNavigation(state)
    pageLabel.Text = state.utility and state.title or tostring(state.index) .. "/" .. tostring(state.count) .. " " .. state.title
    previous.Visible = not state.utility
    nextPage.Visible = not state.utility
    previous.Active = state.index ~= nil and state.index > 1
    previous.Selectable = previous.Active
    nextPage.Active = state.index ~= nil and state.index < state.count
    nextPage.Selectable = nextPage.Active
    previousIcon.ImageTransparency = previous.Active and 0 or 0.7
    nextIcon.ImageTransparency = nextPage.Active and 0 or 0.7
    for _, entry in ipairs(pageButtons) do
      entry.button.BackgroundColor3 = state.id == entry.page and C.accent or C.btnDark
    end
  end
  trackConn(previous.Activated:Connect(function() context.pages.step(-1) end))
  trackConn(nextPage.Activated:Connect(function() context.pages.step(1) end))
  local iconGeneration = 0
  local floatingIcon = inst("ImageLabel", {
    Name = "HubIcon",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromScale(0.68, 0.68),
    BackgroundTransparency = 1,
    ImageColor3 = C.icon,
    ScaleType = Enum.ScaleType.Fit,
    Visible = false,
    ZIndex = 11,
  }, context.refs.floatingButton)
  trackConn(
    context.refs.floatingButton
      :GetPropertyChangedSignal("TextTransparency")
      :Connect(function() floatingIcon.ImageTransparency = context.refs.floatingButton.TextTransparency end)
  )
  local iconPending = false
  local function setIcon(image)
    iconGeneration += 1
    iconPending = type(image) == "string" and image ~= ""
    local generation = iconGeneration
    local function apply(value)
      floatingIcon.Image, floatingIcon.Visible = value or "", value ~= nil
      floatingIcon.ImageTransparency = context.refs.floatingButton.TextTransparency
      context.refs.floatingButton.Text = value and "" or context.brand.name:sub(1, 1)
      header.setIcon(value)
    end
    apply(nil)
    if not iconPending then
      return
    end
    floatingIcon.Image, header.icon.Image = image, image
    local failed, ready = false, false
    local function success()
      if ready or failed or generation ~= iconGeneration or not context.scope.alive then
        return
      end
      ready, iconPending = true, false
      apply(image)
      if UIState.initializing then
        header.icon.ImageTransparency = 0
        return
      end
      floatingIcon.ImageTransparency, header.icon.ImageTransparency = 1, 1
      twPlay(floatingIcon, "control", { ImageTransparency = context.refs.floatingButton.TextTransparency })
      twPlay(header.icon, "control", { ImageTransparency = 0 })
    end
    local function failure()
      if failed or generation ~= iconGeneration or not context.scope.alive then
        return
      end
      failed, iconPending = true, false
      apply(nil)
      Utils.recordError("UI.Icon", "Image failed to load: " .. image)
      context.notifications.toast("Ícone: não foi possível carregar a imagem.", true)
    end
    context.scope.defer(function()
      if generation ~= iconGeneration or not context.scope.alive then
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
    context.scope.delay(8, function()
      if context.scope.alive and generation == iconGeneration and not ready then
        failure()
      end
    end)
  end
  local function present(beforePresent)
    local runService = game:GetService("RunService")
    while iconPending and context.scope.alive do
      runService.Heartbeat:Wait()
    end
    if not context.scope.alive then
      return false
    end
    if beforePresent then
      beforePresent()
    end
    local button = context.refs.floatingButton
    button.Size = UDim2.fromOffset(BTN_SIZE, BTN_SIZE)
    button.Visible = true
    runService.Heartbeat:Wait()
    if not context.scope.alive then
      return false
    end
    context.updateResponsiveScale()
    local position = button.Position
    button.Position = position + UDim2.fromOffset(0, 12)
    button.Size = UDim2.fromOffset(BTN_SIZE * 0.7, BTN_SIZE * 0.7)
    button.BackgroundTransparency, button.TextTransparency = 1, 1
    context.refs.screenGui.Enabled = true
    UIState.btnTween = twPlay(button, "panel", {
      Position = position,
      Size = UDim2.fromOffset(BTN_SIZE, BTN_SIZE),
      BackgroundTransparency = 0.1,
      TextTransparency = 0,
    })
    if UIState.btnTween then
      UIState.btnTween.Completed:Wait()
    end
    if not context.scope.alive then
      return false
    end
    UIState.initializing = false
    return true
  end
  return { toggle = togglePanel, updateNavigation = updateNavigation, setIcon = setIcon, present = present }
end

-- contract
Controller.__contract = { provides = { "setup", "create" }, requires = {} }

return Controller
