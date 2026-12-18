--!optimize 2
-- Native Blitz snapshot-driven AP state, extracted from the combat controller.
local AP = {}
function AP.setup() return true end

function AP.create(player, uid, T, input, predict)
  local attempted, armUntil, nextReady = nil, 0, 0
  local closingSpeed, pingLead, nextPingSample = 0, 0, 0
  local function finite(x) return type(x) == "number" and x == x and math.abs(x) < math.huge end
  local function legKey(s) return tostring(s.r) .. ":" .. tostring(s.l) .. ":" .. tostring(s.recovery) end
  local function earlyLead(t)
    local window = finite(T.DeflectDuration) and math.max(0, T.DeflectDuration) or 0
    if window <= 0 then
      return 0
    end
    local frame = finite(T.Step) and math.max(T.Step, 1 / 240) or 1 / 60
    local inputGap = finite(T.InputMinGap) and math.max(0, T.InputMinGap) or 0
    local ceiling = math.max(0, window - math.max(frame * 2, inputGap))
    -- The incoming radial speed matters more than the ball's nominal speed.
    local approach = math.clamp(closingSpeed / 500, 0, 1)
    local base = math.min(window * (0.50 + 0.18 * approach), ceiling)
    if t >= nextPingSample then
      nextPingSample = t + 0.2
      local ok, roundTrip = pcall(function() return player:GetNetworkPing() end)
      pingLead = ok and finite(roundTrip) and math.clamp(roundTrip * 0.5, 0, tonumber(T.MaxRewind) or 0.15) or 0
    end
    return math.min(ceiling, base + pingLead + math.min(tonumber(T.SnapshotPeriod) or 0, frame * 4) * 0.5)
  end
  local controller = {}
  function controller.reset()
    attempted, armUntil, nextReady = nil, 0, 0
    closingSpeed, pingLead, nextPingSample = 0, 0, 0
  end
  function controller.onSnapshot(old, s)
    if old and old.r == s.r and old.l == s.l and typeof(old.p) == "Vector3" and typeof(s.p) == "Vector3" and finite(s.t) and finite(old.t) and s.t > old.t then
      local character = player.Character
      local me = character and character:FindFirstChild("HumanoidRootPart")
      if me then
        local center = me.Position
        local sample = ((old.p - center).Magnitude - (s.p - center).Magnitude) / (s.t - old.t)
        if finite(sample) then
          closingSpeed = math.max(0, sample, closingSpeed * 0.6)
        end
      end
    end
    if old and s.r ~= old.r then
      attempted, armUntil, nextReady, closingSpeed = nil, 0, 0, 0
      input.resetPress()
    elseif old and (s.l ~= old.l or s.recovery ~= old.recovery or s.target ~= old.target) then
      attempted, armUntil, closingSpeed = nil, 0, 0
      nextReady = finite(s.targetReady) and s.targetReady or 0
    end
    if not s.active then
      attempted, armUntil, nextReady, closingSpeed = nil, 0, 0, 0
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
    local parryGap = clash and (T.ClashTapGap + 0.0001) or T.InputMinGap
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
    -- Project from the snapshot through the entire lead, including its age.
    -- Flight.canDeflect uses the full body, ball and deflect reach.
    if typeof(s.p) == "Vector3" and typeof(s.d) == "Vector3" then
      local toward = me.Position - s.p
      if toward.Magnitude > 0.01 then
        local radial = s.d:Dot(toward.Unit) * s.s
        if finite(radial) then
          closingSpeed = math.max(0, radial, closingSpeed)
        end
      end
    end
    local horizon = earlyLead(t)
    local predicted, eligibleAt = predict(s, me, t, horizon)
    local tti = finite(eligibleAt) and eligibleAt - t or nil
    local lateWindow = finite(T.LateWindow) and T.LateWindow or 0
    if predicted and finite(tti) and tti >= -lateWindow and tti <= horizon + 1e-4 and press(t, parryGap, "AP") then
      attempted, armUntil = key, math.max(t, ready) + T.DeflectDuration
    end
  end
  return controller
end
AP.__contract = { provides = { "setup", "create" }, requires = {} }
return AP
