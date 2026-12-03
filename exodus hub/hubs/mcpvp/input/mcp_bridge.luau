-- [[ mcpbridge ]]
--!optimize 2
local Bridge = {}
local utils, owner, nextScan = nil, nil, 0
local functions, probes = {}, {}
local scanDelay = 1
local suspended = {}
local names = {
  VoxelCombatClient = { performAttack = "attack" },
  ItemClient = { use = "use" },
  VoxelPackHUD = { refreshTools = "refresh", setOpen = "open", selectSlot = "select" },
}
function Bridge.setup(deps)
  utils = deps.Utils
  return true
end
local function inputFunction(key, scripts, env)
  if type(env.getconnections) ~= "function" then
    return nil
  end
  local source = game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput")
  local ok, controller = pcall(function() return source and require(source) end)
  if not ok or type(controller) ~= "table" or not controller.InputBegan then
    return nil
  end
  local connected, connections = pcall(env.getconnections, controller.InputBegan)
  if not connected or type(connections) ~= "table" then
    return nil
  end
  local found
  for _, connection in pairs(connections) do
    local readable, listener = pcall(function() return connection.Function end)
    if not readable or type(listener) ~= "function" then
      continue
    end
    local scoped, environment = pcall(getfenv, listener)
    local script = scoped and environment and environment.script
    if typeof(script) ~= "Instance" or script.Parent ~= scripts or not names[script.Name] then
      continue
    end
    local values = Bridge.upvalues(listener)
    if values then
      for _, fn in pairs(values) do
        if type(fn) ~= "function" then
          continue
        end
        local named, name = pcall(debug.info, fn, "n")
        if named and names[script.Name][name] == key then
          if found and found.fn ~= fn then
            return nil
          end
          found = { fn = fn, source = script }
        end
      end
    end
  end
  return found
end
function Bridge.get(key)
  local scripts = utils.getLocalPlayer():FindFirstChild("PlayerScripts")
  if scripts ~= owner then
    owner, functions, probes, nextScan, scanDelay = scripts, {}, {}, 0, 1
  end
  local cached = functions[key]
  if cached and cached.source.Parent == scripts then
    return cached.fn
  end
  local env = type(getgenv) == "function" and getgenv() or _G
  if not scripts then
    return nil
  end
  local now = os.clock()
  if now < (probes[key] or 0) then
    return nil
  end
  probes[key] = now + 0.5
  local linked = inputFunction(key, scripts, env)
  if linked then
    functions[key] = linked
    return linked.fn
  end
  if os.clock() < nextScan or type(env.getgc) ~= "function" then
    return nil
  end
  nextScan = now + scanDelay
  local ok, objects = pcall(env.getgc, false)
  if not ok or type(objects) ~= "table" then
    return nil
  end
  local candidates, references = {}, {}
  for _, fn in pairs(objects) do
    if type(fn) ~= "function" then
      continue
    end
    local success, environment = pcall(getfenv, fn)
    local source = success and environment and environment.script
    if typeof(source) ~= "Instance" or source.Parent ~= scripts or not names[source.Name] then
      continue
    end
    local values = Bridge.upvalues(fn)
    if values then
      for _, value in pairs(values) do
        if type(value) == "function" then
          references[value] = (references[value] or 0) + 1
        end
      end
    end
    local named, name = pcall(debug.info, fn, "n")
    local field = named and names[source.Name][name]
    if field then
      candidates[#candidates + 1] = { key = field, fn = fn, source = source }
    end
  end
  local winners, ambiguous = {}, {}
  for _, entry in ipairs(candidates) do
    local current = winners[entry.key]
    local score = references[entry.fn] or 0
    if not current or score > (references[current.fn] or 0) then
      winners[entry.key], ambiguous[entry.key] = entry, nil
    elseif current.fn ~= entry.fn and score == (references[current.fn] or 0) then
      ambiguous[entry.key] = true
    end
  end
  for field, entry in pairs(winners) do
    if not ambiguous[field] then
      functions[field] = entry
    end
  end
  -- Executors may never expose every native closure. Back off full GC scans
  -- while keeping the cheap signal-based discovery responsive.
  scanDelay = math.min(8, scanDelay * 2)
  return functions[key] and functions[key].fn
end
function Bridge.upvalues(fn)
  local env = type(getgenv) == "function" and getgenv() or _G
  local getter = env.getupvalues or env.debug and env.debug.getupvalues
  if not fn or type(getter) ~= "function" then
    return nil
  end
  local ok, values = pcall(getter, fn)
  return ok and type(values) == "table" and values or nil
end
function Bridge.suspendAuto(scope)
  local env = type(getgenv) == "function" and getgenv() or _G
  if type(env.getconnections) ~= "function" then
    return false
  end
  local ok, connections = pcall(env.getconnections, game:GetService("RunService").Heartbeat)
  if not ok or type(connections) ~= "table" then
    return false
  end
  for _, connection in pairs(connections) do
    local readable, fn, enabled = pcall(function() return connection.Function, connection.Enabled end)
    if not readable or type(fn) ~= "function" or enabled ~= true or suspended[fn] then
      continue
    end
    local scoped, environment = pcall(getfenv, fn)
    local source = scoped and environment and environment.script
    if typeof(source) ~= "Instance" then
      continue
    end
    local combat = source.Name == "VoxelCombatClient" and source.Parent == utils.getLocalPlayer():FindFirstChild("PlayerScripts")
    local repeated = source.Name == "ControllerInput" and source.Parent == game:GetService("ReplicatedStorage")
    if not combat and not repeated then
      continue
    end
    local identified = repeated
    if combat then
      for _, value in pairs(Bridge.upvalues(fn) or {}) do
        if type(value) == "function" then
          local named, name = pcall(debug.info, value, "n")
          if named and (name == "performAttack" or name == "autoSmashTarget") then
            identified = true
            break
          end
        end
      end
    end
    if identified then
      local disabled = pcall(function() connection:Disable() end)
      if disabled then
        suspended[fn] = connection
        scope.add(function()
          if suspended[fn] == connection then
            suspended[fn] = nil
            pcall(function() connection:Enable() end)
          end
        end)
      end
    end
  end
  return next(suspended) ~= nil
end
function Bridge.teardown()
  owner, functions, probes, nextScan, scanDelay = nil, {}, {}, 0, 1
end
Bridge.__contract =
  { provides = { "setup", "get", "upvalues", "suspendAuto", "teardown" }, requires = { Utils = "utils" }, requiresMethods = { Utils = { "getLocalPlayer" } } }
return Bridge
