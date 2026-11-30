-- [[ mcpcombo ]]
--!optimize 2
local Combo = {}
local native, inventory, geometry, world, mace, cycle, utils, shield
local session
local requested, retryAt, focus = false, 0, nil
local function gliding(snap) return snap.player:GetAttribute("LocalGliding") == true or snap.character:GetAttribute("Gliding") == true end
local function enter(snap, phase)
  session.phase, session.phaseAt = phase, snap.now
  if phase == "strike" then
    session.strikeAt, session.lowY = snap.now, snap.root.Position.Y
  end
end
local function findItem(snap, class)
  local backpack = snap.player:FindFirstChild("Backpack")
  for _, container in ipairs({ snap.character, backpack }) do
    for _, tool in ipairs(container:GetChildren()) do
      if tool:IsA("Tool") and tool:GetAttribute("ClassItem") == class and (tonumber(tool:GetAttribute("Count")) or 1) > 0 then
        return tool
      end
    end
  end
  return nil
end
local function candidate(snap, player)
  local character = player.Character
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  if not root or root.Anchored or not humanoid or humanoid.Health <= 0 then
    return nil
  end
  return { player = player, character = character, root = root, humanoid = humanoid, distance = (root.Position - snap.root.Position).Magnitude }
end
local function reachable(snap, value)
  return value
    and geometry.allowed(value.character)
    and not value.character:FindFirstChildOfClass("ForceField")
    and geometry.visible(snap, value.root.Position, value.character)
end
local function selectTarget(snap)
  local best, score, fallback
  for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
    if player ~= snap.player then
      local value = candidate(snap, player)
      if value then
        if not fallback or value.distance < fallback.distance then
          fallback = value
        end
        if reachable(snap, value) then
          local cost = value.distance + math.max(0, value.root.Position.Y - snap.root.Position.Y) * 2
          if not score or cost < score then
            best, score = value, cost
          end
        end
      end
    end
  end
  return best or fallback
end
local function restoreDirection(current)
  if not current or not current.aim then
    return
  end
  for key, value in pairs(current.aim) do
    if current.player:GetAttribute(key) == value then
      current.player:SetAttribute(key, current.original[key])
    end
  end
  current.aim = nil
end
function Combo.setup(deps)
  native, inventory, geometry, world, mace, cycle, utils = deps.Native, deps.Inventory, deps.Geometry, deps.World, deps.Mace, deps.Cycle, deps.Utils
  shield = deps.Shield
  return true
end
function Combo.active() return requested end
function Combo.striking() return session ~= nil and session.phase == "strike" end
function Combo.target() return session and session.chosen end
function Combo.state() return session and session.phase or requested and "waiting" or "idle" end
function Combo.reset(manual)
  local current = session
  session = nil
  retryAt = os.clock() + 0.25
  mace.setComboTarget(nil, nil)
  if not current then
    return
  end
  local snap = native.snapshot()
  cycle.cancel(current.rocket, not manual and snap or nil, "combo_stop")
  restoreDirection(current)
  mace.releaseAttack()
  shield.reset(manual)
  if not manual and snap and snap.character == current.character then
    native.restore(snap, current.previous, true, current.selection)
  end
end
function Combo.stop()
  requested, focus = false, nil
  Combo.reset()
end
function Combo.teardown() Combo.stop() end
function Combo.start(snap)
  requested = true
  retryAt = 0
  if not snap or native.blocked(snap) or inventory.manual() then
    return true
  end
  local tool
  for _, value in pairs(inventory.slots() or {}) do
    if value and value.Parent and geometry.maceKind(value) == "wind" then
      tool = value
      break
    end
  end
  if not tool or not findItem(snap, "FireworkRocket") then
    retryAt = snap.now + 0.5
    return true
  end
  session = {
    character = snap.character,
    player = snap.player,
    selection = snap.selection,
    previous = snap.tool,
    tool = tool,
    phase = "equip",
    phaseAt = snap.now,
    startedAt = snap.now,
    initial = true,
    chosen = focus or selectTarget(snap),
    original = {
      FrontCameraAimDirection = snap.player:GetAttribute("FrontCameraAimDirection"),
      FrontCameraAimCFrame = snap.player:GetAttribute("FrontCameraAimCFrame"),
    },
    lastJump = -math.huge,
    nextRocket = 0,
  }
  return true
