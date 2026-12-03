-- [[ mcppursuit ]]
--!optimize 2
local Pursuit = {}
local units, ballistics, geometry, scene, tuning
function Pursuit.setup(deps)
  units, ballistics, geometry, scene, tuning = deps.Units, deps.Ballistics, deps.Geometry, deps.World, deps.Options.tuning
  return true
end
function Pursuit.plan(snap, value, model)
  local ray = scene.ray(snap, "projectile")
  local flight = math.min(3, tuning.pursuitMaxFlight)
  local depth = model.speed * flight + model.gravity * flight * flight * 0.5 + 2
  local origin, own = units.toBlocks(snap.eye), units.toBlocks(snap.root.Position)
  local goal = units.toBlocks(value.root.Position)
  local flat = Vector3.new(1, 0, 1)
  local delta = (goal - own) * flat
  local gap = delta.Magnitude
  local inherited = units.toBlocks(snap.root.AssemblyLinearVelocity) * model.inheritance
  local function route(floor)
    if not floor then
      return nil
    end
    local landing = units.toBlocks(floor.Position)
    if (landing - own).Magnitude < 1.5 or ((goal - landing) * flat).Magnitude >= gap - 0.5 then
      return nil
    end
    local direction, duration = ballistics.solve(origin, landing, model.speed, model.gravity, ray, flight, model.drag, inherited)
    if not direction or duration > flight or not geometry.pearlSafe(snap, units.toWorld(landing)) then
      return nil
    end
    return { direction = direction, duration = duration, landing = landing, origin = origin }
  end
  -- Prefer reaching the opponent directly, using only the first, fastest arc.
  local direct = route(workspace:Raycast(value.root.Position, units.offset(0, -depth, 0), ray))
  if direct or gap < 0.01 then
    return direct
  end
  -- Otherwise advance toward them on supported ground within the same time cap.
  local maximum = math.min(gap, model.speed * flight * 0.9)
  for _, fraction in ipairs({ 1, 0.85, 0.7, 0.55, 0.4, 0.25, 0.125 }) do
    local point = own + delta.Unit * (maximum * fraction)
    local floor = workspace:Raycast(units.toWorld(point + Vector3.new(0, 3, 0)), units.offset(0, -depth - 3, 0), ray)
    local step = route(floor)
    if step then
      return step
    end
  end
  return nil
end
Pursuit.__contract = {
  provides = { "setup", "plan" },
  requires = { Units = "mcpunits", Ballistics = "mcpballistics", Geometry = "mcpgeometry", World = "mcpworld", Options = "mcpoptions" },
  requiresMethods = { Units = { "toBlocks", "toWorld", "offset" }, Ballistics = { "solve" }, Geometry = { "pearlSafe" }, World = { "ray" } },
  requiresData = { Options = { "tuning" } },
}
return Pursuit
