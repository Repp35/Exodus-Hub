-- [[ autopearl ]]
--!optimize 2
local Pearl = {}
local native, geometry, target, units, ballistics, tuning, utils, prediction, actions, scene, navigator, aim
local shot, motion, pursuit, queued, rangeState
local plan, eligible
local retryAt = 0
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
  motion, pursuit, queued, rangeState, retryAt = nil, nil, nil, nil, 0
end
function Pearl.busy() return shot ~= nil and shot.phase ~= "flight" end
function Pearl.pending() return shot ~= nil or pursuit ~= nil end
function Pearl.escaping() return shot ~= nil and shot.phase == "flight" and shot.escape == true end
function Pearl.cancelPrepared(snap)
  if shot and shot.phase == "equip" then
    restore(snap)
    discard(snap, "cancelled")
  end
end
local function abandon(snap, value)
  queued = nil
  target.abandon(snap, value)
end
function Pearl.trackRange(snap)
  local value = target.current(snap)
  if not value or not target.initiated(snap, value) then
    queued, rangeState = nil, nil
    return
  end
  if shot or pursuit then
    return
  end
  if value.mode == "mace" or not geometry.swordMode(snap) then
    queued, rangeState = nil, nil
    return
  end
  local reachable = geometry.direction(snap, value, native.weapon(snap, value) or snap.tool) ~= nil
  local same = rangeState and rangeState.id == value.id and rangeState.character == value.character
  local escaped = not reachable and (not same or rangeState.reachable)
  rangeState = { id = value.id, character = value.character, reachable = reachable }
  if reachable then
    queued = nil
    return
  end
  if not escaped or not utils.getConfigValue("MCAutoPearl") then
    return
  end
  -- Decide once at the range transition; a failed opportunity never waits for better conditions.
  if not geometry.swordMode(snap) or native.manualItem(snap) or snap.now < retryAt or not eligible(snap) or not aim.looking(snap, value, 0) then
    abandon(snap, value)
    return
  end
  local route = plan(snap, value, false)
  if not route then
    abandon(snap, value)
    return
  end
  queued = { value = value, route = route, at = snap.now, deadline = snap.now + tuning.autoPearlDecisionSeconds }
end
function Pearl.observe(snap)
  if snap.pearlObserved then
    return
  end
  snap.pearlObserved = true
  local value = target.tracked(snap)
  motion = value and prediction.sample(value.root, value.character, snap.now, motion) or nil
  Pearl.trackRange(snap)
  if not shot then
    return
  end
  if shot.character ~= snap.character or shot.selection ~= snap.selection then
    discard(snap, "ownership_changed")
    return
  end
  if shot.chosen and not shot.pursuit and not target.isCurrent(snap, shot.chosen) and shot.phase == "equip" then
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
    end
  end
  if shot.phase == "restore" then
    if restore(snap) then
      if shot.failed then
        if shot.automatic then
          abandon(snap, shot.chosen)
        end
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
    if not arrived and shot.automatic then
      abandon(snap, shot.chosen)
    end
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
plan = function(snap, value, pursuing)
  if pursuing then
    return navigator.plan(snap, value, { speed = speed, gravity = gravity, drag = drag, inheritance = inheritance })
  end
  local ray = params(snap)
  local latency = renderLead
  local ok, ping = pcall(snap.player.GetNetworkPing, snap.player)
  if ok and type(ping) == "number" then
    latency += math.clamp(ping * 2, 0, 0.5)
  else
    latency += measuredLatency or 0
  end
  local origin, own = units.toBlocks(snap.eye), units.toBlocks(snap.root.Position)
  local inherited = units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance
  local distance = units.distance(snap.eye, value.root.Position)
  if distance > (speed + inherited.Magnitude) * tuning.autoPearlMaxFlight then
    return nil
  end
  local actor = prediction.actor(value.root, value.character, motion, latency, ray, true)
  local route =
    ballistics.direct(origin, actor.predict(math.min(tuning.autoPearlMaxFlight, distance / speed)), speed, gravity, drag, inherited, ray, own, actor)
  if not route then
    route = ballistics.intercept(origin, actor, {}, speed, gravity, drag, inherited, ray, tuning.autoPearlMaxFlight, own, distance <= 6, nil, {
      floorAim = true,
      allowHigh = false,
      lowPitch = 0,
      maxPitch = 0,
      landingRadius = tuning.pearlLandingRadiusBlocks,
    })
  end
  return route
      and route.direction.Y <= 0
      and (route.direction * speed + inherited).Y <= 0
      and route.duration <= tuning.autoPearlMaxFlight
      and aim.canTurn(snap, route.direction, 0)
      and geometry.pearlSafe(snap, units.toWorld(route.landing))
      and route
    or nil
