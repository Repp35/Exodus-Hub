-- [[ mcpapple ]]
--!optimize 2
local Apple = {}
local native, inventory, geometry, target, utils
local previous, model, action
local retryAt = 0
local cycle
function Apple.setup(deps)
  native, inventory, geometry, target, utils = deps.Native, deps.Inventory, deps.Geometry, deps.Target, deps.Utils
  cycle = deps.Cycle
  return true
end
local function absorption(snap) return math.max(0, tonumber(snap.character:GetAttribute("Absorption")) or tonumber(snap.player:GetAttribute("Absorption")) or 0) end
local function find()
  local slots = inventory.slots() or {}
  for slot = 1, 9 do
    local tool = slots[slot]
    if tool and tool.Parent and tool.Name == "Gold Apple" and (tonumber(tool:GetAttribute("Count")) or 1) > 0 then
      return tool
    end
  end
  return nil
end
function Apple.observe(snap)
  local hp, shield = snap.humanoid.Health, absorption(snap)
  local pop = snap.character:GetAttribute("TotemPoppedAt")
  if previous and previous.character == snap.character and previous.pop == pop then
    local loss = math.max(0, previous.hp - hp) + math.max(0, previous.shield - shield)
    if loss > 0 then
      local threat = target.threat(snap)
      local foe = threat or target.current(snap)
      if foe and geometry.melee(foe.character:FindFirstChildOfClass("Tool")) and (threat or geometry.incoming(snap, foe)) then
        local interval = 1 / math.max(0.1, geometry.stats(foe.character:FindFirstChildOfClass("Tool")).speed or 1.6)
        if model and model.character == foe.character and snap.now - model.at <= 3 then
          local gap = snap.now - model.at
          if gap >= 0.15 then
            interval = math.min(2, (model.interval + gap) * 0.5)
          end
          loss = math.max(loss, model.damage * 0.8)
        end
        model = { character = foe.character, at = snap.now, damage = loss, interval = interval }
      end
    end
  else
    model = nil
  end
  previous = { character = snap.character, hp = hp, shield = shield, pop = pop }
end
function Apple.forecast(snap)
  if not model or snap.now - model.at > math.max(1.25, model.interval * 2) then
    return nil
  end
  local foe = target.threat(snap) or target.current(snap)
  if not foe or foe.character ~= model.character then
    return nil
  end
  local tool = find()
  if not tool then
    return nil
  end
  local hits = math.max(1, math.ceil((snap.humanoid.Health + absorption(snap)) / model.damage))
  local time = math.max(0, model.interval - (snap.now - model.at)) + (hits - 1) * model.interval
  return {
    damage = model.damage,
    interval = model.interval,
    dps = model.damage / model.interval,
    hits = hits,
    time = time,
    duration = native.appleDuration(tool),
    tool = tool,
    totem = snap.character:GetAttribute("OffhandItem") == "totem",
  }
end
local function release(snap)
  cycle.cancel(action, snap, "reset")
  action = nil
end
function Apple.reset(manual)
  if manual then
    release(nil)
  else
    release(native.snapshot())
  end
  previous, model, retryAt = nil, nil, 0
end
function Apple.busy() return action ~= nil end
function Apple.state() return action and action.phase or "idle" end
function Apple.step(snap, available)
  if action then
    if cycle.step(action, snap, nil, utils.getConfigValue("MCAutoApple") == true) then
      retryAt = snap.now + (action.confirmed and 0.5 or 1)
      action = nil
      return false
    end
    return true
  end
  if not available or utils.getConfigValue("MCAutoApple") ~= true or snap.now < retryAt or native.blocked(snap) then
    return false
  end
  local estimate = Apple.forecast(snap)
  if not estimate or estimate.time > estimate.duration + estimate.interval + 0.15 or estimate.time <= estimate.duration and not estimate.totem then
    return false
  end
  action = cycle.create(snap, "apple", estimate.tool, { hold = true })
  return Apple.step(snap, true)
end
Apple.__contract = {
  provides = { "setup", "observe", "forecast", "step", "busy", "state", "reset" },
  requires = { Native = "mcpnative", Inventory = "mcpinventory", Geometry = "mcpgeometry", Target = "mcptarget", Utils = "utils", Cycle = "mcpitemcycle" },
  requiresMethods = {
    Cycle = { "create", "step", "cancel" },
    Native = { "snapshot", "holdUse", "restore", "equip", "blocked", "appleDuration", "useState" },
    Inventory = { "slots" },
    Geometry = { "stats", "melee", "incoming" },
    Target = { "current", "threat" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Apple
