-- [[ mcpnative ]]
--!optimize 2
local Native = {}
local utils, bridge, geometry, inventory, player, storage, controller
local dispatching, callback, hooked, original, hooker, restoreAim
local lastAttack, lastUse, nextHook = -math.huge, {}, 0
local observed, heldTool = nil, nil
local preferred, expected
local selectionRevision, manualChoice = 0, false
local inventorySelection = 0
local sprintOwner, sprintWasOn, sprintAt
local nextLibraryScan = 0
local dispatchUntil = 0
local actions, attackClock
local jumpAction, sprintAction, resumeAction
local holdingUse, itemLock
local pendingAttacks, visualHits = {}, {}
local libraries = {}
local useFunction, useTables
local function releaseStaleInput()
  if dispatching and os.clock() >= dispatchUntil then
    if restoreAim then
      restoreAim()
    else
      dispatching = false
    end
  end
end
local function library(name)
  local source = storage:FindFirstChild(name)
  local cached = libraries[name]
  if cached and cached.source == source then
    return cached.value
  end
  local ok, value = pcall(function() return source and require(source) end)
  if ok and type(value) == "table" then
    libraries[name] = { source = source, value = value }
  end
  return ok and type(value) == "table" and value or nil
end
local function withoutWebCollision(snap, fn)
  local reach = geometry.worldReach(snap.tool)
  local changed = {}
  local ok, result = pcall(function()
    for _, part in ipairs(geometry.webs()) do
      if part.Parent and part.CanCollide and (part.Position - snap.eye).Magnitude <= reach + part.Size.Magnitude * 0.5 then
        changed[#changed + 1] = part
        part.CanCollide = false
      end
    end
    return fn()
  end)
  for _, part in ipairs(changed) do
    pcall(function() part.CanCollide = true end)
  end
  if not ok then
    error(result, 0)
  end
  return result
end
function Native.setup(deps)
  utils, bridge, geometry, inventory, actions = deps.Utils, deps.Bridge, deps.Geometry, deps.Inventory, deps.Actions
  attackClock = deps.AttackClock
  player, storage = utils.getLocalPlayer(), game:GetService("ReplicatedStorage")
  controller = library("ControllerInput")
  nextLibraryScan = 0
  return true
end
function Native.snapshot(now)
  releaseStaleInput()
  if os.clock() >= nextLibraryScan then
    nextLibraryScan = os.clock() + 0.5
    controller = controller or library("ControllerInput")
  end
  if not geometry.ready() then
    return nil
  end
  local character = player.Character
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local human = character and character:FindFirstChildOfClass("Humanoid")
  local camera = workspace.CurrentCamera
  if not root or not human or human.Health <= 0 or not camera or not geometry.allowed(character) then
    return nil
  end
  local tool = character:FindFirstChildOfClass("Tool")
  if
    itemLock
    and itemLock.character == character
    and itemLock.tool.Parent
    and (tonumber(itemLock.tool:GetAttribute("Count")) or 1) > 0
    and tool ~= itemLock.tool
  then
    Native.equip({ character = character, humanoid = human }, itemLock.tool)
    tool = character:FindFirstChildOfClass("Tool")
  end
  now = now or os.clock()
  local automaticSerial, automaticCharacter, automaticTool, automaticEmpty = inventory.selection()
  if observed ~= character then
    observed, heldTool = character, tool
    preferred, expected = tool, nil
    selectionRevision, manualChoice = 0, tool ~= nil and not geometry.melee(tool)
  elseif heldTool ~= tool then
    local consumed = tool == nil
      and (
        expected and (not expected.Parent or (tonumber(expected:GetAttribute("Count")) or 1) <= 0)
        or heldTool and (not heldTool.Parent or (tonumber(heldTool:GetAttribute("Count")) or 1) <= 0)
      )
    local automatic = automaticCharacter == character and (automaticSerial ~= inventorySelection and tool == automaticTool or tool == nil and automaticEmpty)
    if (tool ~= expected or tool == nil) and not consumed and not automatic then
      preferred = tool
      manualChoice = true
      selectionRevision += 1
    end
    heldTool, expected = tool, nil
  end
  inventorySelection = automaticSerial
  local snap = {
    player = player,
    character = character,
    root = root,
    humanoid = human,
    camera = camera,
    eye = geometry.eye(root, character),
    tool = tool,
    now = now,
    selection = selectionRevision,
  }
  attackClock.observe(snap)
  if jumpAction then
    Native.jumpState(snap)
  end
  if sprintAction then
    actions.resolve(sprintAction, snap, snap.character:GetAttribute("Sprinting") ~= true and true or nil)
  end
  if resumeAction then
    actions.resolve(resumeAction, snap, snap.character:GetAttribute("Sprinting") == true and true or nil)
  end
  return snap
end
function Native.blocked(snap)
  releaseStaleInput()
  return dispatching == true
    or (controller and type(controller.IsBlocked) == "function" and controller.IsBlocked())
    or player:GetAttribute("MenuOpen") == true
    or snap.character:GetAttribute("EatingApple") == true
    or snap.character:GetAttribute("DrinkingPotion") == true
    or snap.character:GetAttribute("BowDrawStarted")
    or player:GetAttribute("OffhandUsing") == true
    or snap.root.Anchored
end
function Native.find(snap, kind, hotbarOnly)
  local slots, backpack = inventory.slots(), player:FindFirstChild("Backpack")
  for slot = 1, hotbarOnly and 9 or 36 do
    local tool = slots and slots[slot]
    if
      tool
      and (tool.Parent == snap.character or tool.Parent == backpack)
      and (tonumber(tool:GetAttribute("Count")) or 1) > 0
      and (tool:GetAttribute("ClassItem") == kind or geometry.stats(tool).type == kind)
    then
      return tool
    end
  end
  if hotbarOnly then
    return nil
  end
  for _, parent in ipairs({ snap.character, player:FindFirstChild("Backpack") }) do
    for _, tool in ipairs(parent and parent:GetChildren() or {}) do
      if
        tool:IsA("Tool")
        and (tool:GetAttribute("ClassItem") == kind or geometry.stats(tool).type == kind)
        and (tonumber(tool:GetAttribute("Count")) or 1) > 0
      then
        return tool
      end
    end
  end
  return nil
end
function Native.hasTotem(snap)
  if snap.totemAvailable == nil then
    snap.totemAvailable = snap.character:GetAttribute("OffhandItem") == "totem" and (tonumber(snap.character:GetAttribute("OffhandCount")) or 1) > 0
      or Native.find(snap, "Totem") ~= nil
  end
  return snap.totemAvailable
end
function Native.lockItem(snap, tool)
  local token = { character = snap.character, tool = tool }
  itemLock = token
  return token
end
function Native.unlockItem(token)
  if itemLock == token then
    itemLock = nil
  end
end
function Native.equip(snap, tool)
  if itemLock and itemLock.character == snap.character and itemLock.tool ~= tool then
    return false
  end
  if inventory.manual() then
    return false
  end
  if not tool or not tool.Parent or (tool.Parent ~= snap.character and tool.Parent ~= player:FindFirstChild("Backpack")) then
    return false
  end
  if dispatching and tool.Parent ~= snap.character then
    return false
  end
  if snap.character:FindFirstChildOfClass("Tool") == tool then
    snap.tool = tool
    attackClock.observe(snap)
    return true
  end
  expected = tool
  local slots = inventory.slots()
  if slots then
    for slot = 1, 9 do
      if slots[slot] == tool then
        local selected = inventory.select(snap, slot)
        if not selected then
          expected = nil
        else
          attackClock.observe(snap)
        end
        return selected
      end
    end
  end
  expected = nil
  return snap.character:FindFirstChildOfClass("Tool") == tool
end
local function selectable(snap, tool)
  if not tool or not tool.Parent or (tonumber(tool:GetAttribute("Count")) or 1) <= 0 then
    return false
  end
  if tool.Parent ~= snap.character and tool.Parent ~= player:FindFirstChild("Backpack") then
    return false
  end
  local slots = inventory.slots()
  if not slots then
    return true
  end
  for slot = 1, 9 do
    if slots[slot] == tool then
      return true
    end
  end
  return false
end
function Native.equipStoredPotion(snap, tool)
  local class = tool and tool:GetAttribute("ClassItem")
  if (class ~= "StrengthPotion" and class ~= "SpeedPotion") or not Native.canUse(snap, tool) or inventory.manual() or itemLock then
    return false
  end
  if snap.character:FindFirstChildOfClass("Tool") == tool then
    snap.tool = tool
    return true
  end
  if tool.Parent ~= player:FindFirstChild("Backpack") then
    return false
  end
  local slots, stored = inventory.slots(), false
  for slot = 10, 36 do
    if slots and slots[slot] == tool then
      stored = true
      break
    end
  end
  if not stored then
    return false
  end
  -- ItemClient.use reads the held Tool, not its hotbar slot. Preserve the
  -- native slot table and inventory visibility; server effect confirms Use.
  expected = tool
  local ok = pcall(snap.humanoid.EquipTool, snap.humanoid, tool)
  if not ok or snap.character:FindFirstChildOfClass("Tool") ~= tool then
    expected = nil
    return false
  end
  snap.tool = tool
  attackClock.observe(snap)
  return true
end
-- Held() and performAttack read the equipped Tool, including an owned reserve
-- weapon. Do not open/rearrange the inventory to perform a contact-time swap.
function Native.equipCombat(snap, tool)
  local kind = geometry.stats(tool).type
  if kind ~= "mace" and kind ~= "axe" then
    return false
  end
  if
    inventory.manual()
    or dispatching
    or itemLock and itemLock.character == snap.character and itemLock.tool ~= tool
    or tool.Parent ~= snap.character and tool.Parent ~= player:FindFirstChild("Backpack")
  then
    return false
  end
  local slots = inventory.slots()
  for slot = 1, 9 do
    if slots and slots[slot] == tool then
      return Native.equip(snap, tool)
    end
  end
  -- An owned reserve Tool remains selectable even when the local slot cache
  -- has not exposed it. Its actual hand state confirms EquipTool.
  if snap.character:FindFirstChildOfClass("Tool") == tool then
    snap.tool = tool
    attackClock.observe(snap)
    return true
  end
  expected = tool
  local ok = pcall(snap.humanoid.EquipTool, snap.humanoid, tool)
  if not ok or snap.character:FindFirstChildOfClass("Tool") ~= tool then
    expected = nil
    return false
  end
  snap.tool = tool
  attackClock.observe(snap)
  return true
end
function Native.restore(snap, previous, exact, selection)
  if inventory.manual() then
    return true
  end
  if selection ~= nil then
    if snap.selection ~= selection then
      return true
    end
  elseif Native.manualItem(snap) then
    return true
  end
  if exact then
    if selectable(snap, previous) then
      return Native.equip(snap, previous)
    elseif previous == nil then
      snap.humanoid:UnequipTools()
      return snap.character:FindFirstChildOfClass("Tool") == nil
    end
  end
  local tool = selectable(snap, preferred) and preferred
    or selectable(snap, previous) and geometry.stats(previous).type and previous
    or Native.find(snap, "sword", true)
    or selectable(snap, previous) and previous
  return not tool or Native.equip(snap, tool)
end
function Native.manualItem(snap)
  return inventory.manual() or manualChoice and (preferred == nil or not geometry.melee(preferred) and geometry.stats(preferred).type ~= "mace")
end
function Native.keep(tool)
  preferred, manualChoice = tool, true
end
function Native.weapon(snap, target)
  if Native.manualItem(snap) then
    return nil
  end
  local tool = preferred
  if tool and not selectable(snap, tool) then
    tool = nil
  end
  -- A manually selected Density mace suspends ground combos instead of forcing a sword.
  if tool and not geometry.melee(tool) then
    return nil
  end
  tool = tool or (geometry.melee(snap.tool) and snap.tool) or Native.find(snap, "sword", true)
  return tool
end
function Native.holdUse(snap, begin)
  if not begin then
    if holdingUse then
      local wasDispatching = dispatching
      dispatching = true
      pcall(holdingUse.controller.EndTouch, "Use")
      dispatching = wasDispatching
    end
    holdingUse = nil
    return true
  end
  if not controller or type(controller.BeginTouch) ~= "function" or type(controller.EndTouch) ~= "function" then
    return false
  end
  if holdingUse and holdingUse.character == snap.character then
    return true
  end
  if holdingUse then
    Native.holdUse(nil, false)
  end
  if Native.blocked(snap) then
    return false
  end
  dispatching, dispatchUntil = true, os.clock() + 0.5
  local ok, accepted = pcall(controller.BeginTouch, "Use")
  dispatching = false
  if not ok then
    pcall(controller.EndTouch, "Use")
    utils.recordError("mcpvp.native.hold", tostring(accepted))
  end
  holdingUse = ok and accepted and { character = snap.character, controller = controller } or nil
  return holdingUse ~= nil
end
function Native.appleDuration(tool)
  local duration = tonumber(tool and tool:GetAttribute("EatingDuration"))
  if not duration and tool then
    duration = (tonumber((tool:GetAttribute("EatingUntil"))) or 0) - (tonumber((tool:GetAttribute("EatingStarted"))) or 0)
  end
  if duration and duration > 0 and duration < 10 then
    return duration
  end
  local config = library("GameConfig")
  return config and config.Items and config.Items.GoldenApple and tonumber(config.Items.GoldenApple.eat) or 1.6
end
function Native.charge(snap, ahead) return attackClock.value(snap, ahead) end
function Native.realAim(snap)
  local direction = player:GetAttribute("FrontCameraAimDirection")
  return typeof(direction) == "Vector3" and direction.Magnitude > 0.001 and direction.Unit or snap.camera.CFrame.LookVector
end
local function potionAllowed(snap, tool)
  local class = tool and tool:GetAttribute("ClassItem")
  return type(class) ~= "string" or not string.find(class, "Potion", 1, true) or geometry.potionGrounded(snap)
end
local function aimFrameAt(origin, direction)
  local up = math.abs(direction.Unit.Y) > 0.9999 and Vector3.new(0, 0, -1) or Vector3.new(0, 1, 0)
  return CFrame.lookAt(origin, origin + direction, up)
end
-- performAttack returns nil on both rejection and submission. Its sequence
-- advances only at a FireServer call; inspect the native closure, not our hook.
local function attackValues(fn)
  local values = fn and bridge.upvalues(fn)
  local folder = storage and storage:FindFirstChild("VoxelCombat")
  local remote = folder and folder:FindFirstChild("Attack")
  if not values or not remote then
    return nil
  end
  for _, value in pairs(values) do
    if value == remote then
      return table.clone(values)
    end
  end
  return nil
end
local function attackSent(before, after)
  if not before or not after then
    return nil
  end
  for key, value in pairs(before) do
    if type(value) == "number" and value >= 0 and value % 1 == 0 and after[key] == value + 1 then
      return true
    end
  end
  return false
end
local function call(action, snap, direction)
  if
    typeof(direction) ~= "Vector3"
    or direction.Magnitude ~= direction.Magnitude
    or direction.Magnitude < 0.001
    or direction.Magnitude == math.huge
    or Native.blocked(snap)
    or action == "Use" and not potionAllowed(snap, snap.tool)
  then
    return false
  end
  local fn = bridge.get(action == "Attack" and "attack" or "use")
  local nativeAttack = action == "Attack" and (fn == hooked and original or fn)
  local beforeAttack = nativeAttack and attackValues(nativeAttack)
  local oldDirection, oldFrame = player:GetAttribute("FrontCameraAimDirection"), player:GetAttribute("FrontCameraAimCFrame")
  local aimFrame
  local function restore()
    if restoreAim ~= restore then
      return
    end
    -- Release ownership first, even if an attribute restoration fails.
    restoreAim, dispatching = nil, false
    local ok, reason = pcall(function()
      if player:GetAttribute("FrontCameraAimDirection") == direction then
        player:SetAttribute("FrontCameraAimDirection", oldDirection)
      end
      if aimFrame and player:GetAttribute("FrontCameraAimCFrame") == aimFrame then
        player:SetAttribute("FrontCameraAimCFrame", oldFrame)
      end
    end)
    if not ok then
      utils.recordError("mcpvp.input.restore", tostring(reason))
    end
  end
  restoreAim, dispatching, dispatchUntil = restore, true, os.clock() + 0.5
  local marker = snap.character:GetAttribute("LocalAttackSwing")
  local ok, accepted = pcall(function()
    aimFrame = aimFrameAt(snap.eye, direction)
    player:SetAttribute("FrontCameraAimDirection", direction)
    player:SetAttribute("FrontCameraAimCFrame", aimFrame)
    -- Revalidate after all equip/aim work, immediately before the native click.
    if action == "Use" and not potionAllowed(snap, snap.tool) then
      return false
    end
    if fn then
      if action == "Attack" then
        return withoutWebCollision(snap, function() return fn(direction) ~= false end)
      end
      return fn(direction) ~= false
    end
    if not controller or type(controller.BeginTouch) ~= "function" or type(controller.EndTouch) ~= "function" then
      return false
    end
    local began, result = pcall(controller.BeginTouch, action)
    if not began then
      pcall(controller.EndTouch, action)
      error(result, 0)
    end
    if not result then
      return false
    end
    controller.EndTouch(action)
    return true
  end)
  if fn or not ok then
    restore()
  else
    task.defer(restore)
  end
  if not ok then
    utils.recordError("mcpvp.native." .. action, tostring(accepted))
    return false
  end
  if action == "Attack" and fn then
    local submitted = attackSent(beforeAttack, attackValues(nativeAttack))
    if submitted ~= nil then
      return submitted
    end
    -- Executors without readable native upvalues retain the native input fallback.
    return accepted == true
  end
  if action == "Use" and fn then
    local class = snap.tool and snap.tool:GetAttribute("ClassItem")
    local config = library("GameConfig")
    local item = config and config.Items and config.Items[class]
    local drinking = class == "InvisPotion" or item and item.effect and not item.splash
    -- ItemClient returns nil for both rejection and success. Non-drinking uses
    -- advance LocalAttackSwing only when the native function actually submits Use.
    if not drinking then
      return snap.character:GetAttribute("LocalAttackSwing") ~= marker
    end
  end
  return accepted == true
end
-- Three-state result: nil = outstanding, true = observed success, false = failure/cancellation.
-- A local swing, input return, or elapsed time is never a success signal.
function Native.useState(snap, action, effect)
  if not action.requestAt or action.character ~= snap.character or action.selection ~= nil and action.selection ~= snap.selection then
    return false
  end
  local tool = action.tool
  local remaining = tonumber(tool:GetAttribute("Count"))
  local consumed = remaining ~= nil and remaining < action.count or not tool.Parent and action.count <= 1
  local evidence
  if effect then
    local expiry = tonumber(snap.character:GetAttribute("Effect_" .. effect)) or 0
    if expiry > (action.effectBefore or 0) and expiry > workspace:GetServerTimeNow() then
      evidence = true
    end
  elseif consumed then
    evidence = true
  end
  return actions.resolve(action, snap, evidence)
end
function Native.beginUse(snap, action, direction, effect)
  if action.character ~= snap.character or snap.character:FindFirstChildOfClass("Tool") ~= action.tool or action.status ~= "prepared" then
    return false
  end
  action.count = tonumber(action.tool:GetAttribute("Count")) or 0
  action.effectBefore = effect and (tonumber(snap.character:GetAttribute("Effect_" .. effect)) or 0) or nil
  -- Register before dispatch: synchronous callbacks may already observe this request.
  if not actions.submit(action, snap, action.timeout or 3) then
    return false
  end
  local sent, attempted = Native.use(snap, action.tool, direction)
  if not attempted then
    -- Rejection ends this command; a later cooldown must not revive it.
    actions.cancel(action, snap.now, "use_unavailable")
    action.requestAt = nil
    return false
  end
  action.submitted = sent == true
  return true
end
-- Acknowledgements remain pending independently of scheduling the next command.
-- Feedback has no sequence id; consume the oldest live request, never invent success.
function Native.attackPending(snap)
  for index = #pendingAttacks, 1, -1 do
    local operation = pendingAttacks[index]
    if actions.resolve(operation, snap, nil) ~= nil then
      table.remove(pendingAttacks, index)
    end
  end
  return #pendingAttacks > 0
end
function Native.attackFeedback(snap, blocked)
  if not snap then
    return nil
  end
  Native.attackPending(snap)
  -- Armor/tool swaps may already have changed modes when feedback arrives.
  -- Attribute the response to the submitted operation, never the currently held tool.
  local result = table.remove(pendingAttacks, 1)
  if not result then
    return nil
  end
  result.confirmed = actions.resolve(result, snap, not blocked, blocked and "blocked" or "hit_confirm")
  return result
end
function Native.clearAim(mode)
  if mode then
    visualHits[mode] = nil
  else
    table.clear(visualHits)
  end
end
function Native.face(snap, value, mode)
  mode = mode or "melee"
  local visualHit = visualHits[mode]
  if not value or not value.root.Parent then
    return false
  end
  if visualHit and visualHit.character == snap.character and visualHit.camera == snap.camera and visualHit.target.character == value.character then
    -- Repeated attacks must not restart a turn that is already in progress.
    visualHit.target = value
    return true
  end
  visualHits[mode] = {
    character = snap.character,
    camera = snap.camera,
    target = value,
    original = snap.camera.CFrame.Rotation,
    elapsed = 0,
    deadline = snap.now + 0.5,
  }
  return true
end
function Native.renderAim(snap, dt, mode)
  mode = mode or "melee"
  local visualHit = visualHits[mode]
  if not visualHit then
    return false
  end
  local hit = visualHit
  if hit.character ~= snap.character or hit.camera ~= snap.camera or snap.now >= hit.deadline or not hit.target.root.Parent then
    visualHits[mode] = nil
    return false
  end
  local point = geometry.point(hit.target.character, hit.target.root)
  local position = snap.camera.CFrame.Position
  if (point - position).Magnitude <= 0.001 then
    visualHits[mode] = nil
    return false
  end
  -- Same duration and smoothstep as the downward wind turn, with no return leg.
  hit.elapsed += math.clamp(dt or 1 / 60, 0, 0.05)
  local alpha = math.clamp(hit.elapsed / 0.08, 0, 1)
  local eased = alpha * alpha * (3 - 2 * alpha)
  local desired = CFrame.lookAt(position, point).Rotation
  snap.camera.CFrame = CFrame.new(position) * hit.original:Lerp(desired, eased)
  if alpha >= 1 then
    visualHits[mode] = nil
  end
  return true
end
local function submitAttack(snap, value, direction, mode)
  Native.attackPending(snap)
  if snap.now - lastAttack < 1 / 15 then
    return false
  end
  local operation = actions.create(snap, "attack", { mode = mode, target = value })
  actions.submit(operation, snap, 1)
  pendingAttacks[#pendingAttacks + 1] = operation
  local previousAttack = lastAttack
  lastAttack = snap.now
  local sent = call("Attack", snap, direction)
  if not sent then
    actions.cancel(operation, snap.now, "not_dispatched")
    local index = table.find(pendingAttacks, operation)
    if index then
      table.remove(pendingAttacks, index)
    end
    lastAttack = previousAttack
    return false
  end
  attackClock.attack(snap)
  Native.face(snap, value, mode)
  return true, operation
end
function Native.attack(snap, value, _direction)
  -- Resolve contact at dispatch time, independently of the rendered camera turn.
  local live = Native.snapshot()
  if
    not live
    or live.character ~= snap.character
    or live.selection ~= snap.selection
    or live.tool ~= snap.tool
    or Native.blocked(live)
    or Native.charge(live) < 1
  then
    return false
  end
  local direction = geometry.direction(live, value, live.tool)
  if not direction then
    return false
  end
  local attackFrame = aimFrameAt(live.eye, direction)
  -- submitAttack queues the visible pose, then submits the exact native eye ray immediately.
  return submitAttack(live, value, attackFrame.LookVector, "melee")
end
function Native.breakShield(snap, value)
  if Native.blocked(snap) or geometry.stats(snap.tool).type ~= "axe" then
    return false
  end
  local direction = geometry.direction(snap, value, snap.tool)
  if not direction then
    return false
  end
  return submitAttack(snap, value, direction, "shield")
end
function Native.lunge(snap, direction)
  if
    Native.blocked(snap)
    or geometry.stats(snap.tool).type ~= "spear"
    or (tonumber(snap.tool:GetAttribute("Lunge")) or 0) <= 0
    or snap.now - lastAttack < 1 / 15
    or typeof(direction) ~= "Vector3"
    or direction.Y ~= 0
  then
    return false, false
  end
  local sent = call("Attack", snap, direction)
  if sent then
    lastAttack = snap.now
    attackClock.attack(snap)
  end
  return sent, sent
end
function Native.stopGlide(snap)
  if Native.blocked(snap) then
    return false
  end
  if not geometry.gliding(snap) then
    return true
  end
  local folder = storage:FindFirstChild("VoxelCombat")
  local remote = folder and folder:FindFirstChild("Glide")
  if not remote or not remote:IsA("RemoteEvent") then
    return false
  end
  -- ControllerInput.bindActions feeds Humanoid.Jump; BeginTouch alone does not.
  -- VoxelAirMovement uses Glide(false) for the native stop transition. Leave
  -- LocalGliding untouched so only its movement loop can acknowledge the stop.
  snap.humanoid.Jump = true
  local ok, reason = pcall(remote.FireServer, remote, false)
  if not ok then
    utils.recordError("mcpvp.glide.stop", tostring(reason))
  end
  return ok
end
function Native.smash(snap, value, _direction)
  local live = Native.snapshot()
  if
    not live
    or live.character ~= snap.character
    or live.selection ~= snap.selection
    or live.tool ~= snap.tool
    or Native.blocked(live)
    or geometry.stats(live.tool).type ~= "mace"
    or live.now - lastAttack < 1 / 15
  then
    return false
  end
  local direction = geometry.maceDirection(live, value, live.tool)
  if not direction then
    return false
  end
  return submitAttack(live, value, direction, "mace")
end
local function itemDelay(snap, tool)
  if not tool or not tool.Parent or (tonumber(tool:GetAttribute("Count")) or 1) < 1 then
    return nil
  end
  local class = tool:GetAttribute("ClassItem")
  if class == nil and tool.Name == "Gold Apple" then
    class = "GoldenApple"
  end
  if type(class) ~= "string" then
    return nil
  end
  local config = library("GameConfig")
  local item = config and config.Items and config.Items[class]
  local cooldown = math.max((tonumber(item and item.useDelay) or 0.35) + 0.01, (tonumber(item and item.cooldown) or 0) - 0.02)
  local usedAt = lastUse[class] or -math.huge
  local fn = bridge.get("use")
  if fn ~= useFunction or not useTables then
    useFunction, useTables = fn, {}
    for _, value in pairs(bridge.upvalues(fn) or {}) do
      if type(value) == "table" then
        useTables[#useTables + 1] = value
      end
    end
  end
  -- Keep the native timestamp tables by reference; no executor upvalue scan per frame.
  for _, value in ipairs(useTables) do
    if type(value[class]) == "number" then
      usedAt = math.max(usedAt, value[class])
    end
  end
  return math.max(0, usedAt + cooldown - snap.now, (tonumber(player:GetAttribute("ItemCooldown_" .. class)) or 0) - workspace:GetServerTimeNow())
end
function Native.canUse(snap, tool)
  local remaining = itemDelay(snap, tool)
  return remaining ~= nil and remaining <= 0 and potionAllowed(snap, tool) and not Native.blocked(snap)
end
function Native.commandDelay(snap, kind)
  if kind == "spear" then
    local tool = Native.find(snap, "spear", true)
    if not tool or (tonumber(tool:GetAttribute("Lunge")) or 0) <= 0 then
      return nil
    end
    local speed = math.max(0.05, geometry.stats(snap.tool).speed or 4)
    return math.max(0, (1 - Native.charge(snap)) / speed, lastAttack + 1 / 15 - snap.now)
  end
  local class = kind == "wind" and "WindCharge" or (kind == "pearl" or kind == "pursue") and "Pearl"
  if class then
    return itemDelay(snap, Native.find(snap, class, true))
  end
  if kind == "apple" then
    for slot, tool in pairs(inventory.slots() or {}) do
      if slot <= 9 and tool.Name == "Gold Apple" then
        return itemDelay(snap, tool)
      end
    end
    return nil
  end
  return kind == "mine" and 0 or nil
end
function Native.use(snap, tool, direction)
  if not Native.canUse(snap, tool) or not Native.equip(snap, tool) then
    return false, false
  end
  local class = tool:GetAttribute("ClassItem")
  snap.tool = tool
  local sent = call("Use", snap, direction)
  lastUse[class] = snap.now -- throttle ambiguous attempts as well as locally accepted input
  return sent, true
end
function Native.jumpState(snap)
  if not jumpAction then
    return false
  end
  local airborne = snap.character:GetAttribute("VoxelGrounded") == false or snap.humanoid.FloorMaterial == Enum.Material.Air
  return actions.resolve(jumpAction, snap, airborne and snap.root.AssemblyLinearVelocity.Y > 0 and true or nil)
end
function Native.jump(snap)
  if Native.blocked(snap) or snap.humanoid.Sit or snap.humanoid.PlatformStand then
    return false
  end
  if jumpAction and Native.jumpState(snap) == nil then
    return true
  end
  jumpAction = actions.create(snap, "jump")
  actions.submit(jumpAction, snap, 0.6)
  snap.humanoid.Jump = true
  snap.humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
  return true -- submitted; jumpState is the acknowledgement
end
function Native.sprint(snap, stop, force)
  local folder = storage:FindFirstChild("VoxelCombat")
  local remote = folder and folder:FindFirstChild("Sprint")
  if not remote then
    return false
  end
  if stop then
    if sprintOwner ~= snap.character then
      sprintOwner, sprintWasOn = snap.character, snap.character:GetAttribute("Sprinting") == true or snap.character:GetAttribute("SprintRequested") == true
    end
    if snap.character:GetAttribute("Sprinting") ~= true then
      if sprintAction then
        actions.resolve(sprintAction, snap, true, "sprint_stopped")
      end
      return true
    end
    if not sprintAction or actions.resolve(sprintAction, snap, nil) ~= nil then
      sprintAction = actions.create(snap, "sprint_stop")
      actions.submit(sprintAction, snap, 0.6)
      remote:FireServer(false)
      sprintAt = snap.now + 0.08
    elseif force and snap.now >= (sprintAt or 0) then
      -- This command sets a boolean, so retrying after throttling is idempotent.
      remote:FireServer(false)
      sprintAt = snap.now + 0.08
    end
    return nil
  elseif sprintOwner then
    actions.cancel(sprintAction, snap.now, "released")
    if
      sprintOwner == snap.character
      and sprintWasOn
      and player:GetAttribute("SprintToggleEnabled") == true
      and snap.humanoid.MoveDirection.Magnitude > 0.05
    then
      resumeAction = actions.create(snap, "sprint_resume")
      actions.submit(resumeAction, snap, 0.6)
      remote:FireServer(true)
    end
    sprintOwner, sprintWasOn, sprintAt, sprintAction = nil, nil, nil, nil
  end
  return true
end
function Native.gate(fn)
  callback = fn
  if hooked or not fn or os.clock() < nextHook then
    return hooked ~= nil
  end
  nextHook = os.clock() + 1
  local env = type(getgenv) == "function" and getgenv() or _G
  local attack = bridge.get("attack")
  if not attack then
    return false
  end
  if type(env.hookfunction) ~= "function" then
    return false, "O executor não permite adiar o clique nativo para o crítico manual."
  end
  local previous
  local ok, value = pcall(env.hookfunction, attack, function(direction)
    if dispatching or not callback then
      return previous(direction)
    end
    if bridge.isAutomaticAttack() then
      return
    end
    local success, allow, corrected = pcall(function()
      local snap = Native.snapshot()
      if not snap then
        return true
      end
      return callback(snap, direction)
    end)
    if not success then
      utils.recordError("mcpvp.manual", tostring(allow))
      return previous(direction)
    end
    if allow then
      if typeof(corrected) == "Vector3" and corrected.Magnitude > 0.001 then
        direction = corrected.Unit
      end
      local before = attackValues(previous)
      local snap = Native.snapshot()
      local marker = snap and snap.character:GetAttribute("LocalAttackSwing")
      local result = previous(direction)
      local submitted = attackSent(before, attackValues(previous))
      if submitted == true or submitted == nil and snap and snap.character:GetAttribute("LocalAttackSwing") ~= marker then
        lastAttack = os.clock()
        local current = Native.snapshot()
        if current then
          attackClock.attack(current)
          local notified, reason = pcall(callback, current, direction, true)
          if not notified then
            utils.recordError("mcpvp.manual.confirm", tostring(reason))
          end
        end
      end
      return result
    end
  end)
  if ok and type(value) == "function" then
    previous, original, hooked, hooker = value, value, attack, env.hookfunction
  end
  if not ok then
    return false, tostring(value)
  end
  return hooked ~= nil
end
function Native.isDispatching() return dispatching == true end
function Native.busy()
  releaseStaleInput()
  return dispatching == true
end
function Native.reset()
  itemLock = nil
  Native.holdUse(nil, false)
  for _, operation in ipairs(pendingAttacks) do
    actions.cancel(operation, os.clock(), "reset")
  end
  pendingAttacks, visualHits = {}, {}
  actions.cancel(jumpAction, os.clock(), "reset")
  actions.cancel(sprintAction, os.clock(), "reset")
  actions.cancel(resumeAction, os.clock(), "reset")
  jumpAction, sprintAction, resumeAction = nil, nil, nil
  preferred, expected = nil, nil
  selectionRevision, manualChoice = 0, false
  inventorySelection = 0
  if restoreAim then
    restoreAim()
  end
  dispatching, dispatchUntil = false, 0
  local snap = Native.snapshot()
  if snap then
    Native.sprint(snap, false)
  end
  sprintOwner, sprintWasOn, sprintAt = nil, nil, nil
  lastAttack, lastUse, observed, heldTool = -math.huge, {}, nil, nil
  if attackClock then
    attackClock.reset()
  end
end
function Native.teardown()
  callback = nil
  if hooked and original and hooker then
    pcall(hooker, hooked, original)
  end
  hooked, original, hooker = nil, nil, nil
  Native.reset()
  useFunction, useTables = nil, nil
  table.clear(libraries)
end
Native.__contract = {
  provides = {
    "setup",
    "snapshot",
    "blocked",
    "find",
    "hasTotem",
    "equip",
    "equipCombat",
    "equipStoredPotion",
    "lockItem",
    "unlockItem",
    "charge",
    "holdUse",
    "appleDuration",
    "weapon",
    "manualItem",
    "keep",
    "restore",
    "attack",
    "attackPending",
    "face",
    "clearAim",
    "renderAim",
    "attackFeedback",
    "smash",
    "stopGlide",
    "breakShield",
    "lunge",
    "canUse",
    "commandDelay",
    "use",
    "useState",
    "beginUse",
    "realAim",
    "jump",
    "jumpState",
    "sprint",
    "gate",
    "isDispatching",
    "busy",
    "reset",
    "teardown",
  },
  requires = {
    Utils = "utils",
    Bridge = "mcpbridge",
    Geometry = "mcpgeometry",
    Inventory = "mcpinventory",
    Actions = "mcpaction",
    AttackClock = "mcpattackclock",
  },
  requiresMethods = {
    Actions = { "create", "submit", "resolve", "cancel" },
    AttackClock = { "observe", "attack", "value", "reset" },
    Utils = { "getLocalPlayer", "recordError" },
    Bridge = { "get", "upvalues", "isAutomaticAttack" },
    Geometry = {
      "potionGrounded",
      "webs",
      "worldReach",
      "gliding",
      "maceDirection",
      "hit",
      "ready",
      "allowed",
      "eye",
      "stats",
      "maceKind",
      "direction",
      "melee",
      "blocking",
      "point",
      "swordMode",
    },
    Inventory = { "slots", "select", "manual", "selection" },
  },
}
return Native
