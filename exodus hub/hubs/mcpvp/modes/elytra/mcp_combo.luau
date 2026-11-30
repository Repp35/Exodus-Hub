-- [[ mcpcombo ]]
--!optimize 2
-- Flight only. The standard Auto Mace keeps exclusive ownership of cancellation and attacks.
local Combo = {}
Combo.__config = {
  schema = { MCElytraCombo = "boolean" },
  defaults = { MCElytraCombo = false },
  persistent = { MCElytraCombo = false },
}
local native, target, geometry, units, inventory, cycle, utils
local lifetime, scope
local session, steering
local FLAT = Vector3.new(1, 0, 1)
function Combo.setup(deps)
  Combo.teardown()
  native, target, geometry = deps.Native, deps.Target, deps.Geometry
  lifetime = deps.Lifetime
  scope = lifetime.scope()
  units, inventory, cycle, utils = deps.Units, deps.Inventory, deps.Cycle, deps.Utils
  return true
end
function Combo.active() return utils.getConfigValue("MCElytraCombo") == true end
local function releaseSteering()
  if steering then
    if steering.player:GetAttribute("FrontCameraAimDirection") == steering.direction then
      steering.player:SetAttribute("FrontCameraAimDirection", steering.before)
    end
    if steering.player:GetAttribute("FrontCameraAimCFrame") == steering.frame then
      steering.player:SetAttribute("FrontCameraAimCFrame", steering.beforeFrame)
    end
    steering = nil
  end
end
local function frameAt(origin, direction)
  local up = math.abs(direction.Y) > 0.9999 and Vector3.new(0, 0, -1) or Vector3.new(0, 1, 0)
  return CFrame.lookAt(origin, origin + direction, up)
end
local function steer(snap, direction)
  if direction.Magnitude < 0.001 then
    return
  end
  if not steering or steering.player ~= snap.player then
    releaseSteering()
    steering = {
      player = snap.player,
      before = snap.player:GetAttribute("FrontCameraAimDirection"),
      beforeFrame = snap.player:GetAttribute("FrontCameraAimCFrame"),
    }
  end
  steering.direction = direction.Unit
  steering.frame = frameAt(snap.eye, steering.direction)
  snap.player:SetAttribute("FrontCameraAimDirection", steering.direction)
  snap.player:SetAttribute("FrontCameraAimCFrame", steering.frame)
end
function Combo.reset()
  releaseSteering()
  if session then
    local snap = native.snapshot()
    if session.takeoff then
      native.releaseJump(snap)
    end
    cycle.cancel(session.rocket, snap, "flight_reset")
    if session.repeatScope then
      session.repeatScope.destroy()
    end
  end
  session = nil
end
function Combo.teardown()
  Combo.reset()
  if scope then
    scope.destroy()
    scope = nil
  end
end
function Combo.start()
  utils.setConfig({ MCElytraCombo = true })
  return true
end
function Combo.stop()
  utils.setConfig({ MCElytraCombo = false })
  Combo.reset()
end
function Combo.toggle()
  if Combo.active() then
    Combo.stop()
    return true
  end
  return Combo.start()
end
local function enter(snap, phase)
  session.phase, session.at = phase, snap.now
end
local function gliding(snap) return snap.player:GetAttribute("LocalGliding") == true or snap.character:GetAttribute("Gliding") == true end
local function equip(snap, item)
  if not item or not item.Parent then return false end
  local current = session
  if snap.character:FindFirstChildOfClass("Tool") == item then
    current.equipRequest = nil
    return true
  end
  local request = current.equipRequest
  if request and request.tool == item and snap.now >= request.deadline then
    current.equipRequest = nil
    return false -- 100ms maximum per attempt; retry without claiming it equipped
  end
  if not request or request.tool ~= item then
    current.equipRequest = { tool = item, deadline = snap.now + 0.1 }
  end
  if native.equip(snap, item) and snap.character:FindFirstChildOfClass("Tool") == item then
    current.equipRequest = nil
    return true
  end
  return false
