-- [[ mcpgeometry ]]
--!optimize 2
local Geometry = {}
local units, world, players, weapons, boxes, shields, rules, gameConfig, collision
local scene, prediction
local storage, nextScan = nil, 0
local statCache = setmetatable({}, { __mode = "k" })
local statScopes = setmetatable({}, { __mode = "k" })
local statLifetime
local statAttributes =
  { VoxelWeapon = true, WeaponType = true, WeaponMaterial = true, SwordTier = true, AttackDamage = true, AttackSpeed = true, ReachBlocks = true }
local EMPTY = {}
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
  Geometry.teardown()
  statLifetime = deps.Lifetime.scope()
  units, world, players = deps.Units, deps.Utils.getWorkspace(), game:GetService("Players")
  scene = deps.World
  prediction = deps.Prediction
  storage, nextScan = game:GetService("ReplicatedStorage"), 0
  weapons, boxes, shields, rules, gameConfig, collision = nil, nil, nil, nil, nil, nil
  Geometry.ready()
  return true
end
function Geometry.teardown()
  if statLifetime then
    statLifetime.destroy()
    statLifetime = nil
  end
  table.clear(statCache)
  table.clear(statScopes)
end
function Geometry.stats(tool)
  if not tool or not Geometry.ready() then
    return EMPTY
  end
  local cached = statCache[tool]
  if cached then
    return cached
  end
  if statLifetime and not statScopes[tool] then
    local child = statLifetime.child()
    statScopes[tool] = child
    child.connect(tool.AttributeChanged, function(attribute)
      if statAttributes[attribute] then
        statCache[tool] = nil
      end
    end)
    child.connect(tool.Destroying, child.destroy)
    child.add(function()
      statScopes[tool], statCache[tool] = nil, nil
    end)
  end
  local value = weapons.Stats(tool)
  if value == nil then
    return EMPTY
  end
  local reach = value.reachBlocks or units.toBlocks(value.reach)
  cached = { type = value.type, speed = value.speed, reach = reach, damage = value.damage }
  statCache[tool] = cached
  return cached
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
  return kind == "sword" or kind == "axe" or Geometry.maceKind(snap.tool) == "breach" and (Geometry.grounded(snap) or Geometry.inWeb(snap))
end
function Geometry.blocking(character) return shields ~= nil and shields.IsBlocking(character) == true end
function Geometry.shieldBlocks(snap, value) return shields ~= nil and type(shields.Blocks) == "function" and shields.Blocks(value.character, snap.eye) == true end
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
function Geometry.gliding(snap) return snap.player:GetAttribute("LocalGliding") == true or snap.character:GetAttribute("Gliding") == true end
function Geometry.grounded(snap)
  local value = snap.character:GetAttribute("VoxelGrounded")
  return value == true or value == nil and snap.humanoid.FloorMaterial ~= Enum.Material.Air
end
function Geometry.inWeb(snap)
  if snap.inWeb == nil then
    snap.inWeb = snap.character:GetAttribute("InCobweb") == true or scene.inWeb(snap.root.Position)
  end
  return snap.inWeb
end
function Geometry.webs() return scene.webs() end
function Geometry.worldReach(tool) return units.toWorld(Geometry.stats(tool).reach or 3) end
-- Potions require current physical support, not a possibly stale grounded attribute.
function Geometry.potionGrounded(snap)
  if snap.potionSupport ~= nil then
    return snap.potionSupport
  end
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
    snap.potionSupport = false
    return false
  end
  Geometry.ready()
  if not collision or type(collision.Collect) ~= "function" or type(collision.Support) ~= "function" then
    snap.potionSupport = false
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
  snap.potionSupport = collision.Support(position, surfaces, 0.001) ~= nil
  return snap.potionSupport
