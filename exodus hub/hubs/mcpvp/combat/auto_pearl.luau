-- [[ autopearl ]]
--!optimize 2
local Pearl = {}
local native, geometry, target, units, ballistics, tuning, utils, prediction, actions, scene, navigator, aim
local shot, motion, pursuit, queued
local retryAt, planAt = 0, 0
local speed, gravity, drag, inheritance = 30, 12, 0.99, 0
local renderLead, measuredLatency = 1 / 60, nil
function Pearl.setup(deps)
  native, geometry, target, units, ballistics, tuning, utils, prediction =
    deps.Native, deps.Geometry, deps.Target, deps.Units, deps.Ballistics, deps.Options.tuning, deps.Utils, deps.Prediction
  actions, scene, navigator, aim = deps.Actions, deps.World, deps.Navigator, deps.Aim
  return true
end
local function restore(snap)
  if not shot or shot.character ~= snap.character then
    return false
  end
  if shot.restored then
    return true
  end
  shot.restored = native.restore(snap, shot.previous, true, shot.selection)
  return shot.restored
end
local function discard(snap, reason)
  if shot then
    if snap and shot.chosen then
      target.endTransit(snap, shot.chosen)
    end
    actions.cancel(shot, snap and snap.now or os.clock(), reason)
    actions.cancel(shot.landing, snap and snap.now or os.clock(), reason)
  end
  shot = nil
end
function Pearl.reset(manual)
  local snap = native.snapshot()
  if shot and snap and not manual then
    restore(snap)
  end
  discard(snap, "reset")
  motion, pursuit, queued, retryAt, planAt = nil, nil, nil, 0, 0
  navigator.reset()
end
function Pearl.busy() return shot ~= nil and shot.phase ~= "flight" end
function Pearl.pending() return shot ~= nil end
function Pearl.escaping() return shot ~= nil and shot.phase == "flight" and shot.escape == true end
function Pearl.cancelPrepared(snap)
  if shot and shot.phase == "equip" then
    restore(snap)
    discard(snap, "cancelled")
  end
end
function Pearl.trackRange(snap)
  local value = target.current(snap)
  if not value or not target.initiated(snap, value) or not utils.getConfigValue("MCAutoPearl") then
    queued = nil
    return
  end
  if shot or not geometry.swordMode(snap) then
    return
  end
  if not geometry.direction(snap, value, native.weapon(snap, value) or snap.tool) then
    if not queued or queued.id ~= value.id then
      planAt = 0
    end
    queued = { id = value.id, character = value.character }
  else
    queued = nil
  end
end
function Pearl.observe(snap)
  if snap.pearlObserved then
    return
  end
  snap.pearlObserved = true
  Pearl.trackRange(snap)
  local value = target.tracked(snap)
  motion = value and prediction.sample(value.root, value.character, snap.now, motion) or nil
  if pursuit and (not value or value.id ~= pursuit.id or value.character ~= pursuit.character) then
    pursuit = nil
    navigator.reset()
  end
  if not shot then
    return
  end
  if shot.character ~= snap.character or shot.selection ~= snap.selection then
    discard(snap, "ownership_changed")
    return
  end
  if shot.chosen and not target.isCurrent(snap, shot.chosen) and shot.phase == "equip" then
    restore(snap)
    discard(snap, "target_changed")
    return
  end
  if shot.phase == "confirm" then
    local result = native.useState(snap, shot)
    if result == nil then
      return
    end
    shot.failed, shot.phase, shot.restoreAt = not result, "restore", snap.now
    if result then
      if shot.chosen then
        target.pursuing(snap, shot.chosen)
      end
      shot.landing = actions.create(snap, "pearl_landing")
      actions.submit(shot.landing, snap, math.max(0.3, shot.requestAt + shot.plan.duration + 0.7 - snap.now))
    end
  end
  -- Observe landing while restoring as well: close pearls can arrive before equip replication.
  if shot.landing then
    local teleport = snap.character:GetAttribute("PearlTeleportAt")
    local arrived = type(teleport) == "number" and teleport ~= shot.teleport and teleport >= shot.serverRequestAt - 0.1
    local result = actions.resolve(shot.landing, snap, arrived and true or nil)
    if result ~= nil then
      shot.arrived, shot.landed = result, true
      if result then
        navigator.arrived(snap)
      end
    end
  end
  if shot.phase == "restore" then
    if restore(snap) then
      if shot.failed then
        discard(snap, "use_failed")
        retryAt = snap.now + 0.1
      else
        shot.phase = "flight"
      end
    elseif snap.now - shot.restoreAt >= 3 then
      utils.recordError("mcpvp.pearl.restore", "Item anterior não confirmado")
      discard(snap, "restore_failed")
      retryAt = snap.now + 0.1
    end
  end
  if shot and shot.phase == "flight" and shot.landed then
    local arrived = shot.arrived
    discard(snap, arrived and "arrived" or "landing_timeout")
    retryAt = snap.now + (arrived and 0 or 0.1)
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
function Pearl.route(snap, position, elevated)
  local ray, origin = params(snap), units.toBlocks(snap.eye)
  local floor = workspace:Raycast(units.toWorld(position + Vector3.new(0, elevated and 24 or -0.75, 0)), units.offset(0, elevated and -64 or -24, 0), ray)
  if not floor then
    return nil
  end
  local landing = units.toBlocks(floor.Position)
  if (landing - units.toBlocks(snap.root.Position)).Magnitude < 1.5 then
    return nil
  end
  local direction, duration =
    ballistics.solve(origin, landing, speed, gravity, ray, tuning.pearlMaxFlight, drag, units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance)
  return direction
      and geometry.pearlSafe(snap, units.toWorld(landing))
      and { direction = direction, duration = duration, landing = landing, origin = origin, hop = true }
    or nil
