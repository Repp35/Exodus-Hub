-- [[ mcpgeometry ]]
--!optimize 2
local Geometry = {}
local units, world, players, weapons, boxes, shields, rules, gameConfig, collision
local scene
local storage, nextScan = nil, 0
local function library(name, methods)
  local source = storage:FindFirstChild(name)
  if not source then
    return nil
  end
  local value = require(source)
  if type(value) ~= "table" then
    error("MCPvP: API inválida: " .. name)
  end
  for _, method in ipairs(methods) do
    if value[method] == nil then
      return nil
    end
    if type(value[method]) ~= "function" then
      error("MCPvP: API inválida: " .. name .. "." .. method)
    end
  end
  return value
end
function Geometry.ready()
  local now = os.clock()
  if now >= nextScan then
    nextScan = now + 0.5
    weapons = weapons or library("VoxelWeapons", { "Stats" })
    boxes = boxes or library("VoxelMeleeGeometry", { "Hit", "Box", "Eye" })
    shields = shields or library("ShieldRules", { "IsBlocking" })
    rules = rules or library("SpawnBowRules", { "CanShoot" })
    gameConfig = gameConfig or library("GameConfig", {})
    collision = collision or library("VoxelBlockCollision", { "Body" })
  end
  return weapons ~= nil and boxes ~= nil
end
function Geometry.setup(deps)
  units, world, players = deps.Units, deps.Utils.getWorkspace(), game:GetService("Players")
  scene = deps.World
  storage, nextScan = game:GetService("ReplicatedStorage"), 0
  weapons, boxes, shields, rules, gameConfig, collision = nil, nil, nil, nil, nil, nil
  Geometry.ready()
  return true
end
function Geometry.stats(tool)
  if not tool or not Geometry.ready() then
    return {}
  end
  local value = weapons.Stats(tool)
  if value == nil then
    return {}
  end
  return { type = value.type, speed = value.speed, reach = value.reachBlocks or units.toBlocks(value.reach), damage = value.damage }
end
function Geometry.maceKind(tool)
  if not tool or Geometry.stats(tool).type ~= "mace" then
    return nil
  end
  if (tonumber(tool:GetAttribute("WindBurst")) or 0) > 0 then
    return "wind"
  end
  if (tonumber(tool:GetAttribute("Breach")) or 0) > 0 then
    return "breach"
  end
  return nil
end
function Geometry.windCharge(tool) return tool and tool:GetAttribute("ClassItem") == "WindCharge" end
function Geometry.melee(tool)
  if not tool then
    return false
  end
  local kind = Geometry.stats(tool).type
  return kind == "sword" or kind == "axe" or Geometry.maceKind(tool) == "breach"
end
function Geometry.swordMode(snap)
  local kind = Geometry.stats(snap.tool).type
  return kind == "sword" or kind == "axe" or Geometry.maceKind(snap.tool) == "breach" and Geometry.grounded(snap)
end
function Geometry.blocking(character) return shields ~= nil and shields.IsBlocking(character) == true end
function Geometry.allowed(character)
  if rules then
    return rules.CanShoot(character)
  end
  if not character or character:GetAttribute("ArenaProtected") == true or character:GetAttribute("DuelCombatActive") == false then
    return false
  end
  local player = players:GetPlayerFromCharacter(character)
  return player
    and player:GetAttribute("InArena") == true
    and player:GetAttribute("ArenaProtected") ~= true
    and player:GetAttribute("DuelCombatActive") ~= false
end
function Geometry.eye(root, character) return boxes.Eye(root.Position, character:GetAttribute("Sneaking")) end
function Geometry.grounded(snap)
  local value = snap.character:GetAttribute("VoxelGrounded")
  return value == true or value == nil and snap.humanoid.FloorMaterial ~= Enum.Material.Air
