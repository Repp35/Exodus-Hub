-- [[ adaptive universal ESP ]]
--!optimize 2
-- @modules esp

local ESP = {}
local utils, lifetime, controller, ui, profiler
local rootScope, observer, physicsScope
local sources, players, objects, markers = {}, {}, {}, {}
local objectList, sourceMarkerKeys, characterOwners = {}, {}, setmetatable({}, { __mode = "k" })
local scanQueue, queued, scanCursor = {}, {}, 1
local objectCursor, active, lastStep = 1, false, -math.huge
local trackedObjectCount, maxTrackedObjects = 0, 8192
local budgetSeconds, frameEma = 0.0005, 1 / 60
local localPlayer
local tagCache = {}
local lastTargetError = -math.huge

local function color(r, g, b, a) return { r = r, g = g, b = b, a = a == nil and 1 or a } end

local CONFIG = {
  persistent = {
    UniversalESPSelectedPlayer = false,
  },
  schema = {
    UniversalESPEnabled = "boolean",
    UniversalESPPlayers = "boolean",
    UniversalESPNPCs = "boolean",
    UniversalESPItems = "boolean",
    UniversalESPMoving = "boolean",
    UniversalESPShowDisplayName = "boolean",
    UniversalESPShowUsername = "boolean",
    UniversalESPShowDistance = "boolean",
    UniversalESPShowHealth = "boolean",
    UniversalESPShowEquipped = "boolean",
    UniversalESPShowRelation = "boolean",
    UniversalESPShowSelf = "boolean",
    UniversalESPShowHighlight = "boolean",
    UniversalESPShowFill = "boolean",
    UniversalESPShowOutline = "boolean",
    UniversalESPShowBox2D = "boolean",
    UniversalESPShowBox3D = "boolean",
    UniversalESPShowHitbox = "boolean",
    UniversalESPShowArrows = "boolean",
    UniversalESPMinDistance = "rate",
    UniversalESPMaxDistance = "rate",
    UniversalESPSelectedPlayer = "text",
    UniversalESPTagList = "tagList",
    UniversalESPPlayerColor = "color",
    UniversalESPAllyColor = "color",
    UniversalESPEnemyColor = "color",
    UniversalESPNPCColor = "color",
    UniversalESPObjectColor = "color",
    UniversalESPSelectedColor = "color",
  },
  defaults = {
    UniversalESPEnabled = false,
    UniversalESPPlayers = true,
    UniversalESPNPCs = true,
    UniversalESPItems = true,
    UniversalESPMoving = true,
    UniversalESPShowDisplayName = true,
    UniversalESPShowUsername = true,
    UniversalESPShowDistance = true,
    UniversalESPShowHealth = true,
    UniversalESPShowEquipped = true,
    UniversalESPShowRelation = true,
    UniversalESPShowSelf = true,
    UniversalESPShowHighlight = true,
    UniversalESPShowFill = false,
    UniversalESPShowOutline = true,
    UniversalESPShowBox2D = false,
    UniversalESPShowBox3D = false,
    UniversalESPShowHitbox = false,
    UniversalESPShowArrows = true,
    UniversalESPMinDistance = 0,
    UniversalESPMaxDistance = 2500,
    UniversalESPSelectedPlayer = "",
    UniversalESPTagList = {},
    UniversalESPPlayerColor = color(0.92, 0.92, 0.98),
    UniversalESPAllyColor = color(0.26, 0.86, 0.46),
    UniversalESPEnemyColor = color(0.98, 0.26, 0.32),
    UniversalESPNPCColor = color(0.75, 0.42, 1),
    UniversalESPObjectColor = color(0.25, 0.78, 1),
    UniversalESPSelectedColor = color(1, 0.78, 0.22),
  },
  constraints = {
    UniversalESPMinDistance = { min = 0, max = 100000 },
    UniversalESPMaxDistance = { min = 1, max = 100000 },
  },
}

local function read(key) return utils and utils.getConfigValue(key) or CONFIG.defaults[key] end
local function playerList()
  local service = utils and utils.getPlayers()
  if not service then
    return {}
  end
  local ok, result = pcall(function() return service:GetPlayers() end)
  return ok and type(result) == "table" and result or {}
