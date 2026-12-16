--!optimize 2
local Native = {}
local utils, package, watcher
local nextDiscovery = 0
local status = { phase = "idle", frames = 0, attacks = 0 }
local function child(parent, name) return parent and parent:FindFirstChild(name) end
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < 10000000 end
local function environment()
  local result = {}
  for _, getter in ipairs({ getgenv or false, getfenv, getrenv or false }) do
    local ok, env = pcall(getter)
    if ok and type(env) == "table" then
      for _, name in ipairs({ "getgc", "getreg", "getupvalues", "getupvalue", "hookfunction", "require" }) do
        result[name] = result[name] or env[name]
      end
      local dbg = env.debug
      if type(dbg) == "table" then
        result.getupvalues = result.getupvalues or dbg.getupvalues
        result.getupvalue = result.getupvalue or dbg.getupvalue
        result.getreg = result.getreg or dbg.getregistry
      end
    end
  end
  return result
end
local function upvalues(fn, env)
  if type(env.getupvalues) == "function" then
    local ok, values = pcall(env.getupvalues, fn)
    if ok and type(values) == "table" then
      return values
    end
  end
  local values = {}
  if type(env.getupvalue) == "function" then
    for index = 1, 128 do
      local ok, first, second = pcall(env.getupvalue, fn, index)
      if not ok then
        break
      end
      if first ~= nil or second ~= nil then
        values[index] = second ~= nil and second or first
      end
    end
  end
  return values
end
local function readModule(parent, name, env)
  local source = child(parent, name)
  if not source or not source:IsA("ModuleScript") then
    return nil
  end
  local best
  for _, loader in ipairs({ require, env.require }) do
    local ok, value = pcall(loader, source)
    if ok and type(value) == "table" then
      if not best or (tonumber(value.clock) or 0) > (tonumber(best.clock) or 0) then
        best = value
      end
    end
  end
  return best
end
local function isInteraction(value)
  return type(value) == "table"
    and type(rawget(value, "heldId")) == "function"
    and type(rawget(value, "attackTicks")) == "function"
    and type(rawget(value, "tick")) == "function"
    and type(rawget(value, "hotbar")) == "table"
    and (tonumber(rawget(value, "clock")) or 0) > 0