end
local function pitchLimit(snap, value, pursuing)
  if pursuing then
    return 1
  end -- only verified first impacts are permitted
  local gap = units.toBlocks(value.root.Position - snap.root.Position)
  local flat = (gap * Vector3.new(1, 0, 1)).Magnitude
  local angle = tuning.pearlLowPitchDegrees
  if gap.Y > 1 then
    angle = math.max(angle, math.min(75, math.deg(math.atan2(gap.Y, math.max(1, flat))) + 12))
  end
  return math.sin(math.rad(angle))
end
local function plan(snap, value, pursuing)
  -- Never simulate a flight to an unbounded target distance.
  if units.distance(snap.eye, value.root.Position) > 80 then
    return nil
  end
  local ray = params(snap)
  local latency = renderLead
  local ok, ping = pcall(snap.player.GetNetworkPing, snap.player)
  if ok and type(ping) == "number" then
    latency += math.clamp(ping * 2, 0, 0.5)
  else
    latency += measuredLatency or 0
  end
  local actor = prediction.actor(value.root, value.character, motion, latency, ray, true)
  local origin, own = units.toBlocks(snap.eye), units.toBlocks(snap.root.Position)
  local inherited = units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance
  local distance = units.distance(snap.eye, value.root.Position)
  local route = ballistics.direct(origin, actor.predict(math.min(2, distance / speed)), speed, gravity, drag, inherited, ray, own, actor)
  local pitch = pitchLimit(snap, value, pursuing)
  if not route then
    route = ballistics.intercept(origin, actor, {}, speed, gravity, drag, inherited, ray, pursuing and 6 or 2.5, own, distance <= 6, nil, {
      floorAim = true,
      allowHigh = true,
      lowPitch = math.sin(math.rad(tuning.pearlLowPitchDegrees)),
      maxPitch = pitch,
      landingRadius = tuning.pearlLandingRadiusBlocks,
    })
  end
  if not route and value.root.Position.Y > snap.root.Position.Y + units.toWorld(1) then
    route = ballistics.intercept(origin, actor, {}, speed, gravity, drag, inherited, ray, pursuing and 6 or 2.5, own, false, nil, {
      wallBackstop = true,
      allowHigh = true,
      lowPitch = math.sin(math.rad(tuning.pearlLowPitchDegrees)),
      maxPitch = pitch,
      landingRadius = tuning.pearlLandingRadiusBlocks,
    })
  end
  return route and route.direction.Y <= pitch and geometry.pearlSafe(snap, units.toWorld(route.landing)) and route or nil
end
local function eligible(snap)
  return not native.blocked(snap)
    and native.find(snap, "Pearl", true) ~= nil
    and (tonumber(snap.player:GetAttribute("ItemCooldown_Pearl")) or 0) <= workspace:GetServerTimeNow()
end
local function advance(snap)
  if not shot or shot.phase ~= "equip" then
    return
  end
  if snap.now >= shot.equipDeadline then
    restore(snap)
    discard(snap, "equip_timeout")
    return
  end
  if shot.chosen then
    if not target.initiated(snap, shot.chosen) then
      restore(snap)
      discard(snap, "not_player_initiated")
      return
    end
    local value = target.current(snap)
    if not value or value.id ~= shot.chosen.id then
      restore(snap)
      discard(snap, "target_changed")
      return
    end
    if not shot.pursuit and not aim.looking(snap, value, tuning.pursuitScreenMargin) then
      restore(snap)
      discard(snap, "out_of_view")
      return
    end
    -- Revalidate an intercept after equipping, but never replace a safe navigation hop with a failed direct plan.
    if not shot.plan.hop and shot.planAt ~= snap.now then
      local fresh = plan(snap, value, shot.pursuit)
      if not fresh then
        return
      end
      shot.plan, shot.planAt = fresh, snap.now
    elseif shot.plan.hop and (units.toBlocks(snap.eye) - shot.plan.origin).Magnitude > 0.75 then
      restore(snap)
      discard(snap, "origin_moved")
      return
    end
  end
  if not native.equip(snap, shot.tool) or not eligible(snap) then
    return
  end
  if shot.manual then
    shot.plan.direction, shot.plan.origin = snap.camera.CFrame.LookVector, units.toBlocks(snap.eye)
  end
  shot.requestVelocity = units.toBlocks(snap.root.AssemblyLinearVelocity)
  shot.teleport, shot.serverRequestAt = snap.character:GetAttribute("PearlTeleportAt"), workspace:GetServerTimeNow()
  if native.beginUse(snap, shot, shot.plan.direction) then
    shot.phase = "confirm"
    if shot.chosen then
      target.beginTransit(snap, shot.chosen, snap.now + shot.plan.duration + 1)
    end
  end
