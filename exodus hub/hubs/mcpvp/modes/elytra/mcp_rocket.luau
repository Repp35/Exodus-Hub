-- [[ mcprocket ]]
--!optimize 2
-- Kit PVP 8.7: UP climb, led HEAD dive, native fall and up to two follow-ups.
local Rocket = {}
local native, geometry, inventory, world, bridge, utils, camera, scope
local flight, item, held, air, originalAir, hooker, setter, airScript
local nextScan = 0
Rocket.__config = {
  schema = { MCFoguete = "boolean" },
  defaults = { MCFoguete = false },
  persistent = { MCFoguete = false },
}
function Rocket.enabled() return utils.getConfigValue("MCFoguete") == true end
local function releaseAim()
  local old = held
  held = nil
  if old then
    if old.player:GetAttribute("FrontCameraAimDirection") == old.direction then
      old.player:SetAttribute("FrontCameraAimDirection", old.previousDirection)
    end
    if old.player:GetAttribute("FrontCameraAimCFrame") == old.frame then
      old.player:SetAttribute("FrontCameraAimCFrame", old.previousFrame)
    end
  end
end
local function holdAim(snap, direction)
  if not held then
    held = {
      player = snap.player,
      previousDirection = snap.player:GetAttribute("FrontCameraAimDirection"),
      previousFrame = snap.player:GetAttribute("FrontCameraAimCFrame"),
    }
  end
  local up = math.abs(direction.Y) > 0.9999 and Vector3.new(0, 0, -1) or Vector3.yAxis
  held.direction, held.frame = direction, CFrame.lookAt(snap.eye, snap.eye + direction, up)
  snap.player:SetAttribute("FrontCameraAimDirection", held.direction)
  snap.player:SetAttribute("FrontCameraAimCFrame", held.frame)
end
local function glide(snap, enabled)
  if not originalAir or not setter then
    return false
  end
  local values = bridge.upvalues(originalAir)
  local folder = game:GetService("ReplicatedStorage"):FindFirstChild("VoxelCombat")
  local remote = folder and folder:FindFirstChild("Glide")
  -- v8.7's client layout is checked before any write; never guess a boolean upvalue.
  if not values or type(values[37]) ~= "boolean" or type(values[38]) ~= "number" or values[39] ~= remote or not remote then
    return false
  end
  if values[37] ~= enabled or (snap.player:GetAttribute("LocalGliding") == true) ~= enabled then
    setter(originalAir, 37, enabled)
    setter(originalAir, 38, snap.now)
    snap.player:SetAttribute("LocalGliding", enabled or nil)
    remote:FireServer(enabled)
  end
  return true
end
local function restoreAir()
  if air and originalAir and hooker then
    pcall(hooker, air, originalAir)
  end
  air, originalAir, hooker, setter, airScript = nil, nil, nil, nil, nil
end
local function ready(snap)
  local scripts = snap.player:FindFirstChild("PlayerScripts")
  if air and airScript and airScript.Parent == scripts then
    return true
  end
  if air then
    restoreAir()
  end
  if snap.now < nextScan then
    return false
  end
  nextScan = snap.now + 1
  local env = type(getgenv) == "function" and getgenv() or _G
  local connections = env.getconnections
  local replace = env.hookfunction
  local write = env.setupvalue or env.debug and env.debug.setupvalue
  if type(connections) ~= "function" or type(replace) ~= "function" or type(write) ~= "function" then
    return false
  end
  local ok, callbacks = pcall(connections, game:GetService("RunService").PreSimulation)
  if not ok or type(callbacks) ~= "table" then
    return false
  end
  local folder = game:GetService("ReplicatedStorage"):FindFirstChild("VoxelCombat")
  local remote = folder and folder:FindFirstChild("Glide")
  for _, connection in pairs(callbacks) do
    local readable, fn = pcall(function() return connection.Function end)
    if not readable or type(fn) ~= "function" then
      continue
    end
    local scoped, environment = pcall(getfenv, fn)
    local script = scoped and environment and environment.script
    if typeof(script) ~= "Instance" or script.Parent ~= scripts or script.Name ~= "VoxelAirMovement" then
      continue
    end
    local values = bridge.upvalues(fn)
    if not values or type(values[37]) ~= "boolean" or type(values[38]) ~= "number" or not remote or values[39] ~= remote then
      continue
    end
    local previous
    local activation = scope
    local installed, result = pcall(replace, fn, function(...)
      local current = flight
      if activation.alive and current and current.direction and Rocket.enabled() and utils.isActive() then
        local success, reason = pcall(function()
          local currentSnap = native.snapshot()
          if currentSnap and currentSnap.character == current.character then
            if current.jumpUntil and currentSnap.now < current.jumpUntil and geometry.grounded(currentSnap) then
              currentSnap.humanoid.Jump = true
            end
            holdAim(currentSnap, current.direction)
          end
        end)
        if not success then
          utils.recordError("mcpvp.rocket.flight", tostring(reason))
        end
      end
      return previous(...)
    end)
    if installed and type(result) == "function" then
      previous = result
      air, originalAir, hooker, setter, airScript = fn, result, replace, write, script
      return true
    end
  end
  return false
