-- [[ Lab admission and stop rules over the shared Phantom Ball sources ]]
--!optimize 2
local Lab = {}
local utils, gameInfo, motion, geometry, physics, cooldownAPI, guard, abilities, latency, matchState, native
local world, me
local state = {}
local CONFIG = {
  DISTANCE_FLOOR = 30,
  PLAYER_DISTANCE = 35,
  REARM = 0.1,
  STEP = 1 / 128,
  MATCH_GAP = 0.008,
  CADENCE_FACTOR = 0.8,
  CLASH_RECENT = 0.7,
  CLASH_TARGET_AGE = 1.75,
  MATCH_AGE = 0.5,
  COOLDOWN_SLOW = 0.45,
  COOLDOWN_FAST = 0.15,
}
local INF = math.huge
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < INF end
local function vector(v) return typeof(v) == "Vector3" and finite(v.X) and finite(v.Y) and finite(v.Z) end
local function validId(v) return finite(v) and v > 0 and v % 1 == 0 and v ~= me end
function Lab.reset() state = { frame = 1 / 60, entryFloor = -INF, departureFloor = -INF, contactFloor = -INF, rearmAt = -INF } end
function Lab.observe(s, root, now, dt)
  if state.root ~= root or (s and state.ball ~= s.ball) then
    Lab.reset()
    state.root, state.ball = root, s and s.ball
  end
  if finite(dt) and dt > 0 then
    state.frame = math.clamp(dt, 1 / 240, 0.12)
  end
  local raw = s and s.motion
  if raw and finite(raw.serverTime) and (not state.previousStamp or raw.serverTime >= state.previousStamp) then
    local targeted = raw.targetId == me
    if state.previousTargeted == true and not targeted then
      state.departureFloor = math.max(state.departureFloor, state.previousStamp or -INF)
    end
    state.previousStamp, state.previousTargeted = raw.serverTime, targeted
  end
end
local function context(s, root, now)
  Lab.observe(s, root, now)
  local raw = s and s.motion
  local speed = raw and raw.speed or s and (s.syncSpeed or s.speed)
  speed = finite(speed) and math.max(0, speed) or 0
  local ping = latency.getAveragePing()
  ping = finite(ping) and math.max(0, ping) or 0
  local jitter = latency.getJitter()
  jitter = finite(jitter) and math.max(0, jitter) or 0
  local frame = state.frame
  local defense = geometry.getDefensePhysics()
  local window = geometry.getDeflectWindow(speed, false, nil, defense.inClash)
  window = finite(window) and math.max(0, window) or 0
  local ownRange = geometry.getPlayerDeflectRange(me) or 8.5
  local kill = finite(defense.killRadius) and defense.killRadius or 4
  local stamp = world:GetServerTimeNow()
  local rally = matchState.getRallyState()
  local target = finite(rally.ballTarget) and rally.ballTarget or s and s.targetId
  local incoming = target == me
  local age = raw and finite(raw.serverTime) and stamp - raw.serverTime or INF
  local received = s and s.syncAt
  local fresh = raw ~= nil
    and age >= -0.02
    and age <= CONFIG.MATCH_AGE
    and finite(received)
    and now >= received
    and now - received <= math.max(0.12, math.min(frame * 3, 0.3))
  local valid = fresh and raw.targetId == target and not (incoming and raw.serverTime <= state.departureFloor)
  local usable = s ~= nil
    and s.mode ~= "training"
    and s.ball ~= nil
    and s.ball.Parent ~= nil
    and root ~= nil
    and root.Parent ~= nil
    and raw ~= nil
    and not s.locked
    and not (raw.possessed and not raw.grace)
    and (speed > 0 or raw.grace)
    and s.frozen ~= true
    and gameInfo.getBallFrozen() ~= true
  local a = abilities.getDeflectAbility()
  local cd = cooldownAPI.getDeflectCooldownState()
  local low, high = native.getBallSpeedLimits()
  local weight = finite(low) and finite(high) and high > low and math.clamp((speed - low) / (high - low), 0, 1) or 0
  local timeout = math.max(0, CONFIG.COOLDOWN_SLOW + (CONFIG.COOLDOWN_FAST - CONFIG.COOLDOWN_SLOW) * weight - ping)
  local limit = math.max(CONFIG.DISTANCE_FLOOR, ownRange + speed * window)
  local result = {
    s = s,
    raw = raw,
    root = root,
    now = now,
    stamp = stamp,
    speed = speed,
    ping = ping,
    jitter = jitter,
    frame = frame,
    window = window,
    ownRange = ownRange,
    kill = kill,
    rally = rally,
    target = target,
    incoming = incoming,
    fresh = fresh,
    valid = valid,
    usable = usable,
    ability = a,
    cooldown = cd,
    timeout = timeout,
    limit = limit,
  }
  state.status = state.status or {}
  state.status.opponentLimit, state.status.window, state.status.radius = limit, window, ownRange
  state.status.cooldownTimeout = timeout
  return result
