--!optimize 2
local Native = {}
local utils, package, watcher
local nextDiscovery = 0
local failure = "O combate do jogo ainda está carregando."
local status = { phase = "idle", ticks = 0, clicks = 0 }
local function child(parent, name) return parent and parent:FindFirstChild(name) end
local function readModule(parent, name)
  local source = child(parent, name)
  assert(source and source:IsA("ModuleScript"), "Módulo nativo indisponível: " .. name)
  local value = require(source)
  assert(type(value) == "table", "API nativa inválida: " .. name)
  return value, source
end
local function methods(value, names)
  for _, name in ipairs(names) do
    assert(type(value[name]) == "function", "Método nativo indisponível: " .. name)
  end
end
local function upvalues(fn, env)
  local executorDebug = env.debug or debug
  local getter = env.getupvalues or executorDebug.getupvalues
  if type(getter) == "function" then
    local ok, values = pcall(getter, fn)
    if ok and type(values) == "table" then
      return values
    end
  end
  getter = env.getupvalue or executorDebug.getupvalue
  local values = {}
  if type(getter) == "function" then
    for index = 1, 128 do
      local ok, first, second = pcall(getter, fn, index)
      if not ok then
        break
      end
      -- Existing upvalues may be nil; later slots can hold the live client tables.
      if first ~= nil or second ~= nil then
        values[index] = second ~= nil and second or first
      end
    end
  end
  return values
end
local function liveInteraction(value)
  return type(value) == "table"
    and type(rawget(value, "clock")) == "number"
    and rawget(value, "clock") > 0
    and type(rawget(value, "tick")) == "function"
    and type(rawget(value, "render")) == "function"
    and type(rawget(value, "attackTicks")) == "function"
    and type(rawget(value, "heldId")) == "function"
    and type(rawget(value, "hotbar")) == "table"
end
local function discover()
  local player = utils.getLocalPlayer()
  local client = child(child(player, "PlayerScripts"), "Client")
  local shared = child(game:GetService("ReplicatedStorage"), "Shared")
  local combatFolder = child(client, "Combat")
  local source = child(combatFolder, "Interaction")
  local loaded, interaction = pcall(readModule, combatFolder, "Interaction")
  local env = type(getgenv) == "function" and getgenv() or _G
  if not loaded or not liveInteraction(interaction) then
    interaction = nil
    if type(env.getgc) == "function" then
      local scanned, objects = pcall(env.getgc, true)
      if scanned and type(objects) == "table" then
        for _, value in pairs(objects) do
          if liveInteraction(value) then
            if not interaction or value.clock > interaction.clock then
              interaction = value
            end
          end
        end
      end
    end
  end
  assert(interaction, "A tabela Interaction em execução ainda não foi encontrada.")
  local movement, animator, input
  -- Resolve the tables captured by the running tick, rather than closure names
  -- or a second uninitialized copy of the game's client modules.
  for _, value in pairs(upvalues(interaction.tick, env)) do
    if type(value) ~= "table" then
      continue
    end
    if liveInteraction(value) and value.heldId == interaction.heldId and value.attackTicks == interaction.attackTicks then
      interaction = value
    elseif type(value.state) == "table" and type(value.teleport) == "function" and type(value.box) == "function" then
      movement = value
    elseif type(value.chars) == "table" and type(value.targets) == "function" then
      animator = value
    elseif type(value.consume) == "function" and type(value.press) == "function" and type(value.menuOpen) == "function" then
      input = value
    end
  end
  movement = movement or readModule(child(client, "Character"), "Movement")
  animator = animator or readModule(child(client, "Character"), "CharacterAnimator")
  input = input or readModule(child(client, "Core"), "Input")
  local config = readModule(shared, "Config")
  local combatRules = readModule(shared, "Combat")
  local items = readModule(shared, "Items")
  methods(interaction, { "tick", "render", "heldId", "attackStrength", "attackTicks", "entityReach", "pick", "isUsing" })
  methods(input, { "consume", "press", "release", "isDown", "menuOpen" })
  methods(movement, { "tick" })
  methods(combatRules, { "distToBox" })
  assert(type(movement.state) == "table" and type(config.Physics) == "table" and type(config.SafeZone) == "table", "Estado nativo indisponível")
  return {
    player = player,
    source = source,
    interaction = interaction,
    movement = movement,
    animator = animator,
    input = input,
    config = config,
    items = items,
    combatRules = combatRules,
  }
