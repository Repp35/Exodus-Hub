-- [[ mcpsurvival ]]
--!optimize 2
local Survival = {}
local native, geometry, target, pearl, units, utils
local owner, escape, routeJob, walking
local scope, scene
local controls
local health
local nextRoute, episode = 0, false
local generation = 0
local FLAT = Vector3.new(1, 0, 1)
function Survival.setup(deps)
  native, geometry, target, pearl, units, utils = deps.Native, deps.Geometry, deps.Target, deps.Pearl, deps.Units, deps.Utils
  scope, scene = deps.Lifetime.scope(), deps.World
  controls = deps.Controls
  return true
end
local function stopWalking(snap)
  if not walking then
    return
  end
  local human = walking.humanoid
  walking = nil
  if human and human.Parent then
    human:Move(Vector3.zero, false)
  end
end
function Survival.reset()
  local snap = native.snapshot()
  stopWalking(snap)
  owner, escape, routeJob, health = nil, nil, nil, nil
  nextRoute, episode = 0, false
  generation += 1
end
function Survival.teardown()
  Survival.reset()
  if scope then
    scope.destroy()
    scope = nil
  end
end
function Survival.busy() return escape ~= nil end
local function cancelEscape(snap)
  if escape or routeJob or walking then
    escape, routeJob = nil, nil
    generation += 1
    stopWalking(snap)
  end
  pearl.cancelEscape(snap)
end
local function rayParams(snap) return scene.ray(snap, "escape") end
local function away(snap)
  local source = escape and escape.foe
  if source and source.Parent then
    escape.position = source.Position
  end
  local direction = escape and escape.position and (snap.root.Position - escape.position) * FLAT or -snap.camera.CFrame.LookVector * FLAT
  return direction.Magnitude > 0.001 and direction.Unit or Vector3.new(1, 0, 0)
end
local function turn(direction, angle)
  local sine, cosine = math.sin(math.rad(angle)), math.cos(math.rad(angle))
  return Vector3.new(direction.X * cosine - direction.Z * sine, 0, direction.X * sine + direction.Z * cosine)
