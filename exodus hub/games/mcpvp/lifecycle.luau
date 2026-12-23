-- [[ lifecycle ]]
--!optimize 2

-- migration

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- helpers

-- config
local config = {
  tuning = {
    focusRangeBlocks = 5,
    assistRangeBlocks = 24,
    lookAwaySeconds = 3,
    attackIdleSeconds = 5,
    retaliationSeconds = 2.5,
    pursuitResumeSeconds = 3,
    pursuitScreenMargin = 0.15,
    pearlLandingRadiusBlocks = 1.25,
    pearlMaxFlight = 3,
    pursuitMaxFlight = 3,
    autoPearlMaxFlight = 1.5,
    autoPearlChaseSeconds = 2.5,
  },
}

-- helpers
local function migrateConfig(data)
  local changed = false
  for _, key in ipairs({
    "MCMaceWindSwap",
    "MCAimStrength",
    "MCAimSide",
    "MCCritJump",
    "MCCombatStartHits",
    "MCCombatStartWindow",
    "MCFreeControls",
    "MCAdvancedSettings",
    "MCCrystalHighRiskRadius",
    "MCAutoApple",
    "MCAutoAppleBallVisible",
    "MCAutoAppleBallScale",
    "MCAutoAppleBallSquare",
    "MCAutoAppleBallX",
    "MCAutoAppleBallY",
    "MCAutoAppleKeybind",
    "MCAppleBallVisible",
    "MCAppleBallScale",
    "MCAppleBallSquare",
    "MCAppleBallX",
    "MCAppleBallY",
  }) do
    if data[key] ~= nil then
      data[key], changed = nil, true
    end
  end
  return changed
end

-- state
local modules, scope, owner
local dispatch
local queued, commandSerial = {}, 0
local command

-- lifecycle
local function resetState()
  table.clear(queued)
  if not modules then
    return
  end
  for _, name in ipairs({
    "block_break",
    "priority",
    "shield_break",
    "pearl",
    "target",
    "aim",
    "escape",
    "supplies",
    "inventory",
    "native",
  }) do
    local ok, reason = pcall(modules[name].reset)
    if not ok then
      modules.utils.recordError("mcpvp.reset." .. name, tostring(reason))
    end
  end
end
local function teardownRuntime()
  if scope then
    scope.destroy()
    scope = nil
  end
  if modules then
    resetState()
    modules.native.teardown()
  end
  modules, owner = nil, nil
end

