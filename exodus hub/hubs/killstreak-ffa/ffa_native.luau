--!optimize 2
local Native = {}
local utils, inputMode, package, watcher
local nextDiscovery = 0
local failure = "O combate do jogo ainda está carregando."

local function child(parent, name) return parent and parent:FindFirstChild(name) end
local function readModule(parent, name)
  local source = child(parent, name)
  if not source or not source:IsA("ModuleScript") then
    error("Módulo nativo indisponível: " .. name)
  end
  local value = require(source)
  if type(value) ~= "table" then
    error("API nativa inválida: " .. name)
  end
  return value, source
end
local function methods(value, names)
  for _, name in ipairs(names) do
    assert(type(value[name]) == "function", "Método nativo indisponível: " .. name)
  end
end
local function namedUpvalue(fn, name, getter)
  local ok, values = pcall(getter, fn)
  if not ok or type(values) ~= "table" then
    return nil
  end
  for _, value in pairs(values) do
    if type(value) == "function" then
      local named, actual = pcall(debug.info, value, "n")
      if named and actual == name then
        return value
      end
    end
  end
  return nil
end
local function discover()
  local player = utils.getLocalPlayer()
  local scripts = child(player, "PlayerScripts")
  local client = child(scripts, "Client")
  local shared = child(game:GetService("ReplicatedStorage"), "Shared")
  local interaction, source = readModule(child(client, "Combat"), "Interaction")
  local movement = readModule(child(client, "Character"), "Movement")
  local animator = readModule(child(client, "Character"), "CharacterAnimator")
  local input = readModule(child(client, "Core"), "Input")
  local config = readModule(shared, "Config")
  local items = readModule(shared, "Items")
  methods(interaction, { "tick", "heldId", "attackStrength", "attackTicks", "entityReach", "pick", "isUsing" })
  methods(animator, { "targets", "positionOf" })
  methods(input, { "menuOpen" })
  methods(items, { "isSword", "isAxe" })
  assert(type(movement.state) == "table" and type(config.Physics) == "table" and type(config.SafeZone) == "table", "Estado nativo indisponível")
  assert(type(config.BLOCK) == "number" and config.BLOCK > 0, "Escala nativa indisponível")
  local combat = child(child(game:GetService("ReplicatedStorage"), "Remotes"), "Combat")
  assert(combat and combat:IsA("RemoteEvent"), "Confirmação nativa de combate indisponível")
  local env = type(getgenv) == "function" and getgenv() or _G
  local executorDebug = env.debug or debug
  local getter = env.getupvalues or executorDebug.getupvalues
  assert(type(getter) == "function" and type(env.hookfunction) == "function", "O executor precisa de getupvalues e hookfunction para adaptar o ataque nativo.")
  local attack = namedUpvalue(interaction.tick, "startAttack", getter)
  local entityAttack = attack and namedUpvalue(attack, "attackEntity", getter)
  assert(attack and entityAttack, "As funções nativas de ataque não foram encontradas.")
  return {
    player = player,
    source = source,
    interaction = interaction,
    movement = movement,
    animator = animator,
    input = input,
    config = config,
    items = items,
    attack = attack,
    entityAttack = entityAttack,
    hook = env.hookfunction,
    combat = combat,
  }
end
function Native.setup(deps)
  utils, inputMode = deps.Utils, deps.InputMode
  return true
end
function Native.ready()
  if package and package.source.Parent then
    return true
  end
  if os.clock() < nextDiscovery then
    return false, failure
  end
  nextDiscovery = os.clock() + 1
  local ok, result = pcall(discover)
  if not ok then
    failure = tostring(result)
    return false, failure
  end
  package = result
  return true
end
local function protectedZone(value)
  local zone = package.config.SafeZone
  return value.y > zone.minY and (value.x - zone.x) ^ 2 + (value.z - zone.z) ^ 2 <= zone.radius ^ 2
end
function Native.snapshot()
  if not package or not package.source.Parent or package.movement.dead or not utils.isActive() then
    return nil
  end
  local state = package.movement.state
  if not package.player.Character or type(state.x) ~= "number" or type(state.y) ~= "number" or type(state.z) ~= "number" then
    return nil
  end
  return { character = package.player.Character, state = state, clock = package.interaction.clock }
end
function Native.candidate(uid)
  if not package or type(uid) ~= "number" or uid <= 0 or uid == package.player.UserId then
    return nil
  end
  local player = game:GetService("Players"):GetPlayerByUserId(uid)
  if not player or not player.Character or player.Character:FindFirstChildOfClass("ForceField") then
    return nil
  end
  for _, entity in ipairs(package.animator.targets()) do
    if entity.uid == uid and not entity.dead and not entity.isLocal and not protectedZone(entity) then
      return { entity = entity, character = player.Character }
    end
  end
  return nil
