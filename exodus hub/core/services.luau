-- [[ services ]]
-- Session services that are not features: auto-execute, update status,
-- session/game/server information (including server location) and the
-- server actions behind the settings page. The loader owns update polling;
-- this module only exposes its status and manual reload.
--!optimize 2

local Env = import("core/env")
local Character = import("core/character")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Services = {}

local function text(value)
  if value == nil then
    return nil
  end
  local content = tostring(value)
  return content:match("%S") and content or nil
end

local function escape(value)
  return (tostring(value):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub("\"", "&quot;"))
end

-- Auto-execute --------------------------------------------------------------
-- Settings live in "Exodus Hub/auto_execute.json" (+ the bootstrap script
-- next to it), exactly as before; the two config keys are session-only
-- reflections of that file.
local function createAutoExecute(session)
  local config, diagnostics = session.config, session.diagnostics
  local settings = { allGames = false, games = {} }
  local queue, startupDirectory, channel, syncing, armed = nil, nil, nil, false, false
  local mode = "Desativado"
  local PATH, SCRIPT = "Exodus Hub/auto_execute.json", "Exodus Hub/auto_execute.luau"

  local function gameKey()
    return game.GameId ~= 0 and game.GameId ~= nil and ("u:" .. tostring(game.GameId)) or ("p:" .. tostring(game.PlaceId))
  end
  local function anyEnabled()
    return settings.allGames or next(settings.games) ~= nil
  end
  local function filesAvailable()
    return Env.fn("readfile") and Env.fn("writefile") and Env.fn("isfile") and Env.fn("isfolder") and Env.fn("makefolder")
  end

  -- The bootstrap script is a standalone chunk the executor runs on join /
  -- teleport, so it necessarily speaks executor globals directly.
  local function bootstrapSource()
    return [[local env = type(getgenv) == "function" and getgenv() or _G
if env.ExodusAutoExecuteStarted then return end
if game.PlaceId == 0 and not game:IsLoaded() then game.Loaded:Wait() end
local ok, state = pcall(function() return game:GetService("HttpService"):JSONDecode(readfile("Exodus Hub/auto_execute.json")) end)
if not ok or type(state) ~= "table" then return end
if state.allGames ~= true and (type(state.games) ~= "table" or next(state.games) == nil) then return end
local key = game.GameId ~= 0 and game.GameId ~= nil and ("u:" .. tostring(game.GameId)) or ("p:" .. tostring(game.PlaceId))
local allowed = state.allGames == true or (type(state.games) == "table" and state.games[key] == true)
if not allowed then
  local queue = env.queue_on_teleport or env.queueonteleport or (env.syn and env.syn.queue_on_teleport) or (env.fluxus and env.fluxus.queue_on_teleport)
  if type(queue) == "function" then pcall(queue, readfile("Exodus Hub/auto_execute.luau")) end
  return
end
if type(state.entryURL) ~= "string" or not state.entryURL:match("^https://raw%.githubusercontent%.com/") then return end
env.ExodusAutoExecuteStarted = true
local attempt = 0
local function start()
  local valid, current = pcall(function() return game:GetService("HttpService"):JSONDecode(readfile("Exodus Hub/auto_execute.json")) end)
  if not valid or type(current) ~= "table" or not (current.allGames == true or (type(current.games) == "table" and current.games[key] == true)) then
    env.ExodusAutoExecuteStarted = nil
    return
  end
  local success, reason = pcall(function()
    local url = current.entryURL or state.entryURL
    local received, source = pcall(game.HttpGet, game, url .. "?exodus_start=" .. tostring(os.time()), true)
    local chunk, failure
    if received and type(source) == "string" and source ~= "" then
      chunk, failure = loadstring(source)
      if chunk then env.ExodusCachedLoader = { url = url, source = source } end
    else failure = source end
    if not chunk and type(env.ExodusCachedLoader) == "table" and env.ExodusCachedLoader.url == url then
      chunk, failure = loadstring(env.ExodusCachedLoader.source)
    end
    assert(chunk, failure or "Falha ao baixar o loader")
    chunk()
  end)
  if success then return end
  attempt += 1
  local delay = math.min(60, 5 * 2 ^ math.min(attempt - 1, 4))
  if delay > 5 then
    warn("[Exodus Auto Execute] Erro: " .. tostring(reason) .. "; nova tentativa em " .. delay .. "s.")
    pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", {Title="Exodus · Erro", Text="Falha ao carregar. Nova tentativa em " .. delay .. "s.", Duration=5}) end)
  end
  task.delay(delay, start)
end
start()
]]
  end

  local function sync()
    if not channel then
      return
    end
    if not filesAvailable() then
      mode = "Executor sem persistência"
      return false
    end
    local isfolder, makefolder, writefile, isfile = Env.fn("isfolder"), Env.fn("makefolder"), Env.fn("writefile"), Env.fn("isfile")
    if not isfolder("Exodus Hub") then
      makefolder("Exodus Hub")
    end
    settings.entryURL = channel.entryURL()
    settings.revision = channel.revision
    writefile(PATH, HttpService:JSONEncode(settings))
    local source = bootstrapSource()
    writefile(SCRIPT, source)
    if startupDirectory then
      if not isfolder(startupDirectory) then
        makefolder(startupDirectory)
      end
      if anyEnabled() then
        if not pcall(writefile, startupDirectory .. "/ExodusHub.luau", source) then
          startupDirectory = nil
        end
      else
        local delfile = Env.fn("delfile")
        if delfile and isfile(startupDirectory .. "/ExodusHub.luau") then
          pcall(delfile, startupDirectory .. "/ExodusHub.luau")
        end
      end
    end
    if anyEnabled() and queue and not armed then
      queue(source)
      armed = true
    end
    mode = not anyEnabled() and "Desativado"
      or (startupDirectory and "Ao entrar e após teleporte" or (queue and "Após teleporte; inicializador salvo" or "Inicializador salvo"))
    return true
  end

  local autoExecute = {}
  function autoExecute.setup()
    queue = Env.fn("queue_on_teleport", "queueonteleport", "syn.queue_on_teleport", "fluxus.queue_on_teleport")
    startupDirectory = nil
    local directoryAPI = Env.fn("getautoexecpath", "getautoexecfolder")
    if directoryAPI then
      local ok, path = pcall(directoryAPI)
      if ok and type(path) == "string" and path ~= "" then
        startupDirectory = path
      end
    else
      local delta = Env.get("delta")
      if type(delta) == "table" and type(delta.AddTab) == "function" then
        startupDirectory = "DeltaPlugins"
      end
    end
    settings = { allGames = false, games = {} }
    if filesAvailable() then
      local ok, saved = pcall(function()
        if Env.fn("isfile")(PATH) then
          return HttpService:JSONDecode(Env.fn("readfile")(PATH))
        end
      end)
      if ok and type(saved) == "table" and type(saved.games) == "table" then
        settings.allGames = saved.allGames == true
        for key, value in pairs(saved.games) do
          if type(key) == "string" and value == true then
            settings.games[key] = true
          end
        end
      end
    end
    config.set({ AutoExecuteOnJoin = settings.allGames or settings.games[gameKey()] == true, AutoExecuteAllGames = settings.allGames })
    session.scope.add(config.observe({ "AutoExecuteOnJoin", "AutoExecuteAllGames" }, function(changes)
      if syncing then
        return
      end
      local previous = { allGames = settings.allGames, games = table.clone(settings.games), entryURL = settings.entryURL }
      if config.get("AutoExecuteOnJoin") ~= true then
        if settings.allGames then
          settings.games = {}
        end
        settings.allGames = false
        settings.games[gameKey()] = nil
      elseif changes.AutoExecuteAllGames ~= nil then
        settings.allGames = changes.AutoExecuteAllGames == true
        if not settings.allGames then
          settings.games = { [gameKey()] = true }
        end
      else
        settings.games[gameKey()] = true
        settings.allGames = config.get("AutoExecuteAllGames") == true
      end
      local ok, result = pcall(sync)
      if not ok or result == false then
        diagnostics.record("AutoExecute", ok and mode or result)
        settings = previous
        if filesAvailable() then
          pcall(function()
            Env.fn("writefile")(PATH, HttpService:JSONEncode(previous))
          end)
        end
      end
      syncing = true
      config.set({ AutoExecuteOnJoin = settings.allGames or settings.games[gameKey()] == true, AutoExecuteAllGames = settings.allGames })
      syncing = false
    end))
  end

  function autoExecute.start(transport)
    channel = transport
    if anyEnabled() then
      local ok, reason = pcall(sync)
      if not ok then
        diagnostics.record("AutoExecute", reason)
      end
    end
    return true
  end

  function autoExecute.getStatus()
    return { mode = mode, startup = startupDirectory ~= nil, teleport = queue ~= nil }
  end

  return autoExecute
