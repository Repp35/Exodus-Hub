-- [[ mcpnative ]]
--!optimize 2
local Native = {}
local utils, bridge, geometry, inventory, player, storage, controller, charge
local dispatching, callback, hooked, original, hooker, restoreAim
local lastAttack, lastUse, nextHook = -math.huge, {}, 0
local observed, heldTool, equippedAt = nil, nil, -math.huge
local preferred, expected
local selectionRevision, manualChoice = 0, false
local inventorySelection = 0
local sprintOwner, sprintWasOn, sprintAt
local nextLibraryScan = 0
local dispatchUntil = 0
local actions
local jumpAction, sprintAction, resumeAction
local holdingUse
local flightAim, flightJumpHeld
local directionOnly = false
local pendingAttacks, visualHits = {}, {}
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
  local ok, value = pcall(function() return source and require(source) end)
  return ok and type(value) == "table" and value or nil
end
function Native.setup(deps)
  utils, bridge, geometry, inventory, actions = deps.Utils, deps.Bridge, deps.Geometry, deps.Inventory, deps.Actions
  player, storage = utils.getLocalPlayer(), game:GetService("ReplicatedStorage")
  controller, charge = library("ControllerInput"), library("HeldItemFov")
  nextLibraryScan = 0
  return true
end
function Native.snapshot(now)
  releaseStaleInput()
  if os.clock() >= nextLibraryScan then
    nextLibraryScan = os.clock() + 0.5
    controller, charge = controller or library("ControllerInput"), charge or library("HeldItemFov")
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
  now = now or os.clock()
  local automaticSerial, automaticCharacter, automaticTool, automaticEmpty = inventory.selection()
  if observed ~= character then
    observed, heldTool, equippedAt = character, tool, -math.huge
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
    heldTool, equippedAt, expected = tool, now, nil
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
  local slots = inventory.slots()
  for slot = 1, 9 do
    local tool = slots and slots[slot]
    if
      tool
      and tool.Parent
      and (tonumber(tool:GetAttribute("Count")) or 1) > 0
      and (geometry.stats(tool).type == kind or tool:GetAttribute("ClassItem") == kind)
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
        and (geometry.stats(tool).type == kind or tool:GetAttribute("ClassItem") == kind)
        and (tonumber(tool:GetAttribute("Count")) or 1) > 0
      then
        return tool
      end
    end
  end
  return nil
end
function Native.equip(snap, tool)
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
        end
        return selected
      end
    end
    expected = nil
    return false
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
function Native.manualItem(snap) return inventory.manual() or manualChoice and (preferred == nil or not geometry.melee(preferred)) end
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
  if target and geometry.blocking(target.character) then
    local slots = inventory.slots()
    for slot = 1, 9 do
      local axe = slots and slots[slot]
      if selectable(snap, axe) and geometry.stats(axe).type == "axe" then
        return axe
      end
    end
  end
  return tool
end
function Native.holdUse(snap, begin)
  if not controller or type(controller.BeginTouch) ~= "function" or type(controller.EndTouch) ~= "function" then
    return false
  end
  if not begin then
    if holdingUse then
      pcall(controller.EndTouch, "Use")
    end
    holdingUse = nil
    return true
  end
  if holdingUse == snap.character then
    return true
  end
  if Native.blocked(snap) then
    return false
  end
  dispatching, dispatchUntil = true, os.clock() + 0.5
  local ok, accepted = pcall(controller.BeginTouch, "Use")
  dispatching = false
  holdingUse = ok and accepted and snap.character or nil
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
function Native.charge(snap)
  local speed = geometry.stats(snap.tool).speed or 1.6
  local at = math.max(lastAttack, equippedAt, tonumber(snap.character:GetAttribute("LocalAttackSwing")) or -math.huge)
  local current = math.clamp((snap.now - at) * speed, 0, 1)
  if charge and type(charge.Charge) == "function" then
    local ok, value = pcall(charge.Charge)
    if ok and type(value) == "number" then
      current = math.min(current, math.clamp(value, 0, 1))
    end
  end
  return current >= 1 - 1e-6 and 1 or current
