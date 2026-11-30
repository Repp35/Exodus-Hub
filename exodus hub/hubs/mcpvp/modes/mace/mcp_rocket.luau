-- [[ mcprocket ]]
--!optimize 2
-- Persistent, single-target Elytra cycle. Flight heading is chosen once while not gliding.
-- The normal Auto Mace owns contact and attack; this module never equips a chestplate.
local Rocket = {}
local native, inventory, geometry, mace, plan, actions, units
local session, lastReason
local UP, FLAT = Vector3.new(0, 1, 0), Vector3.new(1, 0, 1)
local CLIMB_HEIGHT, REBOUND_RISE, REBOUND_HEIGHT = 20, 6, 8
local DIVE_BOOST_TIME = 0.05
function Rocket.setup(deps)
  native, inventory, geometry, mace, plan, actions, units = deps.Native, deps.Inventory, deps.Geometry, deps.Mace, deps.Plan, deps.Actions, deps.Units
  return true
end
local function phase(name, now)
  session.phase, session.phaseAt = name, now
end
local function gliding(snap)
  return snap.player:GetAttribute("LocalGliding") == true
end
local function flightActive(snap)
  return gliding(snap) or snap.character:GetAttribute("Gliding") == true
end
local function latency(snap)
  return math.clamp(snap.player:GetNetworkPing() + 0.06, 0.08, 0.5)
end
local function weapon(snap)
  if snap.tool and geometry.stats(snap.tool).type == "mace" then return snap.tool end
  local fallback
  for slot = 1, 9 do
    local tool = (inventory.slots() or {})[slot]
    if tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 and geometry.stats(tool).type == "mace" then
      if geometry.maceKind(tool) == "wind" then return tool end
      fallback = fallback or tool
    end
  end
  return fallback
end
local function alive(value)
  return value and value.player.Character == value.character and value.root.Parent and value.humanoid.Health > 0
end
local function selectTarget(snap)
  if alive(session.chosen) then return session.chosen end
  session.chosen = nil
  local route = plan.choose(snap)
  session.chosen = route and route.value or nil
  return session.chosen
end
local function height(snap)
  return alive(session.chosen) and units.distance(Vector3.zero, UP * math.abs(snap.root.Position.Y - session.chosen.root.Position.Y))
    * (snap.root.Position.Y >= session.chosen.root.Position.Y and 1 or -1) or -math.huge
end
local function clearTransactions(snap, reason)
  native.flightJump(nil, false)
  for _, key in ipairs({ "shot", "swap" }) do
    if session[key] then
      actions.cancel(session[key], snap.now, reason)
      session[key] = nil
    end
  end
  mace.reset(true)
  session.attackOp, session.attemptAt, session.feedbackEvent, session.result = nil, nil, nil, nil
  session.rocketAt = nil
end
local function releaseHeading()
  native.releaseSteer()
  session.direction, session.aimReady = nil, false
end
function Rocket.busy() return session ~= nil end
function Rocket.state()
  return {
    phase = session and session.phase or "idle",
    target = session and session.chosen and session.chosen.player.Name,
    hits = session and session.hits or 0,
    misses = session and session.misses or 0,
    reason = lastReason,
  }
end
function Rocket.reset(manual, reason)
  local current = session
  session, lastReason = nil, reason or lastReason
  if not native then return end
  native.flightJump(nil, false)
  native.releaseSteer()
  native.flightDirectionOnly(false)
  if current then
    for _, key in ipairs({ "shot", "swap" }) do
      if current[key] then actions.cancel(current[key], os.clock(), "rocket_stopped") end
    end
    mace.reset(manual)
    if not manual then
      local snap = native.snapshot()
      if snap and snap.character == current.character and snap.selection == current.selection then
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
  if not session then plan.observe(snap) end
end
function Rocket.start(snap)
  if session then return true end
  if not snap then return false, "Personagem indisponível." end
  mace.reset()
  native.releaseSteer()
  native.flightDirectionOnly(false)
  session = {
    character = snap.character, selection = snap.selection, previous = snap.tool,
    tool = weapon(snap), phase = "acquire", phaseAt = snap.now,
    hits = 0, misses = 0, cameraUsed = false,
  }
  lastReason = nil
  return true
end
local function stopFlight(snap, after)
  -- Keep exactly the previous heading until the actual glide-off acknowledgement.
  native.flightJump(nil, false)
  session.afterStop, session.cancelPressed, session.cancelReleased = after, false, false
  session.cancelAt, session.cancelRequestedAt = nil, nil
  phase("stop_glide", snap.now)
end
local function recover(snap, reason)
  clearTransactions(snap, reason)
  lastReason = reason
  if flightActive(snap) then
    stopFlight(snap, "recover")
  else
    releaseHeading()
    phase("recover", snap.now)
  end
