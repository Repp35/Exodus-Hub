-- [[ mcpmining ]]
--!optimize 2
local Mining = {}
local native, bridge, inventory, actions, cycle, utils
local action
function Mining.setup(deps)
  native, bridge, inventory, actions, cycle, utils = deps.Native, deps.Bridge, deps.Inventory, deps.Actions, deps.Cycle, deps.Utils
  return true
end
function Mining.busy() return action ~= nil end
function Mining.state() return action and action.phase or "idle" end
function Mining.reset(manual)
  local current = action
  action = nil
  cycle.cancel(current, not manual and native.snapshot() or nil, "reset")
end
function Mining.request(snap)
  if action or inventory.manual() or native.blocked(snap) then
    return false
  end
  local tool = native.find(snap, "pickaxe", true)
  local selectBlock = bridge.get("blockTarget")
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
  action = cycle.create(snap, "mining", tool, { block = block, point = point, position = block.Position, remote = remote, selectBlock = selectBlock })
  return true
end
function Mining.feedback(kind, position)
  if action and action.requestAt and kind == "Break" and typeof(position) == "Vector3" and (position - action.position).Magnitude <= 0.25 then
    action.broken = true
  end
end
function Mining.step(snap)
  local current = action
  if not current then
    return false
  end
  if current.character ~= snap.character or current.selection ~= snap.selection or inventory.manual() then
    action = nil
    cycle.cancel(current, snap, "manual_override")
    return true
  end
  local function finish(success, reason)
    if current.requestAt then
      actions.resolve(current, snap, success, reason)
    else
      actions.cancel(current, snap.now, reason)
    end
    if cycle.restore(current, snap) then
      action = nil
    end
    return true
  end
  if current.phase == "restore" then
    if cycle.restore(current, snap) then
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
  -- Never continue through the first block into a second one.
  if block ~= current.block or not current.remote.Parent then
    return finish(false, "block_changed")
  end
  if not native.equip(snap, current.tool) then
    return true
  end
  if not current.requestAt then
    if not actions.submit(current, snap, 5) then
      return finish(false, "submission_failed")
    end
    current.phase = "mine"
  end
  if snap.now >= (current.nextHit or 0) then
    current.nextHit = snap.now + 0.16 -- native client limit is 6.5 hits per second
    snap.character:SetAttribute("LocalAttackSwing", snap.now)
    current.remote:FireServer(current.block, point or current.point)
  end
  return true
end
Mining.__contract = {
  provides = { "setup", "busy", "state", "reset", "request", "feedback", "step" },
  requires = { Native = "mcpnative", Bridge = "mcpbridge", Inventory = "mcpinventory", Actions = "mcpaction", Cycle = "mcpitemcycle", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "blocked", "find", "equip" },
    Bridge = { "get" },
    Inventory = { "manual", "close" },
    Actions = { "submit", "resolve", "cancel" },
    Cycle = { "create", "restore", "cancel" },
    Utils = { "recordError" },
  },
}
return Mining
