-- [[ deps ]]
--!optimize 2

-- state
local Deps = {}

-- helpers
local function inputMode(api)
  return {
    isBlocked = function()
      local input = game:GetService("UserInputService")
      local gui = game:GetService("GuiService")
      local captured = api.ui and api.ui.isInputCaptured and api.ui.isInputCaptured() == true
      return input:GetFocusedTextBox() ~= nil or gui.MenuIsOpen == true or gui.SelectedObject ~= nil or captured
    end,
  }
end
function Deps.build(api)
  local Runtime = api.import("universal/runtime")
  local function sibling(name)
    return api.import("games/blitz-ball/" .. name)
  end
  return {
    Utils = {
      getConfigValue = api.config.get,
      setConfig = function(values)
        for key, value in pairs(values) do
          api.config.set(key, value)
        end
        return true
      end,
      observeConfig = function(callback)
        return api.config.observe(callback)
      end,
      isActive = api.isActive,
      recordError = api.log,
      getLocalPlayer = function()
        return api.player
      end,
    },
    Lifetime = {
      scope = function()
        return Runtime.childScope(api.scope)
      end,
    },
    InputMode = inputMode(api),
    Ap = sibling("ap"),
    Audio = sibling("audio"),
    AutoSpam = sibling("auto_spam"),
    Dynamic = sibling("dynamic"),
    Input = sibling("input"),
    Loop = sibling("loop"),
    Match = sibling("match"),
    Native = sibling("native"),
    Prediction = sibling("prediction"),
    Rate = sibling("rate"),
    Remote = sibling("remote"),
    Respawn = sibling("respawn"),
    Settings = sibling("settings"),
    Stats = sibling("stats"),
    Telemetry = sibling("telemetry"),
  }
end

return Deps
