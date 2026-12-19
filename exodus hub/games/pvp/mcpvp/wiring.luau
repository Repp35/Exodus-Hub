-- [[ games/pvp/mcpvp/wiring: runtime e handlers do Kit PvP ]]
--!optimize 2
-- Liga onLoad/onUnload/updateBlocked/migrateConfig e os controles na
-- declaração do init. Nenhum módulo irmão é importado aqui: tudo nasce
-- no onLoad, a partir da api pública, como o contrato pede.
local modules, scope, owner
local dispatch
local queued, commandSerial = {}, 0
local command
local function resetState()
  table.clear(queued)
  if not modules then
    return
  end
  for _, name in ipairs({ "mcpmining", "mcpcombat", "mcpshield", "autopearl", "mcptarget", "mcpaim", "mcpsurvival", "mcpsupplies", "mcpinventory", "mcpnative" }) do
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
    modules.mcpnative.teardown()
  end
  modules, owner = nil, nil
end
local function bindRuntime(loaded)
  teardownRuntime()
  modules, scope = loaded, loaded.lifetime.scope()
  local native, target, melee, pearl, supplies, aim, survival =
    loaded.mcpnative, loaded.mcptarget, loaded.mcpcombat, loaded.autopearl, loaded.mcpsupplies, loaded.mcpaim, loaded.mcpsurvival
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
      loaded.mcpmace.observe(snap)
    end
    return snap
  end
  local function cancelItems()
    table.clear(queued)
    if loaded.mcpapple.busy() then
      return
    end
    loaded.mcporganizer.reset()
    loaded.mcpspear.reset(true)
    loaded.mcpshield.reset(true)
    loaded.mcpapple.reset(true)
    loaded.mcpmace.reset(true)
    loaded.mcpmining.reset(true)
    pearl.reset(true)
  end
  loaded.mcpinput.bind(snapshot, melee, pearl, supplies, survival, target, cancelItems, command)
  scope.add(loaded.mcpinput.teardown)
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
    run("remotes", function()
      bindRemote("VoxelCombat", "Swing", target.noteSwing)
      bindRemote("VoxelCombat", "Feedback", function(kind, blocked, feedbackCharacter)
        loaded.mcpspear.feedback(kind, blocked, feedbackCharacter)
        if kind == "HitConfirm" or kind == "Immune" then
          local current = native.snapshot()
          local rejected = kind == "Immune" or blocked == true
          local operation = native.attackFeedback(current, rejected)
          if operation or current then
            target.hit(os.clock(), rejected, operation)
          end
          if operation and operation.mode == "mace" then
            loaded.mcpmace.confirmHit(current, rejected, operation.target, operation)
          end
        end
      end)
      bindRemote("Remotes", "ItemAction", pearl.projectile)
      bindRemote("Remotes", "BlockBreak", loaded.mcpmining.feedback)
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
          if request.character ~= snap.character or request.selection ~= snap.selection or snap.now >= request.deadline or loaded.mcpinventory.manual() then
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
          -- A ready press owns a single dispatch attempt. A second queued
          -- press must not cancel it in the same physics phase.
          queued[entry.kind] = nil
          dispatch(entry.kind, entry.request.deadline)
          snap = snapshot() or snap
        end
      end
      if target.observe(snap) then
        native.clearAim()
        loaded.mcpmelee.reset()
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
      if loaded.mcpapple.busy() or loaded.mcpmining.busy() or loaded.mcporganizer.busy() then
        return
      end
      pearl.trackRange(snap)
      melee.strike(snap)
    end)
  end)
  -- VoxelAirMovement integrates position/fall distance on Heartbeat. Inspect
  -- that updated pose as well as the physics phases, before the next camera frame.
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
      loaded.mcpinventory.present()
      local snap = snapshot()
      if snap then
        melee.contact(snap)
        if loaded.mcpapple.busy() or loaded.mcpmining.busy() or loaded.mcporganizer.busy() then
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
        if loaded.mcpcamera.manual() then
          aim.manual(snap, current and current.character)
          if not focus then
            native.clearAim()
            loaded.mcpmace.releaseAim()
            target.observeView(snap)
            aim.observe(snap)
            return
          end
        end
        if loaded.mcpshield.busy() then
          loaded.mcpshield.renderAim(snap, dt)
          aim.observe(snap)
          return
        end
        if loaded.mcpspear.active() then
          aim.observe(snap)
          return
        end
        local swordMode = loaded.mcpgeometry.swordMode(snap)
        if swordMode and not loaded.mcpmace.busy() and not loaded.mcpmace.inRange(snap) then
          native.renderAim(snap, dt, "melee")
        else
          native.clearAim("melee")
          loaded.mcpmace.renderAim(snap, dt)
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
  local snap = modules.mcpnative.snapshot()
  if snap and (kind == "wind" or kind == "pearl" or kind == "pursue" or kind == "spear") then
    if modules.mcpapple.busy() or modules.mcpinventory.manual() then
      return false
    end
    -- A manual utility claims input now. Old acknowledgements never queue it
    -- or restore another item over it after their delayed feedback arrives.
    modules.mcporganizer.reset()
    modules.mcpmining.reset(true)
    modules.mcpshield.reset(true)
    modules.mcpspear.reset(true)
    if kind == "wind" then
      modules.mcpmace.reset(true)
    else
      modules.mcpmace.interrupt()
    end
    modules.autopearl.releaseInput(snap)
    modules.mcpinventory.close(true)
    modules.mcpsupplies.release()
    modules.mcpsurvival.reset()
    modules.mcpmelee.reset()
    modules.mcpnative.clearAim()
    snap = modules.mcpnative.snapshot() or snap
    if kind == "wind" then
      return modules.mcpmace.throwWind(snap, deadline)
    elseif kind == "spear" then
      return modules.mcpspear.request(snap)
    end
    modules.autopearl.reset(true)
    if kind == "pursue" then
      return modules.autopearl.pursue(snap, deadline)
    end
    return modules.autopearl.throw(snap, deadline)
  end
  if modules.mcporganizer.busy() then
    return false
  end
  if kind == "apple" and snap then
    if modules.mcpapple.busy() then
      return modules.mcpapple.request(snap)
    end
    local previous = snap.tool
    modules.mcpmining.reset(true)
    modules.mcpspear.reset(true)
    modules.mcpshield.reset(true)
    modules.mcpmace.reset(true)
    modules.autopearl.reset(true)
    modules.mcpsupplies.release()
    modules.mcpinventory.reset()
    modules.mcpsurvival.reset()
    modules.mcpmelee.reset()
    modules.mcpnative.clearAim()
    return modules.mcpapple.request(modules.mcpnative.snapshot() or snap, previous)
  end
  if modules.mcpapple.busy() or modules.mcpmining.busy() then
    return false
  end
  if
    not snap
    or modules.mcpnative.blocked(snap)
    or modules.mcpspear.busy()
    or modules.mcpshield.busy()
    or modules.mcpsupplies.busy()
    or modules.mcpsurvival.busy()
    or modules.mcpapple.busy()
    or modules.mcpmace.busy()
    or modules.mcpmace.windBusy() and kind == "mine"
    or modules.autopearl.busy() and kind == "mine"
  then
    return false
  end
  if kind == "mine" then
    return modules.mcpmining.request(snap)
  end
  return false
