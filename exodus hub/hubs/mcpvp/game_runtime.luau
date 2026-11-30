-- [[ gameruntime ]]
--!optimize 2
local Runtime = {}
local modules, scope, owner
function Runtime.setup() return true end
function Runtime.reset()
  if not modules then
    return
  end
  for _, name in ipairs({ "mcpcombo", "mcpcombat", "mcpshield", "autopearl", "mcptarget", "mcpaim", "mcpsurvival", "mcpsupplies", "mcpinventory", "mcpnative" }) do
    local ok, reason = pcall(modules[name].reset)
    if not ok then
      modules.utils.recordError("mcpvp.reset." .. name, tostring(reason))
    end
  end
end
function Runtime.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  if modules then
    Runtime.reset()
    modules.mcpcombo.teardown()
    modules.mcpnative.teardown()
  end
  modules, owner = nil, nil
end
function Runtime.bind(loaded)
  Runtime.teardown()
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
        pcall(Runtime.reset)
      end
      loaded.utils.recordError("mcpvp." .. name, tostring(reason))
    end
  end
  local function synchronize(snap)
    if owner ~= snap.character then
      Runtime.reset()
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
    end
    return snap
  end
  local function cancelItems()
    loaded.mcpcombo.reset(true)
    loaded.mcpshield.reset(true)
    loaded.mcpapple.reset(true)
    loaded.mcpmace.reset(true)
    pearl.reset(true)
  end
  loaded.mcpinput.bind(snapshot, melee, pearl, supplies, survival, target, cancelItems)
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
      remotes[name] = { remote = remote, connection = scope.connect(remote.OnClientEvent, function(...) run(name, callback, ...) end) }
    end
  end
  local activation = scope
  local function maintainRemotes()
    if scope ~= activation or not activation.alive then
      return
    end
    run("remotes", function()
      bindRemote("VoxelCombat", "Swing", target.noteSwing)
      bindRemote("VoxelCombat", "Feedback", function(kind, blocked)
        if kind == "HitConfirm" or kind == "Immune" then
          local current = native.snapshot()
          local rejected = kind == "Immune" or blocked == true
          local operation = native.attackFeedback(current, rejected)
          if operation and operation.mode == "mace" then
            loaded.mcpmace.confirmHit(current, rejected, operation.target, operation)
            loaded.mcpcombo.confirmHit(current, rejected, operation.target, operation)
          elseif operation and operation.mode == "melee" then
            target.hit(os.clock(), rejected)
          elseif current and loaded.mcpgeometry.maceKind(current.tool) ~= "wind" then
            target.hit(os.clock(), rejected)
          end
        end
      end)
      bindRemote("Remotes", "ItemAction", pearl.projectile)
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
          Runtime.reset()
          owner = nil
        end
        return
      end
      if loaded.mcpcombo.active() then
        if loaded.mcpcombo.prepare(snap) then
          melee.prepare(snap, loaded.mcpcombo.target())
        end
        return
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
      if loaded.mcpcombo.active() then
        if loaded.mcpcombo.striking() then
          melee.strike(snap)
        end
        return
      end
      pearl.trackRange(snap)
      melee.strike(snap)
    end)
  end)
  local binding = "ExodusMCPAim_" .. tostring(scope)
  scope.add(function() service:UnbindFromRenderStep(binding) end)
  service:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value + 1, function(dt)
    run("aim", function()
      loaded.mcpinventory.present()
      local snap = snapshot()
      if snap then
        if loaded.mcpcombo.active() then
          return
        end
        survival.move(snap)
        if loaded.mcpcamera.manual() then
          native.clearAim()
          loaded.mcpmace.releaseAim()
          target.observeView(snap)
          aim.observe(snap)
          return
        end
        if loaded.mcpshield.busy() then
          native.renderAim(snap, dt, "shield")
          aim.observe(snap)
          return
        end
        local swordMode = loaded.mcpgeometry.swordMode(snap)
        if swordMode then
          loaded.mcpmace.releaseAttack()
          if native.renderAim(snap, dt, "melee") then
            return
          end
        else
          native.clearAim("melee")
          if
            not supplies.busy()
            and not pearl.busy()
            and not loaded.mcpapple.busy()
            and not survival.busy()
            and not loaded.mcpmace.windBusy()
            and not native.blocked(snap)
          then
            loaded.mcpmace.strike(snap)
          end
          if loaded.mcpmace.renderAim(snap, dt) then
            return
          end
          if loaded.mcpmace.canUse(snap) or loaded.mcpmace.windBusy() or loaded.mcpmace.busy() then
            return
          end
        end
        target.observeView(snap)
        if not supplies.busy() and not native.blocked(snap) and not native.manualItem(snap) then
          local aimingPearl = pearl.aim(snap, dt)
          if not aimingPearl and not survival.busy() and loaded.mcpgeometry.swordMode(snap) then
            if loaded.utils.getConfigValue("MCAimLock") then
              local focus = target.lock(snap, snap.tool)
              if focus then
                aim.step(snap, focus, dt)
              end
            else
              aim.step(snap, nil, dt)
            end
          end
        end
        aim.observe(snap)
      end
    end)
  end)
  scope.connect(service.PreAnimation, function()
    if loaded.mcpcombo.active() then
      run("combo", function()
        local snap = snapshot()
        if snap then
          loaded.mcpcombo.apply(snap)
        end
      end)
    end
  end)
  local comboBinding = "ExodusMCPCombo_" .. tostring(scope)
  scope.add(function() service:UnbindFromRenderStep(comboBinding) end)
  service:BindToRenderStep(comboBinding, Enum.RenderPriority.Camera.Value + 3, function(dt)
    if loaded.mcpcombo.active() then
      run("combo", function()
        local snap = snapshot()
        if snap then
          loaded.mcpcombo.render(snap, dt)
        end
      end)
    end
  end)
  return { mode = "mcpvp" }
