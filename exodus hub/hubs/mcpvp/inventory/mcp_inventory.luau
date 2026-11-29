-- [[ mcpinventory ]]
--!optimize 2
local Inventory = {}
local utils, bridge, cachedFn, values, lease, pending
local retryAt, nextToggle = 0, 0
local controller
local armorPending, armorRetry = nil, 0
local nextControllerScan = 0
local dispatching = false
local selectionSerial, selectionCharacter, selectionTool = 0, nil, nil
function Inventory.setup(deps)
  utils, bridge = deps.Utils, deps.Bridge
  controller, nextControllerScan = nil, 0
  return true
end
local function owned(tool)
  local player = utils.getLocalPlayer()
  return typeof(tool) == "Instance"
    and tool:IsA("Tool")
    and (tool.Parent == player.Character or tool.Parent == player:FindFirstChild("Backpack"))
    and (tonumber(tool:GetAttribute("Count")) or 1) > 0
end
function Inventory.slots()
  local fn = bridge.get("refresh")
  if fn ~= cachedFn then
    cachedFn, values = fn, nil
  end
  if values then
    return values
  end
  local upvalues = bridge.upvalues(fn)
  if not upvalues then
    return nil
  end
  for _, value in pairs(upvalues) do
    if type(value) ~= "table" or getmetatable(value) ~= nil then
      continue
    end
    local valid, count = true, 0
    for slot, tool in pairs(value) do
      if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > 36 or typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
        valid = false
        break
      end
      count += 1
    end
    if valid and count > 0 then
      values = value
      return value
    end
  end
  return nil
end
function Inventory.find(kind, first, last)
  local slots = Inventory.slots()
  if slots then
    for slot = first or 1, last or 36 do
      local tool = slots[slot]
      if owned(tool) and tool:GetAttribute("ClassItem") == kind then
        return tool, slot
      end
    end
  end
  return nil
end
local function selected(snap, tool)
  selectionSerial += 1
  selectionCharacter, selectionTool = snap.character, tool
  return true
end
function Inventory.selection()
  local consumed = pending and pending.hand and (not owned(pending.tool) or (tonumber(pending.tool:GetAttribute("Count")) or 0) < pending.count)
  return selectionSerial, selectionCharacter, selectionTool, consumed == true
end
function Inventory.select(snap, slot)
  if Inventory.manual() then
    return false
  end
  local slots, select = Inventory.slots(), bridge.get("select")
  local tool = slots and slots[slot]
  if not owned(tool) or slot < 1 or slot > 9 then
    return false
  end
  if snap.character:FindFirstChildOfClass("Tool") == tool then
    return true
  end
  if select then
    pcall(select, slot)
  end
  snap.tool = snap.character:FindFirstChildOfClass("Tool")
  if snap.tool == tool then
    return selected(snap, tool)
  end
  -- EquipTool is a fallback only for an item already proved to be in the hotbar.
  if slots[slot] ~= tool or not owned(tool) then
    return false
  end
  pcall(snap.humanoid.EquipTool, snap.humanoid, tool)
  snap.tool = snap.character:FindFirstChildOfClass("Tool")
  if snap.tool == tool then
    return selected(snap, tool)
  end
  return false
end
local function visible()
  local gui = utils.getLocalPlayer():FindFirstChildOfClass("PlayerGui")
  local hud = gui and gui:FindFirstChild("VoxelPackHUD")
  local panel = hud and hud:FindFirstChild("Inventory", true)
  if not panel or not panel:IsA("GuiObject") or panel.AbsoluteSize.X <= 0 or panel.AbsoluteSize.Y <= 0 then
    return false
  end
  local ancestor = panel
  while ancestor and ancestor ~= gui do
    if ancestor:IsA("GuiObject") and not ancestor.Visible or ancestor:IsA("ScreenGui") and not ancestor.Enabled then
      return false
    end
    ancestor = ancestor.Parent
  end
  return ancestor == gui
end
function Inventory.manual() return visible() and (not lease or not lease.owned) or utils.getLocalPlayer():GetAttribute("MenuOpen") == true and not lease end
function Inventory.isDispatching() return dispatching end
function Inventory.release()
  -- Relinquish ownership without closing the player's inventory or restoring a tool.
  lease = nil
  if pending then
    pending.hand = false
  end
end
local function setOpen(value)
  if not controller and os.clock() >= nextControllerScan then
    nextControllerScan = os.clock() + 0.5
    local source = game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput")
    local ok, loaded = pcall(function() return source and require(source) end)
    controller = ok and type(loaded) == "table" and loaded or nil
  end
  local function matches() return visible() == value and (utils.getLocalPlayer():GetAttribute("MenuOpen") == true) == value end
  if matches() then
    return true
  end
  local fn = bridge.get("open")
  if fn then
    pcall(fn, value)
  end
  if matches() then
    return true
  end
  -- Use the real inventory binding when direct access is unavailable.
  if controller and type(controller.BeginTouch) == "function" and type(controller.EndTouch) == "function" and os.clock() >= nextToggle then
    nextToggle = os.clock() + 0.2
    dispatching = true
    pcall(function()
      if controller.BeginTouch("Inventory") then
        controller.EndTouch("Inventory")
      end
    end)
    dispatching = false
  end
  return matches()