end
local ESCAPE_DISTANCES, ESCAPE_ANGLES = { 4, 6, 8, 12 }, { 0, 35, -35, 70, -70, 110, -110, 180 }
local function escapeRoute(snap)
  local origin = units.toBlocks(snap.root.Position)
  if not escape.search or (escape.search.origin - origin).Magnitude > 0.5 then
    escape.search = { origin = origin, direction = away(snap), index = 1 }
  end
  local search = escape.search
  local threat = escape.position and units.toBlocks(escape.position)
  -- Bound trajectory work per frame, including a completely enclosed hole.
  for _ = 1, 4 do
    local distance = ESCAPE_DISTANCES[math.floor((search.index - 1) / #ESCAPE_ANGLES) + 1]
    if not distance then
      escape.search = nil
      return nil, false
    end
    local angle = ESCAPE_ANGLES[(search.index - 1) % #ESCAPE_ANGLES + 1]
    search.index += 1
    local route = pearl.route(snap, origin + turn(search.direction, angle) * distance, true)
    if route and route.duration <= 0.8 and (not threat or (route.landing - threat).Magnitude > (origin - threat).Magnitude + 1) then
      escape.search = nil
      return route, false
    end
  end
  return nil, true
end
local function requestWalk(snap)
  if routeJob or walking then
    return
  end
  local token, character, origin, direction = generation, snap.character, snap.root.Position, away(snap)
  routeJob = token
  scope.defer(function()
    local success, reason = pcall(function()
      local ray = rayParams(snap)
      local pathService = game:GetService("PathfindingService")
      for _, angle in ipairs({ 0, 60, -60, 120, -120, 180 }) do
        if token ~= generation then
          return
        end
        local destination = origin + units.toWorld(turn(direction, angle) * 5)
        local floor = workspace:Raycast(destination + units.offset(0, 6, 0), units.offset(0, -12, 0), ray)
        local key = floor and floor.Instance:GetAttribute("BlockKey")
        if not floor or floor.Normal.Y < 0.65 or floor.Material == Enum.Material.Water or key == "lava" or key == "water" then
          continue
        end
        if workspace:Raycast(floor.Position + units.offset(0, 1 / 64, 0), units.offset(0, 2, 0), ray) then
          continue
        end
        local path = pathService:CreatePath({
          AgentRadius = units.toWorld(0.28),
          AgentHeight = units.toWorld(1.96),
          AgentCanJump = true,
          AgentJumpHeight = units.toWorld(1.25),
          WaypointSpacing = units.toWorld(0.75),
        })
        local ok = pcall(path.ComputeAsync, path, origin, floor.Position + units.offset(0, 1.25, 0))
        if token ~= generation then
          return
        end
        if ok and path.Status == Enum.PathStatus.Success then
          local points = path:GetWaypoints()
          if #points > 1 then
            walking = { humanoid = snap.humanoid, character = character, points = points, index = 2, at = os.clock(), position = origin, progress = os.clock() }
            break
          end
        end
      end
    end)
    if token == generation then
      routeJob = nil
      if not success then
        utils.recordError("mcpvp.escape.path", tostring(reason))
      end
    end
  end)
end
function Survival.move(snap)
  if native.hasTotem(snap) then
    cancelEscape(snap)
    return
  end
  if not walking or not escape or walking.character ~= snap.character then
    return
  end
  if controls.moving() then
    walking = nil
    return
  end
  local point = walking.points[walking.index]
  if not point or snap.now - walking.at > 5 then
    stopWalking(snap)
    return
  end
  if units.distance(snap.root.Position, walking.position) > 0.3 then
    walking.position, walking.progress = snap.root.Position, snap.now
  end
  if snap.now - walking.progress > 0.8 then
    stopWalking(snap)
    return
  end
  local delta = (point.Position - snap.root.Position) * FLAT
  if units.toBlocks(delta.Magnitude) < 0.5 then
    walking.index += 1
    return
  end
  snap.humanoid:Move(delta.Unit, false)
  if point.Action == Enum.PathWaypointAction.Jump and geometry.grounded(snap) and geometry.headroom(snap) and not geometry.jumpRisk(snap) then
    native.jump(snap)
  end
end
local function observeHealth(snap)
  if health and snap.humanoid.Health < health and not escape then
    episode = false
  end
  health = snap.humanoid.Health
end
function Survival.step(snap, available)
  if owner ~= snap.character then
    Survival.reset()
    owner = snap.character
  end
  observeHealth(snap)
  if escape and escape.foe and escape.foe.Parent then
    escape.position = escape.foe.Position
  end
  if utils.getConfigValue("MCAutoEscape") ~= true then
    if escape or routeJob or walking then
      escape, routeJob = nil, nil
      generation += 1
      stopWalking(snap)
    end
    return false
  end
  if native.hasTotem(snap) then
    cancelEscape(snap)
    episode = false
    return false
  end
  if snap.humanoid.Health > snap.humanoid.MaxHealth * 0.6 then
    episode = false
  end
  local value = target.current(snap)
  if not escape and not episode and snap.humanoid.Health <= snap.humanoid.MaxHealth * 0.5 then
    local threat = value or target.threat(snap)
    escape = {
      foe = threat and threat.root,
      position = threat and threat.root.Position,
      origin = snap.root.Position,
      progressPosition = snap.root.Position,
      progressAt = snap.now,
    }
    pearl.cancelPrepared(snap)
    generation += 1
  end
  if not escape then
    return false
  end
  if units.distance(snap.root.Position, escape.progressPosition) >= 0.5 or pearl.escaping() then
    escape.progressPosition, escape.progressAt = snap.root.Position, snap.now
  end
  if snap.now - escape.progressAt >= 3 and not pearl.busy() then
    -- An impossible retreat must return control instead of disabling combat forever.
    escape, routeJob, episode = nil, nil, true
    generation += 1
    stopWalking(snap)
    return false
  end
  if not available then
    return true
  end
  if pearl.busy() then
    pearl.advance(snap)
    return true
  end
  if pearl.escaping() then
    escape.launched = true
  end
  if (escape.search or snap.now >= nextRoute) and not pearl.pending() and not escape.launched then
    nextRoute = snap.now + 0.5
    local route, searching
    if native.find(snap, "Pearl", true) then
      route, searching = escapeRoute(snap)
    end
    if route then
      stopWalking(snap)
      pearl.launch(snap, route, true)
    elseif not searching then
      requestWalk(snap)
    end
  end
  local far = escape.position and units.distance(snap.root.Position, escape.position) >= 12
  local moved = units.distance(snap.root.Position, escape.origin) >= 8
  if far or not escape.position and moved or snap.humanoid.Health > snap.humanoid.MaxHealth * 0.6 then
    escape, episode, routeJob = nil, true, nil
    generation += 1
    stopWalking(snap)
    return false
  end
  -- A failed landing or a closing opponent permits another escape route.
  if escape.launched and not pearl.pending() and not far and (escape.position or not moved) then
    escape.launched = false
  end
  return true
end
function Survival.state()
  if not escape then
    return "idle"
  end
  if pearl.busy() or pearl.escaping() then
    return "pearl"
  end
  if walking then
    return "walk"
  end
  return routeJob and "planning" or "escape"
end
Survival.__contract = {
  provides = { "state", "setup", "reset", "teardown", "busy", "step", "move" },
  requires = {
    Native = "mcpnative",
    Geometry = "mcpgeometry",
    Target = "mcptarget",
    Pearl = "autopearl",
    Units = "mcpunits",
    Utils = "utils",
    Lifetime = "lifetime",
    World = "mcpworld",
    Controls = "mcpcontrols",
  },
  requiresMethods = {
    World = { "ray" },
    Controls = { "moving" },
    Lifetime = { "scope" },
    Native = { "snapshot", "find", "jump", "hasTotem" },
    Geometry = { "grounded", "headroom", "jumpRisk" },
    Target = { "current", "threat" },
    Pearl = { "route", "launch", "advance", "busy", "pending", "escaping", "cancelPrepared", "cancelEscape" },
    Units = { "toBlocks", "toWorld", "offset", "distance" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Survival
