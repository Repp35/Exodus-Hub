-- [[ autopearl ]]
--!optimize 2
local Pearl = {}
local native, geometry, target, units, ballistics, tuning, utils, actions, scene, navigator
local shot, pursuit, rangeState
local plan, eligible, advance
local retryAt, webPlanAt = 0, 0
local webSearch
local speed, gravity, drag, inheritance = 30, 12, 0.99, 0
local measuredLatency
function Pearl.setup(deps)
  native, geometry, target, units, ballistics, tuning, utils =
    deps.Native, deps.Geometry, deps.Target, deps.Units, deps.Ballistics, deps.Options.tuning, deps.Utils
  actions, scene, navigator = deps.Actions, deps.World, deps.Navigator
  return true
end
local function restore(snap)
  if not shot or shot.character ~= snap.character then
    return false
  end
  if shot.restored then
    return true
  end
  shot.restored = snap.tool ~= nil and snap.tool ~= shot.tool or native.restore(snap, shot.previous, true, shot.selection)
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
  pursuit, rangeState, retryAt, webPlanAt = nil, nil, 0, 0
  webSearch = nil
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
local function detachInput()
  shot.restored, shot.selection = true, nil
  if shot.landing then
    shot.landing.selection = nil
  end
end
local function manualDirection(snap)
  -- ItemClient uses the unflipped aim direction in front third-person view.
  local aim = snap.player:GetAttribute("FrontCameraAimDirection")
  return typeof(aim) == "Vector3" and aim.Magnitude > 0 and aim.Unit or snap.camera.CFrame.LookVector
end
function Pearl.releaseInput(snap)
  if shot and shot.phase == "equip" then
    discard(snap, "manual_action")
  elseif shot then
    -- Keep observing an already thrown pearl without restoring over a new item.
    detachInput()
  end
  pursuit = nil
end
function Pearl.cancelEscape(snap)
  if shot and shot.escape and shot.phase == "equip" then
    restore(snap)
    discard(snap, "totem_available")
  end
end
local function abandon(snap, value) target.abandon(snap, value) end
local function chaseWeapon(snap) return geometry.melee(snap.tool) and not geometry.gliding(snap) and not geometry.inWeb(snap) and not native.manualItem(snap) end
local FLAT = Vector3.new(1, 0, 1)
local function sampleMotion(snap, value, state)
  local position = units.toBlocks(value.root.Position)
  local velocity = units.toBlocks(value.root.AssemblyLinearVelocity) * FLAT
  if not state.sampleAt then
    state.sampleAt, state.samplePosition, state.reported = snap.now, position, velocity
    return
  end
  local elapsed = snap.now - state.sampleAt
  if elapsed < 0.08 then
    return
  end
  local observed = (position - state.samplePosition) * FLAT / elapsed
  local previous = state.reported
  local coherent = elapsed <= 0.35
    and velocity.Magnitude > 0.5
    and observed.Magnitude > 0.5
    and previous.Magnitude > 0.5
    and velocity.Unit:Dot(observed.Unit) >= 0.9
    and velocity.Unit:Dot(previous.Unit) >= 0.9
    and (velocity - observed).Magnitude <= math.max(1, velocity.Magnitude * 0.35)
    and (velocity - previous).Magnitude <= math.max(1, velocity.Magnitude * 0.35)
  state.stable = coherent and (state.stable or 0) + 1 or 0
  state.observed = observed
  state.sampleAt, state.samplePosition, state.reported = snap.now, position, velocity
