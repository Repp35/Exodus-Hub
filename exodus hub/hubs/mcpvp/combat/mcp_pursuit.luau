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
  local flight = tuning.pursuitMaxFlight
  local depth = model.speed * flight + model.gravity * flight * flight * 0.5 + 2
  local floor = workspace:Raycast(value.root.Position, units.offset(0, -depth, 0), ray)
  if not floor then
    return nil
  end
  local landing = units.toBlocks(floor.Position)
  local origin = units.toBlocks(snap.eye)
  local direction, duration = ballistics.solve(
    origin,
    landing,
    model.speed,
    model.gravity,
    ray,
    tuning.pursuitMaxFlight,
    model.drag,
    units.toBlocks(snap.root.AssemblyLinearVelocity) * model.inheritance
  )
  if not direction or not geometry.pearlSafe(snap, units.toWorld(landing)) then
    return nil
  end
  return { direction = direction, duration = duration, landing = landing, origin = origin }
end
Pursuit.__contract = {
  provides = { "setup", "plan" },
  requires = { Units = "mcpunits", Ballistics = "mcpballistics", Geometry = "mcpgeometry", World = "mcpworld", Options = "mcpoptions" },
  requiresMethods = { Units = { "toBlocks", "toWorld", "offset" }, Ballistics = { "solve" }, Geometry = { "pearlSafe" }, World = { "ray" } },
  requiresData = { Options = { "tuning" } },
}
return Pursuit
