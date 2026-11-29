-- [[ mcpelytra ]]
--!optimize 2
-- Exclusive, explicitly started flight combo. Native acknowledgements drive transitions.
local Elytra = {}
local native, geometry, target, inventory, mace, units, utils, players
local combo
local TICK = 0.05
local function stage(snap, name, timeout)
  combo.phase, combo.at, combo.deadline = name, snap.now, snap.now + timeout
end
local function chest(snap) return snap.character:GetAttribute("ArmorChest") end
local function wearing(snap, wings)
  local value = chest(snap)
  if wings then
    return value == "Elytra"
  end
  return value ~= "Elytra" and (tonumber(value) or 0) > 0
end
local function localGlide(snap) return snap.player:GetAttribute("LocalGliding") == true end
local function gliding(snap) return localGlide(snap) and snap.character:GetAttribute("Gliding") == true end
local function grounded(snap) return geometry.grounded(snap) end
local function candidate(snap, player, character)
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local human = character and character:FindFirstChildOfClass("Humanoid")
  if not player or player == snap.player or player.Parent ~= players or player.Character ~= character
    or not root or not human or human.Health <= 0 or character:FindFirstChildOfClass("ForceField")
    or not geometry.allowed(character) or units.distance(root.Position, snap.root.Position) > 64 then
    return nil
  end
  return { player = player, character = character, root = root, humanoid = human, distance = units.distance(root.Position, snap.root.Position) }
end
local function acquire(snap, visibleOnly)
  local best, rank
  for _, player in ipairs(players:GetPlayers()) do
    local value = candidate(snap, player, player.Character)
    if value then
      local point, visible = snap.camera:WorldToViewportPoint(value.root.Position)
      if not visibleOnly or visible and point.Z > 0 then
        local score = value.distance
        if visibleOnly then
          local delta = value.root.Position - snap.camera.CFrame.Position
          score += (1 - snap.camera.CFrame.LookVector:Dot(delta.Unit)) * 25
        end
        if not rank or score < rank then
          best, rank = value, score
        end
      end
    end
  end
  return best
end
local function foe(snap)
  if not combo.foe then
    return nil
  end
  return candidate(snap, combo.foe.player, combo.foe.character)
end
local function findMace(snap)
  local slots = inventory.slots() or {}
  local fallback
  for slot = 1, 9 do
    local tool = slots[slot]
    if tool and tool.Parent and geometry.stats(tool).type == "mace" and geometry.maceKind(tool) ~= "breach" then
      if geometry.maceKind(tool) == "wind" then
        return tool
      end
      fallback = fallback or tool
    end
  end
  return fallback
end
local function swapTool(snap, wings)
  return native.find(snap, wings and "SwapElytra" or "SwapChestplate", true)
end
local function up(snap)
  local flat = combo.heading
  return Vector3.new(flat.X * 0.087, 0.996, flat.Z * 0.087).Unit
end
local function approach(snap, value)
  local velocity = value.root.AssemblyLinearVelocity
  local distance = units.distance(snap.root.Position, value.root.Position)
  local lead = math.clamp(distance / 50, TICK, 0.2)
  local destination = value.root.Position + velocity * lead + units.offset(0, 1.2, 0)
  local delta = destination - snap.eye
  if delta.Magnitude > 0.01 then
    combo.direction = delta.Unit
  end
end
local function releaseView(snap, restore)
  local c = combo
  if not c then
    return
  end
  if snap and snap.character == c.character and snap.camera == c.camera then
    if restore and c.original then
      snap.camera.CFrame = CFrame.new(snap.camera.CFrame.Position) * c.original
    end
    if c.written and snap.player:GetAttribute("FrontCameraAimDirection") == c.written then
      snap.player:SetAttribute("FrontCameraAimDirection", c.originalDirection)
    end
    if c.writtenFrame and snap.player:GetAttribute("FrontCameraAimCFrame") == c.writtenFrame then
      snap.player:SetAttribute("FrontCameraAimCFrame", c.originalFrame)
    end
  end
