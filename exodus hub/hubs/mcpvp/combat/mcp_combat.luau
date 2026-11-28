-- [[ mcpcombat ]]
--!optimize 2
-- The coordinator owns action priority. Modes own their requests and transitions.
local Combat = {}
local native, melee, pearl, supplies, survival
local phase = "idle"
function Combat.setup(deps)
  native, melee, pearl, supplies, survival = deps.Native, deps.Melee, deps.Pearl, deps.Supplies, deps.Survival
  return true
end
function Combat.reset()
  melee.reset()
  phase = "idle"
end
local function occupied()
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
  if native.manualItem(snap) then
    melee.reset()
    pearl.cancelPrepared(snap)
    survival.reset()
    supplies.release()
    phase = "manual"
    return
  end
  local surviving = survival.step(snap, not supplies.busy() and not native.busy())
  supplies.step(snap, not pearl.busy() and not surviving and not native.busy() and melee.state() == "idle")
  -- An active owner must keep advancing its state before it excludes other actions.
  if pearl.busy() and not survival.busy() and not supplies.busy() and not native.busy() then
    pearl.prepare(snap)
  end
  phase = occupied() or "idle"
  if phase ~= "idle" or native.blocked(snap) then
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
function Combat.state() return { owner = phase, melee = melee.state() } end
Combat.__contract = {
  provides = { "setup", "reset", "request", "prepare", "strike", "state" },
  requires = { Native = "mcpnative", Melee = "mcpmelee", Pearl = "autopearl", Supplies = "mcpsupplies", Survival = "mcpsurvival" },
  requiresMethods = {
    Native = { "busy", "blocked", "snapshot", "manualItem" },
    Melee = { "reset", "request", "prepare", "strike", "state" },
    Pearl = { "busy", "observe", "prepare", "cancelPrepared" },
    Supplies = { "busy", "step", "release" },
    Survival = { "busy", "step", "reset" },
  },
}
return Combat
