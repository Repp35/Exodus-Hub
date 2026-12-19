-- [[ priority ]]
--!optimize 2

-- state
local Priority = {}
local native, melee, pearl, supplies, escape, target, apple, mace, geometry
local shieldBreak, spear, blockBreak, organizer
local phase, character, revision = "idle", nil, 0

-- setup
local function enter(nextPhase)
  if phase ~= nextPhase then
    if phase == "melee" then
      melee.reset()
    end
    phase, revision = nextPhase, revision + 1
  end
end
function Priority.setup(api, context)
  native = api.import("games/mcpvp/native/native")
  melee = api.import("games/mcpvp/combat/melee")
  pearl = api.import("games/mcpvp/mobility/pearl")
  supplies = api.import("games/mcpvp/inventory/supplies")
  escape = api.import("games/mcpvp/mobility/escape")
  target = api.import("games/mcpvp/combat/target")
  apple = api.import("games/mcpvp/inventory/apple")
  mace = api.import("games/mcpvp/combat/mace")
  geometry = api.import("games/mcpvp/world/geometry")
  shieldBreak, spear = api.import("games/mcpvp/combat/shield_break"), api.import("games/mcpvp/combat/spear")
  blockBreak = api.import("games/mcpvp/inventory/block_break")
  organizer = api.import("games/mcpvp/inventory/organizer")
  return true
end
function Priority.reset()
  organizer.reset()
  spear.reset()
  shieldBreak.reset()
  mace.reset()
  apple.reset()
  melee.reset()
  phase, character, revision = "idle", nil, revision + 1
end

-- occupied
local function occupied()
  if organizer.busy() then
    return "organizer"
  end
  if blockBreak.busy() then
    return "mining"
  end
  if spear.busy() then
    return "spear"
  end
  if shieldBreak.busy() then
    return "shield"
  end
  if mace.windBusy() and not mace.windWaiting() then
    return "wind"
  end
  if apple.busy() then
    return "apple"
  end
  if pearl.busy() then
    return "pearl"
  end
  if supplies.busy() then
    return "supplies"
  end
  if escape.busy() then
    return "survival"
  end
  if mace.busy() then
    return "mace"
  end
  if native.busy() then
    return "input"
  end
  return nil
end

-- request
function Priority.request(snap, chosen)
  if occupied() then
    return false
  end
  return melee.request(snap, chosen)
end
function Priority.serviceTotem(snap)
  return supplies.totemStep(snap, function()
    return not spear.busy()
      and not apple.busy()
      and not escape.busy()
      and not pearl.busy()
      and not native.busy()
      and not mace.windBusy()
      and not mace.totemBlocked(snap)
  end)
end
local function continueTransaction(snap)
  local windWasBusy = mace.windBusy()
  if windWasBusy then
    mace.windStep(snap)
  end
  if spear.busy() and spear.step(snap) then
    return "spear"
  end
  if pearl.busy() or pearl.pursuing() or windWasBusy then
    pearl.prepare(snap)
  end
  if mace.windBusy() and not mace.windWaiting() then
    return "wind"
  end
  if pearl.busy() then
    return "pearl"
  end
  if apple.busy() then
    apple.step(snap, false)
    if apple.busy() then
      return "apple"
    end
  end
  if supplies.busy() then
    Priority.serviceTotem(snap)
    supplies.step(snap, false, true)
    if supplies.busy() then
      return "supplies"
    end
  end
  return nil
end

-- contact
function Priority.contact(snap)
  if organizer.busy() then
    return false
  end
  mace.observe(snap)
  if mace.state() == "recover" and mace.prepare(snap) then
    enter("mace")
    return true
  end
  if apple.busy() or native.blocked(snap) or not mace.inRange(snap) then
    return false
  end
  if blockBreak.busy() then
    blockBreak.reset(true)
  end
  if shieldBreak.busy() then
    shieldBreak.reset(true)
  end
  if spear.busy() then
    spear.reset(true)
  end
  if supplies.busy() then
    supplies.release()
  end
  pearl.cancelPrepared(snap)
  if mace.prepare(snap) then
    enter("mace")
    mace.strike(snap)
    return true
  end
  return false
end

-- prepare
function Priority.prepare(snap)
  spear.observe(snap)
  character = snap.character
  supplies.observe(snap)
  if organizer.busy() then
    organizer.step(snap, true)
    enter("organizer")
    return
  end
  if Priority.contact(snap) then
    return
  end
  if blockBreak.step(snap) then
    enter("mining")
    return
  end
  if apple.busy() then
    apple.step(snap)
    enter("apple")
    return
  end
  apple.observe(snap)
  pearl.observe(snap)
  native.attackPending(snap)
  if shieldBreak.busy() and shieldBreak.prepare(snap) then
    enter("shield")
    return
  end
  local continuing = continueTransaction(snap)
  if continuing then
    enter(continuing)
    return
  end
  if shieldBreak.prepare(snap) then
    enter("shield")
    return
  end
  if organizer.step(snap, not native.blocked(snap) and not occupied()) then
    enter("organizer")
    return
  end
  if Priority.serviceTotem(snap) then
    enter("supplies")
    return
  end
  if spear.autoStep(snap, occupied) then
    enter("spear")
    return
  end
  mace.observe(snap)
  if pearl.pursuing() or not native.manualItem(snap) then
    pearl.prepare(snap)
    if pearl.busy() then
      enter("pearl")
      return
    end
  end
  if supplies.refillStep(snap, not native.blocked(snap) and not mace.inRange(snap)) then
    enter("supplies")
    return
  end
  local heldType = geometry.stats(snap.tool).type
  if native.manualItem(snap) and not mace.canUse(snap) and heldType ~= "mace" and heldType ~= "sword" then
    mace.reset()
    escape.reset()
    pearl.cancelPrepared(snap)
    supplies.release()
    enter("manual")
    return
  end
  if escape.step(snap, not native.blocked(snap)) then
    enter("survival")
    return
  end
  supplies.step(snap, not native.blocked(snap), not melee.inRange(snap) and not mace.inRange(snap))
  local busy = occupied()
  if busy then
    enter(busy)
    return
  end
  if native.blocked(snap) then
    enter("input")
    return
  end
  if native.manualItem(snap) then
    enter("manual")
    return
  end
  enter("melee")
  melee.prepare(snap)
  melee.strike(snap)
end

-- strike
function Priority.strike(snap)
  if snap.character ~= character or native.blocked(snap) then
    return
  end
  if Priority.contact(snap) then
    return
  end
  if phase == "melee" and not occupied() then
    melee.strike(snap)
  end
end
function Priority.state()
  return {
    owner = phase,
    revision = revision,
    apple = apple.state(),
    mace = mace.state(),
    target = target.state(),
    melee = melee.state(),
    pearl = pearl.state(),
    supplies = supplies.state(),
    survival = escape.state(),
    shield = shieldBreak.state(),
    spear = spear.state(),
    mining = blockBreak.state(),
    organizer = organizer.state(),
  }
end

-- module
return Priority
