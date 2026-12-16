--!optimize 2
local Native = {}
local utils, inputMode, watcher
local players, world, run, input, player
local status = { phase = "idle", frames = 0, attacks = 0, queries = 0 }
local function finite(value) return type(value) == "number" and value == value and value > 0 and value < 1000000 end
local function child(parent, name) return parent and parent:FindFirstChild(name) end
local function numberAttribute(object, name)
  local value = object and object:GetAttribute(name)
  return finite(value) and value or nil
end
function Native.setup(deps)
  utils, inputMode = deps.Utils, deps.InputMode
  players, world, run, input = game:GetService("Players"), workspace, game:GetService("RunService"), game:GetService("UserInputService")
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
  local token = { scope = scope, nextQuery = 0, lastAttack = -math.huge, errorAt = -math.huge, retryAt = 0 }
  watcher = token
  local apis, modules = {}, {}
  local actors = setmetatable({}, { __mode = "kv" })
  local overlap, ray = OverlapParams.new(), RaycastParams.new()
  overlap.FilterType, ray.FilterType = Enum.RaycastFilterType.Exclude, Enum.RaycastFilterType.Exclude
  ray.IgnoreWater = true
  local character, human, root, tool, toolScope, target, filteredCamera
  local jump, jumpInput, jumpHuman, mouseHeld
  local movementTick, movementAt = nil, -math.huge
  local environment = type(getgenv) == "function" and getgenv() or _G
  local mouseClick = type(environment.mouse1click) == "function" and environment.mouse1click or nil
  local virtualInput
  local function nativeMovement()
    local movement = apis.movement
    local state = movement and movement.state
    if type(state) ~= "table" then
      return nil
    end
    local tick = tonumber(state.ticks)
    if tick and tick ~= movementTick then
      movementTick, movementAt = tick, os.clock()
    end
    return tick and tick > 0 and os.clock() - movementAt < 0.25 and movement or nil
  end
  local function releaseJump()
    if jumpInput then
      pcall(jumpInput.release, "jump")
      jumpInput = nil
    end
    if jumpHuman then
      pcall(function() jumpHuman.Jump = false end)
      jumpHuman = nil
    end
  end
  local function releaseMouse()
    if mouseHeld and virtualInput then
      pcall(virtualInput.SendMouseButtonEvent, virtualInput, mouseHeld.X, mouseHeld.Y, 0, false, game, 0)
      mouseHeld = nil
    end
  end
  local function clear()
    target, jump = nil, nil
    token.nextQuery = 0
    status.targetUserId, status.targetName = nil, nil
    releaseJump()
    releaseMouse()
  end
  local function loadAPI(source)
    if not source or not source:IsA("ModuleScript") then
      return nil
    end
    local cached = modules[source]
    if cached ~= nil then
      return cached or nil
    end
    local ok, value = pcall(require, source)
    if not scope.alive then
      return nil
    end
    modules[source] = ok and type(value) == "table" and value or false
    return modules[source] or nil
  end
  -- Optional adapters are read by exact path, after the main loop is installed.
  -- Target selection and Tool input never wait for an Interaction table or a GC scan.
  local function resolveAPIs()
    local storage = game:GetService("ReplicatedStorage")
    local shared = child(storage, "Shared")
    local client = child(child(player, "PlayerScripts"), "Client")
    apis.config = apis.config or loadAPI(child(shared, "Config"))
    apis.kits = apis.kits or loadAPI(child(shared, "Kits"))
    apis.controller = apis.controller or loadAPI(child(storage, "ControllerInput"))
    apis.weapons = apis.weapons or loadAPI(child(storage, "VoxelWeapons"))
    apis.input = apis.input or loadAPI(child(child(client, "Core"), "Input"))
    apis.movement = apis.movement or loadAPI(child(child(client, "Character"), "Movement"))
  end
  local function scale()
    local value = apis.config and apis.config.BLOCK
    return finite(value) and value or 3
  end
  local function reach()
    local blocks = numberAttribute(tool, "ReachBlocks")
    if blocks then
      return blocks * scale()
    end
    local studs = numberAttribute(tool, "ReachStuds") or numberAttribute(tool, "AttackRange")
    if studs then
      return studs
    end
    local weapons = apis.weapons
    if tool and weapons and type(weapons.Stats) == "function" then
      local ok, stats = pcall(weapons.Stats, tool)
      if ok and type(stats) == "table" then
        if finite(stats.reachBlocks) then
          return stats.reachBlocks * scale()
        elseif finite(stats.reach) then
          return stats.reach
        end
      end
    end
    local kits = apis.kits and apis.kits.byId
    local kit = type(kits) == "table" and kits[player:GetAttribute("Kit") or ""]
    return (type(kit) == "table" and finite(kit.reach) and kit.reach or 3) * scale()
  end
  local function chargeTime()
    local speed = numberAttribute(tool, "AttackSpeed")
    if speed then
      return 1 / speed
    end
    local cooldown = numberAttribute(tool, "AttackCooldown")
    return cooldown or 0.625
  end
  local function grounded()
    local movement = nativeMovement()
    if movement then
      return movement.state.onGround == true
    end
    return human and human.FloorMaterial ~= Enum.Material.Air
  end
  local function planJump()
    local _, critical = getSettings()
    if not critical or jump or not human or not target or not grounded() then
      return
    end
    local movement, ascent = nativeMovement(), nil
    if movement and apis.config and apis.config.Physics then
      local physics = apis.config.Physics
      if finite(physics.jumpVelocity) and finite(physics.gravity) then
        ascent = physics.jumpVelocity / physics.gravity * (apis.config.TICK or 0.05)
      end
    end
    if not ascent then
      local gravity = math.max(1, world.Gravity)
      ascent = human.UseJumpPower and human.JumpPower / gravity or math.sqrt(2 * human.JumpHeight / gravity)
    end
    jump = { due = os.clock() + math.max(0, chargeTime() - (os.clock() - token.lastAttack) - ascent) }
  end
  local function jumpStep()
    if not jump then
      return
    end
    local movement = nativeMovement()
    local state = movement and movement.state
    if not grounded() then
      jump.airborne = true
      releaseJump()
      if state and (state.fallDistance or 0) > 0 and state.sprinting and type(movement.attackSlowdown) == "function" then
        movement.attackSlowdown()
      end
      return
    end
    if jump.airborne then
      jump = nil
      return
    end
    if os.clock() < jump.due then
      return
    end
    if jump.requested then
      if os.clock() - jump.requested > 0.4 then
        releaseJump()
        jump = nil
      end
      return
    end
    jump.requested = os.clock()
    local nativeInput = apis.input
    if
      movement
      and nativeInput
      and nativeInput.enabled == true
      and type(nativeInput.press) == "function"
      and type(nativeInput.release) == "function"
      and type(nativeInput.isDown) == "function"
    then
      if not nativeInput.isDown("jump") then
        nativeInput.press("jump")
        jumpInput = nativeInput
      end
    elseif not root.Anchored and not human.Sit and not human.PlatformStand then
      if not human.Jump then
        human.Jump = true
        jumpHuman = human
      end
      human:ChangeState(Enum.HumanoidStateType.Jumping)
    end
    scope.delay(0.1, releaseJump)
  end
  local function onAttack()
    token.lastAttack = os.clock()
    planJump()
  end
  local function refreshCharacter()
    local current = player.Character
    if current ~= character then
      clear()
      character, human, root = current, nil, nil
      filteredCamera = nil
    end
    if filteredCamera ~= world.CurrentCamera then
      filteredCamera = world.CurrentCamera
      local excluded = current and { current } or {}
      if filteredCamera then
        excluded[#excluded + 1] = filteredCamera
      end
      overlap.FilterDescendantsInstances, ray.FilterDescendantsInstances = excluded, excluded
    end
    human = human and human.Parent == current and human or current and current:FindFirstChildOfClass("Humanoid")
    root = root and root.Parent == current and root or current and (current:FindFirstChild("HumanoidRootPart") or current.PrimaryPart)
    local currentTool = current and current:FindFirstChildOfClass("Tool")
    if tool ~= currentTool then
      clear()
      if toolScope then
        toolScope.destroy()
      end
      tool, toolScope = currentTool, nil
      if tool then
        toolScope = scope.child()
        toolScope.connect(tool.Activated, onAttack)
      end
    end
  end
  local function actor(model)
    if model == character or not model.Parent then
      return nil
    end
    local value = actors[model]
    if not value or not value.root.Parent or value.human and not value.human.Parent then
      local humanoid = model:FindFirstChildOfClass("Humanoid")
      local body = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
      if not humanoid or not body or not body:IsA("BasePart") then
        return nil
      end
      value = { model = model, root = body, human = humanoid, player = players:GetPlayerFromCharacter(model) }
      actors[model] = value
    end
    if value.human.Health <= 0 or model:FindFirstChildOfClass("ForceField") or model:GetAttribute("Dead") == true then
      return nil
    end
    return value
  end
  local function pointInReach(value, eye, radius)
    local body = value.root
    local half = math.max(0.04, math.max(body.Size.X, body.Size.Z) * 0.5)
    local bottom = body.Position.Y - value.human.HipHeight - body.Size.Y * 0.5
    local head = value.model:FindFirstChild("Head")
    local top = head and head:IsA("BasePart") and head.Position.Y + head.Size.Y * 0.5 or body.Position.Y + body.Size.Y * 0.5
    local closest = Vector3.new(
      math.clamp(eye.X, body.Position.X - half, body.Position.X + half),
      math.clamp(eye.Y, bottom, top),
      math.clamp(eye.Z, body.Position.Z - half, body.Position.Z + half)
    )
    local delta = closest - eye
    local distance = delta.Magnitude
    if distance > radius then
      return nil
    end
    -- Aim inside the body, so smoothing crosses the hit box instead of
    -- approaching its outer edge forever.
    local point = Vector3.new(
      math.clamp(eye.X, body.Position.X - half + 0.02, body.Position.X + half - 0.02),
      math.clamp(eye.Y, bottom + 0.02, math.max(bottom + 0.02, top - 0.02)),
      math.clamp(eye.Z, body.Position.Z - half + 0.02, body.Position.Z + half - 0.02)
    )
    delta = point - eye
    if delta.Magnitude < 0.001 then
      point = body.Position
      delta = point - eye
    end
    local hit = world:Raycast(eye, delta, ray)
    if hit and not hit.Instance:IsDescendantOf(value.model) then
      return nil
    end
    return point, distance
  end
  local function ownerOf(part, seen)
    local model = part:FindFirstAncestorOfClass("Model")
    for _ = 1, 5 do
      if not model then
        break
      end
      if not seen or not seen[model] then
        if seen then
          seen[model] = true
        end
        local value = actor(model)
        if value then
          return value
        end
      end
      model = model:FindFirstAncestorOfClass("Model")
    end
    return nil
  end
  local function selectNearby(eye, radius)
    status.queries += 1
    local best, nearest, seen = nil, math.huge, {}
    -- The physics broadphase rejects everything outside attack reach before Lua sees it.
    for _, part in ipairs(world:GetPartBoundsInRadius(eye, radius, overlap)) do
      local value = ownerOf(part, seen)
      if value then
        local _, distance = pointInReach(value, eye, radius)
        if distance and distance < nearest then
          best, nearest = value, distance
        end
      end
    end
    return best
  end
  local function dispatch()
    local nativeInput = apis.input
    if
      nativeMovement()
      and nativeInput
      and nativeInput.enabled == true
      and type(nativeInput.press) == "function"
      and type(nativeInput.release) == "function"
    then
      nativeInput.press("attack")
      nativeInput.release("attack")
      status.route = "native-input"
      return true
    end
    local controller = apis.controller
    if controller and type(controller.BeginTouch) == "function" and type(controller.EndTouch) == "function" then
      if type(controller.IsBlocked) == "function" and controller.IsBlocked() then
        return false
      end
      local began, result = pcall(controller.BeginTouch, "Attack")
      pcall(controller.EndTouch, "Attack")
      if began and result ~= false then
        status.route = "controller"
        return true
      end
    end
    if tool then
      if not tool.Enabled then
        return false
      end
      tool:Activate()
      tool:Deactivate()
      status.route = "tool"
      return true
    end
    if not input:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
      if mouseClick then
        mouseClick()
        status.route = "mouse"
        return true
      end
      if not virtualInput then
        local ok, service = pcall(game.GetService, game, "VirtualInputManager")
        virtualInput = ok and service or false
      end
      if virtualInput then
        local size = world.CurrentCamera.ViewportSize
        mouseHeld = Vector2.new(size.X * 0.5, size.Y * 0.5)
        local sent = pcall(virtualInput.SendMouseButtonEvent, virtualInput, mouseHeld.X, mouseHeld.Y, 0, true, game, 0)
        releaseMouse()
        if not sent then
          virtualInput = false
          return false
        end
        status.route = "virtual-mouse"
        return true
      end
    end
    return false
  end
  local function frame(dt)
    if os.clock() < token.retryAt then
      return
    end
    refreshCharacter()
    local autoAttack, critical, aimLock = getSettings()
    local camera = world.CurrentCamera
    if
      not utils.isActive()
      or not character
      or not human
      or human.Health <= 0
      or not root
      or not camera
      or inputMode.isBlocked()
      or player:GetAttribute("MenuOpen") == true
    then
      clear()
      return
    end
    if not (autoAttack or critical or aimLock) then
      clear()
      return
    end
    status.frames += 1
    local eye = root.Position + Vector3.new(0, root.Size.Y * 0.25, 0)
    if (camera.CFrame.Position - root.Position).Magnitude <= scale() * 2 then
      eye = camera.CFrame.Position
    end
    local radius = reach()
    local point = target and target.model.Parent and target.human.Health > 0 and pointInReach(target, eye, radius)
    if target and not point then
      target = nil
      token.nextQuery = 0
    end
    if os.clock() >= token.nextQuery then
      target = selectNearby(eye, radius)
      token.nextQuery = os.clock() + 0.05
      point = target and pointInReach(target, eye, radius)
    end
    status.targetUserId, status.targetName = target and target.player and target.player.UserId or nil, target and target.model.Name or nil
    if not target or not point then
      jump = nil
      releaseJump()
      return
    end
    if aimLock then
      local position = camera.CFrame.Position
      if (point - position).Magnitude > 0.001 then
        local alpha = 1 - math.exp(-30 * math.clamp(dt, 0, 0.05))
        camera.CFrame = camera.CFrame:Lerp(CFrame.lookAt(position, point), alpha)
        local movement = nativeMovement()
        if movement then
          local look = camera.CFrame.LookVector
          movement.state.yaw, movement.state.pitch = math.atan2(-look.X, -look.Z), math.asin(math.clamp(look.Y, -1, 1))
        end
      end
    end
    if critical then
      jumpStep()
    else
      jump = nil
      releaseJump()
    end
    if not autoAttack then
      return
    end
    -- Dispatch through the game's regular input path at its native acceptance rate.
    -- Critical preparation never blocks or delays these attempts.
    local hit = world:Raycast(eye, camera.CFrame.LookVector * radius, ray)
    local contact = hit and ownerOf(hit.Instance)
    if contact then
      local sent = dispatch()
      if sent then
        status.attacks += 1
        status.attackTargetName = contact.model.Name
        onAttack()
      end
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
  local binding = "ExodusPERNearby_" .. tostring(scope)
  scope.add(function() run:UnbindFromRenderStep(binding) end)
  run:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value + 2, function(dt)
    local ok, err = pcall(frame, dt)
    if not ok then
      token.retryAt = os.clock() + 0.25
      status.lastError = tostring(err)
      if os.clock() - token.errorAt >= 10 then
        token.errorAt = os.clock()
        utils.recordError("upgrade-per-kill.native", status.lastError)
      end
    end
  end)
  scope.defer(resolveAPIs)
  status.phase = "nearby"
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
