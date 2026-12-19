-- [[ config ]]
-- Schema is inferred from declarations (component key+default, plus each
-- declaration's `defaults`); nobody writes a schema by hand anymore.
-- Persistence keeps the exact files and format the hub already uses:
--   "Exodus Hub/config.json"              scope "hub"  (system + universal)
--   "Exodus Hub/hubs/<game>/config.json"  scope <game> (game keys)
-- both { format = 2, scope = ..., values = { ... } }, with the same
-- backups, recovery file, legacy import and AutoSave category rules.
--!optimize 2

local Env = import("core/env")
local HttpService = game:GetService("HttpService")

local Config = {}

-- Value kinds ---------------------------------------------------------------
local function finite(value)
  return type(value) == "number" and value == value and value < math.huge and value > -math.huge
end

local function isKeyCode(value)
  return typeof(value) == "EnumItem"
    and (
      value.EnumType == Enum.KeyCode
      or value == Enum.UserInputType.MouseButton1
      or value == Enum.UserInputType.MouseButton2
      or value == Enum.UserInputType.MouseButton3
    )
end

local validators = {
  boolean = function(value)
    return type(value) == "boolean"
  end,
  number = finite,
  -- Schema-only kinds declarations use for mini/window coordinates and
  -- rates: plain finite numbers, no default until the user moves things.
  position = finite,
  rate = finite,
  text = function(value)
    return type(value) == "string" and #value <= 256
  end,
  keyCode = isKeyCode,
  color = function(value)
    if type(value) ~= "table" then
      return false
    end
    for key in pairs(value) do
      if key ~= "r" and key ~= "g" and key ~= "b" and key ~= "a" then
        return false
      end
    end
    for _, key in ipairs({ "r", "g", "b" }) do
      if not finite(value[key]) or value[key] < 0 or value[key] > 1 then
        return false
      end
    end
    return value.a == nil or finite(value.a) and value.a >= 0 and value.a <= 1
  end,
  selection = function(value)
    if type(value) ~= "table" or #value > 256 then
      return false
    end
    local seen, count = {}, 0
    for key, item in pairs(value) do
      if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #value then
        return false
      end
      if type(item) ~= "string" and type(item) ~= "boolean" and not finite(item) then
        return false
      end
      if seen[item] then
        return false
      end
      seen[item], count = true, count + 1
    end
    return count == #value
  end,
  booleanMap = function(value)
    if type(value) ~= "table" then
      return false
    end
    local count = 0
    for key, item in pairs(value) do
      count += 1
      if count > 2048 or type(key) ~= "string" or key == "" or #key > 256 or type(item) ~= "boolean" then
        return false
      end
    end
    return true
  end,
}

-- Normalize a declared default into (kind, value). Accepts the shapes the
-- old schema used ({r,g,b,a} colors, EnumItem keybinds) and the declarative
-- ones from the spec ("F" keybinds, {255,0,0} colors).
local function normalizeDefault(kind, value)
  if kind == "keyCode" and type(value) == "string" then
    local ok, keyCode = pcall(function()
      return Enum.KeyCode[value]
    end)
    if ok and keyCode then
      return keyCode
    end
    local buttons = {
      MouseButton1 = Enum.UserInputType.MouseButton1,
      MouseButton2 = Enum.UserInputType.MouseButton2,
      MouseButton3 = Enum.UserInputType.MouseButton3,
    }
    return buttons[value]
  end
  if kind == "color" and type(value) == "table" and value.r == nil and finite(value[1]) then
    local scale = value[1] > 1 or (value[2] or 0) > 1 or (value[3] or 0) > 1
    local divisor = scale and 255 or 1
    return { r = value[1] / divisor, g = (value[2] or 0) / divisor, b = (value[3] or 0) / divisor, a = value[4] and value[4] / divisor or 1 }
  end
  return value
end

local function inferKind(value)
  local kind = type(value)
  if kind == "boolean" or kind == "number" or kind == "string" then
    return kind == "string" and "text" or kind
  end
  if typeof(value) == "EnumItem" then
    return "keyCode"
  end
  if kind == "table" then
    if value.r ~= nil or finite(value[1]) and finite(value[2]) and finite(value[3]) and #value <= 4 and type(value[1]) == "number" then
      return "color"
    end
    if #value > 0 or next(value) == nil and value.__selection then
      return "selection"
    end
    return "booleanMap"
  end
  return nil
end

local componentKinds = {
  toggle = "boolean",
  checkbox = "boolean",
  slider = "number",
  scroll = "number",
  number = "number",
  rate = "number",
  rate_selector = "text",
  dropdown = "text",
  input = "text",
  textInput = "text",
  segmented = "text",
  keybind = "keyCode",
  color = "color",
  colorPicker = "color",
  selection = "selection",
}

local function copyValue(value)
  if type(value) ~= "table" then
    return value
  end
  local result = {}
  for key, item in pairs(value) do
    result[key] = copyValue(item)
  end
  return result
end

local function freezeValue(kind, value)
  if kind == "selection" or kind == "booleanMap" then
    return table.freeze(table.clone(value))
  end
  if kind == "color" then
    return table.freeze({ r = value.r, g = value.g, b = value.b, a = value.a or 1 })
  end
  return value
end

-- Schema builder ------------------------------------------------------------
-- owners: array of { declaration, scope = "hub"|<gameId>, category =
-- "config"|"universal"|"game", owner = "core/pages"|module id }.
-- Declaration extras honored: defaults, keys (kind map for keys without a
-- default, e.g. window positions), sessionOnly (array of keys never saved),
-- persistent = false on a component.
function Config.schema(owners)
  local schema = { keys = {}, defaults = {} }
  local function register(key, kind, default, owner, persistent, constraints)
    assert(type(key) == "string" and key ~= "", "Config key required")
    local existing = schema.keys[key]
    if existing then
      -- A component kind can disagree with the declared default's kind
      -- (rate_selector edits a text mode, textInput parses a number):
      -- the first registration (the default) wins, never crash boot.
      if constraints and not existing.constraints and existing.kind == kind then
        existing.constraints = constraints
      end
      if persistent == false then
        existing.persistent = false
      end
      if default ~= nil and existing.default == nil and validators[existing.kind](normalizeDefault(existing.kind, default)) then
        existing.default = freezeValue(existing.kind, copyValue(normalizeDefault(existing.kind, default)))
        schema.defaults[key] = existing.default
      end
      return existing
    end
    assert(validators[kind], ("Unknown config kind %s for %s"):format(tostring(kind), key))
    local entry = {
      kind = kind,
      scope = owner.scope,
      category = owner.category,
      owner = owner.owner,
      persistent = persistent ~= false,
      constraints = constraints,
    }
    if default ~= nil then
      local value = normalizeDefault(kind, default)
      assert(validators[kind](value), ("Invalid default for %s"):format(key))
      entry.default = freezeValue(kind, copyValue(value))
      schema.defaults[key] = entry.default
    end
    schema.keys[key] = entry
    return entry
  end

  local function walkComponents(components, owner)
    for _, component in ipairs(components or {}) do
      local kind = componentKinds[component.kind]
      if component.key and kind then
        local constraints
        if kind == "number" and (component.min ~= nil or component.max ~= nil) then
          constraints = { min = component.min, max = component.max }
        elseif component.kind == "dropdown" and component.staticChoices == true and type(component.options) == "table" then
          local choices = {}
          for _, option in ipairs(component.options) do
            choices[#choices + 1] = type(option) == "table" and option.value or option
          end
          if #choices > 0 and type(choices[1]) == "string" then
            constraints = { choices = choices }
          end
        end
        register(component.key, kind, component.default, owner, component.persistent, constraints)
      end
      walkComponents(component.children, owner)
      -- Joined `with` parts carry their own key+default, like children.
      walkComponents(component.with, owner)
    end
  end

  for _, owner in ipairs(owners) do
    local declaration = owner.declaration
    local sessionOnly = {}
    for _, key in ipairs(declaration.sessionOnly or {}) do
      sessionOnly[key] = true
    end
    for key, kind in pairs(declaration.keys or {}) do
      register(key, kind, nil, owner, not sessionOnly[key])
    end
    for key, value in pairs(declaration.defaults or {}) do
      local kind = declaration.keys and declaration.keys[key] or inferKind(value)
      assert(kind, ("Cannot infer config kind for %s"):format(key))
      register(key, kind, value, owner, not sessionOnly[key])
    end
    local pages = {}
    for _, page in ipairs(declaration.pages or {}) do
      pages[#pages + 1] = page
    end
    if declaration.sections then
      pages[#pages + 1] = { sections = declaration.sections }
    end
    for _, page in ipairs(pages) do
      for _, section in ipairs(page.sections or {}) do
        walkComponents(section.components, owner)
      end
      for _, block in ipairs(page.blocks or {}) do
        for _, section in ipairs(block.sections or {}) do
          walkComponents(section.components, owner)
        end
      end
    end
    for _, addition in ipairs(declaration.additions or {}) do
      walkComponents(addition.components, owner)
    end
  end
  return schema
end

-- Instance ------------------------------------------------------------------
function Config.create(schema, profileId)
  local values, observers = {}, {}
  -- Observers indexed by key (plus the observe-all list) so emit only
  -- touches observers whose keys actually changed, in registration order.
  local observersByKey, observersAll, observerSequence, emitStamp = {}, {}, 0, 0
  local config = { schema = schema, profile = profileId }
  for key, value in pairs(schema.defaults) do
    values[key] = value
  end

  local function validate(key, value)
    local entry = schema.keys[key]
    if not entry then
      return false, "chave de configuração desconhecida: " .. tostring(key)
    end
    if not validators[entry.kind](value) then
      return false, "valor inválido: " .. key
    end
    local bounds = entry.constraints
    if bounds then
      if bounds.min ~= nil and value < bounds.min or bounds.max ~= nil and value > bounds.max then
        return false, "valor fora do intervalo: " .. key
      end
      if bounds.choices and not table.find(bounds.choices, value) then
        return false, "opção inválida: " .. key
      end
    end
    return true
  end
  config.validate = validate

  function config.has(key)
    return schema.keys[key] ~= nil
  end

  function config.describe(key)
    local entry = schema.keys[key]
    if not entry then
      return nil
    end
    return table.freeze({
      kind = entry.kind,
      owner = entry.owner,
      scope = entry.scope,
      category = entry.category,
      persistent = entry.persistent,
      default = entry.default,
      constraints = entry.constraints,
    })
  end

  function config.get(key)
    if not schema.keys[key] then
      error("Unknown option: " .. tostring(key))
    end
    return values[key]
  end

  function config.snapshot()
    local result = {}
    for key, value in pairs(values) do
      result[key] = copyValue(value)
    end
    return result
  end

  function config.defaults()
    local result = {}
    for key, value in pairs(schema.defaults) do
      result[key] = copyValue(value)
    end
    return result
  end

  local persistence -- set by config.attachPersistence
  local function emit(changes)
    if next(changes) == nil then
      return
    end
    local frozen = table.freeze(changes)
    -- Snapshot the relevant observers up front: keyed observers only when
    -- one of their keys changed, observe-all always. Registration order is
    -- preserved; observers added mid-emit wait for the next one, and the
    -- Connected check still skips anyone disconnected before their turn.
    emitStamp += 1
    local stamp, candidates, changeCount = emitStamp, {}, 0
    for key in pairs(changes) do
      changeCount += 1
      for _, observer in ipairs(observersByKey[key] or {}) do
        if observer.seen ~= stamp then
          observer.seen = stamp
          candidates[#candidates + 1] = observer
        end
      end
    end
    for _, observer in ipairs(observersAll) do
      if observer.seen ~= stamp then
        observer.seen = stamp
        candidates[#candidates + 1] = observer
      end
    end
    table.sort(candidates, function(a, b)
      return a.sequence < b.sequence
    end)
    for _, observer in ipairs(candidates) do
      if observer.Connected then
        local payload = frozen
        if observer.selected then
          local result, matched = nil, 0
          for key, item in pairs(changes) do
            if observer.selected[key] then
              matched += 1
              result = result or {}
              result[key] = item
            end
          end
          -- Every changed key was selected: hand over the frozen table
          -- itself instead of an identical copy.
          payload = matched == changeCount and frozen or table.freeze(result)
        end
        local ok, reason = pcall(observer.callback, payload)
        if not ok then
          warn("[Exodus] Config observer: " .. tostring(reason))
        end
      end
    end
  end

  -- set(key, value) or set(patchTable). Invalid patches raise, like before.
  function config.set(keyOrPatch, value)
    if type(keyOrPatch) ~= "table" then
      -- Single-key fast path (slider/toggle writes): no patch/normalized
      -- tables, and an unchanged value returns before allocating changes,
      -- queueing persistence or emitting. A nil value stays the no-op it
      -- was when it vanished from the patch table.
      if value == nil then
        return true
      end
      local entry = schema.keys[keyOrPatch]
      if not entry then
        error("Config inválida: chave de configuração desconhecida: " .. tostring(keyOrPatch))
      end
      local item = normalizeDefault(entry.kind, value)
      local ok, reason = validate(keyOrPatch, item)
      if not ok then
        error("Config inválida: " .. tostring(reason))
      end
      item = freezeValue(entry.kind, item)
      if values[keyOrPatch] == item then
        return true
      end
      values[keyOrPatch] = item
      local changes = { [keyOrPatch] = item }
      if entry.persistent and persistence then
        persistence.queue(changes)
      end
      emit(changes)
      return true
    end
    local normalized = {}
    for key, item in pairs(keyOrPatch) do
      local entry = schema.keys[key]
      assert(entry, "Config inválida: chave de configuração desconhecida: " .. tostring(key))
      item = normalizeDefault(entry.kind, item)
      local ok, reason = validate(key, item)
      assert(ok, "Config inválida: " .. tostring(reason))
      normalized[key] = freezeValue(entry.kind, item)
    end
    local changes, persistentChanged = {}, false
    for key, item in pairs(normalized) do
      if values[key] ~= item then
        values[key], changes[key] = item, item
        if schema.keys[key].persistent then
          persistentChanged = true
        end
      end
    end
    if next(changes) == nil then
      return true
    end
    if persistentChanged and persistence then
      persistence.queue(changes)
    end
    emit(changes)
    return true
  end

  function config.observe(keysOrCallback, callback)
    local keys = keysOrCallback
    if type(keysOrCallback) == "function" then
      keys, callback = nil, keysOrCallback
    elseif type(keysOrCallback) == "string" then
      keys = { keysOrCallback }
    end
    assert(type(callback) == "function", "Config observer required")
    local selected
    if keys then
      selected = {}
      for _, key in ipairs(keys) do
        assert(schema.keys[key], "Unknown option: " .. tostring(key))
        selected[key] = true
      end
    end
    observerSequence += 1
    local observer = { Connected = true, callback = callback, selected = selected, sequence = observerSequence }
    local function unindex(list)
      local index = table.find(list, observer)
      if index then
        table.remove(list, index)
      end
    end
    function observer:Disconnect()
      observer.Connected = false
      unindex(observers)
      if selected then
        for key in pairs(selected) do
          unindex(observersByKey[key])
        end
      else
        unindex(observersAll)
      end
    end
    observers[#observers + 1] = observer
    if selected then
      for key in pairs(selected) do
        local list = observersByKey[key]
        if not list then
          list = {}
          observersByKey[key] = list
        end
        list[#list + 1] = observer
      end
    else
      observersAll[#observersAll + 1] = observer
    end
    return observer
  end

  function config.reset()
    local defaults = config.defaults()
    for key in pairs(values) do
      if defaults[key] == nil then
        values[key] = nil
      end
    end
    for key, item in pairs(defaults) do
      values[key] = freezeValue(schema.keys[key].kind, item)
    end
    if persistence then
      persistence.queue()
      persistence.flush()
    end
    emit(table.clone(values))
    return true
  end

  function config.attachPersistence(store)
    persistence = store
  end

  function config.persistence()
    return persistence
  end

  return config
end

-- Persistence ---------------------------------------------------------------
local policyKeys = { AutoSave = true, AutoSaveGame = true, AutoSaveConfig = true, AutoSaveUniversal = true }
local categoryKeys = { game = "AutoSaveGame", config = "AutoSaveConfig", universal = "AutoSaveUniversal" }

-- migrate(data) -> changed, applied to each loaded file's values before
-- validation (old key renames). scope is the session lifetime scope.
function Config.persistence(config, scope, migrate)
  local schema, profileId = config.schema, config.profile
  local isfile, readfile, writefile = Env.fn("isfile"), Env.fn("readfile"), Env.fn("writefile")
  local isfolder, makefolder = Env.fn("isfolder"), Env.fn("makefolder")
  local available = isfile and readfile and writefile and isfolder and makefolder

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

    local function serialize(previous)
      local data = {}
      -- Disabled categories keep their last saved values.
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
    -- Real debounce: every queue pushes the save to 0.25s after the last
    -- change, capped at 2s after the first pending queue so a long drag
    -- still saves periodically instead of deferring forever. One timer
    -- re-arms itself; queues during a drag only move the deadline.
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
            value = normalizeDefault("keyCode", value.mouseButton)
          end
          if value ~= nil then
            local valid, reason = config.validate(key, normalizeDefault(schema.keys[key].kind, value))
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
      -- Rotate startup backups; if protection fails, keep saving suspended.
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

return Config