end
function Rocket.reset()
  local current = flight
  flight, item = nil, nil
  if current then
    local snap = native.snapshot()
    if snap and snap.character == current.character then
      pcall(glide, snap, false)
      snap.humanoid.Jump = false
      pcall(native.restore, snap, current.previous, true, current.selection)
    end
  end
  releaseAim()
  if native then
    native.clearAim("mace")
  end
end
function Rocket.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  Rocket.reset()
  restoreAir()
end
function Rocket.setup(deps)
  native, geometry, inventory, world, bridge, utils, camera = deps.Native, deps.Geometry, deps.Inventory, deps.World, deps.Bridge, deps.Utils, deps.Camera
  scope = deps.Lifetime.scope()
  scope.add(deps.Options.observe({ "MCFoguete" }, function()
    if not Rocket.enabled() then
      Rocket.reset()
    end
  end))
  return true
end
local function head(value)
  local part = value.character:FindFirstChild("Head")
  return part and part:IsA("BasePart") and part.Position or geometry.point(value.character, value.root)
end
local function candidate(snap, player, limit)
  local character = player.Character
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local human = character and character:FindFirstChildOfClass("Humanoid")
  if
    player == snap.player
    or not root
    or not human
    or human.Health <= 0
    or character:FindFirstChildOfClass("ForceField")
    or not geometry.allowed(character)
  then
    return nil
  end
  local delta = root.Position - snap.root.Position
  if delta.Magnitude > limit then
    return nil
  end
  local floor = workspace:Raycast(root.Position, Vector3.new(0, -8.05, 0), world.ray(snap, "melee"))
  local nearGround = floor and floor.Distance <= 8 and floor.Normal.Y > 0.5
  local wings = character:GetAttribute("ArmorChest") == "Elytra" or character:GetAttribute("Gliding") == true or player:GetAttribute("LocalGliding") == true
  if wings and not nearGround then
    return nil
  end
  return { player = player, character = character, root = root, humanoid = human, nearGround = nearGround, distance = delta.Magnitude }
end
local function covered(snap, value)
  local point = head(value)
  local roof = workspace:Raycast(point + Vector3.new(0, 24, 0), Vector3.new(0, -24, 0), world.ray(snap, "melee"))
  return roof ~= nil and roof.Distance < 23.8 or not geometry.visible(snap, point, value.character)
end
local function choose(snap)
  local best, score
  for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
    local value = candidate(snap, player, 128)
    if value then
      local delta = value.root.Position - snap.root.Position
      local weight = (value.nearGround and 0 or 10000)
        + (geometry.blocking(value.character) and 1000 or 0)
        + (covered(snap, value) and 500 or 0)
        + (delta * Vector3.new(1, 0, 1)).Magnitude
        + math.max(0, delta.Y) * 2
      if not score or weight < score then
        best, score = value, weight
      end
    end
  end
  return best
end
local function aim(snap, value)
  local point = head(value)
  if flight.phase == "Climb" then
    local flat = (point - snap.root.Position) * Vector3.new(0.012, 0, 0.012)
    if flat.Magnitude > 0.3 then
      flat = flat.Unit * 0.3
    end
    flight.direction = (Vector3.yAxis + flat).Unit
  else
    if flight.phase == "Dive" then
      local lead = value.root.AssemblyLinearVelocity * Vector3.new(0.12, 0, 0.12)
      if lead.Magnitude == lead.Magnitude and lead.Magnitude < math.huge then
        point += lead.Magnitude > 2.5 and lead.Unit * 2.5 or lead
      end
    end
    local delta = point - snap.eye
    if delta.Magnitude > 0.001 then
      flight.direction = delta.Unit
    end
  end
  if flight.direction then
    holdAim(snap, flight.direction)
  end
