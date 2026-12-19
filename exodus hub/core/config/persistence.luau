-- [[ persistence ]]
--!optimize 2

-- state
local Env = import("core/system/env")
local Config = import("core/config/config")
local HttpService = game:GetService("HttpService")
local Persistence = {}
local policyKeys = { AutoSave = true, AutoSaveGame = true, AutoSaveConfig = true, AutoSaveUniversal = true }
local categoryKeys = { game = "AutoSaveGame", config = "AutoSaveConfig", universal = "AutoSaveUniversal" }

-- create
function Persistence.create(config, scope, migrate)
  local schema, profileId = config.schema, config.profile
  local isfile, readfile, writefile = Env.fn("isfile"), Env.fn("readfile"), Env.fn("writefile")
  local isfolder, makefolder = Env.fn("isfolder"), Env.fn("makefolder")
  local available = isfile and readfile and writefile and isfolder and makefolder

  -- setup
  local function ensureFolder(folder)
    local current = ""
    for part in folder:gmatch("[^/]+") do
      current = current == "" and part or current .. "/" .. part
      if not isfolder(current) then
        makefolder(current)
      end
    end
    return folder
  end
  local function isPersistentKey(key)
    local entry = schema.keys[key]
    return entry ~= nil and entry.persistent
  end

  -- store
  local function createStore(storeScope, folder, legacyPaths)
    local store = { scope = storeScope, folder = folder }
    local ready, dirty, pending, token, revision = false, false, false, 0, 0
    local function scopedKey(key)
      local entry = schema.keys[key]
      return entry ~= nil and entry.persistent and entry.scope == storeScope
    end
    local function canAutoSave(key)
      if policyKeys[key] then
        return true
      end
      if config.get("AutoSave") == false then
        return false
      end
      local entry = schema.keys[key]
      return entry ~= nil and config.get(categoryKeys[entry.category]) ~= false
    end
    local function hasSaveableKeys()
      for key in pairs(config.snapshot()) do
        if scopedKey(key) and canAutoSave(key) then
          return true
        end
      end
      return false
    end
    store.hasSaveableKeys = hasSaveableKeys
    function store.shouldSave(key)
      return scopedKey(key) and canAutoSave(key)
    end

    -- reading
    local function readSaved(path)
      local checked, exists = pcall(isfile, path)
      if not checked then
        return nil, nil, "inaccessible"
      end
      if not exists then
        return nil, nil, "missing"
      end
      local readOk, raw = pcall(readfile, path)
      if not readOk or type(raw) ~= "string" then
        return nil, nil, "inaccessible"
      end
      local decoded, data = pcall(function()
        return HttpService:JSONDecode(raw)
      end)
      if not decoded or type(data) ~= "table" or next(data) == nil then
        return nil, nil, "invalid"
      end
      if data.format == 2 and type(data.values) == "table" then
        if data.scope ~= storeScope then
          return nil, nil, "foreign"
        end
        return raw, data.values, "valid", true
      end
      return raw, data, "valid", false
    end
    local function writeVerified(path, body)
      if not pcall(writefile, path, body) then
        return false
      end
      local raw = readSaved(path)
      return raw == body
    end
    local function backupPath(index)
      return folder .. "/config_backup_" .. index .. ".json"
    end

    -- writing
    local function serialize(previous)
      local data = {}
      for key, value in pairs(previous or {}) do
        if scopedKey(key) and not canAutoSave(key) then
          data[key] = value
        end
      end
      for key, value in pairs(config.snapshot()) do
        if scopedKey(key) and canAutoSave(key) then
          if typeof(value) == "EnumItem" then
            data[key] = value.EnumType == Enum.KeyCode and { keyCode = value.Name } or { mouseButton = value.Name }
          else
            data[key] = value
          end
        end
      end
      return HttpService:JSONEncode({ format = 2, scope = storeScope, values = data })
    end
    local function writeConfig()
      if not ready or not dirty then
        return
      end
      if not hasSaveableKeys() then
        dirty = false
        return
      end
      local currentRevision = revision
      ensureFolder(folder)
      local path = folder .. "/config.json"
      local previous, previousValues, status = readSaved(path)
      local body = serialize(previousValues)
      if status == "inaccessible" or status == "invalid" then
        warn("Configuração " .. status .. "; salvamento suspenso para evitar perda")
        return
      end
      if previous == body then
        if revision == currentRevision then
          dirty = false
        end
        return
      end
      if previous and not writeVerified(folder .. "/config_recovery.json", previous) then
        warn("Falha ao proteger configuração anterior; salvamento suspenso")
        return
      end
      if not previous then
        local recovery, _, recoveryStatus = readSaved(folder .. "/config_recovery.json")
        if not recovery and recoveryStatus ~= "missing" then
          warn("Backup de recuperação inacessível ou inválido; salvamento suspenso")
          return
        end
        if not recovery and not writeVerified(folder .. "/config_recovery.json", body) then
          warn("Falha ao criar proteção inicial; salvamento suspenso")
          return
        end
      end
      if not writeVerified(path, body) then
        warn("Falha ao salvar configuração; cópia anterior preservada")
        return
      end
      if revision == currentRevision then
        dirty = false
      end
    end

    -- saving
    local saving, queueSave = false, nil
    local function saveNow()
      if saving then
        return
      end
      saving = true
      local currentRevision = revision
      local ok, reason = pcall(writeConfig)
      saving = false
      if not ok then
        warn("Falha ao salvar configuração: " .. tostring(reason))
      end
      if dirty and revision ~= currentRevision and ready then
        queueSave()
      end
    end
    local pendingSince, lastQueueAt = nil, 0
    queueSave = function()
      if not ready then
        return
      end
      dirty = true
      revision += 1
      lastQueueAt = os.clock()
      if pending then
        return
      end
      pending, pendingSince = true, lastQueueAt
      token += 1
      local mine = token
      local function arm()
        local deadline = math.min(lastQueueAt + 0.25, pendingSince + 2)
        scope.delay(math.max(deadline - os.clock(), 0), function()
          if mine ~= token or not pending then
            return
          end
          if os.clock() < math.min(lastQueueAt + 0.25, pendingSince + 2) - 0.001 then
            arm()
            return
          end
          pending, pendingSince = false, nil
          saveNow()
        end)
      end
      arm()
    end
    store.queue = queueSave
    function store.flush()
      token += 1
      pending, pendingSince = false, nil
      saveNow()
    end
    function store.stop()
      store.flush()
      ready, dirty, pending, pendingSince = false, false, false, nil
      token += 1
    end

    -- apply
    local function applyLoaded(data)
      local changed = migrate and migrate(data) or false
      local patch = {}
      for key, value in pairs(data) do
        if not scopedKey(key) then
          changed = true
        else
          if type(value) == "table" and type(value.keyCode) == "string" then
            local ok, keyCode = pcall(function()
              return Enum.KeyCode[value.keyCode]
            end)
            value = ok and keyCode or nil
            if value == nil then
              warn("Config ignorada: KeyCode inválido " .. tostring(data[key].keyCode))
            end
          elseif type(value) == "table" and type(value.mouseButton) == "string" then
            value = Config.normalizeDefault("keyCode", value.mouseButton)
          end
          if value ~= nil then
            local valid, reason = config.validate(key, Config.normalizeDefault(schema.keys[key].kind, value))
            if valid then
              patch[key] = value
            else
              warn("Config ignorada: " .. tostring(reason))
            end
          end
        end
      end
      if next(patch) ~= nil then
        config.set(patch)
      end
      return changed
    end

    -- load
    function store.load()
      if not available then
        warn("Persistência indisponível; usando configuração da sessão")
        return true
      end
      local ok, reason = pcall(ensureFolder, folder)
      if not ok then
        warn("Persistência indisponível: " .. tostring(reason))
        return true
      end
      local path = folder .. "/config.json"
      local raw, data, status, formatted = readSaved(path)
      local imported = false
      if status == "missing" then
        for _, legacy in ipairs(legacyPaths) do
          local old, values, _, oldFormat = readSaved(legacy)
          if old and not oldFormat then
            raw, data, imported = old, values, true
            break
          end
        end
      end
      local recovered, anyStored = false, status ~= "missing"
      if not raw then
        for index = 0, 5 do
          local backup = index == 0 and (folder .. "/config_recovery.json") or backupPath(index)
          local saved, value, backupStatus, backupFormat = readSaved(backup)
          if backupStatus ~= "missing" then
            anyStored = true
          end
          if saved then
            raw, data, recovered, formatted = saved, value, true, backupFormat
            break
          end
        end
      end
      if not raw then
        if anyStored then
          warn("Nenhuma configuração válida pôde ser recuperada; salvamento suspenso para preservar os arquivos")
          return true
        end
        ready = true
        return true
      end
      if not formatted and storeScope == "hub" then
        local archive = "Exodus Hub/legacy_config.json"
        local existsOk, exists = pcall(isfile, archive)
        if not existsOk or not exists and not writeVerified(archive, raw) then
          applyLoaded(data)
          warn("Migração suspensa: não foi possível proteger a configuração antiga")
          return true
        end
      end
      if recovered or imported then
        if status == "inaccessible" or not writeVerified(path, raw) then
          applyLoaded(data)
          warn("Configuração recuperada em memória; salvamento suspenso")
          return true
        end
        warn("Configuração restaurada de um backup")
      end
      local protected = true
      for index = 5, 2, -1 do
        local old = readSaved(backupPath(index - 1))
        if old and not writeVerified(backupPath(index), old) then
          protected = false
          break
        end
      end
      if protected and not writeVerified(backupPath(1), raw) then
        protected = false
      end
      if protected and not writeVerified(folder .. "/config_recovery.json", raw) then
        protected = false
      end
      local changed = applyLoaded(data)
      if not protected then
        warn("Falha ao criar backup de entrada; salvamento suspenso")
        return true
      end
      ready = true
      if changed or imported or not formatted then
        queueSave()
      end
      return true
    end
    return store
  end

  -- stores
  local legacyFolder = profileId == "phantom-ball" and "Exodus Hub" or "Exodus Hub/hubs/" .. profileId
  local stores = { createStore("hub", "Exodus Hub", { legacyFolder .. "/config.json" }) }
  if profileId ~= "universal" then
    stores[#stores + 1] = createStore(profileId, "Exodus Hub/hubs/" .. profileId, { "Exodus Hub/legacy_config.json", "Exodus Hub/config.json" })
  end
  local persistence = {}
  function persistence.load()
    for _, store in ipairs(stores) do
      store.load()
    end
    return true
  end
  function persistence.queue(changes)
    local policyChanged = changes == nil
    for key in pairs(policyKeys) do
      policyChanged = policyChanged or changes ~= nil and changes[key] ~= nil
    end
    for _, store in ipairs(stores) do
      local relevant = changes == nil or policyChanged and store.hasSaveableKeys()
      for key in pairs(changes or {}) do
        relevant = relevant or store.shouldSave(key)
      end
      if relevant then
        store.queue()
      end
    end
  end
  function persistence.flush()
    for _, store in ipairs(stores) do
      store.flush()
    end
  end
  function persistence.stop()
    for _, store in ipairs(stores) do
      store.stop()
    end
  end
  function persistence.ensureDataFolder()
    if not available then
      error("API externa ausente: makefolder/isfolder", 2)
    end
    return true, ensureFolder("Exodus Hub")
  end
  persistence.isPersistentKey = isPersistentKey
  return persistence
end

return Persistence
