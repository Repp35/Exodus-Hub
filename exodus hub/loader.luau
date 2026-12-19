-- [[ loader ]]
-- Index -> bundle (only if revision changed) -> compile modules with an
-- { import } environment -> select game -> bootstrap runs everything ->
-- UI appears last. Then: poll index every 10s, download new bundle once,
-- apply when the game does not block updates. Tiny toast = pre-UI errors
-- only. Executor globals via the lookup below (no bundle yet for core/env).
--!optimize 2

local CONFIG = {
  REPOSITORY = "Repp35/Exodus-Hub",
  BRANCH = "main",
  PROJECT_PATH = "exodus%20hub/",
  INDEX_PATH = "dist/index.json",
  BUNDLE_PATH = "dist/runtime.json",
  ENTRY_POINT = "loader.luau",
  PLAYER_TIMEOUT = 10,
  REQUEST_TIMEOUT = 5,
  MAX_START_RETRIES = 2,
  POLL_SECONDS = 10,
  BLOCKER_SECONDS = 1,
}

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

-- Executor lookup -------------------------------------------------------------
local chunkEnv = type(getfenv) == "function" and getfenv(1) or _G
local roots = {}
if type(chunkEnv) == "table" and type(chunkEnv.getgenv) == "function" then
  local ok, root = pcall(chunkEnv.getgenv)
  if ok and type(root) == "table" then
    roots[#roots + 1] = root
  end
end
roots[#roots + 1] = chunkEnv
roots[#roots + 1] = _G
local function envGet(name)
  for _, root in ipairs(roots) do
    if type(root) == "table" then
      local ok, value = pcall(function()
        return root[name]
      end)
      if ok and value ~= nil then
        return value
      end
    end
  end
  return nil
end
local function envFn(...)
  for _, name in ipairs({ ... }) do
    local value = envGet(name)
    if type(value) ~= "function" and name:find(".", 1, true) then
      local current = nil
      for part in name:gmatch("[^%.]+") do
        current = current == nil and envGet(part) or type(current) == "table" and current[part] or nil
        if current == nil then
          break
        end
      end
      value = current
    end
    if type(value) == "function" then
      return value
    end
  end
  return nil
end
local loadstringFn = envFn("loadstring")
local setfenvFn = envFn("setfenv")

local function warnLine(message)
  if type(warn) == "function" then
    warn("[Exodus] " .. tostring(message))
  elseif type(print) == "function" then
    print("[Exodus] " .. tostring(message))
  end
end

-- Tiny error toast (pre-UI only) ---------------------------------------------
local function errorToast(message)
  warnLine(message)
  pcall(function()
    local parent = nil
    local gethui = envFn("gethui")
    if gethui then
      local ok, gui = pcall(gethui)
      parent = ok and gui or nil
    end
    if not parent then
      local ok, coreGui = pcall(function()
        return game:GetService("CoreGui")
      end)
      parent = ok and coreGui or Players.LocalPlayer and Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
    end
    if not parent then
      return
    end
    local gui = Instance.new("ScreenGui")
    gui.Name, gui.DisplayOrder, gui.ResetOnSpawn = "ExodusLoaderError", 2147483647, false
    local label = Instance.new("TextLabel")
    for key, value in pairs({
      AnchorPoint = Vector2.new(0.5, 1),
      Position = UDim2.new(0.5, 0, 1, -18),
      Size = UDim2.fromOffset(420, 34),
      BackgroundColor3 = Color3.fromRGB(153, 27, 27),
      BackgroundTransparency = 0.12,
      BorderSizePixel = 0,
      TextColor3 = Color3.fromRGB(255, 255, 255),
      Font = Enum.Font.GothamBold,
      TextSize = 13,
      TextWrapped = true,
      Text = "Exodus · " .. tostring(message),
    }) do
      label[key] = value
    end
    label.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius, corner.Parent = UDim.new(0, 10), label
    gui.Parent = parent
    task.delay(6, function()
      gui:Destroy()
    end)
  end)
end

-- HTTP ------------------------------------------------------------------------
local requestCandidates, seenCandidates = {}, {}
local function addCandidate(fn)
  if type(fn) == "function" and not seenCandidates[fn] then
    seenCandidates[fn] = true
    requestCandidates[#requestCandidates + 1] = fn
  end
end
addCandidate(envFn("request"))
addCandidate(envFn("http_request"))
addCandidate(envFn("syn.request"))
addCandidate(envFn("fluxus.request"))
addCandidate(envFn("http.request"))
addCandidate(function(options)
  return { StatusCode = 200, Body = game:HttpGet(options.Url) }
end)
addCandidate(function(options)
  return { StatusCode = 200, Body = HttpService:GetAsync(options.Url, true, options.Headers) }
end)

local cooldowns = type(_G.ExodusRequestCooldowns) == "table" and _G.ExodusRequestCooldowns or {}
_G.ExodusRequestCooldowns = cooldowns
local preferred = {}

local function headerValue(headers, expected)
  for key, value in pairs(type(headers) == "table" and headers or {}) do
    if string.lower(tostring(key)) == expected then
      return value
    end
  end
  return nil
end
local function rateLimited(code, headers, body)
  return code == 429
    or code == 403
      and (tonumber(headerValue(headers, "x-ratelimit-remaining")) == 0 or headerValue(headers, "retry-after") ~= nil or string
        .lower(tostring(body or ""))
        :find("rate limit", 1, true) ~= nil)
end

-- One GET through the first transport that answers; 429/rate-limit 403 puts
-- the host in cooldown so the 10s poll never hammers a limited host.
local function httpGet(url)
  local host = url:match("^https://([^/]+)") or ""
  local deadline = cooldowns[host] or 0
  if deadline > os.time() then
    return nil, "Aguardando limite HTTP", deadline - os.time()
  end
  local first = preferred[host] or 1
  local limit = os.clock() + CONFIG.REQUEST_TIMEOUT
  local reason, lastCode
  for offset = 0, #requestCandidates - 1 do
    if os.clock() >= limit then
      break
    end
    local index = (first + offset - 1) % #requestCandidates + 1
    local ok, response = pcall(requestCandidates[index], {
      Url = url,
      Method = "GET",
      Headers = { ["Cache-Control"] = "no-cache", Pragma = "no-cache" },
    })
    if not ok then
      reason = tostring(response)
      local code = tonumber(reason:match("[Hh][Tt][Tt][Pp]%s*:?%s*(%d%d%d)"))
      if code then
        response, ok = { StatusCode = code, Body = reason }, true
      end
    elseif type(response) == "string" and response ~= "" then
      response = { StatusCode = 200, Body = response }
    end
    if ok and type(response) == "table" then
      local code = tonumber(response.StatusCode or response.status_code or response.Status or response.status)
      local headers = response.Headers or response.headers
      local body = response.Body or response.body or response.ResponseBody
      if not code and type(body) == "string" and body ~= "" and response.Success ~= false then
        code = 200
      end
      if code and code >= 200 and code < 300 and type(body) == "string" and body ~= "" then
        preferred[host] = index
        return body
      end
      if code then
        lastCode, reason = code, "HTTP " .. code
        if rateLimited(code, headers, body) then
          local retry = tonumber(headerValue(headers, "retry-after")) or 5
          cooldowns[host] = os.time() + math.max(1, retry)
          return nil, reason, math.max(1, retry)
        end
        if code == 401 or code == 404 or code == 451 then
          return nil, reason
        end
      end
    end
  end
  return nil, reason or ("HTTP " .. tostring(lastCode or "sem status"))
end

-- Branch URLs sit behind CDN caches (raw ~minutes, jsDelivr @branch up to
-- hours), so a fresh push could take that long to show up. Resolve the
-- latest commit first and fetch dist at that immutable SHA: no cache can
-- serve an older revision for it. Branch URLs remain the fallback.
local function resolveLatestCommit()
  local url = "https://api.github.com/repos/" .. CONFIG.REPOSITORY .. "/commits/" .. CONFIG.BRANCH .. "?exodus_version=" .. HttpService:GenerateGUID(false)
  local body = httpGet(url)
  if not body then
    return nil
  end
  local ok, value = pcall(HttpService.JSONDecode, HttpService, body)
  if ok and type(value) == "table" and type(value.sha) == "string" and value.sha:match("^%x+$") then
    return value.sha
  end
  return nil
end

local function distURLs(path, commit)
  local query = "?exodus_version=" .. HttpService:GenerateGUID(false)
  if commit then
    return {
      "https://raw.githubusercontent.com/" .. CONFIG.REPOSITORY .. "/" .. commit .. "/" .. CONFIG.PROJECT_PATH .. path,
      "https://cdn.jsdelivr.net/gh/" .. CONFIG.REPOSITORY .. "@" .. commit .. "/" .. CONFIG.PROJECT_PATH .. path,
    }
  end
  return {
    "https://raw.githubusercontent.com/" .. CONFIG.REPOSITORY .. "/" .. CONFIG.BRANCH .. "/" .. CONFIG.PROJECT_PATH .. path .. query,
  }
end

local function fetchJSON(path, expectedRevision, commit)
  local reason, retryAfter
  for _, url in ipairs(distURLs(path, commit)) do
    local body, err, retry = httpGet(url)
    if body then
      local ok, value = pcall(HttpService.JSONDecode, HttpService, body)
      if ok and type(value) == "table" then
        if not expectedRevision or value.revision == expectedRevision then
          return value
        end
        err = "Runtime não corresponde ao índice (esperado " .. tostring(expectedRevision) .. ", recebido " .. tostring(value.revision) .. ")"
      else
        err = "JSON de distribuição inválido"
      end
    end
    reason, retryAfter = err, retry or retryAfter
  end
  return nil, reason, retryAfter
end

local function fetchIndex(commit)
  local index, reason, retry = fetchJSON(CONFIG.INDEX_PATH, nil, commit)
  if index and type(index.revision) ~= "string" then
    return nil, "Índice do runtime inválido", retry
  end
  return index, reason, retry
end

local function fetchBundle(revision, commit)
  local bundle, reason, retry = fetchJSON(CONFIG.BUNDLE_PATH, revision, commit)
  if bundle and type(bundle.modules) ~= "table" then
    return nil, "Runtime inválido", retry
  end
  return bundle, reason, retry
end

-- Module system ---------------------------------------------------------------
local workDeadline = os.clock() + 0.003
local function yieldWork()
  if os.clock() >= workDeadline then
    task.wait()
    workDeadline = os.clock() + 0.003
  end
end

local function makeImport(bundle)
  local cache, loading = {}, { stack = {} }
  local importModule
  importModule = function(id)
    if cache[id] ~= nil then
      return cache[id]
    end
    local source = bundle.modules[id]
    assert(type(source) == "string", "Módulo ausente no runtime: " .. tostring(id))
    assert(not loading[id], "Import circular: " .. table.concat(loading.stack, " -> ") .. " -> " .. id)
    local chunk, compileError = loadstringFn(source, id)
    assert(chunk, compileError)
    if setfenvFn then
      local env = setmetatable({ import = importModule }, { __index = chunkEnv })
      setfenvFn(chunk, env)
    end
    loading[id] = true
    loading.stack[#loading.stack + 1] = id
    local ok, module = xpcall(chunk, function(err)
      return debug.traceback(tostring(err), 2)
    end)
    loading[id] = nil
    table.remove(loading.stack)
    assert(ok, module)
    assert(type(module) == "table", id .. " não retornou uma tabela")
    cache[id] = module
    yieldWork()
    return module
  end
  return importModule
end

-- Session lifecycle -----------------------------------------------------------
local cachedBundle = type(_G.ExodusBundleCache) == "table" and _G.ExodusBundleCache or nil
local session, generation = nil, 0
local starting = false

local function entryURL()
  return "https://raw.githubusercontent.com/" .. CONFIG.REPOSITORY .. "/" .. CONFIG.BRANCH .. "/" .. CONFIG.PROJECT_PATH .. CONFIG.ENTRY_POINT
end

local function stopPrevious(reason)
  if session and session.active then
    local ok, err = pcall(session.close, reason or "restart")
    session = nil
    return ok, err
  end
  if type(_G.ExodusStop) == "function" then
    local ok, err = pcall(_G.ExodusStop)
    return ok, err
  end
  return true
end

local startWithBundle, pollLoop, reloadLatest
local handedOff = false

-- Self-update: the entry loader may be a stale cached copy, while the
-- bundle always carries modules["loader"] at the bundle revision. If the
-- running loader is not marked with this bundle's revision, hand off to
-- the bundle loader once and stop here. The marker is set BEFORE executing
-- it, so the new loader sees its own revision and never loops; the bundle
-- is cached first, so it does not download again. A missing/uncompilable
-- bundle loader keeps the current one running (with a warning) and marks
-- the revision so it does not warn on every poll. This runs on every
-- startWithBundle path, including the offline cached bundle.
local function maybeSelfUpdate(bundle)
  if _G.ExodusLoaderRevision == bundle.revision then
    return false
  end
  local source = bundle.modules and bundle.modules.loader
  if type(source) ~= "string" or not loadstringFn then
    warnLine("Bundle sem loader executável; seguindo com o loader atual.")
    _G.ExodusLoaderRevision = bundle.revision
    return false
  end
  local chunk, compileError = loadstringFn(source, "loader")
  if not chunk then
    warnLine("Loader do bundle não compilou (" .. tostring(compileError) .. "); seguindo com o loader atual.")
    _G.ExodusLoaderRevision = bundle.revision
    return false
  end
  if setfenvFn then
    setfenvFn(chunk, setmetatable({}, { __index = chunkEnv }))
  end
  _G.ExodusLoaderRevision = bundle.revision
  _G.ExodusBundleCache = bundle
  local ok, result = pcall(chunk)
  if not ok then
    warnLine("Falha ao executar o loader atualizado: " .. tostring(result):match("[^\n]+"))
    return false
  end
  return true
end

startWithBundle = function(bundle, reason)
  if maybeSelfUpdate(bundle) then
    handedOff = true
    return _G.ExodusSession or { active = true }
  end
  local importModule = makeImport(bundle)
  local registry = importModule("core/registry")
  local access = importModule("access")
  local player = Players.LocalPlayer
  local profile, selectError = registry.resolve(bundle.games, game.PlaceId, game.GameId, {
    userId = player and player.UserId,
    username = player and player.Name,
  }, access, importModule)
  if not profile then
    return nil, selectError
  end
  local stopped, stopError = stopPrevious(reason)
  if not stopped then
    return nil, "Falha ao parar a sessão anterior: " .. tostring(stopError)
  end
  generation += 1
  local mine = generation
  local transport = {
    import = importModule,
    revision = bundle.revision,
    entryURL = entryURL,
    yieldWork = yieldWork,
    reload = function()
      return reloadLatest()
    end,
  }
  local bootstrap = importModule("core/bootstrap")
  local newSession = bootstrap.start(bundle, profile, transport)
  session = newSession
  cachedBundle = bundle
  _G.ExodusBundleCache = bundle
  _G.ExodusLastLoadedRevision = bundle.revision
  task.spawn(pollLoop, mine)
  return newSession
end

-- Update polling: index every 10s; a new revision downloads once and waits
-- pending until updateBlocked() is false (checked every 1s, no redownload).
pollLoop = function(mine)
  local pending = nil
  while mine == generation and session and session.active do
    task.wait(CONFIG.POLL_SECONDS)
    if mine ~= generation or not session or not session.active then
      return
    end
    if session.config and session.config.get("AutoExecute") ~= true then
      pending = nil
      session.updateState = { phase = "disabled", interval = CONFIG.POLL_SECONDS }
      continue
    end
    if not pending then
      local index = fetchIndex()
      if index and index.revision ~= session.transport.revision then
        session.updateState = { phase = "downloading", revision = index.revision, interval = CONFIG.POLL_SECONDS }
        local bundle = fetchBundle(index.revision)
        if bundle then
          pending = bundle
        else
          session.updateState = { phase = "error", revision = index.revision, interval = CONFIG.POLL_SECONDS }
        end
      elseif index then
        session.updateState = { phase = "current", interval = CONFIG.POLL_SECONDS }
      end
    end
    if pending and mine == generation and session and session.active then
      session.updateState = { phase = "pending", revision = pending.revision, interval = CONFIG.POLL_SECONDS }
      while mine == generation and session and session.active and session.updateBlocked and session.updateBlocked() do
        task.wait(CONFIG.BLOCKER_SECONDS)
      end
      if mine ~= generation or not session or not session.active then
        return
      end
      if session.config and session.config.get("AutoExecute") ~= true then
        pending = nil
        continue
      end
      local bundle = pending
      pending = nil
      local ok, newSession, err = pcall(startWithBundle, bundle, "update")
      if not ok or not newSession then
        -- The old session is already closed at this point; surface it.
        errorToast("Falha ao aplicar atualização: " .. tostring(ok and err or newSession))
        return
      end
      return -- the new session spawned its own poll loop
    end
  end
end

reloadLatest = function()
  if starting then
    return false
  end
  task.spawn(function()
    local commit = resolveLatestCommit()
    local index, reason = fetchIndex(commit)
    local bundle = index and (cachedBundle and cachedBundle.revision == index.revision and cachedBundle or fetchBundle(index.revision, commit))
    if not bundle then
      errorToast("Falha ao recarregar: " .. tostring(reason or "runtime indisponível"))
      return
    end
    local ok, newSession, err = pcall(startWithBundle, bundle, "reload")
    if not ok or not newSession then
      errorToast("Falha ao recarregar: " .. tostring(ok and err or newSession))
    end
  end)
  return true
end

-- Startup ---------------------------------------------------------------------
local function waitForLocalPlayer()
  if Players.LocalPlayer then
    return true
  end
  local deadline = os.clock() + CONFIG.PLAYER_TIMEOUT
  repeat
    task.wait()
  until Players.LocalPlayer or os.clock() >= deadline
  return Players.LocalPlayer ~= nil
end

local Loader = {}
local retryCount = 0

function Loader.start()
  if starting then
    warnLine("Inicialização já em andamento. Aguarde o carregamento atual.")
    return true
  end
  if not loadstringFn then
    errorToast("executor sem loadstring")
    return false
  end
  if not waitForLocalPlayer() then
    errorToast("LocalPlayer indisponível")
    return false
  end
  starting = true
  local ok, newSession, err, retryAfter, retryable = xpcall(function()
    -- Execution always runs the latest version: resolve the newest commit
    -- and fetch dist at that SHA, never a CDN-cached branch copy.
    local commit = resolveLatestCommit()
    local index, indexError, retry = fetchIndex(commit)
    if not index and commit then
      index, indexError, retry = fetchIndex()
    end
    if not index then
      -- Offline/rate-limited with a cached bundle: run what we have.
      if cachedBundle then
        warnLine("Índice indisponível (" .. tostring(indexError) .. "); usando runtime em cache.")
        return startWithBundle(cachedBundle, "restart")
      end
      return nil, indexError, retry, true
    end
    local bundle = cachedBundle and cachedBundle.revision == index.revision and cachedBundle or nil
    if not bundle then
      local bundleError
      bundle, bundleError, retry = fetchBundle(index.revision, commit)
      if not bundle and commit then
        bundle, bundleError, retry = fetchBundle(index.revision)
      end
      if not bundle then
        return nil, bundleError, retry, true
      end
    end
    return startWithBundle(bundle, "restart")
  end, function(message)
    return debug.traceback(tostring(message), 2)
  end)
  starting = false
  if ok and newSession then
    retryCount = 0
    if not handedOff then
      print("Exodus: Initialized.")
    end
    return true
  end
  local reason = ok and err or newSession
  -- Only network/fetch failures retry: a code error will not fix itself.
  if not (ok and retryable) then
    errorToast("Falha ao carregar: " .. tostring(reason):match("[^\n]+"))
    return false
  end
  retryCount += 1
  if retryCount > CONFIG.MAX_START_RETRIES then
    errorToast("Falha ao carregar: " .. tostring(reason):match("[^\n]+"))
    return false
  end
  local delay = retryAfter and math.min(60, retryAfter) or math.min(60, 5 * 2 ^ (retryCount - 1))
  warnLine(("Erro: %s; nova tentativa em %ds."):format(tostring(reason):match("[^\n]+"), math.ceil(delay)))
  task.delay(delay, Loader.start)
  return false
end

Loader.start()

return Loader
