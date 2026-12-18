-- [[ interface ]]
--!optimize 2
-- @modules ui

-- module
local ExodusUI = {}
local active
local configuredDependencies
local pendingPages, pendingValues = {}, {}
local configuredIcon, iconOverride

-- configuration

-- public-components
local Components = {}
ExodusUI.Components = Components

-- composition
local mount
local function mountContent(options, preview, scope)
  local deps = table.clone(assert(configuredDependencies, "UI library is not initialized"))
  deps.State, deps.Model, deps.Controls = options.state, options.model, options.controls
  deps.BeforePresent, deps.Information = options.beforePresent, options.information
  deps.YieldWork = options.yieldWork
  deps.Desktop = options.desktop
  deps.MiniScale = options.miniScale
  deps.MiniLocked = options.miniLocked
  deps.MiniAllowed = options.miniAllowed
  if active then
    active.destroy(preview ~= nil)
    active = nil
  end
  local context = deps.Context.create(deps, preview and preview.deviceDesktop, scope)
  context.options, context.handle, context.mount = options, options.handle, mount
  table.clear(Components)
  for name in pairs(context.kit.Components) do
    Components[name] = function(parent, options)
      assert(active and active.scope.alive, "UI is not initialized")
      return active.kit.Components[name](parent, options)
    end
  end
  context.brand = { name = options.name or "Exodus", author = options.author or "", version = options.version }
  active = context
  scope.add(function()
    if active == context then
      active = nil
    end
  end)
  local hubUI = table.clone(options.definition)
  hubUI.pages = deps.Localization.localize(hubUI.pages)
  hubUI.miniBalls = deps.Localization.localize(hubUI.miniBalls)
  -- Reject invalid page declarations before creating floating controls.
  deps.UIPages.validate(hubUI.pages, context.kit.Components)
  context.hasConditions = options.conditionsEnabled ~= false
  context.inputDefinition = hubUI.input or {}
  context.abilityKeys = hubUI.abilityKeys or {}
  context.miniBalls = hubUI.miniBalls or {}
  context.miniOccluder = hubUI.miniOccluder
  context.notifications = deps.Notifications.create(context)
  context.notifications.layer()
  context.cornerNotifications = deps.CornerNotifications.create(context)
  context.floating = deps.Floating.create(context)
  context.window = deps.Window.create(context)
  if iconOverride then
    context.window.setIcon(configuredIcon)
  else
    context.window.setIcon(deps.Theme.tokens.ICON)
  end
  deps.Telemetry.create(context)
  context.lifecycle = deps.Lifecycle.create(context)
  local rebuildQueued = false
  local function rebuild(reset)
    if rebuildQueued then
      return
    end
    rebuildQueued = true
    local owner = context.refs.screenGui
    local wasOpen, snapshot = context.state.panelOpen, context.pages.snapshot()
    context.scope.defer(function()
      if not context.scope.alive or not owner.Parent or context.state.closing then
        return
      end
      local ok, reason = context.mount(options, { snapshot = not reset and snapshot or nil, open = wasOpen, deviceDesktop = context.state.deviceDesktop })
      if not ok then
        warn("[Exodus] Falha ao atualizar interface: " .. tostring(reason))
      end
    end)
  end
  context.rebuild = rebuild
  context.actions = (options.actionsFactory or deps.Commands.create)({
    scope = context.kit.scope,
    utils = deps.State,
    actionFactory = hubUI.createActions,
    actions = options.actions,
    controls = deps.Controls,
    desktop = context.state.desktop,
    notify = context.notifications.toast,
    persistent = function(...) return ExodusUI.notify(...) end,
    setPrimaryActive = context.floating.setPrimaryActive,
    showPrimary = context.floating.showPrimary,
    rebuild = rebuild,
    abilitiesEnabled = deps.Model.conditionsEnabled,
  })
  context.pages = deps.UIPages.create(context.kit, context.refs.configPanel, hubUI.pages, {
    yieldWork = options.yieldWork,
    desktop = context.state.desktop,
    capabilities = options.capabilities or {},
    touchEnabled = context.services.UIS.TouchEnabled == true,
    inputMode = context.state.inputMode,
    compactColumns = context.viewport().X < 600,
    read = deps.State.getConfigValue,
    write = deps.State.setConfig,
    resolve = context.actions.resolve,
    onComponent = context.actions.attach,
    onError = function(name, reason, title)
      deps.State.recordError("UI." .. tostring(name), reason)
      context.notifications.toast("Falha ao carregar " .. tostring(title) .. ".", true)
    end,
    abilitiesEnabled = deps.Model.conditionsEnabled,
    onNavigate = context.window.updateNavigation,
  })
  if options.information then
    deps.Details.create(context)
  end
  context.floating.refreshAbilities()
  context.updateResponsiveScale()
  deps.Input.create(context)
  deps.Assists.create(context)
  if preview and preview.snapshot then
    context.pages.restore(preview.snapshot)
  end
  context.scope.add(deps.Model.observeState(function()
    local primary = context.inputDefinition.primary
    local manual = primary and deps.Controls[primary.read] and deps.Controls[primary.read]() or false
    if context.state.primaryActive ~= manual then
      context.floating.setPrimaryActive(manual)
    end
    context.actions.refreshStates()
  end))
  context.scope.add(deps.State.observeConfig(function(changes)
    context.floating.sync(changes)
    context.actions.refreshStates()
  end))
  if options.desktop and options.desktop.observe then
    context.scope.add(options.desktop.observe(function() rebuild() end))
  end
  local compactColumns = context.viewport().X < 600
  context.onViewportChanged = function(size)
    if context.scope.alive and (size.X < 600) ~= compactColumns then
      rebuild()
    end
  end
  local function updateInputMode()
    if not context.scope.alive or deps.InputMode.get() == context.state.inputMode then
      return
    end
    if context.state.keyCapture then
      return
    end
    local previous = context.state.inputMode
    context.state.inputMode = deps.InputMode.get()
    if (previous == "touch") ~= (context.state.inputMode == "touch") then
      rebuild()
    end
  end
  for _, property in ipairs({ "PreferredInput", "KeyboardEnabled", "MouseEnabled", "TouchEnabled", "GamepadEnabled" }) do
    local ok, signal = pcall(function() return context.services.UIS:GetPropertyChangedSignal(property) end)
    if ok and signal then
      context.scope.connect(signal, updateInputMode)
    end
  end
  context.scope.connect(context.services.UIS.LastInputTypeChanged, updateInputMode)
  context.scope.add(deps.Localization.observe(function() rebuild() end))
  if active ~= context or not context.scope.alive or not context.window.present(not preview and deps.BeforePresent or nil) then
    return false, "UI initialization canceled"
  end
  context.floating.sync()
  if preview and preview.open then
    context.window.toggle()
  end
  return true
