--!optimize 2
local Native = {}
local utils, package, watcher
local nextDiscovery = 0
local status = { phase = "idle", frames = 0, attacks = 0 }
local CONFIG = {
  QUERY_INTERVAL = 0.05,
  AIM_REACH_MULTIPLIER = 1.25,
  OUTSIDE_GRACE = 1,
  RECENT_ATTACKER_WINDOW = 0.85,
  NEAR_TURN_SPEED = 1200,
  FAR_TURN_SPEED = 600,
  NEAR_SMOOTHING = 60,
  FAR_SMOOTHING = 22,
}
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
  local source = child(parent, name) or parent and parent:FindFirstChild(name, true)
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
    for _, value in pairs(upvalues(fn, env)) do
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
        if type(value.defs) == "table" and type(value.isSword) == "function" then
          record.items, found.items = true, value
        end
        if type(value.strength) == "function" and type(value.rayBox) == "function" then
          record.rules, found.rules = true, value
        end
        if type(value.Physics) == "table" and finite(value.BLOCK) then
          found.config = value
        end
        if type(value.attackRate) == "function" then
          found.effects = value
        end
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
  found.config = found.config or readModule(shared, "Config", env)
  found.items = found.items or readModule(shared, "Items", env)
  found.effects = found.effects or readModule(shared, "Effects", env)
  found.rules = found.rules or readModule(shared, "Combat", env)
  assert(found.movement and type(found.movement.state) == "table" and found.config and found.items, "Estado nativo incompleto.")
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
  return zone
    and finite(zone.minY)
    and finite(zone.x)
    and finite(zone.z)
    and finite(zone.radius)
    and state.y > zone.minY
    and (state.x - zone.x) ^ 2 + (state.z - zone.z) ^ 2 <= zone.radius ^ 2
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
  if human and human.Health <= 0 then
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
local players = game:GetService("Players")
local function validEntity(native, entity)
  return type(entity) == "table"
    and finite(entity.uid)
    and entity.uid ~= 0
    and not entity.isLocal
    and entity.hasState ~= false
    and not entity.dead
    and finite(entity.x)
    and finite(entity.y)
    and finite(entity.z)
    and not safeZone(native, entity)
