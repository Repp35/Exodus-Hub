--!optimize 2
-- Remote names and placement are taken from the Blitz RallyClient dump.
-- Input dispatch remains on the native client path, which owns press serials.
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
Remotes.__contract = { provides = { "setup", "load" }, requires = {} }
return Remotes
