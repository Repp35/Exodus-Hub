-- [[ autopearl ]]
--!optimize 2
local Pearl = {}
local native, geometry, target, units, ballistics, tuning, utils, aim, prediction
local shot, motion, retryAt, manualTarget = nil, nil, 0, nil
local speed, gravity, drag, inheritance = 30, 12, 0.99, 0
local renderLead, measuredLatency = 1 / 60, nil
local actions, scene
local queued
function Pearl.setup(deps)
  native, geometry, target, units, ballistics, tuning, utils, aim, prediction =
    deps.Native, deps.Geometry, deps.Target, deps.Units, deps.Ballistics, deps.Options.tuning, deps.Utils, deps.Aim, deps.Prediction
  actions, scene = deps.Actions, deps.World
  return true
end
local function restore(snap)
  if not shot or not snap or shot.character ~= snap.character then
    return false
  end
  if shot.restored then
    return true
  end
  local previous = shot.previous
  if not shot.manual and previous == shot.tool then
    previous = nil
  end
  shot.restored = native.restore(snap, previous, shot.manual, shot.selection)
  return shot.restored
end
local function endTransit(snap)
  if shot and shot.chosen and snap then
    target.endTransit(snap, shot.chosen)
  end
end
function Pearl.reset(manual)
  manualTarget, queued = nil, nil
  local snap = native.snapshot()
  endTransit(snap)
  if not manual and shot and snap and shot.character == snap.character then
    native.restore(snap, shot.previous, shot.manual, shot.selection)
  end
  actions.cancel(shot, os.clock(), "reset")
  if shot then
    actions.cancel(shot.landing, os.clock(), "reset")
  end
  shot, motion, retryAt = nil, nil, 0
end
function Pearl.busy() return shot ~= nil and shot.phase ~= "flight" and not shot.restored end
function Pearl.pending() return shot ~= nil end
function Pearl.escaping() return shot ~= nil and shot.phase == "flight" and shot.escape == true end
function Pearl.cancelPrepared(snap)
  if shot and shot.phase == "equip" then
    actions.cancel(shot, snap.now, "cancelled")
    restore(snap)
    shot = nil
  end
end
function Pearl.trackRange(snap)
  if shot then
    return
  end
  local value = target.current(snap)
  if not value or not utils.getConfigValue("MCAutoPearl") then
    queued = nil
    return
  end
  if queued and (queued.id ~= value.id or queued.character ~= value.character or queued.selection ~= snap.selection) then
    queued = nil
  end
  if not geometry.melee(snap.tool) then
    return
  end
  local weapon = native.weapon(snap, value) or snap.tool
  if not geometry.direction(snap, value, weapon) then
    queued = { id = value.id, character = value.character, selection = snap.selection }
  end
