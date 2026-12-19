-- [[ ui/blur: backdrop blur behind transparent surfaces. Every
-- surface whose resting BackgroundTransparency is between 0 and 1
-- carries a UIBlur modifier so the transparency always has blur
-- behind it; the surface transparency itself never changes. The
-- modifier Transparency mirrors the surface transparency (and
-- ui/motion syncs it through group/fade animations), so no blurred
-- patch survives after the surface fades out. Clients without the
-- UIBlur modifier simply get no blur -- there is no scene BlurEffect
-- fallback here (the modal keeps its own). Strength/color/enabled
-- are theme definitions (Theme.BLUR). ]]
--!optimize 2

local Theme = import("ui/theme")
local Blur = {}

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
  -- Resting blur transparency is the surface transparency; under a
  -- faded CanvasGroup the effective transparency starts higher so
  -- the entrance does not flash a blurred patch.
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
  -- Direct BackgroundTransparency animation (floating button, readout,
  -- header buttons) carries the blur with it frame by frame.
  local connection = surface:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
    if modifier.Parent then
      modifier.Transparency = surface.BackgroundTransparency
    end
  end)
  if scope then
    scope.add(connection)
  else
    surface.Destroying:Connect(function()
      connection:Disconnect()
    end)
  end
  return modifier
end

return Blur
