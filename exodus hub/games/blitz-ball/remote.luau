-- [[ remote ]]
--!optimize 2

-- state
local Remote = {}

-- helpers
function Remote.load()
  local lab = assert(game:GetService("ReplicatedStorage"):WaitForChild("RallyLab", 12), "RallyLab unavailable")
  local motion = assert(lab:WaitForChild("Motion", 5), "RallyLab.Motion unavailable")
  local control = assert(lab:WaitForChild("Control", 5), "RallyLab.Control unavailable")
  assert(motion:IsA("RemoteEvent") or motion:IsA("UnreliableRemoteEvent"), "Motion is not a remote")
  assert(control:IsA("RemoteEvent") or control:IsA("UnreliableRemoteEvent"), "Control is not a remote")
  return motion, control
end
function Remote.create(scope, onMotion, onControl)
  local motion, control = Remote.load()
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
return Remote
