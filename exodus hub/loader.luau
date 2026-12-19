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
local function httpGet(url, extraHeaders)
  local host = url:match("^https://([^/]+)") or ""
  local deadline = cooldowns[host] or 0
  if deadline > os.time() then
    return nil, "Aguardando limite HTTP", deadline - os.time()
  end
  local headers = { ["Cache-Control"] = "no-cache", Pragma = "no-cache" }
  for key, value in pairs(extraHeaders or {}) do
    headers[key] = value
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
      Headers = headers,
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
  local body = httpGet(url, { ["User-Agent"] = "Exodus-Hub", Accept = "application/vnd.github+json" })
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
    "https://cdn.jsdelivr.net/gh/" .. CONFIG.REPOSITORY .. "@" .. CONFIG.BRANCH .. "/" .. CONFIG.PROJECT_PATH .. path,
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

-- Load scheduler --------------------------------------------------------------
-- Work is sliced by a dynamic time budget: at most `budget` seconds of
-- loading per frame, then yield. The budget adapts to the measured frame:
-- if resuming took long (the game is busy / frame dropped), shrink it so
-- loading never causes a freeze; if frames are cheap, grow it so the load
-- finishes almost instantly. Essential work runs first in program order;
-- everything after the present is already deferred by the bootstrap.
local budget = 0.004
local workDeadline = os.clock() + budget
local function yieldWork()
  local now = os.clock()
  if now < workDeadline then
    return
  end
  task.wait()
  local resumed = os.clock()
  local frame = resumed - now
  if frame > 0.025 then
    budget = math.max(0.002, budget * 0.7)
  elseif frame < 0.018 then
    budget = math.min(0.008, budget * 1.25)
  end
  workDeadline = resumed + budget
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
-- Fallback rule: a new bundle only replaces the old session after its
-- bootstrap is fully up. The old session keeps running during the
-- attempt, and cache/marker only move on success -- a crashing bundle
-- therefore leaves the previous session (or, if it is already gone,
-- the previous cached bundle) running instead of a dead hub with the
-- broken revision cached as if it had worked.
local cachedBundle = type(_G.ExodusBundleCache) == "table" and _G.ExodusBundleCache or nil
local session, generation = nil, 0
local starting, reloading = false, false
local failedRevision = nil -- poll never retries a revision that crashed; manual reload/exec does
local checkImmediately = false -- exec from cache: verify for updates right after present
local handedOff = false

local function entryURL()
  return "https://raw.githubusercontent.com/" .. CONFIG.REPOSITORY .. "/" .. CONFIG.BRANCH .. "/" .. CONFIG.PROJECT_PATH .. CONFIG.ENTRY_POINT
end

local function liveSession()
  if session and session.active then
    return session
  end
  local global = _G.ExodusSession
  if type(global) == "table" and global.active then
    return global
  end
  return nil
end

local function closeSession(target, reason)
  if not target then
    return true
  end
  if type(target.close) == "function" then
    return pcall(target.close, reason)
  end
  if type(_G.ExodusStop) == "function" then
    return pcall(_G.ExodusStop)
  end
  return true
end

local function firstLine(value)
  return tostring(value):match("[^\n]+") or tostring(value)
end

local startWithBundle, pollLoop, reloadLatest

