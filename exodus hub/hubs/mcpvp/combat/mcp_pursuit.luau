-- [[ mcppursuit ]]
--!optimize 2
-- Finite local hops toward an arbitrarily distant goal; no path requires camera rotation.
local Pursuit = {}
local units, ballistics, geometry, scene
local search, visited = nil, {}
local flat = Vector3.new(1, 0, 1)
local distances = { 64, 48, 32, 24, 16, 8, 4, 2 }
local angles = { 0, 30, -30, 60, -60, 90, -90, 135, -135, 180 }
function Pursuit.setup(deps)
  units, ballistics, geometry, scene = deps.Units, deps.Ballistics, deps.Geometry, deps.World
  return true
end
function Pursuit.reset()
  search, visited = nil, {}
end
function Pursuit.arrived(snap)
  visited[#visited + 1] = { position = units.toBlocks(snap.root.Position), at = snap.now }
  if #visited > 8 then
    table.remove(visited, 1)
  end
  search = nil
end
function Pursuit.step(snap, value, model)
  local own = units.toBlocks(snap.root.Position)
  local goal = units.toBlocks(value.root.Position)
  local delta = (goal - own) * flat
  local forward = delta.Magnitude > 0.001 and delta.Unit or Vector3.new(1, 0, 0)
  if not search or search.character ~= value.character or (own - search.origin).Magnitude > 2 then
    if #visited == 0 then
      visited[1] = { position = own, at = snap.now }
    end
    search = { origin = own, character = value.character, index = 0, pass = 1, retryAt = 0 }
  end
  if snap.now < search.retryAt then
    return nil, true
  end
  local ray = scene.ray(snap, "projectile")
  -- Spread failed geometric candidates across frames instead of blocking input.
  for _ = 1, 4 do
    search.index += 1
    if search.index > #distances * #angles then
      search.index, search.pass = 1, search.pass + 1
      if search.pass > 2 then
        search.index, search.pass, search.retryAt = 0, 1, snap.now + 0.1
        return nil, true
      end
    end
    local distance = distances[math.floor((search.index - 1) / #angles) + 1]
    local angle = math.rad(angles[(search.index - 1) % #angles + 1])
    local direction = Vector3.new(forward.X * math.cos(angle) - forward.Z * math.sin(angle), 0, forward.X * math.sin(angle) + forward.Z * math.cos(angle))
    local point = own + direction * distance
    local floor = workspace:Raycast(units.toWorld(point + Vector3.new(0, 24, 0)), units.offset(0, -64, 0), ray)
    if not floor or floor.Normal.Y < 0.65 then
      continue
    end
    local landing = units.toBlocks(floor.Position)
    local offset = landing - own
    -- Dot products remain meaningful even if the goal is billions of studs away.
    local progress = (offset * flat):Dot(forward)
    local climbs = landing.Y > own.Y + 1 and goal.Y > own.Y + 1
    if search.pass == 1 and progress < 0.75 and not climbs then
      continue
    end

    if offset.Magnitude < 1.5 then
      continue
    end
    local revisiting = false
    for _, old in ipairs(visited) do
      if snap.now - old.at < 12 and (landing - old.position).Magnitude < 2 then
        revisiting = true
        break
      end
    end
    if revisiting then
      continue
    end
    local origin = units.toBlocks(snap.eye)
    local direction, duration =
      ballistics.solve(origin, landing, model.speed, model.gravity, ray, 6, model.drag, units.toBlocks(snap.root.AssemblyLinearVelocity) * model.inheritance)
    if direction and geometry.pearlSafe(snap, units.toWorld(landing)) then
      search = nil
      return { direction = direction, duration = duration, landing = landing, origin = origin, hop = true }, false
    end
  end
  return nil, true
end
Pursuit.__contract = {
  provides = { "setup", "reset", "arrived", "step" },
  requires = { Units = "mcpunits", Ballistics = "mcpballistics", Geometry = "mcpgeometry", World = "mcpworld" },
  requiresMethods = { Units = { "toBlocks", "toWorld", "offset" }, Ballistics = { "solve" }, Geometry = { "pearlSafe" }, World = { "ray" } },
}
return Pursuit
