-- [[ mcprocket ]]
--!optimize 2
-- One owner for armor, native jump edges, confirmed rocket boosts and pinned mace hits.
local Rocket = {}
local native, inventory, geometry, mace, plan, actions, units
local session, lastReason
local FLAT = Vector3.new(1, 0, 1)
local CLIMB_HEIGHT, MIN_DIVE_HEIGHT, ALIGN_RADIUS = 8, 6, 1.35
function Rocket.setup(deps)
  native, inventory, geometry, mace, plan, actions, units = deps.Native, deps.Inventory, deps.Geometry, deps.Mace, deps.Plan, deps.Actions, deps.Units
  return true
end
local function phase(name, now)
  session.phase, session.phaseAt = name, now
end
local function gliding(snap) return snap.player:GetAttribute("LocalGliding") == true or snap.character:GetAttribute("Gliding") == true end
local function latency(snap) return math.clamp(snap.player:GetNetworkPing() + 0.06, 0.08, 0.5) end
local function weapon(snap)
  if snap.tool and geometry.stats(snap.tool).type == "mace" then
    return snap.tool
  end
  local fallback
  for slot = 1, 9 do
    local tool = (inventory.slots() or {})[slot]
    if tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 and geometry.stats(tool).type == "mace" then
      if geometry.maceKind(tool) == "wind" then
        return tool
      end
      fallback = fallback or tool
    end
  end
  return fallback
end
function Rocket.busy() return session ~= nil end
function Rocket.state()
  return {
    phase = session and session.phase or "idle",
    target = session and session.chosen and session.chosen.player.Name,
    misses = session and session.misses or 0,
    hits = session and session.hits or 0,
    reason = lastReason,
  }
end
function Rocket.reset(manual, reason)
  if not native then
    session = nil
    return
  end
  local current = session
  session, lastReason = nil, reason or lastReason
  native.flightJump(nil, false)
  native.releaseSteer()
  if current then
    if current.shot then
      actions.cancel(current.shot, os.clock(), "rocket_stopped")
    end
    if current.humanoid and current.humanoid.Parent and current.moving then
      current.humanoid:Move(Vector3.zero, false)
    end
    if current.swap then
      actions.cancel(current.swap, os.clock(), "rocket_stopped")
    end
    mace.reset(manual)
    if not manual then
      local snap = native.snapshot()
      if snap and current.character == snap.character and current.selection == snap.selection then
        native.restore(snap, current.previous, true, current.selection)
      end
    end
  end
end
function Rocket.teardown()
  Rocket.reset(true)
  plan.reset()
end
function Rocket.observe(snap)
  if not session then
    plan.observe(snap)
  end
end
function Rocket.start(snap)
  if session then
    Rocket.reset(false, "restarted")
  end
  if inventory.manual() or inventory.pending() or native.blocked(snap) then
    return false, "Aguarde o item ou inventário atual terminar."
  end
  local tool = weapon(snap)
  if not tool then
    return false, "Coloque uma mace na barra rápida."
  end
  if not native.find(snap, "FireworkRocket", true) then
    return false, "Coloque foguetes na barra rápida."
  end
  if snap.character:GetAttribute("ArmorChest") ~= "Elytra" and not native.find(snap, "SwapElytra", true) then
    return false, "Coloque o item de trocar para elytra na barra rápida."
  end
  mace.reset()
  local forward = snap.camera.CFrame.LookVector * FLAT
  forward = forward.Magnitude > 0.01 and forward.Unit or Vector3.new(0, 0, -1)
  lastReason = nil
  session = {
    character = snap.character,
    humanoid = snap.humanoid,
    selection = snap.selection,
    previous = snap.tool,
    tool = tool,
    phase = "acquire",
    phaseAt = snap.now,
    at = snap.now,
    initialAir = not geometry.grounded(snap),
    direction = (forward + Vector3.new(0, 0.6, 0)).Unit,
    hits = 0,
    misses = 0,
    failures = {},
    nextScan = 0,
  }
  -- Starting in the air preserves current height and heading while selecting a target.
  if session.initialAir then
    session.direction = snap.camera.CFrame.LookVector
  end
  return true
end
local function releaseMove()
  if session and session.moving and session.humanoid.Parent then
    session.humanoid:Move(Vector3.zero, false)
    session.moving = false
  end
