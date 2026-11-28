-- [[ autopearl ]]
--!optimize 2
local Pearl = {}
local native, geometry, target, units, ballistics, tuning, utils, aim, prediction
local shot, motion, retryAt = nil, nil, 0
local speed, gravity, drag, inheritance = 30, 12, 0.99, 0
local renderLead, measuredLatency = 1 / 60, nil
local escapeEvidence, fleeing, recoveryTarget, outside
function Pearl.setup(deps)
  native, geometry, target, units, ballistics, tuning, utils, aim, prediction =
    deps.Native, deps.Geometry, deps.Target, deps.Units, deps.Ballistics, deps.Options.tuning, deps.Utils, deps.Aim, deps.Prediction
  return true
end
local function restore(snap)
  if not shot or shot.restored or not snap or shot.character ~= snap.character then
    return false
  end
  local previous = shot.previous
  if not shot.manual and previous == shot.tool then
    previous = nil
  end
  shot.restored = native.restore(snap, previous, shot.manual, shot.selection)
  return shot.restored
end
function Pearl.reset()
  escapeEvidence, fleeing, recoveryTarget, outside = nil, nil, nil, nil
  local snap = native.snapshot()
  restore(snap)
  shot, motion, retryAt = nil, nil, 0
end
function Pearl.busy() return shot ~= nil and shot.phase ~= "flight" end
function Pearl.pending() return shot ~= nil end
function Pearl.escaping() return shot ~= nil and shot.phase == "flight" and shot.escape == true end
function Pearl.cancelPrepared(snap)
  if shot and shot.phase == "equip" then
    restore(snap)
    shot = nil
  end
end
function Pearl.observe(snap)
  local followed = target.tracked(snap)
  if followed then
    local marker = followed.character:GetAttribute("PearlTeleportAt")
    if motion and motion.character == followed.character and marker ~= nil and marker ~= motion.teleport then
      local displacement = units.toBlocks(followed.root.Position) - motion.position
      local away = units.toBlocks(followed.root.Position - snap.root.Position) * Vector3.new(1, 0, 1)
      if displacement.Magnitude > 2 and displacement:Dot(away) > 0 then
        escapeEvidence = { character = followed.character, untilAt = snap.now + 6 }
      end
    end
    motion = prediction.sample(followed.root, followed.character, snap.now, motion)
    local velocity = motion.velocity * Vector3.new(1, 0, 1)
    local gap = units.toBlocks(followed.root.Position - snap.root.Position) * Vector3.new(1, 0, 1)
    local relative = velocity - units.toBlocks(snap.root.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)
    if velocity.Magnitude > 1 and gap.Magnitude > 0.1 and relative:Dot(gap.Unit) > 1 then
      if not fleeing or fleeing.character ~= followed.character or fleeing.direction:Dot(velocity.Unit) < 0.85 then
        fleeing = { character = followed.character, since = snap.now, direction = velocity.Unit }
      end
      fleeing.direction = velocity.Unit
    else
      fleeing = nil
    end
  else
    motion, fleeing, escapeEvidence = nil, nil, nil
  end
  if shot and shot.character ~= snap.character then
    shot = nil
  end
  if not shot then
    return
  end
  if shot.phase == "confirm" then
    local state = native.useState(snap, shot)
    if state == nil and not shot.failed and not shot.calibrated then
      return
    end
    state = state == true or shot.calibrated == true
    if state == false then
      shot.failed, shot.restoreAt, shot.phase = true, snap.now, "restore"
    else
      shot.failed, shot.restoreAt, shot.phase = false, snap.now, "restore"
      shot.untilAt = math.max(snap.now + 0.2, shot.requestAt + shot.plan.duration + 0.7)
      if shot.chosen then
        recoveryTarget =
          { character = shot.chosen.character, id = shot.chosen.id, owner = snap.character, untilAt = shot.untilAt + tuning.pearlReengageSeconds }
      end
      if shot.chosen then
        target.pursue(snap, shot.chosen, shot.untilAt + 2)
      end
    end
  end
  if shot.phase == "restore" and not native.blocked(snap) then
    if restore(snap) or snap.now - shot.restoreAt >= 1 then
      if shot.failed or shot.manual then
        local delay = shot.failed and tuning.pearlRetrySeconds or 0.15
        shot, retryAt = nil, snap.now + delay
      else
        shot.phase = "flight"
      end
      return true
    end
  elseif shot.phase == "flight" then
    local marker = snap.character:GetAttribute("PearlTeleportAt")
    local elapsed = math.max(0, snap.now - shot.positionAt)
    local travelled = units.distance(snap.root.Position, shot.position)
    local expected = units.toBlocks(snap.root.AssemblyLinearVelocity).Magnitude * elapsed
    local teleported = marker ~= nil and marker ~= shot.teleport or travelled > math.max(2, expected * 2 + 0.5)
    shot.position, shot.positionAt = snap.root.Position, snap.now
    if teleported or snap.now >= shot.untilAt then
      local delay = teleported and tuning.pearlReengageSeconds or tuning.pearlRetrySeconds
      if recoveryTarget then
        recoveryTarget.untilAt = snap.now + tuning.pearlReengageSeconds
      end
      shot, retryAt, outside = nil, snap.now + delay, nil
    end
  end