end
local function validAimEntity(native, entity) return validEntity(native, entity) and entity.uid > 0 and players:GetPlayerByUserId(entity.uid) ~= nil end
local function targets(native)
  if native.animator and type(native.animator.targets) == "function" then
    local ok, result = pcall(native.animator.targets)
    if ok and type(result) == "table" then
      return result
    end
  end
  local result = {}
  for _, entity in pairs(native.animator and native.animator.chars or {}) do
    if validEntity(native, entity) then
      result[#result + 1] = entity
    end
  end
  return result
end
local function entityById(native, uid)
  local chars = native.animator and native.animator.chars
  local entity = chars and (chars[uid] or chars[tostring(uid)])
  if validEntity(native, entity) then
    return entity
  end
  return nil
end
local function entityModel(native, entity)
  if entity.uid > 0 then
    local player = players:GetPlayerByUserId(entity.uid)
    return player and player.Character
  end
  if native.animator and type(native.animator.modelOf) == "function" then
    local ok, model = pcall(native.animator.modelOf, entity)
    if ok then
      return model
    end
  end
  return entity.model
end
local function attackContact(native, eye, look)
  local kind, entity = native.interaction.pick(eye, look)
  if kind ~= "entity" or not validEntity(native, entity) then
    return nil
  end
  if entity.uid < 0 then
    -- The native picker already excludes dead bots and our own summons.
    return entity
  end
  local player = players:GetPlayerByUserId(entity.uid)
  if not player or player == native.player then
    return nil
  end
  return entity
end
local function aimPoint(native, entity, eye)
  local physics = native.config.Physics
  local height = entity.sneak and physics.sneakHeight or physics.height
  return Vector3.new(entity.x, entity.y + math.clamp(eye.Y - entity.y, height * 0.3, height * 0.8), entity.z)
end
local function angleDelta(target, current) return (target - current + math.pi) % (2 * math.pi) - math.pi end
local function threatScore(threats, uid, now)
  local event = threats[uid]
  if not event then
    return 0
  end
  local age = now - event.at
  if age > 4 then
    threats[uid] = nil
    return 0
  end
  return event.damage * math.exp(-age / 2)
end
local function measure(native, entity, eye, look, ownCharacter, recentAttacker, recentAttackAt, threats, now)
  if not validAimEntity(native, entity) then
    return nil, "invalid"
  end
  local reach = native.interaction.entityReach()
  local aimReach = reach * CONFIG.AIM_REACH_MULTIPLIER
  local physics, block = native.config.Physics, native.config.BLOCK or 3
  local params = RaycastParams.new()
  params.FilterType = Enum.RaycastFilterType.Exclude
  params.FilterDescendantsInstances = ownCharacter and { ownCharacter } or {}
  params.IgnoreWater = true
  local half = physics.width * 0.5
  local height = entity.sneak and physics.sneakHeight or physics.height
  local close = Vector3.new(
    math.clamp(eye.X, entity.x - half, entity.x + half),
    math.clamp(eye.Y, entity.y, entity.y + height),
    math.clamp(eye.Z, entity.z - half, entity.z + half)
  )
  local distance = (close - eye).Magnitude
  if distance > aimReach then
    return nil, "outside"
  end
  local path = aimPoint(native, entity, eye) - eye
  if path.Magnitude < 0.001 then
    return nil, "invalid"
  end
  local contact = distance <= reach and attackContact(native, eye, path.Unit)
  local attackable = contact and contact.uid == entity.uid
  if not attackable then
    if distance <= reach then
      return nil, "blocked"
    end
    local model = entityModel(native, entity)
    local hit = workspace:Raycast(eye * block, path * block, params)
    if hit and not (model and hit.Instance:IsDescendantOf(model)) then
      return nil, "blocked"
    end
  end
  local dot = math.clamp(path.Unit:Dot(look), -1, 1)
  local angle = math.acos(dot)
  local front = dot >= 0
  return {
    entity = entity,
    distance = distance,
    reach = aimReach,
    angle = angle,
    attackable = attackable,
    recent = attackable and entity.uid == recentAttacker and now - recentAttackAt <= CONFIG.RECENT_ATTACKER_WINDOW,
    rank = (front and 0 or 2) + (attackable and 0 or 1),
    threat = attackable and threatScore(threats, entity.uid, now) or 0,
  }
end
local function better(candidate, best, current, locked)
  if not candidate then
    return false
  end
  if not best then
    return true
  end
  if candidate.recent ~= best.recent then
    return candidate.recent
  end
  local danger = candidate.threat >= 3 and candidate.threat or 0
  local previousDanger = best.threat >= 3 and best.threat or 0
  if danger ~= previousDanger and (math.min(danger, previousDanger) == 0 or math.abs(danger - previousDanger) >= 1) then
    return danger > previousDanger
  end
  if candidate.rank ~= best.rank then
    return candidate.rank < best.rank
  end
  return best.entity.uid ~= locked and (candidate.entity.uid == current or candidate.angle < best.angle)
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
  local originalTick = native.interaction.tick
  local token = { active = true, nextAim = 0, errorAt = -math.huge }
  local targetId, attackId, lastInRange = nil, nil, 0
  local threats = {}
  local recentAttacker, recentAttackAt = nil, -math.huge
  local previousHealth, pendingDamage
  local function report(value)
    status.lastError = tostring(value)
    if os.clock() - token.errorAt >= 5 then
      token.errorAt = os.clock()
      utils.recordError("killstreak-ffa.native", status.lastError)
    end
  end
  local function attackTicks()
    local ok, value = pcall(native.interaction.attackTicks)
    return ok and finite(value) and value or nil
  end
  local function delayTicks()
    local ok, value = pcall(native.items.delay, native.interaction.heldId())
    return ok and finite(value) and value or 12.5
  end
  local function attackReady()
    if type(native.interaction.attackStrength) == "function" then
      local ok, strength = pcall(native.interaction.attackStrength)
      if ok and finite(strength) then
        return strength >= 1
      end
    end
    local ticks = attackTicks()
    return ticks ~= nil and ticks + 0.5 >= delayTicks()
  end
  local function rate()
    local fn = native.effects and native.effects.attackRate
    local ok, value = pcall(function() return fn and fn(native.player) or 1 end)
    return ok and finite(value) and math.max(0.05, value) or 1
  end
  local function sampleHealth(now)
    local health = native.player:GetAttribute("Health")
    if not finite(health) or health <= 0 then
      previousHealth, pendingDamage = nil, nil
      return
    end
    local damage = previousHealth and previousHealth - health or 0
    previousHealth = health
    if damage > 0.05 then
      if pendingDamage and now <= pendingDamage.untilAt then
        pendingDamage.amount += damage
      else
        pendingDamage = { amount = damage, untilAt = now + 0.18 }
      end
    end
    if not pendingDamage then
      return
    end
    if now > pendingDamage.untilAt then
      pendingDamage = nil
      return
    end
    local state = native.movement.state
    local reach = native.interaction.entityReach() + 0.65
    local maxError = math.rad(55)
    local best, bestScore, second = nil, -math.huge, -math.huge
    for _, entity in ipairs(targets(native)) do
      local swing = entity.swing
      local swingTime = swing and swing.time
      local yaw = entity.headYaw or entity.bodyYaw
      if validAimEntity(native, entity) and swing and swing.swinging and finite(swingTime) and swingTime <= 3 and finite(yaw) then
        local delta = Vector3.new(state.x - entity.x, state.y - entity.y, state.z - entity.z)
        local distance = delta.Magnitude
        if distance <= reach and distance > 0.001 then
          local heading = math.atan2(-delta.X, -delta.Z)
          local error = math.abs(angleDelta(heading, yaw))
          if error <= maxError then
            local score = (1 - distance / reach) * 2 + (1 - error / maxError) + (3 - swingTime) * 0.2
            if score > bestScore then
              best, second, bestScore = entity.uid, bestScore, score
            elseif score > second then
              second = score
            end
          end
        end
      end
    end
    if best and bestScore - second >= 0.35 then
      threats[best] = { damage = threatScore(threats, best, now) + pendingDamage.amount, at = now }
      recentAttacker, recentAttackAt = best, now
      pendingDamage = nil
      token.nextAim = 0
    end
  end
  local function evaluateTarget(uid, eye, look, ownCharacter, now)
    return measure(native, entityById(native, uid), eye, look, ownCharacter, recentAttacker, recentAttackAt, threats, now)
  end
  local function chooseTarget(eye, look, ownCharacter, current, locked, now)
    status.queries = (status.queries or 0) + 1
    local best = locked
    local function consider(entity)
      if not entity or best and best.entity.uid == entity.uid then
        return
      end
      local candidate = measure(native, entity, eye, look, ownCharacter, recentAttacker, recentAttackAt, threats, now)
      if better(candidate, best, current, targetId) then
        best = candidate
      end
    end
    consider(entityById(native, current))
    for _, entity in ipairs(targets(native)) do
      if entity.uid ~= current then
        consider(entity)
      end
    end
    return best
  end
  local function restoreJumpFlag()
    if token.jumpHuman then
      pcall(function() token.jumpHuman.Jump = false end)
      token.jumpHuman = nil
    end
  end
  local function releaseSpace()
    if token.jumpInput and native.input and type(native.input.release) == "function" then
      pcall(native.input.release, "jump")
      token.jumpInput = false
    end
    if token.space and token.virtualInput then
      pcall(function() token.virtualInput:SendKeyEvent(false, Enum.KeyCode.Space, false, game) end)
      token.space = false
    end
  end
  local function spaceJump()
    local ok, input = pcall(function() return game:GetService("VirtualInputManager") end)
    if not ok or game:GetService("UserInputService"):IsKeyDown(Enum.KeyCode.Space) then
      return
    end
    token.virtualInput = input
    token.space = pcall(function() input:SendKeyEvent(true, Enum.KeyCode.Space, false, game) end)
    if token.space then
      scope.delay(0.2, releaseSpace)
    end
  end
  local function planJump()
    if token.jump then
      return
    end
    local physics, tick = native.config.Physics, native.config.TICK or 0.05
    local velocity, ascent = physics.jumpVelocity or 0.42, 0
    for index = 1, 40 do
      ascent = index
      velocity = (velocity - (physics.gravity or 0.08)) * (physics.verticalDrag or 0.98)
      if velocity < 0 then
        break
      end
    end
    local lead = (ascent + 1) * tick
    local remaining = math.max(0, delayTicks() - ((attackTicks() or 0) + 0.5)) / rate() * (native.config.TICK or 0.05)
    token.jump = { due = os.clock() + math.max(0, remaining - lead), stage = 0 }
  end
  local function jumpStep(human, root)
    local jump = token.jump
    if not jump or os.clock() < jump.due then
      return
    end
    local state = native.movement.state
    local ground = state.onGround == true and math.abs(state.vy or 0) < 0.05
    local physicalAir = false
    if human and root and not root.Anchored then
      local mode = human:GetState()
      physicalAir = human.FloorMaterial == Enum.Material.Air and (mode == Enum.HumanoidStateType.Jumping or mode == Enum.HumanoidStateType.Freefall)
      ground = ground and not physicalAir
    end
    if not ground then
      if jump.at then
        jump.airborne = true
        if (state.vy or 0) < 0 and (state.fallDistance or 0) > 0 and state.sprinting and not jump.stoppedSprint then
          if type(native.movement.attackSlowdown) == "function" then
            pcall(native.movement.attackSlowdown)
          end
          jump.stoppedSprint = true
        end
      else
        token.jump = nil
      end
      restoreJumpFlag()
      releaseSpace()
      return
    end
    if jump.airborne then
      token.jump = nil
      return
    end
    local now = os.clock()
    jump.at = jump.at or now
    if jump.stage == 0 then
      jump.stage = 1
      if native.input and type(native.input.press) == "function" and type(native.input.release) == "function" then
        if not native.input.isDown("jump") then
          native.input.press("jump")
          token.jumpInput = true
          scope.delay(0.1, releaseSpace)
        end
      elseif human and root and not root.Anchored and human.Health > 0 and human.FloorMaterial ~= Enum.Material.Air then
        if not human.Jump then
          human.Jump = true
          token.jumpHuman = human
        end
        scope.delay(0.08, restoreJumpFlag)
      else
        jump.stage = 3
        spaceJump()
      end
    elseif jump.stage == 1 and now - jump.at >= 0.12 then
      jump.stage = 2
      if human and human.Health > 0 then
        pcall(function() human:ChangeState(Enum.HumanoidStateType.Jumping) end)
      end
    elseif jump.stage == 2 and now - jump.at >= 0.24 then
      jump.stage = 3
      spaceJump()
    elseif now - jump.at > 0.7 then
      token.jump = nil
    end
  end
  local function callNativeAttack(fn, entityOnly, selected, eye, look)
    local state = native.movement.state
    local contact = attackContact(native, eye, look)
    if not contact or contact.uid ~= selected.uid then
      return false
    end
    local yaw, pitch = state.yaw, state.pitch
    state.yaw, state.pitch = math.atan2(-look.X, -look.Z), math.asin(math.clamp(look.Y, -1, 1))
    local before = attackTicks()
    local ok, reason = pcall(function()
      if entityOnly then
        fn(selected)
      else
        fn("entity", selected, eye, look)
      end
    end)
    state.yaw, state.pitch = yaw, pitch
    local after = attackTicks()
    local sent = before and after and (after < before or after == 0 and native.interaction.lastAttackUid == selected.uid)
    if sent and entityOnly and type(native.interaction.doSwing) == "function" then
      pcall(native.interaction.doSwing)
    end
    if not ok then
      report(reason)
    end
    return sent == true
  end
  local function didAttack()
    status.attacks += 1
    token.observedTicks, token.observedClock = attackTicks(), native.interaction.clock
    if token.critEnabled then
      planJump()
    end
  end
  local function inputTick(eye, look, ...)
    local autoAttack = getSettings()
    local input = native.input
    if
      not token.active
      or not autoAttack
      or not utils.isActive()
      or native.movement.dead
      or safeZone(native, native.movement.state)
      or input.menuOpen()
      or input.isDown("attack")
      or native.interaction.isUsing()
      or not attackReady()
    then
      return originalTick(eye, look, ...)
    end
    local definition = native.items.defs[native.interaction.heldId()]
    if definition and (definition.icicle or definition.grapple or definition.firework) then
      return originalTick(eye, look, ...)
    end
    -- Use the same eye, direction and pick function as the attack tick.
    local selected = attackContact(native, eye, look)
    if not selected then
      return originalTick(eye, look, ...)
    end
    attackId = selected.uid
    local before = attackTicks()
    input.press("attack")
    local result = table.pack(pcall(originalTick, eye, look, ...))
    input.consume("attack")
    input.release("attack")
    local after = attackTicks()
    if before and after and after < before then
      didAttack()
      status.route = "interaction-tick-input"
    end
    if not result[1] then
      error(result[2], 0)
    end
    return table.unpack(result, 2, result.n)
  end
  local function restoreInput()
    if native.interaction.tick == inputTick then
      native.interaction.tick = originalTick
    end
  end
  local function pulse()
    if not token.active or not utils.isActive() then
      return
    end
    status.frames += 1
    local autoAttack, critical, aimLock = getSettings()
    token.critEnabled = critical
    local ownCharacter, human, root = characterParts(native.player)
    local state = native.movement.state
    if
      native.movement.dead
      or human and human.Health <= 0
      or safeZone(native, state)
      or native.input and native.input.menuOpen()
      or native.interaction.isUsing()
    then
      token.aimTarget, token.jump = nil, nil
      targetId, attackId, lastInRange = nil, nil, 0
      previousHealth, pendingDamage = nil, nil
      table.clear(threats)
      recentAttacker, recentAttackAt = nil, -math.huge
      restoreJumpFlag()
      releaseSpace()
      return
    end
    local ticks, clock = attackTicks(), native.interaction.clock
    local held = native.interaction.heldId()
    local melee = native.items.isWeapon(held) or held == native.items.MACE or held == native.items.TRIDENT
    local manualActive = native.input and native.input.isDown("attack") and not native.input.menuOpen()
    if
      critical
      and melee
      and not native.interaction.isUsing()
      and ticks
      and token.observedTicks
      and (
        ticks < token.observedTicks
        or finite(clock) and finite(token.observedClock) and clock > token.observedClock and ticks <= token.observedTicks and manualActive
      )
    then
      planJump()
    end
    if ticks and token.observedTicks and ticks < token.observedTicks then
      local lastUid = native.interaction.lastAttackUid
      if finite(lastUid) and entityById(native, lastUid) then
        attackId = lastUid
      end
    end
    token.observedTicks, token.observedClock = ticks, clock
    if critical then
      jumpStep(human, root)
    else
      token.jump = nil
      restoreJumpFlag()
      releaseSpace()
    end
    if not autoAttack and not aimLock then
      token.aimTarget = nil
      return
    end
    local physics = native.config.Physics
    if not (finite(state.x) and finite(state.y) and finite(state.z)) then
      return
    end
    local eye = Vector3.new(state.x, state.y + (state.crouching and physics.sneakEyeHeight or physics.eyeHeight), state.z)
    local camera = workspace.CurrentCamera
    local look = camera and camera.CFrame.LookVector or CFrame.fromEulerAnglesYXZ(state.pitch, state.yaw, 0).LookVector
    local selected = attackContact(native, eye, look)
    local now = os.clock()
    if aimLock then
      sampleHealth(now)
      local candidate, targetReason
      if targetId then
        candidate, targetReason = evaluateTarget(targetId, eye, look, ownCharacter, now)
        if candidate or targetReason == "blocked" then
          lastInRange = now
        elseif targetReason == "invalid" or now - lastInRange > CONFIG.OUTSIDE_GRACE then
          targetId = nil
        end
      end
      local current = selected and selected.uid
      if attackId and attackId ~= targetId then
        local attacked = evaluateTarget(attackId, eye, look, ownCharacter, now)
        if better(attacked, candidate, current, targetId) then
          targetId, candidate, lastInRange = attackId, attacked, now
        end
      end
      if current and current ~= targetId then
        local aimed = evaluateTarget(current, eye, look, ownCharacter, now)
        if better(aimed, candidate, current, targetId) then
          targetId, candidate, lastInRange = current, aimed, now
        end
      end
      if now >= token.nextAim then
        candidate = chooseTarget(eye, look, ownCharacter, current, candidate, now)
        token.nextAim = now + CONFIG.QUERY_INTERVAL
        if candidate then
          targetId, lastInRange = candidate.entity.uid, now
        end
      end
      token.aimTarget = candidate
    else
      token.aimTarget = nil
      targetId, lastInRange = nil, 0
    end
    local target = token.aimTarget
    status.targetUserId = target and target.entity.uid or selected and selected.uid or nil
    local targetPlayer = target and target.entity.uid > 0 and players:GetPlayerByUserId(target.entity.uid)
    status.targetName = targetPlayer and targetPlayer.Name or target and tostring(target.entity.uid) or nil
    if critical and melee and (selected and autoAttack or manualActive) then
      planJump()
    end
    if
      autoAttack
      and selected
      and melee
      and attackReady()
      and not native.movement.dead
      and not safeZone(native, state)
      and not native.input.menuOpen()
      and not native.interaction.isUsing()
    then
      local definition = native.items.defs[held]
      if not definition or not (definition.icicle or definition.grapple or definition.firework) then
        local sent = false
        if native.startAttack then
          sent = callNativeAttack(native.startAttack, false, selected, eye, look)
        end
        if not sent and native.attackEntity then
          sent = callNativeAttack(native.attackEntity, true, selected, eye, look)
        end
        if sent then
          attackId = selected.uid
          didAttack()
          status.route = "native-attack"
        end
      end
    end
  end
  function token.restore()
    token.active = false
    token.aimTarget, token.jump = nil, nil
    targetId, attackId, lastInRange = nil, nil, 0
    previousHealth, pendingDamage = nil, nil
    table.clear(threats)
    if token.releaseAim then
      token.releaseAim()
    end
    restoreInput()
    restoreJumpFlag()
    releaseSpace()
    if watcher == token then
      watcher = nil
    end
    status.phase = "stopped"
  end
  local autoAttack = getSettings()
  if type(native.interaction.pick) ~= "function" or type(native.interaction.entityReach) ~= "function" then
    return false, "Seleção nativa indisponível."
  end
  if autoAttack then
    local input = native.input
    if not input or type(input.press) ~= "function" or type(input.release) ~= "function" or type(input.consume) ~= "function" then
      return false, "Entrada nativa de ataque indisponível."
    end
    native.interaction.tick = inputTick
  end
  watcher = token
  scope.add(token.restore)
  local service = game:GetService("RunService")
  local binding = "ExodusFFAAim_" .. tostring(scope)
  local function releaseAim() service:UnbindFromRenderStep(binding) end
  scope.add(releaseAim)
  token.releaseAim = releaseAim
  service:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value + 2, function(dt)
    local ok, err = pcall(function()
      local _, _, enabled = getSettings()
      local target = token.aimTarget
      local camera, state = workspace.CurrentCamera, native.movement.state
      if
        not token.active
        or not utils.isActive()
        or not enabled
        or not target
        or not camera
        or native.movement.dead
        or safeZone(native, state)
        or not validEntity(native, target.entity)
        or native.input and native.input.menuOpen()
        or native.interaction.isUsing()
      then
        return
      end
      local physics = native.config.Physics
      local eye = Vector3.new(state.x, state.y + (state.crouching and physics.sneakEyeHeight or physics.eyeHeight), state.z)
      local point = aimPoint(native, target.entity, eye)
      local frame = camera.CFrame
      local delta = point * (native.config.BLOCK or 3) - frame.Position
      if delta.Magnitude < 0.001 then
        return
      end
      local look = frame.LookVector
      local yaw, pitch = math.atan2(-look.X, -look.Z), math.asin(math.clamp(look.Y, -1, 1))
      local desired = delta.Unit
      local desiredYaw, desiredPitch = math.atan2(-desired.X, -desired.Z), math.asin(math.clamp(desired.Y, -1, 1))
      local step = math.clamp(dt, 0, 1 / 30)
      local distanceFactor = math.clamp(target.distance / target.reach, 0, 1)
      local easing = CONFIG.NEAR_SMOOTHING + (CONFIG.FAR_SMOOTHING - CONFIG.NEAR_SMOOTHING) * distanceFactor
      local cap = math.rad(CONFIG.NEAR_TURN_SPEED + (CONFIG.FAR_TURN_SPEED - CONFIG.NEAR_TURN_SPEED) * distanceFactor) * step
      local alpha = 1 - math.exp(-easing * step)
      state.yaw = yaw + math.clamp(angleDelta(desiredYaw, yaw) * alpha, -cap, cap)
      state.pitch = math.clamp(pitch + math.clamp((desiredPitch - pitch) * alpha, -cap, cap), -math.pi / 2, math.pi / 2)
      camera.CFrame = CFrame.new(frame.Position) * CFrame.fromEulerAnglesYXZ(state.pitch, state.yaw, 0)

    end)
    if not ok then
      report(err)
    end
  end)
  scope.connect(service.Heartbeat, function()
    local ok, err = pcall(pulse)
    if not ok then
      report(err)
    end
  end)
  status.phase = "heartbeat"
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
  provides = { "setup", "teardown", "ready", "watch", "getStatus" },
  requires = { Utils = "utils" },
  requiresMethods = { Utils = { "getLocalPlayer", "isActive", "recordError" } },
}
return Native