end
local function partnerData(c, id)
  if not validId(id) then
    return nil
  end
  local player, _, hum = gameInfo.getPlayerParts(id)
  local position, velocity = motion.getPlayerMotion(id)
  local lives = player and player:GetAttribute("Lives")
  if not player or not hum or hum.Health <= 0 or (finite(lives) and lives <= 0) or not vector(position) then
    return nil
  end
  local distance = (position - c.root.Position).Magnitude
  local range = geometry.getPlayerDeflectRange(id) or 8.5
  local ownRaw = abilities.getPlayerRawDeflectRange(me) or 8.5
  local otherRaw = abilities.getPlayerRawDeflectRange(id) or 8.5
  return {
    id = id,
    position = position,
    velocity = vector(velocity) and velocity or Vector3.zero,
    distance = distance,
    range = range,
    fullRadius = c.ownRange + range + c.kill,
    rawRadius = ownRaw + otherRaw + c.kill,
  }
end
local function impact(c, position, velocity, radius, horizon) return physics.getTimeToImpact(c.s, position, velocity, radius, math.min(1, horizon)) end
local function rootVelocity(c)
  local velocity = c.root.AssemblyLinearVelocity
  return vector(velocity) and velocity or Vector3.zero
end
local function protection(c)
  local protected = guard.getState()
  if protected.blocked then
    return "lab_ability_protection"
  end
  if c.cooldown and c.cooldown.missConfirmed == true then
    return "lab_confirmed_miss"
  end
  if not c.ability then
    return "lab_ability_unavailable"
  end
  if type(c.ability.IsOwnerAlive) == "function" and not c.ability:IsOwnerAlive() then
    return "player_died"
  end
end
local function canRearm(c)
  if c.now < state.rearmAt then
    return false, "lab_rearm_delay"
  end
  if state.stopStamp and (not finite(c.rally.stamp) or c.rally.stamp <= state.stopStamp) then
    return false, "lab_waiting_new_parry"
  end
  return true
end
function Lab.canActivate(s, root, now)
  local c = context(s, root, now)
  local ready, reason = canRearm(c)
  if not ready then
    return false, reason, c
  end
  reason = protection(c)
  return reason == nil, reason, c
end
local function currentHit(c)
  local hit = c.rally.lastHit
  return hit and hit.at > state.contactFloor and c.now >= hit.at and hit or nil
end
local function parryAge(c) return finite(c.rally.stamp) and c.stamp - c.rally.stamp or INF end
local function partnerId(c)
  local r = c.rally
  return r.by == me and r.target or r.target == me and r.by or nil