end
local function fail(snap, reason)
  releaseMove()
  native.flightJump(nil, false)
  if session.swap then
    actions.cancel(session.swap, snap.now, "pass_failed")
    session.swap = nil
  end
  mace.reset()
  if session.shot then
    actions.cancel(session.shot, snap.now, reason)
    session.shot = nil
  end
  local character = session.chosen and session.chosen.character
  if character then
    session.failures[character] = (session.failures[character] or 0) + 1
    session.misses = session.failures[character]
  end
  if session.misses >= 3 then
    Rocket.reset(false, "three_misses")
    return
  end
  session.result, session.route, session.blockedAt, session.attackOp, session.feedbackEvent = nil, nil, nil, nil, nil
  session.flightPoint, session.flightPointAt, session.flightLeg = nil, nil, nil
  session.diving = false
  session.nextScan = 0
  phase("acquire", snap.now)
  lastReason = reason
end
local function aim(snap, point)
  local delta = point - snap.eye
  if delta.Magnitude > 0.01 then
    session.direction = delta.Unit
    native.steer(snap, session.direction, false)
  end
end
local function steerFlight(snap)
  local route = session.route
  if not route then
    return
  end
  local position, velocity = snap.root.Position, snap.root.AssemblyLinearVelocity
  local targetVelocity = route.value.root.AssemblyLinearVelocity
  local dt = math.clamp(snap.now - (session.flightPointAt or snap.now), 0, 0.1)
  session.flightPointAt = snap.now
  -- Filter the moving intercept, not the camera input; do not switch targets mid-pass.
  session.flightPoint = session.flightPoint and session.flightPoint:Lerp(route.point, 1 - math.exp(-18 * dt)) or route.point
  local point = session.flightPoint
  local flat = (point - position) * FLAT
  local distance = flat.Magnitude
  local height = position.Y - route.value.root.Position.Y
  local relativeVelocity = (velocity - targetVelocity) * FLAT
  local lead = math.clamp(latency(snap) + 0.06, 0.12, 0.35)
  local projected = flat - relativeVelocity * lead
  local aligned = distance <= units.toWorld(ALIGN_RADIUS) and projected.Magnitude <= units.toWorld(ALIGN_RADIUS)
  if not session.diving and height >= units.toWorld(MIN_DIVE_HEIGHT) and aligned then
    session.diving = true
  end
  -- Once diving, keep the phase locked. A missed descent is a failed pass, not an instant climb.
  local leg = session.diving and "dive" or height >= units.toWorld(MIN_DIVE_HEIGHT) and "align" or "climb"
  local direction
  if session.diving then
    local correction = projected
    local down = math.max(units.toWorld(3), height - units.toWorld(0.7))
    -- Maintain a steep approach even if the target moves; never chase it horizontally on the dive.
    local limit = down * 0.24
    if correction.Magnitude > limit then
      correction = correction.Unit * limit
    end
    direction = correction + Vector3.new(0, -down, 0)
    session.aimPoint = point + units.offset(0, 0.7, 0)
  else
    local cruiseY = math.max(route.waypoint.Y, route.value.root.Position.Y + units.toWorld(CLIMB_HEIGHT))
    local rise = cruiseY - position.Y
    local correction = projected
    local horizontalLimit = leg == "climb" and math.max(units.toWorld(0.25), math.max(rise, units.toWorld(2)) * 0.65)
      or units.toWorld(5)
    if correction.Magnitude > horizontalLimit then
      correction = correction.Unit * horizontalLimit
    end
    local vertical = leg == "climb" and math.max(units.toWorld(2), rise) or math.clamp(rise, -units.toWorld(0.5), units.toWorld(2))
    direction = correction + Vector3.new(0, vertical, 0)
    session.aimPoint = Vector3.new(point.X, cruiseY, point.Z)
    if not plan.clear(snap, position, position + direction) then
      direction = route.waypoint - position
    end
  end
  if session.flightLeg ~= leg then
    session.flightLeg, session.progressAt = leg, snap.now
    session.bestDistance = units.distance(position, session.aimPoint)
  end
  if direction.Magnitude > 0.01 then
    -- A tiny horizontal component keeps yaw stable when looking almost straight up/down.
    local horizontal = direction * FLAT
    if horizontal.Magnitude < math.abs(direction.Y) * 0.035 then
      local heading = session.direction * FLAT
      heading = heading.Magnitude > 0.001 and heading.Unit or Vector3.new(0, 0, -1)
      direction = heading * (math.abs(direction.Y) * 0.035) + Vector3.new(0, direction.Y, 0)
    end
    session.direction = direction.Unit
    native.steer(snap, session.direction, false)
  end
