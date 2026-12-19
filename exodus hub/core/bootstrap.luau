-- [[ bootstrap ]]
-- Runs everything, then presents the UI. Order: declarations -> config
-- schema -> config load -> services/character -> onLoad (universal, game)
-- -> pages composed -> window built hidden -> present + welcome.
-- The api handed to games/universal is permission by construction: only
-- the fields built here exist, UI internals never leave this module
-- (except the kind="custom" valve, which gets kit/theme/spec).
--!optimize 2

local Config = import("core/config")
local Session = import("core/session")
local SystemPages = import("core/system_pages")
local Compose = import("core/compose")
local Services = import("core/services")
local Character = import("core/character")
local Scheduler = import("core/scheduler")
local Env = import("core/env")
local Players = game:GetService("Players")

local Bootstrap = {}

local CORE_PUBLIC = {
  ["core/env"] = true,
  ["core/lifetime"] = true,
  ["core/scheduler"] = true,
  ["core/character"] = true,
  ["core/diagnostics"] = true,
  ["core/registry"] = true,
}

local function isDeclaration(value)
  return type(value) == "table"
    and (value.pages ~= nil or value.sections ~= nil or value.defaults ~= nil or value.onLoad ~= nil or value.minis ~= nil or value.miniBalls ~= nil)
end

local function namespaceOf(moduleId)
  return moduleId:match("^(.*)/[^/]+$") or ""
end