end
local function finite(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end
local function vec3(value) return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z) end
local function toColor(value)
  if type(value) ~= "table" then
    return Color3.new(1, 1, 1), 1
  end
  return Color3.new(math.clamp(tonumber(value.r) or 1, 0, 1), math.clamp(tonumber(value.g) or 1, 0, 1), math.clamp(tonumber(value.b) or 1, 0, 1)),
    math.clamp(tonumber(value.a) or 1, 0, 1)
end
local function lower(value) return string.lower(tostring(value or "")) end
local function isAlive(instance) return instance and instance.Parent and instance:IsDescendantOf(workspace) end
local function playerCharacter(instance)
  local model = instance and (instance:IsA("Model") and instance or instance:FindFirstAncestorOfClass("Model"))
  return model and characterOwners[model] or nil
end
local function rootPart(instance)
  if not instance then
    return nil
  end
  if instance:IsA("BasePart") then
    return instance
  end
  if instance:IsA("Model") then
    return instance.PrimaryPart or instance:FindFirstChild("HumanoidRootPart") or instance:FindFirstChildWhichIsA("BasePart", true)
  end
  return instance:FindFirstChildWhichIsA("BasePart", true)
end
local function positionOf(instance)
  local root = rootPart(instance)
  return root and root.Position or nil, root
end
local function cameraSubjectPosition()
  local camera = workspace.CurrentCamera
  local subject = camera and camera.CameraSubject
  if subject and camera.CameraType ~= Enum.CameraType.Scriptable then
    local root = subject:IsA("Humanoid") and (subject.RootPart or subject.Parent and rootPart(subject.Parent)) or rootPart(subject)
    if root and isAlive(root) then
      return root.Position
    end
  end
  if camera and camera.CFrame then
    return camera.CFrame.Position
  end
  local _, root = positionOf(localPlayer and localPlayer.Character)
  return root and root.Position or nil
end
local function firstPerson()
  local character = localPlayer and localPlayer.Character
  local camera = workspace.CurrentCamera
  if not character or not camera then
    return false
  end
  local head = character:FindFirstChild("Head")
  if localPlayer.CameraMode == Enum.CameraMode.LockFirstPerson then
    return true
  end
  if head and camera.CameraType ~= Enum.CameraType.Scriptable then
    return (camera.CFrame.Position - head.Position).Magnitude < 0.85
  end
  return false
end
local function relationFor(player)
  if not player or not localPlayer then
    return "unknown"
  end
  local custom = player:GetAttribute("ExodusTeamRelation")
  if custom == "ally" or custom == "enemy" or custom == "unknown" then
    return custom
  end
  local neutral = player.Neutral == true or localPlayer.Neutral == true
  if not neutral and player.Team and localPlayer.Team then
    return player.Team == localPlayer.Team and "ally" or "enemy"
  end
  if not neutral and player.TeamColor and localPlayer.TeamColor then
    return player.TeamColor == localPlayer.TeamColor and "ally" or "enemy"
  end
  return "unknown"
end
local function healthFor(instance)
  local humanoid = instance and instance:FindFirstChildOfClass("Humanoid")
  if humanoid and humanoid.MaxHealth > 0 then
    return humanoid.Health, humanoid.MaxHealth
  end
  local health = instance and instance:GetAttribute("Health")
  local maxHealth = instance and instance:GetAttribute("MaxHealth")
  if finite(health) and finite(maxHealth) and maxHealth > 0 then
    return health, maxHealth
  end
  return nil, nil
end
local function equipped(instance)
  local tool = instance and instance:FindFirstChildOfClass("Tool")
  return tool and tool.Name or nil
