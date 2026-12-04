-- [[ mcpapple ]]
--!optimize 2
local Apple = {}
local native, inventory, geometry, target, utils
local previous, model, action
local reservation
local inputLock = "ExodusMCPApple"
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
local function unlock()
  if reservation then
    native.unlockItem(reservation)
    reservation = nil
  end
end
local function release(snap)
  unlock()
  game:GetService("ContextActionService"):UnbindAction(inputLock)
  cycle.cancel(action, snap, "reset")
  action = nil
end
function Apple.reset(manual)
  release(not manual and native.snapshot() or nil)
  previous, model = nil, nil
end
function Apple.teardown() Apple.reset() end
function Apple.busy() return action ~= nil end
function Apple.state() return action and action.phase or "idle" end
function Apple.request(snap, previousTool)
  if action then
    if action.character ~= snap.character then
      Apple.reset(true)
      return false
    end
    cycle.cancel(action, nil, "manual_cancel")
    action.cancelled, action.phase, action.restoreAt = true, "restore", snap.now
    unlock()
    Apple.step(snap)
    return true
  end
  local tool = find()
  if not tool or not native.canUse(snap, tool) then
    return false
  end
  action = cycle.create(snap, "apple", tool, { hold = true, exclusive = true })
  action.previous = previousTool
  reservation = native.lockItem(snap, tool)
  game:GetService("ContextActionService"):BindActionAtPriority(
    inputLock,
    function() return Enum.ContextActionResult.Sink end,
    false,
    Enum.ContextActionPriority.High.Value + 100,
    Enum.KeyCode.One,
    Enum.KeyCode.Two,
    Enum.KeyCode.Three,
    Enum.KeyCode.Four,
    Enum.KeyCode.Five,
    Enum.KeyCode.Six,
    Enum.KeyCode.Seven,
    Enum.KeyCode.Eight,
    Enum.KeyCode.Nine,
    Enum.KeyCode.Q,
    Enum.KeyCode.E,
    Enum.KeyCode.ButtonL1,
    Enum.KeyCode.ButtonR1,
    Enum.KeyCode.ButtonL2,
    Enum.KeyCode.ButtonR2,
    Enum.UserInputType.MouseWheel
  )
  Apple.step(snap)
  return true
end
function Apple.step(snap)
  if not action then
    return false
  end
  if action.character ~= snap.character then
    Apple.reset(true)
    return false
  end
  -- A manual slot choice cannot cancel this explicit, exclusive item action.
  action.selection = snap.selection
  if action.phase == "restore" then
    unlock()
  end
  local done = cycle.step(action, snap, nil, true)
  if done then
    local finished = action
    action = nil
    if not finished.confirmed and not finished.cancelled and finished.tool.Parent and (tonumber(finished.tool:GetAttribute("Count")) or 1) > 0 then
      action = cycle.create(snap, "apple", finished.tool, { hold = true, exclusive = true })
      action.previous = finished.previous
      reservation = reservation or native.lockItem(snap, finished.tool)
      return true
    end
    unlock()
    game:GetService("ContextActionService"):UnbindAction(inputLock)
    return false
  end
  return true
end
Apple.__contract = {
  provides = { "setup", "observe", "forecast", "step", "busy", "state", "reset", "request", "teardown" },
  requires = { Native = "mcpnative", Inventory = "mcpinventory", Geometry = "mcpgeometry", Target = "mcptarget", Utils = "utils", Cycle = "mcpitemcycle" },
  requiresMethods = {
    Cycle = { "create", "step", "cancel" },
    Native = { "snapshot", "canUse", "holdUse", "restore", "equip", "blocked", "appleDuration", "useState", "lockItem", "unlockItem" },
    Inventory = { "slots" },
    Geometry = { "stats", "melee", "incoming" },
    Target = { "current", "threat" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Apple
