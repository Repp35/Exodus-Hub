-- [[ MatchState ]]
--!optimize 2

local MatchState = {}
local utils, native, registry, players, world, presenceTracker, constants
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
function MatchState.getGameContext(training)
  presenceTracker.update()
  local presence, presenceHumanoid = presenceTracker.get()
  local player = players and players.LocalPlayer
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
function MatchState.isNativeClash()
  local source = native.getDefenseSource()
  local player = players.LocalPlayer
  if not source or not player or type(source.IsInClash) ~= "function" then
    return false
  end
  local ok, result = pcall(source.IsInClash, source, player)
  return ok and result == true
end
function MatchState.getClashStatus(maxDistance)
  local status = { active = false, source = "exodus", reason = "no_parry" }
  local player = players.LocalPlayer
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
  local partner, _, humanoid, other = registry.getParts(partnerId)
  local _, _, _, root = registry.getParts(player.UserId)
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
function MatchState.IsInClash() return MatchState.getClashStatus().active end
function MatchState.getExodusClashContext()
  local status = MatchState.getClashStatus()
  return status.active and status or nil
end
function MatchState.getNativeClashContext() return MatchState.getExodusClashContext() end
function MatchState.getClashContext(ignoreDistance)
  local player = players.LocalPlayer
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
  local _, _, _, ownRoot = registry.getParts(player.UserId)
  local _, _, _, partnerRoot = registry.getParts(partnerId)
  if not ownRoot or not partnerRoot then
    return nil
  end
  if ignoreDistance ~= true and (ownRoot.Position - partnerRoot.Position).Magnitude > 35 then
    return nil
  end
  return { partnerId = partnerId, lastParryAt = lastAt, age = age }
end
function MatchState.teardown()
  if presenceTracker then
    presenceTracker.stop()
  end
  utils, native, registry, players, world, presenceTracker, constants = nil, nil, nil, nil, nil, nil, nil
end
function MatchState.setup(deps)
  MatchState.teardown()
  utils, native, registry, constants = deps.Utils, deps.Native, deps.PlayerRegistry, deps.Rules.constants
  players, world = utils.getPlayers(), utils.getWorkspace()
  presenceTracker = deps.Presence.create(utils, registry)
  presenceTracker.start()
  return true
end

MatchState.__contract = {
  provides = {
    "setup",
    "teardown",
    "getGameContext",
    "isNativeClash",
    "getClashStatus",
    "IsInClash",
    "getExodusClashContext",
    "getNativeClashContext",
    "getClashContext",
  },
  requires = { Native = "nativeapi", Utils = "utils", PlayerRegistry = "playerregistry", Presence = "presence", Rules = "rules" },
  requiresMethods = {
    Native = { "getDefenseSource" },
    Utils = { "getPlayers", "getWorkspace", "getRunService", "isFiniteNumber", "trackGlobal", "untrackGlobal" },
    PlayerRegistry = { "getParts" },
    Presence = { "create" },
  },
  requiresData = { Rules = { "constants" } },
}

return MatchState
