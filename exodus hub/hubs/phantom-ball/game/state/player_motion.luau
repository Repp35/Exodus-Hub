-- [[ Motion ]]
--!optimize 2

local Motion = {}
local registry, abilities, utils, players, world
local dashAnimation
local dashStateCache = setmetatable({}, { __mode = "k" })
local CONFIG = { DASH_STATE_CACHE_INTERVAL = 1 / 30 }
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
local function finiteVector(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end
local function playerRoot(id)
  local _, character, _, root = registry.getParts(id)
  return root, character
end
function Motion.getPlayerMotion(id)
  local root, character = playerRoot(id)
  if not root then
    return nil
  end
  return root.Position, root.AssemblyLinearVelocity, character
end
function Motion.getDeflectTargetPrediction(id)
  local source = players:GetPlayerByUserId(id)
  local root = source and source.Character and source.Character:FindFirstChild("HumanoidRootPart")
  if not root then
    return nil
  end
  local mode = world:GetAttribute("CurGamemode")
  local teams = mode == 1 or mode == 2
  local candidates = {}
  for _, candidate in ipairs(registry.getPlayers()) do
    local position, character = playerRoot(candidate.UserId)
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local lives = candidate:GetAttribute("Lives")
    if
      candidate ~= source
      and candidate:GetAttribute("IsCloaked") ~= true
      and position
      and humanoid
      and humanoid.Health > 0
      and (not finite(lives) or lives > 0)
      and candidate:GetAttribute("Playing") ~= false
      and (not teams or source:GetAttribute("PlayerTeam") ~= candidate:GetAttribute("PlayerTeam"))
    then
      if candidate:GetAttribute("DarkSealed") == true then
        return candidate.UserId, 1, 1, "dark_seal"
      end
      if candidate:GetAttribute("IsCloaked") ~= true then
        candidates[#candidates + 1] = { player = candidate, root = position }
      end
    end
  end
  local camera = source:GetAttribute("CamCFrame")
  local observed = typeof(camera) == "CFrame"
  if not observed then
    camera = root.CFrame
  end
  if typeof(camera) ~= "CFrame" then
    return nil
  end
  local origin, look = camera.Position, camera.LookVector
  if (origin - root.Position).Magnitude > 64 then
    origin = root.Position
  end
  if not finiteVector(origin) or not finiteVector(look) or look.Magnitude < 0.5 then
    return nil
  end
  if #candidates == 1 then
    return candidates[1].player.UserId, 1, 1, "single_candidate"
  end
  look = look.Unit
  local winner, best, runner = nil, -math.huge, -math.huge
  for _, entry in ipairs(candidates) do
    local candidate, position = entry.player, entry.root
    local delta = position.Position - origin
    if delta.Magnitude > 0.001 then
      local score = look:Dot(delta.Unit)
      if score > best then
        winner, runner, best = candidate.UserId, best, score
      elseif score > runner then
        runner = score
      end
    end
  end
  if winner then
    local separation = best - runner
    if best < (observed and 0.75 or 0.9) or separation < (observed and 0.03 or 0.15) then
      return nil, best, separation, "aim_uncertain"
    end
    return winner, best, separation, observed and "camera" or "root"
  end
  return nil
end
function Motion.getPlayerDistance(id)
  local own = players.LocalPlayer
  local ownRoot = own and own.Character and own.Character:FindFirstChild("HumanoidRootPart")
  local otherRoot = playerRoot(id)
  if not ownRoot or not ownRoot.Parent or not otherRoot then
    return nil
  end
  return (ownRoot.Position - otherRoot.Position).Magnitude
end
function Motion.getLocalDashState()
  local ability = abilities.getDashAbility()
  if not ability then
    return false
  end
  return ability.Dashing == true, tonumber(ability.DashSpeed), tonumber(ability.DashTime)
end
function Motion.getPlayerDashKind(player)
  if not player then
    return "unknown"
  end
  if player == players.LocalPlayer then
    local list = abilities.getAbilityList()
    local wind = list and list[22]
    if wind and (wind.Dashing == true or wind.Controlling == true) then
      return "wind", "native"
    end
    local ability = abilities.getDashAbility()
    if ability and ability.Dashing == true and ability.DashSpeed == 120 and ability.DashTime == 0.2 and ability.DashTime2 == nil then
      return "normal", "native"
    end
    return "unknown"
  end
  local character = player.Character
  local root = character and character:FindFirstChild("HumanoidRootPart")
  if not root then
    return "unknown"
  end
  local effect = root:FindFirstChild("WindDash")
  if effect then
    local objects = { effect }
    for _, item in ipairs(effect:GetDescendants()) do
      objects[#objects + 1] = item
    end
    for _, item in ipairs(objects) do
      if (item:IsA("ParticleEmitter") or item:IsA("Beam") or item:IsA("Trail")) and item.Enabled then
        return "wind", "effect"
      end
    end
  end
  local signal = character:GetAttribute("IsDashing")
  if signal ~= true and signal ~= 1 and signal ~= "true" then
    return "unknown"
  end
  if root.AssemblyLinearVelocity.Magnitude > 140 then
    return "wind", "speed"
  end
  return "normal", "shared"
end
function Motion.isPlayerDashing(player)
  if not player then
    return false
  end
  if player == players.LocalPlayer then
    local ability = abilities.getDashAbility()
    return ability ~= nil and ability.Dashing == true
  end
  local character = player.Character
  local cached = dashStateCache[player]
  local time = os.clock()
  if cached and cached.character == character and time >= cached.at and time - cached.at < CONFIG.DASH_STATE_CACHE_INTERVAL then
    return cached.value
  end
  local function finish(value)
    cached = cached or {}
    cached.character, cached.at, cached.value = character, time, value
    dashStateCache[player] = cached
    return value
  end
  if not character or not character.Parent then
    return finish(false)
  end
  if character:GetAttribute("IsDashing") == true then
    return finish(true)
  end
  local humanoid = character:FindFirstChildOfClass("Humanoid")
  local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
  if not dashAnimation or not dashAnimation.Parent then
    local replicated = utils.getReplicatedStorage()
    local animations = replicated and replicated:FindFirstChild("Animations")
    local movement = animations and animations:FindFirstChild("Movement")
    dashAnimation = movement and movement:FindFirstChild("Dash")
  end
  if not animator or not dashAnimation or not dashAnimation:IsA("Animation") or dashAnimation.AnimationId == "" then
    return finish(false)
  end
  for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
    local animation = track.Animation
    if track.IsPlaying and animation and animation.AnimationId == dashAnimation.AnimationId then
      return finish(true)
    end
  end
  return finish(false)
end
function Motion.teardown()
  table.clear(dashStateCache)
  registry, abilities, utils, players, world, dashAnimation = nil, nil, nil, nil, nil, nil
end
function Motion.setup(deps)
  Motion.teardown()
  registry, abilities, utils = deps.PlayerRegistry, deps.Abilities, deps.Utils
  players, world = utils.getPlayers(), utils.getWorkspace()
  return true
end

Motion.__contract = {
  provides = {
    "setup",
    "teardown",
    "getPlayerMotion",
    "getDeflectTargetPrediction",
    "getPlayerDistance",
    "getLocalDashState",
    "getPlayerDashKind",
    "isPlayerDashing",
  },
  requires = { Abilities = "abilities", PlayerRegistry = "playerregistry", Utils = "utils" },
  requiresMethods = {
    Abilities = { "getDashAbility", "getAbilityList" },
    PlayerRegistry = { "getParts", "getPlayers" },
    Utils = { "getPlayers", "getWorkspace", "getReplicatedStorage" },
  },
}

return Motion
