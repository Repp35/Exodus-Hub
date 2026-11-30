-- [[ mcpcombo ]]
--!optimize 2
-- Flight orchestration only. Mace owns glide cancellation, contact and hit timing.
local Combo = {}
Combo.__config = {
  schema = { MCElytraCombo = "boolean" },
  defaults = { MCElytraCombo = false },
  persistent = { MCElytraCombo = false },
}
local native, mace, target, geometry, units, inventory, cycle, utils
local session, steering
local FLAT = Vector3.new(1, 0, 1)
function Combo.setup(deps)
  native, mace, target, geometry = deps.Native, deps.Mace, deps.Target, deps.Geometry
  units, inventory, cycle, utils = deps.Units, deps.Inventory, deps.Cycle, deps.Utils
  return true
end
function Combo.active() return utils.getConfigValue("MCElytraCombo") == true end
local function releaseSteering()
  if steering then
    if steering.player:GetAttribute("FrontCameraAimDirection") == steering.direction then
      steering.player:SetAttribute("FrontCameraAimDirection", steering.before)
    end
    steering = nil
  end
end
local function steer(snap, direction)
  if direction.Magnitude < 0.001 then
    return
  end
  if not steering or steering.player ~= snap.player then
    releaseSteering()
    steering = { player = snap.player, before = snap.player:GetAttribute("FrontCameraAimDirection") }
  end
  steering.direction = direction.Unit
  snap.player:SetAttribute("FrontCameraAimDirection", steering.direction)
end
function Combo.reset()
  releaseSteering()
  if session then
    cycle.cancel(session.rocket, native.snapshot(), "flight_reset")
  end
  session = nil
  target.pin(nil)
end
function Combo.start()
  -- Repeated clicks are idempotent. Only Stop PvP clears the activation flag.
  utils.setConfig({ MCElytraCombo = true })
  return true
end
function Combo.stop()
  utils.setConfig({ MCElytraCombo = false })
  Combo.reset()
end
local function enter(snap, phase)
  session.phase, session.at = phase, snap.now
end
local function gliding(snap) return snap.player:GetAttribute("LocalGliding") == true or snap.character:GetAttribute("Gliding") == true end
local function flight(snap)
  if gliding(snap) then
    return true
  end
  if snap.now >= (session.jumpAt or 0) then
    session.jumpAt = snap.now + 0.3
    if geometry.grounded(snap) then
      native.jump(snap)
    else
      native.startGlide(snap)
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
local function rocket(snap, direction)
  if session.rocket then
    if cycle.step(session.rocket, snap, direction, gliding(snap)) then
      session.rocket = nil
      session.rocketAt = snap.now + 0.1
    end
    return
  end
  if snap.now < (session.rocketAt or 0) or not gliding(snap) then
    return
  end
  local ticks = tonumber(snap.character:GetAttribute("RocketBoostTicks")) or 0
  if snap.now < (session.boostUntil or 0) then
    return
  end
  local item = native.find(snap, "FireworkRocket", true)
  if item then
    session.rocket = cycle.create(snap, "combo_rocket", item)
    session.rocket.previous = session.tool
    session.rocketAt = snap.now + 0.4
    session.boostUntil = snap.now + math.max(0.4, ticks * 0.05)
    cycle.step(session.rocket, snap, direction, true)
  end
end
local function finishRocket(snap)
  if session.rocket then
    local done = cycle.step(session.rocket, snap, native.realAim(snap), false)
    if done then
      session.rocket = nil
    end
    return not done
  end
  return false