-- runtime
local function bindRuntime(loaded)
  teardownRuntime()
  modules, scope = loaded, loaded.lifetime.scope()
  local native, target, priority, pearl, supplies, aim, escape =
    loaded.native, loaded.target, loaded.priority, loaded.pearl, loaded.supplies, loaded.aim, loaded.escape
  local function run(name, fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then
      if name == "pearl" then
        pearl.reset()
      elseif name == "melee" then
        priority.reset()
      elseif name == "aim" then
        aim.reset()
      else
        pcall(resetState)
      end
      loaded.utils.recordError("mcpvp." .. name, tostring(reason))
    end
  end
  local function synchronize(snap)
    if owner ~= snap.character then
      resetState()
      owner = snap.character
    end
  end
  local function snapshot()
    if not loaded.utils.isActive() then
      return nil
    end
    local snap = native.snapshot()
    if snap then
      synchronize(snap)
      loaded.mace.observe(snap)
    end
    return snap
  end
  local function cancelItems()
    table.clear(queued)
    if loaded.apple.busy() then
      return
    end
    loaded.organizer.reset()
    loaded.spear.reset(true)
    loaded.shield_break.reset(true)
    loaded.apple.reset(true)
    loaded.mace.reset(true)
    loaded.block_break.reset(true)
    pearl.reset(true)
  end
  loaded.manual_input.bind(snapshot, priority, pearl, supplies, escape, target, cancelItems, command)
  scope.add(loaded.manual_input.teardown)

  -- remotes
  local remotes = {}
  local function bindRemote(folderName, name, callback)
    local folder = game:GetService("ReplicatedStorage"):FindFirstChild(folderName)
    local remote = folder and folder:FindFirstChild(name)
    local old = remotes[name]
    if old and old.remote == remote then
      return
    end
    if old then
      scope.remove(old.connection)
      remotes[name] = nil
    end
    if remote and remote:IsA("RemoteEvent") then
      remotes[name] = { remote = remote, connection = scope.connect(remote.OnClientEvent, function(...)
        run(name, callback, ...)
      end) }
    end
  end
  local activation = scope
  local function maintainRemotes()
    if scope ~= activation or not activation.alive then
      return
    end
    run("remote", function()
      bindRemote("VoxelCombat", "Swing", target.noteSwing)
      bindRemote("VoxelCombat", "Feedback", function(kind, blocked, feedbackCharacter)
        loaded.spear.feedback(kind, blocked, feedbackCharacter)
        if kind == "HitConfirm" or kind == "Immune" then
          local current = native.snapshot()
          local rejected = kind == "Immune" or blocked == true
          local operation = native.attackFeedback(current, rejected)
          if operation or current then
            target.hit(os.clock(), rejected, operation)
          end
          if operation and operation.mode == "combat/mace" then
            loaded.mace.confirmHit(current, rejected, operation.target, operation)
          end
        end
      end)
      bindRemote("Remotes", "ItemAction", pearl.projectile)
      bindRemote("Remotes", "BlockBreak", loaded.block_break.feedback)
    end)
    activation.delay(0.5, maintainRemotes)
  end
  maintainRemotes()

  -- simulation
  local service = game:GetService("RunService")
  scope.connect(service.PreSimulation, function()
    run("frame", function()
      local snap = snapshot()
      if not snap then
        if owner then
          resetState()
          owner = nil
        end
        return
      end
      if next(queued) then
        local ready = {}
        for kind, request in pairs(queued) do
          if request.character ~= snap.character or request.selection ~= snap.selection or snap.now >= request.deadline or loaded.inventory.manual() then
            queued[kind] = nil
          else
            local remaining = native.commandDelay(snap, kind)
            if remaining == nil then
              queued[kind] = nil
            elseif remaining <= 0 then
              ready[#ready + 1] = { kind = kind, request = request }
            end
          end
        end
        table.sort(ready, function(a, b)
          return a.request.serial < b.request.serial
        end)
        local entry = ready[1]
        if entry and not native.blocked(snap) then
          queued[entry.kind] = nil
          dispatch(entry.kind, entry.request.deadline)
          snap = snapshot() or snap
        end
      end
      if target.observe(snap) then
        native.clearAim()
        loaded.melee.reset()
        pearl.cancelPrepared(snap)
      end
      run("combat/combat", priority.prepare, snap)
    end)
  end)
  scope.connect(service.PostSimulation, function()
    run("combat/melee", function()
      local snap = snapshot()
      if not snap then
        return
      end
      if loaded.apple.busy() or loaded.block_break.busy() or loaded.organizer.busy() then
        return
      end
      pearl.trackRange(snap)
      priority.strike(snap)
    end)
  end)
  scope.connect(service.Heartbeat, function()
    run("combat/combat", function()
      local snap = snapshot()
      if snap then
        priority.strike(snap)
      end
    end)
  end)

  -- render
  local binding = "ExodusMCPAim_" .. tostring(scope)
  scope.add(function()
    service:UnbindFromRenderStep(binding)
  end)
  service:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value + 1, function(dt)
    run("combat/aim", function()
      loaded.inventory.present()
      local snap = snapshot()
      if snap then
        priority.contact(snap)
        if loaded.apple.busy() or loaded.block_break.busy() or loaded.organizer.busy() then
          aim.observe(snap)
          return
        end
        if supplies.renderAim(snap, dt) then
          aim.observe(snap)
          return
        end
        escape.move(snap)
        local current = target.current(snap)
        local focus = loaded.utils.getConfigValue("MCAimLock") and target.lock(snap, native.weapon(snap, current) or snap.tool) or nil
        if loaded.camera.manual() then
          aim.manual(snap, current and current.character)
          if not focus then
            native.clearAim()
            loaded.mace.releaseAim()
            target.observeView(snap)
            aim.observe(snap)
            return
          end
        end
        if loaded.shield_break.busy() then
          loaded.shield_break.renderAim(snap, dt)
          aim.observe(snap)
          return
        end
        if loaded.spear.active() then
          aim.observe(snap)
          return
        end
        local swordMode = loaded.geometry.swordMode(snap)
        if swordMode and not loaded.mace.busy() and not loaded.mace.inRange(snap) then
          native.renderAim(snap, dt, "combat/melee")
        else
          native.clearAim("combat/melee")
          loaded.mace.renderAim(snap, dt)
        end
        target.observeView(snap)
        pearl.aim(snap, dt)
        if not native.blocked(snap) then
          aim.step(snap, focus, dt, current and current.character)
        end
        aim.observe(snap)
      end
    end)
  end)
  return { mode = "mcpvp" }
end

-- dispatch
dispatch = function(kind, deadline)
  if not modules or not modules.utils.isActive() then
    return false
  end
  local snap = modules.native.snapshot()
  if snap and (kind == "wind" or kind == "pearl" or kind == "pursue" or kind == "combat/spear") then
    if modules.apple.busy() or modules.inventory.manual() then
      return false
    end
    modules.organizer.reset()
    modules.block_break.reset(true)
    modules.shield_break.reset(true)
    modules.spear.reset(true)
    if kind == "wind" then
      modules.mace.reset(true)
    else
      modules.mace.interrupt()
    end
    modules.pearl.releaseInput(snap)
    modules.inventory.close(true)
    modules.supplies.release()
    modules.escape.reset()
    modules.priority.reset()
    modules.native.clearAim()
    snap = modules.native.snapshot() or snap
    if kind == "wind" then
      return modules.mace.throwWind(snap, deadline)
    elseif kind == "combat/spear" then
      return modules.spear.request(snap)
    end
    modules.pearl.reset(true)
    if kind == "pursue" then
      return modules.pearl.pursue(snap, deadline)
    end
    return modules.pearl.throw(snap, deadline)
  end
  if modules.organizer.busy() then
    return false
  end
  if kind == "inventory/apple" and snap then
    if modules.apple.busy() then
      return modules.apple.request(snap)
    end
    local previous = snap.tool
    modules.block_break.reset(true)
    modules.spear.reset(true)
    modules.shield_break.reset(true)
    modules.mace.reset(true)
    modules.pearl.reset(true)
    modules.supplies.release()
    modules.inventory.reset()
    modules.escape.reset()
    modules.priority.reset()
    modules.native.clearAim()
    return modules.apple.request(modules.native.snapshot() or snap, previous)
  end
  if modules.apple.busy() or modules.block_break.busy() then
    return false
  end
  if
    not snap
    or modules.native.blocked(snap)
    or modules.spear.busy()
    or modules.shield_break.busy()
    or modules.supplies.busy()
    or modules.escape.busy()
    or modules.apple.busy()
    or modules.mace.busy()
    or modules.mace.windBusy() and kind == "mine"
    or modules.pearl.busy() and kind == "mine"
  then
    return false
  end
  if kind == "mine" then
    return modules.block_break.request(snap)
  end
  return false
end

-- command
command = function(kind)
  if not modules or not modules.utils.isActive() then
    return false
  end
  local snap = modules.native.snapshot()
  if not snap then
    return false
  end
  if kind == "inventory/apple" and modules.apple.busy() then
    queued[kind] = nil
    return dispatch(kind)
  end
  local remaining = modules.native.commandDelay(snap, kind)
  queued[kind] = nil
  if remaining == nil or remaining > 0.4 then
    return false
  end
  if remaining > 0 then
    commandSerial += 1
    queued[kind] = { character = snap.character, selection = snap.selection, at = snap.now, deadline = snap.now + 0.4, serial = commandSerial }
    return true
  end
  return dispatch(kind, snap.now + 0.4)
end

-- api
local function createAPI(loaded)
  local loadoutAt, loadout = -math.huge, {}
  local function availability(name)
    local now = os.clock()
    if now - loadoutAt >= 0.05 then
      loadoutAt = now
      local player = loaded.utils.getLocalPlayer()
      local character, backpack = player.Character, player:FindFirstChild("Backpack")
      local flags = {}
      for slot, tool in pairs(loaded.inventory.slots() or {}) do
        if tool and (tool.Parent == character or tool.Parent == backpack) and (tonumber(tool:GetAttribute("Count")) or 1) > 0 then
          flags.inventory = true
          local class = tool:GetAttribute("ClassItem")
          if class == "Totem" then
            flags.totem = true
          end
          flags.potion = flags.potion or class == "StrengthPotion" or class == "SpeedPotion"
          if slot <= 9 then
            local kind = loaded.geometry.stats(tool).type
            flags.melee = flags.melee or kind == "sword" or kind == "axe" or loaded.geometry.maceKind(tool) == "breach"
            flags.critical = flags.critical or kind == "sword" or kind == "axe"
            flags.weapon = flags.weapon or kind == "sword" or kind == "axe" or kind == "combat/mace" or kind == "combat/spear"
            flags.mace = flags.mace or kind == "combat/mace"
            flags.spear = flags.spear or kind == "combat/spear" and (tonumber(tool:GetAttribute("Lunge")) or 0) > 0
            flags.pickaxe = flags.pickaxe or kind == "pickaxe"
            flags.wind = flags.wind or class == "WindCharge"
            flags.pearl = flags.pearl or class == "Pearl"
            flags.apple = flags.apple or class == "GoldenApple" or tool.Name == "Gold Apple"
          end
        end
      end
      flags.totem = flags.totem
        or character and character:GetAttribute("OffhandItem") == "totem" and (tonumber(character:GetAttribute("OffhandCount")) or 0) > 0
      loadout = {
        MCAutoMace = flags.mace,
        MCAutoSword = flags.melee,
        MCAutoCrit = flags.critical,
        MCAimLock = flags.weapon,
        MCAimAssist = flags.weapon,
        MCAutoPotion = flags.potion,
        MCAutoPearl = flags.pearl,
        MCAutoTotem = flags.totem,
        MCAutoRefill = flags.inventory,
        MCAutoOrganize = loaded.organizer.available(character),
        MCAutoEscape = true,
        onStopPvP = true,
        onEatApple = flags.apple,
        onSpearLunge = flags.spear,
        onWindFeet = flags.wind,
        onThrowPearl = flags.pearl,
        onPursue = flags.pearl,
        onBreakBlock = flags.pickaxe,
      }
    end
    return loadout[name] == true, "O item necessário não está disponível na hotbar."
  end

  -- controls
  return {
    getAbilityAvailability = availability,
    resetState = resetState,
    controls = {
      onStopPvP = function()
        if not loaded.apple.busy() then
          resetState()
        end
      end,
      onEatApple = function()
        return command("inventory/apple")
      end,
      onSpearLunge = function()
        return command("combat/spear")
      end,
      onWindFeet = function()
        return command("wind")
      end,
      onPursue = function()
        return command("pursue")
      end,
      onThrowPearl = function()
        return command("pearl")
      end,
      onBreakBlock = function()
        return command("mine")
      end,
    },
    createActions = function()
      return { states = { onEatApple = loaded.apple.busy, onBreakBlock = loaded.block_break.busy } }
    end,
    getGameContext = function()
      return { state = loaded.priority.state(), actions = loaded.item_use.history(), nativeAuto = loaded.native_functions.autoState() }
    end,
    updateBlockers = {
      function()
        return next(queued) ~= nil
      end,
      loaded.spear.busy,
      loaded.shield_break.busy,
      loaded.pearl.pending,
      loaded.supplies.busy,
      loaded.organizer.busy,
      loaded.escape.busy,
      loaded.native.busy,
      loaded.apple.busy,
      loaded.block_break.busy,
      loaded.mace.busy,
      loaded.mace.windBusy,
      loaded.inventory.busy,
      function()
        local snap = loaded.native.snapshot()
        return snap ~= nil and loaded.native.attackPending(snap)
      end,
      function()
        local snap = loaded.native.snapshot()
        return snap ~= nil and not loaded.target.quiet(snap, 3)
      end,
    },
  }
end

-- order
local SETUP_ORDER = {
  "world/units",
  "world/prediction",
  "world/scene",
  "world/geometry",
  "world/ballistics",
  "native/native_functions",
  "native/camera",
  "native/controls",
  "inventory/inventory",
  "inventory/item_use",
  "native/native",
  "inventory/supplies",
  "inventory/organizer",
  "combat/aim",
  "combat/target",
  "combat/melee",
  "combat/spear",
  "combat/mace",
  "inventory/apple",
  "combat/shield_break",
  "inventory/block_break",
  "mobility/pearl",
  "mobility/escape",
  "combat/priority",
  "native/manual_input",
}

-- context
local function buildContext(api)
  local runtime = api.import("universal/shared/feature_runtime")
  return {
    utils = {
      getConfigValue = function(key)
        return api.config.get(key)
      end,
      getLocalPlayer = function()
        return api.player
      end,
      getWorkspace = function()
        return game:GetService("Workspace")
      end,
      isActive = function()
        return api.isActive()
      end,
      recordError = function(scope, message)
        api.log(scope, message)
      end,
    },
    lifetime = {
      scope = function()
        return runtime.childScope(api.scope)
      end,
    },
    options = {
      tuning = config.tuning,
      get = function(key)
        return api.config.get(key)
      end,
      isEnabled = function(key)
        return api.config.get(key) == true
      end,
      observe = function(keys, callback)
        return runtime.observe(api, keys, callback)
      end,
    },
    noclip = api.import("universal/features/movement/noclip"),
  }
end

-- attach
local gameAPI
local Lifecycle = {}
function Lifecycle.attach(declaration)
  function declaration.onLoad(api)
    local context = buildContext(api)
    for _, name in ipairs(SETUP_ORDER) do
      local module = api.import("games/mcpvp/" .. name)
      if module.setup then
        module.setup(api, context)
      end
    end
    local loaded = { utils = context.utils, lifetime = context.lifetime }
    for _, name in ipairs(SETUP_ORDER) do
      loaded[name:match("[^/]+$")] = api.import("games/mcpvp/" .. name)
    end
    bindRuntime(loaded)
    gameAPI = createAPI(loaded)
    declaration.controls = gameAPI.controls
    declaration.actions = gameAPI.controls
    declaration.createActions = gameAPI.createActions
    declaration.getAbilityAvailability = gameAPI.getAbilityAvailability
    declaration.getGameContext = gameAPI.getGameContext
    declaration.resetState = gameAPI.resetState
  end
  function declaration.onUnload()
    teardownRuntime()
    gameAPI = nil
  end
  function declaration.updateBlocked()
    if not gameAPI then
      return false
    end
    for _, blocker in ipairs(gameAPI.updateBlockers) do
      local ok, blocked = pcall(blocker)
      if ok and blocked then
        return true
      end
    end
    return false
  end
  declaration.migrateConfig = migrateConfig
end

-- module
return Lifecycle
