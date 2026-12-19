-- [[ games/pvp/mcpvp/bridge ]]
--!optimize 2
local Bridge = {}
local envGet
local utils, owner, nextScan = nil, nil, 0
local functions, probes = {}, {}
local scanDelay = 1
local suspended = {}
local suppressed = {}
local originalCallbacks = setmetatable({}, { __mode = "k" })
local automatic = setmetatable({}, { __mode = "k" })
local nextAutoScan = 0
local autoState = { mace = false, charged = false, repeated = false, ready = false }
local names = {
  VoxelCombatClient = { performAttack = "attack", autoSmashTarget = "autoSmash", setThirdPerson = "thirdPerson" },
  BlockBreakClient = { target = "blockTarget" },
  ItemClient = { use = "use" },
  VoxelPackHUD = { refreshTools = "refresh", setOpen = "open", selectSlot = "select" },
}
function Bridge.setup(api)
  envGet = api.env.get
  local deps = api.import("games/pvp/mcpvp/deps").build(api)
  utils = deps.Utils
  return true
end
local function inputFunction(key, scripts, env)
  if type(env.getconnections) ~= "function" then
    return nil
  end
  local source = game:GetService("ReplicatedStorage"):FindFirstChild("ControllerInput")
  local ok, controller = pcall(function()
    return source and require(source)
  end)
  if not ok or type(controller) ~= "table" or not controller.InputBegan then
    return nil
  end
  local connected, connections = pcall(env.getconnections, controller.InputBegan)
  if not connected or type(connections) ~= "table" then
    return nil
  end
  local found
  for _, connection in pairs(connections) do
    local readable, listener = pcall(function()
      return connection.Function
    end)
    if not readable or type(listener) ~= "function" then
      continue
    end
    local scoped, environment = pcall(envGet and envGet("getfenv") or function()
      return nil
    end, listener)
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
  local env = envGet("getgenv") and envGet("getgenv")() or _G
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
    local success, environment = pcall(envGet and envGet("getfenv") or function()
      return nil
    end, fn)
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
  local env = envGet("getgenv") and envGet("getgenv")() or _G
  local executorDebug = env.debug or debug
  local getter = env.getupvalues or executorDebug and executorDebug.getupvalues
  if not fn or type(getter) ~= "function" then
    return nil
  end
  local ok, values = pcall(getter, fn)
  return ok and type(values) == "table" and values or nil
end
local function watchAutomatic(scope, fn, kind, source)
  local current = automatic[fn]
  if current and current.scope == scope then
    return
  end
  local token = { scope = scope, kind = kind, source = source }
  automatic[fn] = token
  scope.add(function()
    if automatic[fn] == token then
      automatic[fn] = nil
    end
  end)
end
local function silenceFunction(scope, fn, env)
  if suppressed[fn] then
    return true
  end
  if type(env.hookfunction) ~= "function" then
    return false
  end
  local token = { active = true }
  local function replacement(...)
    if not token.active then
      return token.original(...)
    end
  end
  local ok, original = pcall(env.hookfunction, fn, replacement)
  if not ok or type(original) ~= "function" then
    return false
  end
  token.original = original
  originalCallbacks[original] = true
  function token.restore()
    if suppressed[fn] ~= token then
      return
    end
    token.active, suppressed[fn] = false, nil
    originalCallbacks[original] = nil
    pcall(env.hookfunction, fn, original)
  end
  suppressed[fn] = token
  scope.add(token.restore)
  return true
end
local function silenceConnection(scope, connection, fn, env)
  local readable, enabled = pcall(function()
    return connection.Enabled
  end)
  if readable and enabled == false then
    return true
  end
  if readable and enabled == true then
    local ok, result = pcall(function()
      return connection:Disable()
    end)
    local checked, state = pcall(function()
      return connection.Enabled
    end)
    if ok and result ~= false and checked and state == false then
      if not suspended[connection] then
        local token = { fn = fn }
        function token.restore()
          if suspended[connection] == token then
            suspended[connection] = nil
            pcall(function()
              connection:Enable()
            end)
          end
        end
        suspended[connection] = token
        scope.add(token.restore)
      end
      return true
    end
  end
  -- Some executors expose a callback but cannot disable its connection. Hook
  -- that exact automatic callback, not the shared attack or input event.
  return silenceFunction(scope, fn, env)
end
local function autoKind(fn, attack, smash, controller, charge, scripts, controllerSource, player)
  local ok, environment = pcall(envGet and envGet("getfenv") or function()
    return nil
  end, fn)
  local source = ok and environment and environment.script
  if typeof(source) ~= "Instance" then
    return nil
  end
  local combat = source.Name == "VoxelCombatClient" and source.Parent == scripts
  if not combat and source ~= controllerSource then
    return nil
  end
  local values = Bridge.upvalues(fn)
  if not values then
    return nil
  end
  local count, hasAttack, hasSmash, hasController, hasCharge, emitsInput, hasPlayer = 0, false, false, false, false, false, false
  for _, value in pairs(values) do
    count += 1
    hasController = hasController or controller ~= nil and value == controller
    hasCharge = hasCharge or charge ~= nil and value == charge
    hasPlayer = hasPlayer or value == player
    if type(value) == "function" then
      local named, name = pcall(debug.info, value, "n")
      hasAttack = hasAttack or attack ~= nil and value == attack or named and name == "performAttack"
      hasSmash = hasSmash or smash ~= nil and value == smash or named and name == "autoSmashTarget"
    elseif source == controllerSource and typeof(value) == "Instance" and value:IsA("BindableEvent") then
      emitsInput = emitsInput or controller ~= nil and value.Event == controller.InputBegan
    end
  end
  -- Dump: VoxelCombatClient Heartbeat at 1482 calls autoSmashTarget. The
  -- charged-touch Heartbeat at 1418 has only timer/controller/charge/attack;
  -- the manual InputBegan listener has many more upvalues and stays intact.
  if combat and hasSmash then
    return "mace", source
  elseif combat and hasAttack and hasController and hasCharge and count <= 4 then
    return "charged", source
  elseif source == controllerSource and hasController and emitsInput and hasPlayer and count == 4 then
    -- ControllerInput's attack-repeat Heartbeat at 491 emits InputBegan.
    -- Its menu/navigation Heartbeat at 393 has no such emitter.
    return "repeated", source
  end
  return nil