end
local function miss(snap, reason)
  session.misses += 1
  recover(snap, reason)
end
function Rocket.interrupt(snap, reason)
  if not session or not snap or session.character ~= snap.character then return end
  recover(snap, reason or "interrupted")
end
local function lockHeading(snap, direction, leg)
  if flightActive(snap) or direction.Magnitude < 0.001 then return false end
  if leg == "climb" and session.hits > 0 then return false end
  if leg == "dive" and direction.Y >= 0 then return false end
  releaseHeading()
  session.leg = leg
  session.direction = leg == "climb" and UP or direction.Unit
  session.rocketAt = nil
  session.aimReady = session.cameraUsed or leg ~= "climb"
  if session.aimReady then native.flightDirectionOnly(true) end
  native.steer(snap, session.direction, false)
  phase("aim", snap.now)
  return true
end
local function equipWings(snap)
  if session.swap then
    local result = native.useState(snap, session.swap)
    if result == nil then return nil end
    session.swap = nil
    if result == false then return false end
  end
  if snap.character:GetAttribute("ArmorChest") == "Elytra" then return true end
  local tool = native.find(snap, "SwapElytra", true)
  if not tool then lastReason = "waiting_for_elytra"; return nil end
  if not native.equip(snap, tool) then return nil end
  local op = actions.create(snap, "armor_swap", { tool = tool, wings = true, timeout = 0.8 + latency(snap) })
  if native.beginUse(snap, op, session.direction or native.realAim(snap)) then session.swap = op end
  return nil
end
local function dispatchRocket(snap)
  if not session.direction or session.leg == "dive" and session.direction.Y >= 0
    or session.hits > 0 and session.leg ~= "dive" then
    return false
  end
  if not session.shot then
    local tool = native.find(snap, "FireworkRocket", true)
    if not tool then lastReason = "waiting_for_rockets"; return false end
    if not native.equip(snap, tool) then return nil end
    session.shot = actions.create(snap, "rocket", {
      tool = tool, boostBefore = snap.character:GetAttribute("RocketBoostSerial"), timeout = 0.7 + latency(snap),
    })
  end
  local shot = session.shot
  if shot.status == "prepared" then
    if not native.equip(snap, shot.tool) or not native.beginUse(snap, shot, session.direction) then return nil end
  end
  if shot.requestAt then
    session.rocketAt = shot.requestAt
    return true
  end
  return nil
end
local function enterStrike(snap)
  releaseHeading()
  native.flightDirectionOnly(true)
  session.tool = weapon(snap)
  if session.tool then native.equip(snap, session.tool) end
  mace.pin(session.chosen)
  session.strikeUntil = snap.now + 3
  phase("strike", snap.now)
end
local function beginDive(snap)
  if flightActive(snap) then return false end
  local value = selectTarget(snap)
  if not value then lastReason = "waiting_for_target"; return false end
  local point = plan.predict(snap, value) + units.offset(0, 0.5, 0)
  local delta = point - snap.eye
  if delta.Y >= -units.toWorld(1.5) or not plan.clear(snap, snap.root.Position, point) then
    lastReason = "waiting_for_downward_route"
    return false
  end
  local offset = (point - snap.root.Position) * FLAT
  local drift = snap.root.AssemblyLinearVelocity * FLAT
  -- Already above a close player: just fall with the wings closed. No extra boost.
  if offset.Magnitude <= units.toWorld(1.1) and (offset - drift * 0.25).Magnitude <= units.toWorld(1.35) then
    session.leg = "dive"
    enterStrike(snap)
    return true
  end
  return lockHeading(snap, delta, "dive")
end
function Rocket.feedback(snap, blocked, value, operation)
  if not session or not snap or session.character ~= snap.character or not session.chosen
    or not value or value.character ~= session.chosen.character or session.phase ~= "feedback" or not operation then return false end
  if session.attackOp then
    if operation ~= session.attackOp then return false end
    session.result = not blocked
  elseif session.attemptAt and operation.requestAt >= session.attemptAt then
    session.feedbackEvent = { operation = operation, result = not blocked }
  else
    return false
  end
  return true
end
function Rocket.strike(snap)
  if not session or session.phase ~= "strike" or not alive(session.chosen) or flightActive(snap)
    or native.blocked(snap) or not session.tool or not geometry.maceReady(snap) then return end
  if not native.equip(snap, session.tool) or snap.character:FindFirstChildOfClass("Tool") ~= session.tool then return end
  snap.tool = session.tool
  mace.pin(session.chosen)
  if not mace.prepare(snap) then return end
  session.attemptAt, session.strikeY = snap.now, snap.root.Position.Y
  phase("feedback", snap.now)
  local sent, operation = mace.strike(snap)
  if sent or operation then
    session.attackOp = operation
    local event = session.feedbackEvent
    if event and event.operation == operation then session.result = event.result end
    session.feedbackEvent = nil
    session.feedbackUntil = snap.now + 0.45 + latency(snap)
  else
    session.attemptAt, session.feedbackEvent = nil, nil
    phase("strike", snap.now)
  end