end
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
local function call(action, snap, direction)
  if Native.blocked(snap) or action == "Use" and not potionAllowed(snap, snap.tool) then
    return false
  end
  local fn = bridge.get(action == "Attack" and "attack" or "use")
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
    player:SetAttribute("FrontCameraAimDirection", direction)
    if not directionOnly then
      aimFrame = aimFrameAt(snap.eye, direction)
      player:SetAttribute("FrontCameraAimCFrame", aimFrame)
    end
    -- Revalidate after all equip/aim work, immediately before the native click.
    if action == "Use" and not potionAllowed(snap, snap.tool) then
      return false
    end
    if fn then
      return fn(direction) ~= false
    end
    if not controller or type(controller.BeginTouch) ~= "function" or type(controller.EndTouch) ~= "function" then
      return false
    end
    if not controller.BeginTouch(action) then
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
    -- Native animation markers are throttled to 150ms; dispatch and hit feedback are separate.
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
  elseif action.kind == "armor_swap" then
    local chest = snap.character:GetAttribute("ArmorChest")
    if action.wings and chest == "Elytra" or not action.wings and chest ~= nil and chest ~= "Elytra" and chest ~= 0 and chest ~= "" then
      evidence = true
    end
  elseif action.kind == "rocket" then
    local boost = snap.character:GetAttribute("RocketBoostSerial")
    if boost ~= nil and boost ~= action.boostBefore then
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
    -- Nothing reached native input; a prepared operation can retry safely.
    action.status, action.requestAt, action.deadline = "prepared", nil, nil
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
  -- Preserve the native 15 Hz throttle even when dispatch has an ambiguous return.
  lastAttack = snap.now
  if not directionOnly then Native.face(snap, value, mode) end
  local sent = call("Attack", snap, direction)
  return sent, operation
end
function Native.attack(snap, value, direction)
  if Native.blocked(snap) or Native.charge(snap) < 1 then
    return false
  end
  direction = direction or geometry.direction(snap, value, snap.tool)
  if not direction then
    return false
  end
  return submitAttack(snap, value, direction, "melee")
end
function Native.smash(snap, value, direction)
  if Native.blocked(snap) or geometry.stats(snap.tool).type ~= "mace" or not geometry.maceReady(snap) then
    return false
  end
  if not geometry.hit(snap, value, snap.tool, direction) then
    return false
  end
  return submitAttack(snap, value, direction, "mace")
end
function Native.use(snap, tool, direction)
  local class = tool and tool:GetAttribute("ClassItem")
  if
    type(class) ~= "string"
    or not potionAllowed(snap, tool)
    or (tonumber(tool:GetAttribute("Count")) or 0) < 1
    or not Native.equip(snap, tool)
    or Native.blocked(snap)
  then
    return false
  end
  local config = library("GameConfig")
  local item = config and config.Items and config.Items[class]
  local cooldown = math.max((tonumber(item and item.useDelay) or 0.35) + 0.01, (tonumber(item and item.cooldown) or 0) - 0.02)
  if snap.now - (lastUse[class] or -math.huge) < cooldown then
    return false
  end
  if (tonumber(player:GetAttribute("ItemCooldown_" .. class)) or 0) > workspace:GetServerTimeNow() then
    return false
  end
  snap.tool = tool
  local sent = call("Use", snap, direction)
  lastUse[class] = snap.now -- throttle ambiguous attempts as well as locally accepted input
  return sent, true
end
function Native.flightJump(snap, pressed)
  if not pressed then
    if flightJumpHeld then
      if controller and type(controller.EndTouch) == "function" then
        pcall(controller.EndTouch, "Jump")
      end
      if flightJumpHeld.Parent then
        flightJumpHeld.Jump = false
      end
      flightJumpHeld = nil
    end
    return true
  end
  if not snap or Native.blocked(snap) or snap.humanoid.Sit or snap.humanoid.PlatformStand then
    return false
  end
  if flightJumpHeld == snap.humanoid then
    return true
  end
  if controller and type(controller.BeginTouch) == "function" and type(controller.EndTouch) == "function" then
    dispatching, dispatchUntil = true, os.clock() + 0.5
    local ok, accepted = pcall(controller.BeginTouch, "Jump")
    dispatching = false
    if not ok or accepted == false then
      return false
    end
  end
  flightJumpHeld = snap.humanoid
  snap.humanoid.Jump = true
  snap.humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
  return true
