--!optimize 2
local Native = {}
local utils, inputMode, player, run, input, watcher
local status = { phase = "idle", frames = 0, attacks = 0, queries = 0 }
local CONFIG = { QUERY_INTERVAL = 0.05, MAX_YAW = 65, TURN_SPEED = 240, SMOOTHING = 22, RETRY_INTERVAL = 1 }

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
  local resolving, nextResolve = false, 0

  local function releaseJump()
    local controller = jumpOwner
    jumpOwner, jumpAt = nil, nil
    if controller and not input:IsKeyDown(Enum.KeyCode.Space) then
      pcall(controller.setKey, "jump", false)
    end
  end
  local function clear()
    targetId, attackId = nil, nil
    token.nextQuery, token.nextAttack = 0, 0
    status.targetUserId, status.targetName = nil, nil
    releaseJump()
  end
  local function load(parent, name)
    local source = child(parent, name)
    if not source or not source:IsA("ModuleScript") then
      return nil
    end
    local ok, value = pcall(require, source)
    return ok and type(value) == "table" and value or nil
  end
  local function resolve()
    local shared = child(game:GetService("ReplicatedStorage"), "Shared")
    local client = child(child(player, "PlayerScripts"), "Client")
    apis.config = apis.config or load(shared, "Config")
    apis.controller = apis.controller or load(client, "Controller")
    apis.views = apis.views or load(client, "Views")
    apis.camera = apis.camera or load(client, "CameraCtl")
    apis.auto = apis.auto or load(client, "AutoClick")
    apis.screens = apis.screens or load(client, "Screens")
    apis.touch = apis.touch or load(client, "Touch")
    local controller = apis.controller
    if not scope.alive then
      return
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
  local function validActor(id, value)
    if type(value) ~= "table" or id == apis.views.localId or value.isLocal or value.mine or value.alive ~= true or value.seen ~= true then
      return false
    end
    if not (finite(value.x) and finite(value.y) and finite(value.z)) then
      return false
    end
    return not (type(apis.views.teammate) == "function" and apis.views.teammate(value))
  end
  local function contactId(contact)
    if type(contact) == "table" and contact.kind == "entity" and validActor(contact.id, apis.views.list[contact.id]) then
      return contact.id
    end
    return nil
  end
  local function measure(id, eye, camera, phys, requireVisible)
    local value = apis.views.list[id]
    if not validActor(id, value) then
      return nil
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
    if (close - eye).Magnitude > reach then
      return nil
    end
    local point = origin + Vector3.new(0, math.clamp(eye.Y - origin.Y, height * 0.3, height * 0.8), 0)
    local desiredYaw, desiredPitch = angles(point - eye, phys.yaw)
    if requireVisible then
      local projected, visible = camera:WorldToViewportPoint(point * unit)
      if not visible or projected.Z <= 0 or math.abs(angleDelta(desiredYaw, phys.yaw)) > CONFIG.MAX_YAW then
        return nil
      end
    end
    -- Only trust the game's own reach/occlusion query for the proposed aim.
    if contactId(apis.controller.computeMouseOver(apis.views.list, desiredYaw, desiredPitch)) ~= id then
      return nil
    end
    return { id = id, yaw = desiredYaw, pitch = desiredPitch, angle = math.abs(angleDelta(desiredYaw, phys.yaw)) + math.abs(desiredPitch - phys.pitch) }
  end
  local function choose(eye, camera, phys, current)
    status.queries += 1
    -- Prefer the actual opponent being attacked, then the existing lock.
    for _, id in ipairs({ attackId or false, targetId or false, current or false }) do
      if id then
        local candidate = measure(id, eye, camera, phys, true)
        if candidate then
          return candidate
        end
      end
    end
    local best
    for id in pairs(apis.views.list) do
      local candidate = measure(id, eye, camera, phys, true)
      if candidate and (not best or candidate.angle < best.angle) then
        best = candidate
      end
    end
    return best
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
    if not (apis.controller and apis.views and apis.config and apis.camera and apis.auto and apis.screens and apis.touch) then
      requestResolve(now)
    end
    local controller, views, config, cameraCtl = apis.controller, apis.views, apis.config, apis.camera
    if not (controller and views and config and cameraCtl and type(views.list) == "table" and type(controller.phys) == "table") then
      status.phase = "waiting-native"
      return
    end
    local autoAttack, critical, aimLock = getSettings()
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
      or not (autoAttack or critical or aimLock)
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
    local x, y, z = controller.eye()
    if not (finite(x) and finite(y) and finite(z)) then
      clear()
      return
    end
    local eye = Vector3.new(x, y, z)
    local current = contactId(controller.computeMouseOver(views.list))
    local candidate
    if aimLock then
      if attackId then
        candidate = measure(attackId, eye, camera, phys, true)
        if not candidate then
          attackId = nil
        end
      end
      if not candidate and targetId then
        candidate = measure(targetId, eye, camera, phys, true)
      end
      if not candidate and now >= token.nextQuery then
        candidate = choose(eye, camera, phys, current)
        token.nextQuery = now + CONFIG.QUERY_INTERVAL
      end
      targetId = candidate and candidate.id or nil
      if candidate then
        local step = math.clamp(dt, 0, 0.05)
        local alpha = 1 - math.exp(-CONFIG.SMOOTHING * step)
        local cap = CONFIG.TURN_SPEED * step
        phys.yaw += math.clamp(angleDelta(candidate.yaw, phys.yaw) * alpha, -cap, cap)
        phys.pitch = math.clamp(phys.pitch + math.clamp((candidate.pitch - phys.pitch) * alpha, -cap, cap), -90, 90)
        current = contactId(controller.computeMouseOver(views.list))
      end
    else
      targetId = nil
    end
    local target = views.list[targetId or current]
    status.targetUserId = target and target.id or nil
    status.targetName = target and target.folder and target.folder:GetAttribute("Name") or nil
    if critical then
      criticalStep(controller, phys, current ~= nil or candidate ~= nil, now)
    else
      releaseJump()
    end
    if not autoAttack or not current or now < token.nextAttack or controller.keyDown("attack") then
      return
    end
    -- Respect the game's native entitlement rather than changing ownership flags.
    local auto = apis.auto
    if not auto or type(auto.aimOwned) ~= "function" or not auto.aimOwned() then
      status.route = "native-autoattack-unavailable"
      return
    end
    local touch, screens = apis.touch, apis.screens
    if touch and touch.active and screens and screens.settings and screens.settings.autoAttack ~= false then
      -- The game already runs the native auto-attack on touch. Do not duplicate it.
      status.route = "native-autoattack"
      return
    end
    token.nextAttack = now + 1 / positive(config.AUTOATTACK_CPS, 16)
    controller.pressAttack()
    attackId = current
    status.attacks += 1
    status.attackTargetName = tostring(current)
    status.route = "controller-input"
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
