-- [[ mcpworld ]]
--!optimize 2
-- A snapshot owns one stable actor list and one ray filter per purpose.
local World = {}
local players, world
function World.setup(deps)
  players, world = game:GetService("Players"), deps.Utils.getWorkspace()
  return true
end
function World.characters(snap)
  if snap.actors then
    return snap.actors
  end
  local ordered = players:GetPlayers()
  table.sort(ordered, function(a, b) return a.UserId < b.UserId end)
  local result = {}
  for _, player in ipairs(ordered) do
    if player.Character then
      result[#result + 1] = player.Character
    end
  end
  snap.actors = result
  return result
end
function World.ray(snap, purpose)
  snap.rays = snap.rays or {}
  if snap.rays[purpose] then
    return snap.rays[purpose]
  end
  local ignored = { snap.character, snap.camera }
  if purpose ~= "visibility" then
    for _, character in ipairs(World.characters(snap)) do
      ignored[#ignored + 1] = character
    end
  end
  if purpose == "rocket" then
    -- Match VoxelAirMovement's updateActors filter: all Humanoid models,
    -- including NPCs and arena bots, are excluded from movement clearance.
    for _, actor in ipairs(world:GetDescendants()) do
      if actor:IsA("Humanoid") and actor.Parent then
        ignored[#ignored + 1] = actor.Parent
      end
    end
  end
  if purpose == "melee" or purpose == "projectile" or purpose == "rocket" then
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
  local params = RaycastParams.new()
  params.FilterType, params.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
  params.IgnoreWater = purpose == "melee"
  params.FilterDescendantsInstances = ignored
  snap.rays[purpose] = params
  return params
end
World.__contract = {
  provides = { "setup", "characters", "ray" },
  requires = { Utils = "utils" },
  requiresMethods = { Utils = { "getWorkspace" } },
}
return World