end
function Pearl.trackRange(snap)
  if not utils.getConfigValue("MCAutoPearl") then
    rangeState = nil
    return
  end
  local value = target.current(snap)
  if not value or not target.initiated(snap, value) then
    rangeState = nil
    return
  end
  if shot or pursuit or not geometry.melee(snap.tool) or native.manualItem(snap) then
    return
  end
  local reach = geometry.stats(snap.tool).reach or 3
  local gap = value.root.Position - snap.root.Position
  local radius = units.toWorld(reach)
  local inside = gap:Dot(gap) <= radius * radius
  if not rangeState or rangeState.id ~= value.id or rangeState.character ~= value.character or rangeState.owner ~= snap.character then
    rangeState = { id = value.id, character = value.character, owner = snap.character, sent = false }
  end
  sampleMotion(snap, value, rangeState)
  if inside then
    rangeState.sent = false
    return
  end
  -- One throw per range exit. An existing combat opponent already outside
  -- reach also qualifies; a change in wind cooldown never consumes the edge.
  if rangeState.sent or snap.now < retryAt or not chaseWeapon(snap) or not eligible(snap) then
    return
  end
  retryAt = snap.now + 0.35
  local route = plan(snap, value, false)
  if route then
    -- The retry timestamp guards failed planning, not this valid launch.
    retryAt = snap.now
    if Pearl.launch(snap, route) then
      shot.chosen, shot.automatic = value, true
      shot.equipDeadline = snap.now + 0.4
      advance(snap)
    end
  end
end
function Pearl.observe(snap)
  if snap.pearlObserved then
    return
  end
  snap.pearlObserved = true
  Pearl.trackRange(snap)
  if not shot then
    return
  end
  if shot.character ~= snap.character then
    if shot.pursuit then
      pursuit = nil
    end
    discard(snap, "ownership_changed")
    return
  end
  if shot.selection ~= nil and shot.selection ~= snap.selection then
    if shot.phase == "equip" then
      discard(snap, "ownership_changed")
      return
    end
    detachInput()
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
      -- Landing acknowledgement belongs to the projectile, not the held item.
      shot.landing.selection = nil
      actions.submit(shot.landing, snap, math.max(0.3, shot.requestAt + shot.plan.duration + 0.7 - snap.now))
    end
  end
  -- Observe landing while restoring as well: close pearls can arrive before equip replication.
  if shot.landing then
    local teleport = snap.character:GetAttribute("PearlTeleportAt")
    local arrived = type(teleport) == "number"
      and teleport ~= shot.teleport
      and teleport >= shot.serverRequestAt - 0.1
      and (not shot.projectileId or shot.projectileEnded == true)
    local result = actions.resolve(shot.landing, snap, arrived and true or nil)
    if result ~= nil then
      shot.arrived, shot.landed = result, true
    end
  end
  if shot.phase == "restore" then
    if restore(snap) then
      if shot.failed then
        if shot.pursuit then
          pursuit = nil
        end
        if shot.automatic then
          abandon(snap, shot.chosen)
        end
        discard(snap, "use_failed")
        retryAt = snap.now + 0.1
      else
        shot.phase = "flight"
      end
    elseif snap.now - shot.restoreAt >= 3 then
      if shot.pursuit then
        pursuit = nil
      end
      utils.recordError("mcpvp.pearl.restore", "Item anterior não confirmado")
      discard(snap, "restore_failed")
      retryAt = snap.now + 0.1
    end
  end
  if shot and shot.phase == "flight" and shot.landed then
    local arrived = shot.arrived
    if shot.pursuit and not arrived then
      pursuit = nil
    end
    if not arrived and shot.automatic then
      abandon(snap, shot.chosen)
    end
    discard(snap, arrived and "arrived" or "landing_timeout")
    retryAt = snap.now + (arrived and 0 or 0.1)
  end
end
function Pearl.projectile(action, id, kind, position, velocity, acceleration, resistance)
  if action == "ProjectileEnd" then
    if shot and shot.projectileId == id then
      shot.projectileEnded = true
    end
    return
  end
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
  shot.calibrated, shot.projectileId = true, id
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
  if scene.inWeb(floor.Position + units.offset(0, 1.25 + 3 / 64, 0)) then
    return nil
  end
  local direction, duration = ballistics.solve(
    origin,
    landing,
    speed,
    gravity,
    ray,
    tuning.pearlMaxFlight,
    drag,
    units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance,
    geometry.inWeb(snap) and snap.root.Position or nil
  )
  return direction
      and geometry.pearlSafe(snap, units.toWorld(landing))
      and { direction = direction, duration = duration, landing = landing, origin = origin, hop = true }
    or nil