end

mount = function(options, preview)
  local deps = assert(configuredDependencies, "UI library is not initialized")
  local scope = deps.Runtime.scope()
  local ok, result, reason = xpcall(
    function() return mountContent(options, preview, scope) end,
    function(failure) return debug.traceback(tostring(failure), 2) end
  )
  if not ok or result ~= true then
    scope.destroy()
    return false, ok and reason or result
  end
  active.mount = mount
  return true
end

function ExodusUI.notify(...)
  if active and active.scope.alive then
    return active.notifications.persistent(...)
  end
  return false
end

function ExodusUI.notifyCorner(title, message, options)
  if active and active.scope.alive then
    return active.cornerNotifications.show(title, message, options)
  end
  return false
end

function ExodusUI.createMini(definition)
  assert(active and active.scope.alive, "UI is not initialized")
  return active.floating.add(definition)
end

function ExodusUI.isInputCaptured()
  return active ~= nil and active.scope.alive and (active.state.keyCapture == true or active.state.panelOpen == true or active.kit.suspended == true)
end

function ExodusUI.setup(deps)
  for alias in pairs(ExodusUI.__contract.requires) do
    assert(type(deps[alias]) == "table", "Missing UI dependency: " .. alias)
  end
  configuredDependencies = deps
  return true
end
local function pageBuilder(definition, changed, state, blockOnly)
  local page = {}
  function page.addBlock(block)
    assert(not blockOnly, "Page blocks cannot contain nested blocks")
    assert(type(block) == "table" and type(block.title) == "string", "Page block requires a title")
    block = table.clone(block)
    assert(block.blocks == nil, "Page blocks cannot contain nested blocks")
    block.columns = block.columns or 1
    block.sections = table.clone(block.sections or {})
    definition.blocks = table.clone(definition.blocks or {})
    definition.blocks[#definition.blocks + 1] = block
    changed()
    return pageBuilder(block, changed, state, true)
  end
  function page.addSection(section)
    section = table.clone(section or {})
    section.components = table.clone(section.components or {})
    definition.sections = definition.sections or {}
    definition.sections[#definition.sections + 1] = section
    changed()
    local target = {}
    function target.add(kind, component)
      component = table.clone(component or {})
      component.kind = kind
      section.components[#section.components + 1] = component
      changed()
      local alive = true
      local function update(field, value)
        assert(alive, "Control is destroyed")
        component[field] = value
        changed()
        return true
      end
      return {
        isAlive = function() return alive end,
        getValue = function()
          assert(alive, "Control is destroyed")
          return state.read(component.key, component.value)
        end,
        setValue = function(value)
          assert(alive, "Control is destroyed")
          if component.key then
            return state.write(component.key, value)
          end
          return update("value", value)
        end,
        setEnabled = function(value) return update("enabled", value == true) end,
        setText = function(value) return update("title", tostring(value)) end,
        destroy = function()
          if not alive then
            return
          end
          alive = false
          local index = table.find(section.components, component)
          if index then
            table.remove(section.components, index)
          end
          changed()
        end,
      }
    end
    return setmetatable(target, {
      __index = function(_, kind)
        return function(component) return target.add(kind, component) end
      end,
    })
  end
  return page
end
function ExodusUI.create(options)
  options = options or {}
  options = table.clone(options)
  local state, clearState = assert(configuredDependencies, "UI library is not initialized").StateAdapter.create(options)
  options.state = state
  local function emptyObserver()
    return { Disconnect = function() end }
  end
  local model = table.clone(options.model or {})
  model.getAvailability = model.getAvailability or function() return true end
  model.getChoices = model.getChoices or function() return {} end
  model.getReadouts = model.getReadouts or function() return {} end
  model.getVisibility = model.getVisibility or function() return {} end
  model.conditionsEnabled = model.conditionsEnabled or function() return true end
  model.observeState = model.observeState or emptyObserver
  options.model, options.controls = model, options.controls or {}
  options.definition = table.clone(options.definition or { pages = options.pages or {}, miniBalls = options.mini or {} })
  options.definition.pages = table.clone(options.definition.pages or {})
  for _, page in ipairs(pendingPages) do
    options.definition.pages[#options.definition.pages + 1] = page
  end
  pendingPages = {}
  if next(pendingValues) then
    state.setConfig(pendingValues)
    pendingValues = {}
  end
  if #options.definition.pages == 0 then
    options.definition.pages = { { id = "__empty", title = "", columns = 1, sections = {} } }
  end
  local ok, reason = mount(options)
  assert(ok, reason)
  local owner = active
  local function live()
    assert(active and active.options == options and active.scope.alive, "Window is destroyed")
    return active
  end
  local handle = {
    Components = setmetatable({}, { __index = function(_, key) return live().kit.Components[key] end }),
    notify = function(...) return live().notifications.persistent(...) end,
    notifyCorner = function(...) return live().cornerNotifications.show(...) end,
    createMini = function(...) return live().floating.add(...) end,
    openModal = function(definition) return live().kit.openModal(definition) end,
    confirm = function(...)
      live()
      return ExodusUI.confirm(...)
    end,
    destroy = function()
      clearState()
      if active and active.options == options then
        active.destroy()
        active = nil
      end
    end,
    toggle = function() return live().window.toggle() end,
    fade = function() return live().lifecycle.fade() end,
    snapshot = function() return live().pages.snapshot() end,
    restore = function(value) return live().pages.restore(value) end,
    setReadout = function(...) return live().pages.setReadout(...) end,
    getControl = function(...) return live().pages.getControl(...) end,
  }
  options.handle = handle
  function handle.addPage(definition)
    assert(type(definition) == "table" and type(definition.id) == "string", "Page definition required")
    local pages = options.definition.pages
    if pages[1] and pages[1].id == "__empty" then
      table.remove(pages, 1)
    end
    for _, page in ipairs(pages) do
      assert(page.id ~= definition.id, "Duplicate page: " .. definition.id)
    end
    live()
    definition = table.clone(definition)
    definition.title, definition.columns = definition.title or definition.id, definition.columns or 1
    definition.sections = table.clone(definition.sections or {})
    pages[#pages + 1] = definition
    if active and active.options == options and active.scope.alive then
      active.rebuild()
    end
    return pageBuilder(definition, function()
      if active and active.options == options and active.scope.alive then
        active.rebuild()
      end
    end, { read = state.getConfigValue, write = function(key, value) return state.setConfig({ [key] = value }) end })
  end
  owner.handle = handle
  if options.icon then
    ExodusUI.setIcon(options.icon)
  end
  return handle
end
function ExodusUI.teardown()
  if active then
    active.destroy()
    active = nil
  end
  pendingPages, pendingValues = {}, {}
  table.clear(Components)
  return true
end
function ExodusUI.addPage(definition)
  if active and active.scope.alive and active.handle then
    return active.handle.addPage(definition)
  end
  definition = table.clone(definition)
  definition.title, definition.columns = definition.title or definition.id, definition.columns or 1
  definition.sections = table.clone(definition.sections or {})
  for _, page in ipairs(pendingPages) do
    assert(page.id ~= definition.id, "Duplicate page: " .. tostring(definition.id))
  end
  pendingPages[#pendingPages + 1] = definition
  return pageBuilder(definition, function()
    if active and active.scope.alive then
      active.rebuild()
    end
  end, {
    read = function(key, fallback)
      if active then
        return active.options.state.getConfigValue(key, fallback)
      end
      local value = pendingValues[key]
      if value == nil then
        return fallback
      end
      return value
    end,
    write = function(key, value)
      if active then
        return active.options.state.setConfig({ [key] = value })
      end
      pendingValues[key] = value
      return true
    end,
  })
end
function ExodusUI.createWorldLabel(...) return assert(configuredDependencies, "Initialize the UI library").Markers.label(...) end
function ExodusUI.createWorldBillboard(...) return assert(configuredDependencies, "Initialize the UI library").Markers.billboard(...) end
function ExodusUI.createWorldHighlight(...) return assert(configuredDependencies, "Initialize the UI library").Markers.highlight(...) end
function ExodusUI.destroyWorldMarker(...) return assert(configuredDependencies, "Initialize the UI library").Markers.destroy(...) end
function ExodusUI.openModal(definition)
  assert(active and active.scope.alive, "UI is not initialized")
  return active.kit.openModal(definition)
end
function ExodusUI.confirm(definition)
  definition = table.clone(definition or {})
  definition.title = definition.title or "Confirmar ação"
  definition.actions = definition.actions
    or {
      { id = "cancel", label = "Cancelar" },
      { id = "confirm", label = definition.confirmText or "Confirmar", primary = true },
    }
  definition.confirmText = nil
  return ExodusUI.openModal(definition)
end
function ExodusUI.setIcon(image)
  assert(image == nil or type(image) == "string" or type(image) == "number", "Icon must be an asset id or image URI")
  if type(image) == "number" or (type(image) == "string" and image:match("^%d+$")) then
    image = "rbxassetid://" .. tostring(image)
  end
  if image == "" then
    image = nil
  end
  configuredIcon, iconOverride = image, true
  if active and active.scope.alive then
    active.window.setIcon(image)
  end
  return true
end

-- contract
ExodusUI.__contract = {
  access = { default = "ui.use", methods = { setup = "lifecycle.write", create = "ui.use", createMini = "ui.use", addPage = "ui.use" } },
  requires = {
    Primitives = "uiprimitives",
    StateAdapter = "uistate",
    Localization = "uilocalization",
    InputMode = "uiinputmode",
    Markers = "uiworldmarkers",
    UIKit = "uikit",
    UIPages = "uipages",
    Commands = "uicommands",
    Runtime = "uiruntime",
    Theme = "uitheme",
    Appearance = "uiappearance",
    Context = "uicontext",
    Window = "uiwindow",
    Header = "uiheader",
    Floating = "uifloating",
    Notifications = "uinotificationview",
    Surface = "uisurface",
    CornerNotifications = "uicornernotification",
    Telemetry = "uitelemetry",
    Input = "uiinput",
    Assists = "uiassists",
    Lifecycle = "uilifecycle",
    Details = "uidetails",
    NotificationPolicy = "uinotifications",
  },
  requiresMethods = {
    Primitives = { "instance" },
    StateAdapter = { "create" },
    Localization = { "localize", "observe", "translate" },
    InputMode = { "get" },
    Markers = { "label", "billboard", "highlight", "destroy" },
    UIKit = { "create" },
    UIPages = { "create", "validate" },
    Commands = { "create" },
    Runtime = { "scope", "motion", "isVisible", "mountLayer", "every" },
    Appearance = { "notification", "updateNotification" },
    Context = { "create" },
    Window = { "create" },
    Header = { "create" },
    Floating = { "create" },
    Notifications = { "create" },
    Surface = { "create", "duration" },
    CornerNotifications = { "create" },
    Telemetry = { "create" },
    Input = { "create" },
    Assists = { "create" },
    Lifecycle = { "create" },
    Details = { "create" },
    NotificationPolicy = { "shouldShow" },
  },
  requiresData = { Theme = { "tokens" } },
  data = { "Components" },
  provides = {
    "setup",
    "teardown",
    "create",
    "createMini",
    "isInputCaptured",
    "addPage",
    "notify",
    "notifyCorner",
    "setIcon",
    "createWorldLabel",
    "createWorldBillboard",
    "createWorldHighlight",
    "destroyWorldMarker",
    "openModal",
    "confirm",
  },
}
return ExodusUI
