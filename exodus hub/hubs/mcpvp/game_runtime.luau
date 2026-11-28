-- [[ gameruntime ]]
--!optimize 2
local Runtime = {}
local modules, scope, owner
local clearFollow
function Runtime.setup() return true end
function Runtime.reset(pause)
  if not modules then
    return
  end
  if clearFollow then
    clearFollow()
  end
  modules.mcplaunch.reset()
  modules.mcpcombo.reset(nil, pause == true)
  modules.mcpmace.reset(pause == true)
  modules.mcpshield.reset()
  modules.mcpaim.exclusive(false)
  modules.mcpmelee.reset()
  modules.autopearl.reset()
  modules.mcptarget.reset()
  modules.mcpaim.reset()
  modules.mcpsurvival.reset()
end
function Runtime.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  if modules then
    Runtime.reset(true)
    modules.mcpsupplies.reset()
    modules.mcpnative.teardown()
  end
  modules, owner, clearFollow = nil, nil, nil
end
function Runtime.bind(loaded)
  Runtime.teardown()
  modules, scope = loaded, loaded.lifetime.scope()
  local native, target, melee, pearl, supplies, aim, survival =
    loaded.mcpnative, loaded.mcptarget, loaded.mcpmelee, loaded.autopearl, loaded.mcpsupplies, loaded.mcpaim, loaded.mcpsurvival
  local mace, combo, shield, launcher = loaded.mcpmace, loaded.mcpcombo, loaded.mcpshield, loaded.mcplaunch
  local outcome = launcher.outcome()
  local launchSerial, follow = outcome and outcome.serial or 0, nil
  clearFollow = function()
    follow = nil
    local latest = launcher.outcome()
    launchSerial = latest and latest.serial or 0
  end
  local function aerialBusy() return launcher.busy() or combo.busy() or mace.busy() end
  local function followLaunch(snap)
    local outcome = launcher.outcome()
    if outcome and outcome.serial > launchSerial then
      launchSerial = outcome.serial
      follow = outcome
    end
    if not follow or launcher.busy() then
      return
    end
    if follow.character ~= snap.character then
      follow = nil
    else
      combo.signal(snap, follow.mode, follow.target, true)
      follow = nil
    end
  end
  local function run(name, fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then
      if name == "pearl" then
        pearl.reset()
      elseif name == "melee" then
        melee.reset()
      elseif name == "aim" then
        Runtime.reset(true)
      else
        Runtime.reset(true)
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
            supplies.step(current, not pearl.busy() and not survival.busy() and not aerialBusy())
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
    if aerialBusy() or shield.busy() then
      return false
    end
    local density = snap.tool and (tonumber(snap.tool:GetAttribute("Density")) or 0) > 0
    local manual = controller and controller.IsHeld("Attack") or input:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
    if density and (loaded.utils.getConfigValue("MCAutoMace") or mace.suspended() and not manual) then
      return false
    end
    if survival.busy() or pearl.busy() or supplies.busy() then
      -- Item automation must never swallow the player's own native input.
      return true
    end
    if native.blocked(snap) then
      return true
    end
    synchronize(snap)
    local chosen
    if controller and controller.IsHeld("Attack") then
      chosen = target.manual(snap, direction)
    else
      chosen = target.near(snap)
      direction = direction or snap.player:GetAttribute("FrontCameraAimDirection") or snap.camera.CFrame.LookVector
      if chosen and not loaded.mcpgeometry.hit(snap, chosen, snap.tool, direction) then
        chosen = nil
      end
    end
    if chosen and shield.prepare(snap, chosen, snap.tool) then
      return false
    end
    return not melee.request(snap, chosen)
  end
  local warned = false
  local function onInput(event, processed)
    run("input", function()
      if processed or native.isDispatching() or input:GetFocusedTextBox() then
        return
      end
      if aerialBusy() then
        return
      end
      if controller and (controller.Matches(event, "Use") or controller.Matches(event, "Jump")) then
        mace.resume()
        combo.resume()
      end
      local attack = controller and controller.Matches(event, "Attack") or not controller and event.UserInputType == Enum.UserInputType.MouseButton1
      if not attack then
        return
      end
      mace.resume()
      combo.resume()
      local snap = snapshot()
      if not snap then
        return
      end
      target.manual(snap)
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
        if lifetime.alive and aerialBusy() and not native.isDispatching() and (action == "Attack" or action == "Use") then
          return false
        end
        if lifetime.alive and action == "Attack" and not native.isDispatching() then
          run("input", function()
            local snap = snapshot()
            if snap then
              target.manual(snap)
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
        bindRemote("VoxelCombat", "Feedback", function(kind, value, hitTarget, serial, magnitude)
          mace.feedback(kind, value, hitTarget, serial, magnitude)
          if kind == "HitConfirm" and not value then
            target.hit(os.clock())
          end
        end)
        bindRemote("Remotes", "ItemAction", function(...)
          pearl.projectile(...)
          launcher.projectile(...)
        end)
      end
      if aerialBusy() then
        target.observeCombat(snap)
        target.observeView(snap)
      else
        target.observe(snap)
      end
      mace.observe(snap, aerialBusy())
      if pearl.observe(snap) then
        snap = native.snapshot()
        if not snap then
          return
        end
      end
      local surviving = survival.step(snap, not supplies.busy() and not native.busy() and not aerialBusy())
      if surviving and aerialBusy() then
        launcher.reset("Fuga de emergência")
        follow = nil
        combo.reset("Fuga de emergência", true)
        mace.reset(true)
      end
      if not surviving and not supplies.busy() and not pearl.pending() then
        followLaunch(snap)
      end
      if not surviving and not launcher.holdsControls() and not supplies.busy() and not pearl.pending() then
        if not launcher.busy() then
          combo.observe(snap)
        end
        if not combo.launching() then
          mace.prepare(snap, combo.attackTarget())
        end
      end
      supplies.step(snap, not pearl.busy() and not surviving and not aerialBusy())
      aim.exclusive(aerialBusy())
      if surviving or supplies.busy() or native.blocked(snap) then
        melee.reset()
        return
      end
      if aerialBusy() then
        melee.reset()
        if launcher.busy() then
          launcher.step(snap)
        elseif combo.busy() then
          combo.step(snap)
        end
        return
      end
      run("pearl", pearl.prepare, snap)
      if pearl.busy() or native.busy() then
        melee.reset()
        return
      end
      snap = native.snapshot()
      if snap then
        local chosen = target.near(snap) or loaded.mcpaerial.choose(snap, 6, 35)
        if chosen and (loaded.utils.getConfigValue("MCShieldBreak") or shield.busy()) then
          local weapon = native.weapon(snap, chosen)
          if shield.prepare(snap, chosen, weapon) then
            melee.reset()
            return
          end
        elseif shield.busy() then
          shield.reset()
        end
        run("melee", melee.prepare, snap)
      end
    end)
  end)
  scope.connect(service.PostSimulation, function()
    run("melee", function()
      local snap = snapshot()
      if not snap or survival.busy() or supplies.busy() or pearl.busy() or native.busy() then
        return
      end
      if launcher.holdsControls() then
        return
      elseif aerialBusy() then
        mace.strike(snap)
        return
      elseif shield.busy() then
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
        aim.exclusive(aerialBusy())
        if aerialBusy() then
          if native.blocked(snap) or survival.busy() or supplies.busy() then
            loaded.mcpaerial.release()
            aim.observe(snap)
            return
          end
          if mace.committed(snap) and not launcher.holdsControls() then
            mace.aim(snap, dt)
            local current = native.snapshot()
            if current then
              mace.strike(current)
            end
          elseif launcher.busy() then
            launcher.aim(snap, dt)
          elseif combo.busy() then
            combo.aim(snap, dt)
          else
            mace.aim(snap, dt)
          end
          aim.observe(snap)
          return
        end
        loaded.mcpaerial.release()
        target.observeView(snap)
        survival.move(snap)
        if not supplies.busy() and not native.blocked(snap) then
          local aimingPearl = pearl.aim(snap, dt)
          if not aimingPearl and not pearl.busy() and not survival.busy() then
            local weapon = loaded.mcpgeometry.stats(snap.tool).type
            if weapon == "sword" or weapon == "axe" then
              aim.step(snap, target.near(snap), dt)
            elseif weapon == "mace" and loaded.utils.getConfigValue("MCAutoMace") then
              aim.step(snap, nil, dt, nil, true)
            else
              aim.reset()
            end
          end
        end
        aim.observe(snap)
      else
        loaded.mcpaerial.release()
        aim.reset()
      end
    end)
  end)
  return { mode = "mcpvp" }
end
function Runtime.createAPI(loaded)
  local function launch(mode)
    local snap = loaded.utils.isActive() and loaded.mcpnative.snapshot()
    if not snap or loaded.mcpsupplies.busy() or loaded.mcpsurvival.busy() or loaded.autopearl.pending() then
      return false, "Aguarde a ação atual."
    end
    local selected = loaded.mcptarget.current(snap) or loaded.mcptarget.recent(snap, loaded.utils.getConfigValue("MCMaceMemory"))
    local range = loaded.utils.getConfigValue("MCMaceChaseMargin") + 3
    if selected and (not loaded.mcpaerial.feasible(snap, selected) or selected.distance > range) then
      selected = nil
    end
    selected = selected or loaded.mcpaerial.choose(snap, range, 35, nil, nil, true)
    local accepted, reason = loaded.mcplaunch.start(snap, mode, selected)
    if accepted then
      loaded.mcpcombo.reset()
      loaded.mcpmace.reset(false)
      loaded.mcpcombo.resume()
      loaded.mcpmelee.reset()
      loaded.mcpshield.reset()
      loaded.mcpaim.exclusive(true)
    end
    return accepted, reason
  end
  return {
    getUIConfig = function() return loaded.gameui.definition end,
    resetState = Runtime.reset,
    controls = {
      onStopPvP = function() Runtime.reset(true) end,
      onCycleSwordAim = loaded.mcpoptions.cycleAim,
      onMaceWind = function() return launch("wind") end,
      onMaceRocket = function() return launch("rocket") end,
      onMacePearl = function() return launch("pearl") end,
      maceWindActive = function() return loaded.mcplaunch.active("wind") end,
      maceRocketActive = function() return loaded.mcplaunch.active("rocket") end,
      macePearlActive = function() return loaded.mcplaunch.active("pearl") end,
      onThrowPearl = function()
        local snap = loaded.utils.isActive() and loaded.mcpnative.snapshot()
        if not snap then
          return false
        end
        if
          loaded.mcpsupplies.busy()
          or loaded.mcpsurvival.busy()
          or loaded.mcplaunch.busy()
          or loaded.mcpcombo.busy()
          or loaded.mcpmace.busy()
          or loaded.mcpnative.blocked(snap)
        then
          return false
        end
        return loaded.autopearl.throw(snap)
      end,
    },
    readouts = {
      {
        id = "MaceStatus",
        key = "MCMaceStatus",
        anchor = Vector2.new(0.5, 0),
        position = UDim2.fromScale(0.5, 0.14),
        read = function()
          local status = loaded.mcplaunch.busy() and loaded.mcplaunch.status() or loaded.mcpcombo.status()
          if loaded.mcplaunch.busy() or loaded.mcpcombo.busy() or loaded.mcpmace.busy() then
            return status
          end
          return status:find("reinicie", 1, true) and status or ""
        end,
      },
    },
    updateBlockers = {
      loaded.autopearl.pending,
      loaded.mcpsupplies.busy,
      loaded.mcpsurvival.busy,
      loaded.mcpnative.busy,
      loaded.mcplaunch.busy,
      loaded.mcpcombo.busy,
      loaded.mcpmace.busy,
      loaded.mcpshield.busy,
    },
    migrateConfig = function(data)
      local changed = loaded.mcpoptions.migrateConfig(data)
      return loaded.gameui.migrateConfig(data) or changed
    end,
  }
end
Runtime.__contract = { provides = { "setup", "reset", "teardown", "bind", "createAPI" }, requires = {} }
return Runtime