end
local function flight(snap)
  local current = session
  if snap.player:GetAttribute("LocalGliding") == true then
    if current.takeoff then
      native.releaseJump(snap)
    end
    current.takeoff, current.hasFlown = nil, true
    return true
  end
  if current.hasFlown then
    return false
  end -- Auto Mace may be cancelling; never fight it with another jump.
  local takeoff = current.takeoff
  if not takeoff then
    local firework = native.find(snap, "FireworkRocket", true)
    if not firework or not equip(snap, firework) or snap.character:FindFirstChildOfClass("Tool") ~= firework then
      return false -- never jump before the rocket is actually in hand
    end
    if geometry.grounded(snap) then
      if native.jump(snap) then
        current.takeoff = { phase = "liftoff", at = snap.now }
      end
    else
      -- Wind Burst already put us in the air: only the elytra jump is needed.
      native.releaseJump(snap)
      current.takeoff = { phase = "release", at = snap.now }
    end
    return false
  end
  local elapsed = snap.now - takeoff.at
  if takeoff.phase == "liftoff" then
    if elapsed >= 0.05 then
      native.releaseJump(snap)
      if native.jumpState(snap) == true then
        takeoff.phase, takeoff.at = "release", snap.now
      elseif elapsed >= 0.7 and geometry.grounded(snap) then
        current.takeoff = nil -- failed ground launch: recover instead of waiting forever
      end
    end
  elseif takeoff.phase == "release" then
    -- One complete movement tick with Jump=false separates the two presses.
    native.releaseJump(snap)
    local firework = native.find(snap, "FireworkRocket", true)
    if
      elapsed >= 0.06
      and snap.humanoid.Jump == false
      and not geometry.grounded(snap)
      and firework
      and equip(snap, firework)
      and snap.character:FindFirstChildOfClass("Tool") == firework
      and native.startGlide(snap)
    then
      takeoff.phase, takeoff.at = "glide", snap.now
    elseif elapsed >= 0.15 and geometry.grounded(snap) then
      current.takeoff = nil
    end
  elseif takeoff.phase == "glide" then
    if elapsed >= 0.05 then
      native.releaseJump(snap)
    end
    -- Submit the second press once, then wait for glide acknowledgement.
    -- Do not toggle Jump repeatedly while flight/replication is catching up.
    if geometry.grounded(snap) and elapsed >= 0.15 then
      current.takeoff, current.hasFlown = nil, false
    elseif elapsed >= 0.35 then
      -- Still airborne but the opening press was lost: release before retrying it.
      takeoff.phase, takeoff.at = "release", snap.now
    end
  end
  return false
end
local function tool(snap)
  for slot = 1, 9 do
    local item = (inventory.slots() or {})[slot]
    if item and item.Parent and geometry.maceKind(item) == "wind" then
      return item
    end
  end
  return native.find(snap, "mace", true)
end
local function serviceRocket(snap, direction, allowed)
  local action = session.rocket
  if not action then
    return false
  end
  if action.phase == "equip" and allowed ~= false and not equip(snap, action.tool) then
    return true
  end
  if cycle.step(action, snap, direction, allowed) then
    session.rocket = nil
    session.rocketAt = snap.now + 0.1
    return false
  end
  return true
end
local function rocket(snap, direction)
  if serviceRocket(snap, direction, true) then
    return
  end
  if snap.player:GetAttribute("LocalGliding") ~= true or snap.now < (session.rocketAt or 0) or snap.now < (session.boostUntil or 0) then
    return
  end
  local item = native.find(snap, "FireworkRocket", true)
  if not item then
    return
  end
  session.rocket = cycle.create(snap, "combo_rocket", item)
  session.rocket.previous = session.tool
  session.rocket.timeout = 0.3
  session.rocketAt = snap.now + 0.1
  serviceRocket(snap, direction, true)
end
local function restart(snap)
  local current = session
  if current.repeatScope then
    current.repeatScope.destroy()
    current.repeatScope = nil
  end
  current.takeoff, current.hasFlown, current.hadDescent = nil, false, false
  current.hitAt, current.attemptAt, current.repeatReady = nil, nil, false
  current.cycleAt = snap.now
  enter(snap, "launch")
end
local function scheduleRepeat(snap)
  local current = session
  if current.phase == "rebound" then
    return
  end
  current.hits += 1
  current.repeatReady = false
  enter(snap, "rebound")
  current.repeatScope = scope.child()
  native.releaseJump(snap)
  current.takeoff = { phase = "release", at = snap.now }
  current.repeatScope.delay(0.3, function()
    if session == current and Combo.active() then
      current.repeatReady = true
    end
  end)
end
function Combo.confirm(snap, rejected, value, operation)
  if
    not Combo.active()
    or not session
    or not snap
    or session.character ~= snap.character
    or rejected
    or not value
    or not session.chosen
    or value.character ~= session.chosen.character
    or not operation
    or operation.at < session.cycleAt
  then
    return
  end
  -- Feedback can corroborate contact; physical upward motion drives the repeat.
  session.hitAt = snap.now
