-- [[ mcpworld ]]
--!optimize 2
local World = {}
local players, world, scope
local ordered, actors, dirty, actorRevision = {}, {}, true, 0
local rays, playerScopes = {}, {}
local surface, nextSurfaceScan = nil, 0
local EMPTY = {}
local AXES = { "X", "Y", "Z" }
local function getSurface()
  if not surface and os.clock() >= nextSurfaceScan then
    nextSurfaceScan = os.clock() + 0.5
    local source = game:GetService("ReplicatedStorage"):FindFirstChild("VoxelSurface")
    local ok, value = pcall(function() return source and require(source) end)
    if ok and type(value) == "table" and type(value.CobwebParts) == "function" and type(value.InCobweb) == "function" then
      surface, rays = value, {}
    end
  end
  return surface
end
function World.webs()
  local current = getSurface()
  return current and current.CobwebParts() or EMPTY
end
function World.inWeb(position)
  local current = getSurface()
  return current and current.InCobweb(position) ~= nil or false
end
local function inside(part, position, body)
  local p, half = part.CFrame:PointToObjectSpace(position), part.Size * 0.5
  return math.abs(p.X) < half.X + (body and 0.96 or 0.01)
    and math.abs(p.Z) < half.Z + (body and 0.96 or 0.01)
    and p.Y < half.Y + (body and 4 or 0.01)
    and p.Y > -half.Y - (body and 1.76 or 0.01)
end
-- Non-collidable webs still intercept pearls. Only an escape's initial web may be exited.
function World.webHit(origin, offset, exitFrom)
  local nearest
  local lengthSquared = offset:Dot(offset)
  local length = math.sqrt(lengthSquared)
  local webs = World.webs()
  if not surface then
    return 0
  end
  for _, part in ipairs(webs) do
    local relative = part.Position - origin
    local bound = part.Size.Magnitude * 0.5 + 0.04
    local nearestPoint = relative - offset * math.clamp(relative:Dot(offset) / math.max(1e-8, lengthSquared), 0, 1)
    if nearestPoint:Dot(nearestPoint) > bound * bound then
      continue
    end
    if not part.Parent or exitFrom and inside(part, exitFrom, true) and inside(part, origin, false) then
      continue
    end
    local p, d = part.CFrame:PointToObjectSpace(origin), part.CFrame:VectorToObjectSpace(offset)
    local half, near, far = part.Size * 0.5 + Vector3.new(0.02, 0.02, 0.02), 0, 1
    for _, axis in ipairs(AXES) do
      if math.abs(d[axis]) < 1e-8 then
        if math.abs(p[axis]) > half[axis] then
          far = -1
          break
        end
      else
        local a, b = (-half[axis] - p[axis]) / d[axis], (half[axis] - p[axis]) / d[axis]
        near, far = math.max(near, math.min(a, b)), math.min(far, math.max(a, b))
        if near > far then
          break
        end
      end
    end
    if near <= far then
      local distance = near * length
      nearest = math.min(nearest or math.huge, distance)
    end
  end
  return nearest
end
function World.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  ordered, actors, rays, playerScopes, dirty = {}, {}, {}, {}, true
  surface, nextSurfaceScan = nil, 0
end
function World.setup(deps)
  World.teardown()
  players, world, scope = game:GetService("Players"), deps.Utils.getWorkspace(), deps.Lifetime.scope()
  local function changed(instance)
    local parent = instance.Parent
    if instance.Parent == world or instance.Name == "Cobwebs" or instance:GetAttribute("Cobweb") == true or parent and parent.Name == "Cobwebs" then
      rays = {}
    end
  end
  scope.connect(world.DescendantAdded, changed)
  scope.connect(world.DescendantRemoving, changed)
  local function add(player)
    if playerScopes[player] then
      return
    end
    local child = scope.child()
    playerScopes[player] = child
    ordered[#ordered + 1] = player
    table.sort(ordered, function(a, b) return a.UserId < b.UserId end)
    child.connect(player:GetPropertyChangedSignal("Character"), function() dirty = true end)
    dirty = true
  end
  scope.connect(players.PlayerAdded, add)
  scope.connect(players.PlayerRemoving, function(player)
    local child = playerScopes[player]
    if child then
      scope.remove(child)
      playerScopes[player] = nil
    end
    local index = table.find(ordered, player)
    if index then
      table.remove(ordered, index)
    end
    dirty = true
  end)
  for _, player in ipairs(players:GetPlayers()) do
    add(player)
  end
  return true
end
function World.characters(snap)
  if dirty then
    actors = {}
    for _, player in ipairs(ordered) do
      if player.Character then
        actors[#actors + 1] = player.Character
      end
    end
    dirty, actorRevision = false, actorRevision + 1
  end
  snap.actors = actors
  return actors
end
function World.ray(snap, purpose)
  World.characters(snap)
  if purpose == "melee" or purpose == "projectile" then
    getSurface()
  end
  local cached = rays[purpose]
  if cached and cached.revision == actorRevision and cached.character == snap.character and cached.camera == snap.camera then
    return cached.params
  end
  local webs = (purpose == "melee" or purpose == "projectile") and World.webs() or nil
  local ignored = { snap.character, snap.camera }
  if purpose ~= "visibility" then
    for _, character in ipairs(actors) do
      ignored[#ignored + 1] = character
    end
  end
  if purpose == "melee" or purpose == "projectile" then
    local bots = world:FindFirstChild("ArenaPvPBots")
    if bots then
      ignored[#ignored + 1] = bots
    end
  end
  if purpose == "projectile" then
    for _, name in ipairs({ "LocalItemVisuals", "LocalBowVisuals", "PredictedBlocks" }) do
      local folder = world:FindFirstChild(name)
      if folder then
        ignored[#ignored + 1] = folder
      end
    end
  end
  if webs then
    for _, part in ipairs(webs) do
      ignored[#ignored + 1] = part
    end
  end
  local params = RaycastParams.new()
  params.FilterType, params.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
  params.IgnoreWater = purpose == "melee"
  params.FilterDescendantsInstances = ignored
  rays[purpose] = { params = params, revision = actorRevision, character = snap.character, camera = snap.camera }
  return params
end
World.__contract = {
  provides = { "setup", "teardown", "characters", "ray", "webs", "inWeb", "webHit" },
  requires = { Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = { Utils = { "getWorkspace" }, Lifetime = { "scope" } },
}
return World
