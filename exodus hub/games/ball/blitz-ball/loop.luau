-- [[ games/ball/blitz-ball/loop ]]
--!optimize 2
-- Centralized evaluation priority: manual > Dynamic > Auto Spam > AP.
local Loop = {}
function Loop.create(scope, utils, player, tuning, settings, match, input, rate, ap, spam, dynamic, stats, status)
  local frameDuration = 1 / 60
  local stepBusy = false
  local lastErrorAt = -math.huge
  local function press(t, gap, mode)
    local sent, reason = input.press(t, gap, mode, "Standard")
    if sent then
      stats.record(mode)
    end
    if mode == "Auto Spam" then
      if sent or reason == "rate limit" then
        status.autoInputGate = nil
      else
        status.autoInputGate = reason or "input unavailable"
      end
    end
    return sent
  end
  local function tick()
    local t = workspace:GetServerTimeNow()
    local me, s = match.living(), match.read()
    local validRound = match.validRound(s, t)
    -- Update blocker signal: in a live round and alive in it. getStatus
    -- freshness-gates this on the snapshot age, so it self-clears when
    -- snapshots (or this loop) stop.
    status.inMatch = (validRound and me) and true or false
    local clash = s and match.inClash(s) or false
    local opponentAvailable = true
    local opponentId = s and (s.target == player.UserId and s.other or s.target)
    local opponentRoot = opponentId and match.root(opponentId)
    if clash then
      local opponentHumanoid = opponentRoot and opponentRoot.Parent and opponentRoot.Parent:FindFirstChildOfClass("Humanoid")
      opponentAvailable = opponentHumanoid and opponentHumanoid.Health > 0 or (not opponentRoot and typeof(s.otherAim) == "Vector3")
    end
    local ability = s and s.ability
    local abilityBlocked = ability and ability.Kind == "drumroll" and ability.Owner == player.UserId
    local missReady = player:GetAttribute("BlockMissCooldownEndsAt") or 0
    local gap = rate.gap(settings.rateMode, settings.cps, settings.cpf, settings.ms, tuning, clash, frameDuration)
    local gates = {
      playerAvailable = me ~= nil,
      validRound = validRound,
      stale = s and t - s.t > 0.45,
      manualSpam = settings.Spam,
      clash = clash,
      opponentAvailable = opponentAvailable,
      abilityBlocked = abilityBlocked,
      missCooldown = t < missReady,
      missRemaining = math.max(0, missReady - t),
      missReady = missReady,
      localReady = s and s.targetReady,
      rateAvailable = gap ~= math.huge,
    }
    local dynamicActive = dynamic.step(s, gates)
    local dynamicState = dynamic.status()
    status.dynamicActive = dynamicActive
    status.dynamicGate = dynamicState.gate
    status.dynamicLastDeactivation = dynamicState.lastStopReason
    spam.update(settings, gates, dynamicActive, s, t, me, opponentRoot)
    if not me then
      return
    end
    if settings.Spam then
      press(t, gap, "Spam")
      return
    end
    if not validRound then
      return
    end
    if dynamicActive then
      press(t, gap, "Dynamic")
      return
    end
    if spam.isActive() then
      if spam.isObserved() then
        -- React to the observed pair with a normal block until native clash inputs are available.
        ap.step(t, s, me, false, press, true)
      else
        press(t, gap, "Auto Spam")
      end
      return
    end
    ap.step(t, s, me, clash, press, settings.AP)
  end
  local controller = {}
  function controller.step()
    if not scope.alive or not utils.isActive() or stepBusy then
      return
    end
    stepBusy = true
    local ok, reason = pcall(tick)
    stepBusy = false
    if not ok and os.clock() - lastErrorAt >= 5 then
      lastErrorAt = os.clock()
      utils.recordError("blitz-ball.defense", tostring(reason))
    end
  end
  function controller.frame(dt)
    if type(dt) == "number" and dt > 0 and dt < 1 then
      frameDuration = dt
    end
    controller.step()
  end
  return controller
end
return Loop