end
function Pearl.launch(snap, route, escaping)
  if escaping and not target.initiated(snap) then
    return false
  end
  if shot or not route or snap.now < retryAt or not eligible(snap) then
    return false
  end
  shot = actions.create(snap, "pearl", {
    phase = "equip",
    tool = native.find(snap, "Pearl", true),
    previous = snap.tool,
    plan = route,
    planAt = snap.now,
    equipDeadline = snap.now + 1.5,
    escape = escaping == true,
  })
  return true
end
function Pearl.throw(snap)
  if shot then
    return false
  end
  local route = { direction = snap.camera.CFrame.LookVector, origin = units.toBlocks(snap.eye), duration = 6 }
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
  return false -- native Use receives the direction; neither auto pearl nor pursuit rotates the camera
end
function Pearl.prepare(snap)
  Pearl.observe(snap)
  if not target.initiated(snap) then
    queued, pursuit = nil, nil
    if shot and shot.chosen and shot.phase == "equip" then
      restore(snap)
      discard(snap, "not_player_initiated")
    end
    if not shot or not shot.manual then
      return
    end
  end
  if shot then
    advance(snap)
    return
  end
  local value = target.current(snap)
  if pursuit and value and value.id == pursuit.id then
    if geometry.direction(snap, value, native.weapon(snap, value) or snap.tool) then
      target.arrived(snap, value)
      pursuit = nil
      navigator.reset()
      return
    end
    if snap.now < retryAt or not eligible(snap) then
      return
    end
    local route
    if snap.now >= planAt then
      route = plan(snap, value, true)
      planAt = snap.now + 0.1
    end
    if not route then
      route = navigator.step(snap, value, { speed = speed, gravity = gravity, drag = drag, inheritance = inheritance })
    end
    if route and Pearl.launch(snap, route) then
      shot.chosen, shot.pursuit = value, true
      advance(snap)
    end
    return
  end
  if
    not value
    or not queued
    or queued.id ~= value.id
    or not utils.getConfigValue("MCAutoPearl")
    or not geometry.swordMode(snap)
    or not aim.looking(snap, value, tuning.pursuitScreenMargin)
    or snap.now < retryAt
    or not eligible(snap)
  then
    return
  end
  if snap.now < planAt then
    return
  end
  planAt = snap.now + 0.05
  local route = plan(snap, value, false)
  if route and Pearl.launch(snap, route) then
    shot.chosen = value
    advance(snap)
  end
end
function Pearl.pursuing() return pursuit ~= nil end
function Pearl.pursue(snap)
  local value = target.tracked(snap) or target.recent(snap)
  if not value or not target.initiated(snap, value) then
    return false
  end
  value = target.pursue(snap, value)
  if not value then
    return false
  end
  pursuit, planAt, retryAt = { id = value.id, character = value.character }, 0, 0
  navigator.reset()
  return true -- accepted intent persists across cooldown, landing and route searches
end
function Pearl.state() return shot and shot.phase or pursuit and "pursuit" or "idle" end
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
    "pursuing",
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
    Navigator = "mcppursuit",
  },
  requiresMethods = {
    Navigator = { "reset", "arrived", "step" },
    World = { "ray" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Native = { "snapshot", "find", "weapon", "restore", "equip", "beginUse", "useState", "blocked", "manualItem" },
    Geometry = { "direction", "pearlSafe", "melee", "swordMode" },
    Target = {
      "initiated",
      "current",
      "tracked",
      "near",
      "abandon",
      "isCurrent",
      "chasing",
      "beginTransit",
      "endTransit",
      "pursuing",
      "recent",
      "pursue",
      "arrived",
    },
    Units = { "toBlocks", "toWorld", "offset", "distance" },
    Ballistics = { "solve", "intercept", "direct" },
    Utils = { "getConfigValue", "recordError" },
    Aim = { "looking", "turn", "canTurn" },
    Prediction = { "sample", "actor" },
  },
  requiresData = { Options = { "tuning" } },
}
return Pearl
