-- [[ mcpaerial ]]
--!optimize 2
local Aerial = {}
local native, geometry, inventory, units, players
local owned
local FLAT = Vector3.new(1, 0, 1)
function Aerial.setup(deps)
  native, geometry, inventory, units = deps.Native, deps.Geometry, deps.Inventory, deps.Units
  players = game:GetService("Players")
  return true
end
function Aerial.mace(snap, bounce)
  local slots, best, rank = inventory.slots(), nil, -math.huge
  for slot = 1, 9 do
    local tool = slots and slots[slot]
    if tool and tool.Parent and geometry.stats(tool).type == "mace" and (tonumber(tool:GetAttribute("Density")) or 0) > 0 then
      local wind = tonumber(tool:GetAttribute("WindBurst")) or 0
      local score = wind * 100 + (tonumber(tool:GetAttribute("Density")) or 0) + (tool == snap.tool and 0.5 or 0)
      if (not bounce or wind > 0) and score > rank then
        best, rank = tool, score
      end
    end
  end
  return best
end
function Aerial.target(snap, player, range)
  local character = player and player.Character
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
  local distance = units.distance(root.Position, snap.root.Position)
  return distance <= range and { player = player, character = character, root = root, humanoid = human, distance = distance } or nil
end
function Aerial.feasible(snap, value)
  if not value or not value.root.Parent or not geometry.exposed(snap, value) then
    return false
  end
  return geometry.visible(snap, Aerial.point(value, 0, true), value.character)
end
function Aerial.point(value, lead, head)
  local velocity = value.root.AssemblyLinearVelocity
  if velocity.Magnitude > units.toWorld(80) then
    velocity = Vector3.zero
  end
  local crouch = value.character:GetAttribute("Sneaking") and 0.3 or 0
  return value.root.Position + velocity * math.clamp(lead or 0, 0, 0.5) + units.offset(0, (head and 0.5 or 0.15) - crouch, 0)
end
function Aerial.horizontal(snap, value) return units.toBlocks((snap.root.Position - value.root.Position) * FLAT).Magnitude end
function Aerial.distance(snap, value)
  local crouch = value.character:GetAttribute("Sneaking") and 0.3 or 0
  local low = value.root.Position + units.offset(-0.4, -1.35, -0.4)
  local high = value.root.Position + units.offset(0.4, 0.82 - crouch, 0.4)
  return units.distance(snap.eye, snap.eye:Max(low):Min(high))
end
function Aerial.nearest(snap, horizontalLimit)
  local nearest, distance = nil, math.huge
  for _, player in ipairs(players:GetPlayers()) do
    local value = Aerial.target(snap, player, math.huge)
    if value and value.root.Position.Y < snap.root.Position.Y and Aerial.horizontal(snap, value) <= horizontalLimit then
      local gap = Aerial.distance(snap, value)
      if gap < distance and Aerial.feasible(snap, value) then
        nearest, distance = value, gap
      end
    end
  end
  return nearest
end
function Aerial.choose(snap, range, cone, preferred, maxGap, strict)
  if preferred then
    local value = Aerial.target(snap, preferred.player, range)
    return value
        and value.character == preferred.character
        and Aerial.feasible(snap, value)
        and (not maxGap or Aerial.distance(snap, value) <= maxGap)
        and value
      or nil
  end
  local look, best, score = native.realAim(snap), nil, math.cos(math.rad(cone or 35))
  local nearest, distance = nil, math.huge
  for _, player in ipairs(players:GetPlayers()) do
    local value = Aerial.target(snap, player, range)
    if
      value
      and Aerial.feasible(snap, value)
      and geometry.visible(snap, Aerial.point(value, 0, true), value.character)
      and (not maxGap or Aerial.distance(snap, value) <= maxGap)
    then
      local horizontal = Aerial.horizontal(snap, value)
      if horizontal < distance then
        nearest, distance = value, horizontal
      end
      local point = Aerial.point(value, 0, true)
      local delta = point - snap.eye
      local rank = delta.Magnitude > 0.001 and look:Dot(delta.Unit) or -1
      if rank > score and (not maxGap or Aerial.distance(snap, value) <= maxGap) and geometry.visible(snap, point, value.character) then
        best, score = value, rank
      end
    end
  end
  return best or not strict and nearest or nil
end
-- ItemClient checks the local glide state, not the delayed server attribute.
function Aerial.gliding(snap)
  return snap.character:GetAttribute("ArmorChest") == "Elytra" and snap.player:GetAttribute("LocalGliding") == true
end
function Aerial.acquire(snap, limit, preferred)
  if preferred then
    local value = Aerial.target(snap, preferred.player, math.huge)
    if value and value.character == preferred.character and Aerial.horizontal(snap, value) <= limit and Aerial.feasible(snap, value) then
      return value
    end
  end
  local look = native.realAim(snap)
  local aimed, aimedDot, nearest, distance = nil, math.cos(math.rad(20)), nil, math.huge
  for _, player in ipairs(players:GetPlayers()) do
    local value = Aerial.target(snap, player, math.huge)
    if value and Aerial.horizontal(snap, value) <= limit and Aerial.feasible(snap, value) then
      local gap = Aerial.distance(snap, value)
      if gap < distance then
        nearest, distance = value, gap
      end
      local delta = Aerial.point(value, 0, false) - snap.eye
      local dot = delta.Magnitude > 0.001 and look:Dot(delta.Unit) or -1
      if dot > aimedDot then
        aimed, aimedDot = value, dot
      end
    end
  end
  return aimed or nearest