end
function Pearl.observe(snap)
  Pearl.trackRange(snap)
  local followed = target.tracked(snap)
  if followed then
    motion = prediction.sample(followed.root, followed.character, snap.now, motion)
  else
    motion = nil
  end
  if shot and shot.chosen and not target.isCurrent(snap, shot.chosen) then
    shot.orphaned = true
    endTransit(snap)
    if shot.phase == "equip" then
      actions.cancel(shot, snap.now, "target_lost")
      restore(snap)
      shot = nil
    end
  end
  if shot and (shot.character ~= snap.character or shot.selection ~= snap.selection) then
    actions.cancel(shot, snap.now, "ownership_changed")
    actions.cancel(shot.landing, snap.now, "ownership_changed")
    endTransit(snap)
    shot = nil
  end
  if not shot then
    return
  end
  if shot.phase == "confirm" then
    local state = native.useState(snap, shot)
    if state == nil then
      return
    end
    if state == false then
      shot.failed, shot.restoreAt, shot.phase = true, snap.now, "restore"
    else
      if shot.chosen then
        queued = nil
        target.pursuing(snap, shot.chosen)
      end
      shot.failed, shot.restoreAt, shot.phase = false, snap.now, "restore"
      shot.landing = actions.create(snap, "pearl_landing")
      actions.submit(shot.landing, snap, math.max(0.2, shot.requestAt + shot.plan.duration + 0.7 - snap.now))
      shot.untilAt = math.max(snap.now + 0.2, shot.requestAt + shot.plan.duration + 0.7)
    end
  end
  if shot.phase == "restore" and not native.blocked(snap) then
    local restored = restore(snap)
    if not restored and snap.now - shot.restoreAt >= 3 then
      shot.failed = true
      utils.recordError("mcpvp.pearl.restore", "Item anterior não confirmado")
    end
    if restored or shot.failed and snap.now - shot.restoreAt >= 3 then
      if shot.failed then
        actions.cancel(shot.landing, snap.now, "restore_failed")
        endTransit(snap)
        local delay = shot.failed and 1 or 0.15
        shot, retryAt = nil, snap.now + delay
      else
        shot.phase = "flight"
      end
      return true
    end
  elseif shot.phase == "flight" then
    local teleport = snap.character:GetAttribute("PearlTeleportAt")
    -- Knockback or ordinary movement is not proof that a pearl landed.
    local arrived = type(teleport) == "number" and teleport ~= shot.teleport and teleport >= (shot.serverRequestAt or math.huge) - 0.1
    local result = actions.resolve(shot.landing, snap, arrived and true or nil)
    if result ~= nil then
      local delay = arrived and 0 or 1
      endTransit(snap)
      shot, retryAt = nil, snap.now + delay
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
local function params(snap) return scene.ray(snap, "projectile") end
-- Emergency escape and explicit pursuit hops validate a reachable landing surface.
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
local function pitchLimit(snap, value, manual)
  local distance = (units.toBlocks(value.root.Position - snap.root.Position) * Vector3.new(1, 0, 1)).Magnitude
  local angle = math.clamp((distance - 6) * 1.5, 0, 60)
  local rise = units.toBlocks(value.root.Position.Y - snap.root.Position.Y)
  if manual and rise > 1 then
    angle = math.max(angle, math.min(75, math.deg(math.atan2(rise, math.max(1, distance))) + 15))
  end
  return math.sin(math.rad(angle))
end
local function plan(snap, value, manual)
  local ray = params(snap)
  if not manual then
    local origin, own = units.toBlocks(snap.eye), units.toBlocks(snap.root.Position)
    local inherited = units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance
    local actor = prediction.actor(value.root, value.character, motion, renderLead, ray, true)
    local travel = (units.toBlocks(value.root.Position) - origin).Magnitude / speed
    local route = ballistics.direct(origin, actor.predict(travel), speed, gravity, drag, inherited, ray, own, actor)
    if not route then
      -- Use the earliest physically valid foot-level landing if the straight ray misses.
      route = ballistics.intercept(
        origin,
        actor,
        {},
        speed,
        gravity,
        drag,
        inherited,
        ray,
        math.min(2, tuning.pearlMaxFlight),
        own,
        true,
        nil,
        { floorAim = true, allowHigh = false, lowPitch = math.sin(math.rad(tuning.pearlLowPitchDegrees)), landingRadius = tuning.pearlLandingRadiusBlocks }
      )
    end
    return route and geometry.pearlSafe(snap, units.toWorld(route.landing)) and route or nil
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
    function(direction) return direction.Y <= pitchLimit(snap, value, manual) end,
    {
      allowHigh = true,
      floorAim = true,
      maxPitch = pitchLimit(snap, value, manual),
      lobRange = tuning.pearlLobRangeBlocks,
      lowPitch = math.sin(math.rad(tuning.pearlLowPitchDegrees)),
      landingRadius = tuning.pearlLandingRadiusBlocks,
    }
  )
  if not route and manual then
    local origin = units.toBlocks(snap.root.Position)
    local gap = units.toBlocks(value.root.Position) - origin
    local flat = gap * Vector3.new(1, 0, 1)
    if flat.Magnitude > 0.01 then
      for _, distance in ipairs({ math.min(32, flat.Magnitude), 24, 16, 8, 4 }) do
        for _, angle in ipairs({ 0, 30, -30, 60, -60, 90, -90 }) do
          local turn = math.rad(angle)
          local forward = flat.Unit
          local direction = Vector3.new(forward.X * math.cos(turn) - forward.Z * math.sin(turn), 0, forward.X * math.sin(turn) + forward.Z * math.cos(turn))
          local start = Vector3.new(origin.X, math.max(origin.Y, units.toBlocks(value.root.Position.Y)), origin.Z)
          local candidate = Pearl.route(snap, start + direction * distance, true)
          if
            candidate
            and candidate.direction.Y <= pitchLimit(snap, value, manual)
            and ((candidate.landing - units.toBlocks(value.root.Position)).Magnitude < gap.Magnitude - 1 or gap.Y > 1 and candidate.landing.Y > origin.Y - 0.75)
          then
            local direction = candidate.direction
            candidate.high = direction.Y > math.sin(math.rad(tuning.pearlLowPitchDegrees))
            candidate.verify = function(actual)
              return actual:Dot(direction) >= math.cos(math.rad(0.5)) and { landing = candidate.landing, duration = candidate.duration } or nil
            end
            route = candidate
            break
          end
        end
        if route then
          break
        end
      end
    end
  end
  if route and not geometry.pearlSafe(snap, units.toWorld(route.landing)) then
    return nil, "crystal"
  end
  if route then
    route.revision = motion and motion.revision or 0
    route.tolerance = math.clamp(math.atan(0.12 / math.max(1, (route.landing - route.origin).Magnitude)), math.rad(0.03), math.rad(0.5))
  end
  return route, reason