end
local function nativeGraph(interaction, env)
  local found, seen, records = { interaction = interaction }, {}, {}
  local function walk(fn, depth)
    if type(fn) ~= "function" or seen[fn] or depth > 2 or #records >= 96 then
      return
    end
    seen[fn] = true
    local record = { fn = fn, children = {} }
    records[#records + 1] = record
    local values = upvalues(fn, env)
    for _, value in pairs(values) do
      if type(value) == "table" then
        if type(value.heldId) == "function" and value.heldId == interaction.heldId and type(value.attackTicks) == "function" then
          record.self = true
          if isInteraction(value) then
            found.interaction = value
          end
        elseif type(value.state) == "table" and type(value.box) == "function" and type(value.teleport) == "function" then
          record.move, found.movement = true, value
        elseif type(value.chars) == "table" and type(value.targets) == "function" then
          record.actors, found.animator = true, value
        elseif type(value.consume) == "function" and type(value.press) == "function" then
          found.input = value
        end
        record.remote = record.remote or typeof(value.Combat) == "Instance"
        record.items = record.items or type(value.defs) == "table" and type(value.isSword) == "function"
        record.rules = record.rules or type(value.strength) == "function" and type(value.rayBox) == "function"
      elseif type(value) == "function" then
        record.children[value] = true
      end
    end
    local named, name = pcall(debug.info, fn, "n")
    if record.self and record.move then
      if named and name == "startAttack" then
        found.startAttack = fn
      end
      if named and name == "attackEntity" then
        found.attackEntity = fn
      end
      if fn ~= interaction.tick and record.actors and record.remote and record.items and record.rules then
        found.attackEntity = fn
      end
    end
    for nested in pairs(record.children) do
      walk(nested, depth + 1)
    end
  end
  walk(interaction.tick, 0)
  walk(interaction.pick, 1)
  walk(interaction.render, 1)
  if not found.startAttack and found.attackEntity then
    for _, record in ipairs(records) do
      if record.fn ~= interaction.tick and record.self and record.move and record.remote and record.children[found.attackEntity] then
        found.startAttack = record.fn
        break
      end
    end
  end
  return found
end
local function discover()
  local env, player = environment(), utils.getLocalPlayer()
  local client = child(child(player, "PlayerScripts"), "Client")
  local shared = child(game:GetService("ReplicatedStorage"), "Shared")
  local source = child(child(client, "Combat"), "Interaction")
  local interaction = readModule(child(client, "Combat"), "Interaction", env)
  if not isInteraction(interaction) then
    interaction = nil
  end
  local objects = {}
  if type(env.getgc) == "function" then
    local ok, values = pcall(env.getgc, true)
    if not ok then
      ok, values = pcall(env.getgc, false)
    end
    if ok and type(values) == "table" then
      objects = values
    end
  end
  for _, value in pairs(objects) do
    if isInteraction(value) and (not interaction or value.clock > interaction.clock) then
      interaction = value
    end
  end
  if not interaction and type(env.getreg) == "function" then
    local ok, registry = pcall(env.getreg)
    if ok and type(registry) == "table" then
      for _, value in pairs(registry) do
        if isInteraction(value) then
          interaction = value
          break
        end
      end
    end
  end
  if not interaction then
    for _, fn in pairs(objects) do
      if type(fn) ~= "function" then
        continue
      end
      local ok, scope = pcall(getfenv, fn)
      if not ok or type(scope) ~= "table" or scope.script ~= source then
        continue
      end
      for _, value in pairs(upvalues(fn, env)) do
        if isInteraction(value) then
          interaction = value
          break
        end
      end
      if interaction then
        break
      end
    end
  end
  assert(interaction, "Interaction ativa não foi encontrada pelas APIs disponíveis no executor.")
  local found = nativeGraph(interaction, env)
  found.player, found.env, found.source = player, env, source
  found.movement = found.movement or readModule(child(client, "Character"), "Movement", env)
  found.animator = found.animator or readModule(child(client, "Character"), "CharacterAnimator", env)
  found.input = found.input or readModule(child(client, "Core"), "Input", env)
  found.config = readModule(shared, "Config", env)
  found.items = readModule(shared, "Items", env)
  found.effects = readModule(shared, "Effects", env)
  found.rules = readModule(shared, "Combat", env)
  found.camera = readModule(child(client, "Character"), "CameraController", env)
  -- Prefer the controller that owns the live movement state if executor require has its own cache.
  for _, value in pairs(objects) do
    if type(value) ~= "table" or type(rawget(value, "applyMouse")) ~= "function" or type(rawget(value, "cameraYaw")) ~= "function" then
      continue
    end
    for _, dependency in pairs(upvalues(value.applyMouse, env)) do
      if dependency == found.movement then
        found.camera = value
        break
      end
    end
  end
  assert(found.movement and type(found.movement.state) == "table" and found.config and found.items, "Estado nativo incompleto.")
  assert(found.rules and type(found.rules.rayBox) == "function", "Geometria nativa indisponível.")
  assert(found.input and type(found.input.press) == "function" and type(found.input.release) == "function", "Input nativo indisponível.")
  assert(type(found.movement.tick) == "function" and type(found.interaction.render) == "function", "Ciclo nativo indisponível.")
  return found
end
function Native.setup(deps)
  utils = deps.Utils
  return true
end
function Native.ready()
  if package then
    return true
  end
  if os.clock() < nextDiscovery then
    return false, status.lastError
  end
  nextDiscovery = os.clock() + 1
  local ok, value = pcall(discover)
  if not ok then
    status.phase, status.lastError = "unavailable", tostring(value)
    return false, status.lastError
  end
  package = value
  return true
end
local function safeZone(native, state)
  local zone = native.config.SafeZone
  return zone and state.y > zone.minY and (state.x - zone.x) ^ 2 + (state.z - zone.z) ^ 2 <= zone.radius ^ 2
end
local function characterParts(player)
  local character = player and player.Character
  local human = character and character:FindFirstChildOfClass("Humanoid")
  local root = character and (character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart or character:FindFirstChild("Head"))
  return character, human, root
end
local function entityFor(native, player)
  local chars = native.animator and native.animator.chars
  local entity = chars and (chars[player.UserId] or chars[tostring(player.UserId)])
  if entity and entity.dead then
    return nil
  end
  local character, human, root = characterParts(player)
  if human and human.Health <= 0 or character and character:FindFirstChildOfClass("ForceField") then
    return nil
  end
  if entity and entity.hasState ~= false and finite(entity.x) and finite(entity.y) and finite(entity.z) then
    return entity, character
  end
  if not root then
    return nil
  end
  local scale = native.config.BLOCK or 3
  local hip = human and human.HipHeight + root.Size.Y * 0.5 or (native.config.Physics.height or 1.8) * scale * 0.5
  return {
    uid = player.UserId,
    x = root.Position.X / scale,
    y = (root.Position.Y - hip) / scale,
    z = root.Position.Z / scale,
    dead = false,
    blocking = false,
    hurtTime = 0,
    hasState = true,
  },
    character
end
local function eyePosition(native)
  local state, physics = native.movement.state, native.config.Physics
  return Vector3.new(state.x, state.y + (state.crouching and physics.sneakEyeHeight or physics.eyeHeight), state.z)
end
local function lookDirection(native)
  local state = native.movement.state
  return CFrame.fromEulerAnglesYXZ(state.pitch, state.yaw, 0).LookVector
end
local function reachOf(native)
  if type(native.interaction.entityReach) == "function" then
    return native.interaction.entityReach()
  end
  return native.interaction.creative and native.rules.CREATIVE_REACH or native.rules.REACH
end
local function heightOf(native, entity) return entity.sneak and native.config.Physics.sneakHeight or native.config.Physics.height end
local function rayDistance(native, eye, look, entity, reach)
  return native.rules.rayBox(
    eye.X,
    eye.Y,
    eye.Z,
    look.X,
    look.Y,
    look.Z,
    entity.x,
    entity.y,
    entity.z,
    native.config.Physics.width,
    heightOf(native, entity),
    reach
  )
end
local function visible(native, origin, point, character, ownCharacter)
  local params = RaycastParams.new()
  params.FilterType = Enum.RaycastFilterType.Exclude
  params.FilterDescendantsInstances = ownCharacter and { ownCharacter } or {}
  params.IgnoreWater = true
  local block = native.config.BLOCK
  local hit = workspace:Raycast(origin * block, (point - origin) * block, params)
  return not hit or character and hit.Instance:IsDescendantOf(character)
end
local function candidates(native, eye, ownCharacter)
  local result, seen = {}, {}
  local half, reach = native.config.Physics.width * 0.5, reachOf(native)
  local function add(entity, character)
    if
      not entity
      or seen[entity.uid]
      or entity.uid == native.player.UserId
      or entity.dead
      or entity.hasState == false
      or safeZone(native, entity)
      or not (finite(entity.x) and finite(entity.y) and finite(entity.z))
    then
      return
    end
    seen[entity.uid] = true
    local height = heightOf(native, entity)
    local nearest = Vector3.new(
      math.clamp(eye.X, entity.x - half, entity.x + half),
      math.clamp(eye.Y, entity.y, entity.y + height),
      math.clamp(eye.Z, entity.z - half, entity.z + half)
    )
    local distance = (nearest - eye).Magnitude
    if distance > reach then
      return
    end
    local point = Vector3.new(
      math.clamp(eye.X, entity.x - half + 0.01, entity.x + half - 0.01),
      math.clamp(eye.Y, entity.y + 0.01, entity.y + height - 0.01),
      math.clamp(eye.Z, entity.z - half + 0.01, entity.z + half - 0.01)
    )
    if (point - eye).Magnitude < 0.001 then
      point = Vector3.new(entity.x, entity.y + height * 0.5, entity.z)
    end
    if not visible(native, eye, point, character, ownCharacter) then
      return
    end
    result[#result + 1] = { entity = entity, character = character, point = point, distance = distance }
  end
  if native.config.Combat.pvp then
    for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
      if player ~= native.player then
        add(entityFor(native, player))
      end
    end
  end
  if native.animator and type(native.animator.targets) == "function" then
    for _, entity in pairs(native.animator.targets()) do
      if type(entity.uid) ~= "number" or entity.uid >= 0 then
        continue
      end
      local model = type(native.animator.modelOf) == "function" and native.animator.modelOf(entity) or nil
      local human = model and model:FindFirstChildOfClass("Humanoid")
      if not (human and human.Health <= 0) and not (entity.isSnow and model and model:GetAttribute("Owner") == native.player.UserId) then
        add(entity, model)
      end
    end
  end
  return result
end
local function choose(eye, look, values, previous)
  local best, score = nil, -math.huge
  for _, value in ipairs(values) do
    local delta = value.point - eye
    local dot = delta.Magnitude > 0.001 and delta.Unit:Dot(look) or 1
    if value.entity.uid == previous then
      return value
    end
    if dot > score or dot == score and value.distance < best.distance then
      best, score = value, dot
    end
  end
  return best
end
local function contact(native, eye, look, values, ownCharacter)
  local best, nearest = nil, reachOf(native)
  for _, value in ipairs(values) do
    local distance = rayDistance(native, eye, look, value.entity, nearest)
    if distance and visible(native, eye, eye + look * (distance + 0.001), value.character, ownCharacter) then
      best, nearest = value, distance
    end
  end
  return best
end
function Native.reset()
  if watcher then
    watcher.clearTransient()
  end
  return true
end
function Native.getStatus() return table.clone(status) end
function Native.watch(scope, getSettings)
  local ready, reason = Native.ready()
  if not ready then
    return false, reason
  end
  if watcher then
    watcher.restore()
  end
  local native = package
  local token = { active = true, errorAt = -math.huge, attacks = 0, restorers = {} }
  local function report(err)
    status.lastError = tostring(err)
    if os.clock() - token.errorAt >= 5 then
      token.errorAt = os.clock()
      utils.recordError("killstreak-ffa.native", status.lastError)
    end
  end
  local function settings()
    local attack, critical, lock = getSettings()
    return attack == true, critical == true, lock == true
  end
  local function available()
    local state = native.movement.state
    local _, human = characterParts(native.player)
    return token.active
      and scope.alive
      and utils.isActive()
      and not native.movement.dead
      and not (human and human.Health <= 0)
      and finite(state.x)
      and finite(state.y)
      and finite(state.z)
      and not safeZone(native, state)
      and not native.input.menuOpen()
      and not native.interaction.isUsing()
      and not native.movement.held
      and not (type(native.movement.frozen) == "function" and native.movement.frozen())
  end
  local function melee()
    local held = native.interaction.heldId()
    return native.items.isWeapon(held) or held == native.items.MACE or held == native.items.TRIDENT
  end
  local function attackAllowed()
    local definition = native.items.defs[native.interaction.heldId()]
    return not definition or not (definition.icicle or definition.grapple or definition.firework)
  end
  local function planJump()
    if token.jump then
      return
    end
    local physics, tick = native.config.Physics, native.config.TICK
    -- Simulate the game's discrete vertical drag, rather than Roblox Humanoid gravity.
    local velocity, ascent = physics.jumpVelocity, 0
    for index = 1, 40 do
      ascent = index
      velocity = (velocity - physics.gravity) * physics.verticalDrag
      if velocity < 0 then
        break
      end
    end
    local rate = native.effects and native.effects.attackRate(native.player) or 1
    local remaining = math.max(0, native.items.delay(native.interaction.heldId()) * 0.9 - native.interaction.attackTicks() - 0.5)
    token.jump = { due = os.clock() + math.max(0, remaining / math.max(0.05, rate) - ascent - 1) * tick }
  end
  local function noteAttack()
    status.attacks += 1
    token.attacks += 1
    local _, critical = settings()
    if critical and melee() then
      planJump()
    end
  end
  function token.clearTransient()
    token.target, token.jump = nil, nil
    status.targetUserId, status.attackTargetUserId = nil, nil
  end
  function token.restore()
    if not token.active then
      return
    end
    token.active = false
    token.clearTransient()
    for index = #token.restorers, 1, -1 do
      token.restorers[index]()
    end
    table.clear(token.restorers)
    if watcher == token then
      watcher = nil
    end
    status.phase = "stopped"
  end
  watcher = token
  scope.add(token.restore)
  local function replace(owner, key, wrapper)
    local original = owner[key]
    owner[key] = wrapper
    local function restore()
      if owner[key] == wrapper then
        owner[key] = original
      end
    end
    token.restorers[#token.restorers + 1] = restore
    scope.add(restore)
    return original
  end
  local function stopSprint()
    local state = native.movement.state
    if state.sprinting and type(native.movement.attackSlowdown) == "function" then
      native.movement.attackSlowdown()
    end
  end
  local movementTick = native.movement.tick
  replace(native.movement, "tick", function(input, ...)
    local _, critical = settings()
    local jump, state = token.jump, native.movement.state
    if critical and available() and melee() and jump then
      if state.inWater or state.inLava or state.flying or state.climbing or state.stuck then
        token.jump = nil
      elseif not state.onGround then
        jump.airborne = true
        if (state.fallDistance or 0) > 0 then
          input = table.clone(input)
          input.sprint = false
          stopSprint()
        end
      elseif jump.airborne then
        token.jump = nil
      elseif os.clock() >= jump.due and (state.noJumpDelay or 0) <= 1 then
        input = table.clone(input)
        input.jump = true
        jump.requested = jump.requested or os.clock()
        if os.clock() - jump.requested > 0.6 then
          token.jump = nil
        end
      end
    else
      token.jump = nil
    end
    return movementTick(input, ...)
  end)
  local interactionTick = native.interaction.tick
  replace(native.interaction, "tick", function(eye, look, ...)
    local before = native.interaction.attackTicks()
    local submitted = token.attacks
    -- Only the real aim ray is used, including the input fallback.
    local auto = settings()
    local ownCharacter = native.player.Character
    local selected
    if auto and not native.startAttack and available() and attackAllowed() then
      selected = contact(native, eye, look, candidates(native, eye, ownCharacter), ownCharacter)
    end
    local wasDown = native.input.isDown("attack")
    if selected and not native.startAttack then
      native.interaction.render(eye, look, 1)
      native.input.press("attack")
    end
    local result = table.pack(pcall(interactionTick, eye, look, ...))
    if selected and not native.startAttack and not wasDown then
      native.input.release("attack")
    end
    local after = native.interaction.attackTicks()
    if submitted == token.attacks and (after < before or selected and after <= 1) then
      noteAttack()
    end
    if not result[1] then
      error(result[2], 0)
    end
    return table.unpack(result, 2, result.n)
  end)
  local function pulse(dt)
    if not available() then
      token.clearTransient()
      return
    end
    status.frames += 1
    local auto, critical, lock = settings()
    local state = native.movement.state
    local eye, look = eyePosition(native), lookDirection(native)
    local ownCharacter = native.player.Character
    local values = candidates(native, eye, ownCharacter)
    local selected = choose(eye, look, values, token.target)
    token.target = selected and selected.entity.uid or nil
    status.targetUserId = token.target
    if lock and selected then
      local delta = selected.point - eye
      if delta.Magnitude > 0.001 then
        local desired = delta.Unit
        local yaw = math.atan2(-desired.X, -desired.Z)
        local pitch = math.asin(math.clamp(desired.Y, -1, 1))
        -- About 95% of the turn in 100 ms; frame-rate independent, with no snap after a stall.
        local alpha = 1 - math.exp(-30 * math.clamp(dt, 0, 0.05))
        local offset = (yaw - state.yaw + math.pi) % (2 * math.pi) - math.pi
        state.yaw += offset * alpha
        state.pitch += (pitch - state.pitch) * alpha
        look = lookDirection(native)
      end
    end
    local aimed = contact(native, eye, look, values, ownCharacter)
    status.attackTargetUserId = aimed and aimed.entity.uid or nil
    if critical and melee() then
      if aimed then
        if auto or native.input.isDown("attack") then
          planJump()
        end
      elseif not token.jump or not token.jump.airborne then
        token.jump = nil
      end
    else
      token.jump = nil
    end
    if not (auto and aimed and native.startAttack) then
      return
    end
    if not attackAllowed() then
      return
    end
    if critical and not state.onGround and (state.fallDistance or 0) > 0 then
      stopSprint()
    end
    -- Spam follows the frame loop. Critical preparation never delays an attack.
    local before = native.interaction.attackTicks()
    native.startAttack("entity", aimed.entity, eye, look)
    if native.interaction.attackTicks() < before then
      noteAttack()
    end
  end
  local function protectedPulse(dt)
    local ok, err = pcall(pulse, dt)
    if not ok then
      token.clearTransient()
      report(err)
    end
  end
  if native.camera and type(native.camera.applyMouse) == "function" then
    local applyMouse = native.camera.applyMouse
    replace(native.camera, "applyMouse", function(dt, ...)
      applyMouse(dt, ...)
      protectedPulse(dt)
    end)
    status.phase = "native-camera"
  else
    local service = game:GetService("RunService")
    local binding = "ExodusFFAAim_" .. tostring(scope)
    scope.add(function() service:UnbindFromRenderStep(binding) end)
    service:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value, protectedPulse)
    status.phase = "render"
  end
  return true
end
function Native.teardown()
  if watcher then
    watcher.restore()
  end
  package, nextDiscovery = nil, 0
  return true
end
Native.__contract = {
  provides = { "setup", "teardown", "ready", "watch", "getStatus", "reset" },
  requires = { Utils = "utils" },
  requiresMethods = { Utils = { "getLocalPlayer", "isActive", "recordError" } },
}
return Native