end
local function finish(snap, reason)
  if not combo then
    return
  end
  releaseView(snap, true)
  combo.direction, combo.pending = nil, nil
  if reason then
    utils.recordError("mcpvp.elytra", reason)
  end
  stage(snap, "restore", 3)
end
local function equipped(snap, tool)
  if not tool or not tool.Parent then
    return false
  end
  if snap.character:FindFirstChildOfClass("Tool") ~= tool then
    native.equip(snap, tool)
    return false
  end
  return true
end
local function use(snap, kind, tool, direction, nextPhase, wings)
  if not equipped(snap, tool) or native.blocked(snap) then
    return
  end
  local operation = {
    character = snap.character, tool = tool, kind = kind, nextPhase = nextPhase, wings = wings,
    before = chest(snap), serial = snap.character:GetAttribute("RocketBoostSerial"),
  }
  if native.beginUse(snap, operation, direction) then
    combo.pending = operation
    stage(snap, kind .. "_confirm", 3)
  end
end
local function armor(snap, wings, nextPhase)
  if wearing(snap, wings) then
    if wings or not localGlide(snap) and snap.character:GetAttribute("Gliding") ~= true then
      stage(snap, nextPhase, 3)
    end
    return
  end
  local tool = swapTool(snap, wings)
  if tool then
    use(snap, "armor", tool, combo.direction or snap.camera.CFrame.LookVector, nextPhase, wings)
  elseif not wings and inventory.chestplate() then
    if inventory.equipChest(snap) == true and wearing(snap, false) then
      stage(snap, nextPhase, 3)
    end
  end
end
local function glide(snap, nextPhase)
  if not wearing(snap, true) then
    finish(snap, "Elytra desequipada durante abertura")
    return
  end
  if gliding(snap) then
    stage(snap, nextPhase, 3)
    return
  end
  if localGlide(snap) then
    return
  end
  -- Ground takeoff and a separate airborne jump edge. Do not assume the jump worked.
  if snap.now >= (combo.nextJump or 0) then
    if native.jump(snap) then
      combo.nextJump = snap.now + (grounded(snap) and 3 or 2) * TICK
    end
  end
end
local function rocket(snap, nextPhase)
  if not gliding(snap) then
    return
  end
  local tool = native.find(snap, "FireworkRocket", true)
  if not tool then
    finish(snap, "Sem foguetes na barra rápida")
    return
  end
  use(snap, "rocket", tool, combo.direction, nextPhase)
end
function Elytra.setup(deps)
  native, geometry, target, inventory, mace, units, utils = deps.Native, deps.Geometry, deps.Target, deps.Inventory, deps.Mace, deps.Units, deps.Utils
  players = game:GetService("Players")
  return true
end
function Elytra.busy() return combo ~= nil end
function Elytra.state() return combo and combo.phase or "idle" end
function Elytra.reset()
  local snap = native.snapshot()
  releaseView(snap, true)
  combo = nil
end
function Elytra.stop(snap)
  if not combo then
    return false
  end
  combo.cancelled = true
  if not combo.pending and not native.attackPending(snap) and combo.phase ~= "restore" then
    finish(snap)
  end
  return true
end
function Elytra.start(snap)
  if combo or inventory.manual() or native.blocked(snap) or native.attackPending(snap) then
    return false
  end
  if not findMace(snap) or not native.find(snap, "FireworkRocket", true)
    or not wearing(snap, true) and not swapTool(snap, true) then
    return false
  end
  local look = snap.camera.CFrame.LookVector * Vector3.new(1, 0, 1)
  local heading = look.Magnitude > 0.001 and look.Unit or Vector3.new(0, 0, -1)
  local current = target.current(snap)
  combo = {
    character = snap.character, selection = snap.selection, previous = snap.tool,
    camera = snap.camera, original = snap.camera.CFrame.Rotation,
    originalDirection = snap.player:GetAttribute("FrontCameraAimDirection"),
    originalFrame = snap.player:GetAttribute("FrontCameraAimCFrame"),
    heading = heading, foe = current and candidate(snap, current.player, current.character) or acquire(snap, true),
    originY = snap.root.Position.Y,
  }
  combo.direction = up(snap)
  stage(snap, "equip_elytra", 3)
  return true
