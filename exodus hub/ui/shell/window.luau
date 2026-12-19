-- [[ window ]]
--!optimize 2

-- state
local Theme = import("ui/theme/theme")
local Spec = import("ui/foundation/spec")
local State = import("ui/foundation/state")
local Kit = import("ui/kit/kit")
local Pages = import("ui/pages/pages")
local Panel = import("ui/shell/panel")
local Minis = import("ui/shell/minis")
local Readouts = import("ui/shell/readouts")
local Input = import("ui/shell/input")
local Notifications = import("ui/overlay/notifications")
local Icons = import("ui/theme/icons")
local Locale = import("ui/foundation/localization")
local T = Theme.current
local UIS = game:GetService("UserInputService")
local Window = {}

-- create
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

  -- conditions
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
  local notifySystem = Notifications.create({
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

  -- build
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

    -- gui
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

    -- responsive
    refs.responsiveScale = inst("UIScale", { Scale = 1 }, refs.screenGui)
    local compactColumns = viewport().X < 600
    local function updateResponsiveScale()
      local size = viewport()
      if size.X <= 0 or size.Y <= 0 then
        return
      end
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

    -- panel
    local env = {
      kit = kit,
      refs = refs,
      state = state,
      buildScope = buildScope,
      instance = instance,
      brand = brand,
      declarations = declarations,
      api = api,
      handle = handle,
      notifySystem = notifySystem,
      write = write,
      viewport = viewport,
      panelW = panelW,
      panelH = panelH,
      yieldWork = yieldWork,
      inputMode = inputMode,
      playerGui = playerGui,
      inputDefinition = inputDefinition,
      desktop = desktop,
      closing = function()
        return closing
      end,
      rebuild = function(...)
        return rebuild(...)
      end,
      current = function()
        return current
      end,
      presented = function()
        return presented
      end,
    }
    Panel.install(env)

    -- pages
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
      onNavigate = env.nav.update,
      onError = function(name, reason, title)
        state.recordError("UI." .. tostring(name), reason)
        notifySystem.toast("Falha ao carregar " .. tostring(title) .. ".", true)
      end,
    })
    instance.pages.resize(panelW, panelH)
    yieldWork()

    -- minis
    instance.floating = Minis.create({
      kit = kit,
      api = api,
      state = state,
      scope = buildScope,
      screenGui = refs.screenGui,
      refs = refs,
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
    Readouts.create(env)
    Input.create(env)

    -- focus
    env.nav.bindFocus()
    buildScope.add(state.observe(function()
      instance.floating.sync()
      kit.refreshStates()
      local manual = instance.readPrimary()
      if instance.primaryActive ~= manual then
        instance.primaryActive = manual
      end
    end))
    if api.onStateChanged then
      local disconnect = api.onStateChanged(function()
        if buildScope.alive then
          local manual = instance.readPrimary()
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
    buildScope.add(Locale.observe(function()
      if current == instance and presented then
        rebuild()
      end
    end))
    buildScope.add(state.observe(function(changes)
      if
        changes
        and (changes.FloatingButtonSize ~= nil or changes.FloatingButtonShape ~= nil or changes.FloatingButtonTransparency ~= nil or changes.FloatingButtonInvisible ~= nil)
        and refs.floatingRoot
        and refs.floatingRoot.Visible
      then
        local size = instance.panelOpen and env.floatingOpenSize() or env.floatingSize()
        local current = refs.floatingRoot.Size.X.Offset
        if current ~= size then
          local delta = (current - size) / 2
          local pos = refs.floatingRoot.Position
          refs.floatingRoot.Position = UDim2.fromOffset(pos.X.Offset + delta, pos.Y.Offset + delta)
          write("BtnX", refs.floatingRoot.Position.X.Offset)
          write("BtnY", refs.floatingRoot.Position.Y.Offset)
          refs.floatingRoot.Size = UDim2.fromOffset(size, size)
        end
        env.applyFloatingInvisible()
        refs.floatingCorner.CornerRadius = UDim.new(0, env.floatingRadius())
        refs.floatingButton.BackgroundTransparency = instance.panelOpen and math.min(0.85, env.floatingTransparency() + 0.5) or env.floatingTransparency()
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

    -- icon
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
        env.header.setIcon(value, tint)
      end
      local function applyDefault()
        apply(Icons.resolveLogo())
      end
      if not iconPending then
        applyDefault()
        return
      end
      applyDefault()
      floatingIcon.Image, env.header.icon.Image = image, image
      local failed, ready = false, false
      local function success()
        if ready or failed or generation ~= iconGeneration or not buildScope.alive then
          return
        end
        ready, iconPending = true, false
        apply(image, T.Icon)
        floatingIcon.ImageTransparency, env.header.icon.ImageTransparency = 0, 0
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
          game:GetService("ContentProvider"):PreloadAsync({ floatingIcon, env.header.icon }, function(_, status)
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

    -- present
    function instance.present(beforePresent)
      if not buildScope.alive or closing then
        return false
      end
      if beforePresent then
        beforePresent()
      end
      local button = refs.floatingRoot
      local size = env.floatingSize()
      button.Size = UDim2.fromOffset(size, size)
      button.GroupTransparency = 0
      button.Visible = true
      refs.screenGui.Enabled = true
      updateResponsiveScale()
      instance.initializing = false
      instance.floating.resume()
      return true
    end
    local retired, retireDone, retireCallbacks = false, false, {}
    function instance.close(done)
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

  -- rebuild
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

  -- recovery
  local function recover()
    if not presented or closing or destroyed or rebuildQueued or not current then
      return
    end
    local playerGui = api.player:FindFirstChildOfClass("PlayerGui")
    if not playerGui then
      return
    end
    local screenGui = current.refs.screenGui
    local miniLayer = current.refs.miniLayer
    if screenGui.Parent ~= playerGui or not screenGui.Enabled or miniLayer and miniLayer.Parent ~= playerGui then
      rebuild()
    else
      current.updateResponsiveScale()
    end
  end
  scope.connect(UIS.WindowFocused, recover)
  State.every(scope, 1, recover)

  -- handle
  function handle.present()
    if presented then
      return true
    end
    local beforePresent = declarations.beforePresent or api.beforePresent
    local shown = current.present(beforePresent)
    presented = shown == true
    return shown
  end
  function handle.close(done)
    done = done or function() end
    closing = true
    if not pcall(current.close, done) then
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
