-- [[ mcporganizer ]]
--!optimize 2
local Organizer = {}
local inventory, supplies, options, utils, layouts, scope
local active, candidate, owner
local used, retryAt, attempts = {}, {}, {}
Organizer.__config = {
  schema = { MCAutoOrganize = "boolean", MCOrganizeMace = "text" },
  defaults = { MCAutoOrganize = false, MCOrganizeMace = "Wind Burst" },
  constraints = { MCOrganizeMace = { choices = { "Wind Burst", "Breach" } } },
}
local function kit(character) return character and character:GetAttribute("EquippedClass") end
local function owned(snap, tool)
  return tool and (tool.Parent == snap.character or tool.Parent == snap.player:FindFirstChild("Backpack")) and (tonumber(tool:GetAttribute("Count")) or 1) > 0
end
local function matches(tool, filter)
  for key, value in pairs(filter) do
    local actual = key == "name" and tool.Name or tool:GetAttribute(key)
    if actual ~= value and not (key == "ClassItem" and value == "SwapChestplate" and actual == "SwapElytra") then
      return false
    end
  end
  return true
end
local function plan(snap, preset, slots)
  local order, taken, reserved = {}, {}, {}
  for _, entry in ipairs(preset.slots) do
    local destination, best, distance = entry.slot + 1, nil, math.huge
    local selector = entry.selector and layouts.selectors[entry.selector]
    local filter = selector and selector.choices[options.get(selector.option)] or entry.match
    if not filter then
      return nil
    end
    reserved[destination] = true
    for slot = 1, 36 do
      local tool = slots[slot]
      if owned(snap, tool) and not taken[tool] and matches(tool, filter) then
        local delta = math.abs((tonumber(tool:GetAttribute("Count")) or 1) - (entry.count or 1))
        if delta < distance or delta == distance and slot == destination then
          best, distance = tool, delta
        end
      end
    end
    if not best and not entry.optional then
      return nil
    end
    if best then
      order[destination], taken[best] = best, true
    end
  end
  for from = 1, 36 do
    local tool = slots[from]
    if owned(snap, tool) and not taken[tool] then
      local destination
      for _, slot in ipairs(preset.overflow) do
        if not order[slot + 1] and not reserved[slot + 1] then
          destination = slot + 1
          break
        end
      end
      -- Optional or absent preset entries must not make a full inventory
      -- impossible to organize. Keep all remaining tools, preferring overflow.
      if not destination then
        for slot = 1, 36 do
          if not order[slot] then
            destination = slot
            break
          end
        end
      end
      if not destination then
        return nil
      end
      order[destination], taken[tool] = tool, true
    end
  end
  return order
end
local function stable(snap, id, slots)
  local same = candidate and candidate.character == snap.character and candidate.kit == id
  for slot = 1, 36 do
    local tool = slots[slot]
    local count = tool and (tonumber(tool:GetAttribute("Count")) or 1)
    if not same or candidate.slots[slot] ~= tool or candidate.counts[slot] ~= count then
      same = false
      break
    end
  end
  if not same then
    local counts = {}
    for slot = 1, 36 do
      counts[slot] = slots[slot] and (tonumber(slots[slot]:GetAttribute("Count")) or 1)
    end
    candidate = { character = snap.character, kit = id, slots = table.clone(slots), counts = counts, at = snap.now }
  end
  return snap.now - candidate.at >= 0.3
end
function Organizer.reset()
  if active then
    inventory.close(true)
    -- A manual interruption must not immediately reopen the inventory.
    retryAt[active.kit] = os.clock() + 2
  end
  active, candidate = nil, nil
end
local function fail(snap, reason)
  local id = active and active.kit
  utils.recordError("mcpvp.organizer", reason)
  Organizer.reset()
  if id then
    attempts[id] = (attempts[id] or 0) + 1
    retryAt[id] = attempts[id] >= 2 and math.huge or snap.now + 3
  end
end
function Organizer.teardown()
  Organizer.reset()
  owner = nil
  table.clear(used)
  table.clear(retryAt)
  table.clear(attempts)
  if scope then
    scope.destroy()
    scope = nil
  end
