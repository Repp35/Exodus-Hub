-- [[ mcptarget ]]
--!optimize 2
local Target = {}
local geometry, native, units, tuning, players, aim
local owner, health
local fights, attempts, recents = {}, {}, {}
local lastMode = "melee"
local serial, activity = 0, -math.huge
local swings = {}
function Target.setup(deps)
  geometry, native, units, tuning, players, aim = deps.Geometry, deps.Native, deps.Units, deps.Options.tuning, game:GetService("Players"), deps.Aim
  return true
end
function Target.reset()
  owner, health, swings = nil, nil, {}
  fights, attempts, recents = {}, {}, {}
  lastMode = "melee"
  serial, activity = serial + 1, -math.huge
end
-- Weapon changes select an existing context; only an attack creates one.
local function combatMode(snap, requested)
  if requested then
    return requested
  end
  if geometry.swordMode(snap) then
    return "melee"
  end
  local kind = geometry.stats(snap.tool).type
  return (kind == "mace" or kind == "spear") and "mace" or lastMode
end
local function context(snap, requested) return owner == snap.character and fights[combatMode(snap, requested)] or nil end
local function candidate(player, snap, range)
  local character = player and player.Character
  snap.candidates = snap.candidates or {}
  local cached = player and snap.candidates[player]
  local root = cached and cached.character == character and cached.root or character and character:FindFirstChild("HumanoidRootPart")
  local human = cached and cached.character == character and cached.humanoid or character and character:FindFirstChildOfClass("Humanoid")
  if
    not player
    or player == snap.player
    or player.Parent ~= players
    or not root
    or not human
    or human.Health <= 0
    or character:FindFirstChildOfClass("ForceField")
    or not geometry.allowed(character)
  then
    return nil
  end
  local distance = units.distance(root.Position, snap.root.Position)
  if distance > range then
    return nil
  end
  local result = cached and cached.character == character and cached or {}
  result.player, result.character, result.root, result.humanoid, result.distance = player, character, root, human, distance
  snap.candidates[player] = result
  return table.clone(result)
end
function Target.tracked(snap, requested)
  local fight = context(snap, requested)
  if not fight then
    return nil
  end
  local value = owner == snap.character and candidate(fight.player, snap, math.huge)
  if not value or value.character ~= fight.character then
    fights[fight.mode], attempts[fight.mode] = nil, nil
    return nil
  end
  value.id, value.mode = fight.id, fight.mode
  return value
end
function Target.current(snap, requested)
  local value = Target.tracked(snap, requested)
  local fight = value and context(snap, requested)
  return fight and not fight.suspended and value or nil
end
local function suspend(snap, value)
  local fight = context(snap, value and value.mode)
  if fight and value.distance > tuning.focusRangeBlocks then
    fight.suspended, fight.resumeUntil, fight.sawOutside = true, snap.now + tuning.pursuitResumeSeconds, not aim.looking(snap, value)
    aim.pause(snap)
  else
    Target.abandon(snap, value)
  end
end
function Target.abandon(snap, value)
  local fight = context(snap, value and value.mode)
  if fight and (not value or value.id == fight.id) and owner == snap.character then
    fights[fight.mode], attempts[fight.mode] = nil, nil
    aim.pause(snap)
  end
end
local function combatTime(fight, now)
  local paused = fight.pausedTotal
  local transit = fight.transit
  if transit then
    paused += math.clamp(now - transit.at, 0, transit.untilAt - transit.at)
  end
  return now - paused
end
function Target.beginTransit(snap, value, untilAt)
  local fight = context(snap, value and value.mode)
  if Target.isCurrent(snap, value) and not fight.transit then
    fight.transit = { at = snap.now, untilAt = math.max(snap.now, untilAt) }
    fight.chasing = true
    fight.chaseUntil = fight.chaseUntil or snap.now + tuning.autoPearlChaseSeconds
  end
end
function Target.endTransit(snap, value)
  local fight = context(snap, value and value.mode)
  if fight and value and fight.id == value.id and owner == snap.character and fight.transit then
    local transit = fight.transit
    fight.pausedTotal += math.clamp(snap.now - transit.at, 0, transit.untilAt - transit.at)
    fight.transit = nil
  end