end
-- The kit supplies hotbar Use items that alternate SwapElytra/SwapChestplate.
-- Do not search for or remotely equip a separate armor Tool from the inventory.
local function swapArmor(snap, wings)
  local function matches()
    local chest = snap.character:GetAttribute("ArmorChest")
    return wings and chest == "Elytra" or not wings and chest ~= nil and chest ~= "Elytra" and chest ~= 0 and chest ~= ""
  end
  local operation = session.swap
  if operation then
    local result = native.useState(snap, operation)
    if result == nil then
      return nil
    end
    session.swap = nil
    if not result then
      return false
    end
    return matches()
  end
  if matches() then
    return true
  end
  local tool = native.find(snap, wings and "SwapElytra" or "SwapChestplate", true)
  if not tool then
    return false
  end
  if not native.equip(snap, tool) then
    return nil
  end
  operation = actions.create(snap, "armor_swap", {
    tool = tool,
    wings = wings,
    timeout = 0.8 + latency(snap),
  })
  if not native.beginUse(snap, operation, session.direction) then
    return nil
  end
  session.swap = operation
  return nil
end
local function startShot(snap)
  local tool = native.find(snap, "FireworkRocket", true)
  if not tool then
    Rocket.reset(false, "no_rockets")
    return false
  end
  if not native.equip(snap, tool) then
    return false
  end
  if not session.shot then
    session.shot =
      actions.create(snap, "rocket", { tool = tool, boostBefore = snap.character:GetAttribute("RocketBoostSerial"), timeout = 0.7 + latency(snap) })
  end
  local shot = session.shot
  if shot.status == "prepared" and not native.beginUse(snap, shot, session.direction) then
    return false
  end
  local result = native.useState(snap, shot)
  if result == nil then
    return false
  end
  session.shot = nil
  if not result then
    fail(snap, "boost_unconfirmed")
    return false
  end
  session.nextBoost = snap.now + 0.4
  return true
end
function Rocket.feedback(snap, blocked, value, operation)
  if
    not session
    or not snap
    or session.character ~= snap.character
    or not session.chosen
    or not value
    or value.character ~= session.chosen.character
    or (session.phase ~= "feedback" and session.phase ~= "strike")
  then
    return false
  end
  if not operation then
    return false
  end
  if session.attackOp then
    if operation ~= session.attackOp then
      return false
    end
    session.result = not blocked
  elseif session.attemptAt and operation.requestAt >= session.attemptAt then
    session.feedbackEvent = { operation = operation, result = not blocked }
  else
    return false
  end
  return true
end
function Rocket.strike(snap)
  if not session or session.phase ~= "strike" or native.blocked(snap) or gliding(snap) then
    return
  end
  if not native.equip(snap, session.tool) then
    return
  end
  -- Keep the short dive needed for an actual smash/Wind Burst, rather than a normal hit.
  if (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) < units.toWorld(1.5) then
    return
  end
  if not plan.contact(snap, session.chosen) then
    return
  end
  mace.pin(session.chosen)
  if not mace.prepare(snap) then
    return
  end
  -- Register the wait before dispatch so synchronous feedback cannot be lost.
  session.attemptAt = snap.now
  phase("feedback", snap.now)
  local sent, operation = mace.strike(snap)
  if sent then
    session.attackOp = operation
    local event = session.feedbackEvent
    if event and event.operation == operation then
      session.result = event.result
    end
    session.feedbackEvent = nil
    session.feedbackUntil = snap.now + 0.45 + latency(snap)
  elseif session and session.result == nil then
    session.attemptAt, session.feedbackEvent = nil, nil
    phase("strike", snap.now)
  end
end
function Rocket.render(snap, dt)
  if not session or session.character ~= snap.character then
    return false
  end
  if session.direction then
    native.steer(snap, session.direction, true, dt)
  end
  return true