end
function Runtime.command(kind)
  if not modules or not modules.utils.isActive() then
    return false
  end
  if kind == "rocket" and modules.mcpcombo.active() then
    modules.mcpcombo.stop()
    return true
  end
  local snap = modules.mcpnative.snapshot()
  if kind == "rocket" then
    Runtime.reset()
    owner = snap and snap.character or nil
    return modules.mcpcombo.start(snap)
  end
  if modules.mcpcombo.active() then
    return false
  end
  if kind == "pursue" and snap then
    return modules.autopearl.pursue(snap)
  end
  if
    not snap
    or modules.mcpnative.blocked(snap)
    or modules.mcpsupplies.busy()
    or modules.mcpsurvival.busy()
    or modules.mcpapple.busy()
    or modules.mcpmace.busy()
    or modules.mcpmace.windBusy()
    or modules.autopearl.busy()
  then
    return false
  end
  if kind == "wind" then
    return modules.mcpmace.throwWind(snap)
  end
  if kind == "pursue" then
    return modules.autopearl.pursue(snap)
  end
  if kind == "pearl" then
    return modules.autopearl.throw(snap)
  end
  return false
end
function Runtime.createAPI(loaded)
  return {
    getUIConfig = function() return loaded.gameui.definition end,
    resetState = Runtime.reset,
    controls = {
      onStopPvP = Runtime.reset,
      onRocketCombo = function() return Runtime.command("rocket") end,
      isRocketComboActive = loaded.mcpcombo.active,
      onWindFeet = function() return Runtime.command("wind") end,
      onPursue = function() return Runtime.command("pursue") end,
      onThrowPearl = function() return Runtime.command("pearl") end,
    },
    getGameContext = function() return { state = loaded.mcpcombat.state(), actions = loaded.mcpaction.history() } end,
    updateBlockers = {
      loaded.mcpcombo.active,
      loaded.mcpshield.busy,
      loaded.autopearl.pending,
      loaded.mcpsupplies.busy,
      loaded.mcpsurvival.busy,
      loaded.mcpnative.busy,
      loaded.mcpapple.busy,
      loaded.mcpmace.busy,
      loaded.mcpmace.windBusy,
      loaded.mcpinventory.pending,
      function()
        local snap = loaded.mcpnative.snapshot()
        return snap ~= nil and loaded.mcpnative.attackPending(snap)
      end,
    },
    migrateConfig = loaded.mcpoptions.migrateConfig,
  }
end
Runtime.__contract = { provides = { "setup", "reset", "teardown", "bind", "createAPI", "command" }, requires = {} }
return Runtime