end
-- Potions require current physical support, not a possibly stale grounded attribute.
function Geometry.potionGrounded(snap)
  if
    not Geometry.grounded(snap)
    or math.abs(snap.root.AssemblyLinearVelocity.Y) > units.toWorld(1 / 32)
    or snap.humanoid.Jump
    or snap.humanoid.Sit
    or snap.humanoid.PlatformStand
    or snap.character:GetAttribute("Gliding") == true
    or snap.player:GetAttribute("LocalGliding") == true
    or snap.character:GetAttribute("LocalInWater") == true
    or snap.character:GetAttribute("InWater") == true
    or snap.character:GetAttribute("InLava") == true
  then
    return false
  end
  Geometry.ready()
  if not collision or type(collision.Collect) ~= "function" or type(collision.Support) ~= "function" then
    return false
  end
  local ignored = table.clone(scene.characters(snap))
  ignored[#ignored + 1] = snap.character
  if snap.camera then
    ignored[#ignored + 1] = snap.camera
  end
  local overlap = OverlapParams.new()
  overlap.FilterType = Enum.RaycastFilterType.Exclude
  overlap.FilterDescendantsInstances = ignored
  overlap.RespectCanCollide = true
  local position = snap.root.Position
  local surfaces = collision.Collect(world, position, Vector3.zero, overlap)
  return collision.Support(position, surfaces, 0.001) ~= nil
end
function Geometry.falling(snap)
  return not Geometry.grounded(snap)
    and (tonumber(snap.character:GetAttribute("LocalFallDistance")) or 0) > 0
    and units.toBlocks(snap.root.AssemblyLinearVelocity.Y) < -1 / 32
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
    and snap.player:GetAttribute("LocalGliding") ~= true
    and snap.character:GetAttribute("Gliding") ~= true
end
local function params(snap, actors) return scene.ray(snap, actors and "melee" or "visibility") end
function Geometry.visible(snap, point, character, origin)
  origin = origin or snap.eye
  local hit = world:Raycast(origin, point - origin, params(snap, false))
  return not hit or character and hit.Instance:IsDescendantOf(character)
end
-- Sweep the body corridor as well as the eye ray before committing to flight.
function Geometry.flightClear(snap, point, character)
  local origin = snap.root.Position
  local flat = (point - origin) * Vector3.new(1, 0, 1)
  local side = flat.Magnitude > 0.001 and Vector3.new(-flat.Z, 0, flat.X).Unit * units.toWorld(0.35) or units.offset(0.35, 0, 0)
  for _, offset in ipairs({ Vector3.zero, side, -side, units.offset(0, 0.65, 0), units.offset(0, -0.65, 0) }) do
    if not Geometry.visible(snap, point + offset, character, origin + offset) then
      return false
    end
  end
  return true
end
function Geometry.point(character, root)
  local rear = Vector3.zero
  if shields and shields.IsBlocking(character) then
    rear = -root.CFrame.LookVector * Vector3.new(1, 0, 1) * units.toWorld(0.25)
  end
  return root.Position + units.offset(0, character:GetAttribute("Sneaking") and 3 / 64 or 5 / 32, 0) + rear
end
function Geometry.hit(snap, target, tool, direction, horizontalMargin)
  if not Geometry.allowed(target.character) or target.humanoid.Health <= 0 then
    return nil
  end
  local reach = units.toWorld(Geometry.stats(tool).reach or 3)
  local margin = Geometry.maceKind(tool) == "wind" and units.toWorld(math.clamp(horizontalMargin or 0, 0, 0.15)) or 0
  local distance = boxes.Hit(snap.eye, direction, target.root.Position, target.character:GetAttribute("Sneaking"), reach + margin)
  if distance and distance > reach then
    local offset = direction * distance
    local horizontal = (offset * Vector3.new(1, 0, 1)).Magnitude
    if math.abs(offset.Y) > reach or horizontal > math.sqrt(math.max(0, reach * reach - offset.Y * offset.Y)) + margin then
      return nil
    end
  end
  if not distance then
    return nil
  end
  local obstruction = world:Raycast(snap.eye, direction * distance, params(snap, true))
  if obstruction and obstruction.Distance < distance - units.toWorld(1 / 320) then
    return nil
  end
  local function closer(character)
    if character == snap.character or character == target.character then
      return false
    end
    local human, root = character:FindFirstChildOfClass("Humanoid"), character:FindFirstChild("HumanoidRootPart")
    if not human or human.Health <= 0 or not root then
      return false
    end
    local other = boxes.Hit(snap.eye, direction, root.Position, character:GetAttribute("Sneaking"), distance)
    return other ~= nil and other < distance
  end
  for _, character in ipairs(scene.characters(snap)) do
    if closer(character) then
      return nil
    end
  end
  local bots = world:FindFirstChild("ArenaPvPBots")
  if bots then
    for _, character in ipairs(bots:GetChildren()) do
      if closer(character) then
        return nil
      end
    end
  end
  local crystals = world:FindFirstChild("EndCrystals")
  if crystals then
    for _, crystal in ipairs(crystals:GetChildren()) do
      local feet = crystal:GetAttribute("CrystalFeet")
      if typeof(feet) == "Vector3" then
        local other = boxes.Box(snap.eye, direction, feet - units.offset(1, 0, 1), feet + units.offset(1, 2, 1), distance)
        if other and other < distance then
          return nil
        end
      end
    end
  end
  return units.toBlocks(distance)
end
function Geometry.direction(snap, target, tool, horizontalMargin)
  if not target or not target.character.Parent or not target.root.Parent then
    return nil
  end
  local relative = units.toBlocks(snap.eye - target.root.Position)
  local crouch = target.character:GetAttribute("Sneaking") and 0.3 or 0
  local points = {
    Geometry.point(target.character, target.root),
    target.root.Position
      + units.toWorld(Vector3.new(math.clamp(relative.X, -3 / 8, 3 / 8), math.clamp(relative.Y, -1.25, 0.18 - crouch), math.clamp(relative.Z, -3 / 8, 3 / 8))),
    target.root.Position + units.offset(0, 0.5 - crouch, 0),
  }
  for _, point in ipairs(points) do
    local delta = point - snap.eye
    if delta.Magnitude > 0.001 and Geometry.hit(snap, target, tool, delta.Unit, horizontalMargin) then
      return delta.Unit, point
    end
  end
  return nil
end
function Geometry.maceDirection(snap, value, tool, lead)
  if not value or not value.character.Parent or not value.root.Parent then
    return nil
  end
  if lead and lead > 0 then
    -- One native attack interval, never additional reach or invented telemetry.
    lead = math.min(lead, 1 / 15)
    local ownVelocity, otherVelocity = snap.root.AssemblyLinearVelocity, value.root.AssemblyLinearVelocity
    if (value.root.Position - snap.eye):Dot(ownVelocity - otherVelocity) <= 0 then
      return nil
    end
    local offset = ownVelocity * lead
    if offset.Magnitude > 0.001 and world:Raycast(snap.eye, offset, params(snap, true)) then
      return nil
    end
    snap = table.clone(snap)
    snap.eye += offset
    value = table.clone(value)
    value.root = { Position = value.root.Position + otherVelocity * lead, Parent = value.root.Parent }
  end
  -- VoxelCombatClient.autoSmashTarget: body box, reach - 0.3, inward blends.
  -- The old ray touched the expanded hitbox edge and left no replication margin.
  local crouch = value.character:GetAttribute("Sneaking") == true
  local low = value.root.Position + Vector3.new(-0.96, -4, -0.96)
  local high = value.root.Position + Vector3.new(0.96, 2.3 - (crouch and 0.96 or 0), 0.96)
  local nearest = snap.eye:Max(low):Min(high)
  local reach = units.toWorld(Geometry.stats(tool).reach or 3)
  if (nearest - snap.eye).Magnitude > reach + 0.32 then
    return nil
  end
  local center = (low + high) * 0.5
  -- Prefer the native inward margin, then use the legal outer window if that is all that remains.
  for _, margin in ipairs({ 0.1, 0 }) do
    for _, blend in ipairs({ 0.4, 0.15, 0.7, 0.05 }) do
      local point = nearest:Lerp(center, blend)
      local delta = point - snap.eye
      if delta.Magnitude > 0.05 then
        local direction = delta.Unit
        local hit = boxes.Hit(snap.eye, direction, value.root.Position, crouch, reach - margin)
        if hit then
          local distance = Geometry.hit(snap, value, tool, direction)
          if distance then
            return direction, point, distance
          end
        end
      end
    end
  end
  return nil
end
function Geometry.aimed(snap, value)
  local origin = snap.camera.CFrame.Position
  return boxes.Hit(
    origin,
    snap.camera.CFrame.LookVector,
    value.root.Position,
    value.character:GetAttribute("Sneaking"),
    (value.root.Position - origin).Magnitude + units.toWorld(3)
  ) ~= nil
end
function Geometry.incoming(snap, target)
  local eye = Geometry.eye(target.root, target.character)
  local aim = target.player:GetAttribute("FrontCameraAimDirection")
  if typeof(aim) ~= "Vector3" or aim.Magnitude < 0.001 then
    aim = target.root.CFrame.LookVector
  end
  if aim.Magnitude < 0.001 then
    return false
  end
  local reach = Geometry.stats(target.character:FindFirstChildOfClass("Tool")).reach or 3
  local distance = boxes.Hit(eye, aim.Unit, snap.root.Position, snap.character:GetAttribute("Sneaking"), units.toWorld(reach))
  if not distance then
    return false
  end
  local obstruction = world:Raycast(eye, aim.Unit * distance, params(snap, true))
  return not obstruction or obstruction.Distance >= distance - units.toWorld(1 / 320)
end
function Geometry.maceReady(snap)
  return not Geometry.grounded(snap)
    and snap.root.AssemblyLinearVelocity.Y < 0
    and not snap.humanoid.Sit
    and not snap.humanoid.PlatformStand
    and snap.character:GetAttribute("LocalInWater") ~= true
    and snap.character:GetAttribute("InWater") ~= true
    and snap.character:GetAttribute("InLava") ~= true
    and snap.character:GetAttribute("Gliding") ~= true
    and snap.player:GetAttribute("LocalGliding") ~= true
end
function Geometry.aerialMace(snap, target)
  if Geometry.stats(target.character:FindFirstChildOfClass("Tool")).type ~= "mace" then
    return false
  end
  local floor = world:Raycast(target.root.Position, units.offset(0, -3.75, 0), params(snap, true))
  return target.character:GetAttribute("VoxelGrounded") ~= true and (not floor or units.toBlocks(target.root.Position.Y - snap.root.Position.Y) > 2.5)
end
local function clearance(snap)
  local ray, room = params(snap, true), 1.3
  local body = collision and collision.Body(snap.root.Position)
  local topY = body and body.max.Y or snap.root.Position.Y + units.toWorld(0.55)
  local topCenter = Vector3.new(snap.root.Position.X, topY, snap.root.Position.Z)
  for _, offset in ipairs({ Vector3.zero, Vector3.new(0.29, 0, 0.29), Vector3.new(-0.29, 0, 0.29), Vector3.new(0.29, 0, -0.29), Vector3.new(-0.29, 0, -0.29) }) do
    local top = topCenter + units.toWorld(offset)
    local hit = world:Raycast(top, units.offset(0, 1.36, 0), ray)
    if hit then
      room = math.min(room, math.max(0, units.toBlocks(hit.Distance) - 1 / 320))
    end
  end
  return room
end
function Geometry.headroom(snap) return clearance(snap) >= 1.3 - 1 / 320 end
function Geometry.criticalWindow(snap)
  local room = clearance(snap)
  if room <= 1 / 320 then
    return nil
  end
  -- Tiny gaps can contain the whole fall between frames: charge before requesting jump.
  if room < 0.15 then
    return 0
  end
  local height, velocity = 0, 8.4
  for tick = 1, 12 do
    if math.abs(velocity) < 0.06 then
      velocity = 0
    end
    if velocity <= 0 then
      return tick * 0.05
    end
    if height + velocity * 0.05 >= room then
      return (tick + 1) * 0.05
    end
    height += velocity * 0.05
    velocity = (velocity - 1.6) * 0.98
  end
  return 0.3
end
function Geometry.jumpRisk(snap, position)
  local baseline = position == nil
  if baseline and snap.crystalRisk then
    return snap.crystalRisk[1], snap.crystalRisk[2]
  end
  local crystalConfig = gameConfig and gameConfig.Items and gameConfig.Items.EndCrystal
  local power = tonumber(crystalConfig and crystalConfig.power) or 6
  power = power > 0 and power < math.huge and power or 6
  -- Vanilla power-6 crystals can damage within 12 blocks. Cover the full body and jump.
  local radius = units.toWorld(power * 2 + 1 / 320)
  position = position or snap.root.Position
  local nearest = math.huge
  local bodyLow = position - units.offset(0.3, 1.25, 0.3)
  local bodyHigh = position + units.offset(0.3, 2.05, 0.3)
  local function dangerous(low, high)
    local dx = math.max(low.X - bodyHigh.X, bodyLow.X - high.X, 0)
    local dy = math.max(low.Y - bodyHigh.Y, bodyLow.Y - high.Y, 0)
    local dz = math.max(low.Z - bodyHigh.Z, bodyLow.Z - high.Z, 0)
    nearest = math.min(nearest, dx * dx + dy * dy + dz * dz)
    return nearest <= radius * radius
  end
  local crystals = game:GetService("CollectionService"):GetTagged("EndCrystal")
  local folder = world:FindFirstChild("EndCrystals")
  if folder then
    for _, crystal in ipairs(folder:GetChildren()) do
      crystals[#crystals + 1] = crystal
    end
  end
  for _, crystal in ipairs(crystals) do
    local feet = crystal:GetAttribute("CrystalFeet")
    if crystal.Parent and typeof(feet) == "Vector3" then
      dangerous(feet, feet + units.offset(0, 1, 0))
    end
  end
  local overlap = OverlapParams.new()
  overlap.FilterType = Enum.RaycastFilterType.Exclude
  overlap.FilterDescendantsInstances = params(snap, true).FilterDescendantsInstances
  for _, block in ipairs(world:GetPartBoundsInRadius(position, radius + units.toWorld(3.5), overlap)) do
    local key = string.lower(tostring(block:GetAttribute("BlockKey") or block.Name))
    if key == "obsidian" then
      local half = block.Size * 0.5
      local low = block.Position + Vector3.new(-half.X, half.Y, -half.Z)
      local high = block.Position + Vector3.new(half.X, half.Y + units.toWorld(1), half.Z)
      dangerous(low, high)
    end
  end
  local danger = nearest <= radius * radius
  if baseline then
    snap.crystalRisk = { danger, nearest }
  end
  return danger, nearest
end
function Geometry.pearlSafe(snap, landing)
  local currentRisk, currentDistance = Geometry.jumpRisk(snap)
  local destinationRisk, destinationDistance = Geometry.jumpRisk(snap, landing + units.offset(0, 1.25, 0))
  return not destinationRisk or currentRisk and destinationDistance >= currentDistance
end
Geometry.__contract = {
  provides = {
    "setup",
    "ready",
    "stats",
    "maceKind",
    "windCharge",
    "allowed",
    "eye",
    "grounded",
    "potionGrounded",
    "falling",
    "visible",
    "flightClear",
    "point",
    "hit",
    "direction",
    "incoming",
    "aerialMace",
    "maceReady",
    "maceDirection",
    "aimed",
    "jumpRisk",
    "pearlSafe",
    "headroom",
    "criticalWindow",
    "melee",
    "swordMode",
    "blocking",
  },
  requires = { Units = "mcpunits", Utils = "utils", World = "mcpworld" },
  requiresMethods = { World = { "ray", "characters" }, Units = { "toWorld", "toBlocks", "offset" }, Utils = { "getWorkspace" } },
}
return Geometry
