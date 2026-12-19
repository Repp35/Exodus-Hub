-- [[ match_state ]]
--!optimize 2

-- state
local MatchState = {}
local utils, native, players, playersService, world, constants
local lifetime, scope, contactScope, contactRemote, nextContactBind
local contacts, rallyChanged = {}, nil

-- presence
local presenceState, presenceConnections, presenceDeath = {}, {}, nil
local presenceHumanoidState

-- helpers
local function finitePresence(value)
  return utils.isFiniteNumber(value)
end
local function stopPresence()
  if presenceDeath then
    presenceDeath:Disconnect()
    presenceDeath = nil
  end
  for _, connection in ipairs(presenceConnections) do
    if utils and type(utils.untrackGlobal) == "function" then
      utils.untrackGlobal(connection)
    end
    connection:Disconnect()
  end
  presenceConnections, presenceHumanoidState, presenceState = {}, nil, {}
end
local function updatePresence()
  if not players or not world then
    return
  end
  local player = playersService.LocalPlayer
  local _, character, humanoid, root = players.getParts(player and player.UserId)
  local round = world:GetAttribute("MatchStatus") == 6
  local lives = player and player:GetAttribute("Lives")
  local data = native.load("Core", "GameData", "GameData")
  if player and data and type(data.GetFallback) == "function" then
    lives = data:GetFallback(player, "Lives", 0)
  end
  local playing = player and player:GetAttribute("Playing")
  if humanoid ~= presenceHumanoidState then
    if presenceDeath then
      presenceDeath:Disconnect()
      presenceDeath = nil
    end
    presenceHumanoidState = humanoid
    if humanoid and humanoid.Died then
      presenceDeath = humanoid.Died:Connect(function()
        if presenceHumanoidState == humanoid and player.Character == character and world:GetAttribute("MatchStatus") == 6 then
          presenceState.eliminated, presenceState.entered = true, false
        end
      end)
    end
  end
  if presenceState.round == nil then
    presenceState.needsTeleport = not round
  end
  if not round then
    if presenceState.round == true then
      presenceState.entryProof = false
    end
    presenceState.eliminated, presenceState.entered, presenceState.needsTeleport = false, false, true
  elseif presenceState.round == true and presenceState.entered and presenceState.character and presenceState.character ~= character then
    presenceState.eliminated, presenceState.entered = true, false
  end
  if root and presenceState.position and (root.Position - presenceState.position).Magnitude >= 24 then
    presenceState.entryProof = true
  end
  local alive = humanoid ~= nil and humanoid.Health > 0 and root ~= nil and root.Parent ~= nil
  if
    round
    and ((humanoid and humanoid.Health <= 0) or (finitePresence(presenceState.lives) and presenceState.lives > 0 and finitePresence(lives) and lives <= 0))
  then
    presenceState.eliminated = true
  end
  local candidate = round and alive and finitePresence(lives) and lives > 0 and playing ~= false
  if presenceState.entered and not candidate then
    if not alive or playing == false or not finitePresence(lives) or lives <= 0 then
      presenceState.eliminated = true
    end
    presenceState.needsTeleport, presenceState.entryProof = true, false
  end
  presenceState.entered = candidate or false
  presenceState.eliminated = round and not candidate and (not alive or not finitePresence(lives) or lives <= 0) or false
  presenceState.round, presenceState.character, presenceState.position, presenceState.lives = round, character, root and root.Position, lives
