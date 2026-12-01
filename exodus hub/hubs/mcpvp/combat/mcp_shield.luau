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
function Shield.renderAim(snap, dt)
  if not cycle or cycle.character ~= snap.character or cycle.selection ~= snap.selection then
    return false
  end
  native.face(snap, cycle.chosen, "shield")
  return native.renderAim(snap, dt, "shield")
end
local function finish(snap)
  cycle.phase = "restore"
  cycle.restoreAt = cycle.restoreAt or snap.now
  if restore(snap) or snap.now - cycle.restoreAt >= 1.5 then
    cycle = nil
    retryAt = snap.now + 0.2
    return false
  end
  return true
end
function Shield.prepare(snap)
  if cycle then
    if cycle.character ~= snap.character or cycle.selection ~= snap.selection or inventory.manual() then
      cycle = nil
      native.clearAim("shield")
      return false
    end
    if
      cycle.phase == "restore"
      or not cycle.chosen.character.Parent
      or cycle.chosen.humanoid.Health <= 0
      or not geometry.blocking(cycle.chosen.character)
      or snap.now >= cycle.deadline
    then
      return finish(snap)
    end
  else
    if snap.now < retryAt or native.blocked(snap) or inventory.manual() then
      return false
    end
    local chosen
    if utils.getConfigValue("MCAutoMace") == true and mace.canUse(snap) then
      local tool = geometry.stats(snap.tool).type == "mace" and snap.tool or native.find(snap, "mace", true)
      if tool then
        chosen = target.mace(snap, tool, true)
      end
    elseif geometry.swordMode(snap) and (utils.getConfigValue("MCAutoSword") == true or utils.getConfigValue("MCAutoCrit") == true) then
      chosen = target.near(snap)
    end
    local axe = chosen and geometry.blocking(chosen.character) and native.find(snap, "axe", true)
    if not axe or not geometry.direction(snap, chosen, axe) then
      return false
    end
    cycle = {
      chosen = chosen,
      axe = axe,
      previous = snap.tool,
      character = snap.character,
      selection = snap.selection,
      deadline = snap.now + 2.5,
      phase = "equip",
      swapCharged = native.charge(snap) >= 1,
    }
  end
  if native.blocked(snap) then
    return true
  end
  if not native.equip(snap, cycle.axe) then
    return true
  end
  cycle.equippedAt = cycle.equippedAt or snap.now
  if not geometry.direction(snap, cycle.chosen, cycle.axe) then
    return finish(snap)
  end
  local swapGrace = not cycle.attackAt and cycle.swapCharged and snap.now - cycle.equippedAt <= 0.05
  if not swapGrace and native.charge(snap) < 1 or cycle.attackAt and snap.now - cycle.attackAt < 1 / 15 then
    return true
  end
  if native.breakShield(snap, cycle.chosen) then
    cycle.attackAt, cycle.phase = snap.now, "confirm"
    cycle.swapCharged = false
  end
  return true
end
Shield.__contract = {
  provides = { "setup", "teardown", "reset", "busy", "state", "prepare", "renderAim" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Target = "mcptarget", Mace = "mcpmace", Inventory = "mcpinventory", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "restore", "blocked", "find", "equip", "charge", "breakShield", "face", "renderAim", "clearAim" },
    Geometry = { "blocking", "stats", "direction", "swordMode" },
    Target = { "mace", "near" },
    Mace = { "canUse" },
    Inventory = { "manual" },
    Utils = { "getConfigValue" },
  },
}
return Shield