end
-- The native movement controller consumes these CFrame/direction attributes.
-- Camera smoothing never changes the authoritative flight or attack ray.
function Combo.apply(snap)
  if not session or not session.direction or session.character ~= snap.character then
    return
  end
  local direction = session.direction
  local frame = CFrame.lookAt(snap.root.Position, snap.root.Position + direction)
  session.aim = { FrontCameraAimDirection = direction, FrontCameraAimCFrame = frame }
  snap.player:SetAttribute("FrontCameraAimDirection", direction)
  snap.player:SetAttribute("FrontCameraAimCFrame", frame)
end
function Combo.render(snap, dt)
  if not session or not session.direction then
    return
  end
  Combo.apply(snap)
  local camera = snap.camera
  local desired = CFrame.lookAt(camera.CFrame.Position, camera.CFrame.Position + session.direction)
  local angle = math.acos(math.clamp(camera.CFrame.LookVector:Dot(session.direction), -1, 1))
  local alpha = angle > 0.0001 and math.min(1, math.rad(300) * math.min(dt, 0.1) / angle) or 1
  camera.CFrame = camera.CFrame:Lerp(desired, alpha)
end
local function jump(snap)
  if snap.now - session.lastJump < 0.16 then
    return
  end
  session.lastJump = snap.now
  -- A released frame is essential: native glide activation requires a new jump edge.
  native.jump(snap)
end
local function boost(snap)
  if not gliding(snap) or snap.player:GetAttribute("LocalGliding") ~= true then
    return
  end
  if session.rocket then
    if cycle.step(session.rocket, snap, session.direction, true) then
      local confirmed = session.rocket.confirmed
      session.rocket = nil
      if not confirmed then
        Combo.reset()
        return
      end
      session.nextRocket = snap.now + math.max(0.35, math.min(2, (tonumber(snap.character:GetAttribute("RocketBoostTicks")) or 20) * 0.05 - 0.1))
    end
    return
  end
  if snap.now < session.nextRocket then
    return
  end
  local rocket = findItem(snap, "FireworkRocket")
  if not rocket then
    Combo.reset()
    return
  end
  session.rocket = cycle.create(snap, "elytra_rocket", rocket, { inventoryWeapon = true })
  session.rocket.previous = session.tool
  cycle.step(session.rocket, snap, session.direction, true)
end
local function clearPath(snap, direction, length) return not workspace:Raycast(snap.root.Position, direction * length, world.ray(snap, "projectile")) end
-- Simulate the dump's 20 Hz unpowered falling integration to choose a release
-- with enough fall distance before the native mace's contact window.
local function releaseWindow(snap, value)
  local position, velocity = snap.root.Position, snap.root.AssemblyLinearVelocity
  local targetPosition, targetVelocity = value.root.Position, value.root.AssemblyLinearVelocity
  local reach = (geometry.stats(session.tool).reach or 3) * 3.2
  local fallen = 0
  for tick = 1, 18 do
    local nextVelocity = Vector3.new(velocity.X * 0.91, (velocity.Y - 5.12) * 0.98, velocity.Z * 0.91)
    local nextPosition = position + nextVelocity * 0.05
    if workspace:Raycast(position, nextPosition - position, world.ray(snap, "projectile")) then
      return false
    end
    if nextVelocity.Y < 0 then
      fallen += math.max(0, position.Y - nextPosition.Y)
    else
      fallen = 0
    end
    local predicted = targetPosition + targetVelocity * tick * 0.05
    local gap = nextPosition - predicted
    if fallen >= 5.6 and nextVelocity.Y < 0 and math.abs(gap.Y) <= reach + 3 and Vector3.new(gap.X, 0, gap.Z).Magnitude <= reach then
      return true
    end
    position, velocity = nextPosition, nextVelocity
  end
  return false
