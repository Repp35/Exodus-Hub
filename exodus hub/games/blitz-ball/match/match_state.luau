-- [[ match_state ]]
--!optimize 2

-- state
local MatchState = {}

-- create
function MatchState.create(player, settings, stats, status)
  local Players = game:GetService("Players")
  local Collection = game:GetService("CollectionService")
  local uid = player.UserId
  local snapshot

  -- validation
  local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
  end
  local function valid(s)
    return type(s) == "table" and finite(s.r) and finite(s.l) and finite(s.t)
  end
  local function root(id)
    local character
    if id == 0 then
      character = Collection:GetTagged("RallyTrainingBot")[1]
    elseif type(id) == "number" then
      local target = Players:GetPlayerByUserId(id)
      character = target and target.Character
    end
    return character and character:FindFirstChild("HumanoidRootPart")
  end
  local function inRoster(s)
    return s and type(s.players) == "table" and table.find(s.players, uid) ~= nil or false
  end
  local function inClash(s)
    return s and finite(s.clash) and s.clash > 0 and (s.target == uid or s.other == uid) or false
  end

  -- instance
  local instance = {}
  function instance.valid(s)
    return valid(s)
  end
  function instance.root(id)
    return root(id)
  end
  function instance.read()
    return snapshot
  end
  function instance.inRoster(s)
    return inRoster(s)
  end
  function instance.inClash(s)
    return inClash(s)
  end
  function instance.living()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    return humanoid and humanoid.Health > 0 and root(uid)
  end
  function instance.validRound(s, now)
    return s and s.active and inRoster(s) and now - s.t <= 0.45 and not (s.serveAt and now < s.serveAt) or false
  end
  function instance.reset()
    snapshot = nil
    status.observedAt, status.ballSpeed = nil, nil
    status.clash, status.duel, status.inMatch = false, false, false
    status.distance, status.startDistance = nil, nil
    stats.resetSnapshot()
  end

  -- accepting
  function instance.accept(s)
    if not valid(s) then
      return false
    end
    local old = snapshot
    if old and (s.r < old.r or (s.r == old.r and (s.l < old.l or (s.l == old.l and s.t < old.t)))) then
      return false
    end
    if
      old
      and s.r == old.r
      and s.l == old.l
      and s.t == old.t
      and s.recovery == old.recovery
      and s.target == old.target
      and s.active == old.active
      and s.clash == old.clash
      and s.clashTrailing == old.clashTrailing
      and s.other == old.other
      and s.contact == old.contact
      and s.targetReady == old.targetReady
      and s.serveAt == old.serveAt
      and s.ability == old.ability
    then
      return false
    end
    snapshot = s
    stats.snapshot(s, uid)
    status.observedAt = s.t
    status.ballSpeed = finite(s.s) and s.s or nil
    local wasClash = status.clash
    status.clash = s.active == true and inClash(s)
    if status.clash and not wasClash then
      status.startDistance, status.distance = nil, nil
    end
    if settings.distanceInfo and status.clash then
      local opponent = s.target == uid and s.other or s.target
      local mine, other = root(uid), root(opponent)
      if mine and other and mine ~= other then
        status.distance = (mine.Position - other.Position).Magnitude
        if not status.startDistance then
          status.startDistance = status.distance
        end
      end
    end
    status.duel = false
    if settings.duelPanel and s.active and type(s.players) == "table" and #s.players == 2 and table.find(s.players, uid) then
      local function alive(id)
        local part = root(id)
        local character = part and part.Parent
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        return humanoid and humanoid.Health > 0
      end
      status.duel = alive(s.players[1]) and alive(s.players[2]) and true or false
    end
    return true
  end
  function instance.isStaleResult(s)
    local current = snapshot
    return current and (s.r < current.r or (s.r == current.r and s.l < current.l)) or false
  end
  function instance.matchesResult(s)
    return snapshot and s.r == snapshot.r and s.l == snapshot.l or false
  end
  return instance
end

-- module
return MatchState