end
command = function(kind)
  if not modules or not modules.utils.isActive() then
    return false
  end
  local snap = modules.mcpnative.snapshot()
  if not snap then
    return false
  end
  if kind == "apple" and modules.mcpapple.busy() then
    queued[kind] = nil
    return dispatch(kind)
  end
  local remaining = modules.mcpnative.commandDelay(snap, kind)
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
      for slot, tool in pairs(loaded.mcpinventory.slots() or {}) do
        if tool and (tool.Parent == character or tool.Parent == backpack) and (tonumber(tool:GetAttribute("Count")) or 1) > 0 then
          flags.inventory = true
          local class = tool:GetAttribute("ClassItem")
          if class == "Totem" then
            flags.totem = true
          end
          flags.potion = flags.potion or class == "StrengthPotion" or class == "SpeedPotion"
          if slot <= 9 then
            local kind = loaded.mcpgeometry.stats(tool).type
            flags.melee = flags.melee or kind == "sword" or kind == "axe" or loaded.mcpgeometry.maceKind(tool) == "breach"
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
        MCAutoOrganize = loaded.mcporganizer.available(character),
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
        if not loaded.mcpapple.busy() then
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
      return { states = { onEatApple = loaded.mcpapple.busy, onBreakBlock = loaded.mcpmining.busy } }
    end,
    getGameContext = function()
      return { state = loaded.mcpcombat.state(), actions = loaded.mcpaction.history(), nativeAuto = loaded.mcpbridge.autoState() }
    end,
    updateBlockers = {
      function()
        return next(queued) ~= nil
      end,
      loaded.mcpspear.busy,
      loaded.mcpshield.busy,
      loaded.autopearl.pending,
      loaded.mcpsupplies.busy,
      loaded.mcporganizer.busy,
      loaded.mcpsurvival.busy,
      loaded.mcpnative.busy,
      loaded.mcpapple.busy,
      loaded.mcpmining.busy,
      loaded.mcpmace.busy,
      loaded.mcpmace.windBusy,
      -- busy(), not pending(): pending stays set until the InventoryAction
      -- RPC returns, so a hung InvokeServer would block updates forever.
      -- busy() drops the operation once it expires (3s timeout in step),
      -- while still covering the hand-restore window and the open lease.
      loaded.mcpinventory.busy,
      function()
        local snap = loaded.mcpnative.snapshot()
        return snap ~= nil and loaded.mcpnative.attackPending(snap)
      end,
      -- Fight in progress: activity stamps on engage/manual swing/damage
      -- taken/confirmed hit and quiet() clears 3s after the last one.
      -- snapshot() is built fresh per call (now = os.clock()), so this
      -- self-clears even if the combat loop died; dead/no character
      -- snapshots to nil and unblocks. Never Target.state() ~= "idle":
      -- a fight context can linger long after the fight ends.
      function()
        local snap = loaded.mcpnative.snapshot()
        return snap ~= nil and not loaded.mcptarget.quiet(snap, 3)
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
  "attackclock",
  "camera",
  "zoom",
  "controls",
  "inventory",
  "itemcycle",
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
local LOADED_NAMES = {
  mcpnative = "native",
  mcptarget = "target",
  mcpcombat = "combat",
  autopearl = "auto_pearl",
  mcpsupplies = "supplies",
  mcpaim = "aim",
  mcpsurvival = "survival",
  mcpmace = "mace",
  mcpapple = "apple",
  mcporganizer = "organizer",
  mcpspear = "spear",
  mcpshield = "shield",
  mcpmining = "mining",
  mcpinput = "input",
  mcpinventory = "inventory",
  mcpcamera = "camera",
  mcpgeometry = "geometry",
  mcpmelee = "melee",
  mcpbridge = "bridge",
  mcpaction = "action",
  mcpoptions = "options",
}
local gameAPI
local Wiring = {}
function Wiring.attach(declaration)
  function declaration.onLoad(api)
    local deps = api.import("games/pvp/mcpvp/deps").build(api)
    for _, name in ipairs(SETUP_ORDER) do
      local module = api.import("games/pvp/mcpvp/" .. name)
      if module.setup then
        module.setup(api)
      end
    end
    local loaded = { utils = deps.Utils, lifetime = deps.Lifetime }
    for oldName, name in pairs(LOADED_NAMES) do
      loaded[oldName] = api.import("games/pvp/mcpvp/" .. name)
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
    return import("games/pvp/mcpvp/options").migrateConfig(data)
  end
end
return Wiring
