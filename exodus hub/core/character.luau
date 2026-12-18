-- [[ character ]]
-- Tracks the local character's life: spawn callbacks only fire once the
-- humanoid and root part exist, and everything bound to a life is released
-- on death, removal or teardown. Also owns reversible property ownership
-- (speed/gravity-style features layer values on the humanoid and the
-- original comes back when the last layer lets go).
--!optimize 2

local Players = game:GetService("Players")

local Character = {}
local player, rootScope, lifeScope, current, generation = nil, nil, nil, nil, 0
local spawnCallbacks, deathCallbacks = {}, {}

local function parts(character)
  if not character then
    return nil, nil
  end
  local humanoid = character:FindFirstChildOfClass("Humanoid")
  local root = character:FindFirstChild("HumanoidRootPart")
  if root and not root:IsA("BasePart") then
    root = nil
  end
  return humanoid, root
end

function Character.get()
  return current and current.character or player and player.Character or nil
end

function Character.humanoid()
  local humanoid = parts(Character.get())
  return humanoid
end

function Character.root()
  local _, root = parts(Character.get())
  return root
end

function Character.alive()
  local humanoid = Character.humanoid()
  return humanoid ~= nil and humanoid.Health > 0 and humanoid.Parent ~= nil
end

function Character.reset()
  local humanoid = Character.humanoid()
  if not humanoid or humanoid.Health <= 0 then
    return false, "Personagem indisponível"
  end
  humanoid.Health = 0
  return true
end

local function fire(callbacks, ...)
  for _, callback in ipairs(table.clone(callbacks)) do
    local ok, reason = pcall(callback, ...)
    if not ok then
      warn("[Exodus] Character callback: " .. tostring(reason))
    end
  end
end

local function endLife(reason)
  if not current then
    return
  end
  local character = current.character
  current = nil
  generation += 1
  if lifeScope then
    lifeScope.destroy()
    lifeScope = nil
  end
  fire(deathCallbacks, character, reason)
end

local function beginLife(character)
  if current and current.character == character then
    return
  end
  endLife("replaced")
  generation += 1
  local life = { character = character, generation = generation, announced = false }
  current = life
  lifeScope = rootScope.child()

  local function announce()
    if current ~= life or life.announced then
      return
    end
    local humanoid, root = parts(character)
    if not humanoid or not root or humanoid.Health <= 0 then
      return
    end
    life.announced = true
    fire(spawnCallbacks, character, humanoid, root)
  end
  life.announce = announce

  lifeScope.connect(character.AncestryChanged, function(_, parent)
    if not parent and current == life then
      endLife("removed")
    end
  end)
  local function watchHumanoid(humanoid)
    lifeScope.connect(humanoid.Died, function()
      if current == life and humanoid.Parent == character then
        endLife("died")
      end
    end)
    if humanoid.Health <= 0 and current == life then
      endLife("died")
      return
    end
    announce()
  end
  local humanoid = character:FindFirstChildOfClass("Humanoid")
  if humanoid then
    watchHumanoid(humanoid)
  end
  if current ~= life then
    return
  end
  lifeScope.connect(character.ChildAdded, function(child)
    if child:IsA("Humanoid") then
      watchHumanoid(child)
    elseif child.Name == "HumanoidRootPart" then
      announce()
    end
  end)
  lifeScope.connect(character.ChildRemoved, function(child)
    if current == life and child.Name == "HumanoidRootPart" then
      -- Root swapped mid-life: rebind against the same character.
      local same = character
      endLife("root_removed")
      if rootScope and rootScope.alive and same.Parent then
        beginLife(same)
      end
    end
  end)
  announce()
  if not life.announced then
    -- Parts can stream in late; poll briefly instead of missing the life.
    local deadline = os.clock() + 10
    local function poll()
      if current ~= life or life.announced then
        return
      end
      announce()
      if not life.announced and os.clock() < deadline then
        lifeScope.delay(0.1, poll)
      end
    end
    lifeScope.delay(0.1, poll)
  end
end

