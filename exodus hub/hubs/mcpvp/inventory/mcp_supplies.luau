-- [[ mcpsupplies ]]
--!optimize 2
local Supplies = {}
local inventory, native, utils, cycle, geometry
local owner, layout, seen, potion, awaiting = nil, {}, {}, nil, {}
local totemActive = false
local depleted, ignored, editing, settleUntil = {}, {}, false, 0
local effects = { { key = "MCAutoStrength", class = "StrengthPotion", effect = "strength" }, { key = "MCAutoSpeed", class = "SpeedPotion", effect = "speed" } }
local function enabled(key) return utils.getConfigValue(key) == true end
local function alive(tool) return tool and tool.Parent and (tonumber(tool:GetAttribute("Count")) or 1) > 0 end
local function identity(tool)
  return alive(tool) and tool.Name .. "|" .. tostring(tool:GetAttribute("ClassItem")) .. "|" .. tostring(tool:GetAttribute("BlockKey")) or nil
end
local function destination(slots, wanted)
  -- An exhausted stack still owns its slot. Backup items cannot claim it.
  for slot = 1, 9 do
    if not alive(slots[slot]) and wanted and depleted[slot] == wanted then
      return slot
    end
  end
  for slot = 1, 9 do
    if not alive(slots[slot]) and not layout[slot] then
      return slot
    end
  end
  return nil
end
function Supplies.setup(deps)
  inventory, native, utils, cycle, geometry = deps.Inventory, deps.Native, deps.Utils, deps.Cycle, deps.Geometry
  return true
end
function Supplies.reset()
  local snap = native.snapshot()
  cycle.cancel(potion, snap, "reset")
  owner, layout, seen, potion, awaiting = nil, {}, {}, nil, {}
  depleted, ignored, editing, settleUntil = {}, {}, false, 0
  totemActive = false
  inventory.reset()
end
function Supplies.release()
  -- Preserve hotbar history when a player selects a non-weapon item or opens inventory.
  cycle.cancel(potion, nil, "manual_override")
  potion, awaiting = nil, {}
  totemActive = false
  inventory.release()
end
function Supplies.busy() return inventory.busy() or potion ~= nil end
local function servicePotion(snap)
  if not geometry.potionGrounded(snap) and potion.phase == "equip" then
    cycle.cancel(potion, snap, "airborne")
    potion = nil
    return
  end
  if cycle.step(potion, snap, Vector3.new(0, -1, 0), utils.getConfigValue("MCAutoPotion") == true) then
    awaiting[potion.effect] = snap.now + (potion.confirmed and 0.5 or 1)
    potion = nil
  end
end
local function refill(snap, slots)
  for slot = 1, 9 do
    if not alive(slots[slot]) and depleted[slot] then
      for from = 10, 36 do
        local tool = slots[from]
        if identity(tool) == depleted[slot] then
          if not inventory.move(snap, tool, from, slot) then
            return false
          end
          depleted[slot] = nil
          break
        end
      end
    end
  end
  return true
end
local function beginPotion(snap, slots, effect, tool)
  potion = cycle.create(snap, "potion", tool, { effect = effect.effect })
  servicePotion(snap)
  return true
end
local function synchronize(snap)
  if owner ~= snap.character then
    owner, layout, seen, potion, awaiting = snap.character, {}, {}, nil, {}
    depleted, ignored, editing, settleUntil = {}, {}, false, 0
    totemActive = false
    inventory.reset()
  end
end
-- Slot history and depletion requests are independent. A vacant slot is not proof of use.
function Supplies.manualEdit(snap, dropping)
  if not snap then
    return
  end
  if dropping then
    if snap.tool then
      ignored[snap.tool] = true
      for slot = 1, 9 do
        if seen[slot] and seen[slot].tool == snap.tool then
          depleted[slot], seen[slot], layout[slot] = nil, nil, nil
        end
      end
    end
  else
    editing, settleUntil = true, snap.now + 0.25
    depleted, seen, layout = {}, {}, {}
  end