end
plan = function(snap, value, pursuing)
  if pursuing then
    return navigator.plan(snap, value, { speed = speed, gravity = gravity, drag = drag, inheritance = inheritance })
  end
  if scene.inWeb(value.root.Position) then
    return nil
  end
  local origin, own = units.toBlocks(snap.eye), units.toBlocks(snap.root.Position)
  local body = units.toBlocks(value.root.Position)
  local separation = body - origin
  if separation.Magnitude < 0.01 then
    return nil
  end
  local weapon = shot and shot.previous or snap.tool
  local reach = geometry.stats(weapon).reach or 3
  local margin = 0.5
  local usableReach = reach - margin
  if usableReach <= 0 then
    return nil
  end
  local maxFlight = tuning.pearlMaxFlight
  local velocity = units.toBlocks(value.root.AssemblyLinearVelocity) * FLAT
  local state = rangeState
  local consistent = state
    and state.id == value.id
    and (state.stable or 0) >= 2
    and snap.now - state.sampleAt <= 0.2
    and (velocity - state.reported).Magnitude <= math.max(1, velocity.Magnitude * 0.35)
  local alternate = consistent and state.observed or Vector3.zero
  local forecast = (velocity + alternate) * 0.5
  local inherited = units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance
  local latency = math.clamp(measuredLatency or 0.05, 0, 0.2)
  local flat = separation * FLAT
  local away = flat.Magnitude > 0.001 and forecast:Dot(flat.Unit) or 0
  local travel = math.clamp(separation.Magnitude / math.max(speed * 0.25, speed - away), 0.05, maxFlight)
  local ray = params(snap)
  local ahead = consistent and away > 0.5 and forecast.Magnitude > 0.5 and forecast.Unit * math.min(0.6, usableReach * 0.25) or Vector3.zero
  -- Evaluate a small uncertainty envelope, not the opponent's body. Both
  -- motion estimates must still be inside weapon reach at actual impact.
  for attempt = 1, 3 do
    local predicted = body + forecast * (travel + latency)
    local destination = predicted + (attempt == 1 and ahead or Vector3.zero)
    local floor = workspace:Raycast(units.toWorld(destination + Vector3.new(0, 0.5, 0)), units.offset(0, -5, 0), ray)
    if floor and floor.Normal.Y >= 0.65 then
      local direction, duration, landing = ballistics.solve(origin, units.toBlocks(floor.Position), speed, gravity, ray, maxFlight, drag, inherited)
      if direction and landing and duration <= maxFlight then
        local landingRoot = landing + Vector3.new(0, 1.25 + 3 / 64, 0)
        local fast = body + velocity * (duration + latency)
        local slow = body + alternate * (duration + latency)
        local first, second = landingRoot - fast, landingRoot - slow
        local limit = usableReach * usableReach
        local expected = (fast + slow) * 0.5
        if
          (landingRoot - own).Magnitude >= 1
          and first:Dot(first) <= limit
          and second:Dot(second) <= limit
          and geometry.reachableFrom(snap, value, weapon, units.toWorld(landing), units.toWorld(expected))
        then
          return { direction = direction, origin = origin, duration = duration, landing = landing, floor = true }
        end
        travel = duration
      end
    end
    -- A centered fallback may succeed when the forward point is obstructed.
    if attempt == 2 and ahead.Magnitude == 0 and not consistent then
      break
    end
  end
  return nil
end
eligible = function(snap)
  local tool = native.find(snap, "Pearl", true)
  return tool ~= nil and native.canUse(snap, tool)
