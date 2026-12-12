-- [[ event-maintained player references ]]
--!optimize 2

-- code
local Registry = {}
local lifetime
local scope
local changes
local records = {}
local ordered = table.freeze({})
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
function Registry.getPlayers() return ordered end
function Registry.observe(callback) return changes.connect(callback) end
function Registry.getLivingCount()
  local count = 0
  for _, player in ipairs(ordered) do
    local _, _, humanoid = Registry.getParts(player.UserId)
    local lives = player:GetAttribute("Lives")
    if type(lives) == "number" and lives > 0 and player:GetAttribute("Playing") ~= false and humanoid and humanoid.Health > 0 then
      count += 1
    end
  end
  return count
end
function Registry.getParts(id)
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
function Registry.teardown()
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
end
function Registry.setup(deps)
  Registry.teardown()
  lifetime = deps.Lifetime
  changes = deps.Events.create("PlayerRegistry", deps.Utils.recordError)
  scope = lifetime.scope()
  local players = deps.Utils.getPlayers()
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
Registry.__contract = {
  access = { references = { "getPlayers" } },
  requires = { Events = "events", Lifetime = "lifetime", Utils = "utils" },
  requiresMethods = { Events = { "create" }, Lifetime = { "scope" }, Utils = { "getPlayers", "recordError" } },
  provides = { "setup", "teardown", "getPlayers", "getParts", "observe", "getLivingCount" },
}

return Registry
