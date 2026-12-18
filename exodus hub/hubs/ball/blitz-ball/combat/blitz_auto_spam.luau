--!optimize 2
-- Gate-driven Auto Spam state; input stays in the centralized combat loop.
local Spam = {}
function Spam.setup() return true end

function Spam.create(status)
  local controller = {}
  function controller.update(settings, gates, dynamicActive)
    local reason
    if not gates.playerAvailable then
      reason = "player unavailable"
    elseif gates.manualSpam then
      reason = "manual spam priority"
    elseif not gates.validRound then
      reason = "waiting for an active round"
    elseif dynamicActive then
      reason = "dynamic parry priority"
    elseif not settings.AutoSpam then
      reason = "disabled"
    elseif not gates.clash then
      reason = "waiting for clash"
    elseif not gates.rateAvailable then
      reason = "rate disabled"
    else
      reason = "clash"
    end

    local active = reason == "clash"
    if status.autoActive ~= active then
      if active then
        status.lastActivation = "clash"
        status.autoInputGate = nil
      elseif status.autoActive then
        status.lastDeactivation = reason == "waiting for clash" and "clash ended" or reason
      end
      status.autoActive = active
    end
    if not active then
      status.autoInputGate = nil
    end
    status.autoGate = reason
    return active
  end
  function controller.reset(reason)
    reason = reason or "player unavailable"
    if status.autoActive then
      status.lastDeactivation = reason
    end
    status.autoActive = false
    status.autoGate = reason
    status.autoInputGate = nil
  end
  function controller.isActive()
    return status.autoActive == true
  end
  return controller
end
Spam.__contract = { provides = { "setup", "create" }, requires = {} }
return Spam