end
function Combo.prepare(snap)
  if not requested then
    return false
  end
  if not session then
    if snap.now < retryAt then
      return false
    end
    Combo.start(snap)
  end
  local current = session
  if not current then
    return false
  end
  inventory.step(snap)
  if current.character ~= snap.character or current.selection ~= snap.selection or inventory.manual() or snap.humanoid.Sit or snap.humanoid.PlatformStand then
    Combo.reset(true)
    return false
  end
  if not current.tool.Parent then
    Combo.reset()
    return false
  end
  if current.chosen then
    if current.chosen.player.Character ~= current.chosen.character or not current.chosen.character.Parent or current.chosen.humanoid.Health <= 0 then
      focus = nil
      Combo.reset()
      return false
    end
    focus = current.chosen
    current.chosen.distance = (current.chosen.root.Position - snap.root.Position).Magnitude
  else
    current.chosen = selectTarget(snap)
  end
  local chosen = current.chosen
  if not reachable(snap, chosen) then
    -- Keep a real player as a fallback, but never steer/attack through a wall or protection.
    if current.phase == "equip" and current.initial then
      current.chosen = selectTarget(snap)
    end
    current.direction = nil
    restoreDirection(current)
    mace.setComboTarget(nil, nil)
    if current.phase ~= "equip" and snap.now - current.phaseAt > 3 then
      Combo.reset()
    end
    return false
  end
  local gap = chosen.root.Position - snap.root.Position
  local lead = math.clamp(gap.Magnitude / 100, 0, 0.25)
  local aim = chosen.root.Position + chosen.root.AssemblyLinearVelocity * lead - snap.root.Position
  if aim.Magnitude < 0.01 then
    aim = Vector3.new(0, -1, 0)
  end
  current.direction = aim.Unit
  if current.phase == "equip" then
    local equipped = inventory.equipElytra(snap)
    if equipped == false or snap.now - current.phaseAt > 4 then
      Combo.reset()
      return false
    end
    if equipped then
      enter(snap, "takeoff")
    end
  elseif current.phase == "takeoff" or current.phase == "restart" then
    if current.initial then
      local horizontal = Vector3.new(gap.X, 0, gap.Z)
      if horizontal.Magnitude < 0.01 then
        horizontal = Vector3.new(0, 0, -1)
      end
      current.direction = (horizontal.Unit * 0.5 + Vector3.new(0, 0.866, 0)).Unit
    end
    if gliding(snap) and snap.player:GetAttribute("LocalGliding") == true then
      enter(snap, current.initial and "climb" or "dive")
    elseif snap.now - current.phaseAt > 3 then
      Combo.reset()
      return false
    else
      jump(snap)
    end
  elseif current.phase == "climb" then
    local horizontal = Vector3.new(gap.X, 0, gap.Z)
    if horizontal.Magnitude < 0.01 then
      horizontal = Vector3.new(0, 0, -1)
    end
    current.direction = (horizontal.Unit * 0.5 + Vector3.new(0, 0.866, 0)).Unit
    local height = snap.root.Position.Y - chosen.root.Position.Y
    local required = math.clamp(Vector3.new(gap.X, 0, gap.Z).Magnitude * 0.35 + 16, 19.2, 38.4)
    if height >= required then
      enter(snap, "dive")
    elseif not clearPath(snap, current.direction, 10) or snap.now - current.phaseAt > 6 then
      Combo.reset()
      return false
    else
      Combo.apply(snap)
      boost(snap)
    end
  elseif current.phase == "dive" then
    if not gliding(snap) then
      enter(snap, "strike")
    elseif releaseWindow(snap, chosen) then
      if current.rocket then
        cycle.cancel(current.rocket, snap, "landing")
        current.rocket = nil
      end
      if native.stopGlide(snap) then
        enter(snap, "release")
      end
    elseif not clearPath(snap, current.direction, math.min(gap.Magnitude, 12)) or snap.now - current.phaseAt > 6 then
      Combo.reset()
      return false
    elseif current.initial or current.direction.Y <= 0 then
      Combo.apply(snap)
      boost(snap)
    end
  elseif current.phase == "release" then
    if not gliding(snap) then
      native.equip(snap, current.tool)
      enter(snap, "strike")
    elseif snap.now - current.phaseAt > 1.5 then
      Combo.reset()
      return false
    end
  elseif current.phase == "strike" then
    if gliding(snap) then
      Combo.reset()
      return false
    end
    current.lowY = math.min(current.lowY or snap.root.Position.Y, snap.root.Position.Y)
    if geometry.grounded(snap) or snap.now - current.phaseAt > 2 then
      enter(snap, "await_hit")
      mace.setComboTarget(nil, nil)
      mace.releaseAttack()
      return false
    end
    native.equip(snap, current.tool)
    mace.setComboTarget(chosen, current.tool)
    Combo.apply(snap)
    return true
  elseif current.phase == "await_hit" then
    if snap.now - current.phaseAt > 0.6 then
      Combo.reset()
    end
    return false
  elseif current.phase == "impulse" then
    -- Wind Burst owns velocity. Do not jump, boost, or cancel its rising motion.
    local gained = snap.root.Position.Y - current.hitY
    local height = snap.root.Position.Y - chosen.root.Position.Y
    local rising = snap.root.AssemblyLinearVelocity.Y > 1
    if rising then
      current.sawImpulse = true
    end
    if current.sawImpulse and gained >= 1.6 and height >= 9.6 and current.direction.Y < 0 then
      enter(snap, "restart")
    elseif snap.now - current.phaseAt > 2.5 then
      Combo.reset()
      return false
    end
  end
  if session then
    Combo.apply(snap)
  end
  return false
