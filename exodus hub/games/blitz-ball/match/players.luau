-- [[ players ]]
--!optimize 2

-- state
local Players = {}

-- create
function Players.create(player)
  local PlayersService = game:GetService("Players")
  local Collection = game:GetService("CollectionService")
  local uid = player.UserId
  local instance = {}
  function instance.root(id)
    local character
    if id == 0 then
      character = Collection:GetTagged("RallyTrainingBot")[1]
    elseif type(id) == "number" then
      local target = PlayersService:GetPlayerByUserId(id)
      character = target and target.Character
    end
    return character and character:FindFirstChild("HumanoidRootPart")
  end
  function instance.living()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    return humanoid and humanoid.Health > 0 and instance.root(uid)
  end
  function instance.alive(id)
    local part = instance.root(id)
    local character = part and part.Parent
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    return humanoid and humanoid.Health > 0
  end
  return instance
end

-- module
return Players
