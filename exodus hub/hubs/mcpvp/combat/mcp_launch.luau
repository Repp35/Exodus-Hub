-- [[ mcplaunch ]]
--!optimize 2
local Launch = {}
local aerial, native, units, utils
local cycle, result, serial, message = nil, nil, 0, "Pronto"
local UP = Vector3.yAxis
Launch.__config = {
  schema = {
    MCMacePearlWind = "boolean",
    MCMacePearlWindDelay = "rate",
  },
  defaults = { MCMacePearlWind = true, MCMacePearlWindDelay = 0.5 },
  constraints = {
    MCMacePearlWindDelay = { min = 0.05, max = 1.5 },
  },
  legacy = { "MCMaceWindJump", "MCMaceLaunchAim", "MCMacePearlHeight", "MCMacePearlDelay" },
}
local function get(key) return utils.getConfigValue(key) end
local function transition(snap, phase, text)
  cycle.phase, cycle.at = phase, snap.now
  message = text
end
function Launch.setup(deps)
  aerial, native, units, utils = deps.Aerial, deps.Native, deps.Units, deps.Utils
  return true
end
function Launch.reset(reason)
  local snap = native.snapshot()
  if cycle and snap and snap.character == cycle.character and cycle.mode ~= "rocket" then
    local frame = snap.camera.CFrame
    snap.camera.CFrame = CFrame.new(frame.Position) * cycle.rotation
  end
  cycle = nil
  message = reason or "Parado"
  aerial.release()
end
local function finish(snap)
  serial += 1
  result = { serial = serial, mode = cycle.mode, character = cycle.character, target = cycle.target, at = snap.now }
  Launch.reset("Lançamento concluído")
end
function Launch.busy() return cycle ~= nil end
function Launch.holdsControls() return cycle ~= nil and cycle.phase ~= "teleport" and cycle.phase ~= "boost" end
function Launch.active(mode) return cycle ~= nil and cycle.mode == mode end
function Launch.outcome() return result end
function Launch.status() return message end
local function grounded(snap)
  local value = snap.character:GetAttribute("VoxelGrounded")
  return value == true or value == nil and snap.humanoid.FloorMaterial ~= Enum.Material.Air
end
function Launch.start(snap, mode, target)
  if mode ~= "wind" and mode ~= "rocket" and mode ~= "pearl" then
    return false
  end
  if native.blocked(snap) then
    return false, "Aguarde a ação atual."
  end
  if (mode == "wind" or mode == "pearl") and not native.find(snap, "WindCharge", true) then
    return false, "Coloque vento na hotbar."
  end
  if mode == "pearl" and not native.find(snap, "Pearl", true) then
    return false, "Coloque pearl na hotbar."
  end
  if mode == "rocket" and (not aerial.hasArmour(snap, true) or not native.find(snap, "FireworkRocket", true)) then
    return false, "Coloque elytra e foguete na hotbar."
  end
  Launch.reset()
  local looking = native.realAim(snap)
  local flat = looking * Vector3.new(1, 0, 1)
  flat = flat.Magnitude > 0.001 and flat.Unit or Vector3.new(0, 0, -1)
  local pitch = math.rad(get("MCMaceClimbPitch"))
  local direction = looking
  if mode == "rocket" and not grounded(snap) then
    if target and target.root and target.root.Parent then
      local delta = target.root.Position - snap.eye
      direction = delta.Magnitude > 0.001 and delta.Unit or -UP
    else
      direction = -UP
    end
  elseif mode == "rocket" then
    direction = flat * math.cos(pitch) + UP * math.sin(pitch)
  end
  cycle = {
    character = snap.character,
    mode = mode,
    origin = snap.root.Position,
    initial = mode == "rocket" and direction or looking,
    target = target,
    rotation = snap.camera.CFrame.Rotation,
    pearlTeleport = snap.character:GetAttribute("PearlTeleportAt"),
  }
  if mode == "rocket" then
    transition(snap, "equip", "Equipando elytra")
  elseif mode == "wind" or get("MCMacePearlWind") then
    transition(snap, "wind", "Vento nos pés")
  else
    transition(snap, "pearl", "Lançando pearl")
  end
  return true
end
local function use(snap, kind, direction)
  local tool = native.find(snap, kind, true)
  return tool and native.realAim(snap):Dot(direction) >= math.cos(math.rad(2)) and native.use(snap, tool, direction)
end
local function catchDirection(snap)
  local pearl = cycle.projectile
  if not pearl then
    return UP
  end
  local position, velocity = pearl.position, pearl.velocity
  local time = math.clamp(snap.now - pearl.at, 0, 1.5)
  local steps = math.floor(time / 0.05)
  for _ = 1, steps do
    position += velocity * 0.05
    velocity = velocity * pearl.drag - UP * pearl.gravity * 0.05
  end
  local point = position + velocity * (time - steps * 0.05)
  local delta = point - snap.eye
  return delta.Magnitude > 0.001 and delta.Unit or UP
