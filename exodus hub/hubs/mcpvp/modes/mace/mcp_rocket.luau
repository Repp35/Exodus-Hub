-- [[ mcprocket ]]
--!optimize 2
-- One owner for armor, native jump edges, confirmed rocket boosts and pinned mace hits.
local Rocket = {}
local native, inventory, geometry, mace, plan, actions, units
local session, lastReason
local FLAT = Vector3.new(1, 0, 1)
local CLIMB_HEIGHT, REBOUND_HEIGHT, MAX_TARGET_DISTANCE = 20, 4.5, 32
local CHEST_FALL_RESERVE = 7
local MIN_OBSERVED_ASCENT = 12
function Rocket.setup(deps)
  native, inventory, geometry, mace, plan, actions, units = deps.Native, deps.Inventory, deps.Geometry, deps.Mace, deps.Plan, deps.Actions, deps.Units
  return true
end
local function phase(name, now)
  session.phase, session.phaseAt = name, now
end
-- VoxelAirMovement owns LocalGliding and clears it immediately when flight ends.
local function gliding(snap) return snap.player:GetAttribute("LocalGliding") == true end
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
    heading = forward,
    direction = nil,
    hits = 0,
    misses = 0,
    failures = {},
    nextScan = 0,
  }
  return true
end
local function clearPass(snap, reason)
  native.flightJump(nil, false)
  if session.swap then
    actions.cancel(session.swap, snap.now, reason)
    session.swap = nil
  end
  if session.shot then
    actions.cancel(session.shot, snap.now, reason)
    session.shot = nil
  end
  mace.reset()
  session.result, session.attackOp, session.feedbackEvent, session.attemptAt = nil, nil, nil, nil
end
local function fail(snap, reason)
  clearPass(snap, reason)
  local character = session.chosen and session.chosen.character
  if character then
    session.failures[character] = (session.failures[character] or 0) + 1
    session.misses = session.failures[character]
  end
  lastReason = reason
  if session.misses >= 3 then
    Rocket.reset(false, "three_misses")
    return
  end
  -- End this attempt; never steer a missed pass back toward the opponent.
  phase("recover", snap.now)
end
local function horizontalDistance(snap)
  return units.distance(snap.root.Position * FLAT, session.chosen.root.Position * FLAT)
end
local function height(snap)
  return (snap.root.Position.Y - session.chosen.root.Position.Y) / units.toWorld(1)
end
local function lockDirection(snap, direction)
  -- Directions are chosen only with chestplate equipped, before deploying wings.
  if snap.character:GetAttribute("ArmorChest") == "Elytra" or gliding(snap) or direction.Magnitude < 0.01 then
    return false
  end
  local horizontal = direction * FLAT
  if horizontal.Magnitude < math.abs(direction.Y) * 0.015 then
    direction = session.heading * (math.abs(direction.Y) * 0.015) + Vector3.new(0, direction.Y, 0)
  end
  session.direction = direction.Unit
  session.aimReady = false
  native.steer(snap, session.direction, false)
  return true
end
local function cameraReady(snap, elapsed)
  return session.direction and session.aimReady == true