end
function Pearl.projectile(action, _id, kind, position, velocity, acceleration, resistance)
  if
    action ~= "Projectile"
    or kind ~= "Pearl"
    or not shot
    or not shot.requestAt
    or shot.calibrated
    or shot.phase == "equip"
    or os.clock() - shot.requestAt > 1
    or typeof(position) ~= "Vector3"
    or typeof(velocity) ~= "Vector3"
  then
    return
  end
  local measured = units.toBlocks(velocity)
  if (units.toBlocks(position) - shot.plan.origin).Magnitude > 2 or measured.Magnitude < 1 or measured.Unit:Dot(shot.plan.direction) < 0.95 then
    return
  end
  -- Other players' pearls must not change our launch model.
  local elapsed = os.clock() - shot.requestAt
  if elapsed > 0 and elapsed < 1 then
    measuredLatency = elapsed
  end
  shot.calibrated = true
  local movement, direction = shot.requestVelocity, shot.plan.direction
  local perpendicular = movement - direction * movement:Dot(direction)
  if perpendicular.Magnitude > 0.15 then
    inheritance = math.clamp(perpendicular:Dot(measured - direction * measured:Dot(direction)) / perpendicular:Dot(perpendicular), 0, 1)
  end
  local launchSpeed = (measured - movement * inheritance):Dot(direction)
  if (perpendicular.Magnitude > 0.15 or movement.Magnitude < 0.5) and launchSpeed >= 10 and launchSpeed <= 80 then
    speed = launchSpeed
  end
  if type(acceleration) == "number" and acceleration > 0 then
    gravity = units.toBlocks(acceleration)
  end
  if type(resistance) == "number" and resistance > 0 and resistance <= 1 then
    drag = resistance
  end