end
function Aerial.armour(snap, elytra)
  local chest = snap.character:GetAttribute("ArmorChest")
  if elytra and chest == "Elytra" or not elytra and (tonumber(chest) or 0) > 0 then
    return true
  end
  local tool = native.find(snap, elytra and "SwapElytra" or "SwapChestplate", true)
  if tool then
    native.use(snap, tool, native.realAim(snap))
  end
  return false
end
function Aerial.hasArmour(snap, elytra)
  local chest = snap.character:GetAttribute("ArmorChest")
  return (elytra and chest == "Elytra" or not elytra and (tonumber(chest) or 0) > 0)
    or native.find(snap, elytra and "SwapElytra" or "SwapChestplate", true) ~= nil
end
function Aerial.release()
  if not owned then
    return
  end
  local value = owned
  owned = nil
  if value.player:GetAttribute("FrontCameraAimDirection") == value.direction then
    value.player:SetAttribute("FrontCameraAimDirection", value.beforeDirection)
  end
  if value.player:GetAttribute("FrontCameraAimCFrame") == value.frame then
    value.player:SetAttribute("FrontCameraAimCFrame", value.beforeFrame)
  end
end
function Aerial.aim(snap, direction, dt, speed, point)
  if not direction or direction.Magnitude < 0.001 then
    return false
  end
  direction = direction.Unit
  local frame = snap.camera.CFrame
  local cameraDirection = point and point - frame.Position or direction
  if cameraDirection.Magnitude < 0.001 then
    return false
  end
  cameraDirection = cameraDirection.Unit
  local angle = math.acos(math.clamp(frame.LookVector:Dot(cameraDirection), -1, 1))
  local axis = frame.LookVector:Cross(cameraDirection)
  if axis.Magnitude < 1e-6 then
    axis = frame.UpVector
  end
  local turn = math.min(angle, math.rad(speed or 900) * math.clamp(dt or 1 / 60, 0, 1 / 15))
  snap.camera.CFrame = CFrame.new(frame.Position) * CFrame.fromAxisAngle(axis.Unit, turn) * frame.Rotation
  if not owned or owned.character ~= snap.character then
    Aerial.release()
    owned = {
      player = snap.player,
      character = snap.character,
      beforeDirection = snap.player:GetAttribute("FrontCameraAimDirection"),
      beforeFrame = snap.player:GetAttribute("FrontCameraAimCFrame"),
    }
  end
  local looking = snap.camera.CFrame.LookVector
  -- Preserve visible aiming: don't advertise the desired direction before the camera arrives.
  local aligned = looking:Dot(cameraDirection) > math.cos(math.rad(1))
  owned.direction = aligned and direction or looking
  local up = math.abs(owned.direction.Y) > 0.98 and Vector3.new(0, 0, 1) or Vector3.yAxis
  owned.frame = CFrame.lookAt(snap.eye, snap.eye + owned.direction, up)
  snap.player:SetAttribute("FrontCameraAimDirection", owned.direction)
  snap.player:SetAttribute("FrontCameraAimCFrame", owned.frame)
  return aligned
end
function Aerial.intercept(snap, value)
  local position, velocity = units.toBlocks(snap.root.Position), units.toBlocks(snap.root.AssemblyLinearVelocity)
  local targetPosition, targetVelocity = units.toBlocks(value.root.Position), units.toBlocks(value.root.AssemblyLinearVelocity)
  local best, at = math.huge, 0
  local eyeOffset = units.toBlocks(snap.eye - snap.root.Position)
  for tick = 1, 70 do
    local time = tick * 0.05
    local expected = targetPosition + targetVelocity * math.min(time, 0.65)
    local gap = (expected - position) * FLAT
    local steering = gap.Magnitude > 0.05 and gap.Unit * 0.392 or Vector3.zero
    position += velocity * 0.05
    velocity = (velocity + steering) * FLAT * 0.91 + Vector3.yAxis * ((velocity.Y - 1.6) * 0.98)
    local eye = position + eyeOffset
    local near = eye:Max(expected + Vector3.new(-0.3, -1.25, -0.3)):Min(expected + Vector3.new(0.3, 0.72, 0.3))
    local distance = (near - eye).Magnitude
    if velocity.Y < 0 and distance < best then
      best, at = distance, time
    end
    if position.Y < expected.Y - 1.25 then
      break
    end
  end
  return best <= 2.75, at, best
end
Aerial.__contract = {
  provides = {
    "setup",
    "mace",
    "target",
    "feasible",
    "point",
    "horizontal",
    "distance",
    "choose",
    "nearest",
    "acquire",
    "gliding",
    "armour",
    "hasArmour",
    "release",
    "aim",
    "intercept",
  },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Inventory = "mcpinventory", Units = "mcpunits" },
  requiresMethods = {
    Native = { "realAim", "find", "use" },
    Geometry = { "stats", "allowed", "visible", "exposed" },
    Inventory = { "slots" },
    Units = { "toWorld", "toBlocks", "offset", "distance" },
  },
}
return Aerial
