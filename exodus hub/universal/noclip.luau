-- [[ noclip ]]
--!optimize 2

local Noclip = {}
local controller, rootScope, physicsScope, bindingScope
local api, Runtime, player, character
local owners, parts = {}, {}

local function restorePart(part)
  local entry = parts[part]
  if not entry then
    return
  end
  parts[part] = nil
  entry.scope.destroy()
  if part.Parent then
    pcall(function()
      part.CanCollide = entry.original
    end)
  end
end
local function restoreCharacter()
  if bindingScope then
    bindingScope.destroy()
    bindingScope = nil
  end
  character = nil
  for part in pairs(parts) do
    restorePart(part)
  end
end
local function enforce(part, entry)
  if parts[part] ~= entry or not character or not part:IsDescendantOf(character) then
    return
  end
  if part.CanCollide then
    part.CanCollide = false
  end
end
local function watchPart(part)
  if not part:IsA("BasePart") or parts[part] then
    return
  end
  local entry = { original = part.CanCollide, scope = bindingScope.child() }
  parts[part] = entry
  entry.scope.connect(part:GetPropertyChangedSignal("CanCollide"), function()
    enforce(part, entry)
  end)
  enforce(part, entry)
end
local function bindCharacter(nextCharacter)
  if character == nextCharacter then
    return
  end
  restoreCharacter()
  if not nextCharacter then
    return
  end
  character, bindingScope = nextCharacter, rootScope.child()
  local boundScope = bindingScope
  bindingScope.connect(character.DescendantAdded, watchPart)
  bindingScope.connect(character.DescendantRemoving, function(part)
    restorePart(part)
    -- A part reparented inside the same character can fire Added before
    -- Removing, leaving it restored but unwatched; recheck once it has
    -- settled. Permanent removals and destroys fail the descendant test.
    boundScope.defer(function()
      if character == nextCharacter and next(owners) and part:IsDescendantOf(nextCharacter) then
        watchPart(part)
      end
    end)
  end)
  for _, part in ipairs(character:GetDescendants()) do
    watchPart(part)
  end
end
-- Physics step (Pre+Post): only character swaps are polled here. Parts
-- are enforced by their CanCollide signal, watched on bind and on
-- DescendantAdded, and restored on DescendantRemoving, so scanning
-- every part every step was pure duplicate work.
local function step()
  if not next(owners) then
    return
  end
  local current = player and player.Character
  if current and not current.Parent then
    current = nil
  end
  bindCharacter(current)
end
local function stopPhysics()
  if physicsScope then
    physicsScope.destroy()
    physicsScope = nil
  end
  restoreCharacter()
end
function Noclip.isEnabled()
  return next(owners) ~= nil
end
function Noclip.acquire(owner)
  if owner == nil or not rootScope or not rootScope.alive then
    return false
  end
  owners[owner] = true
  if not physicsScope then
    physicsScope = rootScope.child()
    Runtime.connectPhysics(physicsScope, step)
  end
  step()
  return true
end
function Noclip.release(owner)
  if owner ~= nil then
    owners[owner] = nil
  end
  if not next(owners) then
    stopPhysics()
  end
  return true
end
function Noclip.setEnabled(value)
  if value ~= true then
    table.clear(owners)
    stopPhysics()
  end
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function Noclip.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  table.clear(owners)
  stopPhysics()
  if rootScope then
    rootScope.destroy()
    rootScope = nil
  end
  api, player = nil, nil
  return true
end
function Noclip.setup(gameApi)
  Noclip.teardown()
  api = gameApi
  Runtime = api.import("universal/runtime")
  player, rootScope = api.player, Runtime.childScope(api.scope)
  rootScope.add(function()
    table.clear(owners)
    stopPhysics()
  end)
  if player then
    rootScope.connect(player.CharacterAdded, function(current)
      if next(owners) then
        bindCharacter(current)
        step()
      end
    end)
    rootScope.connect(player.CharacterRemoving, function(current)
      if character == current then
        restoreCharacter()
      end
    end)
  end
  controller = Runtime.controller(api, {
    key = "UniversalNoclip",
    start = function()
      return Noclip.acquire(Noclip)
    end,
    stop = function()
      Noclip.release(Noclip)
    end,
  })
  return controller.sync()
end
Noclip.defaults = { UniversalNoclip = false, NoclipKeybind = Enum.KeyCode.Unknown }
Noclip.components = {
  {
    kind = "toggle",
    title = "Atravessar objetos",
    description = "Passa por paredes e partes sólidas.",
    key = "UniversalNoclip",
    default = false,
    shortcutKey = "NoclipKeybind",
  },
}
return Noclip
