-- [[ gameruntime ]]
--!optimize 2
local Runtime = {}
local modules, scope, owner
function Runtime.setup() return true end
function Runtime.reset()
  if not modules then
    return
  end
  modules.mcpcombat.reset()
  modules.autopearl.reset()
  modules.mcptarget.reset()
  modules.mcpaim.reset()
  modules.mcpsurvival.reset()
  modules.mcpsupplies.reset()
end
function Runtime.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  if modules then
    Runtime.reset()
    modules.mcpsupplies.reset()
    modules.mcpnative.teardown()
  end
  modules, owner = nil, nil
end
function Runtime.bind(loaded)
  Runtime.teardown()
  modules, scope = loaded, loaded.lifetime.scope()
  local native, target, melee, pearl, supplies, aim, survival, elytra =
    loaded.mcpnative, loaded.mcptarget, loaded.mcpcombat, loaded.autopearl, loaded.mcpsupplies, loaded.mcpaim, loaded.mcpsurvival, loaded.mcpelytra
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
        Runtime.reset()
        supplies.reset()
      end
      loaded.utils.recordError("mcpvp." .. name, tostring(reason))
    end
  end
  local characterScope
  local function synchronize(snap)
    if owner == snap.character then
      return
    end
    Runtime.reset()
    supplies.reset()
    native.reset()
    owner = snap.character
    if characterScope then
      characterScope.destroy()
    end
    characterScope = loaded.lifetime.scope()
    for _, attribute in ipairs({ "OffhandItem", "TotemPoppedAt" }) do
      characterScope.connect(owner:GetAttributeChangedSignal(attribute), function()
        run("supplies", function()
          local current = loaded.utils.isActive() and native.snapshot()
          if current and current.character == owner then
            melee.serviceTotem(current)
          end
        end)
      end)
    end
  end
  scope.add(function()
    if characterScope then
      characterScope.destroy()
      characterScope = nil
    end
  end)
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
  local controller, inputScope
  local nextInputScan = 0
  local input = game:GetService("UserInputService")
  local function gate(snap, direction)
    if not loaded.utils.isActive() then
      return true
    end
    if not loaded.mcpgeometry.melee(snap.tool) then
      return true
    end
    if elytra.busy() or survival.busy() or pearl.busy() or supplies.busy() then
      -- Item automation must never swallow the player's own native input.
      return true
    end
    if native.blocked(snap) then
      return true
    end
    synchronize(snap)
    local chosen = target.manual(snap, direction, true)
    direction = direction or native.realAim(snap)
    if chosen and not loaded.mcpgeometry.hit(snap, chosen, snap.tool, direction) then
      chosen = nil
    end
    return not melee.request(snap, chosen)
  end
  local warned = false
  local function onInput(event, processed)
    run("input", function()
      if not native.isDispatching() and not input:GetFocusedTextBox() then
        local inventoryInput = controller and controller.Matches(event, "Inventory") or not controller and event.KeyCode == Enum.KeyCode.E
        local dropInput = controller and controller.Matches(event, "Drop") or not controller and event.KeyCode == Enum.KeyCode.Q
        if dropInput then
          supplies.manualEdit(snapshot(), true)
        end
        if inventoryInput and not loaded.mcpinventory.isDispatching() then
          supplies.manualEdit(snapshot(), false)
          loaded.mcpinventory.release()
          loaded.mcpsupplies.release()
          melee.reset()
          return
        end
      end
      if processed or native.isDispatching() or input:GetFocusedTextBox() then
        return
      end
      local attack = controller and controller.Matches(event, "Attack") or not controller and event.UserInputType == Enum.UserInputType.MouseButton1
      if not attack then
        return
      end
      local snap = snapshot()
      if not snap then
        return
      end
      if type(event) == "table" and event.RepeatedAttack then
        return
      end
      target.manual(snap, nil, true)
      if loaded.utils.getConfigValue("MCAutoCrit") and not warned then
        local ready, reason = native.gate(gate)
        if not ready and reason then
          warned = true
          loaded.utils.recordError("mcpvp.manual", reason)
        end
      end
    end)
  end
  local function synchronizeInput()
    if os.clock() < nextInputScan then
      return
    end
    nextInputScan = os.clock() + 0.5
    local source = game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput")
    local value = source and require(source)
    if
      type(value) ~= "table"
      or not value.InputBegan
      or type(value.BeginTouch) ~= "function"
      or type(value.Matches) ~= "function"
      or type(value.IsHeld) ~= "function"
    then
      value = nil
    end
    if inputScope and controller == value then
      return
    end
    if inputScope then
      inputScope.destroy()
    end
    controller, inputScope = value, scope.child()
    if controller then
      local current, lifetime = controller, inputScope
      local original = current.BeginTouch
      local function begin(action)
        if lifetime.alive and not native.isDispatching() and not loaded.mcpinventory.isDispatching() then
          if action == "Drop" or action == "Inventory" then
            supplies.manualEdit(snapshot(), action == "Drop")
          end
        end
        if lifetime.alive and action == "Attack" and not native.isDispatching() then
          run("input", function()
            local snap = snapshot()
            if snap then
              target.manual(snap, nil, true)
            end
          end)
        end
        return original(action)
      end
      current.BeginTouch = begin
      lifetime.add(function()
        if current.BeginTouch == begin then
          current.BeginTouch = original
        end
      end)
    end
    inputScope.connect(controller and controller.InputBegan or input.InputBegan, onInput)
  end
  run("input", synchronizeInput)
  local remotes, scanAt = {}, 0
  local function bindRemote(folderName, name, callback)
    local folder = game:GetService("ReplicatedStorage"):FindFirstChild(folderName)
    local remote = folder and folder:FindFirstChild(name)
    local old = remotes[name]
    if old and old.remote == remote then
      return
    end
    if old then
      old.connection:Disconnect()
      remotes[name] = nil
    end
    if remote and remote:IsA("RemoteEvent") then
      remotes[name] = { remote = remote, connection = scope.connect(remote.OnClientEvent, function(...) run(name, callback, ...) end) }
    end
  end
  native.gate(gate)
  local service = game:GetService("RunService")
  scope.connect(service.PreSimulation, function()
    run("frame", function()
      synchronizeInput()
      local snap = snapshot()
      if not snap then
        if owner then
          Runtime.reset()
          supplies.reset()
          owner = nil
        end
        return
      end
      if snap.now >= scanAt then
        scanAt = snap.now + 1
        native.gate(gate)
        bindRemote("VoxelCombat", "Swing", target.noteSwing)
        bindRemote("VoxelCombat", "Feedback", function(kind, blocked)
          if kind == "HitConfirm" or kind == "Immune" then
            local current = native.snapshot()
            local rejected = kind == "Immune" or blocked == true
            local operation = native.attackFeedback(current, rejected)
            if operation and operation.mode == "mace" then
              if not elytra.confirmHit(current, rejected) then
                loaded.mcpmace.confirmHit(current, rejected)
              end
            elseif operation and operation.mode == "melee" then
              target.hit(os.clock(), rejected)
            elseif current and loaded.mcpgeometry.maceKind(current.tool) ~= "wind" then
              target.hit(os.clock(), rejected)
            end
          end
        end)
        bindRemote("Remotes", "ItemAction", pearl.projectile)
      end
      if not elytra.busy() then
        target.observe(snap)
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
      if elytra.busy() then
        melee.strike(snap)
        return
      end
      pearl.trackRange(snap)
      if survival.busy() or supplies.busy() or pearl.busy() or native.busy() then
        return
      end
      melee.strike(snap)
    end)
  end)
  local binding = "ExodusMCPAim_" .. tostring(scope)
  scope.add(function() service:UnbindFromRenderStep(binding) end)
  service:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value + 1, function(dt)
    loaded.mcpinventory.present()
    run("aim", function()
      local snap = snapshot()
      if snap then
        if elytra.render(snap) then
          return
        end
        survival.move(snap)
        if loaded.mcpmace.renderAim(snap, dt) then
          return
        end
        if loaded.mcpmace.canUse(snap) or loaded.mcpmace.windBusy() or loaded.mcpmace.busy() then
          -- Wind Burst owns only its submitted smash ray; no sword aim state is touched.
          return
        end
        target.observeView(snap)
        if not supplies.busy() and not native.blocked(snap) and not native.manualItem(snap) then
          local aimingPearl = pearl.aim(snap, dt)
          if not aimingPearl and not survival.busy() and loaded.mcpgeometry.melee(snap.tool) then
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
  return { mode = "mcpvp" }
end
function Runtime.createAPI(loaded)
  return {
    getUIConfig = function() return loaded.gameui.definition end,
    resetState = Runtime.reset,
    controls = {
      onStopPvP = Runtime.reset,
      onRocketCombo = function()
        local snap = loaded.utils.isActive() and loaded.mcpnative.snapshot()
        if not snap then
          return false
        end
        if loaded.mcpelytra.busy() then
          return loaded.mcpelytra.stop(snap)
        end
        if loaded.mcpsupplies.busy() or loaded.mcpsurvival.busy() or loaded.mcpapple.busy() or loaded.autopearl.busy()
          or loaded.mcpmace.busy() or loaded.mcpmace.windBusy() or loaded.mcpnative.attackPending(snap) then
          return false
        end
        return loaded.mcpelytra.start(snap)
      end,
      onWindFeet = function()
        local snap = loaded.utils.isActive() and loaded.mcpnative.snapshot()
        if not snap or loaded.mcpelytra.busy() or loaded.mcpsupplies.busy() or loaded.mcpsurvival.busy() or loaded.mcpapple.busy() or loaded.autopearl.busy() then
          return false
        end
        return loaded.mcpmace.throwWind(snap)
      end,
      onPursue = function()
        local snap = loaded.utils.isActive() and loaded.mcpnative.snapshot()
        if
          not snap
          or loaded.mcpelytra.busy()
          or loaded.mcpsupplies.busy()
          or loaded.mcpsurvival.busy()
          or loaded.mcpapple.busy()
          or loaded.mcpmace.busy()
          or loaded.mcpmace.windBusy()
        then
          return false
        end
        return loaded.autopearl.pursue(snap)
      end,
      onThrowPearl = function()
        local snap = loaded.utils.isActive() and loaded.mcpnative.snapshot()
        if not snap then
          return false
        end
        if loaded.mcpelytra.busy() or loaded.mcpsupplies.busy() or loaded.mcpsurvival.busy() or loaded.mcpapple.busy() or loaded.mcpmace.busy() or loaded.mcpmace.windBusy() or loaded.mcpnative.blocked(snap) then
          return false
        end
        return loaded.autopearl.throw(snap)
      end,
    },
    updateBlockers = { loaded.mcpelytra.busy, loaded.autopearl.pending, loaded.mcpsupplies.busy, loaded.mcpsurvival.busy, loaded.mcpnative.busy },
    migrateConfig = loaded.mcpoptions.migrateConfig,
  }
end
Runtime.__contract = { provides = { "setup", "reset", "teardown", "bind", "createAPI" }, requires = {} }
return Runtime