-- Self-update: the entry loader may be a stale cached copy, while the
-- bundle always carries modules["loader"] at the bundle revision. If
-- the running loader is not marked with this bundle's revision, hand
-- off to the bundle loader once. Marker/cache are set before running
-- it (so it neither loops nor downloads again) but restored if it
-- does not come up: they only stay moved after a successful boot.
-- Returns session, status ("up" | "fallback"), or false when there is
-- no handoff to make, or nil, error when the handoff crashed with no
-- live session left (the caller then tries this loader directly).
local function maybeSelfUpdate(bundle)
  if _G.ExodusLoaderRevision == bundle.revision then
    return false
  end
  local source = bundle.modules and bundle.modules.loader
  if type(source) ~= "string" or not loadstringFn then
    warnLine("Bundle sem loader executável; seguindo com o loader atual.")
    return false
  end
  local chunk, compileError = loadstringFn(source, "loader")
  if not chunk then
    warnLine("Loader do bundle não compilou (" .. tostring(compileError) .. "); seguindo com o loader atual.")
    return false
  end
  if setfenvFn then
    setfenvFn(chunk, setmetatable({}, { __index = chunkEnv }))
  end
  local previousMarker, previousCache = _G.ExodusLoaderRevision, _G.ExodusBundleCache
  local previousSession = liveSession()
  _G.ExodusLoaderRevision = bundle.revision
  _G.ExodusBundleCache = bundle
  _G.ExodusHandoffRevision = bundle.revision
  _G.ExodusHandoffAt = os.time()
  local ok, result = pcall(chunk)
  _G.ExodusHandoffRevision, _G.ExodusHandoffAt = nil, nil
  local current = liveSession()
  if current and current.transport and current.transport.revision == bundle.revision then
    handedOff = true
    return current, "up"
  end
  _G.ExodusLoaderRevision, _G.ExodusBundleCache = previousMarker, previousCache
  if current then
    -- The new loader fell back to the previous session/bundle itself.
    handedOff = current ~= previousSession
    warnLine("Atualização não subiu; mantendo a sessão anterior.")
    return current, "fallback"
  end
  warnLine("Falha ao executar o loader atualizado: " .. firstLine(ok and "sessão não subiu" or result))
  return nil, ok and "loader atualizado não subiu" or result
end

-- One bootstrap attempt. The previous session is closed only after
-- the new one is up; on crash the globals point back at it.
local function tryStart(bundle, reason, options)
  options = options or {}
  if not options.skipSelfUpdate then
    local handed, status = maybeSelfUpdate(bundle)
    if handed then
      if status == "up" then
        cachedBundle = bundle
      end
      return handed, status
    elseif handed == nil then
      warnLine("Tentando subir o bundle com o loader atual.")
    end
  end
  local previousSession = liveSession()
  local ok, newSession = xpcall(function()
    local importModule = makeImport(bundle)
    local registry = importModule("core/registry")
    local access = importModule("access")
    local player = Players.LocalPlayer
    local profile, selectError = registry.resolve(bundle.games, game.PlaceId, game.GameId, {
      userId = player and player.UserId,
      username = player and player.Name,
    }, access, importModule)
    assert(profile, selectError)
    if previousSession and previousSession.snapshotSettings then
      pcall(previousSession.snapshotSettings)
    end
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
    return bootstrap.start(bundle, profile, transport)
  end, function(err)
    return debug.traceback(tostring(err), 2)
  end)
  if not ok or not newSession then
    if previousSession and previousSession.active then
      _G.ExodusSession = previousSession
      _G.ExodusStop = previousSession.stopHandle
      if previousSession.refreshNamespace then
        pcall(previousSession.refreshNamespace)
      end
    end
    return nil, ok and "bootstrap não retornou sessão" or newSession
  end
  -- Up: only now close the old session and move cache/marker.
  if previousSession and previousSession ~= newSession and previousSession.active then
    closeSession(previousSession, "superseded")
  end
  session = newSession
  generation += 1
  local mine = generation
  cachedBundle = bundle
  _G.ExodusBundleCache = bundle
  _G.ExodusLoaderRevision = bundle.revision
  _G.ExodusLastLoadedRevision = bundle.revision
  if failedRevision == bundle.revision then
    failedRevision = nil
  end
  local immediate = checkImmediately
  checkImmediately = false
  task.spawn(pollLoop, mine, immediate)
  return newSession, "up"
end

