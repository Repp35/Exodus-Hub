-- [[ bootstrap ]]
--!optimize 2
-- @modules bootstrap

local Bootstrap = {}
function Bootstrap.setup() return true end
function Bootstrap.prepare(loaded, manifest)
  -- Complete owned configuration before permissions snapshot the contracts.
  for _, entry in ipairs(manifest) do
    local module = loaded[entry.name]
    local config = module.__config
    if config then
      config = table.clone(config)
      config.schema = table.clone(config.schema or {})
      config.defaults = table.clone(config.defaults or {})
      for key, kind in pairs(table.clone(config.schema)) do
        if kind == "miniScale" and key:sub(-5) == "Scale" and key ~= "MiniUIScale" then
          local lockKey = key .. "Locked"
          assert(config.schema[lockKey] == nil or config.schema[lockKey] == "boolean", "Invalid Mini UI lock: " .. lockKey)
          config.schema[lockKey] = "boolean"
          if config.defaults[lockKey] == nil then
            config.defaults[lockKey] = false
          end
        end
      end
      module.__config = config
    end
  end
  loaded.permissions.configure()
  for _, entry in ipairs(manifest) do
    loaded.permissions.validate(entry.name, loaded[entry.name], entry.path)
  end
  return loaded.modulelinker.order(manifest, loaded)
end

