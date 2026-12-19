-- [[ block_break ]]
--!optimize 2

-- state
local BlockBreak = {}
local native, client, inventory, itemUse, utils
local action

-- setup
function BlockBreak.setup(api, context)
  native = api.import("games/mcpvp/native/native")
  client = api.import("games/mcpvp/native/native_functions")
  inventory = api.import("games/mcpvp/inventory/inventory")
  itemUse = api.import("games/mcpvp/inventory/item_use")
  utils = context.utils
  return true
end
function BlockBreak.busy()
  return action ~= nil
end
function BlockBreak.state()
  return action and action.phase or "idle"
end
function BlockBreak.reset(manual)
  local current = action
  action = nil
  itemUse.cancel(current, not manual and native.snapshot() or nil, "reset")
end

-- request
function BlockBreak.request(snap)
  if action or inventory.manual() or native.blocked(snap) then
    return false
  end
  local tool = native.find(snap, "pickaxe", true)
  local selectBlock = client.get("blockTarget")
  local head = snap.character:FindFirstChild("Head")
  local remotes = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
  local remote = remotes and remotes:FindFirstChild("BlockBreak")
  if not tool or not head or not selectBlock or not remote then
    utils.recordError("mcpvp.mining", "Picareta na barra rápida ou API de quebra indisponível")
    return false
  end
  local block, point = selectBlock(snap.character, head)
  if not block or typeof(point) ~= "Vector3" then
    return false
  end
  action = itemUse.create(snap, "mining", tool, { block = block, point = point, position = block.Position, remote = remote, selectBlock = selectBlock })
  return true
end
function BlockBreak.feedback(kind, position)
  if action and action.requestAt and kind == "Break" and typeof(position) == "Vector3" and (position - action.position).Magnitude <= 0.25 then
    action.broken = true
  end
end

-- step
function BlockBreak.step(snap)
  local current = action
  if not current then
    return false
  end
  if current.character ~= snap.character or current.selection ~= snap.selection or inventory.manual() then
    action = nil
    itemUse.cancel(current, snap, "manual_override")
    return true
  end
  local function finish(success, reason)
    if current.requestAt then
      itemUse.resolveAction(current, snap, success, reason)
    else
      itemUse.cancelAction(current, snap.now, reason)
    end
    if itemUse.restore(current, snap) then
      action = nil
    end
    return true
  end
  if current.phase == "restore" then
    if itemUse.restore(current, snap) then
      action = nil
    end
    return true
  end
  if current.requestAt and (current.broken or not current.block.Parent) then
    return finish(true, "block_broken")
  end
  if current.requestAt and snap.now >= current.deadline or not current.requestAt and snap.now >= current.equipDeadline then
    return finish(false, "mining_timeout")
  end
  if native.blocked(snap) or not inventory.close() then
    return true
  end
  local head = snap.character:FindFirstChild("Head")
  local block, point
  if head then
    block, point = current.selectBlock(snap.character, head)
  end
  if block ~= current.block or not current.remote.Parent then
    return finish(false, "block_changed")
  end
  if not native.equip(snap, current.tool) then
    return true
  end
  if not current.requestAt then
    if not itemUse.submitAction(current, snap, 5) then
      return finish(false, "submission_failed")
    end
    current.phase = "mine"
  end
  if snap.now >= (current.nextHit or 0) then
    current.nextHit = snap.now + 0.16
    snap.character:SetAttribute("LocalAttackSwing", snap.now)
    current.remote:FireServer(current.block, point or current.point)
  end
  return true
end

-- module
return BlockBreak