startWithBundle = function(bundle, reason, options)
  options = options or {}
  local previousBundle, previousSession = cachedBundle, liveSession()
  local ok, newSession, status = pcall(tryStart, bundle, reason, options)
  if ok and newSession then
    if status == "fallback" then
      failedRevision = bundle.revision
      session = newSession
    end
    return newSession, status
  end
  local err = ok and status or newSession
  failedRevision = bundle.revision
  warnLine("Runtime " .. tostring(bundle.revision):sub(1, 8) .. " não subiu (" .. firstLine(err) .. "); voltando ao anterior.")
  -- Old session still alive and its UI was not animated out: keep it
  -- exactly as it was. Cache/marker never moved.
  if previousSession and previousSession.active and not options.forceRestart then
    session = previousSession
    _G.ExodusBundleCache = previousBundle
    return previousSession, "fallback"
  end
  -- Old session gone (or UI already animated out for reload): run
  -- the previous cached bundle fresh. On a forced restart the same
  -- cached bundle is the fallback; otherwise it must differ from
  -- the one that just crashed.
  if previousBundle and not options.isFallback and (options.forceRestart or previousBundle.revision ~= bundle.revision) then
    if previousSession and previousSession.active then
      if previousSession.snapshotSettings then
        pcall(previousSession.snapshotSettings)
      end
      closeSession(previousSession, "restart")
    end
    local fallbackSession, fallbackStatus = startWithBundle(previousBundle, reason, { skipSelfUpdate = true, isFallback = true })
    if fallbackSession then
      return fallbackSession, "fallback"
    end
    return nil, tostring(err) .. " | fallback: " .. tostring(fallbackStatus)
  end
  return nil, err
end

-- Update polling: index every 10s; a new revision downloads once and waits
-- pending until updateBlocked() is false (checked every 1s, no redownload).
-- A revision that crashed on apply is not retried by the poll.
pollLoop = function(mine, immediate)
  local pending, notifiedPending = nil, false
  while mine == generation and session and session.active do
    task.wait(immediate and 0 or CONFIG.POLL_SECONDS)
    immediate = false
    if mine ~= generation or not session or not session.active then
      return
    end
    local autoOk, autoExecute = pcall(function()
      return session.config and session.config.get("AutoExecute")
    end)
    if autoOk and autoExecute ~= true then
      pending = nil
      session.updateState = { phase = "disabled", interval = CONFIG.POLL_SECONDS }
      continue
    end
    if not pending then
      local index = fetchIndex()
      if index and index.revision ~= session.transport.revision and index.revision ~= failedRevision then
        session.updateState = { phase = "downloading", revision = index.revision, interval = CONFIG.POLL_SECONDS }
        local bundle = fetchBundle(index.revision)
        if bundle then
          pending = bundle
        else
          session.updateState = { phase = "error", revision = index.revision, interval = CONFIG.POLL_SECONDS }
        end
      elseif index and index.revision == failedRevision then
        session.updateState = { phase = "error", revision = index.revision, interval = CONFIG.POLL_SECONDS }
      elseif index then
        session.updateState = { phase = "current", interval = CONFIG.POLL_SECONDS }
      end
    end
    if pending and mine == generation and session and session.active then
      session.updateState = { phase = "pending", revision = pending.revision, interval = CONFIG.POLL_SECONDS }
      while mine == generation and session and session.active and session.updateBlocked do
        local blockedOk, blocked = pcall(session.updateBlocked)
        if not blockedOk or not blocked then
          break
        end
        if not notifiedPending then
          notifiedPending = true
          if session.notify then
            pcall(session.notify, "Atualização agendada", "Baixada. Aplica quando sair da partida.", { duration = 4 })
          end
        end
        task.wait(CONFIG.BLOCKER_SECONDS)
      end
      notifiedPending = false
      if mine ~= generation or not session or not session.active then
        return
      end
      local stillOk, stillAuto = pcall(function()
        return session.config and session.config.get("AutoExecute")
      end)
      if stillOk and stillAuto ~= true then
        pending = nil
        continue
      end
      local bundle, applyingSession = pending, session
      pending = nil
      local newSession, status = startWithBundle(bundle, "update")
      if not newSession then
        errorToast("Falha ao aplicar atualização: " .. firstLine(status))
        return
      end
      if newSession == applyingSession and session.active then
        -- Update crashed, previous session kept: keep polling (the
        -- failed revision itself is skipped until manual reload).
        session.updateState = { phase = "error", revision = bundle.revision, interval = CONFIG.POLL_SECONDS }
        continue
      end
      return -- the new session spawned its own poll loop
    end
  end
