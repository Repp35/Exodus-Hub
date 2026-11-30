-- [[ mcptarget ]]
--!optimize 2
local Target = {}
local geometry, native, units, tuning, players, aim
local owner, fight, health, attempted, recent
local pinned
local combatCeiling
local serial, activity = 0, -math.huge
local swings = {}
function Target.setup(deps)
  geometry, native, units, tuning, players, aim = deps.Geometry, deps.Native, deps.Units, deps.Options.tuning, game:GetService("Players"), deps.Aim
  local source = game:GetService("ReplicatedStorage"):FindFirstChild("SpawnBowRules")
  local ok, rules = pcall(function() return source and require(source) end)
  combatCeiling = ok and type(rules) == "table" and tonumber(rules.MinCombatY) or nil
  return true
end
function Target.reset()
  pinned = nil
  owner, fight, health, attempted, recent, swings = nil, nil, nil, nil, nil, {}
  serial, activity = serial + 1, -math.huge
end
local function candidate(player, snap, range)
  local character = player and player.Character
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local human = character and character:FindFirstChildOfClass("Humanoid")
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
  return { player = player, character = character, root = root, humanoid = human, distance = distance }
end
function Target.tracked(snap)
  if not fight then
    return nil
  end
  local value = owner == snap.character and candidate(fight.player, snap, math.huge)
  if not value or value.character ~= fight.character then
    fight, attempted, swings = nil, nil, {}
    return nil
  end
  value.id = fight.id
  return value
end
function Target.current(snap)
  local value = Target.tracked(snap)
  return fight and not fight.suspended and value or nil
end
local function suspend(snap, value)
  if fight and value.distance > tuning.focusRangeBlocks then
    fight.suspended, fight.resumeUntil, fight.sawOutside = true, snap.now + tuning.pursuitResumeSeconds, not aim.looking(snap, value)
    aim.pause(snap)
  else
    Target.abandon(snap, value)
  end
end
function Target.abandon(snap, value)
  if fight and (not value or value.id == fight.id) and owner == snap.character then
    fight, attempted, swings = nil, nil, {}
    aim.pause(snap)
  end
end
local function combatTime(now)
  local paused = fight.pausedTotal
  local transit = fight.transit
  if transit then
    paused += math.clamp(now - transit.at, 0, transit.untilAt - transit.at)
  end
  return now - paused
end
function Target.beginTransit(snap, value, untilAt)
  if Target.isCurrent(snap, value) and not fight.transit then
    fight.transit = { at = snap.now, untilAt = math.max(snap.now, untilAt) }
  end
end
function Target.endTransit(snap, value)
  if fight and value and fight.id == value.id and owner == snap.character and fight.transit then
    local transit = fight.transit
    fight.pausedTotal += math.clamp(snap.now - transit.at, 0, transit.untilAt - transit.at)
    fight.transit = nil
  end
end
local function observeTeleport(snap, value)
  local teleport = value.character:GetAttribute("PearlTeleportAt")
  if teleport ~= nil and teleport ~= fight.teleport then
    fight.chasing, fight.suspended, fight.lookAt = true, false, snap.now
    fight.pursuitAt, fight.manualChase = combatTime(snap.now), nil
    aim.reset()
  end
  fight.teleport = teleport
end
function Target.observeView(snap)
  local value = Target.tracked(snap)
  if not value then
    return
  end
  observeTeleport(snap, value)
  local looking = aim.looking(snap, value, 0)
  if looking then
    fight.lookAt = snap.now
  end
  -- A living nearby opponent remains engaged even when a swing misses or feedback is late.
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
  local idle = combatTime(snap.now) - math.max(fight.lastAttackAt, fight.pursuitAt or -math.huge)
  if idle > tuning.attackIdleSeconds or not fight.chasing and snap.now - fight.lookAt > tuning.lookAwaySeconds then
    Target.abandon(snap, value)
    return
  end
  if fight.chasing then
    return
  end
  if fight.suspended then
    if snap.now > fight.resumeUntil then
      Target.abandon(snap, value)
      return
    end
    if not looking then
      fight.sawOutside = true
    end
    if looking and (fight.sawOutside or aim.returning(snap, value)) then
      fight.suspended, fight.lookAt = false, snap.now
      aim.reset()
    end
    return
  end
  if value.distance > tuning.focusRangeBlocks and aim.yielding(snap, value) then
    suspend(snap, value)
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
  local current = Target.current(snap)
  return current ~= nil and value ~= nil and current.id == value.id and current.character == value.character
