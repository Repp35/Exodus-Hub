-- [[ auto_execute ]]
--!optimize 2

-- state
local Env = import("core/system/env")
local HttpService = game:GetService("HttpService")
local AutoExecute = {}

-- create
function AutoExecute.create(session)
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

  -- script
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

  -- sync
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

  -- setup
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

return AutoExecute
