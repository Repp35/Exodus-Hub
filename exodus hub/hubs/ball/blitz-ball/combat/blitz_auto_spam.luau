--!optimize 2
-- React to the observed ball, pair and range; the native clash flag is one signal, not the whole state.
local Spam = {}
function Spam.setup() return true end

function Spam.create(status, T, Rules, uid)
  local pair, lastSample, outsideSamples = nil, nil, 0
  local function finite(x) return type(x) == "number" and x == x and math.abs(x) < math.huge end
  local function vec(x) return typeof(x) == "Vector3" end
  local function pairKey(a, b)
    if type(a) ~= "number" or type(b) ~= "number" or a == b then
      return nil
    end
    return tostring(math.min(a, b)) .. ":" .. tostring(math.max(a, b))
  end
  local controller = {}
  function controller.update(settings, gates, dynamicActive, s, t, me, opponent)
    local key = s and pairKey(s.target, s.other)
    local involved = key and (s.target == uid or s.other == uid)
    local native = gates.clash and involved
    local mine = me and me.Position
    local theirs = opponent and opponent.Position or s and (s.target == uid and s.otherAim or s.aim)
    local distance = vec(mine) and vec(theirs) and (mine - theirs).Magnitude or nil
    local speed = s and finite(s.s) and math.max(s.s, 0) or 0
    local minimum = math.clamp(speed * (T.ClashMinLegTime or 0.035) * 0.1, 0.45, 3)
    local maximum = math.min(T.ClashDistance, speed * T.ClashTimeout * 0.5 + T.BodyRadius + T.BallRadius)
    -- Speed-dependent range filters the current pair before the native clash flag arrives; a confirmed clash overrides it.
    local inObservedRange = distance and distance >= minimum and distance <= math.max(minimum, maximum)
    status.autoDistance, status.autoRangeMin, status.autoRangeMax = distance, minimum, maximum
    local nativePairRange = s and vec(s.aim) and vec(s.otherAim) and Rules.inClashRange(s.aim, s.otherAim)
    local observed = not native and involved and s.hitter == s.other and nativePairRange and inObservedRange

    if native and key ~= pair then
      pair, outsideSamples, lastSample = key, 0, nil
    end
    if native and distance and distance > T.ClashDistance + 2 then
      if lastSample ~= s.t then
        outsideSamples += 1
      end
    else
      outsideSamples = 0
    end
    lastSample = s and s.t

    local reason
    if not gates.playerAvailable then
      reason = "player unavailable"
    elseif gates.manualSpam then
      reason = "manual spam priority"
    elseif not gates.validRound then
      reason = gates.stale and "snapshot stale" or "round ended"
    elseif dynamicActive then
      reason = "dynamic parry priority"
    elseif not settings.AutoSpam then
      reason = "disabled"
    elseif not involved then
      reason = pair and "target left clash pair" or "waiting for clash"
    elseif not gates.opponentAvailable then
      reason = "opponent unavailable"
    elseif gates.abilityBlocked then
      reason = "ability in progress"
    elseif gates.missCooldown and native and s.target == uid and finite(s.contact) and gates.missReady > s.contact + T.LateWindow + T.MaxRewind then
      reason = "miss cannot recover before contact"
    elseif gates.missCooldown then
      reason = gates.missRemaining and gates.missRemaining > T.ClashTimeout and "miss cannot recover in time" or "miss cooldown"
    elseif native and gates.localReady and s.target == uid and gates.localReady > t + T.ClashInputBuffer then
      reason = "local ready beyond clash buffer"
    elseif native and outsideSamples >= 2 then
      reason = "outside clash range"
    elseif native and s.target ~= uid and finite(s.launched) and t - s.launched > T.ClashTimeout + 0.1 then
      reason = "return timed out"
    elseif not native and not observed then
      reason = status.autoActive and "pair or ball path changed" or "waiting for clash"
    elseif not gates.rateAvailable then
      reason = "rate disabled"
    else
      reason = native and "clash" or "pair in clash range"
    end

    local active = reason == "clash" or reason == "pair in clash range"
    if status.autoActive ~= active then
      if active then
        status.lastActivation = reason
        status.autoInputGate = nil
      elseif status.autoActive then
        status.lastDeactivation = reason
      end
      status.autoActive = active
    end
    if not active then
      status.autoInputGate = nil
    elseif reason == "pair in clash range" then
      status.autoInputGate = "native normal block"
    end
    status.autoGate = reason
    status.autoObserved = reason == "pair in clash range"
    if not native and not observed then
      pair = nil
    end
    return active
  end
  function controller.reset(reason)
    reason = reason or "player unavailable"
    if status.autoActive then
      status.lastDeactivation = reason
    end
    pair, lastSample, outsideSamples = nil, nil, 0
    status.autoActive, status.autoObserved = false, false
    status.autoDistance, status.autoRangeMin, status.autoRangeMax = nil, nil, nil
    status.autoGate, status.autoInputGate = reason, nil
  end
  function controller.isActive() return status.autoActive == true end
  function controller.isObserved() return status.autoObserved == true end
  return controller
end
Spam.__contract = { provides = { "setup", "create" }, requires = {} }
return Spam
