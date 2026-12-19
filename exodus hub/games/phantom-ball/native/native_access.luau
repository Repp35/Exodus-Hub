-- [[ native_access ]]
--!optimize 2

-- state
local NativeAccess = {}
local player
local jitter = 0
local pingSamples, pingIndex, pingSum, pingSampleAt, pingRaw = {}, 0, 0, nil, nil
local Env = import("core/system/env")
local utils, constants, scope
local modules, results, failures, remotes = {}, {}, {}, {}
local minimumSpeed, maximumSpeed, speedAt
local deflectRemote, deflectUnreliable, deflectAt

-- config
local config = {
  PING_SAMPLE_INTERVAL = 0.1,
  PING_SAMPLE_COUNT = 8,
}

-- lookup
local function child(parent, name)
  return parent and parent:FindFirstChild(name)
end
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function alive(value, class)
  return typeof(value) == "Instance" and value.Parent ~= nil and value:IsA(class)
end
local function storage()
  return utils and utils.getReplicatedStorage()
end
local function lookup(cache, key, class, find, ...)
  local time, entry = os.clock(), cache[key]
  if entry and time >= entry.at and time - entry.at < 0.25 and (entry.value == nil or alive(entry.value, class)) then
    return entry.value
  end
  local value = find(...)
  value = alive(value, class) and value or nil
  entry = entry or {}
  entry.value, entry.at = value, time
  cache[key] = entry
  return value
end