end
function Rocket.step(snap)
  if not session then
    return false
  end
  if session.character ~= snap.character or session.selection ~= snap.selection or inventory.manual() then
    Rocket.reset(true, "manual_override")
    return false
  end
  if
    snap.humanoid.Sit
    or snap.humanoid.PlatformStand
    or snap.character:GetAttribute("LocalInWater") == true
    or snap.character:GetAttribute("InWater") == true
    or snap.character:GetAttribute("InLava") == true
  then
    Rocket.reset(false, "movement_unavailable")
    return false
  end
  if
    session.chosen
    and (session.chosen.player.Character ~= session.chosen.character or not session.chosen.root.Parent or session.chosen.humanoid.Health <= 0)
  then
    if session.shot then
      actions.cancel(session.shot, snap.now, "target_gone")
    end
    releaseMove()
    if session.swap then
      actions.cancel(session.swap, snap.now, "target_gone")
      session.swap = nil
    end
    native.flightJump(nil, false)
    mace.reset()
    session.chosen, session.route, session.result, session.shot, session.attackOp = nil, nil, nil, nil, nil
    session.nextScan = 0
    phase("acquire", snap.now)
  end
  inventory.step(snap)
  native.attackPending(snap)
  if session.direction then
    native.steer(snap, session.direction, false)
  end
  local current, elapsed = session.phase, snap.now - session.phaseAt
  if current == "acquire" then
    if not native.equip(snap, session.tool) then
      Rocket.reset(false, "mace_unavailable")
      return false
    end
    if snap.now >= session.nextScan then
      session.nextScan = snap.now + 0.1
      local route = plan.refresh(snap, session.chosen)
      if not route then
        -- Do not switch just because another player's score improved during a combo.
        session.blockedAt = session.blockedAt or snap.now
        if not session.chosen or snap.now - session.blockedAt >= 0.25 then
          route = plan.choose(snap)
        end
      end
      if route then
        session.chosen, session.route, session.blockedAt = route.value, route, nil
        session.misses = session.failures[route.value.character] or 0
        if session.misses >= 3 then
          Rocket.reset(false, "three_misses")
          return false
        end
        session.passAt, session.progressAt, session.bestDistance = snap.now, snap.now, route.value.distance
        session.flightUntil = snap.now + math.max(3.0, route.value.distance / 24 * 1.8 + 2)
        session.flightStarted, session.flightLeg, session.diving = nil, nil, false
        session.flightPoint, session.flightPointAt = nil, nil
        if route.direct and plan.drop(snap, route, latency(snap)) and not geometry.grounded(snap) then
          phase("drop", snap.now)
        else
          steerFlight(snap)
          phase("wings", snap.now)
        end
      elseif elapsed > 1.2 then
        Rocket.reset(false, "no_visible_route")
      end
    end
  elseif current == "wings" then
    local ready = swapArmor(snap, true)
    if ready == true and not inventory.pending() and inventory.close() then
      native.flightJump(nil, false)
      phase(gliding(snap) and "boost" or "release_jump", snap.now)
    elseif ready == false or elapsed > 3 then
      Rocket.reset(false, "elytra_unavailable")
    end
  elseif current == "release_jump" then
    if elapsed >= 0.055 then
      phase(geometry.grounded(snap) and "takeoff" or "deploy", snap.now)
    end
  elseif current == "takeoff" then
    native.flightJump(snap, true)
    if not geometry.grounded(snap) and snap.root.AssemblyLinearVelocity.Y > 0 then
      native.flightJump(nil, false)
      phase("jump_gap", snap.now)
    elseif elapsed > 0.7 then
      fail(snap, "takeoff_failed")
    end
  elseif current == "jump_gap" then
    if elapsed >= 0.055 then
      phase("deploy", snap.now)
    end
  elseif current == "deploy" then
    native.flightJump(snap, true)
    if gliding(snap) then
      native.flightJump(nil, false)
      phase("boost", snap.now)
    elseif elapsed > 0.7 then
      native.flightJump(nil, false)
      fail(snap, "glide_unconfirmed")
    end
  elseif current == "boost" then
    steerFlight(snap)
    if not gliding(snap) then
      if elapsed > 0.15 then
        fail(snap, "glide_lost")
      end
    elseif not session.shot and session.diving and session.route and plan.drop(snap, session.route, latency(snap)) then
      native.flightJump(nil, false)
      phase("drop", snap.now)
    elseif startShot(snap) and session then
      native.equip(snap, session.tool)
      if not session.flightStarted then
        session.flightStarted, session.progressAt = snap.now, snap.now
        session.flightUntil = snap.now + math.max(3.0, session.chosen.distance / 24 * 1.8 + 2)
        session.bestDistance = units.distance(snap.root.Position, session.aimPoint or session.route.waypoint)
      end
      phase("flight", snap.now)
    elseif session and session.phase == "boost" and elapsed > 1.4 then
      fail(snap, "rocket_timeout")
    end
  elseif current == "flight" then
    if snap.now >= session.nextScan then
      session.nextScan = snap.now + 0.08
      local route = plan.refresh(snap, session.chosen)
      if route then
        session.route, session.blockedAt = route, nil
      else
        session.blockedAt = session.blockedAt or snap.now
      end
    end
    if session.blockedAt then
      local away = -snap.root.AssemblyLinearVelocity * FLAT
      away = away.Magnitude > 0.01 and away.Unit or Vector3.zero
      session.direction = (away + Vector3.new(0, 1, 0)).Unit
      native.steer(snap, session.direction, false)
      if snap.now - session.blockedAt > 0.2 then
        fail(snap, "route_obstructed")
      end
      return true
    end
    steerFlight(snap)
    native.equip(snap, session.tool)
    if session.diving and plan.drop(snap, session.route, latency(snap)) then
      native.flightJump(nil, false)
      phase("drop", snap.now)
    elseif snap.now >= session.flightUntil then
      fail(snap, "intercept_timeout")
    elseif geometry.grounded(snap) or not gliding(snap) then
      fail(snap, "flight_lost")
    else
      local distance = units.distance(snap.root.Position, session.aimPoint or session.route.waypoint)
      if distance < session.bestDistance - 0.4 then
        session.bestDistance, session.progressAt = distance, snap.now
      end
      if not session.diving and session.flightLeg == "climb" and snap.now >= (session.nextBoost or math.huge)
        and snap.root.AssemblyLinearVelocity.Y < units.toWorld(3) and snap.now - session.progressAt > 0.35 then
        phase("boost", snap.now)
      elseif session.diving and snap.root.Position.Y < session.chosen.root.Position.Y + units.toWorld(2.8) then
        fail(snap, "dive_misaligned")
      elseif snap.now - session.progressAt > 1.0 then
        fail(snap, "no_progress")
      end
    end
  elseif current == "drop" then
    aim(snap, plan.predict(snap, session.chosen))
    local ready = swapArmor(snap, false)
    if ready == true and not inventory.pending() and not gliding(snap) and inventory.close() and native.equip(snap, session.tool) then
      session.strikeAt = snap.now
      session.strikeUntil = snap.now + math.max(0.8, (session.route.impactAfter or 0) + 0.2)
      phase("strike", snap.now)
      Rocket.strike(snap)
    elseif ready == false or elapsed > 1.2 + latency(snap) then
      fail(snap, "drop_failed")
    end
  elseif current == "strike" then
    aim(snap, plan.predict(snap, session.chosen))
    local delta = (session.chosen.root.Position - snap.root.Position) * FLAT
    if delta.Magnitude > units.toWorld(0.25) then
      session.moving = true
      snap.humanoid:Move(delta.Unit * math.min(0.65, delta.Magnitude / units.toWorld(1.5)), false)
    else
      releaseMove()
    end
    Rocket.strike(snap)
    if
      session
      and session.phase == "strike"
      and (geometry.grounded(snap) or snap.now >= session.strikeUntil or snap.root.Position.Y < session.chosen.root.Position.Y - units.toWorld(3))
    then
      fail(snap, "missed_contact")
    end
  elseif current == "feedback" then
    if session.result == true then
      releaseMove()
      session.hits += 1
      session.bounceY, session.bounceAt = snap.root.Position.Y, snap.now
      mace.reset()
      phase("rebound", snap.now)
    elseif session.result == false or snap.now >= (session.feedbackUntil or snap.now + 1) then
      fail(snap, session.result == false and "hit_rejected" or "hit_unconfirmed")
    end
  elseif current == "rebound" then
    if
      plan.lift(snap, session.chosen)
      or geometry.grounded(snap)
      or elapsed >= 0.06 and snap.root.AssemblyLinearVelocity.Y > 0
      or elapsed >= 0.08 and snap.root.AssemblyLinearVelocity.Y <= 0
    then
      session.result, session.nextScan, session.attackOp = nil, 0, nil
      phase("acquire", snap.now)
    end
  end
  return session ~= nil
end
Rocket.__contract = {
  provides = { "setup", "teardown", "reset", "busy", "state", "observe", "start", "step", "strike", "render", "feedback" },
  requires = {
    Native = "mcpnative",
    Inventory = "mcpinventory",
    Geometry = "mcpgeometry",
    Mace = "mcpmace",
    Plan = "mcprocketplan",
    Actions = "mcpaction",
    Units = "mcpunits",
  },
  requiresMethods = {
    Native = { "find", "blocked", "equip", "snapshot", "restore", "steer", "releaseSteer", "flightJump", "beginUse", "useState", "attackPending" },
    Inventory = { "manual", "pending", "slots", "step", "close" },
    Geometry = { "stats", "maceKind", "grounded" },
    Mace = { "reset", "pin", "prepare", "strike", "renderAim" },
    Plan = { "reset", "observe", "choose", "refresh", "predict", "clear", "lift", "contact", "drop" },
    Actions = { "create", "cancel" },
    Units = { "toWorld", "offset", "distance" },
  },
}
return Rocket
