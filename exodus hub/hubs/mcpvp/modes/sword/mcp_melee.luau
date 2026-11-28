-- [[ mcpmelee ]]
--!optimize 2
local Melee = {}
local native, geometry, target, utils
local pending, retryAt = nil, 0
local function enabled(key) return utils.getConfigValue(key) == true end
local function release(snap)
  if pending then
    native.sprint(snap, false)
  end
  pending = nil
end
function Melee.setup(deps)
  native, geometry, target, utils = deps.Native, deps.Geometry, deps.Target, deps.Utils
  return true
end
function Melee.reset()
  local snap = native.snapshot()
  if snap then
    release(snap)
  else
    pending = nil
  end
  retryAt = 0
end
local function create(snap, chosen, manual)
  pending = {
    chosen = chosen,
    character = snap.character,
    tool = snap.tool,
    manual = manual,
    at = snap.now,
    phase = "charge",
    critical = enabled("MCAutoCrit"),
  }
end
function Melee.request(snap, chosen)
  if not chosen or not enabled("MCAutoCrit") or not geometry.melee(snap.tool) or native.blocked(snap) then
    return false
  end
  -- One native attack owns one pending strike. Repeated input cannot restart its jump.
  if pending then
    local matches = pending.character == snap.character and pending.chosen.id == chosen.id and pending.tool == snap.tool
    if matches then
      pending.manual = true
    end
    return matches
  end
  if snap.now < retryAt then
    return false
  end
  create(snap, chosen, true)
  return true
end
local function valid(snap)
  if not pending then
    return false
  end
  if
    pending.character ~= snap.character
    or pending.tool ~= snap.tool
    or pending.critical ~= enabled("MCAutoCrit")
    or not pending.manual and not enabled("MCAutoSword")
    or not target.isCurrent(snap, pending.chosen)
    or snap.now - pending.at > 2
    or native.blocked(snap)
  then
    release(snap)
    return false
  end
  return true
end
function Melee.prepare(snap)
  if pending then
    if not valid(snap) then
      return
    end
  else
    if not enabled("MCAutoSword") or native.blocked(snap) or snap.now < retryAt then
      return
    end
    local chosen = target.near(snap)
    local tool = chosen and native.weapon(snap, chosen)
    if not tool or not geometry.melee(tool) or not geometry.direction(snap, chosen, tool) then
      return
    end
    if snap.tool ~= tool then
      native.equip(snap, tool)
      return
    end
    create(snap, chosen, false)
  end
  if pending.phase == "charge" then
    if not geometry.direction(snap, pending.chosen, pending.tool) then
      release(snap)
      return
    end
    local window = pending.critical and geometry.criticalWindow(snap) or 0
    local speed = geometry.stats(pending.tool).speed or 1.6
    if native.charge(snap) + speed * (window or 0) < 1 then
      return
    end
    if not pending.critical then
      pending.phase = "strike"
    elseif not geometry.grounded(snap) then
      pending.phase = "fall"
    elseif geometry.jumpRisk(snap) or geometry.criticalWindow(snap) == nil then
      pending.phase = "strike"
    else
      native.sprint(snap, true)
      if native.jump(snap) then
        pending.phase, pending.jumpAt = "rise", snap.now
      else
        pending.phase = "strike"
      end
    end
  elseif pending.phase == "rise" then
    if not geometry.grounded(snap) then
      pending.phase = "fall"
    elseif snap.now - pending.jumpAt >= 0.6 then
      pending.phase = "strike"
    end
  elseif pending.phase == "fall" and geometry.grounded(snap) then
    -- Each request may jump once. Landing falls back to a normal charged strike.
    pending.phase = "strike"
  end
  if pending.critical and (pending.phase == "rise" or pending.phase == "fall") then
    native.sprint(snap, true)
  end
end
function Melee.strike(snap)
  if not valid(snap) or snap.now < retryAt or native.charge(snap) < 1 then
    return
  end
  if pending.phase == "fall" and geometry.falling(snap) then
    pending.phase = "strike"
  end
  if pending.phase ~= "strike" then
    return
  end
  local direction = geometry.direction(snap, pending.chosen, pending.tool)
  if not direction then
    return
  end
  if pending.critical then
    native.sprint(snap, true, true)
  end
  if native.attack(snap, pending.chosen, direction) then
    target.attacked(snap, pending.chosen)
    release(snap)
    retryAt = snap.now + 1 / 7
  end
end
function Melee.state() return pending and pending.phase or "idle" end
Melee.__contract = {
  provides = { "setup", "reset", "request", "prepare", "strike", "state" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Target = "mcptarget", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "sprint", "blocked", "weapon", "equip", "charge", "jump", "attack" },
    Geometry = { "grounded", "direction", "jumpRisk", "criticalWindow", "melee", "falling", "stats" },
    Target = { "isCurrent", "near", "attacked" },
    Utils = { "getConfigValue" },
  },
}
return Melee
