-- [[ mcpsupplies ]]
--!optimize 2
local Supplies = {}
local inventory, native, utils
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
  inventory, native, utils = deps.Inventory, deps.Native, deps.Utils
  return true
end
function Supplies.reset()
  local snap = native.snapshot()
  if potion and snap and potion.character == snap.character then
    native.restore(snap, potion.previous, false, potion.selection)
  end
  owner, layout, seen, potion, awaiting = nil, {}, {}, nil, {}
  depleted, ignored, editing, settleUntil = {}, {}, false, 0
  totemActive = false
  inventory.reset()
end
function Supplies.release()
  -- Preserve hotbar history when a player selects a non-weapon item or opens inventory.
  potion, awaiting = nil, {}
  totemActive = false
  inventory.release()
end
function Supplies.busy() return inventory.busy() or potion ~= nil end
local function finish(snap)
  if not inventory.close() then
    return
  end
  if not native.restore(snap, potion.previous, true, potion.selection) then
    return
  end
  awaiting[potion.effect] = snap.now + (potion.confirmed and 0.5 or 1)
  potion = nil
end
local function servicePotion(snap, slots)
  if potion.character ~= snap.character then
    potion = nil
    return
  end
  if potion.phase == "confirm" then
    local state = native.useState(snap, potion, potion.effect)
    if state == nil then
      return
    end
    potion.confirmed, potion.phase = state, "cleanup"
  end
  if potion.phase == "cleanup" then
    potion.cleanupAt = potion.cleanupAt or snap.now
    if snap.now - potion.cleanupAt > 3 then
      inventory.close(true)
      if not native.restore(snap, potion.previous, true, potion.selection) then
        utils.recordError("mcpvp.potion.restore", "Item anterior não confirmado")
      end
      awaiting[potion.effect] = snap.now + 2
      potion = nil
      return
    end
    finish(snap)
    return
  end
  local inHotbar = false
  for slot = 1, 9 do
    if slots[slot] == potion.tool then
      inHotbar = true
      break
    end
  end
  if snap.now - potion.at > 4 or not alive(potion.tool) or not inHotbar then
    potion.phase = "cleanup"
    return
  end
  if not inventory.close() or native.blocked(snap) then
    return
  end
  if native.equip(snap, potion.tool) then
    potion.phase = "confirm"
    if not native.beginUse(snap, potion, Vector3.new(0, -1, 0), potion.effect) then
      potion.phase = "use"
    end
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
  potion = {
    character = snap.character,
    tool = tool,
    effect = effect.effect,
    previous = snap.tool,
    selection = snap.selection,
    at = snap.now,
    phase = "use",
  }
  servicePotion(snap, slots)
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
  synchronize(snap)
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
      local exhausted = not moved and not ignored[previous] and old.count and old.count > 0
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
  local slots = inventory.slots()
  if not slots then
    if potion and (potion.phase == "confirm" or potion.phase == "cleanup") then
      servicePotion(snap, {})
    elseif potion and snap.now - potion.at > 4 then
      potion.phase = "cleanup"
    end
    return
  end
  if potion and not enabled("MCAutoPotion") and potion.phase == "use" then
    potion.phase = "cleanup"
  end
  if potion and potion.selection ~= snap.selection then
    potion.phase = "cleanup"
  end
  if potion then
    servicePotion(snap, slots)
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
        if tool and beginPotion(snap, slots, effect, tool) then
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
  requires = { Inventory = "mcpinventory", Native = "mcpnative", Utils = "utils" },
  requiresMethods = {
    Inventory = { "manual", "slots", "find", "move", "close", "totem", "step", "busy", "reset", "release", "state" },
    Native = { "snapshot", "equip", "restore", "beginUse", "useState", "blocked", "manualItem" },
    Utils = { "getConfigValue", "recordError" },
  },
}
return Supplies