end
function Bridge.isAutomaticAttack()
  for level = 2, 14 do
    local ok, fn = pcall(debug.info, level, "f")
    if not ok or fn == nil then
      break
    end
    local token = automatic[fn]
    if token and token.scope.alive ~= false then
      return true
    end
  end
  return false
end
function Bridge.autoState()
  return table.clone(autoState)
end
function Bridge.suspendAuto(scope)
  local env = envGet("getgenv") and envGet("getgenv")() or _G
  local storage = game:GetService("ReplicatedStorage")
  local player = utils.getLocalPlayer()
  local scripts = player:FindFirstChild("PlayerScripts")
  local controllerSource = storage:FindFirstChild("ControllerInput")
  local chargeSource = storage:FindFirstChild("HeldItemFov")
  local loaded, controller = pcall(function()
    return controllerSource and require(controllerSource)
  end)
  local charged, charge = pcall(function()
    return chargeSource and require(chargeSource)
  end)
  controller = loaded and type(controller) == "table" and controller or nil
  charge = charged and type(charge) == "table" and charge or nil
  local attack, smash = Bridge.get("attack"), Bridge.get("autoSmash")
  local state = { mace = false, charged = false, repeated = false, ready = false }
  local failed, stoppedCallbacks = {}, {}
  if smash then
    state.mace = silenceFunction(scope, smash, env)
  end
  local function currentOrigin(origin)
    return origin
      and origin.scope == scope
      and (origin.source == controllerSource or origin.source.Name == "VoxelCombatClient" and origin.source.Parent == scripts)
  end
  -- Retain confirmed hooks between discovery scans; absence from a connection
  -- listing is not evidence that a previously hooked producer became active.
  for fn, origin in pairs(automatic) do
    if currentOrigin(origin) and suppressed[fn] then
      state[origin.kind] = true
    end
  end
  for connection, token in pairs(suspended) do
    local origin = automatic[token.fn]
    local ok, enabled = pcall(function()
      return connection.Enabled
    end)
    if currentOrigin(origin) and ok and enabled == false then
      state[origin.kind] = true
    end
  end
  local function identify(fn, connection)
    if type(fn) ~= "function" or originalCallbacks[fn] or not connection and stoppedCallbacks[fn] then
      return
    end
    local known = automatic[fn]
    local kind, source
    if known and known.scope == scope and (known.source == controllerSource or known.source.Name == "VoxelCombatClient" and known.source.Parent == scripts) then
      kind, source = known.kind, known.source
    else
      kind, source = autoKind(fn, attack, smash, controller, charge, scripts, controllerSource, player)
    end
    if not kind then
      return
    end
    -- Also deny these origins at the shared attack gate if an executor fails
    -- to stop a connection. Hub dispatch and the manual listener bypass this list.
    watchAutomatic(scope, fn, kind, source)
    local stopped
    if connection then
      stopped = silenceConnection(scope, connection, fn, env)
    else
      stopped = silenceFunction(scope, fn, env)
    end
    state[kind] = state[kind] or stopped
    failed[kind] = failed[kind] or not stopped
    stoppedCallbacks[fn] = stoppedCallbacks[fn] or stopped
  end
  if type(env.getconnections) == "function" then
    local ok, connections = pcall(env.getconnections, game:GetService("RunService").Heartbeat)
    if ok and type(connections) == "table" then
      for _, connection in pairs(connections) do
        local readable, fn = pcall(function()
          return connection.Function
        end)
        if readable then
          identify(fn, connection)
        end
      end
    end
  end
  if not (state.mace and state.charged and state.repeated) and os.clock() >= nextAutoScan and type(env.getgc) == "function" then
    nextAutoScan = os.clock() + 8
    local ok, objects = pcall(env.getgc, false)
    if ok and type(objects) == "table" then
      for _, fn in pairs(objects) do
        identify(fn)
      end
    end
  end
  for _, kind in ipairs({ "mace", "charged", "repeated" }) do
    state[kind] = state[kind] and not failed[kind]
  end
  state.ready = state.mace and state.charged and state.repeated
  autoState = state
  if not state.ready then
    local missing = {}
    for _, kind in ipairs({ "mace", "charged", "repeated" }) do
      if not state[kind] then
        missing[#missing + 1] = kind
      end
    end
    return false, "Bloqueio nativo incompleto: " .. table.concat(missing, ", ")
  end
  return true
end
function Bridge.teardown()
  for _, tokens in ipairs({ suspended, suppressed }) do
    local pending = table.clone(tokens)
    for _, token in pairs(pending) do
      token.restore()
    end
  end
  automatic = setmetatable({}, { __mode = "k" })
  originalCallbacks = setmetatable({}, { __mode = "k" })
  autoState = { mace = false, charged = false, repeated = false, ready = false }
  nextAutoScan = 0
  owner, functions, probes, nextScan, scanDelay = nil, {}, {}, 0, 1
end
return Bridge