end
local function validate(data)
  assert(data.version == 1 and data.slotBase == 0 and data.slotCount == 36 and type(data.kits) == "table", "Layout de inventário inválido")
  local function validateMatch(filter)
    assert(type(filter) == "table" and next(filter) ~= nil, "Item sem identificação no layout")
    for key, value in pairs(filter) do
      assert(type(key) == "string" and (type(value) == "string" or type(value) == "number" or type(value) == "boolean"), "Identificação inválida no layout")
    end
  end
  for _, selector in pairs(data.selectors or {}) do
    assert(Organizer.__config.schema[selector.option] == "text" and type(selector.choices) == "table", "Seletor de item inválido")
    for _, choice in ipairs(Organizer.__config.constraints[selector.option].choices) do
      validateMatch(selector.choices[choice])
    end
  end
  for id, preset in pairs(data.kits) do
    assert(type(id) == "string" and type(preset.slots) == "table" and type(preset.overflow) == "table", "Kit inválido no layout")
    assert(preset.offhand == nil or preset.offhand == "Totem" or preset.offhand == "Shield", "Segunda mão inválida no layout")
    local occupied = {}
    for _, entry in ipairs(preset.slots) do
      assert(
        type(entry.slot) == "number" and entry.slot % 1 == 0 and entry.slot >= 0 and entry.slot < 36 and not occupied[entry.slot],
        "Slot inválido ou duplicado"
      )
      if entry.selector then
        assert(data.selectors and data.selectors[entry.selector] ~= nil, "Seletor ausente no layout")
      else
        validateMatch(entry.match)
      end
      assert(entry.optional == nil or type(entry.optional) == "boolean", "Item opcional inválido")
      assert(entry.count == nil or type(entry.count) == "number" and entry.count > 0, "Quantidade inválida no layout")
      occupied[entry.slot] = true
    end
    for _, slot in ipairs(preset.overflow) do
      assert(type(slot) == "number" and slot % 1 == 0 and slot >= 0 and slot < 36 and not occupied[slot], "Slot de reserva inválido ou duplicado")
      occupied[slot] = true
    end
  end
end
function Organizer.setup(deps)
  inventory, supplies, options, utils, layouts = deps.Inventory, deps.Supplies, deps.Options, deps.Utils, deps.Layouts.value
  validate(layouts)
  scope = deps.Lifetime.scope()
  scope.add(options.observe({ "MCAutoOrganize", "MCOrganizeMace" }, function(changes)
    if not options.get("MCAutoOrganize") then
      Organizer.reset()
      table.clear(used)
      table.clear(retryAt)
      table.clear(attempts)
    else
      for id, preset in pairs(layouts.kits) do
        for _, entry in ipairs(preset.slots) do
          local selector = entry.selector and layouts.selectors[entry.selector]
          if selector and changes[selector.option] ~= nil then
            used[id], retryAt[id], attempts[id], candidate = nil, nil, nil, nil
            if active and active.kit == id then
              Organizer.reset()
            end
            break
          end
        end
      end
    end
  end))
  return true
end
function Organizer.available(character) return layouts.kits[kit(character)] ~= nil end
function Organizer.busy() return active ~= nil end
function Organizer.state() return active and active.phase or "idle" end
function Organizer.step(snap, allowed)
  if not options.get("MCAutoOrganize") then
    return false
  end
  local id = kit(snap.character)
  if owner ~= snap.character then
    Organizer.reset()
    owner = snap.character
    -- The configured behavior is once per kit per session. Retry only
    -- incomplete work after respawn; keep confirmed kits untouched.
    table.clear(retryAt)
    table.clear(attempts)
  end
  if active then
    if active.character ~= snap.character or active.kit ~= id or active.selection ~= snap.selection or inventory.manual() then
      Organizer.reset()
      return false
    end
    inventory.step(snap)
    if snap.now >= active.deadline then
      fail(snap, "Organização não confirmada")
      return false
    end
    if active.phase == "close" then
      if inventory.close() then
        used[id], retryAt[id], attempts[id] = true, nil, nil
        active = nil
        supplies.rebase(snap)
        return false
      end
      return true
    end
    local preset = layouts.kits[id]
    if preset.offhand and snap.character:GetAttribute("OffhandItem") ~= string.lower(preset.offhand) then
      if active.offhandRequested then
        if not inventory.pending() then
          fail(snap, "Segunda mão não confirmada")
          return false
        end
      else
        local _, operation = inventory.offhand(snap, preset.offhand)
        active.offhandRequested = operation ~= nil
      end
      return true
    end
    if inventory.pending() then
      return true
    end
    active.phase = "arrange"
    if not inventory.open(snap) then
      return true
    end
    local slots = inventory.slots()
    local order = slots and plan(snap, preset, slots)
    if not order then
      fail(snap, "Inventário mudou durante a organização")
      return false
    end
    if inventory.arrange(snap, order) then
      active.phase = "close"
      active.deadline = snap.now + 3
    end
    return true
  end
  local preset = layouts.kits[id]
  if not preset or used[id] or snap.now < (retryAt[id] or 0) or not allowed or inventory.manual() then
    candidate = nil
    return false
  end
  local slots = inventory.slots()
  if not slots or not stable(snap, id, slots) or not plan(snap, preset, slots) then
    return false
  end
  active = { character = snap.character, kit = id, selection = snap.selection, phase = "offhand", deadline = snap.now + 6 }
  candidate = nil
  return true
end
Organizer.__contract = {
  provides = { "setup", "teardown", "reset", "available", "busy", "state", "step" },
  requires = { Inventory = "mcpinventory", Supplies = "mcpsupplies", Options = "options", Utils = "utils", Layouts = "mcplayouts", Lifetime = "lifetime" },
  requiresMethods = {
    Inventory = { "slots", "manual", "open", "close", "arrange", "offhand", "pending", "step" },
    Supplies = { "rebase" },
    Options = { "get", "observe" },
    Utils = { "recordError" },
    Lifetime = { "scope" },
  },
  requiresData = { Layouts = { "value" } },
}
return Organizer