end
local function observeTeleport(snap, value)
  local fight = context(snap, value.mode)
  local teleport = value.character:GetAttribute("PearlTeleportAt")
  if teleport ~= nil and teleport ~= fight.teleport then
    fight.chasing, fight.suspended, fight.lookAt = true, false, snap.now
    fight.pursuitAt, fight.manualChase = combatTime(fight, snap.now), nil
    fight.chaseUntil = fight.chaseUntil or snap.now + tuning.autoPearlChaseSeconds
    aim.reset()
  end
  fight.teleport = teleport
end
function Target.observeView(snap)
  local value = Target.tracked(snap)
  local fight = value and context(snap, value.mode)
  if not value then
    return
  end
  observeTeleport(snap, value)
  local looking = aim.looking(snap, value, 0)
  if looking then
    fight.lookAt = snap.now
  end
  if fight.chasing then
    local tool = native.weapon(snap, value) or snap.tool
    if geometry.swordMode(snap) and geometry.direction(snap, value, tool) then
      fight.chasing, fight.chaseUntil = false, nil
    end
  end
  -- Leaving hit range or moving the camera never discards the combat opponent.
  if value.distance <= tuning.focusRangeBlocks then
    if fight.suspended then
      fight.suspended = false
      aim.reset()
    end
    fight.lookAt = snap.now
    return
  end
  if fight.chasing then
    return
  end

end
function Target.near(snap)
  local value = Target.current(snap)
  return value and value.distance <= tuning.focusRangeBlocks and value or nil
end
function Target.lock(snap, tool)
  if not geometry.swordMode(snap) or not geometry.melee(tool) then
    return nil
  end
  local current = Target.near(snap)
  if not current then
    return nil
  end
  local direction, point = geometry.direction(snap, current, tool)
  if not direction then
    return nil
  end
  current.point = point
  return current
end
function Target.isCurrent(snap, value)
  local current = Target.current(snap, value and value.mode)
  return current ~= nil and value ~= nil and current.id == value.id and current.character == value.character
end
local function select(snap, value, mode)
  serial += 1
  local fight = {
    mode = mode,
    player = value.player,
    character = value.character,
    id = serial,
    at = snap.now,
    lastAttackAt = snap.now,
    pausedTotal = 0,
    lookAt = snap.now,
    replyAt = -math.huge,
    teleport = value.character:GetAttribute("PearlTeleportAt"),
  }
  fights[mode], lastMode = fight, mode
  recents[mode] = { player = value.player, character = value.character, at = snap.now }
  aim.reset()
  value.id, value.mode, attempts[mode] = serial, mode, nil
  return fight
end
function Target.mace(snap, tool, immediateOnly, approachTime, preferredCharacter)
  local reach = geometry.stats(tool).reach or 3
  local lead = math.min(5, math.max(0, -units.toBlocks(snap.root.AssemblyLinearVelocity.Y)) * 0.25)
  approachTime = math.clamp(approachTime or 0, 0, 0.35)
  local travel = units.toBlocks(snap.root.AssemblyLinearVelocity.Magnitude) * approachTime
  local best, bestDistance, approach, preferred, focused
  local current = Target.current(snap, "mace")
  -- Keep a reachable combat opponent, but an out-of-range stale target must
  -- never hide another legal mace contact.
  local candidates = players:GetPlayers()
  for _, player in ipairs(candidates) do
    local value = candidate(player, snap, reach + lead + travel + 2)
    if value then
      local direction, _, distance = geometry.maceDirection(snap, value, tool)
      if direction and current and value.character == current.character then
        focused = value
      end
      if direction and value.character == preferredCharacter then
        preferred = value
      end
      if direction and (not bestDistance or distance < bestDistance or distance == bestDistance and value.player.UserId < best.player.UserId) then
        best, bestDistance = value, distance
      elseif not immediateOnly then
        local gap =
          units.toBlocks(value.root.Position - snap.root.Position + (value.root.AssemblyLinearVelocity - snap.root.AssemblyLinearVelocity) * approachTime)
        if
          gap.Y <= reach
          and gap.Y >= -reach - lead
          and (gap * Vector3.new(1, 0, 1)).Magnitude <= reach + 0.3
          and geometry.visible(snap, value.root.Position, value.character)
          and (not approach or value.distance < approach.distance or value.distance == approach.distance and value.player.UserId < approach.player.UserId)
        then
          approach = value
        end
      end
    end
  end
  if preferredCharacter then
    return preferred
  end
  return focused or best or approach