end

-- Server location -----------------------------------------------------------
local regions = {
  AMS = { "Países Baixos", "Amsterdã" },
  BOM = { "Índia", "Mumbai" },
  CDG = { "França", "Paris" },
  DFW = { "Estados Unidos", "Dallas" },
  FRA = { "Alemanha", "Frankfurt" },
  GRU = { "Brasil", "São Paulo" },
  HKG = { "Hong Kong", "Hong Kong" },
  IAD = { "Estados Unidos", "Ashburn" },
  LAX = { "Estados Unidos", "Los Angeles" },
  LHR = { "Reino Unido", "Londres" },
  MIA = { "Estados Unidos", "Miami" },
  NRT = { "Japão", "Tóquio" },
  ORD = { "Estados Unidos", "Chicago" },
  SEA = { "Estados Unidos", "Seattle" },
  SIN = { "Singapura", "Singapura" },
  SJC = { "Estados Unidos", "San Jose" },
  SYD = { "Austrália", "Sydney" },
  WAW = { "Polônia", "Varsóvia" },
}

local function publicIP(value)
  if type(value) ~= "string" then
    return nil
  end
  local ip = value:match("^(%d+%.%d+%.%d+%.%d+)[|:]?%d*$")
  if not ip then
    return nil
  end
  local octets = {}
  for part in ip:gmatch("%d+") do
    local n = tonumber(part)
    if not n or n > 255 then
      return nil
    end
    octets[#octets + 1] = n
  end
  local a, b = octets[1], octets[2]
  if
    a == 0
    or a == 10
    or a == 127
    or a >= 224
    or (a == 100 and b >= 64 and b <= 127)
    or (a == 169 and b == 254)
    or (a == 172 and b >= 16 and b <= 31)
    or (a == 192 and b == 168)
    or (a == 192 and b == 0)
    or (a == 198 and (b == 18 or b == 19 or b == 51))
    or (a == 203 and b == 0)
  then
    return nil
  end
  return ip
end

local function createLocation(session)
  local scope = session.scope.child()
  local result, failure = {}, nil
  local status = { state = "reading", source = nil, error = nil }
  local location = {}

  local function attribute(object, name)
    local ok, value = pcall(function()
      local current = object:GetAttribute(name)
      if current ~= nil then
        return current
      end
      local child = object:FindFirstChild(name)
      return child and child:IsA("StringValue") and child.Value or nil
    end)
    return ok and text(value) or nil
  end
  local function confirmed()
    return result.country ~= nil and result.estimated ~= true
  end
  local function readMetadata()
    local value = {}
    local ok, code = pcall(function()
      return game.ServerRegion
    end)
    local native = ok and text(code) and regions[string.upper(code)]
    if native then
      value = { country = native[1], city = native[2], source = "Região publicada pelo servidor" }
    end
    for _, root in ipairs({ game, workspace, game:GetService("ReplicatedStorage") }) do
      local objects = { root }
      for _, name in ipairs({ "ServerInfo", "ServerInformation", "ServerData" }) do
        local container = root:FindFirstChild(name)
        if container then
          objects[#objects + 1] = container
        end
      end
      for _, object in ipairs(objects) do
        value.country, value.city = value.country or attribute(object, "ServerCountry"), value.city or attribute(object, "ServerCity")
        local region = attribute(object, "ServerRegion")
        local mapped = region and regions[string.upper(region)]
        if mapped then
          value.country, value.city = value.country or mapped[1], value.city or mapped[2]
        end
      end
    end
    if value.country then
      value.source = value.source or "Informação publicada pelo jogo"
      result, failure, status.state, status.source = value, nil, "ready", value.source
    end
  end
  pcall(readMetadata)
  local cached = _G.ExodusServerLocationCache
  if
    not confirmed()
    and type(cached) == "table"
    and cached.placeId == game.PlaceId
    and cached.jobId == game.JobId
    and type(cached.expires) == "number"
    and cached.expires > os.time()
    and type(cached.value) == "table"
  then
    result, status.state = table.clone(cached.value), "ready"
  end

  local function fetch(url)
    local request = Env.fn("request", "http_request", "syn.request", "fluxus.request", "http.request")
    if request then
      local ok, response = pcall(request, { Url = url, Method = "GET", Timeout = 5 })
      if ok and type(response) == "table" then
        local code = tonumber(response.StatusCode or response.status_code)
        local body = response.Body or response.body or response.ResponseBody
        if (not code or code >= 200 and code < 300) and type(body) == "string" then
          return body
        end
        if code == 429 then
          return nil, "HTTP 429"
        end
      end
    end
    local ok, body = pcall(function()
      return game:HttpGet(url)
    end)
    if ok and type(body) == "string" then
      return body
    end
    return nil, tostring(body)
  end

  local peer, attempted, worker = nil, nil, nil
  local function resolve(value)
    local ip = publicIP(value)
    if not scope.alive or not ip then
      return
    end
    peer = ip
    if confirmed() or result.country or worker or attempted == ip then
      return
    end
    attempted, status.state = ip, "looking-up"
    worker = scope.defer(function()
      local found
      for _, url in ipairs({ "https://ipwho.is/" .. ip, "https://ipapi.co/" .. ip .. "/json/" }) do
        if not scope.alive or confirmed() then
          break
        end
        local body, err = fetch(url)
        if not scope.alive then
          return
        end
        if body then
          local ok, data = pcall(function()
            return HttpService:JSONDecode(body)
          end)
          if ok and type(data) == "table" and (data.ip or data.query) == ip and data.success ~= false and not data.error then
            local country = text(data.country_name) or text(data.country)
            if country then
              found = { country = country, city = text(data.city), estimated = true, source = "Localização aproximada do ponto de conexão do servidor" }
              break
            end
          end
          err = "Resposta de geolocalização inválida"
        end
        status.error = tostring(err)
      end
      worker = nil
      if not scope.alive or confirmed() then
        return
      end
      if found then
        result, failure, status.state, status.source, status.error = found, nil, "ready", found.source, nil
        _G.ExodusServerLocationCache = { placeId = game.PlaceId, jobId = game.JobId, expires = os.time() + 600, value = table.clone(found) }
      else
        status.state, failure = "unavailable", "Não foi possível consultar o país do servidor."
      end
    end)
  end

  local current = false
  local function readLog(message)
    if type(message) ~= "string" then
      return
    end
    local job = message:match("[Jj]oining game ['\"]([^'\"]+)['\"]")
    if job then
      current = job == game.JobId
    end
    if type(game.JobId) == "string" and game.JobId ~= "" and message:find(game.JobId, 1, true) then
      current = true
    end
    if not current then
      return
    end
    local address = message:match("UDMUX Address%s*=%s*(%d+%.%d+%.%d+%.%d+)")
      or message:match("[Cc]onnecting to UDMUX server%s+(%d+%.%d+%.%d+%.%d+)")
      or message:match("[Cc]onnection accepted from%s+(%d+%.%d+%.%d+%.%d+)")
    if address then
      resolve(address)
    end
  end
  pcall(function()
    scope.connect(game:GetService("NetworkClient").ConnectionAccepted, resolve)
  end)
  pcall(function()
    local logs = game:GetService("LogService")
    scope.connect(logs.MessageOut, readLog)
    for _, entry in ipairs(logs:GetLogHistory()) do
      readLog(entry.message or entry.Message)
    end
  end)
  for _, service in ipairs({ "Workspace", "ReplicatedStorage" }) do
    local object = game:GetService(service)
    for _, name in ipairs({ "ServerCountry", "ServerCity", "ServerRegion" }) do
      scope.connect(object:GetAttributeChangedSignal(name), readMetadata)
    end
    scope.connect(object.ChildAdded, function(child)
      if
        child.Name == "ServerInfo"
        or child.Name == "ServerInformation"
        or child.Name == "ServerData"
        or child.Name == "ServerRegion"
        or child.Name == "ServerCountry"
      then
        pcall(readMetadata)
      end
    end)
  end
  scope.delay(8, function()
    if not result.country and not worker then
      failure, status.state = "O cliente não expôs a localização do servidor.", "unavailable"
    end
  end)
  local retries = 0
  local function retry()
    if not scope.alive or result.country or retries >= 2 then
      return
    end
    retries += 1
    pcall(readMetadata)
    if peer and not worker then
      attempted = nil
      resolve(peer)
    end
    if not result.country then
      scope.delay(30, retry)
    end
  end
  scope.delay(30, retry)
  scope.add(function()
    status.state = "stopped"
  end)

  function location.snapshot()
    return table.clone(result), failure
  end
  function location.getStatus()
    return table.clone(status)
  end
  return location
end

-- Information ---------------------------------------------------------------
local function createInfo(session, location)
  local scope = session.scope.child()
  local profile, player = session.profile, Players.LocalPlayer
  local values, errors = { username = player.Name, hubVersion = session.version, gameVersion = profile.version }, {}
  local translate = function(value)
    return value
  end

  local developers, seen = {}, {}
  local function developer(name)
    name = text(name)
    if name and not seen[string.lower(name)] then
      seen[string.lower(name)] = true
      developers[#developers + 1] = name
    end
  end
  developer(session.author)
  for _, name in ipairs(profile.developers or {}) do
    developer(name)
  end
  values.developers = developers

  local identify = Env.fn("identifyexecutor", "getexecutorname")
  if identify then
    local ok, name, build = pcall(identify)
    if ok and text(name) then
      values.executor = name .. (text(build) and (" " .. tostring(build)) or "")
    end
  end
  if not values.executor then
    errors.executor = "Executor: identificação bloqueada."
  end
  local okClient, client = pcall(function()
    return version()
  end)
  if okClient then
    values.clientVersion = text(client)
  end
  if not values.clientVersion then
    errors.clientVersion = "Roblox: não foi possível obter a versão."
  end

  scope.defer(function()
    local ok, info = pcall(function()
      return game:GetService("MarketplaceService"):GetProductInfoAsync(game.PlaceId, Enum.InfoType.Asset)
    end)
    if not ok then
      ok, info = pcall(function()
        return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId, Enum.InfoType.Asset)
      end)
    end
    if not scope.alive then
      return
    end
    if not ok or type(info) ~= "table" then
      ok, info = pcall(function()
        local body = game:HttpGet("https://games.roblox.com/v1/games?universeIds=" .. tostring(game.GameId))
        local data = HttpService:JSONDecode(body).data[1]
        assert(type(data) == "table", "Game metadata missing")
        return { Name = data.name, Creator = { Name = data.creator.name, CreatorType = data.creator.type, CreatorTargetId = data.creator.id } }
      end)
      if not scope.alive then
        return
      end
    end
    local creator = ok and type(info) == "table" and info.Creator or {}
    local id = creator.CreatorTargetId or creator.Id or game.CreatorId
    if ok and type(info) == "table" then
      values.game, values.creator = text(info.Name), text(creator.Name)
    end
    local groupOwned = creator.CreatorType == "Group" or creator.CreatorType == Enum.CreatorType.Group or game.CreatorType == Enum.CreatorType.Group
    if groupOwned then
      values.group = values.creator
      local groupOk, group = pcall(function()
        return game:GetService("GroupService"):GetGroupInfoAsync(id)
      end)
      if not scope.alive then
        return
      end
      if groupOk and type(group) == "table" then
        values.group = text(group.Name) or values.group
        values.creator = group.Owner and text(group.Owner.Name) or nil
      else
        values.creator = nil
        errors.creator = "Criador: falha ao consultar o grupo."
      end
    elseif not values.creator and id and id > 0 then
      local found, name = pcall(function()
        return Players:GetNameFromUserIdAsync(id)
      end)
      if not scope.alive then
        return
      end
      if found then
        values.creator = text(name)
      end
    end
    if values.game and values.creator then
      errors.game = nil
    else
      errors.game = "Jogo: não foi possível obter todos os dados."
    end
  end)
  scope.delay(8, function()
    if scope.alive and (not values.game or not values.creator) then
      errors.game = "Jogo: a consulta não respondeu."
    end
  end)

  local elapsed, frames = 0, 0
  local run = game:GetService("RunService")
  scope.connect(run.RenderStepped or run.Heartbeat, function(dt)
    elapsed += dt
    frames += 1
    if elapsed < 0.5 then
      return
    end
    values.fps = string.format("%.0f", frames / elapsed)
    elapsed, frames = 0, 0
    local function finite(value)
      return type(value) == "number" and value == value and value >= 0 and value < math.huge
    end
    local pingOk, ping = pcall(function()
      return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
    end)
    if not pingOk or not finite(ping) then
      pingOk, ping = pcall(function()
        return player:GetNetworkPing() * 1000
      end)
    end
    if pingOk and finite(ping) then
      values.ping, errors.ping = string.format("%.0f ms", ping), nil
    else
      values.ping, errors.ping = nil, "Ping: não foi possível medir."
    end
  end)

  local info = {}
  function info.setTranslator(fn)
    if type(fn) == "function" then
      translate = fn
    end
  end
  function info.snapshot()
    local result, issues = {}, table.clone(errors)
    local server, locationError = location.snapshot()
    if locationError then
      issues.location = locationError
    end
    local function section(key, fields, failures)
      local lines = {}
      for _, field in ipairs(fields) do
        if text(field[2]) then
          lines[#lines + 1] = "<b>" .. escape(translate(field[1])) .. ":</b> " .. escape(field[2])
        end
      end
      for _, failure in ipairs(failures or {}) do
        if issues[failure] then
          lines[#lines + 1] = "<i>" .. escape(issues[failure]) .. "</i>"
        end
      end
      if #lines > 0 then
        result[key] = table.concat(lines, "\n")
      end
    end
    section(
      "session",
      { { "Usuário", values.username }, { "Executor", values.executor }, { "FPS", values.fps }, { "Ping", values.ping } },
      { "executor", "ping" }
    )
    section("game", {
      { "Nome", values.game },
      { "Criador", values.creator },
      { "Grupo", values.group },
      { "Integração", profile.title },
      { "Acesso", profile.accessReason == "game_denied" and "Universal: integração não liberada para esta conta" or "Disponível" },
    }, { "game", "creator" })
    section("server", {
      { "País", server.country and (server.country .. (server.estimated and " (estimativa)" or "")) or "Consultando…" },
      { "Cidade", server.city and (server.city .. (server.estimated and " (aproximada)" or "")) or "Não confirmada" },
      { "Fonte", server.source },
      { "Jogadores", tostring(#Players:GetPlayers()) .. (type(Players.MaxPlayers) == "number" and (" / " .. tostring(Players.MaxPlayers)) or "") },
    }, { "location" })
    section("versions", { { "Hub", values.hubVersion }, { "Script do jogo", values.gameVersion }, { "Roblox", values.clientVersion } }, { "clientVersion" })
    if #values.developers > 0 then
      local names = {}
      for _, name in ipairs(values.developers) do
        names[#names + 1] = "• <b>" .. escape(name) .. "</b>"
      end
      result.developers = table.concat(names, "\n")
    end
    return result, issues
  end
  return info
end

-- Assembly ------------------------------------------------------------------
function Services.create(session)
  local services = {}
  services.autoExecute = createAutoExecute(session)
  services.location = createLocation(session)
  services.info = createInfo(session, services.location)

  -- The loader polls and applies; it writes status into session.updateState.
  services.updates = {
    getStatus = function()
      return table.clone(session.updateState or { phase = "idle", interval = 10 })
    end,
    check = function()
      if session.transport and session.transport.reload then
        return session.transport.reload()
      end
      return false
    end,
  }

  function services.resetCharacter()
    return Character.reset()
  end

  local function serverAction(method, report)
    local ok, servers = pcall(session.import, "universal/servers")
    if ok and type(servers) == "table" and type(servers[method]) == "function" then
      return servers[method](report)
    end
    if method == "rejoin" then
      local teleportOk, reason = pcall(function()
        game:GetService("TeleportService"):Teleport(game.PlaceId, Players.LocalPlayer)
      end)
      return teleportOk, reason
    end
    return false, "Server Hop indisponível"
  end
  function services.rejoin(report)
    return serverAction("rejoin", report)
  end
  function services.serverHop(report)
    return serverAction("hop", report)
  end

  function services.resetSettings()
    return session.config.reset()
  end

  function services.start()
    services.autoExecute.start(session.transport)
  end

  return services
end

return Services
