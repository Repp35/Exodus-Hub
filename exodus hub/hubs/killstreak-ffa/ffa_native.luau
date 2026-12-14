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
local function evaluate(native, eye, look, players, ownCharacter)
  local physics, block = native.config.Physics, native.config.BLOCK or 3
  local reach = 3
  if type(native.interaction.entityReach) == "function" then
    local ok, value = pcall(native.interaction.entityReach)
    if ok and finite(value) then
      reach = value
    end
  end
  local params = RaycastParams.new()
  params.FilterType = Enum.RaycastFilterType.Exclude
  params.FilterDescendantsInstances = ownCharacter and { ownCharacter } or {}
  params.IgnoreWater = true
  local best
  local candidates, seen = {}, {}
  for _, player in ipairs(players) do
    if player ~= native.player then
      local entity, character = entityFor(native, player)
      if entity then
        seen[entity.uid] = true
        candidates[#candidates + 1] = { entity = entity, character = character }
      end
    end
  end
  local bots = native.animator and native.animator.chars or {}
  if native.animator and type(native.animator.targets) == "function" then
    local ok, live = pcall(native.animator.targets)
    if ok and type(live) == "table" then
      bots = live
    end
  end
  for _, entity in pairs(bots) do
    local uid = entity.uid
    if type(uid) ~= "number" or uid >= 0 or seen[uid] or entity.dead or entity.hasState == false then
      continue
    end
    if not (finite(entity.x) and finite(entity.y) and finite(entity.z)) then
      continue
    end
    local model
    if native.animator and type(native.animator.modelOf) == "function" then
      local ok, value = pcall(native.animator.modelOf, entity)
      if ok then
        model = value
      end
    end
    if entity.isSnow and model and model:GetAttribute("Owner") == native.player.UserId then
      continue
    end
    local human = model and model:FindFirstChildOfClass("Humanoid")
    if human and human.Health <= 0 then
      continue
    end
    seen[uid] = true
    candidates[#candidates + 1] = { entity = entity, character = model }
  end
  for _, candidate in ipairs(candidates) do
    local entity, character = candidate.entity, candidate.character
    if safeZone(native, entity) then
      continue
    end
    local height = entity.sneak and physics.sneakHeight or physics.height
    local half = physics.width * 0.5
    local closest = Vector3.new(
      math.clamp(eye.X, entity.x - half, entity.x + half),
      math.clamp(eye.Y, entity.y, entity.y + height),
      math.clamp(eye.Z, entity.z - half, entity.z + half)
    )
    local gap = closest - eye
    if gap.Magnitude > reach then
      continue
    end
    local center = Vector3.new(entity.x, entity.y + height * 0.5, entity.z)
    local offset = center - eye
    if offset.Magnitude < 0.001 then
      continue
    end
    local point = Vector3.new(
      math.clamp(eye.X, entity.x - half + 0.01, entity.x + half - 0.01),
      math.clamp(eye.Y, entity.y + 0.01, entity.y + height - 0.01),
      math.clamp(eye.Z, entity.z - half + 0.01, entity.z + half - 0.01)
    )
    if (point - eye).Magnitude < 0.001 then
      point = center
    end
    local direction = CFrame.lookAt(eye, point).LookVector
    local hit = workspace:Raycast(eye * block, direction * ((point - eye).Magnitude * block), params)
    if hit and not (character and hit.Instance:IsDescendantOf(character)) then
      continue
    end
    local score = 1 - math.clamp(offset.Unit:Dot(look), -1, 1)
    if
      not best
      or score < best.score
      or score == best.score and (gap.Magnitude < best.distance or gap.Magnitude == best.distance and entity.uid < best.entity.uid)
    then
      best = { entity = entity, direction = direction, score = score, distance = gap.Magnitude }
    end
  end
  return best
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
  local originalTick, tickTarget = native.interaction.tick, native.interaction.tick
  local token = { active = true, route = 1, nextAttempt = 0, errorAt = -math.huge }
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
  local function rate()
    local fn = native.effects and native.effects.attackRate
    local ok, value = pcall(function() return fn and fn(native.player) or 1 end)
    return ok and finite(value) and math.max(0.05, value) or 1
  end
  local function restoreJumpFlag()
    if token.jumpHuman then
      pcall(function() token.jumpHuman.Jump = false end)
      token.jumpHuman = nil
    end
  end
  local function releaseSpace()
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
  local function planJump(human)
    if token.jump and token.jump.airborne then
      return
    end
    local gravity = math.max(1, workspace.Gravity)
    local lead = native.config.Physics.jumpVelocity / math.max(0.001, native.config.Physics.gravity) * (native.config.TICK or 0.05)
    if human then
      if human.UseJumpPower then
        lead = human.JumpPower / gravity
      else
        lead = math.sqrt(2 * human.JumpHeight / gravity)
      end
    end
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
      if human and root and not root.Anchored and human.Health > 0 and human.FloorMaterial ~= Enum.Material.Air then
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
  local function callNative(fn, entityOnly, selected, eye)
    local state = native.movement.state
    local yaw, pitch = state.yaw, state.pitch
    local direction = selected.direction
    if
      token.critEnabled
      and state.sprinting
      and not state.onGround
      and (state.fallDistance or 0) > 0
      and type(native.movement.attackSlowdown) == "function"
    then
      pcall(native.movement.attackSlowdown)
    end
    state.yaw, state.pitch = math.atan2(-direction.X, -direction.Z), math.asin(math.clamp(direction.Y, -1, 1))
    local before = attackTicks()
    local ok, err = pcall(function()
      if entityOnly then
        fn(selected.entity)
      else
        fn("entity", selected.entity, eye, direction)
      end
    end)
    state.yaw, state.pitch = yaw, pitch
    local after = attackTicks()
    local sent = before and after and after < before
    if sent and entityOnly and type(native.interaction.doSwing) == "function" then
      pcall(native.interaction.doSwing)
    end
    if not ok then
      report(err)
    end
    return sent == true
  end
  local function didAttack(human)
    status.attacks += 1
    token.observedTicks, token.observedClock = attackTicks(), native.interaction.clock
    if token.critEnabled then
      planJump(human)
    end
  end
  local function inputTick(eye, look, ...)
    local pending = token.pendingInput
    token.pendingInput = nil
    if not token.active or not pending then
      return originalTick(eye, look, ...)
    end
    local interaction, input = native.interaction, native.input
    local savedEye, savedLook = interaction.eye or eye, interaction.look or look
    local wasDown = input.isDown("attack")
    local prepared, err = pcall(function()
      interaction.render(eye, pending.direction, 1)
      input.press("attack")
    end)
    local before = attackTicks()
    local result = table.pack(pcall(originalTick, eye, prepared and pending.direction or look, ...))
    pcall(input.consume, "attack")
    if not wasDown then
      pcall(input.release, "attack")
    end
    pcall(interaction.render, savedEye, savedLook, 1)
    local after = attackTicks()
    if prepared and before and after and after < before then
      local _, human = characterParts(native.player)
      didAttack(human)
    end
    if not prepared then
      report(err)
    end
    if not result[1] then
      error(result[2], 0)
    end
    return table.unpack(result, 2, result.n)
  end
  local function restoreInput()
    token.pendingInput = nil
    if native.interaction.tick == inputTick then
      native.interaction.tick = tickTarget
    end
    if token.unhook then
      token.unhook()
      token.unhook = nil
    end
    originalTick = tickTarget
  end
  local function installInput(mode)
    restoreInput()
    if not native.input or type(native.input.press) ~= "function" or type(native.interaction.render) ~= "function" then
      return false
    end
    if mode == 3 then
      local ok = pcall(function() native.interaction.tick = inputTick end)
      return ok and native.interaction.tick == inputTick
    end
    if type(native.env.hookfunction) ~= "function" then
      return false
    end
    local ok, original = pcall(native.env.hookfunction, tickTarget, inputTick)
    if not ok or type(original) ~= "function" then
      return false
    end
    originalTick = original
    token.unhook = function() pcall(native.env.hookfunction, tickTarget, original) end
    return true
  end
  local function pulse()
    if not token.active or not utils.isActive() then
      return
    end
    status.frames += 1
    local autoAttack, critical = getSettings()
    token.critEnabled = critical
    local ownCharacter, human, root = characterParts(native.player)
    local state = native.movement.state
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
      planJump(human)
    end
    token.observedTicks, token.observedClock = ticks, clock
    if critical then
      jumpStep(human, root)
    else
      token.jump = nil
      restoreJumpFlag()
      releaseSpace()
    end
    if not autoAttack then
      return
    end
    local physics = native.config.Physics
    if not (finite(state.x) and finite(state.y) and finite(state.z)) then
      return
    end
    local eye = Vector3.new(state.x, state.y + (state.crouching and physics.sneakEyeHeight or physics.eyeHeight), state.z)
    local camera = workspace.CurrentCamera
    local look = camera and camera.CFrame.LookVector or CFrame.fromEulerAnglesYXZ(state.pitch, state.yaw, 0).LookVector
    -- Evaluate connected players and native bots once per Heartbeat.
    local selected = evaluate(native, eye, look, game:GetService("Players"):GetPlayers(), ownCharacter)
    status.targetUserId = selected and selected.entity.uid or nil
    if not selected or native.movement.dead or human and human.Health <= 0 or safeZone(native, state) then
      return
    end
    if native.input and native.input.menuOpen() or native.interaction.isUsing() then
      return
    end
    local definition = native.items.defs[held]
    if definition and (definition.icicle or definition.grapple or definition.firework) then
      return
    end
    if native.interaction.attackStrength() < 1 then
      return
    end
    -- Critical preparation never holds, postpones or cancels an attack.
    if os.clock() < token.nextAttempt then
      return
    end
    if token.pendingInput then
      if os.clock() - token.pendingAt < 0.2 then
        return
      end
      token.pendingInput = nil
      token.route = token.route == 3 and 4 or 1
    end
    local sent = false
    if token.route == 1 then
      if native.startAttack then
        sent = callNative(native.startAttack, false, selected, eye)
      end
      if not sent then
        token.route = 2
      end
    elseif token.route == 2 then
      if native.attackEntity then
        sent = callNative(native.attackEntity, true, selected, eye)
      end
      if not sent then
        token.route = 3
      end
    else
      if installInput(token.route) then
        token.pendingInput, token.pendingAt = selected, os.clock()
      else
        token.route = token.route == 3 and 4 or 1
      end
    end
    status.route = token.route
    if sent then
      didAttack(human)
    end
    token.nextAttempt = 0
  end
  function token.restore()
    token.active = false
    restoreInput()
    restoreJumpFlag()
    releaseSpace()
    if watcher == token then
      watcher = nil
    end
    status.phase = "stopped"
  end
  watcher = token
  scope.add(token.restore)
  scope.connect(game:GetService("RunService").Heartbeat, function()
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