end
local function rangeAllows(snap)
  if not shot or not shot.chosen then
    return true
  end
  return target.isCurrent(snap, shot.chosen) and (shot.pursuit or aim.looking(snap, shot.chosen, 0))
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
    actions.cancel(shot, snap.now, "equip_timeout")
    restore(snap)
    shot, retryAt = nil, snap.now + 0.2
    return
  end
  if snap.tool ~= shot.tool then
    if native.equip(snap, shot.tool) then
      shot.equippedAt = snap.now
    end
    return
  end
  if native.blocked(snap) then
    return
  end
  if (tonumber(snap.player:GetAttribute("ItemCooldown_Pearl")) or 0) > workspace:GetServerTimeNow() then
    return
  end
  if shot.manual then
    shot.plan.direction, shot.plan.origin = snap.camera.CFrame.LookVector, units.toBlocks(snap.eye)
  end
  if shot.chosen then
    if not target.isCurrent(snap, shot.chosen) then
      Pearl.cancelPrepared(snap)
      return
    end
    if shot.planAt ~= snap.now then
      local value = target.current(snap)
      local fresh = value and plan(snap, value, shot.pursuit)
      if not fresh then
        return
      end
      shot.chosen = value
      shot.plan, shot.planAt = fresh, snap.now
    end
  end
  if shot.chosen and not shot.pursuit then
    if not aim.looking(snap, shot.chosen, 0) or not aim.canTurn(snap, shot.plan.direction, 0) then
      Pearl.cancelPrepared(snap)
      return
    end
    local projected, visible = snap.camera:WorldToViewportPoint(units.toWorld(shot.plan.landing))
    if not visible or projected.Z <= 0 then
      Pearl.cancelPrepared(snap)
      return
    end
  end
  if shot.chosen and not geometry.pearlSafe(snap, units.toWorld(shot.plan.landing)) then
    return
  end
  shot.requestVelocity = units.toBlocks(snap.root.AssemblyLinearVelocity)
  shot.teleport = snap.character:GetAttribute("PearlTeleportAt")
  shot.serverRequestAt = workspace:GetServerTimeNow()
  shot.position, shot.positionAt = snap.root.Position, snap.now
  shot.phase = "confirm"
  if not native.beginUse(snap, shot, shot.plan.direction) then
    shot.phase = "equip"
    return
  end
  if shot.chosen then
    target.beginTransit(snap, shot.chosen, snap.now + math.max(3, shot.plan.duration + 0.7))
  end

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
  shot = actions.create(snap, "pearl", {
    phase = "equip",
    character = snap.character,
    tool = tool,
    previous = snap.tool,
    selection = snap.selection,
    escape = escaping == true,
    plan = route,
    planAt = snap.now,
    deadline = snap.now + 1.5,
  })
  return true