-- fn(character, humanoid, root). Fires for the current life too when it is
-- already announced. Returns a disconnect handle.
function Character.onSpawn(callback)
  assert(type(callback) == "function", "Spawn callback required")
  spawnCallbacks[#spawnCallbacks + 1] = callback
  if current and current.announced and Character.alive() then
    local humanoid, root = parts(current.character)
    task.defer(callback, current.character, humanoid, root)
  end
  local handle = { Connected = true }
  function handle:Disconnect()
    handle.Connected = false
    local index = table.find(spawnCallbacks, callback)
    if index then
      table.remove(spawnCallbacks, index)
    end
  end
  return handle
end

function Character.onDeath(callback)
  assert(type(callback) == "function", "Death callback required")
  deathCallbacks[#deathCallbacks + 1] = callback
  local handle = { Connected = true }
  function handle:Disconnect()
    handle.Connected = false
    local index = table.find(deathCallbacks, callback)
    if index then
      table.remove(deathCallbacks, index)
    end
  end
  return handle
end

function Character.start(scope)
  Character.teardown()
  player = Players.LocalPlayer
  assert(player, "Players.LocalPlayer indisponível")
  rootScope = scope.child()
  rootScope.connect(player.CharacterAdded, beginLife)
  rootScope.connect(player.CharacterRemoving, function(character)
    if current and current.character == character then
      endLife("removing")
    end
  end)
  if player.Character then
    beginLife(player.Character)
  end
  return true
end

function Character.teardown()
  endLife("teardown")
  if rootScope then
    rootScope.destroy()
    rootScope = nil
  end
  table.clear(spawnCallbacks)
  table.clear(deathCallbacks)
  player = nil
end

-- Reversible property layers -------------------------------------------------
local targets = setmetatable({}, { __mode = "k" })
local sequence = 0

local function winner(entry)
  local selected
  for _, layer in pairs(entry.layers) do
    if not selected or layer.priority > selected.priority or layer.priority == selected.priority and layer.order > selected.order then
      selected = layer
    end
  end
  return selected
end

function Character.original(target, key)
  local entry = targets[target] and targets[target][key]
  return entry and entry.original or target[key]
end

function Character.apply(owner, target, key, value, priority)
  local properties = targets[target] or {}
  targets[target] = properties
  local entry = properties[key]
  if not entry then
    entry = { original = target[key], layers = {} }
    properties[key] = entry
  end
  local layer = entry.layers[owner]
  if not layer then
    sequence += 1
    layer = { order = sequence }
    entry.layers[owner] = layer
  end
  layer.value, layer.priority = value, priority or 20
  local selected = winner(entry)
  return pcall(function()
    if target[key] ~= selected.value then
      target[key] = selected.value
    end
  end)
end

function Character.release(owner, target, key, restoreValue)
  local properties = targets[target]
  local entry = properties and properties[key]
  if not entry or not entry.layers[owner] then
    return true
  end
  if restoreValue ~= nil then
    entry.original = restoreValue
  end
  entry.layers[owner] = nil
  local selected = winner(entry)
  local value = selected and selected.value or entry.original
  local ok, reason = pcall(function()
    target[key] = value
  end)
  if not selected then
    properties[key] = nil
    if not next(properties) then
      targets[target] = nil
    end
  end
  return ok, reason
end

-- Binding for property features: desired(humanoid, originals) returns the
-- property map to hold on the current humanoid; update() re-resolves after
-- respawn, restore() gives everything back.
function Character.bindProperties(desired)
  local target, captured = nil, {}
  local binding = {}
  local function releaseKey(key)
    local ok, reason = Character.release(binding, target, key)
    if not ok and target and target.Parent ~= nil then
      warn("[Exodus] Restore " .. tostring(key) .. ": " .. tostring(reason))
    end
    captured[key] = nil
  end
  function binding.restore()
    if target then
      for key in pairs(captured) do
        releaseKey(key)
      end
    end
    target = nil
    table.clear(captured)
  end
  function binding.update()
    local humanoid = Character.humanoid()
    if not humanoid or humanoid.Health <= 0 or not humanoid.Parent then
      humanoid = nil
    end
    if humanoid ~= target then
      binding.restore()
      target = humanoid
    end
    if not target then
      return
    end
    local originals = {}
    for key in pairs(captured) do
      originals[key] = Character.original(target, key)
    end
    local values = desired(target, originals) or {}
    for key, value in pairs(values) do
      if not captured[key] then
        captured[key] = true
        originals[key] = Character.original(target, key)
      end
      local ok, reason = Character.apply(binding, target, key, value)
      assert(ok, tostring(reason))
    end
    for key in pairs(captured) do
      if values[key] == nil then
        releaseKey(key)
      end
    end
  end
  return binding
end

return Character
