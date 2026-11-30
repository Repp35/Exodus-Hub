-- [[ mcpinput ]]
--!optimize 2
local Input = {}
local modules, scope, mace, rocket
function Input.setup(deps)
  mace, rocket = deps.Mace, deps.Rocket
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
function Input.bind(snapshot, melee, pearl, supplies, survival, target, cancelItems)
  Input.teardown()
  scope = modules.lifetime.scope()
  local function run(name, fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then
      modules.utils.recordError("mcpvp." .. name, tostring(reason))
    end
  end
  local native = modules.mcpnative
  local controller, inputScope
  local nextInputScan = 0
  local input = game:GetService("UserInputService")
  local function gate(snap, direction)
    if not modules.utils.isActive() then
      return true
    end
    if rocket.busy() or mace.canUse(snap) then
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
    local chosen = target.current(snap)
    direction = direction or native.realAim(snap)
    if chosen and not modules.mcpgeometry.hit(snap, chosen, snap.tool, direction) then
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
          cancelItems()
          supplies.manualEdit(snapshot(), true)
        end
        if inventoryInput and not modules.mcpinventory.isDispatching() then
          cancelItems()
          supplies.manualEdit(snapshot(), false)
          modules.mcpinventory.release()
          modules.mcpsupplies.release()
          if not rocket.busy() then melee.reset() end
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
      if not rocket.busy() then
        target.manual(snap, nil, true)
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
              if not rocket.busy() then
                target.manual(snap, nil, true)
              end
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

  -- Input discovery is maintenance, independent of the physics decision path.
  local activation = scope
  local function maintain()
    if scope ~= activation or not activation.alive then
      return
    end
    local ok, reason = pcall(synchronizeInput)
    if not ok then
      modules.utils.recordError("mcpvp.input", tostring(reason))
    end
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
    Rocket = "mcprocket",
  },
  requiresMethods = {
    Rocket = { "busy" },
    Mace = { "canUse" },
    Utils = { "isActive", "getConfigValue", "recordError" },
    Native = { "blocked", "realAim", "isDispatching", "gate" },
    Geometry = { "melee", "hit", "swordMode" },
    Inventory = { "release", "isDispatching" },
    Supplies = { "release" },
    Lifetime = { "scope" },
  },
}
return Input