end
function Supplies.observe(snap)
  if snap.suppliesObserved then
    return
  end
  snap.suppliesObserved = true
  synchronize(snap)
  inventory.step(snap)
  if inventory.manual() then
    editing, settleUntil = true, snap.now + 0.25
    depleted, seen, layout = {}, {}, {}
    return
  end
  local slots = inventory.slots()
  if not slots then
    return
  end
  if editing then
    if snap.now < settleUntil then
      return
    end
    editing = false
  end
  local backpack = snap.player:FindFirstChild("Backpack")
  local positions = {}
  for slot = 1, 36 do
    if slots[slot] then
      positions[slots[slot]] = slot
    end
  end
  for slot = 1, 9 do
    local tool, old = slots[slot], seen[slot]
    if alive(tool) then
      local count = tonumber(tool:GetAttribute("Count"))
      if old and old.tool == tool and ignored[tool] and count ~= old.count then
        ignored[tool] = nil
      end
      layout[slot] = identity(tool)
      depleted[slot] = nil
      seen[slot] = { tool = tool, count = count, key = layout[slot], held = tool == snap.tool or old and old.tool == tool and old.held }
    elseif old then
      local previous = old.tool
      local count = tonumber(previous:GetAttribute("Count"))
      local position = positions[previous]
      local moved = position and position ~= slot
      local stillOwned = previous.Parent ~= nil and (previous.Parent == snap.character or previous.Parent == backpack)
      local exhausted = not moved
        and not ignored[previous]
        and old.count
        and old.count > 0
        and (count ~= nil and count <= 0 or old.count == 1 and old.held and previous.Parent == nil)
      if exhausted then
        depleted[slot] = old.key
        seen[slot] = nil
      elseif moved or stillOwned and previous ~= tool or ignored[previous] or not stillOwned then
        depleted[slot], seen[slot], layout[slot] = nil, nil, nil
      end
    end
  end
end
function Supplies.refillStep(snap, allowed)
  Supplies.observe(snap)
  if totemActive or potion or inventory.manual() or editing then
    return false
  end
  if not allowed or not enabled("MCAutoRefill") then
    return false
  end
  local slots = inventory.slots()
  if not slots then
    return false
  end
  for slot = 1, 9 do
    if not alive(slots[slot]) and depleted[slot] then
      for from = 10, 36 do
        local tool = slots[from]
        if identity(tool) == depleted[slot] then
          if inventory.move(snap, tool, from, slot) then
            depleted[slot] = nil
          end
          return true
        end
      end
    end
  end
  return false
end
-- Emergency offhand service is scheduled independently of background supplies.
function Supplies.totemStep(snap, allowed)
  synchronize(snap)
  inventory.step(snap)
  if not enabled("MCAutoTotem") or snap.character:GetAttribute("OffhandItem") == "totem" or not inventory.find("Totem") then
    if totemActive then
      if inventory.state() == "offhand" or not inventory.close() then
        return inventory.busy()
      end
      totemActive = false
    end
    return false
  end
  if potion or inventory.manual() or snap.character:GetAttribute("EatingApple") or snap.character:GetAttribute("DrinkingPotion") or not allowed() then
    return false
  end
  inventory.totem(snap)
  totemActive = inventory.busy() or inventory.state() == "offhand"
  return inventory.busy()
end
function Supplies.step(snap, allowBackground, allowMaintenance)
  Supplies.observe(snap)
  if totemActive then
    return
  end
  if (inventory.manual() or editing) and not potion then
    return
  end
  inventory.step(snap)
  if potion then
    servicePotion(snap)
    return
  end
  local slots = inventory.slots()
  if not slots then
    return
  end
  if allowBackground == false and not inventory.busy() or snap.character:GetAttribute("EatingApple") then
    return
  end
  -- All depleted items are restored before considering an extra hotbar totem.
  if allowMaintenance ~= false and enabled("MCAutoRefill") and not refill(snap, slots) then
    return
  end
  if allowBackground ~= false and allowMaintenance ~= false and enabled("MCAutoPotion") then
    for _, effect in ipairs(effects) do
      if
        enabled(effect.key)
        and snap.now >= (awaiting[effect.effect] or 0)
        and (tonumber(snap.character:GetAttribute("Effect_" .. effect.effect)) or 0) <= workspace:GetServerTimeNow()
      then
        local tool = inventory.find(effect.class, 1, 9)
        if tool and geometry.potionGrounded(snap) and beginPotion(snap, slots, effect, tool) then
          return
        end
      end
    end
  end
  if allowMaintenance ~= false and enabled("MCAutoTotem") and snap.character:GetAttribute("OffhandItem") == "totem" and not inventory.find("Totem", 1, 9) then
    local tool, from = inventory.find("Totem", 10, 36)
    local to = tool and destination(slots, identity(tool))
    if to and not inventory.move(snap, tool, from, to) then
      return
    end
  end
  inventory.close()
end
function Supplies.state() return potion and potion.phase or inventory.state() end
Supplies.__contract = {
  provides = { "state", "setup", "reset", "step", "observe", "manualEdit", "refillStep", "totemStep", "busy", "release" },
  requires = { Inventory = "mcpinventory", Native = "mcpnative", Utils = "utils", Cycle = "mcpitemcycle", Geometry = "mcpgeometry" },
  requiresMethods = {
    Geometry = { "potionGrounded" },
    Cycle = { "create", "step", "cancel" },
    Inventory = { "manual", "slots", "find", "move", "close", "totem", "step", "busy", "reset", "release", "state" },
    Native = { "snapshot", "equip", "restore", "beginUse", "useState", "blocked", "manualItem" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Supplies
