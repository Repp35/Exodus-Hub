-- [[ players ]]
--!optimize 2

-- state
local Players = {}
local world, playersService
local lifetime
local scope
local changes
local records = {}
local ordered = table.freeze({})

-- publishing
local function publish(player, added)
  local list = {}
  for _, candidate in ipairs(ordered) do
    if candidate ~= player then
      list[#list + 1] = candidate
    end
  end
  if added then
    list[#list + 1] = player
  end
  ordered = table.freeze(list)
end
function Players.getPlayers()
  return ordered
end
function Players.observe(callback)
  return changes.connect(callback)
end
function Players.getLivingCount()
  local count = 0
  for _, player in ipairs(ordered) do
    local _, _, humanoid = Players.getParts(player.UserId)
    local lives = player:GetAttribute("Lives")
    if type(lives) == "number" and lives > 0 and player:GetAttribute("Playing") ~= false and humanoid and humanoid.Health > 0 then
      count += 1
    end
  end
  return count
end
function Players.getParts(id)
  local record = records[id]
  if not record then
    return nil
  end
  local player, character = record.player, record.character
  if player.Character ~= character or not character or not character.Parent then
    return player
  end
  local root, humanoid = record.root, record.humanoid
  return player, character, humanoid and humanoid.Parent == character and humanoid or nil, root and root.Parent == character and root or nil
end

-- motion
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function finiteVector(value)
  return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end
local function playerRoot(id)
  local _, character, _, root = Players.getParts(id)
  return root, character
end
function Players.getPlayerMotion(id)
  local root, character = playerRoot(id)
  if not root then
    return nil
  end
  return root.Position, root.AssemblyLinearVelocity, character
end

-- prediction
function Players.getDeflectTargetPrediction(id)
  local source, _, _, root = Players.getParts(id)
  if not root then
    return nil
  end
  local mode = world:GetAttribute("CurGamemode")
  local teams = mode == 1 or mode == 2
  local team = teams and source:GetAttribute("PlayerTeam")
  local camera = source:GetAttribute("CamCFrame")
  local observed = typeof(camera) == "CFrame"
  if not observed then
    camera = root.CFrame
  end
  local origin, look
  if typeof(camera) == "CFrame" then
    origin, look = camera.Position, camera.LookVector
    local offset = origin - root.Position
    if offset:Dot(offset) > 64 * 64 then
      origin = root.Position
    end
    if not finiteVector(origin) or not finiteVector(look) or look.Magnitude < 0.5 then
      origin = nil
    end
  end
  if origin then
    look = look.Unit
  end
  local winner, only, count, best, runner = nil, nil, 0, -math.huge, -math.huge
  for _, candidate in ipairs(Players.getPlayers()) do
    local _, _, humanoid, position = Players.getParts(candidate.UserId)
    local lives = candidate:GetAttribute("Lives")
    if
      candidate ~= source
      and candidate:GetAttribute("IsCloaked") ~= true
      and position
      and humanoid
      and humanoid.Health > 0
      and (not finite(lives) or lives > 0)
      and candidate:GetAttribute("Playing") ~= false
      and (not teams or team ~= candidate:GetAttribute("PlayerTeam"))
    then
      if candidate:GetAttribute("DarkSealed") == true then
        return candidate.UserId, 1, 1, "dark_seal"
      end
      count, only = count + 1, candidate.UserId
      if origin then
        local delta = position.Position - origin
        local distance = delta.Magnitude
        if distance > 0.001 then
          local score = look:Dot(delta) / distance
          if score > best then
            winner, runner, best = candidate.UserId, best, score
          elseif score > runner then
            runner = score
          end
        end
      end
    end
  end
  if not origin then
    return nil
  end
  if count == 1 then
    return only, 1, 1, "single_candidate"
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
function Players.getPlayerDistance(id)
  local own = playersService.LocalPlayer
  local ownRoot = own and playerRoot(own.UserId)
  local otherRoot = playerRoot(id)
  if not ownRoot or not ownRoot.Parent or not otherRoot then
    return nil
  end
  return (ownRoot.Position - otherRoot.Position).Magnitude
end

-- lifecycle
function Players.teardown()
  if scope then
    scope.destroy()
    scope = nil
  end
  if changes then
    changes.clear()
    changes = nil
  end
  table.clear(records)
  ordered = table.freeze({})
  lifetime = nil
  world, playersService = nil, nil
end
function Players.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  Players.teardown()
  lifetime = deps.Lifetime
  changes = deps.Events.create("PlayerRegistry", deps.Utils.recordError)
  scope = lifetime.scope()
  local players = deps.Utils.getPlayers()
  playersService = players
  world = deps.Utils.getWorkspace()

  -- tracking
  local function remove(player)
    local record = records[player.UserId]
    if not record then
      return
    end
    changes.emit("removing", player)
    record.scope.destroy()
    records[player.UserId] = nil
    publish(player, false)
  end
  local function add(player)
    if records[player.UserId] then
      return
    end
    local record = { player = player, scope = scope.child() }
    records[player.UserId] = record
    local function bind(character)
      if record.characterScope then
        record.characterScope.destroy()
      end
      record.characterScope = nil
      record.character, record.root, record.humanoid, record.deathConnection = character, nil, nil, nil
      if not character then
        return
      end
      local childScope = record.scope.child()
      record.characterScope = childScope
      local function added(child)
        if child.Name == "HumanoidRootPart" and child:IsA("BasePart") then
          record.root = child
        end
        if child:IsA("Humanoid") and record.humanoid ~= child then
          if record.deathConnection then
            childScope.remove(record.deathConnection)
          end
          record.humanoid = child
          record.deathConnection = childScope.connect(child.Died, function()
            if record.humanoid == child then
              changes.emit("died", player)
            end
          end)
        end
      end
      childScope.connect(character.ChildAdded, added)
      childScope.connect(character.ChildRemoved, function(child)
        if record.root == child then
          record.root = nil
        end
        if record.humanoid == child then
          if record.deathConnection then
            childScope.remove(record.deathConnection)
          end
          record.humanoid, record.deathConnection = nil, nil
        end
      end)
      for _, child in ipairs(character:GetChildren()) do
        added(child)
      end
    end
    local previousLives = player:GetAttribute("Lives")
    record.scope.connect(player:GetAttributeChangedSignal("Lives"), function()
      local lives = player:GetAttribute("Lives")
      if type(previousLives) == "number" and previousLives > 0 and type(lives) == "number" and lives <= 0 then
        changes.emit("died", player)
      end
      previousLives = lives
    end)
    record.scope.connect(player.CharacterAdded, function(character)
      bind(character)
      changes.emit("character", player)
    end)
    record.scope.connect(player.CharacterRemoving, function(character)
      if character == record.character then
        bind(nil)
      end
    end)
    if player.Character then
      bind(player.Character)
    end
    publish(player, true)
    changes.emit("added", player)
  end
  scope.connect(players.PlayerAdded, add)
  scope.connect(players.PlayerRemoving, remove)
  for _, player in ipairs(players:GetPlayers()) do
    add(player)
  end
  return true
end

-- module
return Players
