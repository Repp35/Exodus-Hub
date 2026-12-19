-- [[ respawn ]]
--!optimize 2

-- state
local Respawn = {}
local root

-- helpers
function Respawn.teardown()
  if root then
    root.destroy()
    root = nil
  end
  return true
end
function Respawn.setup(api)
  Respawn.teardown()
  local deps = api.import("games/blitz-ball/deps").build(api)
  local player = api.player
  local utils = deps.Utils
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

return Respawn
