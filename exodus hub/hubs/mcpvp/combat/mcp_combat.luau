-- [[ mcpcombat ]]
--!optimize 2
-- Observe first; wind and pearl advance independently of their acknowledgements.
local Combat = {}
local native, melee, pearl, supplies, survival, target, apple, mace, geometry
local shield, spear, mining, organizer
local phase, character, revision = "idle", nil, 0
local function enter(nextPhase)
  if phase ~= nextPhase then
    if phase == "melee" then
      melee.reset()
    end
    phase, revision = nextPhase, revision + 1
  end
end
function Combat.setup(deps)
  native, melee, pearl, supplies, survival, target, apple, mace =
    deps.Native, deps.Melee, deps.Pearl, deps.Supplies, deps.Survival, deps.Target, deps.Apple, deps.Mace
  geometry = deps.Geometry
  shield, spear = deps.Shield, deps.Spear
  mining = deps.Mining
  organizer = deps.Organizer
  return true
end
function Combat.reset()
  organizer.reset()
  spear.reset()
  shield.reset()
  mace.reset()
  apple.reset()
  melee.reset()
  phase, character, revision = "idle", nil, revision + 1
end
local function occupied()
  if organizer.busy() then
    return "organizer"
  end
  if mining.busy() then
    return "mining"
  end
  if spear.busy() then
    return "spear"
  end
  if shield.busy() then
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
  if survival.busy() then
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
function Combat.request(snap, chosen)
  if occupied() then
    return false
  end
  return melee.request(snap, chosen)
end
function Combat.serviceTotem(snap)
  return supplies.totemStep(
    snap,
    function()
      return not spear.busy()
        and not apple.busy()
        and not survival.busy()
        and not pearl.busy()
        and not native.busy()
        and not mace.windBusy()
        and not mace.totemBlocked(snap)
    end
  )
end
local function continueTransaction(snap)
  local windWasBusy = mace.windBusy()
  if windWasBusy then
    mace.windStep(snap)
  end
  -- A submitted lunge only waits for feedback and restoration here.
  if spear.busy() and spear.step(snap) then
    return "spear"
  end
  -- A pending wind acknowledgement never holds back a pearl submission.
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
    Combat.serviceTotem(snap)
    supplies.step(snap, false, true)
    if supplies.busy() then
      return "supplies"
    end
  end
  return nil
end
-- All frame phases use the same contact path. Pending consumable feedback and
-- background movement do not own a legal mace click.
function Combat.contact(snap)
  if organizer.busy() then
    return false
  end
  -- A reachable confirmed Mace opponent may outrank a bystander underneath.
  -- The planner preserves natural contacts whenever that priority chase fails.
  if mace.inRange(snap) and spear.autoStep(snap, occupied) then
    enter("spear")
    return true
  end
  mace.observe(snap)
  if mace.state() == "recover" and mace.prepare(snap) then
    enter("mace")
    return true
  end
  if apple.busy() or native.blocked(snap) or not mace.inRange(snap) then
    return false
  end
  if mining.busy() then
    mining.reset(true)
  end
  if shield.busy() then
    shield.reset(true)
  end
  if spear.busy() then
    spear.reset(true, true)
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
function Combat.prepare(snap)
  spear.observe(snap)
  character = snap.character
  supplies.observe(snap)
  if organizer.busy() then
    organizer.step(snap, true)
    enter("organizer")
    return
  end
  if Combat.contact(snap) then
    return
  end
  if mining.step(snap) then
    enter("mining")
    return
  end
  if apple.busy() then
    apple.step(snap)
    enter("apple")
    return
  end
  -- Observers run even while another action owns input. Nothing advances twice per frame.
  apple.observe(snap)
  pearl.observe(snap)
  native.attackPending(snap) -- service acknowledgements without stalling another feature
  if shield.busy() and shield.prepare(snap) then
    enter("shield")
    return
  end
  local continuing = continueTransaction(snap)
  if continuing then
    enter(continuing)
    return
  end
  if shield.prepare(snap) then
    enter("shield")
    return
  end
  if organizer.step(snap, not native.blocked(snap) and not occupied()) then
    enter("organizer")
    return
  end
  if Combat.serviceTotem(snap) then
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
  -- Refill also runs after a consumable disappears from the player's hand.
  if supplies.refillStep(snap, not native.blocked(snap) and not mace.inRange(snap)) then
    enter("supplies")
    return
  end
  local heldType = geometry.stats(snap.tool).type
  if native.manualItem(snap) and not mace.canUse(snap) and heldType ~= "mace" and heldType ~= "sword" then
    mace.reset()
    survival.reset()
    pearl.cancelPrepared(snap)
    supplies.release()
    enter("manual")
    return
  end
  if survival.step(snap, not native.blocked(snap)) then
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
  -- Submit an already valid contact now; PostSimulation catches newly entered reach.
  melee.strike(snap)
end
function Combat.strike(snap)
  if snap.character ~= character or native.blocked(snap) then
    return
  end
  if Combat.contact(snap) then
    return
  end
  if phase == "melee" and not occupied() then
    melee.strike(snap)
  end
end
function Combat.state()
  return {
    owner = phase,
    revision = revision,
    apple = apple.state(),
    mace = mace.state(),
    target = target.state(),
    melee = melee.state(),
    pearl = pearl.state(),
    supplies = supplies.state(),
    survival = survival.state(),
    shield = shield.state(),
    spear = spear.state(),
    mining = mining.state(),
    organizer = organizer.state(),
  }
end
Combat.__contract = {
  provides = { "setup", "reset", "request", "prepare", "strike", "contact", "state", "serviceTotem" },
  requires = {
    Native = "mcpnative",
    Melee = "mcpmelee",
    Pearl = "autopearl",
    Supplies = "mcpsupplies",
    Survival = "mcpsurvival",
    Target = "mcptarget",
    Apple = "mcpapple",
    Mace = "mcpmace",
    Geometry = "mcpgeometry",
    Shield = "mcpshield",
    Spear = "mcpspear",
    Mining = "mcpmining",
    Organizer = "mcporganizer",
  },
  requiresMethods = {
    Geometry = { "melee", "swordMode", "stats" },
    Shield = { "reset", "busy", "prepare", "state" },
    Spear = { "reset", "busy", "step", "state", "autoStep", "observe" },
    Mining = { "busy", "step", "state", "reset" },
    Organizer = { "busy", "step", "state", "reset" },
    Mace = {
      "reset",
      "busy",
      "state",
      "canUse",
      "releaseAttack",
      "observe",
      "windStep",
      "windBusy",
      "windWaiting",
      "totemBlocked",
      "prepare",
      "strike",
      "inRange",
    },
    Apple = { "observe", "step", "busy", "state", "reset" },
    Target = { "state" },
    Native = { "busy", "blocked", "snapshot", "manualItem", "attackPending" },
    Melee = { "reset", "request", "prepare", "strike", "state", "inRange" },
    Pearl = { "busy", "observe", "prepare", "cancelPrepared", "state", "pursuing" },
    Supplies = { "busy", "step", "totemStep", "observe", "refillStep", "release", "state" },
    Survival = { "busy", "step", "reset", "state" },
  },
}
return Combat
