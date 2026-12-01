-- [[ mcpworld ]]
--!optimize 2
local World = {}
local players, world, scope
local ordered, actors, dirty, actorRevision = {}, {}, true, 0
local rays, playerScopes = {}, {}
function World.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  ordered, actors, rays, playerScopes, dirty = {}, {}, {}, {}, true
end
function World.setup(deps)
  World.teardown()
  players, world, scope = game:GetService("Players"), deps.Utils.getWorkspace(), deps.Lifetime.scope()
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
  local folders = {}
  if purpose == "melee" or purpose == "projectile" then
    folders[#folders + 1] = world:FindFirstChild("ArenaPvPBots")
  end
  if purpose == "projectile" then
    for _, name in ipairs({ "LocalItemVisuals", "LocalBowVisuals", "PredictedBlocks" }) do
      local folder = world:FindFirstChild(name)
      if folder then
        folders[#folders + 1] = folder
      end
    end
  end
  local cached = rays[purpose]
  local same = cached
    and cached.revision == actorRevision
    and cached.character == snap.character
    and cached.camera == snap.camera
    and #cached.folders == #folders
  if same then
    for index, folder in ipairs(folders) do
      if folder ~= cached.folders[index] then
        same = false
        break
      end
    end
  end
  if same then
    return cached.params
  end
  local ignored = { snap.character, snap.camera }
  if purpose ~= "visibility" then
    for _, character in ipairs(actors) do
      ignored[#ignored + 1] = character
    end
  end
  for _, folder in ipairs(folders) do
    ignored[#ignored + 1] = folder
  end
  local params = RaycastParams.new()
  params.FilterType, params.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
  params.IgnoreWater = purpose == "melee"
  params.FilterDescendantsInstances = ignored
  rays[purpose] = { params = params, folders = folders, revision = actorRevision, character = snap.character, camera = snap.camera }
  return params
end
World.__contract = {
  provides = { "setup", "teardown", "characters", "ray" },
  requires = { Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = { Utils = { "getWorkspace" }, Lifetime = { "scope" } },
}
return World
