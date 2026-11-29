-- [[ mcprocketplan ]]
--!optimize 2
-- Visibility and body clearance are requirements; view, distance and PvP are scores.
local Plan = {}
local geometry, units, scene, target, world, players
local gaze, observedAt, observer = {}, nil, nil
local FLAT = Vector3.new(1, 0, 1)
function Plan.setup(deps)
  geometry, units, scene, target = deps.Geometry, deps.Units, deps.World, deps.Target
  world, players = deps.Utils.getWorkspace(), game:GetService("Players")
  return true
end
function Plan.reset()
  gaze, observedAt, observer = {}, nil, nil
end
local function candidate(snap, player)
  local character = player and player.Character
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local human = character and character:FindFirstChildOfClass("Humanoid")
  if
    player == snap.player
    or not player
    or player.Parent ~= players
    or not root
    or not human
    or human.Health <= 0
    or character:FindFirstChildOfClass("ForceField")
    or not geometry.allowed(character)
  then
    return nil
  end
  local point = geometry.point(character, root)
  if not geometry.visible(snap, point, character) then
    return nil
  end
  return {
    player = player,
    character = character,
    root = root,
    humanoid = human,
    point = point,
    distance = units.distance(root.Position, snap.root.Position),
  }
end
function Plan.observe(snap)
  if observer ~= snap.character then
    Plan.reset()
    observer = snap.character
  end
  if observedAt and snap.now - observedAt < 0.05 then
    return
  end
  local dt = math.clamp(snap.now - (observedAt or snap.now), 0, 0.1)
  observedAt = snap.now
  for character, value in pairs(gaze) do
    value.weight = math.max(0, value.weight - dt * 0.35)
    if not character.Parent or snap.now - value.at > 6 then
      gaze[character] = nil
    end
  end
  for _, player in ipairs(players:GetPlayers()) do
    local value = candidate(snap, player)
    local delta = value and value.point - snap.eye
    if delta and delta.Magnitude > 0.001 and snap.camera.CFrame.LookVector:Dot(delta.Unit) >= 0.97 then
      local entry = gaze[value.character] or { weight = 0 }
      entry.weight, entry.at = math.min(2, entry.weight + dt * 1.35), snap.now
      gaze[value.character] = entry
    end
  end
end
function Plan.clear(snap, from, to)
  local delta = to - from
  if delta.Magnitude < 0.01 then
    return true
  end
  -- The native voxel body is 1.92 x 5.76 studs, with feet four studs below root.
  local offset, size = Vector3.new(0, -1.12, 0), Vector3.new(1.90, 5.72, 1.90)
  return world:Blockcast(CFrame.new(from + offset), size, delta, scene.ray(snap, "rocket")) == nil
end
function Plan.predict(snap, value)
  local speed = math.max(units.toWorld(20), snap.root.AssemblyLinearVelocity.Magnitude)
  local duration = math.clamp((value.root.Position - snap.root.Position).Magnitude / speed, 0.04, 0.35)
  local velocity = value.root.AssemblyLinearVelocity
  if velocity.Magnitude > units.toWorld(80) then
    velocity = velocity.Unit * units.toWorld(80)
  end
  return value.root.Position + velocity * duration
end
function Plan.route(snap, value)
  local point = Plan.predict(snap, value)
  local from = snap.root.Position + units.offset(0, 0.02, 0)
  -- A roof above the opponent invalidates the slam even if their feet are visible.
  local contact = point + units.offset(0, 0.8, 0)
  local apex = point + units.offset(0, 2.5, 0)
  if not Plan.clear(snap, apex, contact) then
    return nil
  end
  if snap.root.AssemblyLinearVelocity.Y < 0 and geometry.maceDirection(snap, value, snap.tool) then
    return { value = value, point = point, waypoint = contact, direct = true }
  end
  if from.Y >= apex.Y and Plan.clear(snap, from, contact) then
    local close = ((point - from) * FLAT).Magnitude <= units.toWorld(1.5) and snap.root.AssemblyLinearVelocity.Y < 0
    return { value = value, point = point, waypoint = contact, descending = true, direct = close }
  end
  -- Try compact overflight routes. No FOV or distance cutoffs hide a legal target.
  local flat = (point - from) * FLAT
  local forward = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
  local side = Vector3.new(-forward.Z, 0, forward.X)
  for _, height in ipairs({ 2.5, 3.5, 5 }) do
    for _, lateral in ipairs({ 0, 2, -2 }) do
      local waypoint = point + units.offset(0, height, 0) + side * units.toWorld(lateral)
      if Plan.clear(snap, from, waypoint) and Plan.clear(snap, waypoint, contact) then
        return { value = value, point = point, waypoint = waypoint }
      end
    end
  end
  return nil
end
function Plan.refresh(snap, previous)
  local value = previous and candidate(snap, previous.player)
  if value and value.character == previous.character then
    return Plan.route(snap, value)
  end
  return nil
end
function Plan.choose(snap, excluded)
  local opponent, recent = target.tracked(snap), target.recent(snap)
  local ordered = {}
  for _, player in ipairs(players:GetPlayers()) do
    local value = candidate(snap, player)
    if value and not (excluded and excluded[value.character]) then
      local delta = value.point - snap.eye
      local alignment = delta.Magnitude > 0.001 and snap.camera.CFrame.LookVector:Dot(delta.Unit) or 1
      local attention = gaze[value.character]
      value.score = math.log(1 + value.distance) * 1.4
        + (1 - alignment) * 2.8
        - (attention and attention.weight or 0) * 3
        - (opponent and opponent.character == value.character and 3 or 0)
        - (recent and recent.character == value.character and 1.5 or 0)
      ordered[#ordered + 1] = value
    end
  end
  table.sort(ordered, function(a, b) return a.score < b.score or a.score == b.score and a.player.UserId < b.player.UserId end)
  for _, value in ipairs(ordered) do
    local route = Plan.route(snap, value)
    if route then
      return route
    end
  end
  return nil
end
function Plan.drop(snap, route, latency)
  local value, velocity = route.value, snap.root.AssemblyLinearVelocity
  if geometry.maceDirection(snap, value, snap.tool) and velocity.Y < 0 then
    return true
  end
  local delta = route.point - snap.root.Position
  local relative = (velocity - value.root.AssemblyLinearVelocity) * FLAT
  local flat = delta * FLAT
  local time = relative.Magnitude > 0.01 and flat:Dot(relative) / relative:Dot(relative) or 0
  local closest = (flat - relative * math.max(0, time)).Magnitude
  local reach = units.toWorld(geometry.stats(snap.tool).reach or 3)
  local yWindow = reach + math.max(0, -velocity.Y) * (latency + 0.12)
  return delta.Y <= -units.toWorld(1.6) and -delta.Y <= yWindow + units.toWorld(1) and closest <= reach and time >= -0.04 and time <= latency + 0.12
end
Plan.__contract = {
  provides = { "setup", "reset", "observe", "clear", "predict", "route", "refresh", "choose", "drop" },
  requires = { Geometry = "mcpgeometry", Units = "mcpunits", World = "mcpworld", Target = "mcptarget", Utils = "utils" },
  requiresMethods = {
    Geometry = { "allowed", "point", "visible", "maceDirection", "stats" },
    Units = { "distance", "toWorld", "offset" },
    World = { "ray" },
    Target = { "tracked", "recent" },
    Utils = { "getWorkspace" },
  },
}
return Plan