end
function Combo.step(snap)
  if not Combo.active() then
    if session then
      Combo.reset()
    end
    return false
  end
  if not session or session.character ~= snap.character then
    Combo.reset()
    session = {
      character = snap.character,
      phase = "launch",
      at = snap.now,
      cycleAt = snap.now,
      hits = 0,
      boostSerial = snap.character:GetAttribute("RocketBoostSerial"),
      swing = snap.character:GetAttribute("LocalAttackSwing"),
    }
  end
  local current = session
  current.aimBlocked = true
  if native.blocked(snap) or inventory.manual() then
    if current.takeoff then
      native.releaseJump(snap)
    end
    releaseSteering()
    return true
  end
  local serial = snap.character:GetAttribute("RocketBoostSerial")
  if serial ~= current.boostSerial then
    current.boostSerial = serial
    current.boostUntil = snap.now + (tonumber(snap.character:GetAttribute("RocketBoostTicks")) or 0) * 0.05
  end
  if geometry.grounded(snap) and (current.hasFlown or current.phase ~= "launch") then
    restart(snap) -- every actual landing immediately starts a fresh takeoff
  end
  current.tool = tool(snap)
  if not current.tool or snap.character:GetAttribute("ArmorChest") ~= "Elytra" then
    releaseSteering()
    return true
  end
  local nextTarget = target.flight(snap, current.chosen)
  if nextTarget and current.chosen and nextTarget.character ~= current.chosen.character then
    if current.repeatScope then
      current.repeatScope.destroy()
      current.repeatScope = nil
    end
    current.hitAt, current.attemptAt, current.repeatReady = nil, nil, false
    current.cycleAt = snap.now
    if current.phase == "rebound" then
      enter(snap, "approach")
    end
  end
  current.chosen = nextTarget
  local chosen = current.chosen
  if not chosen then
    -- No reachable opponent: remain in flight, without aiming through cover.
    local forward = snap.camera.CFrame.LookVector * FLAT
    forward = forward.Magnitude > 0.001 and forward.Unit or Vector3.new(0, 0, -1)
    local direction = (forward + Vector3.new(0, 0.25, 0)).Unit
    if geometry.flightClear(snap, snap.root.Position + direction * units.toWorld(4), nil) then
      steer(snap, direction)
      if flight(snap) then
        rocket(snap, direction)
      end
    else
      releaseSteering()
    end
    return true
  end
  current.aimBlocked = false
  local gap = chosen.root.Position - snap.root.Position
  local height = -units.toBlocks(gap.Y)
  local velocity = snap.root.AssemblyLinearVelocity.Y
  local lead = math.clamp(gap.Magnitude / math.max(snap.root.AssemblyLinearVelocity.Magnitude, units.toWorld(20)), 0, 0.25)
  local point = geometry.point(chosen.character, chosen.root) + chosen.root.AssemblyLinearVelocity * lead
  local direction = point - snap.eye
  if direction.Magnitude < 0.001 then
    return true
  end
  local swing = snap.character:GetAttribute("LocalAttackSwing")
  if swing ~= current.swing and geometry.stats(snap.tool).type == "mace" then
    current.attemptAt = snap.now
  end
  current.swing = swing
  if current.phase == "approach" and velocity < 0 then
    current.hadDescent = true
  end
  if (current.phase == "approach" or current.phase == "launch") and current.hasFlown and snap.player:GetAttribute("LocalGliding") ~= true then
    enter(snap, "coast") -- Auto Mace cancelled flight; never reopen it before its strike
  end
  if current.phase == "coast" then
    steer(snap, direction)
    serviceRocket(snap, direction.Unit, false)
    local attemptedAt = current.attemptAt or current.hitAt
    if velocity > units.toWorld(1) and (current.hadDescent or attemptedAt) then
      scheduleRepeat(snap)
    elseif attemptedAt and snap.now - attemptedAt >= 0.3 and velocity <= 0 then
      restart(snap) -- no upward impulse: retry, without claiming a successful hit
    elseif (not attemptedAt or snap.now - attemptedAt >= 0.3) and (geometry.grounded(snap) or height < -1 or snap.now - current.at > 2.5) then
      restart(snap)
    end
    return true
  end
  if current.phase == "rebound" then
    steer(snap, direction)
    serviceRocket(snap, direction.Unit, false)
    local firework = native.find(snap, "FireworkRocket", true)
    if firework then
      equip(snap, firework)
    end
    if current.repeatReady and height >= 1.5 then
      current.hasFlown, current.hadDescent = false, false
      current.hitAt, current.attemptAt = nil, nil
      current.cycleAt = snap.now
      enter(snap, "approach") -- timer + actual clearance, then fly down at the same opponent
    elseif current.repeatReady and velocity <= 0 and height < 1.5 then
      restart(snap)
    end
    return true
  end
  if current.phase == "launch" then
    if height >= 8 then
      enter(snap, "approach")
    else
      local flat = (point - snap.root.Position) * FLAT
      local heading = flat.Magnitude > 0.01 and flat.Unit or snap.camera.CFrame.LookVector * FLAT
      local ascent = heading * 0.15 + Vector3.new(0, 1, 0)
      if not geometry.flightClear(snap, snap.root.Position + ascent * units.toWorld(4), nil) then
        current.aimBlocked = true
        releaseSteering()
        return true
      end
      steer(snap, ascent)
      if flight(snap) then
        rocket(snap, steering.direction)
      end
      return true
    end
  end
  if not geometry.flightClear(snap, point, chosen.character) then
    current.aimBlocked = true
    releaseSteering()
    return true
  end
  steer(snap, direction)
  if flight(snap) then
    if serviceRocket(snap, direction.Unit, true) then
      return true
    end
    if not equip(snap, current.tool) then
      return true
    end
    -- The regular combat pipeline decides when to cancel glide and strike.
    if not current.hadDescent or height > 5 then
      rocket(snap, direction.Unit)
    end
  end
  if height < -1 or snap.now - current.at > 5 then
    restart(snap)
  end
  return true