function Bootstrap.start(loaded, order, urls, profile, transport)
  loaded.gamecontext.configure(profile)
  profile = loaded.gamecontext.getProfile()
  local utils = loaded.utils
  local miniLocks = {}
  for _, module in pairs(loaded) do
    for key, kind in pairs(module.__config and module.__config.schema or {}) do
      if kind == "miniScale" and key:sub(-5) == "Scale" and key ~= "MiniUIScale" then
        miniLocks[key] = key .. "Locked"
      end
    end
  end
  local miniScale = loaded.options.bind("MiniUIScale")
  local miniLocked = loaded.options.bind("MiniUILocked")
  local miniAllowed = loaded.options.bind("MiniUIsAllowed")
  local boundary = loaded.gamescope.create(loaded, profile, { miniScale = miniScale, miniLocked = miniLocked, miniAllowed = miniAllowed })
  boundary.validateDefaults(profile.defaults)
  loaded.hubapi.configure(loaded, boundary)
  utils.configure(loaded.permissions.resolve("utils", loaded))
  utils.start()
  if type(_G.Exodus) == "table" then
    _G.Exodus.Utils = utils
  end
  loaded.status.configure(loaded, utils.recordError)
  utils.setLifecyclePhase("configuring")
  local installers, pages, sections = {}, {}, {}
  for _, name in ipairs(order) do
    if loaded[name].__contract.section then
      sections[#sections + 1] =
        { order = loaded[name].__contract.section, name = name, definition = loaded[name].definition, miniBalls = loaded[name].miniBalls }
    end
    if loaded[name].__contract.page then
      pages[#pages + 1] = { order = loaded[name].__contract.page, name = name, definition = loaded[name].definition }
    end
    if loaded[name].__contract.component == true then
      local path = assert(loaded.permissions.getPath(name))
      assert(path:sub(1, 14) == "ui/components/", "Component implementations belong to the UI library")
      assert(type(loaded[name].install) == "function", "Component installer missing: " .. name)
      installers[#installers + 1] = { install = loaded[name].install }
    end
  end
  loaded.uikit.configure(installers)
  table.sort(pages, function(a, b) return a.order < b.order or a.order == b.order and a.name < b.name end)
  local definitions = {}
  for _, page in ipairs(pages) do
    definitions[#definitions + 1] = page.definition
  end
  table.sort(sections, function(a, b) return a.order < b.order or a.order == b.order and a.name < b.name end)
  local universal, universalMinis = {}, {}
  for _, section in ipairs(sections) do
    universal[#universal + 1] = section.definition
    for _, mini in ipairs(section.miniBalls or {}) do
      universalMinis[#universalMinis + 1] = mini
    end
  end
  loaded.uiconfig.configure(definitions, universal, miniLocks)
  loaded.config.reset()
  for _, name in ipairs(order) do
    local module = loaded[name]
    if module.__config then
      local scope = boundary.configScope(name)
      local path = assert(loaded.permissions.getPath(name))
      local category = scope ~= "hub" and "game" or path:sub(1, 10) == "universal/" and "universal" or "config"
      local accepted, reason = loaded.config.register(name, module.__config, scope, category)
      assert(accepted, "Invalid configuration schema: " .. name .. " (" .. tostring(reason or "invalid fields, keys or defaults") .. ")")
    end
  end
  utils.setConfigModule(loaded.config)
  utils.setConfig(loaded.config.defaults({ player = utils.getLocalPlayer(), profile = boundary.profile }))
  utils.loadConfig()
  utils.setModuleURLs(urls)
  local binds = {}
  for _, name in ipairs(order) do
    local module = loaded[name]
    if module.__contract.bindCharacter then
      assert(type(module.bindCharacter) == "function" and type(module.detachCharacter) == "function", "Incomplete character contract: " .. name)
      binds[#binds + 1] = { name = name, bind = module.bindCharacter, detach = module.detachCharacter }
    end
  end
  utils.setLifecyclePhase("initializing")
  for _, name in ipairs(order) do
    local module = loaded[name]
    if name ~= "utils" and name ~= "config" and name ~= "uiconfig" then
      local deps = loaded.permissions.resolve(name, loaded)
      deps = boundary.dependencies(name, deps)
      if name == "character" then
        deps.characterBinds = binds
      end
      if type(module.teardown) == "function" then
        utils.trackGlobal(module.teardown)
      end
      local ok, reason = module.setup(deps)
      assert(ok == true, name .. ".setup: " .. tostring(reason))
      if transport.yieldWork then
        transport.yieldWork()
      end
    end
  end
  local catalogs = {}
  for _, name in ipairs(order) do
    if loaded[name].translations then
      catalogs[#catalogs + 1] = loaded[name].translations
    end
  end
  local function configureLanguage() loaded.uilocalization.configure(utils.getConfigValue("InterfaceLanguage"), catalogs) end
  configureLanguage()
  utils.trackGlobal(utils.observeConfig(function(changes)
    if changes.InterfaceLanguage ~= nil then
      configureLanguage()
    end
  end))
  local localizationService = game:GetService("LocalizationService")
  local signalOk, languageSignal = pcall(function() return localizationService:GetPropertyChangedSignal("RobloxLocaleId") end)
  if signalOk and languageSignal then
    utils.trackGlobal(languageSignal:Connect(function()
      if utils.getConfigValue("InterfaceLanguage") == "auto" then
        configureLanguage()
      end
    end))
  end
  -- Character callbacks activate after feature setup and detach before those
  -- features tear down, without changing the dependency graph.
  utils.untrackGlobal(loaded.character.teardown)
  utils.trackGlobal(loaded.character.teardown)
  assert(loaded.character.start() == true, "Character controller failed to start")
  utils.setDiagnosticsModules(loaded)
  local runtime, reason = loaded.runtime.bind(loaded, boundary, order, game:GetService("HttpService"), transport.report)
  assert(type(runtime) == "table", tostring(reason))
  local controls = loaded.hubapi.getControls()
  controls.onClose = function()
    _G.ExodusLoaderRecoveryToken = nil
    _G.ExodusShutdownReason = "close"
    return utils.stop()
  end
  controls.onReload = transport.reload
  controls.onResetCharacter = function()
    local player = utils.getLocalPlayer()
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then
      return false, "Personagem indisponível"
    end
    humanoid.Health = 0
    return true
  end

  for action, method in pairs({ onRejoin = "rejoin", onServerHop = "hop" }) do
    controls[action] = function()
      local function report(message) loaded.ui.notify(message, "server_navigation", "info", 5) end
      local ok, err = loaded.servers[method](report)
      if ok == false then
        utils.recordError("Servers", err)
        report(err)
      end
    end
  end
  local view
  utils.untrackGlobal(loaded.ui.teardown)
  utils.trackGlobal(function()
    if view then
      view.fade()
    end
    loaded.ui.teardown()
  end)
  local definition = loaded.hubapi.getUIConfig()
  definition.miniBalls = definition.miniBalls or {}
  local miniIds = {}
  for _, mini in ipairs(definition.miniBalls) do
    local id = assert(mini.id or mini.prefix, "Game Mini UI id required")
    assert(not miniIds[id], "Duplicate Mini UI: " .. id)
    miniIds[id] = true
  end
  for _, mini in ipairs(universalMinis) do
    local id = assert(mini.id or mini.prefix, "Universal Mini UI id required")
    assert(not miniIds[id], "Duplicate Mini UI: " .. id)
    miniIds[id] = true
    definition.miniBalls[#definition.miniBalls + 1] = mini
  end
  local composedPages = loaded.uiconfig.getPages(definition)
  definition.pages = composedPages
  view = loaded.ui.create({
    yieldWork = transport.yieldWork,
    name = utils.name(),
    author = utils.author(),
    version = profile.id == "universal" and utils.version() or profile.version,
    state = utils,
    desktop = loaded.options.bind("ForcePCUI"),
    miniScale = miniScale,
    miniLocked = miniLocked,
    miniAllowed = miniAllowed,
    effectsEnabled = function() return true end,
    headerButtons = { { id = "information", page = "information", icon = "information" }, { id = "config", page = "config", icon = "settings" } },
    controls = controls,
    definition = definition,
    beforePresent = transport.present,
    information = loaded.information,
    capabilities = { clashPrediction = loaded.hubapi.hasClashPrediction() },
    model = {
      getAvailability = loaded.hubapi.getAbilityAvailability,
      getChoices = loaded.hubapi.getChoices,
      getReadouts = loaded.hubapi.getReadouts,
      getVisibility = loaded.hubapi.getMiniVisibility,
      conditionsEnabled = loaded.hubapi.areAbilitiesEnabled,
      observeState = loaded.hubapi.observeState,
    },
    actionsFactory = function(context) return loaded.uiactions.create(context) end,
  })
  if type(_G.Exodus) == "table" then
    local options = {}
    for _, method in ipairs({ "get", "isEnabled", "describe", "observe", "bind" }) do
      options[method] = loaded.options[method]
    end
    _G.Exodus.Options = table.freeze(options)
  end
  loaded.updates.start(transport)
  loaded.autoexecute.start(transport)
  return true, runtime
end
Bootstrap.__contract = { provides = { "setup", "prepare", "start" }, requires = {} }
return Bootstrap