end
function Target.engage(snap, value, mode)
  if owner ~= snap.character then
    Target.reset()
    owner = snap.character
  end
  local valid = candidate(value and value.player, snap, math.huge)
  if not valid or valid.character ~= value.character then
    return nil
  end
  mode = combatMode(snap, mode)
  local current = Target.current(snap, mode)
  local fight = context(snap, mode)
  if not current or current.character ~= valid.character then
    fight = select(snap, valid, mode)
  else
    valid.id = current.id
  end
  lastMode, fight.initiated = mode, true
  fight.lastAttackAt = combatTime(fight, snap.now)
  fight.at, activity = snap.now, snap.now
  attempts[mode] = { at = snap.now, id = fight.id, character = valid.character }
  recents[mode] = { player = valid.player, character = valid.character, at = snap.now }
  valid.mode = fight.mode
  return valid
end
function Target.manual(snap, direction)
  local mace = geometry.stats(snap.tool).type == "mace" and not geometry.swordMode(snap)
  if not mace and not geometry.swordMode(snap) then
    return nil
  end
  if owner ~= snap.character then
    Target.reset()
    owner = snap.character
  end
  if native.blocked(snap) then
    return nil
  end
  direction = direction or snap.player:GetAttribute("FrontCameraAimDirection") or snap.camera.CFrame.LookVector
  local chosen, nearest
  for _, player in ipairs(players:GetPlayers()) do
    local value = candidate(player, snap, tuning.focusRangeBlocks)
    local distance = value and geometry.hit(snap, value, snap.tool, direction)
    if distance and (not nearest or distance < nearest or distance == nearest and value.player.UserId < chosen.player.UserId) then
      chosen, nearest = value, distance
    end
  end
  activity = snap.now
  if not chosen then
    return nil
  end
  return Target.engage(snap, chosen, mace and "mace" or "melee")
end
function Target.noteSwing(source)
  if typeof(source) ~= "Instance" then
    return
  end
  local character = source
  if source:IsA("Player") then
    character = source.Character
  end
  if not character or not character:IsA("Model") then
    return
  end
  local player = players:GetPlayerFromCharacter(character)
  local snap = native.snapshot()
  local value = snap and candidate(player, snap, tuning.focusRangeBlocks)
  if value and geometry.incoming(snap, value) then
    swings[player] = snap.now
  end
end
function Target.threat(snap)
  local best
  for player, at in pairs(swings) do
    if snap.now - at > 0.35 then
      swings[player] = nil
    else
      local value = candidate(player, snap, tuning.focusRangeBlocks)
      if
        value
        and geometry.incoming(snap, value)
        and (not best or value.distance < best.distance or value.distance == best.distance and value.player.UserId < best.player.UserId)
      then
        best = value
      end
    end
  end
  return best
end
function Target.observe(snap)
  if owner ~= snap.character then
    Target.reset()
    owner = snap.character
  end
  local hurt = health ~= nil and snap.humanoid.Health < health
  health = snap.humanoid.Health
  -- Damage is activity, never permission to select or switch an attack target.
  if hurt then
    activity = snap.now
    for _, fight in pairs(fights) do
      fight.hurtAt = snap.now
    end
  end
  for player, at in pairs(swings) do
    if snap.now - at > 0.35 then
      swings[player] = nil
    end
  end
  Target.observeView(snap)
  return false
end
function Target.hit(now, blocked, operation)
  local mode = operation and operation.mode
  if operation and mode ~= "mace" and mode ~= "melee" then
    return
  end
  -- Delayed feedback belongs to the submitted weapon mode, not the item now held.
  if not mode then
    local oldest
    for kind, attempt in pairs(attempts) do
      if now - attempt.at < 1 and (not oldest or attempt.at < oldest) then
        mode, oldest = kind, attempt.at
      end
    end
  end
  local fight, attempted = mode and fights[mode], mode and attempts[mode]
  local value = operation and operation.target
  if not fight or not attempted or attempted.id ~= fight.id or value and value.character ~= fight.character then
    return
  end
  if not blocked and now - attempted.at < 1 then
    fight.confirmed = true
    recents[mode] = { player = fight.player, character = fight.character, at = now }
    fight.lastAttackAt = combatTime(fight, now)
    fight.at, activity = now, now
  end
  attempts[mode] = nil