end
function Combo.renderAim(snap, dt)
  if not Combo.active() then
    return false
  end
  local current = session
  if current and current.character == snap.character and steering then
    steer(snap, steering.direction) -- reapply after the game's front-view aim publisher
  end
  if not current or current.character ~= snap.character or current.aimBlocked or not current.chosen then
    return true
  end
  local chosen = current.chosen
  if not chosen.root.Parent or chosen.humanoid.Health <= 0 then
    return true
  end
  -- Refresh the target every render, including falling and waiting for Wind Burst.
  local point = geometry.point(chosen.character, chosen.root)
  local distance = (point - snap.eye).Magnitude
  local lead = math.clamp(distance / math.max(snap.root.AssemblyLinearVelocity.Magnitude, units.toWorld(20)), 0, 0.25)
  point += chosen.root.AssemblyLinearVelocity * lead
  local direction = point - snap.eye
  if direction.Magnitude < 0.001 then
    return true
  end
  -- Takeoff looks upward until measured clearance; approach then tracks the opponent.
  if steering then
    steer(snap, steering.direction)
  end
  local camera = snap.camera
  local visualDirection = current.phase == "launch" and steering and steering.direction or point - camera.CFrame.Position
  if visualDirection.Magnitude < 0.001 then
    return true
  end
  -- Keep our rotation between renders: the native camera may rebuild its pose every frame.
  if current.camera ~= camera then
    current.camera, current.rotation = camera, camera.CFrame.Rotation
  end
  local desired = frameAt(Vector3.zero, visualDirection.Unit).Rotation
  local elapsed = math.clamp(dt or 1 / 60, 0, 0.05)
  current.rotation = current.rotation:Lerp(desired, 1 - math.exp(-30 * elapsed))
  camera.CFrame = CFrame.new(camera.CFrame.Position) * current.rotation
  return true
end
function Combo.state() return session and { phase = session.phase, hits = session.hits } or { phase = "waiting", hits = 0 } end
Combo.__contract = {
  provides = { "setup", "teardown", "active", "reset", "start", "stop", "toggle", "step", "renderAim", "confirm", "state" },
  requires = {
    Native = "mcpnative",
    Target = "mcptarget",
    Geometry = "mcpgeometry",
    Units = "mcpunits",
    Inventory = "mcpinventory",
    Cycle = "mcpitemcycle",
    Utils = "utils",
    Lifetime = "lifetime",
  },
  requiresMethods = {
    Native = { "snapshot", "blocked", "jump", "jumpState", "startGlide", "releaseJump", "realAim", "find", "equip" },
    Target = { "flight" },
    Geometry = { "maceKind", "allowed", "grounded", "flightClear", "point", "stats" },
    Units = { "toBlocks", "toWorld" },
    Inventory = { "slots", "manual" },
    Cycle = { "create", "step", "cancel" },
    Utils = { "getConfigValue", "setConfig" },
    Lifetime = { "scope" },
  },
}
return Combo
