-- [[ dumper ]]
--!optimize 2
-- @modules dumper

local Dumper = {}
local Snapshot, Options
local activeToken
local status = { running = false, total = 0, processed = 0, saved = 0, failed = 0, bytecode = 0, unavailable = 0 }
local CONFIG = { PREFIX = "SrcDump", API_TIMEOUT = 10, WORKERS = 16, DECOMPILE_WORKERS = 4, FRAME_BUDGET = 0.004, PROGRESS_EVERY = 25 }
local SCRIPT_CLASSES = { Script = true, LocalScript = true, ModuleScript = true }
local REMOTE_CLASSES = { RemoteEvent = true, RemoteFunction = true, UnreliableRemoteEvent = true, BindableEvent = true, BindableFunction = true }

local function emit(callbacks, name, ...)
  local callback = callbacks and callbacks[name]
  if type(callback) == "function" then
    pcall(callback, ...)
  end
end
local function line(value) return tostring(value):gsub("[\r\n]", " ") end
local function safeProperty(object, key, fallback)
  local ok, value = pcall(function() return object[key] end)
  if ok and value ~= nil then
    return value
  end
  return fallback
end
local function objectPath(object)
  local ok, value = pcall(function() return object:GetFullName() end)
  return ok and value or tostring(safeProperty(object, "Name", "Unnamed"))
end
local function filename(value)
  local result = tostring(value):gsub("[^%w%._%-]", "_"):gsub("_+", "_"):sub(1, 80)
  return result ~= "" and result ~= "." and result ~= ".." and result or "unnamed"