end
function Geometry.windLanding(snap, window)
  if Geometry.potionGrounded(snap) then
    return 0
  end
  if
    not window
    or window <= 0
    or not collision
    or type(collision.Support) ~= "function"
    or type(collision.Collect) ~= "function"
    or Geometry.gliding(snap)
    or snap.root.AssemblyLinearVelocity.Y > 0
    or snap.humanoid.Jump
    or snap.humanoid.Sit
    or snap.humanoid.PlatformStand
    or snap.character:GetAttribute("LocalInWater") == true
    or snap.character:GetAttribute("InWater") == true
    or snap.character:GetAttribute("InLava") == true
  then
    return nil
  end
  local ray = scene.ray(snap, "landing")
  local overlap = OverlapParams.new()
  overlap.FilterType, overlap.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
  overlap.FilterDescendantsInstances = ray.FilterDescendantsInstances
  local actor = prediction.actor(snap.root, snap.character, nil, 0, ray, true)
  local limit = math.min(window, 0.4)
  for step = 1, math.ceil(limit / 0.025) do
    local time = math.min(step * 0.025, limit)
    local position = units.toWorld(actor.predict(time))
    local surfaces = collision.Collect(world, position, Vector3.zero, overlap)
    if collision.Support(position, surfaces, 0.001) ~= nil then
      return time
    end
  end
  return nil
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
  local maximum = (Geometry.stats(tool).reach or 3) + 2
  if relative:Dot(relative) > maximum * maximum then
    return nil
  end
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
function Geometry.reachableFrom(snap, value, tool, landing, opponentPosition)
  local future = table.clone(snap)
  local rootPosition = landing + units.offset(0, 1.25 + 3 / 64, 0)
  future.eye = boxes.Eye(rootPosition, snap.character:GetAttribute("Sneaking"))
  local opponent = table.clone(value)
  -- Geometry-only pose: the native hit boxes and terrain ray still decide reach.
  opponent.root = { Position = opponentPosition, CFrame = value.root.CFrame, Parent = value.root.Parent }
  return Geometry.direction(future, opponent, tool) ~= nil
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
  -- Use the actual hit box and reach from VoxelMeleeGeometry.Hit. The
  -- auto-smash helper's smaller body box and inward margins are not hit rules.
  local crouch = value.character:GetAttribute("Sneaking") == true
  local low = value.root.Position + Vector3.new(-1.28, -4.32, -1.28)
  local high = value.root.Position + Vector3.new(1.28, 2.62 - (crouch and 0.96 or 0), 1.28)
  local nearest = snap.eye:Max(low):Min(high)
  local center = (low + high) * 0.5
  local points = { nearest, nearest:Lerp(center, 0.001), Geometry.point(value.character, value.root), center }
  for _, point in ipairs(points) do
    local delta = point - snap.eye
    local direction = delta.Magnitude > 1e-6 and delta.Unit or Vector3.new(0, -1, 0)
    local distance = Geometry.hit(snap, value, tool, direction)
    if distance then
      return direction, point, distance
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
function Geometry.aerialMace(snap, target)
  if Geometry.stats(target.character:FindFirstChildOfClass("Tool")).type ~= "mace" then
    return false
  end
  local floor = world:Raycast(target.root.Position, units.offset(0, -3.75, 0), params(snap, true))
  return target.character:GetAttribute("VoxelGrounded") ~= true and (not floor or units.toBlocks(target.root.Position.Y - snap.root.Position.Y) > 2.5)
