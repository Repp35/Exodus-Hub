-- [[ native_access ]]
--!optimize 2

-- state
local NativeAccess = {}

-- loading
function NativeAccess.load()
  local rs = game:GetService("ReplicatedStorage")
  local lab = assert(rs:WaitForChild("RallyLab", 12), "RallyLab indisponível")
  local function rallyModule(name)
    return require(assert(lab:WaitForChild(name, 5), name .. " indisponível"))
  end
  local T, Flight, Rules = rallyModule("Tuning"), rallyModule("Flight"), rallyModule("RallyRules")
  local AbilityFlight = rallyModule("AbilityFlight")
  local Preferences = require(assert(rs:WaitForChild("BlitzPreferences", 5), "BlitzPreferences indisponível"))
  return T, Flight, Rules, AbilityFlight, Preferences
end

-- fingerprint
function NativeAccess.fingerprint()
  local ok, found = pcall(function()
    local replicated = game:GetService("ReplicatedStorage")
    local rally = replicated:FindFirstChild("RallyLab")
    if not rally then
      return false
    end
    local preferences = replicated:FindFirstChild("BlitzPreferences")
    if not (preferences and preferences:IsA("ModuleScript")) then
      return false
    end
    for _, name in ipairs({ "Tuning", "Flight", "RallyRules", "AbilityFlight" }) do
      local child = rally:FindFirstChild(name)
      if not (child and child:IsA("ModuleScript")) then
        return false
      end
    end
    return rally:FindFirstChild("Motion") ~= nil and rally:FindFirstChild("Control") ~= nil
  end)
  return ok and found == true
end

-- remotes
local function loadRemotes()
  local lab = assert(game:GetService("ReplicatedStorage"):WaitForChild("RallyLab", 12), "RallyLab unavailable")
  local motion = assert(lab:WaitForChild("Motion", 5), "RallyLab.Motion unavailable")
  local control = assert(lab:WaitForChild("Control", 5), "RallyLab.Control unavailable")
  assert(motion:IsA("RemoteEvent") or motion:IsA("UnreliableRemoteEvent"), "Motion is not a remote")
  assert(control:IsA("RemoteEvent") or control:IsA("UnreliableRemoteEvent"), "Control is not a remote")
  return motion, control
end

-- create
function NativeAccess.createRemotes(scope, onMotion, onControl)
  local motion, control = loadRemotes()
  scope.connect(motion.OnClientEvent, onMotion)
  scope.connect(control.OnClientEvent, onControl)
  return {
    sync = function()
      return pcall(function()
        control:FireServer("sync")
      end)
    end,
  }
end

-- module
return NativeAccess
