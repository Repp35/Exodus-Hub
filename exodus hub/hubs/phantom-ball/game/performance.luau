-- [[ Phantom Ball additions to the same universal anti lag ]]
--!optimize 2
local Performance = {}
local root, activation
function Performance.teardown()
  if root then
    root.destroy()
  end
  root, activation = nil, nil
  return true
end
function Performance.setup(deps)
  Performance.teardown()
  local options, utils = deps.Options, deps.Utils
  local player, storage = utils.getLocalPlayer(), game:GetService("ReplicatedStorage")
  root = deps.Lifetime.scope()
  local cleanup = { Disconnect = root.destroy }
  utils.trackGlobal(cleanup)
  root.add(function() utils.untrackGlobal(cleanup) end)
  local function sync()
    if activation then
      activation.destroy()
      activation = nil
    end
    if not options.isEnabled("AntiLagEnabled") then
      return
    end
    local scope, loaded = root.child(), {}
    activation = scope
    local function attribute(object, key, value)
      local original = object:GetAttribute(key)
      object:SetAttribute(key, value)
      scope.add(function() object:SetAttribute(key, original) end)
    end
    attribute(workspace, "PB_PerfEnabled", true)
    attribute(workspace, "PB_PerfNoVFX", true)
    attribute(workspace, "PB_PerfReducedUI", true)
    attribute(workspace, "PB_PerfReducedHeadLook", true)
    attribute(workspace, "PB_PerfKeepCombatAudio", true)
    attribute(player, "Setting_WeaponVFX", false)
    attribute(player, "Setting_ExplosionVFX", false)
    local muteSword = options.isEnabled("PhantomRemoveSwordSounds")
    attribute(workspace, "PB_PerfSwordSounds", not muteSword)
    if muteSword then
      attribute(player, "Setting_SwordSounds", false)
    end
    local scripts = player:FindFirstChild("PlayerScripts")
    local function disableEmitter(object)
      if object:IsA("ModuleScript") and object.Name == "Emitter2D" and not loaded[object] then
        loaded[object] = true
        attribute(object, "Enabled", false)
      end
    end
    if scripts then
      scope.connect(scripts.DescendantAdded, disableEmitter)
      for _, object in ipairs(scripts:GetDescendants()) do
        disableEmitter(object)
      end
    end
    local specs = {
      VFX = { "Core", "VFX", { "Spawn", "SpawnAtCFrame", "SpawnSwordEffect", "Emit", "Toggle" } },
      LowQuality = { "Core", "LowQuality", { "CanSpawn" }, false },
      VFXBudget = { "Core", false, { "Take" }, false },
      WindowAnim = { "UI", false, { "ReducedMotion" }, true },
      SFX = { "Core", "SFX", { "SpawnSwordSFX" } },
    }
    local function discover()
      local shared, ts = storage:FindFirstChild("Shared"), storage:FindFirstChild("TS")
      for name, spec in pairs(specs) do
        local branch = shared and shared:FindFirstChild(spec[1])
        local tsBranch = ts and ts:FindFirstChild(spec[1])
        local source = (tsBranch and tsBranch:FindFirstChild(name)) or (ts and ts:FindFirstChild(name)) or (branch and branch:FindFirstChild(name))
        if source and source:IsA("ModuleScript") and not loaded[source] then
          loaded[source] = true
          scope.defer(function()
            local ok, result = pcall(require, source)
            local module = ok and type(result) == "table" and (spec[2] and result[spec[2]] or result)
            if not scope.alive or type(module) ~= "table" then
              return
            end
            for _, key in ipairs(spec[3]) do
              local original = module[key]
              if type(original) == "function" then
                local function replacement(...)
                  if not scope.alive or name == "SFX" and (not muteSword or select(3, ...) == "Death") then
                    return original(...)
                  end
                  return spec[4]
                end
                if pcall(function() module[key] = replacement end) then
                  scope.add(function()
                    if module[key] == replacement then
                      module[key] = original
                    end
                  end)
                end
              end
            end
          end)
        end
      end
    end
    scope.connect(storage.DescendantAdded, function(object)
      if object:IsA("ModuleScript") and specs[object.Name] then
        discover()
      end
    end)
    discover()
  end
  root.add(options.observe({ "AntiLagEnabled", "PhantomRemoveSwordSounds" }, sync))
  sync()
  return true
end
Performance.__config = { schema = {}, defaults = {}, legacy = { "PhantomMuteMusic", "PhantomMuteCosmetics", "PhantomReduceHeadLook" } }
Performance.__contract = {
  provides = { "setup", "teardown" },
  requires = { Options = "options", Utils = "utils", Lifetime = "lifetime" },
  requiresMethods = { Options = { "isEnabled", "observe" }, Utils = { "getLocalPlayer", "trackGlobal", "untrackGlobal" }, Lifetime = { "scope" } },
}
return Performance