end
function Native.releaseSteer()
  local previous = flightAim
  flightAim = nil
  if not previous then
    return
  end
  if player:GetAttribute("FrontCameraAimDirection") == previous.direction then
    player:SetAttribute("FrontCameraAimDirection", previous.originalDirection)
  end
  if previous.frame and player:GetAttribute("FrontCameraAimCFrame") == previous.frame then
    player:SetAttribute("FrontCameraAimCFrame", previous.originalFrame)
  end
end
-- Use the same stop event as VoxelAirMovement; never manufacture LocalGliding or Gliding.
function Native.requestGlideStop(snap)
  if not snap or snap.player.Character ~= snap.character or Native.blocked(snap) then
    return false
  end
  local folder = game:GetService("ReplicatedStorage"):FindFirstChild("VoxelCombat")
  local remote = folder and folder:FindFirstChild("Glide")
  if not remote or not remote:IsA("RemoteEvent") then return false end
  local ok = pcall(function() remote:FireServer(false) end)
  return ok
end
function Native.flightDirectionOnly(value)
  directionOnly = value == true
end
function Native.steer(snap, direction, render, dt)
  if not direction or direction.Magnitude < 0.001 then
    return false
  end
  if flightAim and flightAim.character ~= snap.character then
    Native.releaseSteer()
  end
  flightAim = flightAim
    or {
      character = snap.character,
      originalDirection = player:GetAttribute("FrontCameraAimDirection"),
      originalFrame = player:GetAttribute("FrontCameraAimCFrame"),
    }
  direction = direction.Unit
  flightAim.direction = direction
  player:SetAttribute("FrontCameraAimDirection", direction)
  if directionOnly then
    return true
  end
  local frame = aimFrameAt(snap.eye, direction)
  flightAim.frame = frame
  player:SetAttribute("FrontCameraAimCFrame", frame)
  if render then
    local camera = snap.camera.CFrame
    local desired = aimFrameAt(camera.Position, direction)
    local angle = math.acos(math.clamp(camera.LookVector:Dot(direction), -1, 1))
    local elapsed = math.clamp(dt or 1 / 60, 0, 0.05)
    local alpha = math.min(1 - math.exp(-55 * elapsed), math.rad(2160) * elapsed / math.max(angle, 0.0001))
    -- Only the visible rotation is eased. Network aim above remains exact.
    snap.camera.CFrame = CFrame.new(camera.Position) * camera.Rotation:Lerp(desired.Rotation, alpha)
  end
  return true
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
    local snap = Native.snapshot()
    if not snap then
      return previous(direction)
    end
    local success, allow = pcall(callback, snap, direction)
    if not success then
      utils.recordError("mcpvp.manual", tostring(allow))
      return previous(direction)
    end
    if allow then
      return previous(direction)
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
  Native.flightJump(nil, false)
  Native.releaseSteer()
  directionOnly = false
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
  local snap = Native.snapshot()
  if snap then
    Native.sprint(snap, false)
  end
  sprintOwner, sprintWasOn, sprintAt = nil, nil, nil
  lastAttack, lastUse, observed, heldTool, equippedAt = -math.huge, {}, nil, nil, -math.huge
end
function Native.teardown()
  callback = nil
  if hooked and original and hooker then
    pcall(hooker, hooked, original)
  end
  hooked, original, hooker = nil, nil, nil
  Native.reset()
end
Native.__contract = {
  provides = {
    "setup",
    "snapshot",
    "blocked",
    "find",
    "equip",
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
    "use",
    "useState",
    "beginUse",
    "realAim",
    "jump",
    "jumpState",
    "flightJump",
    "steer",
    "releaseSteer",
    "flightDirectionOnly",
    "requestGlideStop",
    "sprint",
    "gate",
    "isDispatching",
    "busy",
    "reset",
    "teardown",
  },
  requires = { Utils = "utils", Bridge = "mcpbridge", Geometry = "mcpgeometry", Inventory = "mcpinventory", Actions = "mcpaction" },
  requiresMethods = {
    Actions = { "create", "submit", "resolve", "cancel" },
    Utils = { "getLocalPlayer", "recordError" },
    Bridge = { "get" },
    Geometry = { "potionGrounded", "maceReady", "hit", "ready", "allowed", "eye", "stats", "maceKind", "direction", "melee", "blocking", "point", "swordMode" },
    Inventory = { "slots", "select", "manual", "selection" },
  },
}
return Native