end
function Inventory.open(snap)
  if Inventory.manual() then
    return false
  end
  if lease and lease.character ~= snap.character then
    Inventory.reset()
  end
  if snap.now < retryAt or not visible() and snap.player:GetAttribute("MenuOpen") then
    return false
  end
  if not lease then
    lease = { character = snap.character, owned = not visible(), frames = 0, deadline = snap.now + 3 }
  end
  lease.closeRequested = nil
  if not visible() then
    lease.frames, lease.visibleAt = 0, nil
    setOpen(true)
  end
  return visible() and snap.player:GetAttribute("MenuOpen") == true and lease.frames >= 2 and lease.visibleAt ~= nil and snap.now - lease.visibleAt >= 0.12
end
function Inventory.present()
  if lease and visible() then
    lease.frames += 1
    lease.visibleAt = lease.visibleAt or os.clock()
  end
end
function Inventory.close(force)
  if not lease then
    return true
  end
  if lease.owned then
    if not force and lease.visibleAt and os.clock() - lease.visibleAt < 0.3 then
      lease.closeRequested = true
      return false
    end
    if not setOpen(false) then
      lease.closeRequested = true
      return false
    end
  end
  lease = nil
  return true
end
function Inventory.move(snap, tool, from, to)
  local slots = Inventory.slots()
  if not slots or not owned(tool) or slots[from] ~= tool or to < 1 or to > 9 or owned(slots[to]) or not Inventory.open(snap) then
    return false
  end
  local previous = slots[to]
  slots[from], slots[to] = previous, tool
  if not pcall(cachedFn) then
    slots[from], slots[to] = tool, previous
    return false
  end
  local observed = Inventory.slots()
  return observed ~= nil and observed[to] == tool and observed[from] == previous
end
local function restoreHand(snap, operation)
  if not operation.hand or not operation.previous or snap.tool and snap.tool ~= operation.tool then
    return true
  end
  local slots = Inventory.slots()
  for slot = 1, 9 do
    if slots and slots[slot] == operation.previous then
      return Inventory.select(snap, slot)
    end
  end
  return not owned(operation.previous)
end
function Inventory.step(snap)
  if lease then
    if lease.character ~= snap.character or snap.now >= lease.deadline then
      Inventory.close(true)
      retryAt = snap.now + 1
    elseif lease.closeRequested then
      Inventory.close()
    end
  end
  if not pending then
    return
  end
  if pending.character ~= snap.character then
    pending = nil
    return
  end
  local consumed = not owned(pending.tool) or (tonumber(pending.tool:GetAttribute("Count")) or 0) < pending.count
  local popped = snap.character:GetAttribute("TotemPoppedAt")
  local confirmed = consumed and (snap.character:GetAttribute("OffhandItem") == "totem" or popped ~= nil and popped ~= pending.pop)
    or pending.done and pending.accepted and snap.character:GetAttribute("OffhandItem") == "totem"
  pending.confirmed = pending.confirmed or confirmed
  if pending.done and (pending.confirmed or not pending.accepted) then
    confirmed = pending.confirmed
    pending.restoreAt = pending.restoreAt or snap.now
    if restoreHand(snap, pending) then
      pending, retryAt = nil, confirmed and 0 or snap.now + 1
    elseif snap.now - pending.restoreAt >= 3 then
      utils.recordError("mcpvp.totem.restore", "Item anterior não confirmado")
      pending, retryAt = nil, snap.now + 1
    end
  elseif snap.now - pending.at >= 3 then
    -- A timeout is a failed/unknown result, not a successful offhand equip.
    pending.expired = true
    if restoreHand(snap, pending) then
      pending.hand = false
      Inventory.close(true)
    end
    -- Never issue a second RPC while the first is still outstanding.
    if pending.done and not pending.hand then
      pending, retryAt = nil, snap.now + 1
    end
  end
end
function Inventory.chestplate()
  local best, rank = nil, -1
  local materials = { "leather", "gold", "chain", "iron", "diamond", "netherite" }
  local slots = Inventory.slots() or {}
  for slot = 1, 36 do
    local tool = slots[slot]
    if
      owned(tool)
      and tool:GetAttribute("ArmorSlot") == "Chest"
      and tool.Name ~= "Elytra"
      and tool:GetAttribute("ClassItem") ~= "Elytra"
      and tool:GetAttribute("ArmorMaterial") ~= "Elytra"
    then
      local score = 0
      local name = string.lower(tostring(tool:GetAttribute("ArmorMaterial") or tool.Name))
      for index, material in ipairs(materials) do
        if string.find(name, material, 1, true) then
          score = index
        end
      end
      if score > rank then
        best, rank = tool, score
      end
    end
  end
  return best