end
function Combo.confirm(snap, rejected, value, operation)
  if
    not Combo.active()
    or not session
    or not snap
    or session.character ~= snap.character
    or not value
    or not session.chosen
    or value.character ~= session.chosen.character
    or not operation
    or operation.at < session.cycleAt
    or rejected
  then
    return
  end
  if session.phase == "fall" or session.phase == "approach" then
    session.hits += 1
    enter(snap, "rebound")
    releaseSteering()
  end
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
    session = { character = snap.character, phase = "launch", at = snap.now, cycleAt = snap.now, hits = 0 }
  end
  if native.blocked(snap) or inventory.manual() then
    releaseSteering()
    return true
  end
  local current = session
  local serial = snap.character:GetAttribute("RocketBoostSerial")
  if serial ~= current.boostSerial then
    current.boostSerial = serial
    current.boostUntil = snap.now + (tonumber(snap.character:GetAttribute("RocketBoostTicks")) or 0) * 0.05
  end
  if current.chosen then
    local value = current.chosen
    if value.player.Character ~= value.character or not value.root.Parent or value.humanoid.Health <= 0 then
      Combo.reset()
      return true -- still armed; acquire the next opponent on the next frame
    end
  else
    current.chosen = target.flight(snap)
    if current.chosen then
      target.pin(current.chosen)
    end
  end
  local chosen = current.chosen
  if not chosen or not geometry.allowed(chosen.character) or chosen.character:FindFirstChildOfClass("ForceField") then
    releaseSteering()
    return true
  end
  if not geometry.flightClear(snap, chosen.root.Position, chosen.character) then
    -- Keep the lock, but never launch/dive through cover. A missed approach is retried.
    finishRocket(snap)
    releaseSteering()
    if gliding(snap) and snap.now >= (current.coverAt or 0) then
      current.coverAt = snap.now + 0.3
      native.stopGlide(snap)
    end
    mace.reset(true)
    current.cycleAt = snap.now
    enter(snap, "launch")
    return true
  end
  current.tool = tool(snap)
  if not current.tool then
    releaseSteering()
    return true -- missing gear pauses, never disarms the button
  end
  if snap.character:GetAttribute("ArmorChest") ~= "Elytra" then
    releaseSteering()
    if snap.now >= (current.armorAt or 0) then
      current.armorAt = snap.now + 1
      local wings = native.find(snap, "SwapElytra", true)
      if wings then
        native.use(snap, wings, native.realAim(snap))
      end
    end
    return true
  end
  local gap = chosen.root.Position - snap.root.Position
  local height = -units.toBlocks(gap.Y)
  if current.phase == "rebound" then
    finishRocket(snap)
    native.equip(snap, current.tool)
    releaseSteering()
    local rising = snap.root.AssemblyLinearVelocity.Y > 0
    current.sawImpulse = current.sawImpulse or rising
    if current.sawImpulse and (height >= 6 or not rising) then
      mace.reset(true)
      current.cycleAt, current.sawImpulse = snap.now, nil
      enter(snap, height >= 3 and "approach" or "launch")
    elseif snap.now - current.at >= 0.65 then
      -- Confirmed damage without Wind Burst still starts another attempt.
      mace.reset(true)
      current.cycleAt = snap.now
      enter(snap, "launch")
    end
    return true
  end
  if current.phase == "fall" then
    releaseSteering()
    if finishRocket(snap) then
      return true
    end
    mace.prepareLanding(snap)
    mace.prepare(snap)
    mace.strike(snap)
    if current.phase == "fall" and (geometry.grounded(snap) or height < -1 or snap.now - current.at > 2.5) then
      mace.reset(true)
      current.cycleAt = snap.now
      enter(snap, "launch")
    end
    return true
  end
  local lead = math.clamp(gap.Magnitude / math.max(snap.root.AssemblyLinearVelocity.Magnitude, units.toWorld(20)), 0, 0.35)
  local point = chosen.root.Position + chosen.root.AssemblyLinearVelocity * lead
  if current.phase == "launch" then
    if height >= 8 then
      enter(snap, "approach")
    else
      -- Build clearance even when starting directly beside the opponent.
      local flat = (point - snap.root.Position) * FLAT
      local heading = flat.Magnitude > 0.01 and flat.Unit or snap.camera.CFrame.LookVector * FLAT
      local ascent = heading * 0.25 + Vector3.new(0, 1, 0)
      if not geometry.flightClear(snap, snap.root.Position + ascent * units.toWorld(4), nil) then
        releaseSteering()
        finishRocket(snap)
        return true
      end
      steer(snap, ascent)
      if flight(snap) then
        rocket(snap, steering.direction)
      end
      return true
    end
  end
  local direction = point - snap.root.Position
  if direction.Magnitude < 0.001 or not geometry.flightClear(snap, point, chosen.character) then
    releaseSteering()
    return true
  end
  steer(snap, direction)
  if finishRocket(snap) then
    return true
  end
  if flight(snap) then
    native.equip(snap, current.tool)
    if mace.prepareLanding(snap) then
      releaseSteering()
      enter(snap, "fall")
      return true
    end
    rocket(snap, direction.Unit)
  end
  if height < -1 or snap.now - current.at > 5 then
    current.cycleAt = snap.now
    enter(snap, "launch")
  end
  return true
end
function Combo.strike(snap)
  if Combo.active() and session and session.character == snap.character and session.phase == "fall" then
    mace.strike(snap)
  end
end
function Combo.renderAim(snap, dt)
  if not Combo.active() then
    return false
  end
  if steering then
    mace.aim(snap, steering.direction)
  end
  mace.renderAim(snap, dt)
  return true
end
function Combo.state() return session and { phase = session.phase, hits = session.hits } or { phase = "waiting", hits = 0 } end
Combo.__contract = {
  provides = { "setup", "active", "reset", "start", "stop", "step", "strike", "renderAim", "confirm", "state" },
  requires = {
    Native = "mcpnative",
    Mace = "mcpmace",
    Target = "mcptarget",
    Geometry = "mcpgeometry",
    Units = "mcpunits",
    Inventory = "mcpinventory",
    Cycle = "mcpitemcycle",
    Utils = "utils",
  },
  requiresMethods = {
    Native = { "snapshot", "blocked", "jump", "startGlide", "stopGlide", "realAim", "find", "equip", "use" },
    Mace = { "reset", "prepareLanding", "prepare", "strike", "aim", "renderAim" },
    Target = { "pin", "flight" },
    Geometry = { "maceKind", "allowed", "grounded", "flightClear" },
    Units = { "toBlocks", "toWorld" },
    Inventory = { "slots", "manual" },
    Cycle = { "create", "step", "cancel" },
    Utils = { "getConfigValue", "setConfig" },
  },
}
return Combo