end
function Combo.confirmHit(snap, blocked, value, operation)
  if not session or not snap or blocked or not operation or operation.mode ~= "mace" or not value then
    return
  end
  if
    session.character ~= snap.character
    or operation.character ~= session.character
    or operation.selection ~= session.selection
    or operation.at < (session.strikeAt or session.startedAt)
    or session.phase ~= "strike" and session.phase ~= "await_hit"
    or value.character ~= session.chosen.character
  then
    return
  end
  session.initial = false
  session.hitY, session.sawImpulse = math.min(session.lowY or snap.root.Position.Y, snap.root.Position.Y), snap.root.AssemblyLinearVelocity.Y > 1
  mace.setComboTarget(nil, nil)
  mace.releaseAttack()
  enter(snap, "impulse")
end
Combo.__contract = {
  provides = { "setup", "teardown", "reset", "stop", "start", "active", "striking", "target", "state", "prepare", "apply", "render", "confirmHit" },
  requires = {
    Native = "mcpnative",
    Inventory = "mcpinventory",
    Geometry = "mcpgeometry",
    World = "mcpworld",
    Mace = "mcpmace",
    Cycle = "mcpitemcycle",
    Utils = "utils",
    Shield = "mcpshield",
  },
  requiresMethods = {
    Native = { "snapshot", "restore", "blocked", "jump", "stopGlide", "equip" },
    Inventory = { "manual", "slots", "step", "equipElytra" },
    Geometry = { "allowed", "visible", "maceKind", "stats", "grounded" },
    Shield = { "reset" },
    World = { "ray" },
    Mace = { "setComboTarget", "releaseAttack" },
    Cycle = { "create", "step", "cancel" },
    Utils = { "recordError" },
  },
}
return Combo