end
local function clearance(snap)
  if snap.clearance and snap.clearance.position == snap.root.Position then
    return snap.clearance.room
  end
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
  snap.clearance = { position = snap.root.Position, room = room }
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
    return snap.crystalRisk[1], snap.crystalRisk[2], snap.crystalRisk[3]
  end
  local crystalConfig = gameConfig and gameConfig.Items and gameConfig.Items.EndCrystal
  local power = tonumber(crystalConfig and crystalConfig.power) or 6
  -- Minecraft Wiki: entity range = 2 * power; the crystal blast starts at its feet.
  local radius, blockSize = units.toWorld(power * 2), units.toWorld(1)
  position = position or snap.root.Position
  local playerFeet = position - units.offset(0, 1.25, 0)
  local nearest, peakDamage = math.huge, 0
  local ray = params(snap, true)
  local overlap = OverlapParams.new()
  overlap.FilterType, overlap.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
  overlap.FilterDescendantsInstances = ray.FilterDescendantsInstances
  local function body(at)
    if collision then
      return collision.Body(at)
    end
    return { min = at - units.offset(0.3, 1.25, 0.3), max = at + units.offset(0.3, 0.55, 0.3) }
  end
  local function intersects(low, high, box)
    return box.max.X > low.X and box.min.X < high.X and box.max.Y > low.Y and box.min.Y < high.Y and box.max.Z > low.Z and box.min.Z < high.Z
  end
  local jump = units.toWorld(math.min(1, baseline and clearance(snap) or 1))
  local standing, jumping = body(position), body(position + Vector3.new(0, jump, 0))
  local crystals, known = {}, {}
  local function addCrystal(crystal)
    if not known[crystal] and crystal.Parent then
      local feet = crystal:GetAttribute("CrystalFeet")
      if typeof(feet) == "Vector3" then
        crystals[#crystals + 1], known[crystal] = feet, true
      end
    end
  end
  for _, crystal in ipairs(game:GetService("CollectionService"):GetTagged("EndCrystal")) do
    addCrystal(crystal)
  end
  local folder = world:FindFirstChild("EndCrystals")
  for _, crystal in ipairs(folder and folder:GetChildren() or {}) do
    addCrystal(crystal)
  end
  local blastRay = RaycastParams.new()
  blastRay.FilterType, blastRay.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
  blastRay.IgnoreWater = true
  local ignored = table.clone(ray.FilterDescendantsInstances)
  for crystal in pairs(known) do
    ignored[#ignored + 1] = crystal
  end
  blastRay.FilterDescendantsInstances = ignored
  local placementOverlap = OverlapParams.new()
  placementOverlap.FilterType, placementOverlap.RespectCanCollide = Enum.RaycastFilterType.Exclude, false
  placementOverlap.FilterDescendantsInstances = ignored
  local function placementClear(feet)
    local low, high = feet - units.offset(0.5 - 1 / 320, -1 / 320, 0.5 - 1 / 320), feet + units.offset(0.5 - 1 / 320, 2 - 1 / 320, 0.5 - 1 / 320)
    for _, part in ipairs(world:GetPartBoundsInBox(CFrame.new((low + high) * 0.5), high - low, placementOverlap)) do
      if part.CanCollide or part:GetAttribute("BlockKey") ~= nil then
        return false
      end
    end
    for _, otherFeet in ipairs(crystals) do
      if intersects(low, high, { min = otherFeet - units.offset(1, 0, 1), max = otherFeet + units.offset(1, 2, 1) }) then
        return false
      end
    end
    -- A player occupies the placement cells, even when parts have CanCollide off.
    if intersects(low, high, standing) and intersects(low, high, jumping) then
      return false
    end
    for _, character in ipairs(scene.characters(snap)) do
      if character ~= snap.character then
        local root = character:FindFirstChild("HumanoidRootPart")
        local human = character:FindFirstChildOfClass("Humanoid")
        if root and human and human.Health > 0 and intersects(low, high, body(root.Position)) then
          return false
        end
      end
    end
    return true
  end
  local function exposed(origin, box)
    -- Java exposure sampling uses the complete player collision box, not a fixed radius.
    local size = units.toBlocks(box.max - box.min)
    local sx, sy, sz = 1 / (size.X * 2 + 1), 1 / (size.Y * 2 + 1), 1 / (size.Z * 2 + 1)
    local ox, oz = (1 - math.floor(1 / sx) * sx) / 2, (1 - math.floor(1 / sz) * sz) / 2
    for x = 0, 1, sx do
      for y = 0, 1, sy do
        for z = 0, 1, sz do
          local sample = box.min + (box.max - box.min) * Vector3.new(x, y, z) + units.offset(ox, 0, oz)
          local offset = origin - sample
          local hit = world:Raycast(sample, offset, blastRay)
          if hit and hit.Distance < offset.Magnitude - units.toWorld(1 / 320) then
            return false
          end
        end
      end
    end
    return true
  end
  local function dangerous(feet)
    local height = units.toBlocks(feet.Y - playerFeet.Y)
    if height < -1 / 64 or height > 1 + 1 / 64 then
      return
    end
    local origin = feet
    for _, box in ipairs({ standing, jumping }) do
      local entityFeet = Vector3.new((box.min.X + box.max.X) * 0.5, box.min.Y, (box.min.Z + box.max.Z) * 0.5)
      local distance = (entityFeet - origin).Magnitude ^ 2
      if distance < nearest and distance <= radius * radius and exposed(origin, box) then
        local impact = math.clamp(1 - math.sqrt(distance) / radius, 0, 1)
        local damage = 7 * power * (impact * impact + impact) + 1
        -- Fully blocked/edge impacts deal only the minimum 1 damage, not a full-exposure hit.
        if damage > 1 then
          nearest, peakDamage = distance, damage
        end
      end
    end
  end
  for _, feet in ipairs(crystals) do
    dangerous(feet)
  end
  local seen, sites = {}, {}
  for _, block in ipairs(world:GetPartBoundsInRadius(position, radius + units.toWorld(2), overlap)) do
    local key = string.lower(tostring(block:GetAttribute("BlockKey") or block.Name))
    if key ~= "obsidian" then
      continue
    end
    local half = block.Size * 0.5
    local top = block.Position.Y + half.Y
    local height = units.toBlocks(top - playerFeet.Y)
    if height < -1 / 64 or height > 1 + 1 / 64 then
      continue
    end
    local left = math.max(math.floor((block.Position.X - half.X) / blockSize), math.floor((position.X - radius) / blockSize))
    local right = math.min(math.ceil((block.Position.X + half.X) / blockSize) - 1, math.floor((position.X + radius) / blockSize))
    local back = math.max(math.floor((block.Position.Z - half.Z) / blockSize), math.floor((position.Z - radius) / blockSize))
    local front = math.min(math.ceil((block.Position.Z + half.Z) / blockSize) - 1, math.floor((position.Z + radius) / blockSize))
    for x = left, right do
      for z = back, front do
        local id = tostring(x) .. ":" .. tostring(top) .. ":" .. tostring(z)
        if not seen[id] then
          seen[id] = true
          local feet = Vector3.new((x + 0.5) * blockSize, top, (z + 0.5) * blockSize)
          sites[#sites + 1] = feet
        end
      end
    end
  end
  local function horizontalDistance(feet)
    local dx, dz = feet.X - position.X, feet.Z - position.Z
    return dx * dx + dz * dz
  end
  table.sort(sites, function(a, b) return horizontalDistance(a) < horizontalDistance(b) end)
  for _, feet in ipairs(sites) do
    -- A farther horizontal candidate cannot beat an already verified full-exposure hit.
    if horizontalDistance(feet) >= nearest then
      break
    end
    if placementClear(feet) then
      dangerous(feet)
    end
  end
  local danger = nearest < math.huge
  if baseline then
    snap.crystalRisk = { danger, nearest, peakDamage }
  end
  return danger, nearest, peakDamage
end
function Geometry.pearlSafe(snap, landing)
  if scene.inWeb(landing + units.offset(0, 1.25 + 3 / 64, 0)) then
    return false
  end
  local currentRisk, currentDistance = Geometry.jumpRisk(snap)
  local destinationRisk, destinationDistance = Geometry.jumpRisk(snap, landing + units.offset(0, 1.25, 0))
  return not destinationRisk or currentRisk and destinationDistance >= currentDistance
end
Geometry.__contract = {
  provides = {
    "setup",
    "teardown",
    "ready",
    "stats",
    "maceKind",
    "windCharge",
    "allowed",
    "eye",
    "gliding",
    "grounded",
    "inWeb",
    "webs",
    "worldReach",
    "potionGrounded",
    "windLanding",
    "falling",
    "visible",
    "point",
    "hit",
    "direction",
    "reachableFrom",
    "incoming",
    "aerialMace",
    "maceDirection",
    "aimed",
    "jumpRisk",
    "pearlSafe",
    "headroom",
    "criticalWindow",
    "melee",
    "swordMode",
    "blocking",
    "shieldBlocks",
  },
  requires = { Units = "mcpunits", Utils = "utils", World = "mcpworld", Prediction = "mcpmotion", Lifetime = "lifetime" },
  requiresMethods = {
    World = { "ray", "characters", "inWeb", "webs" },
    Lifetime = { "scope" },
    Prediction = { "actor" },
    Units = { "toWorld", "toBlocks", "offset" },
    Utils = { "getWorkspace" },
  },
}
return Geometry