end
local function tags() return tagCache end
local function hasActiveTags() return #tagCache > 0 end
local function refreshTags()
  table.clear(tagCache)
  for _, tag in ipairs(read("UniversalESPTagList") or {}) do
    if tag.enabled ~= false and type(tag.name) == "string" and tag.name ~= "" then
      tagCache[#tagCache + 1] = { name = lower(tag.name), kind = tag.kind or "any" }
    end
  end
end
local function tagKindMatches(tagKind, kind) return tagKind == "any" or tagKind == kind or tagKind == "part" and kind == "moving" end
local function tagMatch(instance, kind, player, equippedName)
  local names = {}
  if instance and instance.Name then
    names[#names + 1] = lower(instance.Name)
  end
  if player then
    names[#names + 1] = lower(player.Name)
    names[#names + 1] = lower(player.DisplayName)
  end
  if equippedName then
    names[#names + 1] = lower(equippedName)
  end
  for _, tag in ipairs(tags()) do
    if tagKindMatches(tag.kind, kind) then
      for _, name in ipairs(names) do
        if tag.name == name then
          return true
        end
      end
    end
  end
  return false
end
local function categoryEnabled(kind)
  if kind == "player" then
    return read("UniversalESPPlayers") == true
  end
  if kind == "npc" then
    return read("UniversalESPNPCs") == true
  end
  if kind == "item" then
    return read("UniversalESPItems") == true
  end
  return read("UniversalESPMoving") == true
end
local function colorFor(target)
  if target.selected then
    return toColor(read("UniversalESPSelectedColor"))
  end
  if target.relation == "ally" then
    return toColor(read("UniversalESPAllyColor"))
  end
  if target.relation == "enemy" then
    return toColor(read("UniversalESPEnemyColor"))
  end
  if target.kind == "npc" then
    return toColor(read("UniversalESPNPCColor"))
  end
  if target.kind == "player" then
    return toColor(read("UniversalESPPlayerColor"))
  end
  return toColor(read("UniversalESPObjectColor"))
end
local function targetName(player, instance)
  if player then
    local display = player.DisplayName
    return display and display ~= "" and display or player.Name
  end
  return instance and instance.Name or "Entity"
end
local function projection(instance, camera)
  if not camera or not instance then
    return nil
  end
  local ok, cf, size = pcall(function() return instance:GetBoundingBox() end)
  if not ok then
    local root = rootPart(instance)
    if not root then
      return nil
    end
    cf, size = root.CFrame, root.Size
  end
  local half = size * 0.5
  local points = {}
  for x = -1, 1, 2 do
    for y = -1, 1, 2 do
      for z = -1, 1, 2 do
        local world = cf:PointToWorldSpace(Vector3.new(half.X * x, half.Y * y, half.Z * z))
        local point, visible = camera:WorldToViewportPoint(world)
        points[#points + 1] = { point = point, visible = visible }
      end
    end
  end
  local viewport = camera.ViewportSize
  local minX, minY, maxX, maxY, any = viewport.X, viewport.Y, 0, 0, false
  for _, item in ipairs(points) do
    if item.point.Z > 0 then
      minX, minY = math.min(minX, item.point.X), math.min(minY, item.point.Y)
      maxX, maxY = math.max(maxX, item.point.X), math.max(maxY, item.point.Y)
      any = true
    end
  end
  if not any then
    return { onScreen = false, x = viewport.X * 0.5, y = viewport.Y * 0.5, angle = 0 }
  end
  local center = Vector2.new((minX + maxX) * 0.5, (minY + maxY) * 0.5)
  local onScreen = center.X >= 0 and center.X <= viewport.X and center.Y >= 0 and center.Y <= viewport.Y
  if onScreen then
    return { onScreen = true, x = center.X, y = center.Y, w = maxX - minX, h = maxY - minY, angle = 0 }
  end
  local direction = center - Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
  if direction.Magnitude < 0.001 then
    direction = Vector2.new(0, -1)
  end
  local angle = math.deg(math.atan2(direction.Y, direction.X)) + 90
  local radius = math.min(viewport.X, viewport.Y) * 0.42
  local edge = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5) + direction.Unit * radius
  return { onScreen = false, x = edge.X, y = edge.Y, angle = angle }
end
local function clearMarker(key)
  local marker = markers[key]
  if marker then
    pcall(marker.destroy)
    markers[key] = nil
  end
end
local function clearAll()
  for key in pairs(markers) do
    clearMarker(key)
  end
end
local function ensureMarker(key, adornee)
  local marker = markers[key]
  if marker and marker.Adornee == adornee then
    return marker
  end
  if marker then
    clearMarker(key)
  end
  marker = ui.createWorldMarker({
    name = "ExodusESP_" .. tostring(key),
    adornee = adornee,
    label = true,
    highlight = read("UniversalESPShowHighlight") == true,
    box2d = true,
    box3d = true,
    arrow = true,
  })
  marker.Adornee = adornee
  markers[key] = marker
  return marker
end
local function render(key, target, perspective, camera)
  local instance = target.adornee
  local position, root = positionOf(instance)
  if not isAlive(instance) or not position or not root or not vec3(position) then
    clearMarker(key)
    return
  end
  local distance = perspective and (perspective - position).Magnitude or math.huge
  local minimum, maximum = tonumber(read("UniversalESPMinDistance")) or 0, tonumber(read("UniversalESPMaxDistance")) or 2500
  if distance < minimum or distance > maximum then
    clearMarker(key)
    return
  end
  target.selected = target.player and read("UniversalESPSelectedPlayer") == target.player.Name
  local selfHidden = target.player == localPlayer and read("UniversalESPShowSelf") ~= true or target.player == localPlayer and firstPerson()
  local item = target.equipped or equipped(instance)
  local matchesTag = tagMatch(instance, target.kind, target.player, item)
  local enabled = categoryEnabled(target.kind) or matchesTag
  if target.player and read("UniversalESPSelectedPlayer") ~= "" and not target.selected then
    enabled = false
  end
  if hasActiveTags() and not matchesTag and not target.selected then
    enabled = false
  end
  if selfHidden or not enabled then
    clearMarker(key)
    return
  end
  local c3, opacity = colorFor(target)
  local labelParts = {}
  if read("UniversalESPShowDisplayName") == true then
    labelParts[#labelParts + 1] = target.label or target.identity or targetName(target.player, instance)
  end
  if read("UniversalESPShowUsername") == true and target.player then
    labelParts[#labelParts + 1] = "@" .. target.player.Name
  end
  if target.role and read("UniversalESPShowRelation") == true then
    labelParts[#labelParts + 1] = tostring(target.role)
  end
  if read("UniversalESPShowRelation") == true and target.relation and target.relation ~= "unknown" then
    labelParts[#labelParts + 1] = target.relation == "ally" and "Ally" or "Enemy"
  end
  if read("UniversalESPShowDistance") == true and finite(distance) then
    labelParts[#labelParts + 1] = string.format("%.0f studs", distance)
  end
  local hp, maxHp = target.health, target.maxHealth
  if not hp then
    hp, maxHp = healthFor(instance)
  end
  local screen = projection(instance, camera)
  local marker = ensureMarker(key, instance)
  marker.update({
    adornee = instance,
    visible = true,
    label = table.concat(labelParts, " · "),
    healthText = read("UniversalESPShowHealth") and hp and string.format("HP %.0f / %.0f", hp, maxHp) or "",
    itemText = read("UniversalESPShowEquipped") and item and ("Item: " .. tostring(item)) or "",
    showLabel = #labelParts > 0,
    showHealth = read("UniversalESPShowHealth") == true and hp ~= nil,
    showItem = read("UniversalESPShowEquipped") == true and item ~= nil,
    color = c3,
    opacity = opacity,
    showFill = read("UniversalESPShowFill") == true,
    showOutline = read("UniversalESPShowOutline") == true and read("UniversalESPShowHighlight") == true,
    showBox2d = read("UniversalESPShowBox2D") == true,
    showBox3d = read("UniversalESPShowBox3D") == true or read("UniversalESPShowHitbox") == true,
    offscreen = read("UniversalESPShowArrows") == true and screen and not screen.onScreen,
    screen = screen,
  })
end
local function safeRender(key, target, perspective, camera)
  local ok, reason = pcall(render, key, target, perspective, camera)
  if not ok and utils and os.clock() - lastTargetError > 2 then
    lastTargetError = os.clock()
    utils.recordError("UniversalESP.Target", tostring(reason))
  end
end
local function enqueue(instance)
  if not instance or queued[instance] then
    return
  end
  if #scanQueue >= 4096 then
    return
  end
  queued[instance] = true
  scanQueue[#scanQueue + 1] = instance
end
local function discover(instance)
  if not instance or not instance.Parent or instance == workspace then
    return
  end
  local player = playerCharacter(instance)
  if player then
    return
  end
  local candidate = instance
  if instance:IsA("BasePart") and instance.Parent and instance.Parent:IsA("Model") then
    candidate = instance.Parent
  end
  if not (candidate:IsA("Model") or candidate:IsA("BasePart") or candidate:IsA("Tool")) then
    return
  end
  local root = rootPart(candidate)
  if not root then
    return
  end
  local kind = candidate:IsA("Tool") and "item" or candidate:IsA("Model") and candidate:FindFirstChildOfClass("Humanoid") and "npc" or "moving"
  local current = objects[candidate]
  local now, pos = os.clock(), root.Position
  if not current then
    if trackedObjectCount >= maxTrackedObjects then
      local evicted
      for _ = 1, #objectList do
        if objectCursor > #objectList then
          objectCursor = 1
        end
        local possible = objectList[objectCursor]
        objectCursor += 1
        local possibleRecord = objects[possible]
        if possibleRecord and not tagMatch(possible, possibleRecord.kind) then
          objects[possible] = nil
          trackedObjectCount -= 1
          clearMarker("object:" .. tostring(possible))
          evicted = true
          break
        end
      end
      if not evicted then
        return
      end
    end
    objects[candidate] = { instance = candidate, kind = kind, position = pos, movedAt = now, moving = false }
    objectList[#objectList + 1] = candidate
    trackedObjectCount += 1
    current = objects[candidate]
  elseif (pos - current.position).Magnitude > 0.08 then
    current.position, current.movedAt, current.moving = pos, now, true
  elseif now - current.movedAt >= 0.45 then
    current.moving = false
  end
end
local function scan()
  local started = os.clock()
  while scanCursor <= #scanQueue and os.clock() - started < budgetSeconds do
    local instance = scanQueue[scanCursor]
    scanQueue[scanCursor], scanCursor = nil, scanCursor + 1
    queued[instance] = nil
    if instance and instance.Parent then
      discover(instance)
      local children = instance:GetChildren()
      for _, child in ipairs(children) do
        enqueue(child)
      end
    end
  end
  if scanCursor > 256 and scanCursor > #scanQueue * 0.5 then
    local compact = {}
    for index = scanCursor, #scanQueue do
      compact[#compact + 1] = scanQueue[index]
    end
    scanQueue, scanCursor = compact, 1
  end
end
local function playerTarget(player)
  local character = player.Character
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  local root = character and rootPart(character)
  if not character or not root or not isAlive(character) or humanoid and humanoid.Health <= 0 then
    return nil
  end
  return {
    player = player,
    adornee = character,
    kind = "player",
    relation = relationFor(player),
    health = humanoid and humanoid.Health or nil,
    maxHealth = humanoid and humanoid.MaxHealth or nil,
    equipped = equipped(character),
    priority = player == localPlayer and 100 or 90,
  }
end
local function sourceTargets()
  local perspective, camera = cameraSubjectPosition(), workspace.CurrentCamera
  for sourceId, source in pairs(sources) do
    local ok, result = pcall(source.getTargets or function() return {} end)
    if ok and type(result) == "table" then
      local seen = {}
      for index, target in pairs(result) do
        if type(target) == "table" and target.adornee then
          local key = "source:" .. sourceId .. ":" .. tostring(target.id or index)
          seen[key] = true
          target.source = true
          safeRender(key, target, perspective, camera)
        end
      end
      local previous = sourceMarkerKeys[sourceId] or {}
      for key in pairs(previous) do
        if not seen[key] then
          clearMarker(key)
        end
      end
      sourceMarkerKeys[sourceId] = seen
    else
      for key in pairs(sourceMarkerKeys[sourceId] or {}) do
        clearMarker(key)
      end
      sourceMarkerKeys[sourceId] = {}
    end
  end
end
local function sourceSuppresses(kind)
  for _, source in pairs(sources) do
    local values = source.suppress or {}
    if values[kind] == true then
      return true
    end
  end
  return false
end
local function update()
  if not active or not read("UniversalESPEnabled") then
    clearAll()
    return
  end
  local started = os.clock()
  scan()
  local perspective, camera = cameraSubjectPosition(), workspace.CurrentCamera
  if not sourceSuppresses("player") then
    for _, player in ipairs(playerList()) do
      local target = playerTarget(player)
      if target then
        safeRender("player:" .. tostring(player.UserId), target, perspective, camera)
      else
        clearMarker("player:" .. tostring(player.UserId))
      end
    end
  end
  local secondaryStarted, processed = os.clock(), 0
  while #objectList > 0 and os.clock() - secondaryStarted < budgetSeconds * 2 and processed < #objectList do
    if objectCursor > #objectList then
      objectCursor = 1
    end
    local instance = objectList[objectCursor]
    objectCursor += 1
    processed += 1
    local record = objects[instance]
    if record and not isAlive(instance) then
      objects[instance] = nil
      trackedObjectCount = math.max(0, trackedObjectCount - 1)
      clearMarker("object:" .. tostring(instance))
    elseif record then
      discover(instance)
      if
        (record.kind == "npc" and read("UniversalESPNPCs") == true)
        or (record.kind == "item" and read("UniversalESPItems") == true)
        or (record.kind == "moving" and record.moving and read("UniversalESPMoving") == true)
        or tagMatch(instance, record.kind)
      then
        safeRender("object:" .. tostring(instance), { adornee = instance, kind = record.kind }, perspective, camera)
      else
        clearMarker("object:" .. tostring(instance))
      end
    end
  end
  if objectCursor > 2048 and objectCursor > #objectList * 0.5 then
    local compact = {}
    for _, instance in ipairs(objectList) do
      if objects[instance] then
        compact[#compact + 1] = instance
      end
    end
    objectList, objectCursor = compact, 1
  end
  for sourceId, previous in pairs(sourceMarkerKeys) do
    if not sources[sourceId] then
      for key in pairs(previous) do
        clearMarker(key)
      end
      sourceMarkerKeys[sourceId] = nil
    end
  end
  sourceTargets()
  frameEma = frameEma * 0.92 + (os.clock() - started) * 0.08
  budgetSeconds = frameEma > 0.012 and 0.00025 or frameEma > 0.008 and 0.0004 or 0.0005
end
local function connectPlayers(scope)
  scope.connect(game:GetService("Players").PlayerAdded, function(player)
    scope.connect(player.CharacterAdded, function(character) characterOwners[character] = player end)
    scope.connect(player.CharacterRemoving, function(character) characterOwners[character] = nil end)
    if player.Character then
      characterOwners[player.Character] = player
    end
  end)
  scope.connect(game:GetService("Players").PlayerRemoving, function(player)
    players[player] = nil
    clearMarker("player:" .. tostring(player.UserId))
  end)
end
function ESP.registerSource(id, source)
  assert(type(id) == "string" and id ~= "", "ESP source id inválido")
  assert(type(source) == "table" and type(source.getTargets) == "function", "ESP source inválida")
  sources[id] = source
  return {
    Disconnect = function()
      if sources[id] == source then
        ESP.unregisterSource(id)
      end
    end,
  }
end
function ESP.unregisterSource(id)
  sources[id] = nil
  local previous = sourceMarkerKeys[id]
  if previous then
    for key in pairs(previous) do
      clearMarker(key)
    end
    sourceMarkerKeys[id] = nil
  end
end
function ESP.getPlayerChoices()
  local result = { { value = "", label = "Nenhum player específico" } }
  for _, player in ipairs(playerList()) do
    result[#result + 1] = { value = player.Name, label = string.format("%s (@%s)", player.DisplayName or player.Name, player.Name) }
  end
  return result
end
function ESP.getStatus()
  local tracked = 0
  for _ in pairs(markers) do
    tracked += 1
  end
  return { enabled = active, targets = #scanQueue, tracked = tracked, frameSeconds = frameEma, budgetSeconds = budgetSeconds }
end
function ESP.setEnabled(value) return utils.setConfig({ UniversalESPEnabled = value == true }) end
function ESP.teardown()
  active = false
  if observer then
    observer:Disconnect()
    observer = nil
  end
  if physicsScope then
    physicsScope.destroy()
    physicsScope = nil
  end
  if rootScope then
    rootScope.destroy()
    rootScope = nil
  end
  clearAll()
  table.clear(sources)
  table.clear(sourceMarkerKeys)
  table.clear(players)
  table.clear(objects)
  table.clear(characterOwners)
  table.clear(queued)
  table.clear(scanQueue)
  table.clear(objectList)
  table.clear(tagCache)
  scanCursor, objectCursor, localPlayer, lastTargetError, trackedObjectCount = 1, 1, nil, -math.huge, 0
  return true
end
function ESP.setup(deps)
  ESP.teardown()
  utils, lifetime, controller, ui, profiler = deps.Utils, deps.Lifetime, deps.Controller, deps.UI, deps.Profiler
  localPlayer = utils.getLocalPlayer()
  rootScope = lifetime.scope()
  active = true
  refreshTags()
  for _, child in ipairs(workspace:GetChildren()) do
    enqueue(child)
  end
  for _, player in ipairs(playerList()) do
    if player.Character then
      characterOwners[player.Character] = player
    end
    rootScope.connect(player.CharacterAdded, function(character) characterOwners[character] = player end)
    rootScope.connect(player.CharacterRemoving, function(character) characterOwners[character] = nil end)
  end
  rootScope.connect(workspace.DescendantAdded, enqueue)
  rootScope.connect(workspace.DescendantRemoving, function(instance)
    if objects[instance] then
      objects[instance] = nil
      trackedObjectCount = math.max(0, trackedObjectCount - 1)
    end
    clearMarker("object:" .. tostring(instance))
  end)
  connectPlayers(rootScope)
  physicsScope = rootScope.child()
  controller.connectPhysics(physicsScope, function()
    local now = os.clock()
    if now - lastStep < 1 / 120 then
      return
    end
    lastStep = now
    local started = profiler and profiler.begin("UniversalESP")
    local ok, reason = pcall(update)
    if profiler then
      profiler.finish("UniversalESP", started)
    end
    if not ok and utils then
      utils.recordError("UniversalESP", tostring(reason))
    end
  end)
  observer = utils.observeConfig(function(changes)
    for key in pairs(changes) do
      if CONFIG.schema[key] then
        if key == "UniversalESPTagList" then
          refreshTags()
        end
        if key == "UniversalESPShowHighlight" then
          clearAll()
        end
        if key == "UniversalESPEnabled" and changes[key] == false then
          clearAll()
        end
        break
      end
    end
  end)
  return true
end

ESP.__config = CONFIG
ESP.definition = {
  column = 1,
  title = "ESP Universal",
  rootKey = "UniversalESPEnabled",
  components = {
    {
      kind = "toggle",
      title = "ESP",
      description = "Mostra players, NPCs, itens e objetos móveis com atualização adaptativa.",
      key = "UniversalESPEnabled",
    },
    { kind = "toggle", title = "Players", key = "UniversalESPPlayers", parentKey = "UniversalESPEnabled", colorKey = "UniversalESPPlayerColor" },
    { kind = "toggle", title = "NPCs / criaturas", key = "UniversalESPNPCs", parentKey = "UniversalESPEnabled", colorKey = "UniversalESPNPCColor" },
    { kind = "toggle", title = "Itens", key = "UniversalESPItems", parentKey = "UniversalESPEnabled", colorKey = "UniversalESPObjectColor" },
    {
      kind = "toggle",
      title = "Tudo que se move",
      description = "Inclui portas, veículos e plataformas que se movem de forma consistente.",
      key = "UniversalESPMoving",
      parentKey = "UniversalESPEnabled",
      colorKey = "UniversalESPObjectColor",
    },
    { kind = "toggle", title = "DisplayName", key = "UniversalESPShowDisplayName", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Username", key = "UniversalESPShowUsername", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Distância", key = "UniversalESPShowDistance", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Vida", key = "UniversalESPShowHealth", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Item equipado", key = "UniversalESPShowEquipped", parentKey = "UniversalESPEnabled" },
    {
      kind = "toggle",
      title = "Team Check",
      description = "Mostra aliado, inimigo ou desconhecido quando o jogo permitir identificar.",
      key = "UniversalESPShowRelation",
      parentKey = "UniversalESPEnabled",
    },
    { kind = "toggle", title = "Mostrar meu personagem", key = "UniversalESPShowSelf", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Highlight", key = "UniversalESPShowHighlight", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Preenchimento", key = "UniversalESPShowFill", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Contorno", key = "UniversalESPShowOutline", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Caixa 2D", key = "UniversalESPShowBox2D", parentKey = "UniversalESPEnabled" },
    { kind = "toggle", title = "Caixa 3D", key = "UniversalESPShowBox3D", parentKey = "UniversalESPEnabled" },
    {
      kind = "toggle",
      title = "Hitbox física",
      description = "Usa a área física identificável; não inventa hitbox quando o jogo não expõe uma.",
      key = "UniversalESPShowHitbox",
      parentKey = "UniversalESPEnabled",
    },
    { kind = "toggle", title = "Setas fora da tela", key = "UniversalESPShowArrows", parentKey = "UniversalESPEnabled" },
    {
      kind = "color",
      title = "Cor de aliados",
      description = "Usada pelo Team Check quando o jogo identifica um aliado.",
      key = "UniversalESPAllyColor",
      parentKey = "UniversalESPEnabled",
    },
    {
      kind = "color",
      title = "Cor de inimigos",
      description = "Usada pelo Team Check quando o jogo identifica um inimigo.",
      key = "UniversalESPEnemyColor",
      parentKey = "UniversalESPEnabled",
    },
    {
      kind = "color",
      title = "Cor do alvo selecionado",
      key = "UniversalESPSelectedColor",
      parentKey = "UniversalESPEnabled",
    },
    {
      kind = "slider",
      title = "Distância mínima",
      key = "UniversalESPMinDistance",
      parentKey = "UniversalESPEnabled",
      min = 0,
      max = 1000,
      increment = 10,
      valueName = "studs",
    },
    {
      kind = "slider",
      title = "Distância máxima",
      key = "UniversalESPMaxDistance",
      parentKey = "UniversalESPEnabled",
      min = 50,
      max = 5000,
      increment = 50,
      valueName = "studs",
    },
    {
      kind = "dropdown",
      title = "Mostrar apenas este player",
      key = "UniversalESPSelectedPlayer",
      parentKey = "UniversalESPEnabled",
      choiceSource = "universalESPPlayers",
      options = { { value = "", label = "Nenhum player específico" } },
    },
    {
      kind = "tagList",
      title = "Tags de objetos",
      description = "Salva vários nomes exatos, como ball, para mostrar somente esses alvos quando necessário.",
      key = "UniversalESPTagList",
      parentKey = "UniversalESPEnabled",
      placeholder = "Nome exato, por exemplo: ball",
    },
  },
}
ESP.__contract = {
  fragment = "esp",
  access = { default = "world.write" },
  provides = { "setup", "teardown", "setEnabled", "registerSource", "unregisterSource", "getPlayerChoices", "getStatus" },
  data = { "definition" },
  requires = { Utils = "utils", Lifetime = "lifetime", Controller = "universalcontroller", UI = "ui", Profiler = "profiler" },
  requiresMethods = {
    Utils = { "getLocalPlayer", "getPlayers", "getConfigValue", "setConfig", "observeConfig", "recordError" },
    Lifetime = { "scope" },
    Controller = { "connectPhysics" },
    UI = { "createWorldMarker" },
    Profiler = { "begin", "finish" },
  },
}
return ESP
