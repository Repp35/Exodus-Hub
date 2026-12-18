--!optimize 2
-- Native Blitz snapshot-driven AP state, extracted from the combat controller.
local AP = {}
function AP.setup() return true end

function AP.create(player, uid, T, input, predict)
  local attempted, armUntil, nextReady = nil, 0, 0
  local ping, pingAt, jitter = 0, 0, 0
  local function finite(x) return type(x) == "number" and x == x and math.abs(x) < math.huge end
  local function legKey(s) return tostring(s.r) .. ":" .. tostring(s.l) .. ":" .. tostring(s.recovery) end
  local controller = {}
  function controller.reset()
    attempted, armUntil, nextReady = nil, 0, 0
    ping, pingAt, jitter = 0, 0, 0
  end
  function controller.onSnapshot(old, s)
    if old and s.r ~= old.r then
      attempted, armUntil, nextReady = nil, 0, 0
      input.resetPress()
    elseif old and (s.l ~= old.l or s.recovery ~= old.recovery or s.target ~= old.target) then
      attempted, armUntil = nil, 0
      nextReady = finite(s.targetReady) and s.targetReady or 0
    end
    if not s.active then
      attempted, armUntil, nextReady = nil, 0, 0
    end
  end
  function controller.onResult(reason, result, readyAt, snapshot)
    if finite(readyAt) then
      nextReady = math.max(nextReady, readyAt)
    end
    if reason == "Too early" or reason == "Window missed" or reason == "Too late" or reason == "Cooldown" then
      if not attempted or attempted == legKey(result) then
        attempted, armUntil = nil, 0
      end
    elseif reason == "Returned" then
      if attempted and attempted ~= legKey(snapshot) then
        attempted, armUntil = nil, 0
      end
    end
  end
  function controller.step(t, s, me, clash, press, enabled)
    if not enabled or s.target ~= uid or s.clashTrailing == uid or not finite(s.s) then
      return
    end
    local key = legKey(s)
    if attempted == key and t < armUntil then
      return
    end
    local parryGap = clash and 1 / 40 or T.InputMinGap
    if t - input.lastPress() < parryGap then
      return
    end
    local cooldown = clash and 0 or (player:GetAttribute("BlockCooldownEndsAt") or 0)
    local ready = math.max(nextReady, s.targetReady or 0, cooldown, player:GetAttribute("BlockMissCooldownEndsAt") or 0)
    if t + (clash and T.ClashInputBuffer or T.DeflectInputBuffer) < ready then
      return
    end
    if not clash and (t < (player:GetAttribute("BlitzReturnUntil") or 0) or t < (player:GetAttribute("BlitzDrumArmedUntil") or 0)) then
      return
    end
    if t >= pingAt then
      pingAt = t + 0.5
      local ok, value = pcall(player.GetNetworkPing, player)
      if ok and finite(value) then
        jitter = jitter * 0.75 + math.abs(value - ping) * 0.25
        ping = value
      end
    end
    local dynamic = math.clamp(s.s / T.ClashMaxSpeed, 0, 1) * 0.09
    local lead = math.clamp(ping * 2 + jitter * 2 + 3 * T.Step + dynamic, 0.065, 0.28)
    if predict(s, me, t, lead) and press(t, parryGap, "AP") then
      attempted, armUntil = key, math.max(t, ready) + T.DeflectDuration
    end
  end
  return controller
end
AP.__contract = { provides = { "setup", "create" }, requires = {} }
return AP
