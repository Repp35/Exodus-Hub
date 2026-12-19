-- [[ wiring ]]
--!optimize 2

-- state
local modules, scope, owner
local dispatch
local queued, commandSerial = {}, 0
local command

-- helpers
local function resetState()
  table.clear(queued)
  if not modules then
    return
  end
  for _, name in ipairs({ "mining", "combat", "shield", "auto_pearl", "target", "aim", "survival", "supplies", "inventory", "native" }) do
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
local function bindRuntime(loaded)
  teardownRuntime()
  modules, scope = loaded, loaded.lifetime.scope()
  local native, target, melee, pearl, supplies, aim, survival =
    loaded.native, loaded.target, loaded.combat, loaded.auto_pearl, loaded.supplies, loaded.aim, loaded.survival
  local function run(name, fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then
      if name == "pearl" then
        pearl.reset()
      elseif name == "melee" then
        melee.reset()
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
    loaded.shield.reset(true)
    loaded.apple.reset(true)
    loaded.mace.reset(true)
    loaded.mining.reset(true)
    pearl.reset(true)
  end
  loaded.input.bind(snapshot, melee, pearl, supplies, survival, target, cancelItems, command)
  scope.add(loaded.input.teardown)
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
          if operation and operation.mode == "mace" then
            loaded.mace.confirmHit(current, rejected, operation.target, operation)
          end
        end
      end)
      bindRemote("Remotes", "ItemAction", pearl.projectile)
      bindRemote("Remotes", "BlockBreak", loaded.mining.feedback)
    end)
    activation.delay(0.5, maintainRemotes)
  end
  maintainRemotes()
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
      run("combat", melee.prepare, snap)
    end)
  end)
  scope.connect(service.PostSimulation, function()
    run("melee", function()
      local snap = snapshot()
      if not snap then
        return
      end
      if loaded.apple.busy() or loaded.mining.busy() or loaded.organizer.busy() then
        return
      end
      pearl.trackRange(snap)
      melee.strike(snap)
    end)
  end)
  scope.connect(service.Heartbeat, function()
    run("combat", function()
      local snap = snapshot()
      if snap then
        melee.strike(snap)
      end
    end)
  end)
  local binding = "ExodusMCPAim_" .. tostring(scope)
  scope.add(function()
    service:UnbindFromRenderStep(binding)
  end)
  service:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value + 1, function(dt)
    run("aim", function()
      loaded.inventory.present()
      local snap = snapshot()
      if snap then
        melee.contact(snap)
        if loaded.apple.busy() or loaded.mining.busy() or loaded.organizer.busy() then
          aim.observe(snap)
          return
        end
        if supplies.renderAim(snap, dt) then
          aim.observe(snap)
          return
        end
        survival.move(snap)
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
        if loaded.shield.busy() then
          loaded.shield.renderAim(snap, dt)
          aim.observe(snap)
          return
        end
        if loaded.spear.active() then
          aim.observe(snap)
          return
        end
        local swordMode = loaded.geometry.swordMode(snap)
        if swordMode and not loaded.mace.busy() and not loaded.mace.inRange(snap) then
          native.renderAim(snap, dt, "melee")
        else
          native.clearAim("melee")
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
dispatch = function(kind, deadline)
  if not modules or not modules.utils.isActive() then
    return false
  end
  local snap = modules.native.snapshot()
  if snap and (kind == "wind" or kind == "pearl" or kind == "pursue" or kind == "spear") then
    if modules.apple.busy() or modules.inventory.manual() then
      return false
    end
    modules.organizer.reset()
    modules.mining.reset(true)
    modules.shield.reset(true)
    modules.spear.reset(true)
    if kind == "wind" then
      modules.mace.reset(true)
    else
      modules.mace.interrupt()
    end
    modules.auto_pearl.releaseInput(snap)
    modules.inventory.close(true)
    modules.supplies.release()
    modules.survival.reset()
    modules.melee.reset()
    modules.native.clearAim()
    snap = modules.native.snapshot() or snap
    if kind == "wind" then
      return modules.mace.throwWind(snap, deadline)
    elseif kind == "spear" then
      return modules.spear.request(snap)
    end
    modules.auto_pearl.reset(true)
    if kind == "pursue" then
      return modules.auto_pearl.pursue(snap, deadline)
    end
    return modules.auto_pearl.throw(snap, deadline)
  end
  if modules.organizer.busy() then
    return false
  end
  if kind == "apple" and snap then
    if modules.apple.busy() then
      return modules.apple.request(snap)
    end
    local previous = snap.tool
    modules.mining.reset(true)
    modules.spear.reset(true)
    modules.shield.reset(true)
    modules.mace.reset(true)
    modules.auto_pearl.reset(true)
    modules.supplies.release()
    modules.inventory.reset()
    modules.survival.reset()
    modules.melee.reset()
    modules.native.clearAim()
    return modules.apple.request(modules.native.snapshot() or snap, previous)
  end
  if modules.apple.busy() or modules.mining.busy() then
    return false
  end
  if
    not snap
    or modules.native.blocked(snap)
    or modules.spear.busy()
    or modules.shield.busy()
    or modules.supplies.busy()
    or modules.survival.busy()
    or modules.apple.busy()
    or modules.mace.busy()
    or modules.mace.windBusy() and kind == "mine"
    or modules.auto_pearl.busy() and kind == "mine"
  then
    return false
  end
  if kind == "mine" then
    return modules.mining.request(snap)
  end
  return false
end
command = function(kind)
  if not modules or not modules.utils.isActive() then
    return false
  end
  local snap = modules.native.snapshot()
  if not snap then
    return false
  end
  if kind == "apple" and modules.apple.busy() then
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
            flags.weapon = flags.weapon or kind == "sword" or kind == "axe" or kind == "mace" or kind == "spear"
            flags.mace = flags.mace or kind == "mace"
            flags.spear = flags.spear or kind == "spear" and (tonumber(tool:GetAttribute("Lunge")) or 0) > 0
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
        return command("apple")
      end,
      onSpearLunge = function()
        return command("spear")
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
      return { states = { onEatApple = loaded.apple.busy, onBreakBlock = loaded.mining.busy } }
    end,
    getGameContext = function()
      return { state = loaded.combat.state(), actions = loaded.action.history(), nativeAuto = loaded.bridge.autoState() }
    end,
    updateBlockers = {
      function()
        return next(queued) ~= nil
      end,
      loaded.spear.busy,
      loaded.shield.busy,
      loaded.auto_pearl.pending,
      loaded.supplies.busy,
      loaded.organizer.busy,
      loaded.survival.busy,
      loaded.native.busy,
      loaded.apple.busy,
      loaded.mining.busy,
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
local SETUP_ORDER = {
  "units",
  "motion",
  "world",
  "geometry",
  "ballistics",
  "pursuit",
  "layouts",
  "options",
  "action",
  "bridge",
  "attack_clock",
  "camera",
  "zoom",
  "controls",
  "inventory",
  "item_cycle",
  "native",
  "supplies",
  "organizer",
  "aim",
  "target",
  "melee",
  "spear",
  "mace",
  "apple",
  "shield",
  "mining",
  "auto_pearl",
  "survival",
  "combat",
  "input",
  "noclip_adapter",
}
local gameAPI
local Wiring = {}
function Wiring.attach(declaration)
  function declaration.onLoad(api)
    local deps = api.import("games/mcpvp/deps").build(api)
    for _, name in ipairs(SETUP_ORDER) do
      local module = api.import("games/mcpvp/" .. name)
      if module.setup then
        module.setup(api)
      end
    end
    local loaded = { utils = deps.Utils, lifetime = deps.Lifetime }
    for _, name in ipairs(SETUP_ORDER) do
      loaded[name] = api.import("games/mcpvp/" .. name)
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
  declaration.migrateConfig = function(data)
    return import("games/mcpvp/options").migrateConfig(data)
  end
end

return Wiring