end
-- Manual use shares the confirmation and restoration state, without pursuit or auto aiming.
function Pearl.throw(snap)
  if shot and shot.phase ~= "flight" then
    return false
  end
  if shot and shot.phase == "flight" then
    endTransit(snap)
    actions.cancel(shot.landing, snap.now, "replaced")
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
  if shot and shot.manual then
    if shot.phase == "equip" then
      shot.plan.direction, shot.plan.origin = snap.camera.CFrame.LookVector, units.toBlocks(snap.eye)
    end
    return false
  end
  if shot and shot.phase == "equip" and shot.pursuit then
    aim.turn(snap, shot.plan.direction, dt, true)
    return true
  end
  return false
end
function Pearl.prepare(snap)
  Pearl.observe(snap)
  if shot then
    if shot.phase == "equip" then
      advance(snap)
    end
    return
  end
  if not geometry.melee(snap.tool) or not utils.getConfigValue("MCAutoPearl") then
    return
  end
  local value = target.current(snap)
  if not value or not queued or queued.id ~= value.id or not motion or not aim.looking(snap, value, 0) then
    return
  end
  if manualTarget and manualTarget ~= value.id then
    manualTarget = nil
  end
  if snap.now < retryAt or native.blocked(snap) then
    return
  end
  if not native.find(snap, "Pearl", true) or (tonumber(snap.player:GetAttribute("ItemCooldown_Pearl")) or 0) > workspace:GetServerTimeNow() then
    return
  end
  local route = plan(snap, value, false)
  if not route or not aim.canTurn(snap, route.direction, 0) then
    return
  end
  local projected, visible = snap.camera:WorldToViewportPoint(units.toWorld(route.landing))
  if not visible or projected.Z <= 0 then
    return
  end
  if Pearl.launch(snap, route) then
    shot.chosen = value
    advance(snap)
  end
end
function Pearl.pursue(snap)
  if shot or native.manualItem(snap) or native.blocked(snap) then
    return false
  end
  local value = target.current(snap) or target.recent(snap)
  if not value or not native.find(snap, "Pearl", true) then
    return false
  end
  value = target.pursue(snap, value)
  if not value then
    return false
  end
  Pearl.observe(snap)
  local route = plan(snap, value, true)
  if not route or not Pearl.launch(snap, route) then
    return false
  end
  manualTarget = value.id
  shot.chosen, shot.pursuit = value, true
  advance(snap)
  return true
end
function Pearl.state() return shot and shot.phase or "idle" end
Pearl.__contract = {
  provides = {
    "state",
    "setup",
    "reset",
    "prepare",
    "observe",
    "trackRange",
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
    "pursue",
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
    Actions = "mcpaction",
    World = "mcpworld",
  },
  requiresMethods = {
    World = { "ray" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Native = { "snapshot", "find", "weapon", "restore", "equip", "beginUse", "useState", "blocked", "manualItem" },
    Geometry = { "direction", "pearlSafe", "melee" },
    Target = { "current", "tracked", "near", "abandon", "isCurrent", "chasing", "beginTransit", "endTransit", "pursuing", "recent", "pursue", "arrived" },
    Units = { "toBlocks", "toWorld", "offset", "distance" },
    Ballistics = { "solve", "intercept", "direct" },
    Utils = { "getConfigValue", "recordError" },
    Aim = { "looking", "turn", "canTurn" },
    Prediction = { "sample", "actor" },
  },
  requiresData = { Options = { "tuning" } },
}
return Pearl