end
eligible = function(snap)
  return not native.blocked(snap)
    and native.find(snap, "Pearl", true) ~= nil
    and (tonumber(snap.player:GetAttribute("ItemCooldown_Pearl")) or 0) <= workspace:GetServerTimeNow()
end
local function reject(snap, reason)
  local chosen = shot and shot.chosen
  local automatic = shot and shot.automatic
  restore(snap)
  discard(snap, reason)
  if automatic then
    abandon(snap, chosen)
  end
end
local function advance(snap)
  if not shot or shot.phase ~= "equip" then
    return
  end
  if snap.now >= shot.equipDeadline then
    reject(snap, "equip_timeout")
    return
  end
  if shot.chosen then
    local value = shot.pursuit and target.recent(snap) or target.current(snap)
    if not value or value.character ~= shot.chosen.character or not shot.pursuit and not target.initiated(snap, value) then
      reject(snap, "target_changed")
      return
    end
    if shot.automatic and (not utils.getConfigValue("MCAutoPearl") or not aim.looking(snap, value, 0) or not eligible(snap)) then
      reject(snap, "opportunity_lost")
      return
    end
    if shot.planAt ~= snap.now then
      local fresh = plan(snap, value, shot.pursuit)
      if not fresh then
        reject(snap, "no_intercept")
        return
      end
      shot.plan, shot.planAt = fresh, snap.now
    end
  elseif shot.plan.hop and (units.toBlocks(snap.eye) - shot.plan.origin).Magnitude > 0.75 then
    reject(snap, "origin_moved")
    return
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
  if shot and shot.phase == "flight" and pursuit and not shot.escape then
    discard(snap, "next_manual_pursuit")
  end
  if shot then
    advance(snap)
    return
  end
  if pursuit then
    if pursuit.character ~= snap.character or pursuit.selection ~= snap.selection then
      pursuit = nil
      return
    end
    if snap.now < retryAt or not eligible(snap) then
      return
    end
    local value = target.recent(snap)
    if not value or value.character ~= pursuit.value.character then
      pursuit = nil
      return
    end
    local route = plan(snap, value, true)
    pursuit = nil
    if route and Pearl.launch(snap, route) then
      shot.chosen, shot.pursuit = value, true
      advance(snap)
    end
    return
  end
  local opportunity = queued
  if not opportunity then
    return
  end
  queued = nil
  local value = target.current(snap)
  if not value or value.character ~= opportunity.value.character then
    return
  end
  if snap.now > opportunity.deadline or not eligible(snap) or not utils.getConfigValue("MCAutoPearl") or not aim.looking(snap, value, 0) then
    abandon(snap, value)
    return
  end
  if Pearl.launch(snap, opportunity.route) then
    shot.chosen, shot.automatic = value, true
    shot.planAt, shot.equipDeadline = opportunity.at, opportunity.deadline
    advance(snap)
  else
    abandon(snap, value)
  end
end
function Pearl.pursuing() return pursuit ~= nil end
function Pearl.pursue(snap)
  local value = target.recent(snap)
  if not value or pursuit then
    return false
  end
  queued, retryAt = nil, 0
  pursuit = { value = value, character = snap.character, selection = snap.selection }
  return true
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
    Navigator = { "plan" },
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
    Aim = { "looking", "canTurn" },
    Prediction = { "sample", "actor" },
  },
  requiresData = { Options = { "tuning" } },
}
return Pearl
