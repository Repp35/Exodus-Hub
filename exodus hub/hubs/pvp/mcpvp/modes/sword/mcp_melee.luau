-- [[ mcpmelee ]]
--!optimize 2
local Melee = {}
local native, geometry, target, utils
local cycle
local function enabled(key) return utils.getConfigValue(key) == true end
-- Grounded Breach uses normal Sword attacks; it must not jump itself into the aerial mode.
local function critical(snap) return enabled("MCAutoCrit") and geometry.maceKind(snap.tool) ~= "breach" end
local function cycleTimeout(tool) return math.max(2, 1 / math.max(0.05, geometry.stats(tool).speed or 1.6) + 1) end
function Melee.setup(deps)
  native, geometry, target, utils = deps.Native, deps.Geometry, deps.Target, deps.Utils
  return true
end
function Melee.reset()
  local snap = native.snapshot()
  if snap then
    if cycle and cycle.phase == "jump" then
      snap.humanoid.Jump = false
    end
    native.sprint(snap, false)
  end
  cycle = nil
end
function Melee.request(snap, chosen)
  if not chosen or not critical(snap) or not snap.tool or not geometry.swordMode(snap) or native.charge(snap) < 1 then
    return false
  end
  if cycle and cycle.character == snap.character and cycle.tool == snap.tool and cycle.selection == snap.selection then
    if snap.now - cycle.at >= cycleTimeout(snap.tool) then
      Melee.reset()
      return false
    end
    cycle.chosen, cycle.manual = chosen, true
    return true
  end
  cycle = {
    chosen = chosen,
    character = snap.character,
    selection = snap.selection,
    tool = snap.tool,
    manual = true,
    at = snap.now,
    phase = geometry.grounded(snap) and "ready" or "air",
  }
  return true
end
local function chosen(snap)
  if not geometry.swordMode(snap) then
    if cycle then
      Melee.reset()
    end
    return nil
  end
  if cycle and cycle.character == snap.character and cycle.tool == snap.tool and not target.isCurrent(snap, cycle.chosen) and enabled("MCAutoSword") then
    local nextTarget = target.near(snap)
    if nextTarget then
      cycle.chosen, cycle.manual = nextTarget, false
    end
  end
  if
    cycle
    and (
      cycle.character ~= snap.character
      or not target.isCurrent(snap, cycle.chosen)
      or cycle.tool ~= snap.tool
      or cycle.selection ~= snap.selection
      or not critical(snap)
      or not cycle.manual and not enabled("MCAutoSword")
      or snap.now - cycle.at > cycleTimeout(snap.tool)
    )
  then
    Melee.reset()
  end
  if cycle then
    return cycle.chosen
  end
  return enabled("MCAutoSword") and target.near(snap) or nil
end
local function blockCritical(snap)
  if cycle then
    if cycle.phase == "jump" then
      snap.humanoid.Jump = false
    end
    cycle.phase, cycle.jumpAt = "ground", nil
  end
  native.sprint(snap, false)
end
local function updateFlight(snap)
  if not cycle then
    return
  end
  if cycle.phase == "jump" then
    if native.jumpState(snap) == true then
      cycle.phase = "air"
    elseif snap.now - cycle.jumpAt > 0.6 then
      cycle.phase, cycle.jumpAt = "ready", nil
    end
  elseif cycle.phase == "air" and geometry.grounded(snap) then
    -- A missed descent is not a ground critical. Schedule the next charged jump.
    cycle.phase, cycle.jumpAt = "ready", nil
  end
end
function Melee.prepare(snap)
  local value = chosen(snap)
  if not value or native.blocked(snap) then
    return
  end
  updateFlight(snap)
  local tool
  if cycle and cycle.manual then
    tool = snap.tool
  else
    tool = native.weapon(snap, value)
  end
  if not tool then
    return
  end
  if snap.tool ~= tool then
    if geometry.direction(snap, value, tool) then
      native.equip(snap, tool)
    end
    return
  end
  if not critical(snap) then
    return
  end
  -- A new jump cannot use a weapon that will still be charging at its apex.
  -- Skip expensive terrain and visibility queries until preparation is useful.
  if not cycle and native.charge(snap, 0.3) < 1 then
    return
  end
  if not geometry.direction(snap, value, tool) then
    return
  end
  local risk = geometry.inWeb(snap) or geometry.jumpRisk(snap)
  if risk then
    blockCritical(snap)
  end
  if risk then
    if not cycle then
      cycle = { chosen = value, character = snap.character, selection = snap.selection, tool = tool, at = snap.now, phase = "ground" }
    end
    return
  end
  local window = (not cycle or cycle.phase == "ready") and geometry.criticalWindow(snap) or nil
  if not cycle then
    if native.charge(snap, window or 0) < 1 then
      return
    end
    cycle = {
      chosen = value,
      character = snap.character,
      selection = snap.selection,
      tool = tool,
      at = snap.now,
      phase = geometry.grounded(snap) and "ready" or "air",
    }
  end
  if cycle.tool and cycle.tool ~= tool then
    Melee.reset()
    return
  end
  cycle.tool = tool
  if cycle.phase == "ready" then
    if native.charge(snap, window or 0) < 1 then
      return
    end
    if window == nil then
      cycle.phase = "ground"
      return
    end
    native.sprint(snap, true)
    if native.jump(snap) then
      cycle.phase, cycle.jumpAt = "jump", snap.now
    end
  end
  if cycle.phase == "air" or cycle.phase == "jump" then
    native.sprint(snap, true)
  end
end
function Melee.strike(snap)
  local value = chosen(snap)
  if not value or native.blocked(snap) then
    return
  end
  if native.charge(snap) < 1 then
    return
  end
  local tool
  if cycle then
    tool = cycle.tool
  else
    tool = native.weapon(snap, value)
  end
  if not tool and not (cycle and cycle.manual) or snap.tool ~= tool then
    return
  end
  local direction = geometry.direction(snap, value, tool)
  if not direction then
    return
  end
  if critical(snap) then
    if not cycle then
      return
    end
    if geometry.inWeb(snap) or geometry.jumpRisk(snap) then
      blockCritical(snap)
    end
    if cycle.phase == "jump" and not geometry.grounded(snap) then
      cycle.phase = "air"
    end
    if not (cycle.phase == "ground" or geometry.falling(snap)) then
      return
    end
    -- A stop request is not proof that the server has stopped sprinting.
    if native.sprint(snap, true, true) ~= true then
      return
    end
  end
  if native.attack(snap, value, direction) then
    target.attacked(snap, value)
    native.sprint(snap, false)
    cycle = nil
  end
end
function Melee.inRange(snap)
  if not enabled("MCAutoSword") or not geometry.swordMode(snap) then
    return false
  end
  local value = target.near(snap)
  local tool = value and native.weapon(snap, value)
  return tool ~= nil and geometry.direction(snap, value, tool) ~= nil
end
function Melee.state() return cycle and cycle.phase or "idle" end
Melee.__contract = {
  provides = { "setup", "reset", "request", "prepare", "strike", "state", "inRange" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Target = "mcptarget", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "sprint", "blocked", "weapon", "equip", "charge", "jump", "jumpState", "attack" },
    Geometry = { "inWeb", "grounded", "direction", "stats", "jumpRisk", "criticalWindow", "melee", "falling", "maceKind", "swordMode" },
    Target = { "isCurrent", "near", "attacked" },
    Utils = { "getConfigValue" },
  },
}
return Melee
