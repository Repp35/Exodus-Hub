-- [[ mcpshield ]]
--!optimize 2
local Shield = {}
local native, geometry, target, mace, inventory, utils
local cycle
local retryAt = 0
local function restore(snap)
  if not cycle then
    return true
  end
  if not snap or snap.character ~= cycle.character or snap.selection ~= cycle.selection or inventory.manual() then
    return true
  end
  return native.restore(snap, cycle.previous, true, cycle.selection)
end
function Shield.reset(manual)
  if not manual then
    restore(native.snapshot())
  end
  cycle, retryAt = nil, 0
end
function Shield.teardown() Shield.reset() end
function Shield.setup(deps)
  native, geometry, target, mace, inventory, utils = deps.Native, deps.Geometry, deps.Target, deps.Mace, deps.Inventory, deps.Utils
  return true
end
function Shield.busy() return cycle ~= nil end
function Shield.state() return cycle and cycle.phase or "idle" end
function Shield.prepare(snap, forced)
  if cycle then
    if
      cycle.character ~= snap.character
      or cycle.selection ~= snap.selection
      or inventory.manual()
      or not cycle.chosen.character.Parent
      or cycle.chosen.humanoid.Health <= 0
    then
      restore(snap)
      cycle = nil
      return false
    end
    if not geometry.blocking(cycle.chosen.character) then
      if restore(snap) then
        cycle = nil
        return false
      end
      return true
    end
    if snap.now >= cycle.deadline then
      if restore(snap) then
        cycle = nil
        retryAt = snap.now + 0.2
        return false
      end
      return true
    end
  else
    if snap.now < retryAt or native.blocked(snap) or inventory.manual() then
      return false
    end
    local chosen = forced
    if not chosen and utils.getConfigValue("MCAutoMace") == true and mace.canUse(snap) then
      local tool = geometry.stats(snap.tool).type == "mace" and snap.tool or native.find(snap, "mace", true)
      if tool then
        chosen = target.mace(snap, tool, false)
      end
    elseif not chosen and geometry.swordMode(snap) and (utils.getConfigValue("MCAutoSword") == true or utils.getConfigValue("MCAutoCrit") == true) then
      chosen = target.near(snap)
    end
    local axe = chosen and geometry.blocking(chosen.character) and native.find(snap, "axe")
    if not axe or not geometry.direction(snap, chosen, axe) then
      return false
    end
    cycle = { chosen = chosen, axe = axe, previous = snap.tool, character = snap.character, selection = snap.selection, deadline = snap.now + 2, phase = "axe" }
  end
  if native.blocked(snap) then
    return true
  end
  if cycle.attackAt then
    -- A queued axe swing is not proof of a disabled shield. Wait for replicated
    -- ShieldDisabledUntil/IsBlocking; charge retries instead of spamming weak hits.
    if not restore(snap) or snap.now - cycle.attackAt < 1 / 15 or native.charge(snap) < 1 then
      return true
    end
  end
  if not native.equip(snap, cycle.axe, true) then
    return true
  end
  -- Use the native swap grace on the first click, without waiting for an auto-crit jump.
  local sent = native.breakShield(snap, cycle.chosen)
  if sent then
    cycle.attackAt, cycle.phase = snap.now, "confirm"
    restore(snap)
  end
  return true
end
Shield.__contract = {
  provides = { "setup", "teardown", "reset", "busy", "state", "prepare" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Target = "mcptarget", Mace = "mcpmace", Inventory = "mcpinventory", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "restore", "blocked", "find", "equip", "charge", "breakShield" },
    Geometry = { "blocking", "stats", "direction", "swordMode" },
    Target = { "mace", "near" },
    Mace = { "canUse" },
    Inventory = { "manual" },
    Utils = { "getConfigValue" },
  },
}
return Shield