end
function Target.confirmed(snap, mode)
  local value = Target.tracked(snap, mode)
  local fight = value and context(snap, mode)
  return fight and fight.confirmed == true and value or nil
end
function Target.attacked(snap, value)
  if Target.isCurrent(snap, value) then
    local fight = context(snap, value.mode)
    attempts[fight.mode] = { at = snap.now, id = fight.id, character = value.character }
  end
end
function Target.initiated(snap, value)
  local current = Target.current(snap, value and value.mode)
  local fight = current and context(snap, current.mode)
  return current ~= nil and fight.initiated == true and (value == nil or value.character == current.character)
end
function Target.chasing(snap, value)
  local fight = context(snap, value and value.mode)
  return Target.isCurrent(snap, value) and fight.chasing == true
end
-- A confirmed pursuit pearl is progress even before the next sword hit.
function Target.pursuing(snap, value)
  local fight = context(snap, value and value.mode)
  if Target.isCurrent(snap, value) then
    recents[fight.mode] = { player = value.player, character = value.character, at = snap.now }
    fight.pursuitAt = combatTime(fight, snap.now)
    fight.chasing = true
    fight.chaseUntil = fight.chaseUntil or snap.now + tuning.autoPearlChaseSeconds
  end
end
function Target.recent(snap)
  local mode = combatMode(snap)
  local recent = recents[mode]
  if owner ~= snap.character or not recent then
    return nil
  end
  local value = candidate(recent.player, snap, math.huge)
  if value and value.character == recent.character then
    value.mode = mode
    return value
  end
  return nil
end
function Target.pursue(snap, value)
  local valid = candidate(value and value.player, snap, math.huge)
  if not valid or valid.character ~= value.character or owner ~= snap.character then
    return nil
  end
  local mode = combatMode(snap, value.mode)
  local fight = context(snap, mode)
  if not Target.isCurrent(snap, value) then
    fight = select(snap, valid, mode)
  end
  fight.initiated = true
  fight.manualChase = fight.manualChase or not fight.chasing
  fight.chasing, fight.suspended = true, false
  fight.pursuitAt = combatTime(fight, snap.now)
  fight.chaseUntil = snap.now + tuning.autoPearlChaseSeconds
  aim.reset()
  return Target.current(snap, mode)
end
function Target.arrived(snap, value)
  local fight = context(snap, value and value.mode)
  if Target.isCurrent(snap, value) and fight.manualChase then
    fight.chasing, fight.manualChase = false, nil
    fight.lookAt = snap.now
  end
end
function Target.quiet(snap, seconds) return snap.now - activity >= seconds end
function Target.state()
  local snap = native.snapshot()
  local fight = snap and context(snap)
  if not fight then
    return "idle"
  end
  if fight.suspended then
    return "suspended"
  end
  return fight.chasing and "pursuit" or "combat"
end
Target.__contract = {
  provides = {
    "state",
    "setup",
    "reset",
    "manual",
    "mace",
    "engage",
    "observe",
    "current",
    "tracked",
    "near",
    "lock",
    "isCurrent",
    "hit",
    "confirmed",
    "noteSwing",
    "attacked",
    "quiet",
    "chasing",
    "initiated",
    "pursuing",
    "recent",
    "pursue",
    "arrived",
    "beginTransit",
    "endTransit",
    "abandon",
    "threat",
    "observeView",
  },
  requires = { Geometry = "mcpgeometry", Native = "mcpnative", Units = "mcpunits", Options = "mcpoptions", Aim = "mcpaim" },
  requiresMethods = {
    Geometry = { "stats", "direction", "maceDirection", "allowed", "hit", "incoming", "visible", "melee", "maceKind", "swordMode" },
    Native = { "snapshot", "blocked", "weapon" },
    Units = { "distance", "toBlocks" },
    Aim = { "reset", "pause", "looking", "yielding", "returning" },
  },
  requiresData = { Options = { "tuning" } },
}
return Target
