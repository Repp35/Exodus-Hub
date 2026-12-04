-- [[ mcpattackclock ]]
--!optimize 2
-- VoxelCombatClient.performAttack (dump 0176.lua:520-546): equipment changes
-- preserve the previous weapon's charge for 0.05s; item-use animations do not attack.
local Clock = {}
local geometry
local owner, tool, at, previousAt, previousSpeed, swappedAt, spentSwap
function Clock.reset()
  owner, tool = nil, nil
  at, previousAt, previousSpeed, swappedAt, spentSwap = -math.huge, -math.huge, 4, -math.huge, true
end
function Clock.setup(deps)
  geometry = deps.Geometry
  Clock.reset()
  return true
end
function Clock.observe(snap)
  local now = snap.now or os.clock()
  if owner ~= snap.character then
    Clock.reset()
    owner, tool = snap.character, snap.tool
  elseif tool ~= snap.tool then
    if spentSwap or now - swappedAt > 0.05 then
      previousAt = at
      previousSpeed = geometry.stats(tool).speed or 4
      swappedAt, spentSwap = now, false
    end
    tool, at = snap.tool, now
  end
end
function Clock.attack(snap)
  Clock.observe(snap)
  at, spentSwap = snap.now or os.clock(), true
end
function Clock.value(snap, ahead)
  Clock.observe(snap)
  local now = (snap.now or os.clock()) + math.max(0, ahead or 0)
  local origin, speed = at, geometry.stats(snap.tool).speed or 4
  if not spentSwap and now - swappedAt <= 0.05 then
    origin, speed = previousAt, previousSpeed
  end
  return math.clamp((now - origin) * speed, 0, 1)
end
Clock.__contract = {
  provides = { "setup", "reset", "observe", "attack", "value" },
  requires = { Geometry = "mcpgeometry" },
  requiresMethods = { Geometry = { "stats" } },
}
return Clock
