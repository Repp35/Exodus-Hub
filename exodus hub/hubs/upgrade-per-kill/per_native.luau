--!optimize 2
local Native = {}
local utils, inputMode, player, run, input, watcher
local status = { phase = "idle", frames = 0, attacks = 0, queries = 0 }
local CONFIG = {
  QUERY_INTERVAL = 0.05,
  AIM_REACH_MULTIPLIER = 1.25,
  OUTSIDE_GRACE = 1,
  RECENT_ATTACKER_WINDOW = 0.85,
  NEAR_TURN_SPEED = 1200,
  FAR_TURN_SPEED = 600,
  NEAR_SMOOTHING = 60,
  FAR_SMOOTHING = 22,
  RETRY_INTERVAL = 1,
}

local function finite(value) return type(value) == "number" and value == value and math.abs(value) < 10000000 end
local function positive(value, fallback) return finite(value) and value > 0 and value or fallback end
local function child(parent, name) return parent and parent:FindFirstChild(name) end
local function angleDelta(target, current) return (target - current + 180) % 360 - 180 end
local function angles(delta, yaw)
  local horizontal = math.sqrt(delta.X * delta.X + delta.Z * delta.Z)
  return horizontal > 0.0001 and math.deg(math.atan2(-delta.X, delta.Z)) or yaw, -math.deg(math.atan2(delta.Y, horizontal))
end
function Native.setup(deps)
  utils, inputMode = deps.Utils, deps.InputMode
  run, input = game:GetService("RunService"), game:GetService("UserInputService")
  player = utils.getLocalPlayer()
  return true
end
function Native.ready() return player ~= nil end
function Native.getStatus() return table.clone(status) end

