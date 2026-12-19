-- [[ blur ]]
--!optimize 2

-- state
local Theme = import("ui/theme")
local Blur = {}

-- helpers
function Blur.apply(surface, scope)
  if not surface or not surface:IsA("GuiObject") or Theme.BLUR.Enabled == false then
    return nil
  end
  local existing = surface:FindFirstChildOfClass("UIBlur")
  if existing then
    return existing
  end
  local created, modifier = pcall(Instance.new, "UIBlur")
  if not created then
    return nil
  end
  local resting = surface.BackgroundTransparency
  local groupAlpha = surface:IsA("CanvasGroup") and surface.GroupTransparency or 0
  local ok = pcall(function()
    modifier.Name = "ExodusBlur"
    modifier.Strength = Theme.BLUR.Strength
    modifier.Color = Theme.BLUR.Color
    modifier.Transparency = 1 - (1 - resting) * (1 - groupAlpha)
    modifier:SetAttribute("ExodusBlurBase", resting)
    modifier.Parent = surface
  end)
  if not ok then
    modifier:Destroy()
    return nil
  end
  local function sync()
    if not modifier.Parent then
      return
    end
    local alpha = surface:IsA("CanvasGroup") and surface.GroupTransparency or 0
    modifier.Transparency = 1 - (1 - surface.BackgroundTransparency) * (1 - alpha)
  end
  local connections = { surface:GetPropertyChangedSignal("BackgroundTransparency"):Connect(sync) }
  if surface:IsA("CanvasGroup") then
    connections[#connections + 1] = surface:GetPropertyChangedSignal("GroupTransparency"):Connect(sync)
  end
  if scope then
    for _, connection in ipairs(connections) do
      scope.add(connection)
    end
  else
    surface.Destroying:Connect(function()
      for _, connection in ipairs(connections) do
        connection:Disconnect()
      end
    end)
  end
  return modifier
end

return Blur
