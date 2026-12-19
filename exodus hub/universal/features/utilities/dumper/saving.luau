-- [[ saving ]]
--!optimize 2

-- state
local Saving = {}

-- creation
function Saving.create(environment, config, filename, timedCall)
  -- saving
  local function makeSave(token)
    local lookup = environment()
    local isfolder, makefolder, writefile = lookup("isfolder"), lookup("makefolder"), lookup("writefile")
    local folders = {}
    local function ensureFolder(directory)
      local current = ""
      for part in directory:gmatch("[^/]+") do
        current = current == "" and part or current .. "/" .. part
        while folders[current] == false do
          if token.cancelled then
            return false, "Dump canceled"
          end
          task.wait()
        end
        if token.cancelled then
          return false, "Dump canceled"
        end
        if not folders[current] then
          folders[current] = false
          local ok, exists = false, false
          if type(isfolder) == "function" then
            ok, exists = pcall(isfolder, current)
          end
          if not ok or not exists then
            local made, reason = pcall(makefolder, current)
            if not made then
              folders[current] = nil
              return false, tostring(reason)
            end
          end
          folders[current] = true
        end
      end
      return true
    end
    local function save(path, content)
      local directory = path:match("^(.*)/[^/]+$")
      if not directory then
        return false, "Invalid output path"
      end
      local ready, reason = ensureFolder(directory)
      if not ready then
        return false, reason
      end
      if token.cancelled then
        return false, "Dump canceled"
      end
      local ok, result = pcall(writefile, path, content)
      if ok then
        token.filesWritten = (token.filesWritten or 0) + 1
        token.bytesWritten = (token.bytesWritten or 0) + #content
      end
      return ok, result
    end
    return save, ensureFolder
  end
  local function makeStream(token, save, appendFile, path)
    local parts, buffered, started, closed = {}, 0, false, false
    local stream = {}
    local function flush(final)
      if buffered == 0 and (started or not final) then
        return true
      end
      local content = table.concat(parts)
      table.clear(parts)
      buffered = 0
      if not started then
        started = true
        return save(path, content)
      end
      if appendFile then
        local ok, reason = pcall(appendFile, path, content)
        if ok then
          token.bytesWritten = (token.bytesWritten or 0) + #content
        end
        return ok, reason
      end
      return true
    end
    function stream.write(chunk)
      if closed then
        return false, "Stream closed"
      end
      parts[#parts + 1] = chunk
      buffered += #chunk
      if appendFile and buffered >= token.plan.flushBytes then
        return flush(false)
      end
      return true
    end
    function stream.close()
      closed = true
      return flush(true)
    end
    return stream
  end

  -- naming
  local function nextFolder(name)
    local isfolder = environment()("isfolder")
    local base = config.PREFIX .. "_" .. filename(name)
    if type(isfolder) ~= "function" then
      return base .. "_" .. tostring(os.time()) .. "_" .. tostring(math.floor(os.clock() * 1000))
    end
    local index = 1
    while isfolder(base .. "_" .. index) do
      index += 1
    end
    return base .. "_" .. index
  end
  local function originalGameName(token, lookup)
    local ok, result = timedCall(token, function()
      local url = "https://games.roblox.com/v1/games?universeIds=" .. tostring(game.GameId)
      local request = lookup("request") or lookup("http_request")
      local body
      if request then
        local received, response = pcall(request, { Url = url, Method = "GET", Timeout = config.API_TIMEOUT })
        if received and type(response) == "table" and response.StatusCode == 200 and type(response.Body) == "string" then
          body = response.Body
        end
      end
      if not body then
        body = game:HttpGet(url)
      end
      local payload = game:GetService("HttpService"):JSONDecode(body)
      for _, info in ipairs(payload.data or {}) do
        if info.id == game.GameId then
          local name = type(info.sourceName) == "string" and info.sourceName:match("%S") and info.sourceName or info.name
          if type(name) == "string" and name:match("%S") then
            return name
          end
        end
      end
      error("Original game name unavailable")
    end)
    return ok and result or "Place_" .. tostring(game.PlaceId)
  end
  return { makeSave = makeSave, makeStream = makeStream, nextFolder = nextFolder, originalGameName = originalGameName }
end

-- module
return Saving