end
local function climb(snap)
  flight.phase, flight.phaseAt, flight.swings = "Climb", snap.now, 0
end
local function use(snap, key)
  local tool = native.find(snap, key, true)
  if not tool then
    return false
  end
  if not native.equip(snap, tool) then
    return true
  end
  local count = tonumber(tool:GetAttribute("Count")) or 1
  local sent, attempted = native.use(snap, tool, flight.direction)
  if attempted then
    item = { tool = tool, count = count, sentAt = snap.now, key = key }
    if key == "FireworkRocket" then
      flight.nextRocket = snap.now + 0.36
    end
  end
  return attempted or sent or false
end
function Rocket.prepare(snap)
  if not Rocket.enabled() then
    if flight then
      Rocket.reset()
    end
    return false
  end
  if
    inventory.manual()
    or snap.humanoid.Sit
    or snap.humanoid.PlatformStand
    or snap.character:GetAttribute("InWater") == true
    or snap.character:GetAttribute("LocalInWater") == true
    or snap.character:GetAttribute("InLava") == true
  then
    Rocket.reset()
    return true
  end
  if flight and (flight.character ~= snap.character or flight.selection ~= snap.selection) then
    Rocket.reset()
    return true
  end
  if not ready(snap) then
    return true
  end
  if not flight then
    flight = {
      character = snap.character,
      previous = snap.tool,
      selection = snap.selection,
      phase = "Climb",
      phaseAt = snap.now,
      nextRocket = snap.now,
      lastStrike = -math.huge,
      nextJump = 0,
      swings = 0,
    }
  end
  local f = flight
  local value = f.target and candidate(snap, f.target.player, 512)
  if value and value.character ~= f.target.character then
    value = nil
  end
  value = value or choose(snap)
  f.target = value
  if not value then
    f.direction, item = nil, nil
    glide(snap, false)
    if f.mace then
      native.equip(snap, f.mace)
    end
    releaseAim()
    return true
  end
  if f.targetCharacter ~= value.character then
    f.targetCharacter = value.character
    climb(snap)
  end
  local mace, bestScore
  local slots = inventory.slots() or {}
  for slot = 1, 9 do
    local tool = slots[slot]
    if tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 and geometry.stats(tool).type == "mace" then
      local score = (tonumber(tool:GetAttribute("Density")) or 0) * 3 + (tonumber(tool:GetAttribute("WindBurst")) or 0) * 2
      if not bestScore or score > bestScore then
        mace, bestScore = tool, score
      end
    end
  end
  if not mace then
    f.direction = nil
    releaseAim()
    return true
  end
  f.mace = mace
  aim(snap, value)
  if item then
    local count = tonumber(item.tool:GetAttribute("Count")) or 0
    local done = item.key == "SwapElytra" and snap.character:GetAttribute("ArmorChest") == "Elytra" or count < item.count or not item.tool.Parent
    -- Native consumable acknowledgement, bounded like Slop's rocket hand lease.
    if not done and snap.now - item.sentAt < (item.key == "FireworkRocket" and 0.08 or 0.6) then
      return true
    end
    item = nil
  end
  if snap.character:GetAttribute("ArmorChest") ~= "Elytra" then
    use(snap, "SwapElytra")
    return true
  end
  if native.blocked(snap) then
    return true
  end
  local point = head(value)
  local planar = ((point - snap.root.Position) * Vector3.new(1, 0, 1)).Magnitude
  local above = snap.root.Position.Y - point.Y
  local shield = geometry.blocking(value.character)
  if geometry.grounded(snap) then
    climb(snap)
    aim(snap, value)
    glide(snap, false)
    native.equip(snap, mace)
    if snap.now >= f.nextJump then
      f.nextJump, f.jumpUntil = snap.now + 0.22, snap.now + 0.18
      native.jump(snap)
    end
    return true
  end
  f.jumpUntil = nil
  if f.phase == "Climb" then
    if snap.now - f.lastStrike < 0.067 then
      native.equip(snap, mace)
      return true
    end
    if not glide(snap, true) then
      return true
    end
    if above >= 24 and planar <= 12 and not shield and not covered(snap, value) then
      f.phase, f.phaseAt = "Dive", snap.now
      aim(snap, value)
    else
      if (above < 32 or planar > 12) and snap.now >= f.nextRocket and snap.player:GetAttribute("LocalGliding") == true then
        if use(snap, "FireworkRocket") then
          if shield then
            f.nextRocket = snap.now + 1.25
          end
          return true
        end
      end
      native.equip(snap, mace)
      return true
    end
  end
  if shield then
    climb(snap)
    aim(snap, value)
    return true
  end
  if f.phase == "Dive" then
    if above <= 24 and above >= 8.6 and planar <= 10.5 then
      if not glide(snap, false) then
        return true
      end
      f.phase, f.phaseAt, f.swings = "Strike", snap.now, 0
      aim(snap, value)
    elseif above < 8.6 or snap.now - f.phaseAt > 2.2 then
      climb(snap)
      return true
    else
      if above > 30 and planar <= 12 and snap.now >= f.nextRocket and use(snap, "FireworkRocket") then
        return true
      end
      native.equip(snap, mace)
      return true
    end
  end
  if f.phase == "Strike" then
    glide(snap, false)
    native.equip(snap, mace)
    local fall = tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0
    if
      f.swings > 0 and (snap.root.AssemblyLinearVelocity.Y >= 0 or fall < 5.6 or planar > 8.5 or snap.now - f.lastStrike > 0.24)
      or above < -1
      or snap.root.AssemblyLinearVelocity.Y > 6
      or snap.now - f.phaseAt > 1
    then
      climb(snap)
    end
  end
  return true
