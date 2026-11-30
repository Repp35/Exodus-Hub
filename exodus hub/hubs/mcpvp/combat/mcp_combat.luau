-- [[ mcpcombat ]]
--!optimize 2
-- Observe first, continue the current transaction, then choose exactly one owner.
local Combat = {}
local native, melee, pearl, supplies, survival, target, apple, mace, geometry
local shield, rocket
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
  shield, rocket = deps.Shield, deps.Rocket
  return true
end
function Combat.reset()
  rocket.reset()
  shield.reset()
  mace.reset()
  apple.reset()
  melee.reset()
  phase, character, revision = "idle", nil, revision + 1
end
local function occupied()
  if rocket.enabled() then
    return "rocket"
  end
  if mace.windBusy() then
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
      return not apple.busy() and not survival.busy() and not pearl.busy() and not native.busy() and not mace.windBusy() and not mace.totemBlocked(snap)
    end
  )
end
local function continueTransaction(snap)
  if mace.windBusy() then
    mace.windStep(snap)
    if mace.windBusy() then
      return "wind"
    end
  end
  if pearl.busy() then
    pearl.prepare(snap)
    if pearl.busy() then
      return "pearl"
    end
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
function Combat.prepare(snap)
  character = snap.character
  if rocket.enabled() then
    if phase ~= "rocket" then
      shield.reset(true)
      mace.reset(true)
      apple.reset(true)
      pearl.reset(true)
      supplies.release()
      survival.reset()
      native.clearAim()
    end
    native.attackPending(snap)
    enter("rocket")
    rocket.prepare(snap)
    rocket.strike(snap)
    return
  end
  if shield.busy() and shield.prepare(snap) then
    enter("shield")
    return
  end
  if geometry.swordMode(snap) then
    mace.releaseAttack()
  end
  -- Observers run even while another action owns input. Nothing advances twice per frame.
  supplies.observe(snap)
  apple.observe(snap)
  pearl.observe(snap)
  native.attackPending(snap) -- service acknowledgements without stalling another feature
  local continuing = continueTransaction(snap)
  if continuing then
    enter(continuing)
    return
  end
  if mace.prepareLanding(snap) then
    enter("mace")
    return
  end
  if shield.prepare(snap) then
    enter("shield")
    return
  end
  if Combat.serviceTotem(snap) then
    enter("supplies")
    return
  end
  if not geometry.swordMode(snap) then
    mace.observe(snap)
  end
  if pearl.pursuing() or not native.manualItem(snap) then
    pearl.prepare(snap)
    if pearl.busy() then
      enter("pearl")
      return
    end
  end
  if native.manualItem(snap) and not mace.canUse(snap) then
    mace.reset()
    survival.reset()
    pearl.cancelPrepared(snap)
    supplies.release()
    enter("manual")
    return
  end
  -- A falling mace contact is more urgent than inventory maintenance.
  if not geometry.swordMode(snap) and mace.canUse(snap) and mace.prepare(snap) then
    enter("mace")
    -- Submit an already legal contact before simulation; PostSimulation catches new contacts.
    mace.strike(snap)
    return
  end
  if supplies.refillStep(snap, not native.blocked(snap) and not mace.inRange(snap)) then
    enter("supplies")
    return
  end
  if apple.step(snap, not native.blocked(snap) and not survival.busy()) then
    pearl.cancelPrepared(snap)
    enter("apple")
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
end
function Combat.strike(snap)
  if snap.character ~= character or native.blocked(snap) then
    return
  end
  if phase == "rocket" then
    rocket.strike(snap)
    return
  end
  if not geometry.swordMode(snap) and (phase == "mace" or mace.canUse(snap)) then
    if not apple.busy() and not supplies.busy() and not pearl.busy() and not survival.busy() and not mace.windBusy() then
      mace.strike(snap)
    end
  elseif phase == "melee" and not occupied() then
    melee.strike(snap)
  end
end
function Combat.state()
  return {
    owner = phase,
    rocket = rocket.state(),
    revision = revision,
    apple = apple.state(),
    mace = mace.state(),
    target = target.state(),
    melee = melee.state(),
    pearl = pearl.state(),
    supplies = supplies.state(),
    survival = survival.state(),
    shield = shield.state(),
  }
end
Combat.__contract = {
  provides = { "setup", "reset", "request", "prepare", "strike", "state", "serviceTotem" },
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
    Rocket = "mcprocket",
  },
  requiresMethods = {
    Rocket = { "reset", "enabled", "prepare", "strike", "state" },
    Geometry = { "melee", "swordMode" },
    Shield = { "reset", "busy", "prepare", "state" },
    Mace = {
      "reset",
      "busy",
      "state",
      "canUse",
      "prepareLanding",
      "releaseAttack",
      "observe",
      "windStep",
      "windBusy",
      "totemBlocked",
      "prepare",
      "strike",
      "inRange",
    },
    Apple = { "observe", "step", "busy", "state", "reset" },
    Target = { "state" },
    Native = { "busy", "blocked", "snapshot", "manualItem", "attackPending", "clearAim" },
    Melee = { "reset", "request", "prepare", "strike", "state", "inRange" },
    Pearl = { "busy", "observe", "prepare", "cancelPrepared", "state", "pursuing" },
    Supplies = { "busy", "step", "totemStep", "observe", "refillStep", "release", "state" },
    Survival = { "busy", "step", "reset", "state" },
  },
}
return Combat
