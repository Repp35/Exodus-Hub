-- [[ dash ]]
--!optimize 2

-- state
local Dash = {}
local players, playersService
local abilityAPI, sendMethod
local utils
local handler
local records, recordList, connections = {}, {}, {}
local generation = 0
local PROFILES = { normal = { speed = 120, duration = 0.2 } }
local dashAnimation
local dashStateCache = setmetatable({}, { __mode = "k" })

-- config
local config = {
  MIN_SPEED = 70,
  NORMAL_CONFIRM_TIME = 0.06,
  WIND_BLOCK_TIME = 0.85,
  MAX_MEASURED_SPEED = 400,
  MAX_SAMPLE_GAP = 0.15,
  SIGNAL_GRACE = 0.22,
  DETECTION_GAP = 0.06,
  TICK_INTERVAL = 1 / 120,
  DASH_STATE_CACHE_INTERVAL = 1 / 30,
  UP_DIRECTION = Vector3.new(0, 1, 0),
  MIN_DIRECTION_MAGNITUDE = 0.001,
}

-- records
local function now()
  return utils and utils.now() or os.clock()
end
local function rootOf(player, record)
  local _, _, _, root = players.getParts(player.UserId)
  if record then
    record.root = root
  end
  return root
end
local function disconnect(connection)
  if connection then
    if utils then
      utils.untrackGlobal(connection)
    end
    connection:Disconnect()
  end
end

-- estimation
local function estimate(record, time)
  if
    not record.observedAt
    or not record.position
    or not record.velocity
    or time < record.observedAt
    or time < record.positionAt
    or time - record.positionAt > config.MAX_SAMPLE_GAP
  then
    return nil
  end
  local elapsed = time - record.observedAt
  local remaining = math.max(0, PROFILES.normal.duration - elapsed)
  return {
    ability = record.normalConfirmed and "normal" or (record.kind == "wind" and "wind" or "unknown"),
    observedAt = record.observedAt,
    sampledAt = record.positionAt,
    signalActive = record.signalActive,
    position = record.position,
    velocity = record.velocity,
    observedDisplacement = (record.position - record.observedPosition).Magnitude,
    guaranteedRemainingDistance = 0,
    normalModel = record.normalConfirmed and {
      duration = PROFILES.normal.duration,
      elapsedSinceObserved = elapsed,
      estimatedRemaining = remaining,
      estimatedRemainingDistance = record.velocity.Magnitude * remaining,
      estimatedEndPosition = record.position + record.velocity * remaining,
    },
  }
end
local function emit(player, record, position, velocity, previous, time, confirmed)
  local newConfirmation = confirmed and record.confirmedSignalAt ~= record.signalAt
  if not newConfirmation and time - (record.lastDetection or -math.huge) < config.DETECTION_GAP then
    return
  end
  if confirmed then
    record.confirmedSignalAt = record.signalAt
  end
  record.lastDetection = time
  if handler then
    handler({
      player = player,
      userId = player.UserId,
      detectedAt = time,
      position = position,
      velocity = velocity,
      confirmed = confirmed,
      signalAt = record.signalAt,
      signalActive = record.signalActive,
      previousPosition = previous,
      estimate = estimate(record, time),
    })
  end
end

-- sampling
local function resetCharacter(record, character)
  record.kind, record.normalConfirmed, record.windUntil = nil, false, nil
  record.character = character
  record.root, record.position, record.positionAt = nil, nil, nil
  record.lastDetection, record.signalAt, record.signalActive, record.confirmedSignalAt = nil, -math.huge, false, nil
  record.observedAt, record.observedPosition, record.velocity = nil, nil, nil
end
local function observe(player, record, time, suppliedRoot)
  local character = player.Character
  if record.character ~= character then
    resetCharacter(record, character)
  end
  if record.positionAt and time >= record.positionAt and time - record.positionAt < config.TICK_INTERVAL then
    return
  end
  if not character or not character.Parent then
    return
  end
  local root = suppliedRoot or rootOf(player, record)
  if suppliedRoot then
    record.root = suppliedRoot
  end
  if not root then
    record.position, record.positionAt = nil, nil
    return
  end
  local position, velocity = root.Position, root.AssemblyLinearVelocity
  local previous, previousAt = record.position, record.positionAt
  local delta = previousAt and time - previousAt
  if previous and delta and delta > 0 and delta <= config.MAX_SAMPLE_GAP then
    local measured = (position - previous) / delta
    if measured.Magnitude > velocity.Magnitude and measured.Magnitude < config.MAX_MEASURED_SPEED then
      velocity = measured
    end
  end
  local signal = Dash.isPlayerDashing(player)
  if signal and not record.signalActive then
    record.signalAt, record.observedAt, record.observedPosition = time, time, position
  end
  record.signalActive = signal
  local speed = velocity.Magnitude
  local kind, proof = Dash.getPlayerDashKind(player)
  if kind == "wind" or (signal and speed > 140) then
    record.windUntil = time + config.WIND_BLOCK_TIME
  end
  if record.windUntil and time < record.windUntil then
    kind = "wind"
  end
  record.kind = kind
  record.normalConfirmed = signal
      and kind == "normal"
      and speed >= config.MIN_SPEED
      and speed <= 140
      and (proof == "native" or (record.observedAt and time - record.observedAt >= config.NORMAL_CONFIRM_TIME))
    or false
  record.position, record.positionAt, record.velocity = position, time, velocity
  if record.normalConfirmed then
    emit(player, record, position, velocity, previous, time, true)
  end
