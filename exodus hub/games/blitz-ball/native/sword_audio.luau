-- [[ sword_audio ]]
--!optimize 2

-- state
local SwordAudio = {}
local root, activation

-- teardown
function SwordAudio.teardown()
  if root then
    root.destroy()
  end
  root, activation = nil, nil
  return true
end

-- setup
function SwordAudio.setup(api)
  SwordAudio.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local player = api.player
  root = Runtime.childScope(api.scope)

  -- mute
  local function sync()
    if activation then
      activation.destroy()
      activation = nil
    end
    if api.config.get("BlitzMuteSword") ~= true then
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

  -- observing
  root.add(api.config.observe(function(changes)
    if changes.BlitzMuteSword ~= nil then
      sync()
    end
  end))
  sync()
  return true
end

-- module
return SwordAudio
