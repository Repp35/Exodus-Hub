-- [[ config ]]
--!optimize 2

-- state
local Config = {}

-- validation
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

-- validators
local validators = {
  boolean = function(value)
    return type(value) == "boolean"
  end,
  number = finite,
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

-- defaults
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
Config.normalizeDefault = normalizeDefault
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

-- values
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

-- schema
function Config.schema(owners)
  local schema = { keys = {}, defaults = {} }
  local function register(key, kind, default, owner, persistent, constraints)
    assert(type(key) == "string" and key ~= "", "Config key required")
    local existing = schema.keys[key]
    if existing then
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

  -- components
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
      walkComponents(component.with, owner)
    end
  end

  -- owners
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

-- create
function Config.create(schema, profileId)
  local values, observers = {}, {}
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

  -- access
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

  -- emit
  local persistence
  local function emit(changes)
    if next(changes) == nil then
      return
    end
    local frozen = table.freeze(changes)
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
          payload = matched == changeCount and frozen or table.freeze(result)
        end
        local ok, reason = pcall(observer.callback, payload)
        if not ok then
          warn("[Exodus] Config observer: " .. tostring(reason))
        end
      end
    end
  end

  -- set
  function config.set(keyOrPatch, value)
    if type(keyOrPatch) ~= "table" then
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

  -- observe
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

  -- reset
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

return Config
