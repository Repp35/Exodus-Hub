-- [[ mcpcombat ]]
--!optimize 2
-- The coordinator owns action priority. Modes own their requests and transitions.
local Combat = {}
local native, melee, pearl, supplies, survival, target, apple
local phase = "idle"
function Combat.setup(deps)
  native, melee, pearl, supplies, survival, target, apple = deps.Native, deps.Melee, deps.Pearl, deps.Supplies, deps.Survival, deps.Target, deps.Apple
  return true
end
function Combat.reset()
  apple.reset()
  melee.reset()
  phase = "idle"
end
local function occupied()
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
function Combat.prepare(snap)
  pearl.observe(snap)
  apple.observe(snap)
  if native.manualItem(snap) then
    apple.reset()
    melee.reset()
    pearl.cancelPrepared(snap)
    survival.reset()
    supplies.release()
    phase = "manual"
    return
  end
  if apple.step(snap, not supplies.busy() and not native.busy() and not pearl.busy() and not survival.busy()) then
    melee.reset()
    pearl.cancelPrepared(snap)
    phase = "apple"
    return
  end
  local surviving = survival.step(snap, not supplies.busy() and not native.busy())
  supplies.step(snap, not pearl.busy() and not surviving and not native.busy(), not melee.inRange(snap))
  phase = occupied() or "idle"
  if (phase ~= "idle" and phase ~= "pearl") or native.blocked(snap) then
    melee.reset()
    return
  end
  pearl.prepare(snap)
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
  if phase ~= "melee" or occupied() or native.blocked(snap) then
    return
  end
  melee.strike(snap)
end
function Combat.state()
  return {
    owner = phase,
    apple = apple.state(),
    target = target.state(),
    melee = melee.state(),
    pearl = pearl.state(),
    supplies = supplies.state(),
    survival = survival.state(),
  }
end
Combat.__contract = {
  provides = { "setup", "reset", "request", "prepare", "strike", "state" },
  requires = {
    Native = "mcpnative",
    Melee = "mcpmelee",
    Pearl = "autopearl",
    Supplies = "mcpsupplies",
    Survival = "mcpsurvival",
    Target = "mcptarget",
    Apple = "mcpapple",
  },
  requiresMethods = {
    Apple = { "observe", "step", "busy", "state", "reset" },
    Target = { "state" },
    Native = { "busy", "blocked", "snapshot", "manualItem" },
    Melee = { "reset", "request", "prepare", "strike", "state", "inRange" },
    Pearl = { "busy", "observe", "prepare", "cancelPrepared", "state" },
    Supplies = { "busy", "step", "release", "state" },
    Survival = { "busy", "step", "reset", "state" },
  },
}
return Combat