end
function Inventory.cancelChest()
  if armorPending then
    armorPending.cancelled = true
  end
end
function Inventory.equipChest(snap)
  local chest = snap.character:GetAttribute("ArmorChest")
  local wearing = chest ~= nil and chest ~= 0 and chest ~= "" and chest ~= "Elytra"
  if armorPending then
    local operation = armorPending
    if not operation.done then
      return nil
    end
    local tier = tonumber(operation.tool:GetAttribute("ArmorTier"))
    local matches = wearing and chest ~= operation.chest and (not tier or tonumber(chest) == tier)
    if operation.character == snap.character and operation.accepted and matches then
      armorPending = nil
      return true
    end
    if snap.now - operation.at < 3 and operation.accepted then
      return nil
    end
    armorPending, armorRetry = nil, snap.now + 1
    return false
  end
  if wearing then
    return true
  end
  if Inventory.manual() or pending or snap.now < armorRetry then
    return false
  end
  local tool = Inventory.chestplate()
  local folder = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
  local remote = folder and folder:FindFirstChild("InventoryAction")
  if not tool or not remote then
    return false
  end
  local operation = { character = snap.character, tool = tool, at = snap.now, chest = chest, hand = snap.tool }
  armorPending = operation
  task.spawn(function()
    if
      operation.cancelled
      or utils.getLocalPlayer().Character ~= operation.character
      or Inventory.manual()
      or not owned(tool)
      or operation.character:GetAttribute("ArmorChest") ~= operation.chest
      or operation.character:FindFirstChildOfClass("Tool") ~= operation.hand
    then
      operation.done, operation.accepted = true, false
      return
    end
    local ok, result = pcall(remote.InvokeServer, remote, "EquipArmor", tool)
    operation.done, operation.accepted = true, ok and result ~= nil and result ~= false
    if operation.accepted and cachedFn then
      pcall(cachedFn)
    end
  end)
  return nil
end
function Inventory.totem(snap)
  if armorPending and not armorPending.done then
    return false
  end
  Inventory.step(snap)
  if pending then
    if pending.expired then
      return nil
    end
    return false
  end
  if snap.character:GetAttribute("OffhandItem") == "totem" then
    return true
  end
  if snap.now < retryAt then
    return false
  end
  local tool, slot = Inventory.find("Totem")
  if not tool then
    return false
  end
  local folder = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
  local remote = folder and folder:FindFirstChild("InventoryAction")
  if not remote then
    return false
  end
  local previous = snap.tool
  if slot <= 9 then
    if not Inventory.select(snap, slot) then
      return false
    end
  elseif not Inventory.open(snap) then
    return false
  end
  local operation = {
    tool = tool,
    character = snap.character,
    count = tonumber(tool:GetAttribute("Count")) or 1,
    pop = snap.character:GetAttribute("TotemPoppedAt"),
    hand = slot <= 9,
    previous = previous,
    at = snap.now,
  }
  pending = operation
  task.spawn(function()
    -- Never send a reserve transfer if the inventory closed before dispatch.
    if utils.getLocalPlayer().Character ~= operation.character or not operation.hand and not visible() then
      operation.done, operation.accepted = true, false
      return
    end
    local ok, result = pcall(remote.InvokeServer, remote, "EquipOffhand", tool)
    operation.done, operation.accepted = true, ok and result ~= nil and result ~= false
    if operation.accepted and utils.getLocalPlayer().Character == operation.character and cachedFn then
      pcall(cachedFn)
    end
  end)
  return false
end
function Inventory.busy() return lease ~= nil or pending ~= nil and (pending.hand or not pending.expired) end
function Inventory.reset()
  Inventory.close(true)
  if pending and pending.character ~= utils.getLocalPlayer().Character then
    pending = nil
  end
  retryAt = 0
end
function Inventory.teardown()
  Inventory.reset()
  cachedFn, values = nil, nil
end
function Inventory.state()
  if pending then
    return "offhand"
  end
  if not lease then
    return "idle"
  end
  if lease.closeRequested then
    return "closing"
  end
  return lease.visibleAt and "ready" or "opening"
end
Inventory.__contract = {
  provides = {
    "state",
    "setup",
    "manual",
    "isDispatching",
    "release",
    "slots",
    "find",
    "select",
    "selection",
    "open",
    "present",
    "close",
    "move",
    "step",
    "totem",
    "chestplate",
    "equipChest",
    "cancelChest",
    "busy",
    "reset",
    "teardown",
  },
  requires = { Utils = "utils", Bridge = "mcpbridge" },
  requiresMethods = { Utils = { "getLocalPlayer", "recordError" }, Bridge = { "get", "upvalues" } },
}
return Inventory
