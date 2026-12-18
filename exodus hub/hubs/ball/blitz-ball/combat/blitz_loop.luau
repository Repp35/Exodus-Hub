--!optimize 2
-- Centralized evaluation priority: manual > Dynamic > clash spam > AP.
local Loop = {}
function Loop.setup() return true end
function Loop.create(scope, utils, player, tuning, settings, match, input, rate, ap, spam, dynamic, stats, status)
  local frameDuration = 1 / 60
  local stepBusy = false
  local lastErrorAt = -math.huge
  local function press(t, gap, mode)
    local sent, reason = input.press(t, gap, mode, "Standard")
    if sent then
      stats.record(mode)
    elseif mode == "Auto Spam" and reason ~= "rate limit" then
      status.autoGate = reason or "input unavailable"
    end
    return sent
  end
  local function tick()
    local t = workspace:GetServerTimeNow()
    local me, s = match.living(), match.read()
    local dynamicActive = dynamic.step(t, s)
    if not me then
      if status.autoActive then
        status.lastDeactivation = "player unavailable"
      end
      status.autoActive, status.autoGate = false, "player unavailable"
      return
    end
    local clash = s and match.inClash(s) or false
    local gap = rate.gap(settings.rateMode, settings.cps, settings.cpf, settings.ms, tuning, clash, frameDuration)
    local validRound = match.validRound(s, t)
    spam.update(settings, validRound, dynamicActive, clash, gap)
    if spam.manual(t, settings, gap, press) then
      return
    end
    if not validRound then
      return
    end
    if dynamicActive then
      press(t, gap, "Dynamic")
      return
    end
    if spam.auto(t, settings, clash, gap, press) then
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
Loop.__contract = { provides = { "setup", "create" }, requires = {} }
return Loop