end
-- VoxelAirMovement: 0.05 s steps, repeated rocket acceleration, then chestplate drag.
local function ascentPeak(snap)
  local y, vy = snap.root.Position.Y, math.max(0, snap.root.AssemblyLinearVelocity.Y)
  local delay = math.clamp(latency(snap) + 0.06, 0.10, 0.45)
  local scale = units.toWorld(1) / 3.2
  local boostTicks = math.max(0, (session.rocketTicks or 0) - math.floor((snap.now - (session.rocketAt or snap.now)) / 0.05))
  for index = 1, math.ceil(delay / 0.05) do
    if index <= boostTicks then
      vy += 6.4 * scale + (96 * scale - vy) * 0.5
    end
    vy = (vy - 5.12 * scale) * 0.98
    y += math.max(0, vy) * 0.05
  end
  for _ = 1, 50 do
    if vy <= 0 then break end
    y += vy * 0.05
    vy = (vy - 5.12 * scale) * 0.98
  end
  return y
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
  session.rocketAt = snap.now
  session.rocketTicks = math.clamp(tonumber(snap.character:GetAttribute("RocketBoostTicks")) or 0, 0, 40)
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
  if not session or session.phase ~= "strike" or native.blocked(snap) or gliding(snap)
    or snap.character:GetAttribute("ArmorChest") == "Elytra" then
    return
  end
  -- Native mobile auto-mace also runs during falls. Equip only at valid contact.
  if (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) < units.toWorld(1.75) then
    return
  end
  if not plan.contact(snap, session.chosen, session.tool) or not native.equip(snap, session.tool) then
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
  if sent or operation then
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
function Rocket.render(snap, dt, late)
  if not session or session.character ~= snap.character then
    return false
  end
  if session.direction then
    if late then
      -- Native front-view render writes at Camera + 2. Preserve the SAME flight direction.
      native.steer(snap, session.direction, false)
    elseif session.phase == "aim_locked" and snap.character:GetAttribute("ArmorChest") ~= "Elytra" and not gliding(snap) then
      native.steer(snap, session.direction, true, dt)
      session.aimReady = snap.camera.CFrame.LookVector:Dot(session.direction) >= 0.9998
    end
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
  if session.chosen and session.leg ~= "climb" and
    (session.chosen.player.Character ~= session.chosen.character or not session.chosen.root.Parent
      or session.chosen.humanoid.Health <= 0 or horizontalDistance(snap) > MAX_TARGET_DISTANCE) then
    clearPass(snap, "target_gone")
    session.chosen, session.misses = nil, 0
    session.reboundOnly = false
    phase("recover", snap.now)
  end
  inventory.step(snap)
  native.attackPending(snap)
  if session.direction then
    native.steer(snap, session.direction, false)
  end
  local current, elapsed = session.phase, snap.now - session.phaseAt
  if current == "acquire" then
    -- The first climb is independent of the opponent's position or presence.
    session.climbStartY, session.rocketAt, session.rocketTicks = nil, nil, nil
    session.leg = "climb"
    phase("chest_aim", snap.now)
  elseif current == "chest_aim" then
    local ready = swapArmor(snap, false)
    if ready == true and not gliding(snap) and not inventory.pending() and inventory.close() then
      if session.leg == "climb" then
        if not plan.clear(snap, snap.root.Position, snap.root.Position + units.offset(0, CLIMB_HEIGHT, 0)) then
          fail(snap, "climb_obstructed")
          return session ~= nil
        end
        session.climbStartY = snap.root.Position.Y
        lockDirection(snap, Vector3.new(0, 1, 0))
      else
        if not session.chosen then
          local route = plan.choose(snap)
          if not route then
            Rocket.reset(false, "no_target")
            return false
          end
          session.chosen = route.value
          session.misses = session.failures[route.value.character] or 0
          if horizontalDistance(snap) > MAX_TARGET_DISTANCE then
            Rocket.reset(false, "target_too_far")
            return false
          end
        end
        -- Exactly one prediction at the start of the dive, never updated in flight.
        local point = plan.predict(snap, session.chosen) + units.offset(0, 0.5, 0)
        local delta = point - snap.eye
        if delta.Y >= -units.toWorld(1.5) or not plan.clear(snap, snap.root.Position, point) then
          fail(snap, "no_downward_route")
          return session ~= nil
        end
        session.divePoint = point
        lockDirection(snap, delta)
      end
      phase("aim_locked", snap.now)
    elseif ready == false or elapsed > 1.5 + latency(snap) then
      fail(snap, "chest_unavailable")
    end
  elseif current == "aim_locked" then
    if cameraReady(snap, elapsed) then
      local position, velocity = snap.root.Position, snap.root.AssemblyLinearVelocity
      local directFall = session.leg == "dive" and height(snap) >= 2.5
        and ((session.divePoint - position) * FLAT).Magnitude <= units.toWorld(1.1)
        and ((session.divePoint - position - velocity * 0.25) * FLAT).Magnitude <= units.toWorld(1.35)
      if directFall then
        -- Already overhead: keep the chestplate on and fall naturally.
        phase("drop", snap.now)
      else
        phase("wings", snap.now)
      end
    elseif elapsed > 0.8 then
      fail(snap, "aim_timeout")
    end
  elseif current == "wings" then
    local ready = swapArmor(snap, true)
    if ready == true and not inventory.pending() and inventory.close() then
      native.flightJump(nil, false)
      phase(gliding(snap) and "boost" or "release_jump", snap.now)
    elseif ready == false or elapsed > 1.5 + latency(snap) then
      fail(snap, "elytra_unavailable")
    end
  elseif current == "release_jump" then
    if elapsed >= 0.10 then
      if geometry.grounded(snap) and session.leg == "dive" then
        fail(snap, "landed_before_dive")
      else
        phase(geometry.grounded(snap) and "takeoff" or "deploy", snap.now)
      end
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
    if elapsed >= 0.10 then phase("deploy", snap.now) end
  elseif current == "deploy" then
    native.flightJump(snap, true)
    if gliding(snap) then
      native.flightJump(nil, false)
      phase("boost", snap.now)
    elseif elapsed > 0.7 then
      fail(snap, "glide_unconfirmed")
    end
  elseif current == "boost" then
    if not gliding(snap) then
      if elapsed > 0.15 then fail(snap, "glide_lost") end
    elseif session.leg == "dive" and not session.shot and plan.contact(snap, session.chosen) then
      phase("drop", snap.now)
      swapArmor(snap, false)
    elseif startShot(snap) and session then
      phase("flight", snap.now)
    elseif session and session.phase == "boost" and elapsed > 1.4 then
      fail(snap, "rocket_timeout")
    end
  elseif current == "flight" then
    -- No target refresh, steering recalculation, movement input or extra rocket in this phase.
    local position, velocity = snap.root.Position, snap.root.AssemblyLinearVelocity
    if session.leg == "climb" then
      local gained = (position.Y - session.climbStartY) / units.toWorld(1)
      -- A queued rocket is not evidence of vertical movement. Never end the
      -- ascent near the ground solely on the predicted apex or a nearby actor.
      if gained >= CLIMB_HEIGHT or (gained >= MIN_OBSERVED_ASCENT and velocity.Y > 0
        and ascentPeak(snap) >= session.climbStartY + units.toWorld(CLIMB_HEIGHT)) then
        phase("climb_coast", snap.now)
        swapArmor(snap, false)
      elseif elapsed > 2.5 or not gliding(snap) or (elapsed > 0.2 and geometry.grounded(snap)) then
        fail(snap, "climb_failed")
      end
    else
      local delta = session.divePoint - position
      local along = delta:Dot(session.direction)
      local speed = math.max(units.toWorld(12), velocity:Dot(session.direction))
      local armorLead = math.clamp(latency(snap) + 0.28, 0.34, 0.8)
      local remainingHeight = (position.Y - session.divePoint.Y) / units.toWorld(1)
      local fallLead = math.max(0, -velocity.Y) * armorLead / units.toWorld(1)
      if along <= units.toWorld(4) + speed * armorLead
        or remainingHeight <= CHEST_FALL_RESERVE + fallLead
        or plan.contact(snap, session.chosen) then
        phase("drop", snap.now)
        swapArmor(snap, false)
      elseif elapsed > 2.2 or geometry.grounded(snap) or not gliding(snap) then
        fail(snap, "dive_missed")
      end
    end
  elseif current == "climb_coast" then
    local ready = swapArmor(snap, false)
    if ready == true and not gliding(snap) and not inventory.pending() and inventory.close() then
      if snap.root.AssemblyLinearVelocity.Y <= units.toWorld(2) then
        local gained = (snap.root.Position.Y - session.climbStartY) / units.toWorld(1)
        if gained < MIN_OBSERVED_ASCENT then
          fail(snap, "climb_height_not_reached")
          return session ~= nil
        end
        if session.chosen and (session.chosen.player.Character ~= session.chosen.character
          or not session.chosen.root.Parent or session.chosen.humanoid.Health <= 0
          or horizontalDistance(snap) > MAX_TARGET_DISTANCE) then
          session.chosen, session.misses = nil, 0
        end
        session.leg = "dive"
        phase("chest_aim", snap.now)
      end
    end
    if ready == false or elapsed > 2.5 then fail(snap, "climb_coast_failed") end
  elseif current == "drop" then
    -- Equip chestplate without changing the locked direction.
    local ready = swapArmor(snap, false)
    if ready == true and not inventory.pending() and not gliding(snap) and inventory.close() then
      session.strikeUntil = snap.now + 1.6
      phase("strike", snap.now)
      Rocket.strike(snap)
    elseif ready == false or elapsed > 1.2 + latency(snap) then
      fail(snap, "drop_failed")
    end
  elseif current == "strike" then
    Rocket.strike(snap)
    if session and session.phase == "strike" and
      (geometry.grounded(snap) or snap.now >= session.strikeUntil or height(snap) < -3) then
      fail(snap, "missed_contact")
    end
  elseif current == "feedback" then
    if session.result == true then
      session.hits += 1
      session.reboundOnly = true
      session.result, session.attackOp, session.attemptAt, session.feedbackEvent = nil, nil, nil, nil
      mace.reset()
      phase("rebound", snap.now)
    elseif session.result == false or snap.now >= (session.feedbackUntil or snap.now + 1) then
      fail(snap, session.result == false and "hit_rejected" or "hit_unconfirmed")
    end
  elseif current == "rebound" then
    -- Wind Burst supplies all upward momentum after a confirmed hit. Only a downward rocket is allowed.
    local velocity = snap.root.AssemblyLinearVelocity.Y
    if height(snap) >= REBOUND_HEIGHT or elapsed >= 0.12 and velocity <= 0 and height(snap) >= 2.5 then
      session.leg = "dive"
      phase("chest_aim", snap.now)
    elseif geometry.grounded(snap) and elapsed > 0.2 or elapsed > 1.25 then
      Rocket.reset(false, "insufficient_mace_impulse")
    end
  elseif current == "recover" then
    local ready = swapArmor(snap, false)
    if ready == true and not gliding(snap) and not inventory.pending() and inventory.close() then
      if geometry.grounded(snap) then
        if session.reboundOnly then
          Rocket.reset(false, "combo_lost")
        else
          phase("acquire", snap.now)
        end
      elseif elapsed > 2.5 then
        Rocket.reset(false, "recovery_timeout")
      end
    elseif ready == false or elapsed > 3 then
      Rocket.reset(false, "recovery_failed")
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