end
function Native.watch(scope, observer)
  local ready, reason = Native.ready()
  if not ready then
    return false, reason
  end
  if watcher then
    watcher.restore()
  end
  local native = package
  local token = { active = true, automatic = false, pending = {} }
  local function prune()
    for uid, attempt in pairs(token.pending) do
      if os.clock() - attempt.at > 3 then
        token.pending[uid] = nil
      end
    end
  end
  local function replacement(entity, ...)
    if token.active and not token.automatic then
      prune()
      local player = game:GetService("Players"):GetPlayerByUserId(entity.uid)
      token.pending[entity.uid] = {
        uid = entity.uid,
        entity = entity,
        character = player and player.Character,
        owner = native.player.Character,
        at = os.clock(),
      }
    end
    local result = table.pack(token.original(entity, ...))
    return table.unpack(result, 1, result.n)
  end
  local ok, original = pcall(native.hook, native.entityAttack, replacement)
  if not ok or type(original) ~= "function" then
    failure = "O executor não conseguiu observar o ataque nativo."
    return false, failure
  end
  token.original = original
  function token.restore()
    if not token.active then
      return
    end
    token.active = false
    pcall(native.hook, native.entityAttack, original)
    if watcher == token then
      watcher = nil
    end
  end
  watcher = token
  scope.add(token.restore)
  scope.connect(native.combat.OnClientEvent, function(kind, first, second, third, _, fifth, sixth)
    local attacker, victim
    if kind == "hit" then
      if type(fifth) ~= "number" or fifth <= 0 or type(third) == "string" and string.find(third, "nodamage", 1, true) then
        return
      end
      attacker, victim = first, second
    elseif kind == "hurt" and sixth == "melee" then
      victim, attacker = first, fifth
    else
      return
    end
    if not token.active or attacker ~= native.player.UserId then
      return
    end
    prune()
    local attempt = token.pending[victim]
    token.pending[victim] = nil
    -- A swing or local prediction is not a hit. Only server-confirmed damage
    -- for a pending manual attack may create or switch the opponent.
    if not attempt then
      return
    end
    local current = Native.candidate(victim)
    if not current or current.character ~= attempt.character or current.entity ~= attempt.entity or native.player.Character ~= attempt.owner then
      return
    end
    local accepted, reason = pcall(observer, victim)
    if not accepted then
      utils.recordError("killstreak-ffa.manual", tostring(reason))
    end
  end)
  return true
end
function Native.clearPending()
  if watcher then
    table.clear(watcher.pending)
  end
end
local function onScreen(entity)
  local camera = workspace.CurrentCamera
  if not camera then
    return false
  end
  local x, y, z = package.animator.positionOf(entity.uid)
  if not x then
    return false
  end
  local physics, block = package.config.Physics, package.config.BLOCK
  local halfWidth = physics.width * 0.5
  local height = entity.sneak and physics.sneakHeight or physics.height
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  local inFront = false
  for _, dx in ipairs({ -halfWidth, halfWidth }) do
    for _, dy in ipairs({ 0, height }) do
      for _, dz in ipairs({ -halfWidth, halfWidth }) do
        local point = camera:WorldToViewportPoint(Vector3.new(x + dx, y + dy, z + dz) * block)
        if point.Z > 0 then
          inFront = true
          minX, minY = math.min(minX, point.X), math.min(minY, point.Y)
          maxX, maxY = math.max(maxX, point.X), math.max(maxY, point.Y)
        end
      end
    end
  end
  local viewport = camera.ViewportSize
  return inFront and maxX >= 0 and maxY >= 0 and minX <= viewport.X and minY <= viewport.Y
end
function Native.strike(snap, target)
  if not watcher or not watcher.active or not snap or snap.character ~= package.player.Character then
    return false
  end
  local interaction, state, physics = package.interaction, snap.state, package.config.Physics
  if package.input.menuOpen() or inputMode.isBlocked() or interaction.isUsing() or protectedZone(state) then
    return false
  end
  local held = interaction.heldId()
  if not (package.items.isSword(held) or package.items.isAxe(held)) or interaction.attackStrength() < 1 then
    return false
  end
  local entity = target.entity
  if not onScreen(entity) then
    return false
  end
  local eye = Vector3.new(state.x, state.y + (state.crouching and physics.sneakEyeHeight or physics.eyeHeight), state.z)
  local height = entity.sneak and physics.sneakHeight or physics.height
  local point = Vector3.new(entity.x, math.clamp(eye.Y, entity.y + 0.05, entity.y + height - 0.05), entity.z)
  local offset = point - eye
  if offset.Magnitude < 0.001 or offset.Magnitude > interaction.entityReach() + physics.width then
    return false
  end
  local attackFrame = CFrame.lookAt(eye, point)
  local direction = attackFrame.LookVector
  -- The native picker checks voxel collisions and the actual entity hitbox in block units.
  local kind, picked = interaction.pick(eye, direction)
  if kind ~= "entity" or not picked or picked.uid ~= entity.uid then
    return false
  end
  local before = interaction.attackTicks()
  watcher.automatic = true
  local ok, reason = pcall(package.attack, "entity", picked, eye, direction)
  if watcher then
    watcher.automatic = false
  end
  if not ok then
    error(reason, 0)
  end
  return interaction.lastAttackUid == entity.uid and interaction.attackTicks() < before
end
function Native.teardown()
  if watcher then
    watcher.restore()
  end
  package, nextDiscovery = nil, 0
  return true
end
Native.__contract = {
  provides = { "setup", "teardown", "ready", "snapshot", "candidate", "watch", "strike", "clearPending" },
  requires = { Utils = "utils", InputMode = "uiinputmode" },
  requiresMethods = { Utils = { "getLocalPlayer", "isActive", "recordError" }, InputMode = { "isBlocked" } },
}
return Native
