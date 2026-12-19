-- [[ combat_loop ]]
--!optimize 2

-- state
local CombatLoop = {}

-- helpers
local function spamGap(mode, cps, cpf, ms, tuning, clash, frameDuration)
  local nativeGap = clash and (tonumber(tuning.ClashTapGap) or 0.035) or (tonumber(tuning.InputMinGap) or 1 / 15)
  if mode == "Auto" then
    return nativeGap + 0.0001
  end
  local value, gap
  if mode == "CPS" then
    value = tonumber(cps)
    gap = value and value > 0 and 1 / value
  elseif mode == "CPF" then
    value = tonumber(cpf)
    gap = value and value > 0 and (frameDuration or 1 / 60) / value
  elseif mode == "MS" then
    value = tonumber(ms)
    gap = value and value > 0 and value / 1000
  end
  if not gap or gap ~= gap or gap == math.huge then
    return math.huge
  end
  return math.max(nativeGap + 0.0001, tonumber(tuning.WireInputMinGap) or 0.02, gap)
end

-- create
function CombatLoop.create(scope, utils, player, tuning, settings, match, input, ap, spam, dynamic, stats, status)
  local frameDuration = 1 / 60
  local stepBusy = false
  local lastErrorAt = -math.huge

  -- pressing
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

  -- ticking
  local function tick()
    local t = workspace:GetServerTimeNow()
    local me, s = match.living(), match.read()
    local validRound = match.validRound(s, t)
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
    local gap = spamGap(settings.rateMode, settings.cps, settings.cpf, settings.ms, tuning, clash, frameDuration)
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
        ap.step(t, s, me, false, press, true)
      else
        press(t, gap, "Auto Spam")
      end
      return
    end
    ap.step(t, s, me, clash, press, settings.AP)
  end

  -- controller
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

-- module
return CombatLoop