end

-- tracking
local function removePlayer(player)
  local record = records[player]
  if not record then
    return
  end
  local index, last = record.index, recordList[#recordList]
  if index then
    recordList[index] = last
    recordList[#recordList] = nil
    if last and last ~= record then
      last.index = index
    end
  end
  resetCharacter(record, nil)
  records[player] = nil
end
local function addPlayer(player)
  if records[player] then
    return
  end
  local record = { player = player, index = #recordList + 1, signalAt = -math.huge }
  records[player] = record
  recordList[#recordList + 1] = record
end
local function dashRoot(id)
  local _, character, _, root = players.getParts(id)
  return root, character
end
function Dash.getLocalDashState()
  local ability = abilityAPI.getDashAbility()
  if not ability then
    return false
  end
  return ability.Dashing == true, tonumber(ability.DashSpeed), tonumber(ability.DashTime)
end

-- dash
function Dash.getPlayerDashKind(player)
  if not player then
    return "unknown"
  end
  if playersService and player == playersService.LocalPlayer then
    local list = abilityAPI.getAbilityList()
    local wind = list and list[22]
    if wind and (wind.Dashing == true or wind.Controlling == true) then
      return "wind", "native"
    end
    local ability = abilityAPI.getDashAbility()
    if ability and ability.Dashing == true and ability.DashSpeed == 120 and ability.DashTime == 0.2 and ability.DashTime2 == nil then
      return "normal", "native"
    end
    return "unknown"
  end
  local root, character = dashRoot(player.UserId)
  if not root then
    return "unknown"
  end
  local effect = root:FindFirstChild("WindDash")
  if effect then
    local objects = { effect }
    for _, item in ipairs(effect:GetDescendants()) do
      objects[#objects + 1] = item
    end
    for _, item in ipairs(objects) do
      if (item:IsA("ParticleEmitter") or item:IsA("Beam") or item:IsA("Trail")) and item.Enabled then
        return "wind", "effect"
      end
    end
  end
  local signal = character:GetAttribute("IsDashing")
  if signal ~= true and signal ~= 1 and signal ~= "true" then
    return "unknown"
  end
  if root.AssemblyLinearVelocity.Magnitude > 140 then
    return "wind", "speed"
  end
  return "normal", "shared"
end
function Dash.isPlayerDashing(player)
  if not player then
    return false
  end
  if playersService and player == playersService.LocalPlayer then
    local ability = abilityAPI.getDashAbility()
    return ability ~= nil and ability.Dashing == true
  end
  local character = player.Character
  local cached = dashStateCache[player]
  local time = os.clock()
  if cached and cached.character == character and time >= cached.at and time - cached.at < config.DASH_STATE_CACHE_INTERVAL then
    return cached.value
  end
  local function finish(value)
    cached = cached or {}
    cached.character, cached.at, cached.value = character, time, value
    dashStateCache[player] = cached
    return value
  end
  if not character or not character.Parent then
    return finish(false)
  end
  if character:GetAttribute("IsDashing") == true then
    return finish(true)
  end
  local _, _, humanoid = players.getParts(player.UserId)
  local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
  if not dashAnimation or not dashAnimation.Parent then
    local replicated = utils.getReplicatedStorage()
    local animations = replicated and replicated:FindFirstChild("Animations")
    local movement = animations and animations:FindFirstChild("Movement")
    dashAnimation = movement and movement:FindFirstChild("Dash")
  end
  if not animator or not dashAnimation or not dashAnimation:IsA("Animation") or dashAnimation.AnimationId == "" then
    return finish(false)
  end
  for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
    local animation = track.Animation
    if track.IsPlaying and animation and animation.AnimationId == dashAnimation.AnimationId then
      return finish(true)
    end
  end
  return finish(false)
end

-- actions
local function performDash(direction, upward)
  if not utils or not abilityAPI or not sendMethod or not utils.isActive() then
    return false, "Hub inativo"
  end
  if not abilityAPI.areAbilitiesEnabled() then
    return false, upward and "Habilidades indisponíveis nesta partida" or "Habilidades indisponíveis"
  end
  if not upward then
    if typeof(direction) ~= "Vector3" then
      return false, "Direção indisponível"
    end
    local magnitude = direction.Magnitude
    if magnitude ~= magnitude or magnitude == math.huge or magnitude <= config.MIN_DIRECTION_MAGNITUDE then
      return false, "Direção indisponível"
    end
  end
  local ability = abilityAPI.getDashAbility()
  if not ability then
    return false, upward and "Dash não está equipada ou ainda não carregou" or "Dash indisponível"
  end
  if ability.Dashing then
    return false, upward and "Dash já está em andamento" or "Dash indisponível"
  end
  local moveDir = ability.MoveDir
  local vectorValue = typeof(moveDir) == "Instance" and moveDir:IsA("Vector3Value")
  if not upward and not vectorValue and typeof(moveDir) ~= "Vector3" then
    return false, "Direção do dash indisponível"
  end
  local ok, err = sendMethod.fireDash()
  if not ok then
    return false, tostring(err)
  end
  if not ability.Dashing then
    return false, "Dash indisponível ou em cooldown"
  end
  local targetDirection = upward and config.UP_DIRECTION or direction.Unit
  if vectorValue then
    moveDir.Value = targetDirection
  else
    ability.MoveDir = targetDirection
  end
  return true
end

-- performing
function Dash.upDash()
  return performDash(config.UP_DIRECTION, true)
end
function Dash.dashToward(direction)
  return performDash(direction, false)
end

-- setup
function Dash.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  if type(deps) ~= "table" or type(deps.Utils) ~= "table" or type(deps.Players) ~= "table" then
    return false, "dependências ausentes: Utils ou Players"
  end
  Dash.teardown()
  players, abilityAPI, sendMethod = deps.Players, deps.AbilityInfo, deps.SendMethod
  utils, playersService = deps.Utils, deps.Utils.getPlayers()
  if not playersService then
    return false, "Players indisponível"
  end
  local token = generation
  connections.registry = players.observe(function(kind, player)
    if token ~= generation then
      return
    end
    if kind == "added" then
      addPlayer(player)
    elseif kind == "removing" then
      removePlayer(player)
    elseif kind == "character" then
      local record = records[player]
      if record then
        resetCharacter(record, player.Character)
      end
    end
  end)
  utils.trackGlobal(connections.registry)
  for _, player in ipairs(players.getPlayers()) do
    addPlayer(player)
  end
  return true
end
function Dash.setHandler(callback)
  handler = type(callback) == "function" and callback or nil
  return true
end
function Dash.tick(time, excludeLocal, center, radius)
  if not playersService then
    return
  end
  time = type(time) == "number" and time or now()
  if time ~= time or math.abs(time) == math.huge then
    return
  end
  if type(center) == "number" then
    local player = players.getParts(center)
    local record = player and records[player]
    if record and player.Parent and (not excludeLocal or player ~= playersService.LocalPlayer) then
      observe(player, record, time)
    end
    return
  end
  local limit = typeof(center) == "Vector3" and type(radius) == "number" and radius > 0 and radius * radius or nil
  for i = 1, #recordList do
    local record = recordList[i]
    local player = record.player
    if player.Parent and (not excludeLocal or player ~= playersService.LocalPlayer) then
      if not limit then
        observe(player, record, time)
      else
        local root = rootOf(player, record)
        if root and root.Parent then
          local delta = root.Position - center
          if delta:Dot(delta) <= limit then
            observe(player, record, time, root)
          else
            record.position, record.positionAt, record.signalActive, record.signalAt = nil, nil, false, -math.huge
            record.observedAt, record.observedPosition, record.velocity = nil, nil, nil
          end
        end
      end
    end
  end
end
function Dash.resetState()
  generation += 1
  disconnect(connections.registry)
  connections = {}
  while next(records) do
    removePlayer(next(records))
  end
  table.clear(recordList)
  playersService = nil
end
function Dash.teardown()
  table.clear(dashStateCache)
  dashAnimation = nil
  Dash.resetState()
  utils, handler = nil, nil
  players, abilityAPI, sendMethod = nil, nil, nil
end

-- getters
function Dash.getProfiles()
  return {
    normal = {
      speed = PROFILES.normal.speed,
      duration = PROFILES.normal.duration,
      nominalDistance = PROFILES.normal.speed * PROFILES.normal.duration,
    },
  }
end
function Dash.getEstimate(userId)
  local player = playersService and players.getParts(userId)
  local record = player and records[player]
  if not record then
    return nil
  end
  return estimate(record, now())
end
function Dash.getStatus()
  local count = #recordList
  return {
    schema = utils and utils.apiVersion and utils.apiVersion() or 1,
    players = playersService ~= nil,
    detecting = playersService ~= nil,
    playerCount = count,
  }
end

-- module
return Dash
