-- [[ sword_audio ]]
--!optimize 2

-- state
local Audio = {}
local root, activation

-- teardown
function Audio.teardown()
  if root then
    root.destroy()
  end
  root, activation = nil, nil
  return true
end

-- setup
function Audio.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  Audio.teardown()
  local options, utils, native = deps.Options, deps.Utils, deps.NativeAccess
  local player, storage = utils.getLocalPlayer(), game:GetService("ReplicatedStorage")
  root = deps.Lifetime.scope()
  local cleanup = { Disconnect = root.destroy }
  utils.trackGlobal(cleanup)
  root.add(function()
    utils.untrackGlobal(cleanup)
  end)

  -- sync
  local function sync()
    if activation then
      activation.destroy()
      activation = nil
    end
    if not options.isEnabled("PhantomRemoveSwordSounds") or not player then
      return
    end
    local scope, loaded = root.child(), {}
    activation = scope
    local originalSetting = player:GetAttribute("Setting_SwordSounds")
    player:SetAttribute("Setting_SwordSounds", false)
    scope.add(function()
      player:SetAttribute("Setting_SwordSounds", originalSetting)
    end)
    local function discover()
      local source = native.getModule("Core", "SFX")
      if not source or not source:IsA("ModuleScript") or loaded[source] then
        return
      end
      loaded[source] = true
      scope.defer(function()
        local module = native.load("Core", "SFX")
        if not scope.alive or type(module) ~= "table" then
          return
        end
        local original = module.SpawnSwordSFX
        if type(original) ~= "function" then
          return
        end
        local function replacement(...)
          if not scope.alive or select(3, ...) == "Death" then
            return original(...)
          end
        end
        if pcall(function()
          module.SpawnSwordSFX = replacement
        end) then
          scope.add(function()
            if module.SpawnSwordSFX == replacement then
              module.SpawnSwordSFX = original
            end
          end)
        end
      end)
    end
    scope.connect(storage.DescendantAdded, function(object)
      if object:IsA("ModuleScript") and object.Name == "SFX" then
        discover()
      end
    end)
    discover()
  end
  root.add(options.observe({ "PhantomRemoveSwordSounds" }, sync))
  sync()
  return true
end

-- module
return Audio