end
local function reject(snap, reason)
  if shot and shot.pursuit then
    pursuit = nil
  end
  local automatic = shot and shot.automatic
  restore(snap)
  discard(snap, reason)
  if automatic then
    retryAt = snap.now + 0.35
  end
end
advance = function(snap)
  if shot and shot.escape and native.hasTotem(snap) then
    Pearl.cancelEscape(snap)
    return
  end
  if not shot or shot.phase ~= "equip" then
    return
  end
  if shot.automatic and (geometry.gliding(snap) or geometry.inWeb(snap)) then
    reject(snap, "automatic_unavailable")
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
    if shot.automatic and (not utils.getConfigValue("MCAutoPearl") or not eligible(snap)) then
      reject(snap, "opportunity_lost")
      return
    end
    if not shot.automatic and shot.planAt ~= snap.now then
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
  if not eligible(snap) then
    reject(snap, "use_unavailable")
    return
  end
  if not native.equip(snap, shot.tool) then
    return
  end
  if shot.automatic and shot.planAt ~= snap.now then
    local value = target.current(snap)
    local fresh = value and plan(snap, value, false)
    if not fresh then
      reject(snap, "landing_unverified")
      return
    end
    shot.plan, shot.planAt = fresh, snap.now
  elseif shot.manual then
    shot.plan.direction, shot.plan.origin = manualDirection(snap), units.toBlocks(snap.eye)
  end
  -- Automatic plans have already validated the complete arc and landing
  -- on this snapshot. Do not simulate the same trajectory twice.
  local checked = shot.automatic and shot.plan
    or ballistics.trace(
      units.toBlocks(snap.eye),
      shot.plan.direction,
      speed,
      gravity,
      drag,
      units.toBlocks(snap.root.AssemblyLinearVelocity) * inheritance,
      params(snap),
      tuning.pearlMaxFlight,
      shot.webEscape and snap.root.Position or nil
    )
  if not checked or shot.webEscape and (not checked.floor or not checked.landing or not geometry.pearlSafe(snap, units.toWorld(checked.landing))) then
    reject(snap, "unsafe_web_path")
    return
  end
  if shot.automatic and (not checked.floor or not checked.landing) then
    reject(snap, "landing_unverified")
    return
  end
  shot.requestVelocity = units.toBlocks(snap.root.AssemblyLinearVelocity)
  shot.teleport, shot.serverRequestAt = snap.character:GetAttribute("PearlTeleportAt"), workspace:GetServerTimeNow()
  if native.beginUse(snap, shot, shot.plan.direction) then
    shot.phase = "confirm"
    if shot.automatic and rangeState and rangeState.id == shot.chosen.id then
      rangeState.sent = true
    end
    if shot.chosen then
      target.beginTransit(snap, shot.chosen, snap.now + shot.plan.duration + 1)
    end
  else
    reject(snap, "use_unavailable")
  end
end
function Pearl.launch(snap, route, escaping)
  if escaping and (native.hasTotem(snap) or not target.initiated(snap)) then
    return false
  end
  if shot and shot.phase ~= "flight" or not route or snap.now < retryAt or not eligible(snap) then
    return false
  end
  if shot then
    discard(snap, "new_throw")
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
function Pearl.throw(snap, deadline)
  if shot and shot.phase ~= "flight" then
    return false
  end
  local route = { direction = manualDirection(snap), origin = units.toBlocks(snap.eye), duration = 6 }
  if not Pearl.launch(snap, route) then
    return false
  end
  shot.manual = true
  shot.equipDeadline = deadline or snap.now + 0.4
  advance(snap)
  return true
end
function Pearl.advance(snap) advance(snap) end
function Pearl.aim(snap, dt)
  return false -- native Use receives the direction; neither auto pearl nor pursuit rotates the camera