end
function Rocket.render(snap, dt, late)
  if not session or session.character ~= snap.character or not session.direction then return false end
  if late then
    -- Native physics samples this attribute every tick. Re-publish the frozen vector,
    -- never a new target direction, camera rotation or character CFrame.
    native.steer(snap, session.direction, false)
  elseif session.phase == "aim" and not session.cameraUsed and session.leg == "climb" and not flightActive(snap) then
    native.steer(snap, session.direction, true, dt)
    session.aimReady = snap.camera.CFrame.LookVector:Dot(session.direction) >= 0.9998
  end
  return true
end
function Rocket.step(snap)
  if not session then return false end
  if session.character ~= snap.character then
    clearTransactions(snap, "character_changed")
    releaseHeading()
    session.character, session.selection, session.previous = snap.character, snap.selection, snap.tool
    session.tool = weapon(snap)
    native.flightDirectionOnly(session.cameraUsed)
    phase("recover", snap.now)
  end
  inventory.step(snap)
  native.attackPending(snap)
  if session.direction then native.steer(snap, session.direction, false) end
  if inventory.manual() or snap.humanoid.Sit or snap.humanoid.PlatformStand
    or snap.character:GetAttribute("LocalInWater") == true or snap.character:GetAttribute("InWater") == true
    or snap.character:GetAttribute("InLava") == true then
    native.flightJump(nil, false)
    lastReason = "waiting_for_movement"
    return true
  end
  if session.selection ~= snap.selection then
    session.selection = snap.selection
    recover(snap, "selection_changed")
  end
  local current, elapsed = session.phase, snap.now - session.phaseAt
  if current == "acquire" or current == "recover" then
    if flightActive(snap) then
      stopFlight(snap, "recover")
      return true
    end
    releaseHeading()
    selectTarget(snap)
    session.tool = weapon(snap)
    if not session.tool then lastReason = "waiting_for_mace"; return true end
    if not session.chosen then lastReason = "waiting_for_target"; return true end
    if not geometry.grounded(snap) and height(snap) >= REBOUND_HEIGHT then
      if snap.root.AssemblyLinearVelocity.Y <= units.toWorld(6) then beginDive(snap) end
      return true
    end
    if session.hits > 0 then
      -- A missed chain stays armed; never replace natural mace lift with an upward rocket.
      lastReason = "waiting_for_natural_impulse"
      return true
    end
    if not geometry.grounded(snap) then return true end
    if not native.find(snap, "FireworkRocket", true) then lastReason = "waiting_for_rockets"; return true end
    if not plan.clear(snap, snap.root.Position, snap.root.Position + UP * units.toWorld(CLIMB_HEIGHT)) then
      lastReason = "climb_obstructed"
      return true
    end
    session.climbStartY = snap.root.Position.Y
    lockHeading(snap, UP, "climb")
  elseif current == "aim" then
    if flightActive(snap) then stopFlight(snap, "recover"); return true end
    if session.aimReady or elapsed >= 0.35 then
      session.cameraUsed = true
      native.releaseSteer()
      native.flightDirectionOnly(true)
      native.steer(snap, session.direction, false)
      phase("wings", snap.now)
    end
  elseif current == "wings" then
    local ready = equipWings(snap)
    if ready == true and not inventory.pending() and inventory.close() then
      native.flightJump(nil, false)
      if gliding(snap) then phase("boost", snap.now)
      elseif geometry.grounded(snap) then
        if session.leg == "climb" then phase("takeoff", snap.now) else miss(snap, "landed_before_dive") end
      else phase("jump_gap", snap.now) end
    elseif ready == false or elapsed > 3 then miss(snap, "elytra_unavailable") end
  elseif current == "takeoff" then
    native.flightJump(snap, true)
    if not geometry.grounded(snap) and snap.root.AssemblyLinearVelocity.Y > 0 then
      native.flightJump(nil, false)
      phase("jump_gap", snap.now)
    elseif elapsed > 0.8 then miss(snap, "takeoff_failed") end
  elseif current == "jump_gap" then
    if elapsed >= 0.10 then phase("deploy", snap.now) end
  elseif current == "deploy" then
    native.flightJump(snap, true)
    if gliding(snap) then
      native.flightJump(nil, false)
      phase("boost", snap.now)
    elseif elapsed > 0.8 then miss(snap, "glide_unconfirmed") end
  elseif current == "boost" then
    if not gliding(snap) then
      if elapsed > 0.15 then miss(snap, "glide_lost") end
    else
      local sent = dispatchRocket(snap)
      if sent == true then phase("flight", snap.now)
      elseif sent == false or elapsed > 1.4 then miss(snap, "rocket_unavailable") end
    end
  elseif current == "flight" then
    if session.leg == "climb" then
      local gained = (snap.root.Position.Y - session.climbStartY) / units.toWorld(1)
      if gained >= CLIMB_HEIGHT then stopFlight(snap, "climb_coast")
      elseif not gliding(snap) or elapsed > 3 then miss(snap, "climb_failed") end
    elseif snap.now - session.rocketAt >= DIVE_BOOST_TIME then
      stopFlight(snap, "strike")
    end
  elseif current == "stop_glide" then
    -- The only cancellation attempt is a fresh jump edge. Do not toggle repeatedly.
    if flightActive(snap) then
      if not session.cancelPressed then
        if native.flightJump(snap, true) then
          session.cancelPressed, session.cancelAt = true, snap.now
        end
      elseif not session.cancelReleased and snap.now - session.cancelAt >= 0.06 then
        native.flightJump(nil, false)
        session.cancelReleased = true
      elseif session.cancelReleased and snap.now - session.cancelAt >= 0.15
        and snap.now - (session.cancelRequestedAt or -math.huge) >= 1.25 then
        -- Older dump has no jump-off branch; request the native stop event as fallback.
        if native.requestGlideStop(snap) then session.cancelRequestedAt = snap.now end
      end
      if session.afterStop == "strike" and session.cancelReleased and session.tool then native.equip(snap, session.tool) end
      lastReason = "waiting_for_glide_off"
    else
      native.flightJump(nil, false)
      if session.shot then actions.cancel(session.shot, snap.now, "flight_complete"); session.shot = nil end
      releaseHeading()
      if session.afterStop == "strike" and alive(session.chosen) then enterStrike(snap)
      else phase(session.afterStop or "recover", snap.now) end
    end
  elseif current == "climb_coast" then
    if geometry.grounded(snap) then miss(snap, "landed_before_dive")
    elseif snap.root.AssemblyLinearVelocity.Y <= units.toWorld(6) then
      if not beginDive(snap) and elapsed > 2 then miss(snap, "no_dive_route") end
    end
  elseif current == "strike" then
    Rocket.strike(snap)
    if session.phase == "strike" and (not alive(session.chosen) or geometry.grounded(snap)
      or snap.now >= session.strikeUntil or height(snap) < -3) then miss(snap, "missed_contact") end
  elseif current == "feedback" then
    if session.result == true then
      session.hits += 1
      clearTransactions(snap, "hit_complete")
      releaseHeading()
      native.flightDirectionOnly(true)
      session.reboundBaseY = session.strikeY or snap.root.Position.Y
      session.reboundPeakY = snap.root.Position.Y
      phase("rebound", snap.now)
    elseif session.result == false or snap.now >= session.feedbackUntil then
      miss(snap, "hit_unconfirmed")
    end
  elseif current == "rebound" then
    local y, vy = snap.root.Position.Y, snap.root.AssemblyLinearVelocity.Y
    session.reboundPeakY = math.max(session.reboundPeakY or y, y)
    local risen = (session.reboundPeakY - (session.reboundBaseY or y)) / units.toWorld(1)
    if not geometry.grounded(snap) and not flightActive(snap) and risen >= REBOUND_RISE
      and vy <= units.toWorld(6) and selectTarget(snap) and height(snap) >= REBOUND_HEIGHT then
      beginDive(snap)
    elseif geometry.grounded(snap) and vy <= 0 and elapsed > 0.25 then
      phase("recover", snap.now)
    else
      lastReason = "waiting_for_rebound"
    end
  end
  return true
end
Rocket.__contract = {
  provides = { "setup", "teardown", "reset", "busy", "state", "observe", "start", "step", "strike", "render", "feedback", "interrupt" },
  requires = {
    Native = "mcpnative", Inventory = "mcpinventory", Geometry = "mcpgeometry",
    Mace = "mcpmace", Plan = "mcprocketplan", Actions = "mcpaction", Units = "mcpunits",
  },
  requiresMethods = {
    Native = { "find", "blocked", "equip", "snapshot", "restore", "steer", "releaseSteer", "flightDirectionOnly",
      "flightJump", "requestGlideStop", "beginUse", "useState", "attackPending", "realAim" },
    Inventory = { "manual", "pending", "slots", "step", "close" },
    Geometry = { "stats", "maceKind", "grounded", "maceReady" },
    Mace = { "reset", "pin", "prepare", "strike" },
    Plan = { "reset", "observe", "choose", "predict", "clear" },
    Actions = { "create", "cancel" },
    Units = { "toWorld", "offset", "distance" },
  },
}
return Rocket
