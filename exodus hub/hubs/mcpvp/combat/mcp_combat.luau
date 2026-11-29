-- [[ mcpcombat ]]
--!optimize 2
-- The coordinator owns action priority. Modes own their requests and transitions.
local Combat = {}
local native, melee, pearl, supplies, survival, target, apple, mace, elytra
local phase = "idle"
function Combat.setup(deps)
  native, melee, pearl, supplies, survival, target, apple, mace, elytra =
    deps.Native, deps.Melee, deps.Pearl, deps.Supplies, deps.Survival, deps.Target, deps.Apple, deps.Mace, deps.Elytra
  return true
end
function Combat.reset()
  elytra.reset()
  mace.reset()
  apple.reset()
  melee.reset()
  phase = "idle"
end
local function occupied()
  if elytra.busy() then
    return "elytra"
  end
  if mace.busy() then
    return "mace"
  end
  if apple.busy() then
    return "apple"
  end
  if survival.busy() then
    return "survival"
  end
  if supplies.busy() then
    return "supplies"
  end
  if pearl.busy() then
    return "pearl"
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
  return supplies.totemStep(snap, function()
    return not elytra.busy()
      and not native.attackPending(snap)
      and not apple.busy()
      and not survival.busy()
      and not pearl.busy()
      and not native.busy()
      and not mace.windBusy()
      and not mace.totemBlocked(snap)
  end)
end
function Combat.prepare(snap)
  supplies.observe(snap)
  if elytra.busy() then
    phase = "elytra"
    elytra.step(snap)
    return
  end
  if native.attackPending(snap) then
    phase = "attack_confirm"
    return
  end
  if mace.windStep(snap) then
    melee.reset()
    phase = "wind"
    return
  end
  if Combat.serviceTotem(snap) then
    melee.reset()
    phase = "supplies"
    return
  end
  local pearlWasBusy = pearl.busy()
  pearl.observe(snap)
  if pearl.busy() or pearlWasBusy then
    -- Own the selected pearl through equip, use, server confirmation and restoration.
    melee.reset()
    if pearl.busy() then
      pearl.prepare(snap)
    end
    phase = "pearl"
    return
  end
  apple.observe(snap)
  -- Continue existing transactions before starting or cancelling unrelated automation.
  if apple.busy() then
    melee.reset()
    apple.step(snap, false)
    phase = "apple"
    return
  end
  if supplies.busy() then
    melee.reset()
    supplies.step(snap, false, true)
    phase = "supplies"
    return
  end
  mace.observe(snap)
  -- Resolve aerial contact before opening an inventory for maintenance.
  if mace.canUse(snap) and mace.prepare(snap) then
    melee.reset()
    phase = "mace"
    mace.strike(snap)
    return
  end
  if supplies.refillStep(snap, not native.busy() and not native.blocked(snap) and not mace.inRange(snap)) then
    melee.reset()
    phase = "supplies"
    return
  end
  if native.manualItem(snap) and not mace.canUse(snap) then
    mace.reset()
    apple.reset()
    melee.reset()
    pearl.cancelPrepared(snap)
    survival.reset()
    supplies.release()
    phase = "manual"
    return
  end
  if mace.busy() then
    melee.reset()
    supplies.step(snap, not native.busy(), false)
    if supplies.busy() then
      phase = "supplies"
      return
    end
    mace.prepare(snap)
    phase = mace.busy() and "mace" or "idle"
    return
  end
  if native.manualItem(snap) then
    apple.reset()
    melee.reset()
    survival.reset()
    supplies.release()
    pearl.cancelPrepared(snap)
    phase = mace.prepare(snap) and "mace" or "manual"
    return
  end
  if apple.step(snap, not supplies.busy() and not native.busy() and not pearl.busy() and not survival.busy()) then
    melee.reset()
    pearl.cancelPrepared(snap)
    phase = "apple"
    return
  end
  local surviving = survival.step(snap, not supplies.busy() and not native.busy())
  if not surviving and not supplies.busy() and not native.busy() and not mace.busy() then
    pearl.prepare(snap)
    if pearl.busy() then
      melee.reset()
      phase = "pearl"
      return
    end
  end
  supplies.step(snap, not pearl.busy() and not surviving and not native.busy(), not melee.inRange(snap) and not mace.inRange(snap))
  phase = occupied() or "idle"
  if (phase ~= "idle" and phase ~= "pearl") or native.blocked(snap) then
    melee.reset()
    return
  end
  if phase == "idle" and mace.prepare(snap) then
    melee.reset()
    pearl.cancelPrepared(snap)
    phase = "mace"
    return
  end
  if native.manualItem(snap) then
    phase = "manual"
    melee.reset()
    return
  end
  phase = occupied() or "melee"
  if phase ~= "melee" then
    melee.reset()
    return
  end
  local current = native.snapshot()
  if current then
    melee.prepare(current)
  end
end
function Combat.strike(snap)
  if elytra.busy() then
    elytra.strike(snap)
    return
  end
  if phase == "mace" or mace.canUse(snap) and not apple.busy() and not survival.busy() and not supplies.busy() and not pearl.busy() and not mace.windBusy() then
    mace.strike(snap)
    return
  end
  if phase ~= "melee" or occupied() or native.attackPending(snap) or native.blocked(snap) then
    return
  end
  melee.strike(snap)
end
function Combat.state()
  return {
    owner = phase,
    apple = apple.state(),
    mace = mace.state(),
    elytra = elytra.state(),
    target = target.state(),
    melee = melee.state(),
    pearl = pearl.state(),
    supplies = supplies.state(),
    survival = survival.state(),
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
    Elytra = "mcpelytra",
  },
  requiresMethods = {
    Elytra = { "reset", "busy", "state", "step", "strike" },
    Mace = { "reset", "busy", "state", "canUse", "observe", "windStep", "windBusy", "totemBlocked", "prepare", "strike", "inRange" },
    Apple = { "observe", "step", "busy", "state", "reset" },
    Target = { "state" },
    Native = { "busy", "blocked", "snapshot", "manualItem", "attackPending" },
    Melee = { "reset", "request", "prepare", "strike", "state", "inRange" },
    Pearl = { "busy", "observe", "prepare", "cancelPrepared", "state" },
    Supplies = { "busy", "step", "totemStep", "observe", "refillStep", "release", "state" },
    Survival = { "busy", "step", "reset", "state" },
  },
}
return Combat