-- modules
local function findModule(branch, name)
  if branch == "Training" then
    return child(child(storage(), "Training"), name)
  end
  for _, rootName in ipairs({ "TS", "Shared" }) do
    local root = child(storage(), rootName)
    local folders = { child(root, branch) }
    if branch == "BallReplicator" then
      folders[#folders + 1] = child(child(root, "Gameplay"), branch)
    end
    for _, folder in ipairs(folders) do
      if folder.Name == name and folder:IsA("ModuleScript") then
        return folder
      end
      local module = child(folder, name)
      if module and module:IsA("ModuleScript") then
        return module
      end
    end
    local module = child(root, name)
    if module and module:IsA("ModuleScript") then
      return module
    end
  end
  return nil
end
function NativeAccess.getModule(branch, name)
  return lookup(modules, branch .. "/" .. name, "ModuleScript", findModule, branch, name)
end
function NativeAccess.load(branch, name, export)
  local module = NativeAccess.getModule(branch, name)
  if not module then
    return nil
  end
  local entry = results[module]
  if not entry then
    local time = os.clock()
    if not failures[module] or time - failures[module] >= 1 then
      local ok, value = pcall(require, module)
      if ok and type(value) == "table" then
        entry, results[module], failures[module] = value, value, nil
      else
        failures[module] = time
        utils.recordError("Native." .. branch .. "." .. name, ok and "módulo não retornou tabela" or value)
      end
    end
  end
  local value = entry
  if export and entry then
    value = entry[export]
  end
  return type(value) == "table" and value or nil
end

-- remotes
local function findRemote(group, name, class)
  if group == "generated" then
    for _, rootName in ipairs({ "TS", "Shared" }) do
      local root = child(storage(), rootName)
      local folder = child(root, "GeneratedNetworkRemotes") or child(child(root, "Network"), "GeneratedNetworkRemotes")
      local value = child(folder, (class == "RemoteFunction" and "RF_" or "RE_") .. tostring(name))
      if alive(value, class) then
        return value
      end
    end
  elseif group == "training" then
    return child(child(child(storage(), "Training"), "Remotes"), name)
  elseif group == "game" then
    local replicated = storage()
    return child(child(replicated, "Remotes"), name) or child(replicated, name)
  end
  return nil
end
function NativeAccess.getRemote(group, name, class)
  class = class or "RemoteEvent"
  return lookup(remotes, group .. "/" .. tostring(name) .. "/" .. class, class, findRemote, group, name, class)
end
local function discoverDeflectRemotes()
  local getrenvFn = Env.get("getrenv")
  local env = type(getrenvFn) == "function" and getrenvFn() or nil
  local globals = type(env) == "table" and rawget(env, "_G")
  local remote = type(globals) == "table" and rawget(globals, "pbq") or nil
  if alive(remote, "RemoteEvent") then
    local unreliable = rawget(globals, "did2u")
    if not alive(unreliable, "UnreliableRemoteEvent") or unreliable.Parent ~= remote then
      unreliable = child(remote, "u")
    end
    return remote, alive(unreliable, "UnreliableRemoteEvent") and unreliable or nil
  end
  local folder, player = child(storage(), "Remotes"), utils.getLocalPlayer()
  remote = player and child(folder, "pu_" .. player.UserId)
  if not remote and folder then
    for _, candidate in ipairs(folder:GetChildren()) do
      if candidate.Name == "" and alive(candidate, "RemoteEvent") and child(candidate, "u") then
        remote = candidate
        break
      end
    end
  end
  if alive(remote, "RemoteEvent") then
    local unreliable = child(remote, "u")
    return remote, alive(unreliable, "UnreliableRemoteEvent") and unreliable or nil
  end
  return nil
end
function NativeAccess.getDeflectRemotes()
  local time = os.clock()
  if deflectAt and time >= deflectAt and time - deflectAt < 0.25 and (deflectRemote == nil or alive(deflectRemote, "RemoteEvent")) then
    if deflectUnreliable and deflectUnreliable.Parent ~= deflectRemote then
      deflectUnreliable = nil
    end
    return deflectRemote, deflectUnreliable
  end
  deflectRemote, deflectUnreliable = discoverDeflectRemotes()
  deflectAt = time
  return deflectRemote, deflectUnreliable
end

-- defense
function NativeAccess.getBallReplicator()
  local result = NativeAccess.load("BallReplicator", "BallReplicator")
  return result and (type(result.BallReplicator) == "table" and result.BallReplicator or result.syncData and result) or nil
end
function NativeAccess.getDefenseSource()
  local value = NativeAccess.load("Gameplay", "GameBall", "GameBall")
  return value and type(value.GetBaseSpeed) == "function" and type(value.GetMaxSpeed) == "function" and value or nil
end
function NativeAccess.getBallSpeedLimits()
  local time = os.clock()
  if time < speedAt then
    return minimumSpeed, maximumSpeed
  end
  speedAt = time + 0.5
  local source = NativeAccess.getDefenseSource()
  if source then
    local low, high = source:GetBaseSpeed(), source:GetMaxSpeed()
    if finite(low) and finite(high) and low > 0 and high > low then
      minimumSpeed, maximumSpeed = low, high
    end
  end
  return minimumSpeed, maximumSpeed
end
function NativeAccess.usesSharedLayout()
  return child(storage(), "Shared") ~= nil
end

-- ping
function NativeAccess.getLocalPing()
  return player and player:GetNetworkPing() or nil
end
function NativeAccess.getAveragePing()
  local time = os.clock()
  if pingSampleAt == nil or time < pingSampleAt or time - pingSampleAt >= config.PING_SAMPLE_INTERVAL then
    pingSampleAt = time
    local value = NativeAccess.getLocalPing()
    if finite(value) and value >= 0 then
      jitter = jitter * 0.8 + math.abs(value - (pingRaw or value)) * 0.2
      pingRaw = value
      if #pingSamples < config.PING_SAMPLE_COUNT then
        pingSamples[#pingSamples + 1] = value
      else
        pingIndex = pingIndex % config.PING_SAMPLE_COUNT + 1
        pingSum -= pingSamples[pingIndex]
        pingSamples[pingIndex] = value
      end
      pingSum += value
    end
  end
  return #pingSamples > 0 and pingSum / #pingSamples or 0, pingRaw, #pingSamples
end
function NativeAccess.getJitter()
  NativeAccess.getAveragePing()
  return jitter
end

-- lifecycle
function NativeAccess.teardown()
  player, jitter = nil, 0
  pingSamples, pingIndex, pingSum, pingSampleAt, pingRaw = {}, 0, 0, nil, nil
  if scope then
    scope.destroy()
  end
  scope = nil
  table.clear(modules)
  table.clear(results)
  table.clear(failures)
  table.clear(remotes)
  utils, constants = nil, nil
  minimumSpeed, maximumSpeed, speedAt = nil, nil, nil
  deflectRemote, deflectUnreliable, deflectAt = nil, nil, nil
end
function NativeAccess.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  NativeAccess.teardown()
  utils, constants = deps.Utils, deps.GameRules.constants
  player = utils.getLocalPlayer()
  minimumSpeed, maximumSpeed, speedAt = constants.ball.MIN_SPEED, constants.ball.MAX_SPEED, 0
  scope = deps.Lifetime.scope()
  local function invalidate(item)
    if item:IsA("ModuleScript") then
      table.clear(modules)
      results[item], failures[item] = nil, nil
    elseif item:IsA("RemoteEvent") or item:IsA("UnreliableRemoteEvent") or item:IsA("RemoteFunction") then
      table.clear(remotes)
      deflectAt = nil
    end
  end
  local replicated = storage()
  scope.connect(replicated.DescendantAdded, invalidate)
  scope.connect(replicated.DescendantRemoving, invalidate)
  return true
end

-- module
return NativeAccess