end
function Native.setup(deps)
  utils = deps.Utils
  return true
end
function Native.ready()
  if package and package.source and package.source.Parent then
    return true
  end
  if os.clock() < nextDiscovery then
    return false, failure
  end
  nextDiscovery = os.clock() + 1
  local ok, result = pcall(discover)
  if not ok then
    failure = tostring(result)
    status.phase, status.lastError = "unavailable", failure
    return false, failure
  end
  package = result
  return true
end
local function protectedZone(value)
  local zone = package.config.SafeZone
  return value.y > zone.minY and (value.x - zone.x) ^ 2 + (value.z - zone.z) ^ 2 <= zone.radius ^ 2
end
local function candidate(uid)
  if type(uid) ~= "number" or uid <= 0 or uid == package.player.UserId then
    return nil
  end
  local entity = package.animator.chars[uid]
  if not entity or not entity.hasState or entity.dead or not game:GetService("Players"):GetPlayerByUserId(uid) then
    return nil
  end
  return entity
end
local function attackDirection(eye, uid)
  local state, interaction = package.movement.state, package.interaction
  if package.movement.dead or package.input.menuOpen() or interaction.isUsing() or protectedZone(state) or interaction.attackStrength() < 1 then
    return nil
  end
  local definition = package.items.defs[interaction.heldId()]
  -- These left-click branches use a consumable/ability instead of melee.
  if definition and (definition.icicle or definition.grapple or definition.firework) then
    return nil
  end
  local entity = candidate(uid)
  if not entity or protectedZone(entity) then
    return nil
  end
  local physics = package.config.Physics
  local height = entity.sneak and physics.sneakHeight or physics.height
  local width, reach = physics.width, interaction.entityReach()
  local distance = package.combatRules.distToBox(eye.X, eye.Y, eye.Z, entity.x, entity.y, entity.z, width, height)
  if distance > reach then
    return nil
  end
  local half = width * 0.5
  local point = Vector3.new(
    math.clamp(eye.X, entity.x - half + 0.01, entity.x + half - 0.01),
    math.clamp(eye.Y, entity.y + 0.01, entity.y + height - 0.01),
    math.clamp(eye.Z, entity.z - half + 0.01, entity.z + half - 0.01)
  )
  if (point - eye).Magnitude < 0.001 then
    point = Vector3.new(entity.x, entity.y + height * 0.5, entity.z)
  end
  if (point - eye).Magnitude < 0.001 then
    return nil
  end
  local direction = CFrame.lookAt(eye, point).LookVector
  local kind, picked = interaction.pick(eye, direction, 1)
  return kind == "entity" and picked and picked.uid == uid and direction or nil
end
function Native.nearest(eye, look)
  if not package then
    return nil
  end
  local best, bestScore, bestDistance
  local physics = package.config.Physics
  for _, entity in pairs(package.animator.chars) do
    local uid = entity.uid
    if attackDirection(eye, uid) then
      local height = entity.sneak and physics.sneakHeight or physics.height
      local offset = Vector3.new(entity.x, entity.y + height * 0.5, entity.z) - eye
      local distance = offset.Magnitude
      local score = distance > 0.001 and 1 - math.clamp(offset.Unit:Dot(look), -1, 1) or 0
      if not best or score < bestScore or score == bestScore and (distance < bestDistance or distance == bestDistance and uid < best) then
        best, bestScore, bestDistance = uid, score, distance
      end
    end
  end
  return best