end
local function select(snap, value)
  serial += 1
  fight = {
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
  recent = { player = value.player, character = value.character, at = snap.now }
  aim.reset()
  value.id, attempted, swings = serial, nil, {}
end
function Target.pin(value) pinned = value end
local function flightCandidate(player, snap, range)
  if
    not player
    or player:GetAttribute("InArena") ~= true
    or player:GetAttribute("ArenaProtected") == true
    or player:GetAttribute("DuelCombatActive") == false
    or player:GetAttribute("Dead") == true
  then
    return nil
  end
  local value = candidate(player, snap, range)
  if not value or value.character:GetAttribute("ArenaProtected") == true or value.character:GetAttribute("DuelCombatActive") == false then
    return nil
  end
  -- Exclude grounded lobby occupants even during a stale InArena replication window.
  if combatCeiling and value.root.Position.Y >= combatCeiling and value.character:GetAttribute("VoxelGrounded") == true then
    return nil
  end
  return value
end
function Target.flight(snap, preferred)
  local best
  local retained = preferred and flightCandidate(preferred.player, snap, 48)
  if retained and retained.character ~= preferred.character then
    retained = nil
  end
  for _, player in ipairs(players:GetPlayers()) do
    local value = flightCandidate(player, snap, 48)
    if value and geometry.flightClear(snap, value.root.Position, value.character) then
      if not best or value.distance < best.distance or value.distance == best.distance and value.player.UserId < best.player.UserId then
        best = value
      end
    end
  end
  if best and best.distance <= 12 then
    return retained and retained.distance <= 12 and retained or best
  end
  return retained or best
end
function Target.mace(snap, tool, immediateOnly, approachTime)
  local reach = geometry.stats(tool).reach or 3
  local lead = math.min(5, math.max(0, -units.toBlocks(snap.root.AssemblyLinearVelocity.Y)) * 0.25)
  approachTime = math.clamp(approachTime or 0, 0, 0.35)
  local travel = units.toBlocks(snap.root.AssemblyLinearVelocity.Magnitude) * approachTime
  local best, bestDistance, approach
  for _, player in ipairs(pinned and { pinned.player } or players:GetPlayers()) do
    local value = candidate(player, snap, reach + lead + travel + 2)
    if value and (not pinned or value.character == pinned.character) then
      local direction, _, distance = geometry.maceDirection(snap, value, tool)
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
  return best or approach
end
function Target.engage(snap, value)
  if owner ~= snap.character then
    Target.reset()
    owner = snap.character
  end
  local valid = candidate(value and value.player, snap, math.huge)
  if not valid or valid.character ~= value.character then
    return nil
  end
  local current = Target.current(snap)
  if not current or current.character ~= valid.character then
    select(snap, valid)
  else
    valid.id = current.id
  end
  return valid
end
function Target.manual(snap, direction)
  if not geometry.swordMode(snap) then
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
  local current = Target.current(snap)
  if not current or current.character ~= chosen.character then
    select(snap, chosen)
  else
    chosen.id = current.id
  end
  recent = { player = chosen.player, character = chosen.character, at = snap.now }
  fight.initiated = true
  fight.lastAttackAt = combatTime(snap.now)
  fight.at, attempted = snap.now, { at = snap.now, id = fight.id }
  return chosen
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
    if fight then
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
function Target.hit(now, blocked)
  if not blocked and fight and attempted and attempted.id == fight.id and now - attempted.at < 1 then
    recent = { player = fight.player, character = fight.character, at = now }
    fight.lastAttackAt = combatTime(now)
    fight.at, activity = now, now
  end
  attempted = nil
end
function Target.attacked(snap, value)
  if Target.isCurrent(snap, value) then
    -- Submission is not damage. Only Feedback/HitConfirm refreshes successful combat.
    attempted = { at = snap.now, id = fight.id }
  end
end
function Target.initiated(snap, value)
  local current = Target.current(snap)
  return current ~= nil and fight.initiated == true and (value == nil or value.character == current.character)
end
function Target.chasing(snap, value) return Target.isCurrent(snap, value) and fight.chasing == true end
-- A confirmed pursuit pearl is progress even before the next sword hit.
function Target.pursuing(snap, value)
  if Target.isCurrent(snap, value) then
    recent = { player = value.player, character = value.character, at = snap.now }
    fight.pursuitAt = combatTime(snap.now)
  end
end
function Target.recent(snap)
  if owner ~= snap.character or not recent or snap.now - recent.at > 10 then
    return nil
  end
  local value = candidate(recent.player, snap, math.huge)
  return value and value.character == recent.character and value or nil
end
function Target.pursue(snap, value)
  local valid = candidate(value and value.player, snap, math.huge)
  if not valid or valid.character ~= value.character or owner ~= snap.character then
    return nil
  end
  if not Target.isCurrent(snap, value) then
    select(snap, valid)
  end
  fight.manualChase = fight.manualChase or not fight.chasing
  fight.chasing, fight.suspended = true, false
  fight.pursuitAt = combatTime(snap.now)
  aim.reset()
  return Target.current(snap)
end
function Target.arrived(snap, value)
  if Target.isCurrent(snap, value) and fight.manualChase then
    fight.chasing, fight.manualChase = false, nil
    fight.lookAt = snap.now
  end
end
function Target.quiet(snap, seconds) return snap.now - activity >= seconds end
function Target.state()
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
    "pin",
    "flight",
    "engage",
    "observe",
    "current",
    "tracked",
    "near",
    "lock",
    "isCurrent",
    "hit",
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
    Geometry = { "flightClear", "stats", "direction", "maceDirection", "allowed", "hit", "incoming", "visible", "melee", "maceKind", "swordMode" },
    Native = { "snapshot", "blocked" },
    Units = { "distance", "toBlocks" },
    Aim = { "reset", "pause", "looking", "yielding", "returning" },
  },
  requiresData = { Options = { "tuning" } },
}
return Target
