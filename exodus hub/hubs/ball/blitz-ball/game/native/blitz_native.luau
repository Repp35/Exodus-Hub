--!optimize 2
local BlitzNative = {}
function BlitzNative.setup() return true end
function BlitzNative.load()
  local rs = game:GetService("ReplicatedStorage")
  local lab = assert(rs:WaitForChild("RallyLab", 12), "RallyLab indisponível")
  local function rallyModule(name) return require(assert(lab:WaitForChild(name, 5), name .. " indisponível")) end
  local T, Flight, Rules = rallyModule("Tuning"), rallyModule("Flight"), rallyModule("RallyRules")
  local AbilityFlight = rallyModule("AbilityFlight")
  local Preferences = require(assert(rs:WaitForChild("BlitzPreferences", 5), "BlitzPreferences indisponível"))
  return T, Flight, Rules, AbilityFlight, Preferences
end
BlitzNative.__contract = { provides = { "setup", "load" }, requires = {} }
return BlitzNative
