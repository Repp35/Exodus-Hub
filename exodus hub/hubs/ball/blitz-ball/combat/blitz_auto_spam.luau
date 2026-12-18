--!optimize 2
-- Original clash/manual spam priority and state gates from Blitz combat.
local Spam = {}
function Spam.setup() return true end

function Spam.create(status)
  local controller = {}
  function controller.update(settings, validRound, dynamicActive, clash, gap)
    local autoActive = validRound and not settings.Spam and not dynamicActive and settings.AutoSpam and clash and gap ~= math.huge or false
    local reason = settings.Spam and "manual spam priority"
      or not validRound and "waiting for an active round"
      or dynamicActive and "dynamic parry priority"
      or not settings.AutoSpam and "disabled"
      or not clash and "not in clash"
      or gap == math.huge and "rate disabled"
      or "active"
    if status.autoActive ~= autoActive then
      if autoActive then
        status.lastActivation = "clash"
      elseif status.autoActive then
        status.lastDeactivation = reason
      end
      status.autoActive = autoActive
    end
    status.autoGate = reason
  end
  function controller.manual(t, settings, gap, press)
    if settings.Spam then
      press(t, gap, "Spam")
      return true
    end
    return false
  end
  function controller.auto(t, settings, clash, gap, press)
    if settings.AutoSpam and clash then
      press(t, gap, "Auto Spam")
      return true
    end
    return false
  end
  return controller
end
Spam.__contract = { provides = { "setup", "create" }, requires = {} }
return Spam
