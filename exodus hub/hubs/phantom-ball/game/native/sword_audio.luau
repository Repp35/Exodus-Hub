-- [[ Phantom Ball sword audio preference ]]
--!optimize 2
local Audio = {}
local root, activation
function Audio.teardown()
  if root then
    root.destroy()
  end
  root, activation = nil, nil
  return true
end
function Audio.setup(deps)
  Audio.teardown()
  local options, utils = deps.Options, deps.Utils
  local player = utils.getLocalPlayer()
  root = deps.Lifetime.scope()
  local cleanup = { Disconnect = root.destroy }
  utils.trackGlobal(cleanup)
  root.add(function() utils.untrackGlobal(cleanup) end)
  local function sync()
    if activation then
      activation.destroy()
      activation = nil
    end
    if not options.isEnabled("PhantomRemoveSwordSounds") or not player then
      return
    end
    local scope = root.child()
    activation = scope
    local original = player:GetAttribute("Setting_SwordSounds")
    player:SetAttribute("Setting_SwordSounds", false)
    scope.add(function() player:SetAttribute("Setting_SwordSounds", original) end)
  end
  root.add(options.observe({ "PhantomRemoveSwordSounds" }, sync))
  sync()
  return true
end
Audio.__contract = {
  provides = { "setup", "teardown" },
  requires = { Options = "options", Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = {
    Options = { "isEnabled", "observe" },
    Utils = { "getLocalPlayer", "trackGlobal", "untrackGlobal" },
    Lifetime = { "scope" },
  },
}
return Audio