end
function Launch.projectile(action, id, kind, position, velocity, gravity, drag, sentAt)
  if not cycle then
    return
  end
  if action == "Projectile" and kind == "WindCharge" and cycle.windAt and os.clock() - cycle.windAt < 1 then
    if
      typeof(position) == "Vector3"
      and typeof(velocity) == "Vector3"
      and units.distance(position, cycle.windEye) < 2
      and velocity.Magnitude > 1
      and velocity.Unit:Dot(-UP) > 0.8
    then
      cycle.windAccepted = true
    end
  end
  if action == "Projectile" and kind == "Pearl" and cycle.pearlAt and not cycle.projectile then
    if typeof(position) ~= "Vector3" or typeof(velocity) ~= "Vector3" or os.clock() - cycle.pearlAt > 1 then
      return
    end
    if units.distance(position, cycle.pearlEye) > 2 or velocity.Magnitude < 1 or velocity.Unit:Dot(UP) < 0.8 then
      return
    end
    cycle.projectile = {
      id = id,
      position = position,
      velocity = velocity,
      gravity = tonumber(gravity) or units.toWorld(12),
      drag = tonumber(drag) or 0.99,
      at = os.clock() - math.clamp(workspace:GetServerTimeNow() - (tonumber(sentAt) or workspace:GetServerTimeNow()), 0, 0.25),
    }
  elseif cycle.projectile and id == cycle.projectile.id then
    if action == "ProjectileMove" and typeof(position) == "Vector3" and typeof(velocity) == "Vector3" then
      cycle.projectile.position, cycle.projectile.velocity, cycle.projectile.at = position, velocity, os.clock()
    elseif action == "ProjectileEnd" then
      cycle.pearlEnded = true
    end
  end
end
function Launch.step(snap)
  if not cycle then
    return
  end
  if snap.character ~= cycle.character then
    Launch.reset()
    return
  end
  local phase, elapsed = cycle.phase, snap.now - cycle.at
  if elapsed > (phase == "teleport" and 30 or phase == "height" and 12 or 3) then
    Launch.reset("Lançamento não confirmou — reinicie")
    return
  end
  if phase == "wind" then
    if use(snap, "WindCharge", -UP) then
      if cycle.mode == "wind" then
        finish(snap)
      else
        cycle.windAt, cycle.windEye = snap.now, snap.eye
        cycle.peakY, cycle.lastY, cycle.lastRiseAt = snap.root.Position.Y, snap.root.Position.Y, snap.now
        transition(snap, "rise", "Subindo")
      end
    end
  elseif phase == "rise" then
    local height = units.toBlocks(snap.root.Position.Y - cycle.origin.Y)
    if height > 0.25 then
      cycle.peakY, cycle.lastY, cycle.lastRiseAt = snap.root.Position.Y, snap.root.Position.Y, snap.now
      transition(snap, "height", "Aguardando o ápice")
    elseif elapsed > 1.5 then
      Launch.reset("Vento não impulsionou — reinicie")
    end
  elseif phase == "height" then
    local height = snap.root.Position.Y
    local vy = units.toBlocks(snap.root.AssemblyLinearVelocity.Y)
    if height > cycle.peakY then
      cycle.peakY = height
    end
    if height > cycle.lastY + 0.001 or vy > 0.25 then
      cycle.lastRiseAt = snap.now
    end
    cycle.lastY = height
    local descended = height < cycle.peakY - units.toWorld(0.04)
    local apex = vy <= 0.25 and snap.now - cycle.lastRiseAt >= 0.08
    if snap.now - cycle.windAt >= 0.25 and (descended or apex) then
      transition(snap, "pearl", "Lançando pearl no ápice")
    end
  elseif phase == "pearl" then
    if use(snap, "Pearl", UP) then
      cycle.pearlAt, cycle.pearlEye = snap.now, snap.eye
      transition(snap, "catch", "Preparando vento")
    end
  elseif phase == "catch" then
    if cycle.pearlEnded then
      Launch.reset("Pearl encerrou — reinicie")
    elseif snap.now - cycle.pearlAt >= get("MCMacePearlWindDelay") and use(snap, "WindCharge", catchDirection(snap)) then
      transition(snap, "teleport", "Aguardando pearl")
    end
  elseif phase == "teleport" then
    local teleported = snap.character:GetAttribute("PearlTeleportAt")
    if teleported and teleported ~= cycle.pearlTeleport then
      finish(snap)
    end
  elseif phase == "equip" then
    if aerial.armour(snap, true) then
      transition(snap, "open", "Abrindo elytra")
    end
  elseif phase == "open" then
    if aerial.gliding(snap) then
      transition(snap, "rocket", "Usando foguete")
    elseif not cycle.jumpAt or snap.now - cycle.jumpAt >= 0.15 then
      native.jump(snap)
      cycle.jumpAt = snap.now
    end
  elseif phase == "rocket" then
    local previous = snap.character:GetAttribute("RocketBoostSerial")
    if use(snap, "FireworkRocket", cycle.initial) then
      cycle.rocketSerial = previous
      transition(snap, "boost", "Confirmando foguete")
    end
  elseif phase == "boost" and snap.character:GetAttribute("RocketBoostSerial") ~= cycle.rocketSerial then
    finish(snap)
  end
end
function Launch.aim(snap, dt)
  if not cycle or cycle.character ~= snap.character or native.blocked(snap) then
    aerial.release()
    return
  end
  local phase = cycle.phase
  local direction = cycle.initial
  if phase == "wind" then
    direction = -UP
  elseif phase == "rise" or phase == "pearl" or phase == "height" then
    direction = UP
  elseif phase == "catch" then
    direction = catchDirection(snap)
  elseif phase == "teleport" or phase == "boost" then
    aerial.release()
    return
  end
  aerial.aim(snap, direction, dt, 1800)
end
Launch.__contract = {
  provides = { "setup", "reset", "busy", "holdsControls", "active", "outcome", "status", "start", "projectile", "step", "aim" },
  requires = { Aerial = "mcpaerial", Native = "mcpnative", Units = "mcpunits", Utils = "utils" },
  requiresMethods = {
    Aerial = { "release", "hasArmour", "armour", "gliding", "aim" },
    Native = { "snapshot", "blocked", "find", "realAim", "jump", "use" },
    Units = { "toBlocks", "toWorld", "distance" },
    Utils = { "getConfigValue" },
  },
}
return Launch
