-- [[ match_state ]]
--!optimize 2

-- state
local MatchState = {}

-- create
function MatchState.create(player)
  local uid = player.UserId
  local instance = {}
  local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
  end
  function instance.inRoster(s)
    return s and type(s.players) == "table" and table.find(s.players, uid) ~= nil or false
  end
  function instance.inClash(s)
    return s and finite(s.clash) and s.clash > 0 and (s.target == uid or s.other == uid) or false
  end
  function instance.validRound(s, now)
    return s and s.active and instance.inRoster(s) and now - s.t <= 0.45 and not (s.serveAt and now < s.serveAt) or false
  end
  return instance
end

-- module
return MatchState