end
local function environment()
  local environments = { _G }
  for _, get in ipairs({ getfenv, getgenv }) do
    local ok, value = pcall(get)
    if ok and type(value) == "table" then
      environments[#environments + 1] = value
    end
  end
  return function(name)
    for _, env in ipairs(environments) do
      local value = env[name]
      if type(value) == "function" then
        return value
      end
    end
    return nil
  end
end
local function checkpoint(token)
  if token.cancelled then
    error("Dump canceled", 0)
  end
  if os.clock() >= token.nextYield then
    task.wait()
    token.nextYield = os.clock() + CONFIG.FRAME_BUDGET
    if token.cancelled then
      error("Dump canceled", 0)
    end
  end
end
local function timedCall(token, fn, ...)
  if token.cancelled then
    return false, "Dump canceled"
  end
  local arguments = table.pack(...)
  local done, success, result = false, false, nil
  local worker = task.defer(function()
    success, result = pcall(fn, table.unpack(arguments, 1, arguments.n))
    done = true
  end)
  token.workers[worker] = true
  local deadline = os.clock() + CONFIG.API_TIMEOUT
  while not done and not token.cancelled and os.clock() < deadline do
    task.wait()
  end
  token.workers[worker] = nil
  if not done then
    pcall(task.cancel, worker)
    return false, token.cancelled and "Dump canceled" or "API timed out"
  end
  return success, result
end
local function stopResources(token)
  for _, connection in ipairs(token.connections) do
    pcall(function() connection:Disconnect() end)
  end
  table.clear(token.connections)
  local current = coroutine.running()
  for worker in pairs(token.workers) do
    if worker ~= current then
      pcall(task.cancel, worker)
    end
  end
  table.clear(token.workers)
end
local function makeSave(token)
  local folders = {}
  return function(path, content)
    if token.cancelled then
      return false, "Dump canceled"
    end
    local directory = path:match("^(.*)/[^/]+$") or path
    if not folders[directory] then
      local current = ""
      for part in directory:gmatch("[^/]+") do
        current = current == "" and part or current .. "/" .. part
        if not folders[current] then
          local ok, exists = false, false
          if type(isfolder) == "function" then
            ok, exists = pcall(isfolder, current)
          end
          if not ok or not exists then
            local made, reason = pcall(makefolder, current)
            if not made then
              return false, tostring(reason)
            end
          end
          folders[current] = true
        end
      end
    end
    return pcall(writefile, path, content)
  end
end
local function nextFolder(name)
  local base = CONFIG.PREFIX .. "_" .. filename(name)
  if type(isfolder) ~= "function" then
    return base .. "_" .. tostring(os.time()) .. "_" .. tostring(math.floor(os.clock() * 1000))
  end
  local index = 1
  while isfolder(base .. "_" .. index) do
    index += 1
  end
  return base .. "_" .. index
end

local function run(token)
  if type(writefile) ~= "function" or type(makefolder) ~= "function" then
    error("writefile and makefolder are required", 0)
  end
  local lookup = environment()
  local save = makeSave(token)
  local callbacks = token.callbacks
  local function requiredSave(path, content)
    local ok, reason = save(path, content)
    if not ok then
      error("Cannot save " .. path .. ": " .. tostring(reason), 0)
    end
  end
  local gameName = safeProperty(game, "Name", "Game")
  local productOk, product = timedCall(token, function() return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId) end)
  if productOk and type(product) == "table" and type(product.Name) == "string" then
    gameName = product.Name
  end
  if gameName == "Game" or gameName == "game" then
    gameName = "Place_" .. tostring(game.PlaceId)
  end
  local base = nextFolder(gameName)
  token.status.folder = base
  local catalog, candidates, ids, discoveryErrors = {}, {}, {}, {}
  local observing = true
  local gameRoots, eligibility = {}, {}
  for _, name in ipairs({
    "Workspace",
    "Players",
    "Lighting",
    "MaterialService",
    "ReplicatedFirst",
    "ReplicatedStorage",
    "ServerScriptService",
    "ServerStorage",
    "StarterGui",
    "StarterPack",
    "StarterPlayer",
    "Teams",
    "SoundService",
    "TextChatService",
    "Chat",
    "LocalizationService",
    "TestService",
  }) do
    local found, root = pcall(function() return game:FindFirstChild(name) end)
    if found and root then
      gameRoots[root] = true
    end
  end
  local function gameObject(object)
    local current, chain = object, {}
    while current and current ~= game and eligibility[current] == nil do
      local parent = safeProperty(current, "Parent")
      if parent == game then
        eligibility[current] = gameRoots[current] == true
        break
      end
      chain[#chain + 1] = current
      current = parent
      checkpoint(token)
    end
    local allowed = not current or current == game or eligibility[current] ~= false
    for _, node in ipairs(chain) do
      eligibility[node] = allowed
    end
    return allowed
  end
  local function add(object, origin)
    if typeof(object) ~= "Instance" or ids[object] or not gameObject(object) then
      return
    end
    if ids[object] or token.cancelled or (origin == "DescendantAdded" and not observing) then
      return
    end
    local item = {
      instance = object,
      id = #catalog + 1,
      origin = origin,
      class = safeProperty(object, "ClassName", "Unknown"),
      name = safeProperty(object, "Name", "Unnamed"),
      parent = safeProperty(object, "Parent"),
      path = objectPath(object),
    }
    catalog[#catalog + 1], ids[object] = item, item.id
    if SCRIPT_CLASSES[item.class] then
      candidates[#candidates + 1] = item
    end
  end
  -- Exclude engine-owned roots by identity; never reject a game folder just for its name.
  local listening, connection = pcall(function()
    return game.DescendantAdded:Connect(function(object) add(object, "DescendantAdded") end)
  end)
  if listening then
    token.connections[#token.connections + 1] = connection
  end
  emit(callbacks, "onStatus", "Collecting client instances...")
  add(game, "game")
  -- Traverse Studio game containers directly; do not enumerate CoreGui/CorePackages subtrees.
  for root in pairs(gameRoots) do
    add(root, "game container")
    local ok, descendants = pcall(function() return root:GetDescendants() end)
    if ok then
      for _, object in ipairs(descendants) do
        add(object, "game container descendants")
        checkpoint(token)
      end
    else
      discoveryErrors[#discoveryErrors + 1] = objectPath(root) .. ": " .. line(descendants)
    end
  end
  for _, name in ipairs({ "getscripts", "getrunningscripts", "getloadedmodules", "getnilinstances", "getinstances" }) do
    local api = lookup(name)
    if api then
      local found, objects = timedCall(token, api)
      if found and type(objects) == "table" then
        for _, object in pairs(objects) do
          add(object, name)
          checkpoint(token)
        end
      else
        discoveryErrors[#discoveryErrors + 1] = name .. ": " .. line(objects)
      end
    else
      discoveryErrors[#discoveryErrors + 1] = name .. ": unavailable"
    end
  end
  -- Include complete detached subtrees and ancestors even when the executor only returns roots.
  -- Freeze discovery before extraction: transient instances cannot extend the dump forever.
  observing = false
  for _, event in ipairs(token.connections) do
    event:Disconnect()
  end
  table.clear(token.connections)
  local cursor = 1
  while cursor <= #catalog do
    local item = catalog[cursor]
    if item.parent and not ids[item.parent] then
      add(item.parent, "ancestor")
    end
    cursor += 1
    checkpoint(token)
  end
  local detachedRoots = {}
  for _, item in ipairs(catalog) do
    if not item.parent and item.instance ~= game then
      detachedRoots[#detachedRoots + 1] = item
    end
    checkpoint(token)
  end
  -- Each detached tree is traversed once, rather than once for every descendant.
  for _, item in ipairs(detachedRoots) do
    local read, children = pcall(function() return item.instance:GetDescendants() end)
    if read then
      for _, child in ipairs(children) do
        add(child, "discovered subtree")
        checkpoint(token)
      end
    else
      discoveryErrors[#discoveryErrors + 1] = item.path .. ": " .. line(children)
    end
    checkpoint(token)
  end
  local readers, usedReaders = {}, {}
  for _, name in ipairs({ "getscriptbytecode", "dumpstring" }) do
    local fn = lookup(name)
    if fn and not usedReaders[fn] then
      usedReaders[fn] = true
      readers[#readers + 1] = { name = name, fn = fn }
    end
  end
  local folders, usedNames = { [game] = "" }, {}
  local function folderFor(item)
    local chain, current, visited = {}, item.parent, {}
    while current and folders[current] == nil and not visited[current] do
      visited[current] = true
      chain[#chain + 1] = current
      local id = ids[current]
      current = id and catalog[id].parent or safeProperty(current, "Parent")
    end
    local folder = current and folders[current] or "_NilInstances"
    for i = #chain, 1, -1 do
      local object = chain[i]
      local names = usedNames[folder] or {}
      usedNames[folder] = names
      local name = filename(safeProperty(object, "Name", "Unnamed"))
      local unique, suffix = name, 1
      while names[unique:lower()] do
        suffix += 1
        unique = name .. "__" .. suffix
      end
      names[unique:lower()] = true
      folder = folder == "" and unique or folder .. "/" .. unique
      folders[object] = folder
    end
    return folder
  end
  local processed, saved, failed, unavailable = 0, 0, 0, 0
  local manifest, errors = {}, {}
  local function extract(index)
    local item = candidates[index]
    local attempts, bytes, method, apiFailed = {}, nil, nil, false
    for _, reader in ipairs(readers) do
      local read, value = timedCall(token, reader.fn, item.instance)
      checkpoint(token)
      if read and type(value) == "string" and #value > 0 then
        bytes, method = value, reader.name
        break
      end
      apiFailed = apiFailed or not read or (value ~= nil and type(value) ~= "string")
      attempts[#attempts + 1] = reader.name .. ": " .. (read and ("returned " .. type(value)) or line(value))
    end
    local entry = { id = item.id, index = index, class = item.class, path = item.path, attempts = attempts }
    if bytes then
      local folder = folderFor(item)
      local name = ("%s__%s_%06d.bin"):format(filename(item.name), item.class, item.id)
      local relative = "bytecode/" .. (folder == "" and name or folder .. "/" .. name)
      -- Exact binary API result. No headers, encoding, decompression or source reconstruction.
      local written, reason = save(base .. "/" .. relative, bytes)
      entry.bytes, entry.method, entry.file = #bytes, method, relative
      if written then
        saved += 1
        entry.status = "saved"
        item.bytecode = { file = relative, bytes = #bytes, method = method }
      else
        failed += 1
        entry.status, entry.error = "write_error", tostring(reason)
        errors[#errors + 1] = "[WRITE_ERROR] " .. line(item.path) .. " | " .. line(reason)
      end
    elseif #readers == 0 or apiFailed then
      failed += 1
      entry.status = "api_error"
      entry.error = #readers == 0 and "No bytecode API available" or table.concat(attempts, "; ")
      errors[#errors + 1] = "[API_ERROR] " .. line(item.path) .. " | " .. entry.error
    else
      unavailable += 1
      entry.status = "no_bytecode_returned"
      -- Absence is reported, never inferred to mean server-only or a successful extraction.
    end
    bytes = nil
    item.bytecodeStatus = entry.status
    manifest[index] = entry
    processed += 1
    token.status.total, token.status.processed = #candidates, processed
    token.status.saved, token.status.failed = saved, failed
    token.status.bytecode, token.status.unavailable = saved, unavailable
    if processed == 1 or processed % CONFIG.PROGRESS_EVERY == 0 then
      emit(callbacks, "onProgress", processed, #candidates, item.path)
    end
  end
  local function extractRange(first, last, process, workers)
    process = process or extract
    local nextIndex, pending, failure = first, 0, nil
    for _ = 1, math.min(workers or CONFIG.WORKERS, last - first + 1) do
      pending += 1
      local worker = task.defer(function()
        local success, reason = xpcall(function()
          while nextIndex <= last and not token.cancelled do
            local index = nextIndex
            nextIndex += 1
            process(index)
          end
        end, function(reason) return tostring(reason) end)
        if not success then
          failure = failure or reason
        end
        pending -= 1
      end)
      token.workers[worker] = true
    end
    while pending > 0 and not token.cancelled do
      task.wait()
    end
    checkpoint(token)
    if failure then
      error(failure, 0)
    end
  end
  token.status.total = #candidates
  emit(callbacks, "onStatus", "Saving raw bytecode...")
  local scriptsStartedAt = os.clock()
  local initial = #candidates
  extractRange(1, initial)
  local scriptCaptureSeconds = os.clock() - scriptsStartedAt
  local capturedAt = os.time()
  emit(callbacks, "onProgress", processed, #candidates)
  local decompiled, decompileFailed, sourceAttempts, decompileSeconds = 0, 0, 0, 0
  if token.decompileLocal then
    emit(callbacks, "onStatus", "Decompiling with executor...")
    local startedAt = os.clock()
    extractRange(1, initial, function(index)
      local item, entry = candidates[index], manifest[index]
      sourceAttempts += 1
      local ok, source = timedCall(token, token.decompiler, item.instance)
      checkpoint(token)
      local problem
      if not ok then
        problem = tostring(source)
      elseif type(source) ~= "string" or not source:match("%S") then
        problem = "Executor returned empty or invalid source"
      else
        local prefix = source:lower():gsub("^%s*%-%-%[%[", ""):gsub("^%s*%-%-+%s*", ""):gsub("^%s+", "")
        for _, message in ipairs({
          "failed to",
          "decompilation failed",
          "decompiler error",
          "decompiler timed out",
          "script has no bytecode",
          "no bytecode available",
          "server scripts are impossible",
        }) do
          if prefix:sub(1, #message) == message then
            problem = line(source)
            break
          end
        end
      end
      if not problem then
        local folder = folderFor(item)
        local name = ("%s__%s_%06d.lua"):format(filename(item.name), item.class, item.id)
        local relative = "scripts/" .. (folder == "" and name or folder .. "/" .. name)
        local written, reason = save(base .. "/" .. relative, source)
        if written then
          decompiled += 1
          entry.source = { status = "saved", file = relative, method = "decompile(instance)" }
          item.source = entry.source
        else
          problem = "Cannot save source: " .. tostring(reason)
        end
      end
      if problem then
        decompileFailed += 1
        entry.source = { status = "error", error = problem, method = "decompile(instance)" }
        errors[#errors + 1] = "[DECOMPILE_ERROR] " .. line(item.path) .. " | " .. line(problem)
      end
      token.status.decompiled, token.status.decompileFailed = decompiled, decompileFailed
      local completed = decompiled + decompileFailed
      if completed == 1 or completed % CONFIG.PROGRESS_EVERY == 0 or completed == initial then
        emit(callbacks, "onStatus", ("Decompiling with executor... %d/%d"):format(completed, initial))
      end
    end, CONFIG.DECOMPILE_WORKERS)
    decompileSeconds = os.clock() - startedAt
  end
  local http = game:GetService("HttpService")
  requiredSave(base .. "/scripts.json", http:JSONEncode(manifest))
  requiredSave(base .. "/errors.txt", #errors > 0 and table.concat(errors, "\n") .. "\n" or "No extraction or write errors.\n")
  emit(callbacks, "onStatus", "Saving client models and properties...")
  local snapshotStartedAt = os.clock()
  local snapshot = Snapshot.capture({
    catalog = catalog,
    ids = ids,
    folder = base,
    save = save,
    lookup = lookup,
    checkpoint = function() checkpoint(token) end,
    onProgress = function(count, total)
      token.status.instances = count
      emit(callbacks, "onStatus", ("Saving client objects... %d/%d"):format(count, total))
    end,
  })
  local tree, remotes = {}, {}
  for _, item in ipairs(catalog) do
    local detail = ("[%s] %s | id=%d | parent=%s | discovered=%s"):format(item.class, line(item.path), item.id, tostring(ids[item.parent]), item.origin)
    tree[#tree + 1] = detail
    if REMOTE_CLASSES[item.class] then
      remotes[#remotes + 1] = detail
    end
    checkpoint(token)
  end
  requiredSave(base .. "/tree.txt", table.concat(tree, "\n") .. "\n")
  requiredSave(base .. "/remotes/remotes.txt", table.concat(remotes, "\n") .. "\n")
  local result = {
    format = 2,
    folder = base,
    gameName = gameName,
    placeId = game.PlaceId,
    gameId = game.GameId,
    jobId = game.JobId,
    placeVersion = game.PlaceVersion,
    capturedAt = capturedAt,
    total = #candidates,
    saved = saved,
    bytecode = saved,
    failed = failed,
    unavailable = unavailable,
    instances = #catalog,
    remotes = #remotes,
    elapsedSeconds = os.clock() - token.status.startedAt,
    scriptCaptureSeconds = scriptCaptureSeconds,
    snapshotSeconds = os.clock() - snapshotStartedAt,
    decompileLocal = token.decompileLocal,
    decompiled = decompiled,
    decompileFailed = decompileFailed,
    decompileSeconds = decompileSeconds,
    extraction = "raw_bytecode",
    sourceAttempts = sourceAttempts,
    retries = 0,
    discoveryErrors = discoveryErrors,
    snapshot = snapshot,
    scope = "Finite snapshot of game client instances; Roblox internal roots excluded. Property values read during export.",
  }
  requiredSave(base .. "/summary.json", http:JSONEncode(result))
  requiredSave(
    base .. "/summary.txt",
    table.concat({
      "SrcDump - raw client snapshot",
      "folder=" .. base,
      "total_found=" .. #candidates,
      "bytecode_saved=" .. saved,
      "failed=" .. failed,
      "no_bytecode_returned=" .. unavailable,
      "decompilation=" .. tostring(token.decompileLocal),
      "decompiled_and_saved=" .. decompiled,
      "decompile_failed=" .. decompileFailed,
      "retry_rounds=0",
      "instances=" .. #catalog,
      "remotes=" .. #remotes,
      "elapsed_seconds=" .. result.elapsedSeconds,
      "property_read_errors=" .. snapshot.propertyReadErrors,
      "unsupported_values=" .. snapshot.unsupportedValues,
      "all_discovered_scripts_saved=" .. tostring(saved == #candidates),
      "xml_omissions=" .. snapshot.xmlOmissions,
      "note=Only data returned by client APIs is captured; bytecode files are unchanged binary API results.",
      "",
    }, "\n")
  )
  return result
end

function Dumper.setup(deps)
  Dumper.stop()
  Snapshot, Options = deps.Snapshot, deps.Options
  return true
end
function Dumper.start(callbacks)
  if activeToken then
    return false, "A dump is already running"
  end
  local decompileLocal = Options.get("DumperDecompileLocal") == true
  local decompiler = decompileLocal and environment()("decompile") or nil
  if decompileLocal and not decompiler then
    return false, "Decompilador indisponível no executor. Desative a opção para salvar apenas o bytecode."
  end
  local token = {
    cancelled = false,
    decompileLocal = decompileLocal,
    decompiler = decompiler,
    callbacks = type(callbacks) == "table" and callbacks or {},
    connections = {},
    workers = {},
    nextYield = os.clock() + CONFIG.FRAME_BUDGET,
  }
  status = {
    running = true,
    startedAt = os.clock(),
    total = 0,
    processed = 0,
    saved = 0,
    failed = 0,
    bytecode = 0,
    unavailable = 0,
    decompiled = 0,
    decompileFailed = 0,
  }
  token.status, activeToken = status, token
  task.spawn(function()
    local ok, result = xpcall(function() return run(token) end, function(reason) return debug.traceback(tostring(reason), 2) end)
    stopResources(token)
    if activeToken ~= token then
      return
    end
    activeToken, status.running = nil, false
    if not ok then
      emit(token.callbacks, "onError", result)
    else
      emit(token.callbacks, "onComplete", result)
    end
  end)
  return true
end
function Dumper.stop()
  if activeToken then
    local token = activeToken
    token.cancelled = true
    activeToken, status.running = nil, false
    stopResources(token)
    emit(token.callbacks, "onCanceled")
  end
  return true
end
function Dumper.isRunning() return activeToken ~= nil end
function Dumper.getStatus() return table.clone(status) end
function Dumper.teardown() return Dumper.stop() end
Dumper.__config = {
  schema = { DumperDecompileLocal = "boolean" },
  defaults = { DumperDecompileLocal = false },
}
Dumper.__contract = {
  access = { default = "tooling.execute" },
  requires = { Snapshot = "dumpersnapshot", Options = "options" },
  requiresMethods = { Snapshot = { "capture" }, Options = { "get" } },
  provides = { "setup", "start", "stop", "isRunning", "getStatus", "teardown" },
}
return Dumper