end
local function clickGap(a, now)
  local at = a and a.LastDeflectCallAt
  if not finite(at) or at > now then
    return INF
  end
  local q, gap = a.ClickInstances, 0
  if type(q) == "table" and #q > 1 then
    local previous, latest = q[#q - 1].Time, q[#q].Time
    if finite(previous) and finite(latest) then
      gap = math.max(0, latest - previous)
    end
  end
  return math.max(now - at, gap)
end
local function cadenceEntry(c, partner)
  local hit = currentHit(c)
  local r, raw, age = c.rally, c.raw, parryAge(c)
  if
    not partner
    or not hit
    or (hit.by ~= me and hit.by ~= partner.id)
    or c.now - hit.at > CONFIG.CLASH_RECENT
    or not finite(r.stamp)
    or r.stamp <= state.entryFloor
    or age < -0.02
    or age > CONFIG.CLASH_TARGET_AGE
  then
    return nil
  end
  if c.incoming then
    if r.by ~= partner.id or r.target ~= me then
      return nil
    end
  elseif raw.targetId ~= partner.id or r.by ~= me or r.target ~= partner.id or partner.distance > partner.fullRadius then
    return nil
  end
  if partner.distance > CONFIG.PLAYER_DISTANCE then
    return nil
  end
  local cycle = math.max(CONFIG.STEP, 2 * math.max(0, partner.distance - c.ownRange - partner.range) / math.max(1, c.speed))
  if finite(r.ownCycle) and r.ownAt and r.ownAt > state.contactFloor and c.now - r.ownAt <= CONFIG.CLASH_TARGET_AGE then
    cycle = math.min(cycle, r.ownCycle)
  end
  local uncertainty = math.min(c.frame, 0.05) + math.min(c.jitter * 2, 0.05)
  local interval = math.max(CONFIG.MATCH_GAP, math.min(c.window, cycle) * CONFIG.CADENCE_FACTOR - uncertainty)
  local gap = clickGap(c.ability, c.now)
  state.status.observedCps, state.status.requiredCps = gap < INF and gap > 0 and 1 / gap or 0, 1 / interval
  if gap <= interval then
    return nil
  end
  local hitTime
  if c.incoming then
    local lead = c.ping + math.max(0, c.window - uncertainty)
    hitTime = impact(c, c.root.Position, rootVelocity(c), c.ownRange, math.max(0.06, lead + CONFIG.STEP))
    if hitTime == nil or (partner.distance > partner.fullRadius and hitTime > lead) then
      return nil
    end
  else
    local outward = impact(c, partner.position, partner.velocity, partner.range, math.max(0.06, c.ping + c.window + c.frame * 2))
    if outward == nil then
      return nil
    end
    hitTime = outward + cycle * 0.5
    if hitTime > c.ping + math.max(c.window, cycle) + uncertainty then
      return nil
    end
  end
  state.status.cadenceImpact = hitTime
  return c.incoming and "lab_cadence_deficit" or "lab_predicted_return"
end
local function contactEntry(c, partner)
  local hit, r, age = currentHit(c), c.rally, parryAge(c)
  if not hit then
    return nil
  end
  local lifetime = math.min(CONFIG.CLASH_RECENT, math.max(0.2, c.ping * 2 + c.frame * 2 + c.jitter * 2))
  local previous = r.previousHit
  local entryPartner = hit.by
  if previous and previous.at > state.contactFloor and previous.by ~= hit.by and (previous.by == me or hit.by == me) and hit.at - previous.at <= lifetime then
    entryPartner = hit.by == me and previous.by or hit.by
  end
  if
    entryPartner ~= partner.id
    or c.now - hit.at > lifetime
    or not finite(r.stamp)
    or r.stamp <= state.entryFloor
    or age < -0.02
    or age > lifetime + c.ping
    or r.ballTarget ~= r.target
    or r.by == me
    or r.target ~= me
    or r.ballTarget ~= me
    or c.raw.targetId ~= me
    or c.raw.serverTime < r.stamp
    or partner.distance > partner.fullRadius
  then
    return nil
  end
  local lead = c.ping + math.min(c.frame, 0.025) + math.min(c.jitter, 0.02)
  local hitTime = impact(c, c.root.Position, rootVelocity(c), c.ownRange, lead + CONFIG.STEP)
  return hitTime ~= nil and hitTime <= lead and "lab_reciprocal_contact" or nil
end
function Lab.getActivation(s, root, now, evaluation)
  local c = evaluation or context(s, root, now)
  local ready = canRearm(c)
  if not ready or protection(c) or not c.valid or not c.usable or (c.cooldown and c.cooldown.miss == true) then
    return nil, "lab_not_ready"
  end
  local partner = partnerData(c, partnerId(c))
  if not partner then
    return nil, "lab_partner_unavailable"
  end
  local press = c.ability.LastDeflectCallAt
  local pressStamp = finite(press) and c.stamp - math.max(0, now - press) or -INF
  if c.incoming and c.raw.grace and c.raw.serverTime > pressStamp then
    return partner.id, "lab_server_grace"
  end
  local reason = cadenceEntry(c, partner) or contactEntry(c, partner)
  return reason and partner.id or nil, reason or "lab_no_entry"
end
function Lab.getStopReason(s, root, partnerIdValue, now, evaluation)
  local c = evaluation or context(s, root, now)
  local reason = protection(c)
  if reason then
    return reason
  end
  if state.ability and state.ability ~= c.ability then
    return "lab_ability_changed"
  end
  local partner = partnerData(c, partnerIdValue)
  if not partner then
    return "lab_opponent_unavailable"
  end
  state.status.opponentDistance = partner.distance
  if partner.distance > c.limit then
    return "opponent_window_distance"
  end
  if partner.distance > CONFIG.PLAYER_DISTANCE then
    return "lab_opponent_far"
  end
  local inside, outsideRaw = partner.distance <= partner.fullRadius, partner.distance > partner.rawRadius
  state.status.fullRadius, state.status.rawRadius = partner.fullRadius, partner.rawRadius
  state.status.inFullRadius, state.status.outsideRawRadius = inside, outsideRaw
  local remaining = c.ability.Cooldown
  if not finite(remaining) then
    remaining = c.cooldown and c.cooldown.localRemaining
  end
  if not finite(remaining) then
    local face = c.ability.Interface
    if not face and type(c.ability.GetInterface) == "function" then
      face = c.ability:GetInterface()
    end
    local node = face and (face.UIAbilityCooldown or face.MobileUIAbilityCooldown)
    remaining = node and node.Parent and node:IsA("GuiObject") and node.Size.Y.Scale or 0
  end
  local parriedAt = c.cooldown and c.cooldown.lastParriedAt
  local ownParry = c.rally.by == me and c.rally.stamp or nil
  if (finite(parriedAt) and parriedAt ~= state.parriedAt) or (finite(ownParry) and ownParry ~= state.ownParry) then
    state.cooldownAt = nil
  end
  state.parriedAt, state.ownParry = parriedAt, ownParry
  state.cooldownAt = remaining > 0 and (state.cooldownAt or now) or nil
  state.status.cooldownElapsed = state.cooldownAt and now - state.cooldownAt or 0
  if outsideRaw and state.cooldownAt and now >= state.cooldownAt + c.timeout then
    return "lab_cooldown"
  end
  if not c.valid then
    state.status.pressGate = inside and c.usable and "full_radius" or "snapshot_gap"
    if inside and c.usable then
      return nil
    end
    return c.usable and "lab_snapshot_gap" or "lab_ball_unavailable"
  end
  if not c.usable then
    return "lab_ball_unavailable"
  end
  local localCooldown = finite(c.ability.Cooldown) and math.max(0, c.ability.Cooldown) or 0
  if localCooldown > 0 then
    state.status.pressGate = "cooldown_queue"
    return nil
  end
  local hitTime, lead
  if c.incoming then
    lead = c.ping + math.max(0, c.window - math.min(c.frame * 0.5, 0.025) - math.min(c.jitter * 2, 0.05))
    hitTime = impact(c, root.Position, rootVelocity(c), c.ownRange, lead + CONFIG.STEP)
  end
  state.status.pressImpact = hitTime
  if c.incoming and hitTime ~= nil and hitTime <= lead then
    state.status.pressGate = "safe_window"
    return nil
  end
  state.status.pressGate = inside and "full_radius" or "unsafe_new_window"
  return not inside and "lab_unsafe_new_window" or nil
end
function Lab.begin(now)
  state.ability = abilities.getDeflectAbility()
  local rally = matchState.getRallyState()
  state.entryFloor = math.max(state.entryFloor, finite(rally.stamp) and rally.stamp or -INF)
  state.contactFloor, state.cooldownAt = now, nil
end
function Lab.stop(now)
  local rally = matchState.getRallyState()
  state.stopStamp = finite(rally.stamp) and rally.stamp or world:GetServerTimeNow()
  state.entryFloor = math.max(state.entryFloor, state.stopStamp)
  state.rearmAt, state.contactFloor = now + CONFIG.REARM, now
  state.ability, state.cooldownAt = nil, nil
end
function Lab.getStatus() return state.status or {} end
function Lab.teardown()
  Lab.reset()
  utils, gameInfo, motion, geometry, physics, cooldownAPI, guard, abilities, latency, matchState, native, world, me =
    nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
end
function Lab.setup(deps)
  Lab.teardown()
  utils, gameInfo, motion, geometry, physics = deps.Utils, deps.GameInfo, deps.Motion, deps.DeflectGeometry, deps.Physics
  cooldownAPI, guard, abilities, latency, matchState, native = deps.Cooldown, deps.AbilityGuard, deps.Abilities, deps.Latency, deps.MatchState, deps.NativeAPI
  world, me = utils.getWorkspace(), utils.getLocalPlayer().UserId
  return true
end
Lab.__contract = {
  access = { default = "combat.runtime" },
  requires = {
    Utils = "utils",
    GameInfo = "gameinfo",
    Motion = "playermotion",
    DeflectGeometry = "deflectgeometry",
    Physics = "ballphysics",
    Cooldown = "cooldown",
    AbilityGuard = "abilityguard",
    Abilities = "abilities",
    Latency = "networklatency",
    MatchState = "matchstate",
    NativeAPI = "nativeapi",
  },
  requiresMethods = {
    Utils = { "getWorkspace", "getLocalPlayer" },
    GameInfo = { "getPlayerParts", "getBallFrozen" },
    Motion = { "getPlayerMotion" },
    DeflectGeometry = { "getDeflectWindow", "getPlayerDeflectRange", "getDefensePhysics" },
    Physics = { "getTimeToImpact" },
    Cooldown = { "getDeflectCooldownState" },
    AbilityGuard = { "getState" },
    Abilities = { "getDeflectAbility", "getPlayerRawDeflectRange" },
    Latency = { "getAveragePing", "getJitter" },
    MatchState = { "getRallyState" },
    NativeAPI = { "getBallSpeedLimits" },
  },
  provides = { "setup", "teardown", "reset", "observe", "canActivate", "getActivation", "getStopReason", "begin", "stop", "getStatus" },
}
return Lab