end
local function startPresence()
  stopPresence()
  presenceState = {}
  updatePresence()
  local function track(connection)
    presenceConnections[#presenceConnections + 1] = connection
    if type(utils.trackGlobal) == "function" then
      utils.trackGlobal(connection)
    end
  end
  if type(world.GetAttributeChangedSignal) == "function" then
    track(world:GetAttributeChangedSignal("MatchStatus"):Connect(updatePresence))
  end
end

-- contacts
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function bindContacts()
  local now = os.clock()
  if now < (nextContactBind or 0) then
    return
  end
  nextContactBind = now + 0.5
  local remote = native.getRemote("generated", constants.ids.CLASH_HIT_REMOTE)
  if remote == contactRemote and contactScope then
    return
  end
  if contactScope then
    contactScope.destroy()
  end
  contactScope, contactRemote = scope.child(), remote
  if not remote then
    return
  end
  contactScope.connect(remote.OnClientEvent, function(position, by)
    if typeof(position) ~= "Vector3" or not finite(by) then
      return
    end
    local at = os.clock()
    contacts.previous, contacts.latest = contacts.latest, { by = by, at = at }
    if by == playersService.LocalPlayer.UserId then
      contacts.ownCycle = contacts.ownAt and at - contacts.ownAt or nil
      contacts.ownAt = at
    end
    rallyChanged.emit()
  end)
end

-- rally
function MatchState.getRallyState()
  bindContacts()
  return {
    stamp = world:GetAttribute("LastParryAt"),
    by = world:GetAttribute("LastParryBy"),
    target = world:GetAttribute("LastParryTarget"),
    ballTarget = world:GetAttribute("GameBallTarget"),
    lastHit = contacts.latest and table.clone(contacts.latest),
    previousHit = contacts.previous and table.clone(contacts.previous),
    ownAt = contacts.ownAt,
    ownCycle = contacts.ownCycle,
  }
end
function MatchState.observeRally(callback)
  return rallyChanged.connect(callback)
end
function MatchState.getGameContext(training)
  updatePresence()
  local presence, presenceHumanoid = presenceState, presenceHumanoidState
  local player = players and playersService.LocalPlayer
  local placeId = game.PlaceId
  local matchStatus = world and world:GetAttribute("MatchStatus")
  local modeId = world and world:GetAttribute("CurGamemode")
  local lives = player and player:GetAttribute("Lives")
  local playing = player and player:GetAttribute("Playing")
  local afk = player and player:GetAttribute("AFK")
  local roundActive
  if finite(matchStatus) then
    roundActive = matchStatus == 6
  end
  local inMatch = presence.entered == true
  local area = "unknown"
  if inMatch then
    area = "match"
  elseif training then
    area = "training"
  elseif player and finite(lives) then
    area = "lobby"
  end
  return {
    area = area,
    placeId = placeId,
    inMatch = inMatch,
    eliminated = presence.eliminated == true,
    alive = presenceHumanoid ~= nil and presenceHumanoid.Health > 0,
    roundActive = roundActive,
    training = training,
    playing = playing,
    lives = lives,
    afkEnabled = afk == true,
    matchStatus = matchStatus,
    matchStatusName = constants.match.statuses[matchStatus],
    modeId = modeId,
    modeName = constants.match.modes[modeId],
  }
end

-- clash
function MatchState.isNativeClash()
  local source = native.getDefenseSource()
  local player = playersService.LocalPlayer
  if not source or not player or type(source.IsInClash) ~= "function" then
    return false
  end
  local ok, result = pcall(source.IsInClash, source, player)
  return ok and result == true
end
function MatchState.getClashStatus(maxDistance)
  local status = { active = false, source = "exodus", reason = "no_parry" }
  local player = playersService.LocalPlayer
  local at = world:GetAttribute("LastParryAt")
  if not player or not finite(at) then
    return status
  end
  local by, target = world:GetAttribute("LastParryBy"), world:GetAttribute("LastParryTarget")
  local age = world:GetServerTimeNow() - at
  status.lastParryAt, status.age = at, age
  status.maxAge, status.grace = 0.8, 0
  status.maxDistance = finite(maxDistance) and math.max(0, maxDistance) or math.huge
  if not finite(age) or age < 0 or age > status.maxAge then
    status.reason = "expired"
    return status
  end
  local partnerId
  if by == player.UserId then
    partnerId = target
  elseif target == player.UserId then
    partnerId = by
  else
    status.reason = "not_in_pair"
    return status
  end
  if not finite(partnerId) or partnerId <= 0 or partnerId % 1 ~= 0 or partnerId == player.UserId then
    status.reason = "not_in_pair"
    return status
  end
  status.partnerId = partnerId
  local hits = world:GetAttribute("ClashHits")
  if not finite(hits) or hits < 1 then
    status.reason = "no_pair_exchange"
    return status
  end
  local currentTarget = world:GetAttribute("GameBallTarget")
  if finite(currentTarget) and currentTarget ~= player.UserId and currentTarget ~= partnerId then
    status.reason = "third_target"
    return status
  end
  local partner, _, humanoid, other = players.getParts(partnerId)
  local _, _, _, root = players.getParts(player.UserId)
  if not root or not other then
    status.reason = "missing_player"
    return status
  end
  if not humanoid or humanoid.Health <= 0 or partner:GetAttribute("Playing") == false then
    status.reason = "player_dead"
    return status
  end
  status.distance = (root.Position - other.Position).Magnitude
  if not finite(status.distance) or status.distance > status.maxDistance then
    status.reason = "distance"
    return status
  end
  status.active, status.reason = true, "clashing"
  return status
end
function MatchState.IsInClash()
  return MatchState.getClashStatus().active
end
function MatchState.getExodusClashContext()
  local status = MatchState.getClashStatus()
  return status.active and status or nil
end
function MatchState.getNativeClashContext()
  return MatchState.getExodusClashContext()
end
function MatchState.getClashContext(ignoreDistance)
  local player = playersService.LocalPlayer
  if not player then
    return nil
  end
  local lastAt, by, target = world:GetAttribute("LastParryAt"), world:GetAttribute("LastParryBy"), world:GetAttribute("LastParryTarget")
  if not finite(lastAt) or not finite(by) or not finite(target) then
    return nil
  end
  local partnerId = by == player.UserId and target or (target == player.UserId and by or nil)
  if not partnerId or partnerId <= 0 or partnerId == player.UserId then
    return nil
  end
  local age, currentTarget = world:GetServerTimeNow() - lastAt, world:GetAttribute("GameBallTarget")
  if age < 0 or (age > 1 and (age > 2.5 or currentTarget ~= target)) then
    return nil
  end
  local _, _, _, ownRoot = players.getParts(player.UserId)
  local _, _, _, partnerRoot = players.getParts(partnerId)
  if not ownRoot or not partnerRoot then
    return nil
  end
  if ignoreDistance ~= true and (ownRoot.Position - partnerRoot.Position).Magnitude > 35 then
    return nil
  end
  return { partnerId = partnerId, lastParryAt = lastAt, age = age }
end

-- lifecycle
function MatchState.teardown()
  if scope then
    scope.destroy()
  end
  scope, lifetime, contactScope, contactRemote, nextContactBind = nil, nil, nil, nil, nil
  table.clear(contacts)
  if rallyChanged then
    rallyChanged.clear()
  end
  rallyChanged = nil
  stopPresence()
  utils, native, players, playersService, world, constants = nil, nil, nil, nil, nil, nil
end
function MatchState.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  MatchState.teardown()
  utils, native, players, constants = deps.Utils, deps.NativeAccess, deps.Players, deps.GameRules.constants
  lifetime = deps.Lifetime
  rallyChanged = deps.Events.create("Match.contact", utils.recordError)
  scope = lifetime.scope()
  playersService, world = utils.getPlayers(), utils.getWorkspace()
  scope.connect(world:GetAttributeChangedSignal("MatchStatus"), function()
    table.clear(contacts)
  end)
  scope.connect(playersService.LocalPlayer.CharacterAdded, function()
    table.clear(contacts)
  end)
  bindContacts()
  startPresence()
  return true
end

-- module
return MatchState
