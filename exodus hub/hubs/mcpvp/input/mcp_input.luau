-- [[ mcpinput ]]
--!optimize 2
local Input = {}
local modules, scope, mace, apple, bridge, mining, spear
function Input.setup(deps)
  mace, apple = deps.Mace, deps.Apple
  bridge = deps.Bridge
  mining = deps.Mining
  spear = deps.Spear
  modules = {
    utils = deps.Utils,
    mcpnative = deps.Native,
    mcpgeometry = deps.Geometry,
    mcpinventory = deps.Inventory,
    mcpsupplies = deps.Supplies,
    lifetime = deps.Lifetime,
  }
  return true
end
function Input.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
end
function Input.bind(snapshot, melee, pearl, supplies, survival, target, cancelItems, command)
  Input.teardown()
  scope = modules.lifetime.scope()
  local function run(name, fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then
      modules.utils.recordError("mcpvp." .. name, tostring(reason))
    end
  end
  local native = modules.mcpnative
  local controller, inputScope, matchesGuard
  local nextInputScan = 0
  local input = game:GetService("UserInputService")
  local function gate(snap, direction, submitted)
    if submitted then
      if modules.mcpgeometry.stats(snap.tool).type == "spear" then
        spear.noteManual(snap, direction)
      else
        mace.noteAttack(snap)
      end
      return true
    end
    if modules.mcpgeometry.stats(snap.tool).type == "spear" then
      return true, spear.adjust(snap, direction)
    end
    if apple.busy() or mining.busy() then
      return false
    end
    if not modules.utils.isActive() then
      return true
    end
    if mace.inRange(snap) then
      return false
    end -- one owner for native mobile auto-smash and hub strikes
    if not modules.mcpgeometry.swordMode(snap) then
      return true
    end
    if survival.busy() or pearl.busy() or supplies.busy() then
      -- Item automation must never swallow the player's own native input.
      return true
    end
    if native.blocked(snap) then
      return true
    end
    if modules.utils.getConfigValue("MCAutoCrit") and native.charge(snap) < 1 then
      return false
    end
    local chosen = target.current(snap)
    if chosen and not modules.mcpgeometry.direction(snap, chosen, snap.tool) then
      chosen = nil
    end
    return not melee.request(snap, chosen)
  end
  local warned = false
  local function onInput(event, processed)
    run("input", function()
      if apple.busy() then
        return
      end
      if not native.isDispatching() and not input:GetFocusedTextBox() then
        local inventoryInput = controller and controller.Matches(event, "Inventory") or not controller and event.KeyCode == Enum.KeyCode.E
        local dropInput = controller and controller.Matches(event, "Drop") or not controller and event.KeyCode == Enum.KeyCode.Q
        if dropInput then
          cancelItems()
          supplies.manualEdit(snapshot(), true)
        end
        if inventoryInput and not modules.mcpinventory.isDispatching() then
          cancelItems()
          supplies.manualEdit(snapshot(), false)
          modules.mcpinventory.release()
          modules.mcpsupplies.release()
          melee.reset()
          return
        end
      end
      if native.isDispatching() or input:GetFocusedTextBox() then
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
      if processed and not modules.mcpgeometry.inWeb(snap) then
        return
      end
      target.manual(snap, nil, true)
      -- BlockBreakClient can consume the click on a web before the combat listener sees it.
      if modules.mcpgeometry.inWeb(snap) and modules.mcpgeometry.swordMode(snap) and not native.blocked(snap) then
        local chosen = target.current(snap)
        if chosen and native.attack(snap, chosen) then
          target.attacked(snap, chosen)
        end
        return
      end
      if modules.utils.getConfigValue("MCAutoCrit") and not warned then
        local ready, reason = native.gate(gate)
        if not ready and reason then
          warned = true
          modules.utils.recordError("mcpvp.manual", reason)
        end
      end
    end)
  end
  local function utilityUse()
    if
      not modules.utils.isActive()
      or native.isDispatching()
      or not command
      or apple.busy()
      or (controller and type(controller.IsBlocked) == "function" and controller.IsBlocked())
    then
      return nil
    end
    local snap = snapshot()
    local class = snap and snap.tool and snap.tool:GetAttribute("ClassItem")
    local kind = class == "WindCharge" and "wind" or class == "Pearl" and "pearl"
    if not kind then
      return nil
    end
    return command(kind)
  end
  local function guardRepeatedInput(current, lifetime)
    local previous = current.Matches
    local handled = setmetatable({}, { __mode = "k" })
    local function matches(event, action)
      if lifetime.alive and modules.utils.isActive() and action == "Attack" and type(event) == "table" and event.RepeatedAttack then
        return false
      end
      local matched = previous(event, action)
      -- Matches is also used by native InputEnded handlers. Never submit
      -- a command during release, and let release clear the native held state.
      if matched and action == "Use" and lifetime.alive and not native.isDispatching() and typeof(event) == "Instance" then
        if event.UserInputState ~= Enum.UserInputState.Begin then
          handled[event] = nil
          return matched
        end
        if handled[event] ~= nil then
          return not handled[event]
        end
        local accepted = utilityUse()
        if accepted ~= nil then
          handled[event] = accepted == true
          if accepted then
            return false
          end
        end
      end
      return matched
    end
    current.Matches = matches
    lifetime.add(function()
      if current.Matches == matches then
        current.Matches = previous
      end
    end)
    return matches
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
      or type(value.EndTouch) ~= "function"
      or type(value.Matches) ~= "function"
      or type(value.IsHeld) ~= "function"
    then
      value = nil
    end
    if inputScope and controller == value then
      if matchesGuard and controller.Matches ~= matchesGuard then
        matchesGuard = guardRepeatedInput(controller, inputScope)
      end
      return
    end
    if inputScope then
      inputScope.destroy()
    end
    controller, inputScope, matchesGuard = value, scope.child(), nil
    if controller then
      local current, lifetime = controller, inputScope
      matchesGuard = guardRepeatedInput(current, lifetime)
      local original = current.BeginTouch
      local claimedTouch = false
      if current.Cancelled then
        lifetime.connect(current.Cancelled, function() claimedTouch = false end)
      end
      local function begin(action)
        if lifetime.alive and action == "Use" and not native.isDispatching() then
          if claimedTouch then
            return false
          end
          local accepted = utilityUse()
          if accepted == true then
            claimedTouch = true
            return true
          end
        end
        if
          apple.busy()
          and not native.isDispatching()
          and not modules.mcpinventory.isDispatching()
          and (action == "Use" or action == "Attack" or action == "Drop" or action == "Inventory")
        then
          return false
        end
        if lifetime.alive and not native.isDispatching() and not modules.mcpinventory.isDispatching() then
          if action == "Drop" or action == "Inventory" then
            cancelItems()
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
      local originalEnd = current.EndTouch
      local function finish(action)
        if action == "Use" and claimedTouch and not native.isDispatching() then
          claimedTouch = false
          return
        end
        if action == "Use" and apple.busy() and not native.isDispatching() then
          return
        end
        return originalEnd(action)
      end
      current.BeginTouch, current.EndTouch = begin, finish
      lifetime.add(function()
        if current.EndTouch == finish then
          current.EndTouch = originalEnd
        end
        if current.BeginTouch == begin then
          current.BeginTouch = original
        end
      end)
    end
    inputScope.connect(controller and controller.InputBegan or input.InputBegan, onInput)
  end
  run("input", synchronizeInput)

  -- Input discovery is maintenance, independent of the physics decision path.
  local activation = scope
  local nextAutoScan, autoFailure = 0, nil
  local autoStarted = os.clock()
  local function maintain()
    if scope ~= activation or not activation.alive then
      return
    end
    local ok, reason = pcall(synchronizeInput)
    if not ok then
      modules.utils.recordError("mcpvp.input", tostring(reason))
    end
    if os.clock() >= nextAutoScan then
      nextAutoScan = os.clock() + 2
      run("input.auto", function()
        local ready, reason = bridge.suspendAuto(activation)
        if ready then
          autoFailure = nil
        elseif os.clock() - autoStarted >= 6 and reason ~= autoFailure then
          modules.utils.recordError("mcpvp.input.auto", reason)
          autoFailure = reason
        end
      end)
    end
    -- Discover/silence native producers before hooking their shared attack entry.
    run("input.gate", native.gate, gate)
    activation.delay(0.5, maintain)
  end
  maintain()
  return true
end
Input.__contract = {
  provides = { "setup", "bind", "teardown" },
  requires = {
    Utils = "utils",
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Inventory = "mcpinventory",
    Supplies = "mcpsupplies",
    Lifetime = "lifetime",
    Mace = "mcpmace",
    Apple = "mcpapple",
    Bridge = "mcpbridge",
    Mining = "mcpmining",
    Spear = "mcpspear",
  },
  requiresMethods = {
    Mace = { "inRange", "noteAttack" },
    Apple = { "busy" },
    Bridge = { "suspendAuto" },
    Mining = { "busy" },
    Spear = { "adjust", "noteManual" },
    Utils = { "isActive", "getConfigValue", "recordError" },
    Native = { "blocked", "charge", "realAim", "isDispatching", "gate", "attack" },
    Geometry = { "melee", "hit", "swordMode", "inWeb", "direction", "stats" },
    Inventory = { "release", "isDispatching" },
    Supplies = { "release" },
    Lifetime = { "scope" },
  },
}
return Input
