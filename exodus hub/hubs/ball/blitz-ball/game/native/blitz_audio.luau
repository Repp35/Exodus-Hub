--!optimize 2
-- Blitz SwordView reads this client preference for sword and deflect sound volume.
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
  local utils, player = deps.Utils, deps.Utils.getLocalPlayer()
  root = deps.Lifetime.scope()
  local function sync()
    if activation then
      activation.destroy()
      activation = nil
    end
    if utils.getConfigValue("BlitzMuteSword") ~= true then
      return
    end
    local scope, changing = root.child(), false
    activation = scope
    local previous = player:GetAttribute("PrefSwordSounds")
    local function mute()
      if not scope.alive or player:GetAttribute("PrefSwordSounds") == 0 then
        return
      end
      changing = true
      player:SetAttribute("PrefSwordSounds", 0)
      changing = false
    end
    scope.connect(player:GetAttributeChangedSignal("PrefSwordSounds"), function()
      if changing then
        return
      end
      local value = player:GetAttribute("PrefSwordSounds")
      if value ~= 0 then
        previous = value
        mute()
      end
    end)
    scope.add(function()
      if player:GetAttribute("PrefSwordSounds") == 0 then
        player:SetAttribute("PrefSwordSounds", previous)
      end
    end)
    mute()
  end
  root.add(utils.observeConfig(function(changes)
    if changes.BlitzMuteSword ~= nil then
      sync()
    end
  end))
  sync()
  return true
end
Audio.__contract = {
  provides = { "setup", "teardown" },
  requires = { Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = { Utils = { "getLocalPlayer", "getConfigValue", "observeConfig" }, Lifetime = { "scope" } },
}
return Audio