end

-- Reload: the closing animation plays first, over everything; only
-- then does the fetch/start happen. If anything fails after the UI
-- animated out, the cached bundle restarts fresh so the hub comes
-- back instead of staying invisible.
reloadLatest = function()
  if starting or reloading then
    return false
  end
  reloading = true
  local proceeded = false
  local function proceed()
    if proceeded then
      return
    end
    proceeded = true
    task.spawn(function()
      failedRevision = nil
      local commit = resolveLatestCommit()
      local index, reason = fetchIndex(commit)
      if not index and commit then
        index, reason = fetchIndex()
      end
      local bundle = index and (cachedBundle and cachedBundle.revision == index.revision and cachedBundle or fetchBundle(index.revision, commit))
      if index and not bundle and commit then
        bundle = fetchBundle(index.revision)
      end
      if not bundle then
        if cachedBundle then
          local restored = startWithBundle(cachedBundle, "reload", { skipSelfUpdate = true, isFallback = true, forceRestart = true })
          if restored then
            reloading = false
            return
          end
        end
        errorToast("Falha ao recarregar: " .. tostring(reason or "runtime indisponível"))
        reloading = false
        return
      end
      local newSession, err = startWithBundle(bundle, "reload", { forceRestart = true })
      if not newSession then
        errorToast("Falha ao recarregar: " .. firstLine(err))
      end
      reloading = false
    end)
  end
  local current = liveSession()
  if current and current.view and current.view.closeAnimated then
    local ok = pcall(current.view.closeAnimated, proceed)
    if ok then
      task.delay(2, proceed) -- safety: an old view may never call done
    else
      proceed()
    end
  else
    proceed()
  end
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
  failedRevision = nil -- a fresh execution retries even a crashed revision
  -- Handoff from the previous loader: this bundle was just downloaded and
  -- verified; do not repeat the commit/index round-trips.
  if cachedBundle and _G.ExodusHandoffRevision == cachedBundle.revision and os.time() - (_G.ExodusHandoffAt or 0) <= 30 then
    local okHandoff, sessionHandoff = pcall(startWithBundle, cachedBundle, "restart", { skipSelfUpdate = true })
    starting = false
    if okHandoff and sessionHandoff then
      retryCount = 0
      return true
    end
    starting = true
  end
  -- Instant start: a cached bundle is the last revision that booted fine.
  -- Run it now (no HTTP on the critical path) and check for a newer
  -- revision immediately after present; the update downloads in the
  -- background and applies when the game does not block it.
  if cachedBundle and not liveSession() and _G.ExodusLoaderRevision == cachedBundle.revision then
    checkImmediately = true
    local okCached, sessionCached = pcall(startWithBundle, cachedBundle, "restart", { skipSelfUpdate = true })
    starting = false
    if okCached and sessionCached then
      retryCount = 0
      if not handedOff then
        print("Exodus: Initialized.")
      end
      return true
    end
    checkImmediately = false
    starting = true
  end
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
        return startWithBundle(cachedBundle, "restart", { skipSelfUpdate = true })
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
        if cachedBundle then
          warnLine("Runtime novo indisponível (" .. tostring(bundleError) .. "); usando runtime em cache.")
          return startWithBundle(cachedBundle, "restart", { skipSelfUpdate = true })
        end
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
