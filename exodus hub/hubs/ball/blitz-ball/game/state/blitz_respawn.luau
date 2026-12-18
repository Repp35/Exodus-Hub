--!optimize 2
local Respawn = {}
local root
function Respawn.teardown()
  if root then
    root.destroy()
    root = nil
  end
  return true
end
function Respawn.setup(deps)
  Respawn.teardown()
  local utils, player = deps.Utils, deps.Utils.getLocalPlayer()
  root = deps.Lifetime.scope()
  local characterScope
  local function watch(character)
    if characterScope then
      characterScope.destroy()
    end
    characterScope = root.child()
    local seen = {}
    local function bind(humanoid)
      if not humanoid:IsA("Humanoid") or seen[humanoid] then
        return
      end
      seen[humanoid] = true
      characterScope.connect(humanoid.Died, function()
        if
          player.Character == character
          and utils.isActive()
          and utils.getConfigValue("BlitzParryOnDeath") == true
          and utils.getConfigValue("BlitzAutoParry") ~= true
        then
          utils.setConfig({ BlitzAutoParry = true })
        end
      end)
    end
    characterScope.connect(character.ChildAdded, bind)
    for _, child in ipairs(character:GetChildren()) do
      bind(child)
    end
  end
  root.connect(player.CharacterAdded, watch)
  root.connect(player.CharacterRemoving, function()
    if characterScope then
      characterScope.destroy()
      characterScope = nil
    end
  end)
  if player.Character then
    watch(player.Character)
  end
  return true
end
Respawn.__contract = {
  provides = { "setup", "teardown" },
  requires = { Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = { Utils = { "getLocalPlayer", "isActive", "getConfigValue", "setConfig" }, Lifetime = { "scope" } },
}
return Respawn
