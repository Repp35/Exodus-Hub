-- Mount actual Exodus pages and components with the same permissions and defaults
-- used by the loader. The fixture provides Roblox services only.
return function(harness)
  local loaded, order, paths, profile, boundary = harness.loaded, harness.order, harness.paths, harness.profile, harness.boundary
  local fixture, composed = harness.fixture, harness.definition
  local player, input, workspace, Enum, Vector2 = harness.player, harness.input, harness.workspace, harness.Enum, harness.Vector2
  local capturedWarnings = fixture.warnings
  local utils = loaded.utils
  loaded.gamecontext.configure(profile)
  assert(utils.configure(loaded.permissions.resolve("utils", loaded)))
  utils.start()
  utils.setConfigModule(loaded.config)
  utils.setConfig(loaded.config.defaults({ player = player, profile = boundary.profile }))

  local installers = {}
  for _, name in ipairs(order) do
    local module = loaded[name]
    if module.__contract.component then
      installers[#installers + 1] = { install = module.install }
    end
  end
  loaded.uikit.configure(installers)
  local setupFailures, unavailable = {}, {}
  local characterBinds = {}
  for _, name in ipairs(order) do
    local module = loaded[name]
    if module.__contract.bindCharacter then
      assert(type(module.bindCharacter) == "function" and type(module.detachCharacter) == "function", "Incomplete character contract: " .. name)
      characterBinds[#characterBinds + 1] = { name = name, bind = module.bindCharacter, detach = module.detachCharacter }
    end
  end
  fixture.queueTasks = false
  for _, name in ipairs(order) do
    if name ~= "utils" and name ~= "config" and name ~= "uiconfig" then
      local module = loaded[name]
      local missing
      for _, dependency in pairs(module.__contract.requires or {}) do
        if unavailable[dependency] then
          missing = dependency
          break
        end
      end
      if missing then
        unavailable[name] = true
        setupFailures[#setupFailures + 1] = paths[name] .. " / setup blocked by " .. missing
      else
        local ok, reason = pcall(function()
          local deps = boundary.dependencies(name, loaded.permissions.resolve(name, loaded))
          if name == "character" then
            deps.characterBinds = characterBinds
          end
          if module.teardown then
            utils.trackGlobal(module.teardown)
          end
          local accepted, message = module.setup(deps)
          assert(accepted == true, tostring(message))
        end)
        if not ok then
          unavailable[name] = true
          setupFailures[#setupFailures + 1] = paths[name] .. " / setup: " .. tostring(reason)
        end
      end
    end
  end
  fixture.queueTasks = true

  local catalogues = {}
  for _, name in ipairs(order) do
    if loaded[name].translations then
      catalogues[#catalogues + 1] = loaded[name].translations
    end
  end
  loaded.uilocalization.configure(utils.getConfigValue("InterfaceLanguage"), catalogues)
  local modes = {
    { name = "desktop", preferred = "KeyboardAndMouse", keyboard = true },
    { name = "mobile", preferred = "Touch", touch = true },
    { name = "mobile with PC UI", preferred = "Touch", touch = true, forcePC = true },
    { name = "controller", preferred = "Gamepad", gamepad = true },
  }
  local failures = table.clone(setupFailures)
  for _, message in ipairs(capturedWarnings) do
    failures[#failures + 1] = "setup / " .. message
  end
  local function checked(mode, phase, f)
    local ok, reason = xpcall(f, function(message) return debug.traceback(tostring(message), 2) end)
    if not ok then
      failures[#failures + 1] = mode .. " / " .. phase .. ": " .. tostring(reason)
    end
  end
  if not unavailable.character then
    checked("profile", "character lifecycle setup", function() assert(loaded.character.start() == true) end)
  end
  for _, mode in ipairs(modes) do
    table.clear(capturedWarnings)
    input.PreferredInput = Enum.PreferredInput[mode.preferred]
    input.KeyboardEnabled, input.MouseEnabled = mode.keyboard == true, mode.keyboard == true
    input.TouchEnabled, input.GamepadEnabled = mode.touch == true, mode.gamepad == true
    workspace.CurrentCamera.ViewportSize = mode.touch and Vector2.new(390, 844) or Vector2.new(1280, 800)
    local view
    checked(mode.name, "mount", function()
      utils.setConfig({ ForcePCUI = mode.forcePC == true })
      view = loaded.ui.create({
        state = utils,
        definition = composed,
        controls = loaded.hubapi.getControls(),
        model = {
          getAvailability = loaded.hubapi.getAbilityAvailability,
          getChoices = loaded.hubapi.getChoices,
          getReadouts = loaded.hubapi.getReadouts,
          getVisibility = loaded.hubapi.getMiniVisibility,
          conditionsEnabled = loaded.hubapi.areAbilitiesEnabled,
          observeState = loaded.hubapi.observeState,
        },
        capabilities = { clashPrediction = loaded.hubapi.hasClashPrediction() },
        actionsFactory = loaded.uiactions.create,
        desktop = loaded.options.bind("ForcePCUI"),
        miniAllowed = loaded.options.bind("MiniUIsAllowed"),
        miniScale = loaded.options.bind("MiniUIScale"),
        miniLocked = loaded.options.bind("MiniUILocked"),
      })
      fixture.heartbeat:Wait()
      assert(fixture.playerGui:FindFirstChild("ExodusUISystem"), "UI did not mount in PlayerGui")
    end)
    checked(mode.name, "cleanup", function()
      if view then
        view.destroy()
      end
      loaded.ui.teardown()
      fixture.advance(1)
      assert(not fixture.playerGui:FindFirstChild("ExodusUISystem"), "UI was left in PlayerGui after teardown")
    end)
    for _, message in ipairs(capturedWarnings) do
      failures[#failures + 1] = mode.name .. " / " .. message
    end
  end
  table.clear(capturedWarnings)
  checked("profile", "cleanup", utils.stop)
  for _, message in ipairs(capturedWarnings) do
    failures[#failures + 1] = "cleanup / " .. message
  end
  for _, failure in ipairs(failures) do
    print(failure)
  end
  assert(#failures == 0, tostring(#failures) .. " Exodus runtime fault(s)")
end