end
function Native.getStatus() return table.clone(status) end
function Native.watch(scope, getTarget)
  local ready, reason = Native.ready()
  if not ready then
    return false, reason
  end
  if watcher then
    watcher.restore()
  end
  local native, original = package, package.interaction.tick
  local originalMovement = native.movement.tick
  local token = { active = true, errorAt = -math.huge }
  local function report(reason)
    status.lastError = tostring(reason)
    if os.clock() - token.errorAt >= 5 then
      token.errorAt = os.clock()
      utils.recordError("killstreak-ffa.input", tostring(reason))
    end
  end
  local function restoreAim()
    local aim = token.aim
    if aim then
      token.aim = nil
      if aim.state.yaw == aim.yaw then
        aim.state.yaw = aim.previousYaw
      end
      if aim.state.pitch == aim.pitch then
        aim.state.pitch = aim.previousPitch
      end
    end
  end
  local function replacement(eye, look, ...)
    if not token.active or not utils.isActive() then
      return original(eye, look, ...)
    end
    status.ticks += 1
    status.phase = "running"
    token.jumpRequested, token.critical = false, false
    local interaction, input = native.interaction, native.input
    local savedEye, savedLook = interaction.eye or eye, interaction.look or look
    local aim, injected, renderChanged, wasDown = look, false, false, false
    local prepared, problem = pcall(function()
      wasDown = input.isDown("attack")
      local manualCount = input.consume("attack")
      if manualCount > 0 then
        -- Preserve every genuine click and its held state before the native tick.
        for _ = 1, manualCount do
          input.press("attack")
        end
        if not wasDown then
          input.release("attack")
        end
        return
      end
      local uid = getTarget(eye, look)
      status.targetUserId = uid
      if not uid then
        token.jumpAt = nil
      end
      local direction = uid and attackDirection(eye, uid)
      if not direction then
        return
      end
      local state = native.movement.state
      if utils.getConfigValue("FFAAutoCrit") == true and not (state.inWater or state.inLava or state.flying) then
        token.critical = true
        if state.onGround then
          if token.jumpAt and os.clock() - token.jumpAt > 0.9 then
            token.jumpAt, token.critical = nil, false
          else
            token.jumpAt = token.jumpAt or os.clock()
            token.jumpRequested = true
            return
          end
        elseif state.vy >= 0 or state.fallDistance <= 0 then
          return
        else
          token.jumpAt = nil
        end
      else
        token.jumpAt = nil
      end
      -- Main.gameTick calls this public tick every game tick. Its cached pick
      -- comes from render, so update both the pick and the ray for this click.
      renderChanged = true
      interaction.render(eye, direction, 1)
      if not interaction.targetEntity or interaction.targetEntity.uid ~= uid then
        return
      end
      if token.critical then
        state.sprinting = false
      end
      token.aim = {
        state = state,
        previousYaw = state.yaw,
        previousPitch = state.pitch,
        yaw = math.atan2(-direction.X, -direction.Z),
        pitch = math.asin(math.clamp(direction.Y, -1, 1)),
      }
      state.yaw, state.pitch = token.aim.yaw, token.aim.pitch
      input.press("attack")
      status.clicks += 1
      injected, aim = true, direction
    end)
    if not prepared then
      report(problem)
    end
    if renderChanged and not injected then
      local restored, err = pcall(interaction.render, savedEye, savedLook, 1)
      if not restored then
        report(err)
      end
      renderChanged = false
    end
    local result = table.pack(pcall(original, eye, aim, ...))
    restoreAim()
    if injected then
      -- Never leave a synthetic click queued or release an actual held attack.
      pcall(input.consume, "attack")
      if not wasDown then
        pcall(input.release, "attack")
      end
    end
    if renderChanged then
      local restored, err = pcall(interaction.render, savedEye, savedLook, 1)
      if not restored then
        report(err)
      end
    end
    if not result[1] then
      error(result[2], 0)
    end
    return table.unpack(result, 2, result.n)
  end
  local function movementTick(inputs, ...)
    if token.active and (token.jumpRequested or token.critical) then
      inputs = table.clone(inputs)
      inputs.jump = inputs.jump or token.jumpRequested
      inputs.sprint = false
      native.movement.state.sprinting = false
      native.movement.state.sprintTriggerTime = 0
      token.jumpRequested = false
    end
    return originalMovement(inputs, ...)
  end
  function token.restore()
    token.active = false
    restoreAim()
    if native.interaction.tick == replacement then
      native.interaction.tick = original
    end
    if native.movement.tick == movementTick then
      native.movement.tick = originalMovement
    end
    if watcher == token then
      watcher = nil
    end
  end
  local installed, err = pcall(function()
    native.interaction.tick = replacement
    native.movement.tick = movementTick
  end)
  if not installed then
    token.restore()
    return false, "A tabela nativa de entrada não permite adaptação: " .. tostring(err)
  end
  watcher = token
  scope.add(token.restore)
  status.phase = "linked"
  return true
end
function Native.teardown()
  if watcher then
    watcher.restore()
  end
  package, nextDiscovery = nil, 0
  status.phase = "stopped"
  return true
end
Native.__contract = {
  provides = { "setup", "teardown", "ready", "watch", "nearest", "getStatus" },
  requires = { Utils = "utils" },
  requiresMethods = { Utils = { "getLocalPlayer", "isActive", "recordError", "getConfigValue" } },
}
return Native
