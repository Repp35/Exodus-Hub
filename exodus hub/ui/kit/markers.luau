-- [[ markers ]]
--!optimize 2

-- state
local Theme = import("ui/theme/theme")
local Spec = import("ui/foundation/spec")
local Markers = {}
local T = Theme.current

-- esp
function Markers.label(name, parent)
  local label = Instance.new("TextLabel")
  label.Name = name
  label.BackgroundTransparency = 1
  label.BorderSizePixel = 0
  Spec.applyFont(label, "strong")
  label.TextColor3 = T.Text
  label.TextTruncate = Enum.TextTruncate.None
  label.TextWrapped = false
  label.TextXAlignment = Enum.TextXAlignment.Center
  label.TextYAlignment = Enum.TextYAlignment.Center
  label.Parent = parent
  return label
end
function Markers.billboard(name, adornee, parent)
  local gui = Instance.new("BillboardGui")
  gui.Name = name
  gui.Adornee = adornee
  gui.AlwaysOnTop = true
  gui.LightInfluence = 0
  gui.MaxDistance = 0
  gui.Size = UDim2.fromOffset(260, 24)
  gui.Parent = parent
  return gui
end
function Markers.highlight(esp, name, adornee, color)
  local highlight = Instance.new("Highlight")
  highlight:SetAttribute("UIComponent", true)
  highlight.Name = name
  highlight.Adornee = adornee
  highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
  highlight.FillColor = color
  highlight.FillTransparency = esp.FillTransparency
  highlight.OutlineColor = color
  highlight.OutlineTransparency = esp.OutlineTransparency
  highlight.Parent = adornee
  return highlight
end
function Markers.destroy(marker)
  if not marker then
    return
  end
  if marker.Gui then
    pcall(function()
      marker.Gui:Destroy()
    end)
  end
  if marker.Highlight then
    pcall(function()
      marker.Highlight:Destroy()
    end)
  end
end

-- module
return Markers