end
local function leaveWeb(snap)
  if not geometry.inWeb(snap) then
    webSearch = nil
    return false
  end
  if geometry.gliding(snap) or not geometry.melee(snap.tool) or not utils.getConfigValue("MCAutoPearl") then
    return false
  end
  pursuit, rangeState = nil, nil
  if snap.now < webPlanAt or not eligible(snap) then
    return false
  end
  local own = units.toBlocks(snap.root.Position)
  if not webSearch or webSearch.character ~= snap.character or (own - webSearch.origin).Magnitude > 0.5 then
    webSearch = { character = snap.character, origin = own, index = 0 }
  end
  -- Bound failed searches as well as successful throws; an enclosed web never runs 40 solvers in one frame.
  webPlanAt = snap.now + 0.05
  local radii = { 2, 3, 4, 6, 8 }
  for _ = 1, 4 do
    local index = webSearch.index
    local radius, angle = radii[math.floor(index / 8) + 1], (index % 8) * math.pi / 4
    webSearch.index = index + 1
    local route = Pearl.route(snap, own + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius), true)
    if route and Pearl.launch(snap, route) then
      shot.webEscape = true
      webSearch = nil
      advance(snap)
      return true
    end
    if webSearch.index >= 40 then
      webSearch, webPlanAt = nil, snap.now + 0.35
      break
    end
  end
  return false
end
function Pearl.prepare(snap)
  Pearl.observe(snap)
  if shot then
    advance(snap)
    return
  end
  if leaveWeb(snap) then
    return
  end
  if pursuit then
    if pursuit.character ~= snap.character or pursuit.selection ~= snap.selection or snap.now > pursuit.deadline then
      pursuit = nil
      return
    end
    if not native.find(snap, "Pearl", true) then
      pursuit = nil
      return
    end
    if snap.now < retryAt or not eligible(snap) then
      pursuit = nil
      return
    end
    local value = target.recent(snap)
    if not value or value.character ~= pursuit.value.character then
      pursuit = nil
      return
    end
    local weapon = native.weapon(snap, value) or pursuit.weapon or snap.tool
    if geometry.direction(snap, value, weapon) then
      target.arrived(snap, value)
      pursuit = nil
      return
    end
    local route = plan(snap, value, true)
    if not route then
      pursuit = nil
      return
    end
    if Pearl.launch(snap, route) then
      shot.chosen, shot.pursuit = value, true
      shot.equipDeadline = pursuit.deadline
      -- One press owns one shot, including its confirmation and flight.
      pursuit = nil
      advance(snap)
    end
    return
  end
end
function Pearl.pursuing() return pursuit ~= nil end
function Pearl.pursue(snap, deadline)
  local value = target.recent(snap)
  if not value or pursuit or shot and shot.phase ~= "flight" or snap.now < retryAt or not eligible(snap) then
    return false
  end
  if shot then
    discard(snap, "new_pursuit")
  end
  rangeState, retryAt = nil, 0
  target.pursue(snap, value)
  pursuit = {
    value = value,
    character = snap.character,
    selection = snap.selection,
    weapon = native.weapon(snap, value) or snap.tool,
    deadline = deadline or snap.now + 0.4,
  }
  Pearl.prepare(snap)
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
    "releaseInput",
    "cancelEscape",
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
    Actions = "mcpaction",
    World = "mcpworld",
    Navigator = "mcppursuit",
  },
  requiresMethods = {
    Navigator = { "plan" },
    World = { "ray", "inWeb" },
    Actions = { "create", "submit", "resolve", "cancel" },
    Native = { "snapshot", "find", "weapon", "restore", "equip", "canUse", "beginUse", "useState", "blocked", "manualItem", "hasTotem" },
    Geometry = { "inWeb", "gliding", "direction", "pearlSafe", "melee", "swordMode", "point", "visible", "windCharge", "stats", "reachableFrom" },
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
    Ballistics = { "solve", "trace" },
    Utils = { "getConfigValue", "recordError" },
  },
  requiresData = { Options = { "tuning" } },
}
return Pearl
