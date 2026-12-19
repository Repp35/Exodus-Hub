-- [[ game_info ]]
--!optimize 2

-- state
local GameInfo = {}

-- create
function GameInfo.create(player, settings, stats, status, players, matchState)
  local uid = player.UserId
  local snapshot
  local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
  end
  local function valid(s)
    return type(s) == "table" and finite(s.r) and finite(s.l) and finite(s.t)
  end
  local instance = {}
  function instance.valid(s)
    return valid(s)
  end
  function instance.read()
    return snapshot
  end
  function instance.reset()
    snapshot = nil
    status.observedAt, status.ballSpeed = nil, nil
    status.clash, status.duel, status.inMatch = false, false, false
    status.distance, status.startDistance = nil, nil
    stats.resetSnapshot()
  end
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
    status.clash = s.active == true and matchState.inClash(s)
    if status.clash and not wasClash then
      status.startDistance, status.distance = nil, nil
    end
    if settings.distanceInfo and status.clash then
      local opponent = s.target == uid and s.other or s.target
      local mine, other = players.root(uid), players.root(opponent)
      if mine and other and mine ~= other then
        status.distance = (mine.Position - other.Position).Magnitude
        if not status.startDistance then
          status.startDistance = status.distance
        end
      end
    end
    status.duel = false
    if settings.duelPanel and s.active and type(s.players) == "table" and #s.players == 2 and table.find(s.players, uid) then
      status.duel = players.alive(s.players[1]) and players.alive(s.players[2]) and true or false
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

  -- sync
  function instance.connect(scope, onMotion, onControl)
    local lab = assert(game:GetService("ReplicatedStorage"):WaitForChild("RallyLab", 12), "RallyLab unavailable")
    local motion = assert(lab:WaitForChild("Motion", 5), "RallyLab.Motion unavailable")
    local control = assert(lab:WaitForChild("Control", 5), "RallyLab.Control unavailable")
    assert(motion:IsA("RemoteEvent") or motion:IsA("UnreliableRemoteEvent"), "Motion is not a remote")
    assert(control:IsA("RemoteEvent") or control:IsA("UnreliableRemoteEvent"), "Control is not a remote")
    scope.connect(motion.OnClientEvent, onMotion)
    scope.connect(control.OnClientEvent, onControl)
    return {
      sync = function()
        return pcall(function()
          control:FireServer("sync")
        end)
      end,
    }
  end
  return instance
end

-- module
return GameInfo
