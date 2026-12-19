-- [[ hitbox ]]
--!optimize 2

-- state
local function create(API)
  local Player, Players, Runtime = API.Player, API.Roblox.Players, API.Runtime
  local originals = setmetatable({}, { __mode = "k" })
  local Hitbox = { Enabled = false, Extra = 2 }

  -- restore
  local function restore(part)
    local original = originals[part]
    if original then
      if part.Parent then
        pcall(function()
          part.Size = original.size
          part.CanCollide = original.collide
        end)
      end
      originals[part] = nil
    end
  end
  local function refresh()
    local keep = {}
    if Hitbox.Enabled then
      for _, target in ipairs(Players:GetPlayers()) do
        if target ~= Player then
          local character = target.Character
          local humanoid = character and character:FindFirstChildOfClass("Humanoid")
          local root = character and character:FindFirstChild("HumanoidRootPart")
          if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
            local original = originals[root]
            if not original then
              original = { size = root.Size, collide = root.CanCollide }
              originals[root] = original
            end
            keep[root] = true
            pcall(function()
              root.Size = original.size + Vector3.new(Hitbox.Extra, Hitbox.Extra, Hitbox.Extra)
              root.CanCollide = false
            end)
          end
        end
      end
    end
    for part in pairs(originals) do
      if not keep[part] then
        restore(part)
      end
    end
  end

  -- controls
  function Hitbox:Start()
    self.Enabled = true
    refresh()
  end
  function Hitbox:Stop()
    self.Enabled = false
    refresh()
  end
  function Hitbox:SetExtra(value)
    self.Extra = math.clamp(tonumber(value) or 2, 0, 8)
    refresh()
  end
  Runtime:TrackTask(task.spawn(function()
    while not Runtime.ShuttingDown do
      task.wait(0.3)
      if Hitbox.Enabled then
        refresh()
      end
    end
  end))
  Runtime:OnShutdown(function()
    Hitbox:Stop()
  end)
  return Hitbox
end

-- module
return { create = create }