-- start(bundle, profile, transport) -> session
-- bundle: { revision, modules = { [id] = source }, games = { ... } }
-- profile: registry profile (id/title/module/...); a bare game id string
-- is also accepted. transport: { import, revision, entryURL, reload,
-- yieldWork } from the loader.
function Bootstrap.start(bundle, profile, transport)
  transport = transport or {}
  local importModule = assert(transport.import, "bootstrap requires transport.import")
  if type(profile) == "string" then
    profile = { id = profile, title = profile }
  end
  local session = Session.create(profile, transport)
  session.active = true
  _G.ExodusStop = session.stopHandle
  _G.ExodusSession = session

  local ok, result = xpcall(function()
    local yieldWork = transport.yieldWork or function() end

    -- Declarations: universal is a game like any other -- the integration
    -- that runs everywhere -- loaded from universal/init alongside the
    -- selected game, same format, same rules, no special path.
    local universalDeclaration = importModule("universal/init")
    assert(isDeclaration(universalDeclaration), "universal/init did not return a declaration")
    local universalOwner = { id = "universal/init", declaration = universalDeclaration, scope = "hub", category = "universal", owner = "universal/init" }
    yieldWork()

    local gameOwner
    if profile.id ~= "universal" and profile.module then
      local declaration = importModule(profile.module)
      assert(isDeclaration(declaration), "Game module did not return a declaration: " .. profile.module)
      gameOwner = { id = profile.module, declaration = declaration, scope = profile.id, category = "game", owner = profile.module }
      profile.title = declaration.title or profile.title
      profile.version = declaration.version or profile.version
      profile.author = declaration.author or profile.author
      profile.developers = declaration.developers or profile.developers
      profile.notification = profile.notification or declaration.notification
      session.author = profile.author or session.author
    end

    -- Config schema --------------------------------------------------------
    local owners = { { declaration = SystemPages.system, scope = "hub", category = "config", owner = "core/system_pages" }, universalOwner }
    if gameOwner then
      owners[#owners + 1] = gameOwner
    end
    -- Mini-ball scale/lock/visibility keys, generated like the old schema.
    for _, owner in ipairs(owners) do
      local generated, generatedKeys = {}, {}
      for _, mini in ipairs(owner.declaration.minis or owner.declaration.miniBalls or {}) do
        Compose.deriveMiniKeys(mini)
        if mini.scaleKey then
          generated[mini.scaleKey] = mini.scaleDefault or 1
          generated[mini.scaleKey .. "Locked"] = false
        end
        if mini.lockKey then
          generated[mini.lockKey] = false
        end
        if mini.visibleKey then
          generated[mini.visibleKey] = mini.visibleDefault or false
        end
        if mini.squareKey then
          generated[mini.squareKey] = mini.squareDefault ~= false
        end
        -- Declared defaults for these keys (registered first) win over
        -- the generated ones; derivation only fills the gaps.
        generated[mini.invisibleKey] = false
        generated[mini.movableKey] = true
        generated[mini.transparencyKey] = 0
        -- Position keys have no default (nil until the user moves the
        -- mini); register their kind so config.get/set accept them.
        if mini.xKey then
          generatedKeys[mini.xKey] = "position"
        end
        if mini.yKey then
          generatedKeys[mini.yKey] = "position"
        end
      end
      if next(generated) ~= nil or next(generatedKeys) ~= nil then
        owners[#owners + 1] =
          { declaration = { defaults = generated, keys = generatedKeys }, scope = owner.scope, category = owner.category, owner = owner.owner }
      end
    end
    local schema = Config.schema(owners)
    yieldWork()
    local config = Config.create(schema, profile.id)
    session.config = config

    local migrateFns = { SystemPages.migrate }
    for _, owner in ipairs(owners) do
      if type(owner.declaration.migrate) == "function" then
        migrateFns[#migrateFns + 1] = owner.declaration.migrate
      end
      if type(owner.declaration.migrateConfig) == "function" then
        migrateFns[#migrateFns + 1] = owner.declaration.migrateConfig
      end
    end
    local persistence = Config.persistence(config, session.scope, function(data)
      local changed = false
      for _, migrate in ipairs(migrateFns) do
        local okMigrate, resultMigrate = pcall(migrate, data)
        if okMigrate and resultMigrate then
          changed = true
        elseif not okMigrate then
          session.diagnostics.record("ConfigMigrate", resultMigrate)
        end
      end
      return changed
    end)
    -- Dynamic defaults (e.g. the game's own speed/gravity): applied before
    -- the saved file loads, so a saved value always wins.
    for _, owner in ipairs(owners) do
      if type(owner.declaration.resolveDefaults) == "function" then
        local okResolve, resolved = pcall(owner.declaration.resolveDefaults, { player = Players.LocalPlayer, profile = profile })
        if okResolve and type(resolved) == "table" then
          local patch = {}
          for key, value in pairs(resolved) do
            if config.has(key) and config.validate(key, value) then
              patch[key] = value
            end
          end
          if next(patch) ~= nil then
            config.set(patch)
          end
        elseif not okResolve then
          session.diagnostics.record("ResolveDefaults", resolved)
        end
      end
    end
    config.attachPersistence(persistence)
    session.setPhase("configuring")
    persistence.load()
    yieldWork()
    -- Same-server restart/update keeps in-memory values over the file.
    local saved = _G.ExodusSessionSettings
    if type(saved) == "table" and saved.placeId == game.PlaceId and saved.jobId == game.JobId then
      local patch = {}
      for key, value in pairs(saved.values or {}) do
        local descriptor = config.describe(key)
        if descriptor and (descriptor.scope == "hub" or saved.profile == profile.id) and config.validate(key, value) then
          patch[key] = value
        end
      end
      if next(patch) ~= nil then
        config.set(patch)
      end
    end

    -- Services, character, notify -----------------------------------------
    local services = Services.create(session)
    yieldWork()
    session.services = services
    services.autoExecute.setup()
    Character.start(session.scope)
    session.scope.add(Character.teardown)
    session.scope.add(Scheduler.teardown)

    local notifyModule = importModule("ui/notify")
    local notifyHandle = nil
    if notifyModule.create then
      local userInput = game:GetService("UserInputService")
      notifyHandle = notifyModule.create({
        scope = session.scope.child(),
        api = { player = Players.LocalPlayer },
        state = {
          snapshot = function()
            -- Same contract ui/state.snapshot gives the window's
            -- notify: notification keys present, defaulting on.
            -- A bare config.snapshot only carries schema values.
            local snapshot = config.snapshot()
            for _, key in ipairs({ "MobileNotifications", "DesktopNotifications", "DesktopShortcutNotifications", "CornerNotifications" }) do
              if snapshot[key] == nil then
                snapshot[key] = true
              end
            end
            return snapshot
          end,
        },
        desktop = function()
          return config.get("ForcePCUI") == true or not userInput.TouchEnabled
        end,
      })
    end
    session.notifyHandle = notifyHandle
    local pendingNotifications = {}
    local presented = false
    local function notify(title, body, opts)
      opts = opts or {}
      if not presented then
        pendingNotifications[#pendingNotifications + 1] = { title, body, opts }
        return
      end
      local show = notifyHandle and notifyHandle.show or notifyModule.show or notifyModule.notify or notifyModule.push
      if show then
        local okNotify, reason = pcall(show, title, body, opts)
        if not okNotify then
          session.diagnostics.record("Notify", reason)
        end
      end
    end
    session.notify = notify

    -- API per owner ---------------------------------------------------------
    local function buildApi(owner)
      local scope = session.scope.child()
      local namespace = owner and namespaceOf(owner.id) or "core"
      local api = {}
      api.config = {
        get = function(key)
          return config.get(key)
        end,
        set = function(key, value)
          return config.set(key, value)
        end,
        has = function(key)
          return config.has(key)
        end,
        observe = function(key, fn)
          return config.observe(key, fn)
        end,
        -- ui/state prefers one observeAll(changes) subscription over
        -- per-key observe(key, fn(changes)) adapters.
        observeAll = function(fn)
          return config.observe(fn)
        end,
      }
      api.notify = notify
      api.scope = scope
      api.character = Character
      api.scheduler = {
        every = function(seconds, fn)
          return Scheduler.every(scope, seconds, fn)
        end,
        onRender = function(fn)
          return Scheduler.onRender(scope, fn)
        end,
        onPhysics = function(fn)
          return Scheduler.onPhysics(scope, fn)
        end,
      }
      api.services = services
      api.player = Players.LocalPlayer
      api.env = { get = Env.get, has = Env.has, fn = Env.fn }
      api.import = function(id)
        local allowed = CORE_PUBLIC[id]
          or id:sub(1, 10) == "universal/"
          or namespace ~= "" and (id == namespace or id:sub(1, #namespace + 1) == namespace .. "/")
          or owner == nil -- system api
        assert(allowed, "Import not allowed from " .. (owner and owner.id or "core") .. ": " .. tostring(id))
        return importModule(id)
      end
      api.log = function(source, message)
        if message == nil then
          message, source = source, owner and owner.id or "Exodus"
        end
        session.diagnostics.record(source, message)
        warn(("[Exodus] %s: %s"):format(tostring(source), tostring(message)))
      end
      api.isActive = function()
        return session.active and scope.alive
      end
      -- UI capabilities by construction: games/universal may use markers,
      -- native ability/mouse-lock and input-capture state, but never build
      -- GUI themselves (validate enforces the boundary statically).
      api.ui = {
        kit = importModule("ui/kit"),
        theme = importModule("ui/theme"),
        spec = importModule("ui/spec"),
        nativeAbility = importModule("ui/native/ability"),
        nativeMouseLock = importModule("ui/native/mouse_lock"),
        isInputCaptured = function()
          return session.view ~= nil and session.view.isInputCaptured ~= nil and session.view.isInputCaptured() == true
        end,
        getJumpButton = function()
          local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
          local touchGui = playerGui and playerGui:FindFirstChild("TouchGui")
          return touchGui and touchGui:FindFirstChild("JumpButton", true) or nil
        end,
      }
      api.ui.native = { ability = api.ui.nativeAbility, mouseLock = api.ui.nativeMouseLock }
      return api, scope
    end

    local systemApi = buildApi(nil)
    systemApi.yieldWork = yieldWork
    yieldWork()
    -- Window wiring expects these on the api itself (ui/window header):
    -- without onReload the Reload button stays hidden.
    systemApi.onReload = transport.reload
    systemApi.onClose = function()
      return session.close("close")
    end
    session.api = systemApi
    universalOwner.api, universalOwner.scope = buildApi(universalOwner)
    if gameOwner then
      gameOwner.api, gameOwner.scope = buildApi(gameOwner)
    end

    -- Localization ----------------------------------------------------------
    local catalogs = { SystemPages.translations }
    for _, owner in ipairs(owners) do
      if type(owner.declaration.translations) == "table" then
        catalogs[#catalogs + 1] = owner.declaration.translations
      end
    end
    local localizationOk, localization = pcall(importModule, "ui/localization")
    if localizationOk and type(localization) == "table" and localization.configure then
      local function configureLanguage()
        localization.configure(config.get("InterfaceLanguage"), catalogs)
        if localization.translate then
          services.info.setTranslator(localization.translate)
        end
      end
      configureLanguage()
      session.scope.add(config.observe("InterfaceLanguage", configureLanguage))
      local signalOk, signal = pcall(function()
        return game:GetService("LocalizationService"):GetPropertyChangedSignal("RobloxLocaleId")
      end)
      if signalOk and signal then
        session.scope.connect(signal, function()
          if config.get("InterfaceLanguage") == "auto" then
            configureLanguage()
          end
        end)
      end
    end

    -- onLoad: universal first, then game. UI does not exist yet. -----------
    session.setPhase("initializing")
    local unloaders = {}
    local function runOnLoad(owner)
      if type(owner.declaration.onLoad) == "function" then
        owner.declaration.onLoad(owner.api)
      end
      if type(owner.declaration.onUnload) == "function" then
        unloaders[#unloaders + 1] = function()
          owner.declaration.onUnload(owner.api)
        end
      end
      yieldWork()
    end
    runOnLoad(universalOwner)
    if gameOwner then
      runOnLoad(gameOwner)
    end
    session.onUnload = function()
      for index = #unloaders, 1, -1 do
        unloaders[index]()
      end
    end
    -- A pending update applies only outside every owner's protected
    -- moment (game match/combat, universal dump). A blocker that keeps
    -- erroring must not block forever: after 30 failed polls (~30s) the
    -- update is allowed through.
    local blockerErrors = 0
    session.updateBlocked = function()
      for _, owner in ipairs({ gameOwner, universalOwner }) do
        local blocker = owner and owner.declaration.updateBlocked
        if type(blocker) == "function" then
          local okBlocked, blocked = pcall(blocker, owner.api)
          if not okBlocked then
            blockerErrors += 1
            session.diagnostics.record("UpdateBlocked", blocked)
            if blockerErrors < 30 then
              return true
            end
          elseif blocked == true then
            blockerErrors = 0
            return true
          end
        end
      end
      blockerErrors = 0
      return false
    end

    -- Pages + window (built hidden, presented last) ------------------------
    local pages, minis, tree = Compose.compose(gameOwner, universalOwner, systemApi)
    yieldWork()
    session.tree = tree
    -- kind="custom" valve: only those components receive api.ui.
    local uiKit
    local function customApi(api)
      if not uiKit then
        uiKit = {
          kit = importModule("ui/kit"),
          theme = importModule("ui/theme"),
          spec = importModule("ui/spec"),
        }
      end
      local clone = table.clone(api)
      clone.ui = uiKit
      return clone
    end
    for _, page in ipairs(pages) do
      for _, section in ipairs(page.sections or {}) do
        for _, component in ipairs(section.components or {}) do
          if component.kind == "custom" and type(component.create) == "function" then
            local create, ownerApi = component.create, component.api or systemApi
            component.create = function(_, parent)
              return create(customApi(ownerApi), parent)
            end
          end
        end
      end
    end

    -- Window wiring: everything ui/window reads must be delivered here, in
    -- the place it reads it (api.* / declarations.*). The reload button was
    -- invisible for exactly this reason (controls.onReload delivered,
    -- api.onReload read); validate.py now checks the contract statically.
    local readouts, abilityKeys = {}, {}
    local actions, miniVisibility, declaredControls, declaredStates = {}, {}, {}, {}
    local getAbilityAvailability, areAbilitiesEnabled, observeState
    local inputDefinition, miniOccluder, icon, closeText
    for _, owner in ipairs({ universalOwner, gameOwner }) do
      if owner then
        local declaration = owner.declaration
        for name, action in pairs(declaration.actions or {}) do
          actions[name] = action
          if type(action) == "table" and type(action.state) == "function" then
            declaredStates[name] = action.state
          end
        end
        for name, control in pairs(declaration.controls or {}) do
          if type(control) == "function" then
            -- UI calls controls as fn(api, value); declaration controls
            -- are fn(value) / fn(). Drop the api argument.
            declaredControls[name] = function(first, ...)
              if first == systemApi or first == owner.api then
                return control(...)
              end
              return control(first, ...)
            end
          end
        end
        for name, stateFn in pairs(declaration.states or {}) do
          declaredStates[name] = stateFn
        end
        if type(declaration.createActions) == "function" then
          local okCreated, created = pcall(declaration.createActions, { scope = owner.scope })
          if okCreated and type(created) == "table" then
            for name, callback in pairs(created.callbacks or {}) do
              actions[name] = {
                onToggle = function(_, enabled)
                  return callback(enabled)
                end,
              }
            end
            for name, stateFn in pairs(created.states or {}) do
              declaredStates[name] = stateFn
            end
          elseif not okCreated then
            session.diagnostics.record("CreateActions", created)
          end
        end
        for key, rule in pairs(declaration.miniVisibility or {}) do
          miniVisibility[key] = function()
            return rule(owner.api)
          end
        end
        for _, readout in ipairs(declaration.readouts or {}) do
          readouts[#readouts + 1] = readout
        end
        for key, ability in pairs(declaration.abilityKeys or {}) do
          abilityKeys[key] = ability
        end
        getAbilityAvailability = getAbilityAvailability or declaration.getAbilityAvailability
        areAbilitiesEnabled = areAbilitiesEnabled or declaration.areAbilitiesEnabled
        observeState = observeState or declaration.observeState
        inputDefinition = declaration.input or inputDefinition
        miniOccluder = declaration.miniOccluder or miniOccluder
        icon = declaration.icon or icon
        closeText = declaration.closeText or closeText
      end
    end
    local controls = {
      onClose = function()
        return session.close("close")
      end,
      onReload = transport.reload,
      onResetCharacter = services.resetCharacter,
      onRejoin = function()
        services.rejoin(function(message)
          notify(message, nil, { topic = "server_navigation", duration = 5 })
        end)
      end,
      onServerHop = function()
        services.serverHop(function(message)
          notify(message, nil, { topic = "server_navigation", duration = 5 })
        end)
      end,
    }
    -- String actions (keybinds, toggles, minis, primary read/write) resolve
    -- through api.actions / api.controls in the UI kit.
    for name, control in pairs(declaredControls) do
      controls[name] = control
    end
    systemApi.actions = actions
    systemApi.states = declaredStates
    systemApi.controls = setmetatable(controls, { __index = actions })
    systemApi.availability = getAbilityAvailability
    systemApi.conditionsEnabled = areAbilitiesEnabled
    systemApi.onStateChanged = observeState
    systemApi.visibility = function()
      local rules = {}
      for key, rule in pairs(miniVisibility) do
        local okRule, visible = pcall(rule)
        rules[key] = okRule and visible == true or false
      end
      return rules
    end
    systemApi.yieldWork = yieldWork
    systemApi.onError = function(source, reason)
      session.diagnostics.record(source, reason)
      warn(("[Exodus] Erro em %s: %s"):format(tostring(source), debug.traceback(tostring(reason), 2)))
    end

    local window = importModule("ui/window")
    local createWindow = assert(window.create or window.start or window.open, "ui/window needs create(opts)")
    local view = createWindow({
      name = session.name,
      author = session.author,
      version = profile.id == "universal" and session.version or profile.version,
      pages = pages,
      minis = minis,
      tree = tree,
      headerButtons = SystemPages.headerButtons,
      information = services.info,
      readouts = readouts,
      abilityKeys = abilityKeys,
      input = inputDefinition,
      miniOccluder = miniOccluder,
      icon = icon,
      closeText = closeText,
      translationCatalogs = catalogs,
    }, systemApi)
    assert(type(view) == "table", "ui/window.create must return a view table")
    session.view = view
    session.options = table.freeze({
      get = function(key)
        return config.get(key)
      end,
      isEnabled = function(key)
        return config.get(key) == true
      end,
      describe = function(key)
        return config.describe(key)
      end,
      observe = function(keys, fn)
        return config.observe(keys, fn)
      end,
      bind = function(key)
        return table.freeze({
          read = function()
            return config.get(key)
          end,
          observe = function(fn)
            return config.observe(key, fn)
          end,
        })
      end,
    })

    services.start()
    -- Everything is running; only now does anything become visible.
    local present = view.present or view.show or view.open
    if present then
      present(view)
    end
    presented = true
    for _, queued in ipairs(pendingNotifications) do
      notify(queued[1], queued[2], queued[3])
    end
    table.clear(pendingNotifications)
    notify(nil, nil, {
      channel = "toast",
      topic = "hub_loaded",
      duration = 4,
      segments = {
        { text = "Exodus Hub\n", size = 10, bold = true, transparency = 0.25 },
        { text = profile.title, size = 13, bold = true },
      },
    })
    session.setPhase("ready")
    session.refreshNamespace()
    return session
  end, function(err)
    return debug.traceback(tostring(err), 2)
  end)

  if not ok then
    session.active = false
    session.diagnostics.record("Bootstrap", result)
    pcall(function()
      session.scope.destroy()
    end)
    if _G.ExodusSession == session then
      _G.ExodusSession = nil
    end
    if _G.ExodusStop == session.stopHandle then
      _G.ExodusStop = nil
    end
    error(result, 0)
  end
  return result
end

return Bootstrap