function Native.watch(parentScope, getSettings)
  if watcher then
    watcher.destroy()
  end
  local scope = parentScope.child()
  local token = { scope = scope, nextQuery = 0, nextAttack = 0, retryAt = 0, errorAt = -math.huge }
  watcher = token
  local apis = {}
  local targetId, attackId, jumpOwner, jumpAt
  local lastInRange = 0
  local healState = { lastDamageAt = -math.huge, damage = 0, nextUse = 0, lastUse = -math.huge }
  local pendingHeal, pendingDamage
  local threats = {}
  local recentAttacker, recentAttackAt = nil, -math.huge
  local resolving, nextResolve = false, 0

  local function releaseJump()
    local controller = jumpOwner
    jumpOwner, jumpAt = nil, nil
    if controller and not input:IsKeyDown(Enum.KeyCode.Space) then
      pcall(controller.setKey, "jump", false)
    end
  end
  local function finishHeal(restore, confirmed)
    local pending = pendingHeal
    pendingHeal = nil
    local controller = apis.controller
    if
      restore
      and pending
      and controller
      and controller.alive
      and controller.selected == pending.slot
      and pending.previous ~= pending.slot
      and (confirmed or os.clock() - pending.started >= 0.05)
    then
      pcall(controller.selectSlot, pending.previous)
    end
  end
  local function clear()
    targetId, attackId, lastInRange = nil, nil, 0
    token.nextQuery = 0
    status.targetUserId, status.targetName = nil, nil
    releaseJump()
    finishHeal(true)
    healState.hp, healState.health, healState.damage, healState.lastDamageAt = nil, nil, 0, -math.huge
    healState.nextEstimate = 0
    table.clear(threats)
    recentAttacker, recentAttackAt = nil, -math.huge
    pendingDamage = nil
  end
  local function load(parent, name)
    local source = child(parent, name)
    if not source or not source:IsA("ModuleScript") then
      return nil
    end
    local ok, value = pcall(require, source)
    return ok and type(value) == "table" and value or nil
  end
  local installAttackInput
  local function resolve()
    local shared = child(game:GetService("ReplicatedStorage"), "Shared")
    local client = child(child(player, "PlayerScripts"), "Client")
    apis.config = apis.config or load(shared, "Config")
    apis.world = apis.world or load(shared, "World")
    apis.blocks = apis.blocks or load(shared, "Blocks")
    apis.items = apis.items or load(shared, "Items")
    apis.controller = apis.controller or load(client, "Controller")
    apis.views = apis.views or load(client, "Views")
    apis.camera = apis.camera or load(client, "CameraCtl")
    local controller = apis.controller
    if not scope.alive then
      return
    end
    if controller and apis.config and apis.views then
      installAttackInput(controller)
    end
    if controller and not token.swingConnected and typeof(controller.onSwing) == "Instance" then
      token.swingConnected = true
      scope.connect(controller.onSwing.Event, function()
        local contact = controller.mouseOver
        if not contact or contact.kind ~= "entity" then
          return
        end
        attackId = contact.id
        status.attackTargetName = tostring(contact.id)
      end)
    end
  end
  local function requestResolve(now)
    if resolving or now < nextResolve then
      return
    end
    resolving, nextResolve = true, now + CONFIG.RETRY_INTERVAL
    scope.defer(function()
      local ok, reason = pcall(resolve)
      resolving = false
      if not ok then
        status.lastError = tostring(reason)
      end
    end)
  end
  local function validActor(id, value, allowBots)
    if type(value) ~= "table" or id == apis.views.localId or value.isLocal or value.mine or value.alive ~= true or value.seen ~= true then
      return false
    end
    local userId = value.folder and value.folder:GetAttribute("UserId")
    local kind = allowBots and value.folder and value.folder:GetAttribute("Kind")
    if not (finite(userId) and userId > 0 or kind == "bot" or kind == "zombie") then
      return false
    end
    if not (finite(value.x) and finite(value.y) and finite(value.z)) then
      return false
    end
    return not (type(apis.views.teammate) == "function" and apis.views.teammate(value))
  end
  local function contactId(contact, allowBots)
    if type(contact) == "table" and contact.kind == "entity" and validActor(contact.id, apis.views.list[contact.id], allowBots) then
      return contact.id
    end
    return nil
  end
  installAttackInput = function(controller)
    if token.attackInputInstalled or type(controller.tick) ~= "function" or type(controller.pressAttack) ~= "function" then
      return
    end
    local tick = controller.tick
    local function tickWithAttack(list, ...)
      local autoAttack = getSettings()
      local now = os.clock()
      if
        not scope.alive
        or not autoAttack
        or not utils.isActive()
        or inputMode.isBlocked()
        or controller.alive ~= true
        or controller.inputLocked
        or controller.frozen
        or controller.noClicks
        or controller.using
        or not apis.camera
        or apis.camera.lobby
        or pendingHeal
        or list ~= apis.views.list
        or now < token.nextAttack
      then
        return tick(list, ...)
      end
      local compute = controller.computeMouseOver
      if type(compute) ~= "function" then
        return tick(list, ...)
      end
      local function checkContact(actors, yaw, pitch)
        local contact = compute(actors, yaw, pitch)
        -- The controller consumes this exact contact during the same tick.
        controller.computeMouseOver = compute
        local id = contactId(contact, true)
        if id then
          controller.pressAttack()
          token.nextAttack = now + 1 / positive(apis.config.AUTOATTACK_CPS, 16)
          status.attacks += 1
          status.attackTargetName = tostring(id)
          status.route = "controller-tick-input"
        end
        return contact
      end
      controller.computeMouseOver = checkContact
      local ok, reason = pcall(tick, list, ...)
      if controller.computeMouseOver == checkContact then
        controller.computeMouseOver = compute
      end
      if not ok then
        error(reason, 0)
      end
    end
    controller.tick = tickWithAttack
    token.attackInputInstalled = true
    scope.add(function()
      if controller.tick == tickWithAttack then
        controller.tick = tick
      end
    end)
  end
  local function threatScore(id, now)
    local event = threats[id]
    if not event then
      return 0
    end
    local age = now - event.at
    if age > 4 then
      threats[id] = nil
      return 0
    end
    return event.damage * math.exp(-age / 2)
  end

  local function sampleHealth(controller, views, config, phys, now)
    local selfView = views.list[views.localId]
    local folder = selfView and selfView.folder
    if not folder then
      healState.hp, healState.health = nil, nil
      return nil
    end
    local health, absorption = folder:GetAttribute("Health"), folder:GetAttribute("Absorption") or 0
    if not finite(health) or not finite(absorption) or health <= 0 then
      healState.hp, healState.health = nil, nil
      return nil
    end
    local effective = health + math.max(0, absorption)
    local damage = healState.hp and healState.hp - effective or 0
    local lostHealth = healState.health and health < healState.health
    healState.hp, healState.health = effective, health
    if damage > 0.05 and (lostHealth or (selfView.hurtTime or 0) > 0 or (controller.hurtTime or 0) > 0) then
      if now - healState.lastDamageAt > 4 then
        healState.damage = 0
      end
      healState.damage = math.max(healState.damage, damage)
      healState.lastDamageAt = now
      if pendingDamage and now <= pendingDamage.untilAt then
        pendingDamage.amount += damage
      else
        pendingDamage = { amount = damage, untilAt = now + 0.18 }
      end
    elseif now - healState.lastDamageAt > 4 then
      healState.damage = 0
    end
    if pendingDamage then
      if now > pendingDamage.untilAt then
        pendingDamage = nil
      else
        local reach = positive(config.REACH_ENTITY, 3) + 0.65
        local best, bestScore, second = nil, -math.huge, -math.huge
        -- The client hurt event does not identify the attacker. Correlate only
        -- nearby swings facing us; leave ambiguous damage unattributed.
        for id, actor in pairs(views.list) do
          if validActor(id, actor) and actor.swinging and finite(actor.swingTicks) and actor.swingTicks <= 3 and finite(actor.yaw) then
            local delta = Vector3.new(phys.x - actor.x, phys.y - actor.y, phys.z - actor.z)
            local distance = delta.Magnitude
            if distance <= reach then
              local heading = angles(delta, actor.yaw)
              local error = math.abs(angleDelta(heading, actor.yaw))
              if error <= 55 then
                local score = (1 - distance / reach) * 2 + (1 - error / 55) + (3 - actor.swingTicks) * 0.2
                if score > bestScore then
                  best, second, bestScore = id, bestScore, score
                elseif score > second then
                  second = score
                end
              end
            end
          end
        end
        if best and bestScore - second >= 0.35 then
          threats[best] = { damage = threatScore(best, now) + pendingDamage.amount, at = now }
          recentAttacker, recentAttackAt = best, now
          pendingDamage = nil
          token.nextQuery = 0
        end
      end
    end
    return effective
  end

  local function solidBlock(id)
    local definition = apis.blocks.get(id)
    return definition ~= nil and definition.solid == true and not definition.invisible
  end
  local function measure(id, eye, camera, phys)
    local value = apis.views.list[id]
    if not validActor(id, value) then
      return nil, "invalid"
    end
    local unit = positive(apis.config.BS, 3)
    local reach = positive(apis.config.REACH_ENTITY, 3)
    local size = positive(value.scale, 1)
    local half = positive(value.boxW, positive(apis.config.PLAYER_WIDTH, 0.6)) * size / 2
    local height = positive(value.boxH, positive(apis.config.PLAYER_HEIGHT, 1.8)) * size
    local origin = Vector3.new(value.x, value.y, value.z)
    local close = Vector3.new(
      math.clamp(eye.X, origin.X - half, origin.X + half),
      math.clamp(eye.Y, origin.Y, origin.Y + height),
      math.clamp(eye.Z, origin.Z - half, origin.Z + half)
    )
    local distance = (close - eye).Magnitude
    if distance > reach * CONFIG.AIM_REACH_MULTIPLIER then
      return nil, "outside"
    end
    local point = origin + Vector3.new(0, math.clamp(eye.Y - origin.Y, height * 0.3, height * 0.8), 0)
    local delta = point - eye
    local desiredYaw, desiredPitch = angles(delta, phys.yaw)
    local yawError = math.abs(angleDelta(desiredYaw, phys.yaw))
    local projected, visible = camera:WorldToViewportPoint(point * unit)
    local front = visible and projected.Z > 0 and yawError <= 90
    local attackable = distance <= reach and contactId(apis.controller.computeMouseOver(apis.views.list, desiredYaw, desiredPitch)) == id
    if not attackable then
      -- The native attack query stops at weapon reach. For the extra aim-only
      -- distance, independently verify that no solid voxel blocks the view.
      if distance <= reach then
        return nil, "blocked"
      end
      if not (apis.world and apis.blocks and type(apis.world.raycast) == "function" and type(apis.blocks.get) == "function") then
        return nil, "blocked"
      end
      local length = delta.Magnitude
      if length > 0.001 then
        local direction = delta / length
        local hit = apis.world.raycast(eye.X, eye.Y, eye.Z, direction.X, direction.Y, direction.Z, length, solidBlock)
        if hit then
          return nil, "blocked"
        end
      end
    end
    return {
      id = id,
      yaw = desiredYaw,
      pitch = desiredPitch,
      angle = yawError + math.abs(desiredPitch - phys.pitch),
      attackable = attackable,
      distance = distance,
      reach = reach * CONFIG.AIM_REACH_MULTIPLIER,
      recent = attackable and id == recentAttacker and os.clock() - recentAttackAt <= CONFIG.RECENT_ATTACKER_WINDOW,
      rank = (front and 0 or 2) + (attackable and 0 or 1),
      threat = attackable and threatScore(id, os.clock()) or 0,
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
    return best.id ~= locked and (candidate.id == current or candidate.angle < best.angle)
  end

  local function choose(eye, camera, phys, current, locked)
    status.queries += 1
    local best = locked
    -- Keep the current target within its priority class; only a target in a
    -- better class (especially one in front) preempts it.
    local function consider(id)
      if id == nil or best and best.id == id then
        return
      end
      local candidate = measure(id, eye, camera, phys)
      if better(candidate, best, current, targetId) then
        best = candidate
      end
    end
    consider(current)
    for id in pairs(apis.views.list) do
      if id ~= current then
        consider(id)
      end
    end
    return best
  end

  local function healStep(controller, views, config, phys, now, enabled)
    if not enabled then
      finishHeal(true)
      return false
    end
    local effective = healState.hp
    if not effective or effective <= 0 then
      finishHeal(false)
      return false
    end
    if pendingHeal then
      local stack = controller.hotbar[pendingHeal.slot]
      local consumed = not stack or stack.id ~= "golden_head" or (stack.count or 0) < pendingHeal.count
      if controller.selected ~= pendingHeal.slot then
        finishHeal(false)
      elseif consumed or now - pendingHeal.started >= 0.65 then
        if consumed then
          status.heals = (status.heals or 0) + 1
        else
          healState.lastUse = -math.huge
        end
        finishHeal(true, consumed)
      else
        return true
      end
      return true
    end
    if now < healState.nextUse or controller.using or controller.keyDown("use") then
      return false
    end
    if now >= (healState.nextEstimate or 0) then
      healState.nextEstimate = now + CONFIG.QUERY_INTERVAL
      local nearby, estimate = false, 0
      local reach = positive(config.REACH_ENTITY, 3) + 1
      local radiusSquared = reach * reach
      local armor = 0
      local items = apis.items
      if items and type(items.get) == "function" then
        for _, stack in pairs(controller.armor or {}) do
          if type(stack) == "table" then
            local definition = items.get(stack.id)
            armor += definition and tonumber(definition.armor) or 0
          end
        end
      end
      local mitigation = math.clamp(1 - armor * positive(config.ARMOR_PER_POINT, 0.03), 0.15, 1)
      for id, actor in pairs(views.list) do
        if validActor(id, actor) then
          local dx, dy, dz = actor.x - phys.x, actor.y - phys.y, actor.z - phys.z
          if dx * dx + dy * dy + dz * dz <= radiusSquared then
            nearby = true
            local held = actor.folder and actor.folder:GetAttribute("Held")
            local definition = items and type(held) == "string" and items.get(held)
            local weapon = definition and positive(definition.attack, 0) or 0
            estimate = math.max(estimate, weapon * mitigation * 1.35)
          end
        end
      end
      if nearby or now - healState.lastDamageAt <= 4 then
        estimate = math.max(estimate, 4 * mitigation)
      end
      healState.weaponEstimate = estimate
    end
    local estimate = math.max(healState.damage, healState.weaponEstimate or 0)
    -- Effective HP includes absorption, and recent actual hits take precedence
    -- over estimated weapon damage. No client prediction guarantees survival.
    status.effectiveHealth, status.predictedHit = effective, estimate
    if estimate <= 0 or effective > 2 * estimate + 0.5 then
      return false
    end
    if now - healState.lastUse < 4 and healState.lastDamageAt <= healState.lastUse then
      return false
    end
    local slot
    for index = 1, 9 do
      local stack = controller.hotbar[index]
      if stack and stack.id == "golden_head" and positive(stack.count, 0) > 0 then
        slot = slot or index
        if index == controller.selected then
          slot = index
          break
        end
      end
    end
    if not slot or controller.mouseOver and controller.mouseOver.kind == "npc" then
      return false
    end
    if type(controller.selectSlot) ~= "function" or type(controller.pressUse) ~= "function" then
      return false
    end
    local previous = controller.selected
    local stack = controller.hotbar[slot]
    controller.selectSlot(slot)
    if controller.selected ~= slot then
      return false
    end
    pendingHeal = { slot = slot, previous = previous, count = stack.count, started = now }
    healState.nextUse, healState.lastUse = now + 0.85, now
    releaseJump()
    controller.pressUse()
    status.healAttempts = (status.healAttempts or 0) + 1
    return true
  end

  local function criticalStep(controller, phys, hasTarget, now)
    if not hasTarget or controller.using or phys.inWater or phys.inLava or controller.carts and controller.carts.riding then
      releaseJump()
      return
    end
    if jumpOwner and (not phys.onGround or now - jumpAt > 0.18) then
      releaseJump()
    end
    if not phys.onGround then
      if finite(phys.my) and phys.my < 0 and phys.sprinting then
        controller.setSprinting(false)
      end
      return
    end
    if jumpOwner or controller.keyDown("jump") or (phys.jumpTicks or 0) > 0 then
      return
    end
    controller.setKey("jump", true)
    jumpOwner, jumpAt = controller, now
  end
  local function frame(dt)
    local now = os.clock()
    if now < token.retryAt then
      return
    end
    if not (apis.controller and apis.views and apis.config and apis.camera and apis.world and apis.blocks and apis.items) then
      requestResolve(now)
    end
    local controller, views, config, cameraCtl = apis.controller, apis.views, apis.config, apis.camera
    if not (controller and views and config and cameraCtl and type(views.list) == "table" and type(controller.phys) == "table") then
      status.phase = "waiting-native"
      return
    end
    local autoAttack, critical, aimLock, autoHeal = getSettings()
    local phys, camera = controller.phys, workspace.CurrentCamera
    if
      not utils.isActive()
      or inputMode.isBlocked()
      or controller.alive ~= true
      or controller.inputLocked
      or controller.frozen
      or controller.noClicks
      or controller.using
      or cameraCtl.lobby
      or not camera
      or not (autoAttack or critical or aimLock or autoHeal)
    then
      clear()
      status.phase = "idle"
      return
    end
    if not finite(phys.yaw) or not finite(phys.pitch) or not (finite(phys.x) and finite(phys.y) and finite(phys.z)) then
      clear()
      return
    end
    status.phase = "combat"
    status.frames += 1
    if aimLock or autoHeal then
      sampleHealth(controller, views, config, phys, now)
    end
    if healStep(controller, views, config, phys, now, autoHeal) then
      status.phase = "healing"
      return
    end
    local x, y, z = controller.eye()
    if not (finite(x) and finite(y) and finite(z)) then
      clear()
      return
    end
    local eye = Vector3.new(x, y, z)
    local current = contactId(controller.computeMouseOver(views.list))
    local candidate
    if aimLock then
      local reason
      if targetId then
        candidate, reason = measure(targetId, eye, camera, phys)
        if candidate or reason == "blocked" then
          lastInRange = now
        elseif reason == "invalid" or now - lastInRange > CONFIG.OUTSIDE_GRACE then
          targetId = nil
        end
      end
      if attackId and attackId ~= targetId then
        local attacked = measure(attackId, eye, camera, phys)
        if better(attacked, candidate, current, targetId) then
          targetId, candidate, lastInRange = attackId, attacked, now
        end
      end
      -- Contact already under the crosshair need not wait for the periodic scan.
      if current and current ~= targetId then
        local aimed = measure(current, eye, camera, phys)
        if better(aimed, candidate, current, targetId) then
          targetId, candidate, lastInRange = current, aimed, now
        end
      end
      if now >= token.nextQuery then
        candidate = choose(eye, camera, phys, current, candidate)
        token.nextQuery = now + CONFIG.QUERY_INTERVAL
        if candidate then
          targetId, lastInRange = candidate.id, now
        end
      end
      if candidate then
        local step = math.clamp(dt, 0, 1 / 30)
        local distanceFactor = math.clamp(candidate.distance / candidate.reach, 0, 1)
        local easing = CONFIG.NEAR_SMOOTHING + (CONFIG.FAR_SMOOTHING - CONFIG.NEAR_SMOOTHING) * distanceFactor
        local speed = CONFIG.NEAR_TURN_SPEED + (CONFIG.FAR_TURN_SPEED - CONFIG.NEAR_TURN_SPEED) * distanceFactor
        local alpha = 1 - math.exp(-easing * step)
        local cap = speed * step
        phys.yaw += math.clamp(angleDelta(candidate.yaw, phys.yaw) * alpha, -cap, cap)
        phys.pitch = math.clamp(phys.pitch + math.clamp((candidate.pitch - phys.pitch) * alpha, -cap, cap), -90, 90)
        current = contactId(controller.computeMouseOver(views.list))
      end
    else
      targetId, lastInRange = nil, 0
    end
    local target = views.list[targetId or current]
    status.targetUserId = target and target.id or nil
    status.targetName = target and target.folder and target.folder:GetAttribute("Name") or nil
    if critical then
      criticalStep(controller, phys, current ~= nil or candidate ~= nil and candidate.attackable, now)
    else
      releaseJump()
    end

  end
  function token.destroy() scope.destroy() end
  scope.add(function()
    clear()
    if watcher == token then
      watcher = nil
    end
    status.phase = "stopped"
  end)
  local binding = "ExodusPERCombat_" .. tostring(scope)
  scope.add(function() run:UnbindFromRenderStep(binding) end)
  -- Apply the game's own look angles before its camera/tick loop consumes them.
  run:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value, function(dt)
    local ok, reason = pcall(frame, dt)
    if not ok then
      releaseJump()
      finishHeal(true)
      token.retryAt = os.clock() + 0.25
      status.lastError = tostring(reason)
      if os.clock() - token.errorAt >= 10 then
        token.errorAt = os.clock()
        utils.recordError("upgrade-per-kill.native", status.lastError)
      end
    end
  end)
  requestResolve(os.clock())
  return true
end
function Native.teardown()
  if watcher then
    watcher.destroy()
  end
  return true
end
Native.__contract = {
  provides = { "setup", "teardown", "ready", "watch", "getStatus" },
  requires = { Utils = "utils", InputMode = "uiinputmode" },
  requiresMethods = { Utils = { "getLocalPlayer", "isActive", "recordError" }, InputMode = { "isBlocked" } },
}
return Native
