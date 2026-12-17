-- [[ shared visual construction defaults ]]
--!optimize 2
-- @modules uiprimitives
local Primitives = {}
function Primitives.setup() return true end
function Primitives.instance(class, properties, parent)
  local object = Instance.new(class)
  local ok, reason = pcall(function()
    if object:IsA("GuiObject") then
      object.BorderSizePixel = 0
      object.AutoLocalize = false
    end
    if object:IsA("GuiButton") then
      object.AutoButtonColor = false
    end
    for key, value in pairs(properties or {}) do
      if key ~= "Parent" then
        object[key] = value
      end
    end
    object.Parent = parent or properties and properties.Parent
  end)
  if not ok then
    object:Destroy()
    error(reason, 0)
  end
  return object
end
Primitives.__contract = {
  access = { default = "ui.use" },
  provides = { "setup", "instance" },
  requires = {},
}
return Primitives