end
local function params(snap)
  local ignored = { snap.character, snap.camera }
  for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
    if player.Character then
      ignored[#ignored + 1] = player.Character
    end
  end
  for _, name in ipairs({ "LocalItemVisuals", "LocalBowVisuals", "PredictedBlocks", "ArenaPvPBots" }) do
    local folder = workspace:FindFirstChild(name)
    if folder then
      ignored[#ignored + 1] = folder
    end
  end
  local ray = RaycastParams.new()
  ray.FilterType, ray.RespectCanCollide, ray.FilterDescendantsInstances = Enum.RaycastFilterType.Exclude, true, ignored
  return ray
end
-- Emergency escape alone uses a safe landing surface. Combat never calls this path.
function Pearl.route(snap, position, elevated)
  local ray, origin = params(snap), units.toBlocks(snap.eye)
  local floor = workspace:Raycast(units.toWorld(position + Vector3.new(0, elevated and 12 or -0.75, 0)), units.offset(0, elevated and -48 or -24, 0), ray)
  if not floor then
    return nil
  end
  local landing = units.toBlocks(floor.Position)
  if (landing - units.toBlocks(snap.root.Position)).Magnitude < 4 then
    return nil
  end
  local direction, duration = ballistics.solve(origin, landing, speed, gravity, ray, tuning.pearlMaxFlight, drag)
  return direction and { direction = direction, duration = duration, landing = landing, origin = origin } or nil
end
local function nearGround(snap, value, ray)
  local gap = units.toBlocks(value.root.Position - snap.root.Position) * Vector3.new(1, 0, 1)
  if gap.Magnitude >= tuning.pearlLobRangeBlocks then
    return true
  end
  local feet = value.root.Position - units.offset(0, 1.25, 0)
  local hit = workspace:Raycast(feet + units.offset(0, 1 / 32, 0), units.offset(0, -tuning.pearlTargetHeightBlocks - 1 / 32, 0), ray)
  return hit ~= nil
    and hit.Normal.Y >= 0.65
    and hit.Material ~= Enum.Material.Water
    and hit.Instance:GetAttribute("BlockKey") ~= "lava"
    and hit.Instance:GetAttribute("BlockKey") ~= "water"
end
local function plan(snap, value)
  local ray = params(snap)
  if not nearGround(snap, value, ray) then
    return nil, "height"
  end
  local roundTrip = measuredLatency
  local ok, ping = pcall(snap.player.GetNetworkPing, snap.player)
  if ok and type(ping) == "number" and ping > 0 then
    -- Player:GetNetworkPing is one-way: account for the observed pose and outgoing Use.
    roundTrip = math.clamp(ping * 2, 0, 1)
  elseif not roundTrip then
    local readable, value = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
    if readable and type(value) == "number" then
      roundTrip = math.clamp(value / 1000, 0, 1)
    end
  end
  local latency = renderLead + (roundTrip or 0)
  local predicted = prediction.actor(value.root, value.character, motion, latency, ray, true)
  local others = {}
  for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local human = character and character:FindFirstChildOfClass("Humanoid")
    if player ~= snap.player and player ~= value.player and root and human and human.Health > 0 then
      others[#others + 1] = prediction.actor(root, character, nil, latency, ray, false)
    end
  end
  local allowHigh = escapeEvidence and escapeEvidence.character == value.character and snap.now < escapeEvidence.untilAt or false
  local leading = fleeing and fleeing.character == value.character and snap.now - fleeing.since >= 0.3
  local forwardLead = leading and fleeing.direction * math.clamp(motion.velocity.Magnitude * 0.15, 0.5, 1.5) or Vector3.zero
  local route, reason = ballistics.intercept(
    units.toBlocks(snap.eye),
    predicted,
    others,
    speed,
    gravity,
    drag,
    units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance,
    ray,
    tuning.pearlMaxFlight,
    units.toBlocks(snap.root.Position),
    value.distance <= 6,
    nil,
    {
      allowHigh = allowHigh,
      groundAim = true,
      forwardLead = forwardLead,
      fleeingDirection = leading and fleeing.direction or nil,
      lobRange = 0,
      lowPitch = math.sin(math.rad(tuning.pearlLowPitchDegrees)),
      landingRadius = math.min(2, math.max(0.65, (geometry.stats(native.weapon(snap, value) or snap.tool).reach or 3) - 0.5)),
    }
  )
  if route then
    route.revision = motion.revision
  end
  return route, reason
end
local function refreshPlan(snap)
  local fresh = plan(snap, shot.chosen)
  if not fresh then
    return false
  end
  local stable = fresh.verify(shot.plan.direction)
  if stable then
    fresh.direction = shot.plan.direction
    fresh.landing, fresh.duration = stable.landing, stable.duration
  end
  shot.plan, shot.planAt = fresh, snap.now
  return true
end
local function rangeAllows(snap)
  if not shot or not shot.chosen then
    return true
  end
  if not nearGround(snap, shot.chosen, params(snap)) then
    return false
  end
  local launch = shot.plan.direction * speed + units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance
  if not shot.plan.high and launch.Unit.Y <= math.sin(math.rad(tuning.pearlLowPitchDegrees)) then
    return true
  end
  return escapeEvidence ~= nil and escapeEvidence.character == shot.chosen.character and snap.now < escapeEvidence.untilAt
end
local function inView(snap, direction)
  local point, visible = snap.camera:WorldToViewportPoint(snap.camera.CFrame.Position + direction * units.toWorld(10))
  return visible and point.Z > 0
end
local function advance(snap)
  if not shot or shot.phase ~= "equip" then
    return
  end
  if not rangeAllows(snap) then
    Pearl.cancelPrepared(snap)
    return
  end
  if snap.now > shot.deadline then
    restore(snap)
    shot, retryAt = nil, snap.now + 0.2
    return
  end
  if shot.chosen then
    if not target.isCurrent(snap, shot.chosen) then
      Pearl.cancelPrepared(snap)
      return
    end
    if snap.now - (shot.planAt or 0) >= 0.1 and not refreshPlan(snap) then
      Pearl.cancelPrepared(snap)
      return
    end
  end
  local direction = shot.plan.direction
  if not inView(snap, direction) then
    return
  end
  if shot.chosen then
    local verified = shot.plan.verify(direction)
    if not verified then
      return
    end
    shot.plan.direction, shot.plan.landing, shot.plan.duration = direction, verified.landing, verified.duration
  end
  shot.count, shot.requestAt = tonumber(shot.tool:GetAttribute("Count")) or 0, snap.now
  shot.requestVelocity = units.toBlocks(snap.root.AssemblyLinearVelocity)
  shot.teleport = snap.character:GetAttribute("PearlTeleportAt")
  shot.position, shot.positionAt = snap.root.Position, snap.now
  shot.phase = "confirm"
  shot.failed = not native.use(snap, shot.tool, shot.plan.direction)

end
function Pearl.launch(snap, route, escaping)
  Pearl.observe(snap)
  if shot or not route or snap.now < retryAt or native.blocked(snap) then
    return false
  end
  if (tonumber(snap.player:GetAttribute("ItemCooldown_Pearl")) or 0) > workspace:GetServerTimeNow() then
    return false
  end
  local tool = native.find(snap, "Pearl", true)
  if not tool then
    return false
  end
  shot = {
    phase = "equip",
    character = snap.character,
    tool = tool,
    previous = snap.tool,
    selection = snap.selection,
    escape = escaping == true,
    plan = route,
    deadline = snap.now + 1.5,
  }
  return true
end
-- Manual use shares the confirmation and restoration state, without pursuit or auto aiming.
function Pearl.throw(snap)
  Pearl.cancelPrepared(snap)
  if shot and shot.phase == "flight" then
    shot = nil
  end
  local route = { direction = snap.camera.CFrame.LookVector, origin = units.toBlocks(snap.eye), duration = 0 }
  if not Pearl.launch(snap, route) then
    return false
  end
  shot.manual = true
  advance(snap)
  return true
end
function Pearl.advance(snap) advance(snap) end
function Pearl.aim(snap, dt)
  renderLead = math.clamp(dt or 1 / 60, 0, 0.05)
  if not shot or shot.phase ~= "equip" or shot.manual then
    return false
  end
  if not inView(snap, shot.plan.direction) then
    -- Only bring the launch direction onto the screen, without centering on it.
    aim.turn(snap, shot.plan.direction, dt, true, 0, 720)
    return true
  end
  return false
end
function Pearl.recovery(snap)
  if not recoveryTarget then
    return nil
  end
  local value = target.active(snap)
  if
    snap.character ~= recoveryTarget.owner
    or snap.now > recoveryTarget.untilAt
    or not value
    or value.id ~= recoveryTarget.id
    or value.character ~= recoveryTarget.character
  then
    recoveryTarget = nil
    return nil
  end
  return recoveryTarget.character
end
function Pearl.prepare(snap)
  if shot and shot.character ~= snap.character then
    shot, motion = nil, nil
  end
  Pearl.observe(snap)
  if shot and shot.manual then
    advance(snap)
    return
  end
  local value = target.active(snap)
  if shot and shot.phase ~= "equip" then
    return
  end
  if not utils.getConfigValue("MCAutoPearl") or not value then
    Pearl.cancelPrepared(snap)
    return
  end
  local weapon = native.weapon(snap, value) or snap.tool
  local near = target.near(snap)
  if near and geometry.direction(snap, near, weapon) then
    outside = nil
    Pearl.cancelPrepared(snap)
    return
  end
  local reach = geometry.stats(weapon).reach or 3
  if value.distance <= reach + 0.75 then
    outside = nil
    Pearl.cancelPrepared(snap)
    return
  end
  if not outside or outside.id ~= value.id then
    outside = { id = value.id, at = snap.now }
  end
  if snap.now - outside.at < tuning.pearlDepartureSeconds then
    return
  end
  if not motion or not motion.ready then
    Pearl.cancelPrepared(snap)
    return
  end
  if shot then
    if not shot.chosen or value.id ~= shot.chosen.id then
      Pearl.cancelPrepared(snap)
      return
    end
    if not shot.planAt or snap.now - shot.planAt >= 0.1 then
      if not refreshPlan(snap) then
        Pearl.cancelPrepared(snap)
        return
      end
    end
    advance(snap)
    return
  end
  if snap.now < retryAt or native.blocked(snap) then
    return
  end
  if not native.find(snap, "Pearl", true) or (tonumber(snap.player:GetAttribute("ItemCooldown_Pearl")) or 0) > workspace:GetServerTimeNow() then
    return
  end
  local route = plan(snap, value)
  if not route then
    retryAt = snap.now + 0.2
    return
  end
  if Pearl.launch(snap, route) then
    shot.chosen = value
  end
end
Pearl.__contract = {
  provides = {
    "setup",
    "reset",
    "prepare",
    "observe",
    "busy",
    "pending",
    "projectile",
    "route",
    "launch",
    "advance",
    "escaping",
    "cancelPrepared",
    "aim",
    "throw",
    "recovery",
  },
  requires = {
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Target = "mcptarget",
    Units = "mcpunits",
    Ballistics = "mcpballistics",
    Options = "mcpoptions",
    Utils = "utils",
    Aim = "mcpaim",
    Prediction = "mcpmotion",
  },
  requiresMethods = {
    Native = { "snapshot", "find", "weapon", "restore", "equip", "use", "useState", "blocked", "realAim" },
    Geometry = { "direction", "stats" },
    Target = { "active", "tracked", "near", "attacked", "abandon", "isCurrent", "pursue" },
    Units = { "toBlocks", "toWorld", "offset", "distance" },
    Ballistics = { "solve", "intercept" },
    Utils = { "getConfigValue" },
    Aim = { "turn" },
    Prediction = { "sample", "actor" },
  },
  requiresData = { Options = { "tuning" } },
}
return Pearl