end
function Elytra.step(snap)
  local c = combo
  if not c then
    return
  end
  if c.character ~= snap.character or c.camera ~= snap.camera or c.selection ~= snap.selection or inventory.manual() then
    releaseView(snap, false)
    combo = nil
    return
  end
  if c.phase == "restore" then
    if not native.attackPending(snap) and not native.blocked(snap) and native.restore(snap, c.previous, true, c.selection) then
      combo = nil
    elseif snap.now >= c.deadline then
      utils.recordError("mcpvp.elytra.restore", "Item anterior não confirmado")
      combo = nil
    end
    return
  end
  if c.pending then
    local op = c.pending
    local accepted
    if op.kind == "armor" then
      accepted = chest(snap) ~= op.before and wearing(snap, op.wings)
        and (op.wings or not localGlide(snap) and snap.character:GetAttribute("Gliding") ~= true)
    else
      local serial = snap.character:GetAttribute("RocketBoostSerial")
      local ticks = tonumber(snap.character:GetAttribute("RocketBoostTicks")) or 0
      accepted = serial ~= nil and serial ~= op.serial and ticks > 0
      if accepted then
        c.boostUntil = snap.now + math.min(40, ticks) * TICK
      end
    end
    if accepted then
      c.pending = nil
      if c.cancelled then
        finish(snap)
      else
        stage(snap, op.nextPhase, 3)
      end
    elseif snap.now >= c.deadline then
      finish(snap, op.kind .. ": sem confirmação")
    end
    return
  end
  if c.cancelled then
    if not native.attackPending(snap) then
      finish(snap)
    end
    return
  end
  if snap.now >= c.deadline then
    finish(snap, c.phase .. ": prazo excedido")
    return
  end
  local value = foe(snap)
  if c.foe and not value then
    finish(snap, "Alvo indisponível")
    return
  end
  if c.phase == "equip_elytra" then
    c.direction = up(snap)
    armor(snap, true, "glide_up")
  elseif c.phase == "glide_up" then
    c.direction = up(snap)
    glide(snap, "rocket_up")
  elseif c.phase == "rocket_up" then
    c.direction = up(snap)
    c.originY = snap.root.Position.Y
    rocket(snap, "climb")
  elseif c.phase == "climb" then
    c.direction = up(snap)
    local gained = units.toBlocks(snap.root.Position.Y - c.originY)
    local height = value and units.toBlocks(snap.root.Position.Y - value.root.Position.Y) or gained
    if snap.now - c.at >= 5 * TICK and height >= 10 then
      stage(snap, "top_chest", 3)
    elseif snap.now >= (c.boostUntil or c.at + 1) and gained < 3 then
      finish(snap, "Impulso sem subida confirmada")
    end
  elseif c.phase == "top_chest" then
    armor(snap, false, "aim_target")
  elseif c.phase == "aim_target" then
    c.foe = value or acquire(snap, false)
    value = foe(snap)
    if not value then
      finish(snap, "Nenhum alvo próximo")
      return
    end
    approach(snap, value)
    stage(snap, "equip_dive", 3)
  elseif c.phase == "equip_dive" then
    approach(snap, value)
    armor(snap, true, "glide_dive")
  elseif c.phase == "glide_dive" then
    approach(snap, value)
    glide(snap, "rocket_dive")
  elseif c.phase == "rocket_dive" then
    approach(snap, value)
    -- An existing boost continues counting down even during the armor swap.
    if c.boostUntil and c.boostUntil - snap.now >= 4 * TICK then
      stage(snap, "dive", 3)
    else
      rocket(snap, "dive")
    end
  elseif c.phase == "dive" then
    approach(snap, value)
    local gap = units.toBlocks(snap.root.Position - value.root.Position)
    local horizontal = (gap * Vector3.new(1, 0, 1)).Magnitude
    local downward = math.max(0, -units.toBlocks(snap.root.AssemblyLinearVelocity.Y))
    local ping = 0.1
    local ok, measured = pcall(snap.player.GetNetworkPing, snap.player)
    if ok and type(measured) == "number" then
      ping = math.clamp(measured * 2, 0.05, 0.3)
    end
    local lead = math.clamp(3 + downward * (ping + 2 * TICK), 6, 14)
    if gap.Y <= lead and horizontal <= 6 then
      stage(snap, "fall_chest", 3)
    elseif gap.Y <= 1 or grounded(snap) then
      finish(snap, "Janela de queda perdida")
    end
  elseif c.phase == "fall_chest" then
    approach(snap, value)
    armor(snap, false, "equip_mace")
  elseif c.phase == "equip_mace" then
    approach(snap, value)
    local tool = findMace(snap)
    if not tool then
      finish(snap, "Mace indisponível")
    elseif equipped(snap, tool) then
      stage(snap, "fall", 2)
    end
  elseif c.phase == "fall" then
    approach(snap, value)
    Elytra.strike(snap)
    if c.phase == "fall" and grounded(snap) then
      finish(snap, "Pousou sem acerto")
    end
  elseif c.phase == "hit_confirm" then
    if c.hit ~= nil then
      if c.hit then
        stage(snap, "rebound", 2)
      else
        finish(snap, "Ataque rejeitado")
      end
    elseif not native.attackPending(snap) then
      finish(snap, "Ataque sem confirmação")
    end
  elseif c.phase == "rebound" then
    if snap.root.AssemblyLinearVelocity.Y > 0 and units.toBlocks(snap.root.Position.Y - c.hitY) >= 1.5 then
      c.hit = nil
      c.direction = up(snap)
      c.nextJump = nil
      stage(snap, "equip_elytra", 3)
    elseif grounded(snap) then
      finish(snap, "Sem novo impulso após o acerto")
    end
  end
