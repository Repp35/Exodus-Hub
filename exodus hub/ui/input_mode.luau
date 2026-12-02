-- [[ input mode ]]
--!optimize 2
-- @modules uiinputmode

local Mode = {}
local input = game:GetService("UserInputService")
local gui = game:GetService("GuiService")
function Mode.setup() return true end
function Mode.detect(service)
  service = service or input
  local ok, preferred = pcall(function() return service.PreferredInput end)
  local name = ok and preferred and preferred.Name
  if name == "Touch" then
    return "touch"
  end
  if name == "Gamepad" or name == "MicroGamepad" then
    return "gamepad"
  end
  if name == "KeyboardAndMouse" then
    return "pointer"
  end
  if service.KeyboardEnabled or service.MouseEnabled then
    return "pointer"
  end
  if service.GamepadEnabled then
    return "gamepad"
  end
  return service.TouchEnabled and "touch" or "pointer"
end
function Mode.get() return Mode.detect(input) end
function Mode.isBlocked() return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen == true or gui.SelectedObject ~= nil end
Mode.__contract = {
  access = { methods = { detect = "ui.use", get = "ui.use", isBlocked = "ui.use" } },
  provides = { "setup", "detect", "get", "isBlocked" },
  requires = {},
}
return Mode
