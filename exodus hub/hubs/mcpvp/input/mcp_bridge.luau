-- [[ mcpbridge ]]
--!optimize 2
local Bridge = {}
local utils, owner, nextScan = nil, nil, 0
local functions, probes = {}, {}
local scanDelay = 1
local names = {
  VoxelCombatClient = { performAttack = "attack" },
  VoxelAirMovement = {},
  ItemClient = { use = "use" },
  VoxelPackHUD = { refreshTools = "refresh", setOpen = "open", selectSlot = "select" },
}
function Bridge.setup(deps)
  utils = deps.Utils
  return true
end
local function sourceOf(fn, scripts)
  local ok, environment = pcall(getfenv, fn)
  local source = ok and environment and environment.script
  if typeof(source) == "Instance" and source.Parent == scripts and names[source.Name] then
    return source
  end
  -- Some executors omit script from a connection callback's environment.
  local globals = getfenv()
  local env = type(getgenv) == "function" and getgenv() or globals
  local dbg = env.debug or globals.debug or debug
  local info = dbg and (dbg.info or dbg.getinfo)
  if type(info) ~= "function" then
    return nil
  end
  local readable, path = pcall(info, fn, "s")
  if type(path) == "table" then
    path = path.source or path.short_src
  end
  if not readable or type(path) ~= "string" then
    return nil
  end
  for name in pairs(names) do
    if path:find(name, 1, true) then
      local script = scripts:FindFirstChild(name)
      if script then
        return script
      end
    end
  end
  return nil
end
local function airFunction(fn)
  local values = Bridge.upvalues(fn)
  local folder = game:GetService("ReplicatedStorage"):FindFirstChild("VoxelCombat")
  local remote = folder and folder:FindFirstChild("Glide")
  -- PreSimulation layout verified against the supplied VoxelAirMovement dump.
  return remote ~= nil
    and values ~= nil
    and type(values[37]) == "boolean"
    and type(values[38]) == "number"
    and values[39] == remote
    and type(values[45]) == "boolean"
end
local function connections(signal, env)
  local globals = getfenv()
  local getter = env.getconnections or env.get_signal_cons or globals.getconnections or globals.get_signal_cons
  if type(getter) ~= "function" then
    return nil
  end
  local ok, values = pcall(getter, signal)
  return ok and type(values) == "table" and values or nil
end
local function inputFunction(key, scripts, env)
  if key == "air" then
    for _, connection in pairs(connections(game:GetService("RunService").PreSimulation, env) or {}) do
      local ok, fn = pcall(function() return connection.Function end)
      local source = ok and type(fn) == "function" and sourceOf(fn, scripts)
      if source and source.Name == "VoxelAirMovement" and airFunction(fn) then
        return { fn = fn, source = source }
      end
    end
    return nil
  end
  local source = game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput")
  local ok, controller = pcall(function() return source and require(source) end)
  if not ok or type(controller) ~= "table" or not controller.InputBegan then
    return nil
  end
  local callbacks = connections(controller.InputBegan, env)
  if not callbacks then
    return nil
  end
  local found
  for _, connection in pairs(callbacks) do
    local readable, listener = pcall(function() return connection.Function end)
    if not readable or type(listener) ~= "function" then
      continue
    end
    local script = sourceOf(listener, scripts)
    if not script then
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
  local scan = env.getgc or getfenv().getgc
  if os.clock() < nextScan or type(scan) ~= "function" then
    return nil
  end
  nextScan = now + scanDelay
  local ok, objects = pcall(scan, false)
  if not ok or type(objects) ~= "table" then
    return nil
  end
  local candidates, references = {}, {}
  for _, fn in pairs(objects) do
    if type(fn) ~= "function" then
      continue
    end
    local source = sourceOf(fn, scripts)
    if not source then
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
    if key == "air" and source.Name == "VoxelAirMovement" and airFunction(fn) then
      field = "air"
    end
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
  if type(fn) ~= "function" then
    return nil
  end
  local globals = getfenv()
  local env = type(getgenv) == "function" and getgenv() or globals
  local dbg = env.debug or globals.debug or debug
  local getter = env.getupvalues or globals.getupvalues or dbg and dbg.getupvalues
  if type(getter) == "function" then
    local ok, values = pcall(getter, fn)
    if ok and type(values) == "table" then
      return values
    end
  end
  local getOne = env.getupvalue or globals.getupvalue or dbg and dbg.getupvalue
  if type(getOne) ~= "function" then
    return nil
  end
  local values = {}
  for index = 1, 128 do
    local result = table.pack(pcall(getOne, fn, index))
    if not result[1] then
      break
    end
    -- Support executors returning value and Lua-style APIs returning name, value.
    if result.n >= 3 and type(result[2]) == "string" then
      values[index] = result[3]
    else
      values[index] = result[2]
    end
  end
  return values
end
function Bridge.writeUpvalue(fn, index, value)
  local globals = getfenv()
  local env = type(getgenv) == "function" and getgenv() or globals
  local dbg = env.debug or globals.debug or debug
  local setter = env.setupvalue or globals.setupvalue or dbg and dbg.setupvalue
  if type(setter) ~= "function" then
    return false
  end
  local ok = pcall(setter, fn, index, value)
  local values = ok and Bridge.upvalues(fn)
  return values ~= nil and values[index] == value
end
function Bridge.teardown()
  owner, functions, probes, nextScan, scanDelay = nil, {}, {}, 0, 1
end
Bridge.__contract =
  { provides = { "setup", "get", "upvalues", "writeUpvalue", "teardown" }, requires = { Utils = "utils" }, requiresMethods = { Utils = { "getLocalPlayer" } } }
return Bridge