end
function Elytra.strike(snap)
  local c = combo
  if not c or c.phase ~= "fall" or c.cancelled or not geometry.maceReady(snap) or native.attackPending(snap) then
    return
  end
  local value = foe(snap)
  if not value then
    return
  end
  c.hitY, c.hit = snap.root.Position.Y, nil
  stage(snap, "hit_confirm", 1.5)
  local direction = mace.trySmash(snap, value)
  if direction then
    c.direction = direction
  else
    c.phase, c.deadline = "fall", c.at + 2
  end
end
function Elytra.confirmHit(snap, blocked)
  if combo and snap and combo.character == snap.character and combo.phase == "hit_confirm" then
    combo.hit = not blocked
    return true
  end
  return false
end
function Elytra.render(snap)
  local c = combo
  if not c then
    return false
  end
  if c.cancelled or c.character ~= snap.character or c.camera ~= snap.camera or not c.direction then
    return true
  end
  local frame = CFrame.lookAt(snap.camera.CFrame.Position, snap.camera.CFrame.Position + c.direction)
  snap.camera.CFrame = frame
  c.written, c.writtenFrame = c.direction, frame
  snap.player:SetAttribute("FrontCameraAimDirection", c.written)
  snap.player:SetAttribute("FrontCameraAimCFrame", c.writtenFrame)
  return true
end
Elytra.__contract = {
  provides = { "setup", "start", "stop", "reset", "busy", "state", "step", "strike", "confirmHit", "render" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Target = "mcptarget", Inventory = "mcpinventory", Mace = "mcpmace", Units = "mcpunits", Utils = "utils" },
  requiresMethods = {
    Native = { "snapshot", "blocked", "attackPending", "find", "equip", "beginUse", "jump", "restore" },
    Geometry = { "stats", "maceKind", "grounded", "allowed", "maceReady" },
    Target = { "current" },
    Inventory = { "manual", "slots", "chestplate", "equipChest" },
    Mace = { "trySmash" },
    Units = { "distance", "toBlocks", "offset" },
    Utils = { "recordError" },
  },
}
return Elytra