end
function Rocket.strike(snap)
  local f = flight
  if
    not Rocket.enabled()
    or not f
    or f.character ~= snap.character
    or f.selection ~= snap.selection
    or f.phase ~= "Strike"
    or item
    or f.swings >= 3
    or snap.now - f.lastStrike < 0.08
    or snap.tool ~= f.mace
    or not geometry.maceReady(snap)
    or (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) < 5.6
  then
    return false
  end
  local value = f.target and candidate(snap, f.target.player, 512)
  if not value or value.character ~= f.target.character or geometry.blocking(value.character) then
    return false
  end
  local direction = geometry.maceDirection(snap, value, f.mace)
  if not direction then
    return false
  end
  local sent = native.smash(snap, value, direction)
  if sent then
    f.swings, f.lastStrike = f.swings + 1, snap.now
    if f.swings >= 3 then
      climb(snap)
    end
  end
  return sent
end
function Rocket.renderAim(snap, dt)
  if not Rocket.enabled() then
    return false
  end
  local f = flight
  if not f or not f.target or not f.direction then
    return true
  end
  if not camera.manual() then
    local frame = snap.camera.CFrame
    local desired = CFrame.lookAt(frame.Position, frame.Position + f.direction, math.abs(f.direction.Y) > 0.9999 and Vector3.new(0, 0, -1) or Vector3.yAxis)
    snap.camera.CFrame = frame:Lerp(desired, 1 - math.exp(-18 * math.clamp(dt or 1 / 60, 0, 0.05)))
  end
  -- Native flight uses the exact phase direction independently of the smooth camera.
  holdAim(snap, f.direction)
  return true
end
function Rocket.state() return flight and flight.phase or "idle" end
Rocket.__contract = {
  provides = { "setup", "teardown", "enabled", "reset", "prepare", "strike", "renderAim", "state" },
  requires = {
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Inventory = "mcpinventory",
    World = "mcpworld",
    Bridge = "mcpbridge",
    Utils = "utils",
    Camera = "mcpcamera",
    Lifetime = "lifetime",
    Options = "options",
  },
  requiresMethods = {
    Native = { "snapshot", "restore", "clearAim", "find", "equip", "use", "blocked", "jump", "smash" },
    Geometry = { "grounded", "point", "allowed", "blocking", "visible", "maceReady", "maceDirection", "stats" },
    Inventory = { "manual", "slots" },
    World = { "ray" },
    Bridge = { "upvalues" },
    Utils = { "getConfigValue", "isActive", "recordError" },
    Camera = { "manual" },
    Lifetime = { "scope" },
    Options = { "observe" },
  },
}
return Rocket
