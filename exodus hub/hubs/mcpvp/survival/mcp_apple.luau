-- [[ mcpapple ]]
--!optimize 2
local Apple = {}
local native, inventory, geometry, target, utils
local previous, model, action
local retryAt = 0
function Apple.setup(deps)
  native, inventory, geometry, target, utils = deps.Native, deps.Inventory, deps.Geometry, deps.Target, deps.Utils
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
      if foe and geometry.stats(foe.character:FindFirstChildOfClass("Tool")).type == "sword" and (threat or geometry.incoming(snap, foe)) then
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
  native.holdUse(nil, false)
  if action and snap and action.character == snap.character then
    native.restore(snap, action.previous, false, action.selection)
  end
  action = nil
end
function Apple.reset()
  release(native.snapshot())
  previous, model, retryAt = nil, nil, 0
end
function Apple.busy() return action ~= nil end
function Apple.state() return action and action.phase or "idle" end
function Apple.step(snap, available)
  if action then
    if action.character ~= snap.character or action.selection ~= snap.selection or utils.getConfigValue("MCAutoApple") ~= true then
      release(snap)
      return false
    end
    local consumed = not action.tool.Parent or (tonumber(action.tool:GetAttribute("Count")) or action.count) < action.count
    if consumed then
      release(snap)
      retryAt = snap.now + 0.5
      return false
    end
    if action.phase == "equip" then
      if snap.now - action.at > 1 then
        release(snap)
        retryAt = snap.now + 1
      elseif native.equip(snap, action.tool) and native.holdUse(snap, true) then
        action.phase, action.at = "consume", snap.now
      end
    else
      local active = snap.character:GetAttribute("EatingApple") == true
      action.ack = action.ack or active
      local duration = native.appleDuration(action.tool)
      if snap.tool ~= action.tool or action.ack and not active or not action.ack and snap.now - action.at > 0.75 or snap.now - action.at > duration + 2 then
        release(snap)
        retryAt = snap.now + 1
      end
    end
    return action ~= nil
  end
  if not available or utils.getConfigValue("MCAutoApple") ~= true or snap.now < retryAt or native.blocked(snap) then
    return false
  end
  local estimate = Apple.forecast(snap)
  if not estimate or estimate.time > estimate.duration + estimate.interval + 0.15 or estimate.time <= estimate.duration and not estimate.totem then
    return false
  end
  action = {
    character = snap.character,
    tool = estimate.tool,
    previous = snap.tool,
    selection = snap.selection,
    count = tonumber(estimate.tool:GetAttribute("Count")) or 1,
    at = snap.now,
    phase = "equip",
  }
  return Apple.step(snap, true)
end
Apple.__contract = {
  provides = { "setup", "observe", "forecast", "step", "busy", "state", "reset" },
  requires = { Native = "mcpnative", Inventory = "mcpinventory", Geometry = "mcpgeometry", Target = "mcptarget", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "holdUse", "restore", "equip", "blocked", "appleDuration" },
    Inventory = { "slots" },
    Geometry = { "stats", "incoming" },
    Target = { "current", "threat" },
    Utils = { "getConfigValue" },
  },
}
return Apple
