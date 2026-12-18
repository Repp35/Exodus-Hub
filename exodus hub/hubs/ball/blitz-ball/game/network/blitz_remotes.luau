--!optimize 2
-- RallyClient's native network endpoints; subscription and sync live here.
local Remotes = {}
function Remotes.setup() return true end
function Remotes.load()
  local lab = assert(game:GetService("ReplicatedStorage"):WaitForChild("RallyLab", 12), "RallyLab unavailable")
  local motion = assert(lab:WaitForChild("Motion", 5), "RallyLab.Motion unavailable")
  local control = assert(lab:WaitForChild("Control", 5), "RallyLab.Control unavailable")
  assert(motion:IsA("RemoteEvent") or motion:IsA("UnreliableRemoteEvent"), "Motion is not a remote")
  assert(control:IsA("RemoteEvent") or control:IsA("UnreliableRemoteEvent"), "Control is not a remote")
  return motion, control
end
function Remotes.create(scope, onMotion, onControl)
  local motion, control = Remotes.load()
  scope.connect(motion.OnClientEvent, onMotion)
  scope.connect(control.OnClientEvent, onControl)
  return {
    sync = function()
      return pcall(function() control:FireServer("sync") end)
    end,
  }
end
Remotes.__contract = { provides = { "setup", "load", "create" }, requires = {} }
return Remotes
