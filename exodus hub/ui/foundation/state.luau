-- [[ state ]]
--!optimize 2

-- state
local Spec = import("ui/foundation/spec")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local State = {}

-- input
function State.inputMode(service)
  service = service or UIS
  local ok, preferred = pcall(function()
    return service.PreferredInput
  end)
  local name = ok and preferred and preferred.Name
  if name == "Touch" then
    return "touch"
  end
  if name == "Gamepad" or name == "MicroGamepad" then
    return "gamepad"
  end
  if name == "KeyboardAndMouse" then
    return "pointer"
  end
  if service.KeyboardEnabled or service.MouseEnabled then
    return "pointer"
  end
  if service.GamepadEnabled then
    return "gamepad"
  end
  return service.TouchEnabled and "touch" or "pointer"
end
function State.isBlocked()
  return UIS:GetFocusedTextBox() ~= nil or GuiService.MenuIsOpen == true or GuiService.SelectedObject ~= nil
end
function State.isVisible(object)
  while object do
    if object:IsA("GuiObject") and not object.Visible then
      return false
    end
    if object:IsA("LayerCollector") and not object.Enabled then
      return false
    end
    object = object.Parent
  end
  return true
end

-- tickers
local tickers, tickConnection, ticking, tickersDirty = {}, nil, false, false
local function compactTickers()
  tickersDirty = false
  local write = 1
  for read = 1, #tickers do
    local item = tickers[read]
    if item.alive and item.scope.alive then
      tickers[write], write = item, write + 1
    end
  end
  for index = #tickers, write, -1 do
    tickers[index] = nil
  end
  if write == 1 and tickConnection then
    tickConnection:Disconnect()
    tickConnection = nil
  end
end
function State.every(scope, interval, callback)
  assert(scope.alive and type(callback) == "function" and type(interval) == "number" and interval >= 0 and interval < math.huge, "Invalid UI subscription")
  local entry = { scope = scope, interval = interval, callback = callback, elapsed = 0, alive = true }
  tickers[#tickers + 1] = entry
  local subscription = { Connected = true }
  function subscription:Disconnect()
    if not self.Connected then
      return
    end
    self.Connected, entry.alive = false, false
    scope.forget(self)
    tickersDirty = true
    if not ticking then
      compactTickers()
    end
  end
  scope.add(subscription)
  if not tickConnection then
    tickConnection = RunService.Heartbeat:Connect(function(dt)
      ticking = true
      for index = 1, #tickers do
        local item = tickers[index]
        if item and item.alive and item.scope.alive then
          item.elapsed += dt or 0
          if item.elapsed >= item.interval then
            local elapsed = item.elapsed
            item.elapsed = 0
            local ok, reason = pcall(item.callback, elapsed)
            if not ok and (not item.errorAt or os.clock() - item.errorAt >= 1) then
              item.errorAt = os.clock()
              warn("[Exodus UI] " .. tostring(reason))
            end
          end
        end
      end
      ticking = false
      if tickersDirty then
        compactTickers()
      end
    end)
  end
  return subscription
end

-- layers
local layerScope, layerParent, layerSequence, reorderQueued = nil, nil, 0, false
local layers, gameLayers = {}, {}
local function reorderLayers()
  if reorderQueued or not layerScope or not layerScope.alive then
    return
  end
  reorderQueued = true
  local owner = layerScope
  owner.defer(function()
    if layerScope ~= owner or not owner.alive then
      return
    end
    reorderQueued = false
    local ordered = {}
    for gui, entry in pairs(layers) do
      if gui.Parent == layerParent then
        ordered[#ordered + 1] = entry
      end
    end
    table.sort(ordered, function(a, b)
      return a.rank == b.rank and a.sequence < b.sequence or a.rank < b.rank
    end)
    for _, entry in ipairs(ordered) do
      entry.gui.Parent = nil
      entry.gui.Parent = layerParent
    end
  end)
end
local function watchGameLayer(gui)
  if not gui:IsA("ScreenGui") or layers[gui] or gui:GetAttribute("ExodusLayer") or gameLayers[gui] then
    return
  end
  local scope = layerScope.child()
  gameLayers[gui] = scope
  scope.connect(gui:GetPropertyChangedSignal("DisplayOrder"), function()
    if gui.DisplayOrder >= Spec.DISPLAY_ORDER then
      reorderLayers()
    end
  end)
  scope.add(function()
    gameLayers[gui] = nil
  end)
  if gui.DisplayOrder >= Spec.DISPLAY_ORDER then
    reorderLayers()
  end
end
function State.mountLayer(scope, gui, parent, rank)
  assert(parent:IsA("PlayerGui"), "Hub layers must remain in PlayerGui")
  if layerScope and layerScope.alive and layerParent ~= parent then
    layerScope.destroy()
  end
  if not layerScope or not layerScope.alive then
    local Lifetime = import("core/runtime/lifetime")
    layerParent, layerScope = parent, Lifetime.scope()
    layers, gameLayers, layerSequence = {}, {}, 0
    layerScope.connect(parent.ChildAdded, watchGameLayer)
    layerScope.connect(parent.ChildRemoved, function(child)
      if gameLayers[child] then
        gameLayers[child].destroy()
      end
    end)
    for _, child in ipairs(parent:GetChildren()) do
      watchGameLayer(child)
    end
  end
  if gameLayers[gui] then
    gameLayers[gui].destroy()
  end
  if layers[gui] then
    layers[gui]:Disconnect()
  end
  layerSequence += 1
  local entry = { gui = gui, rank = rank, sequence = layerSequence, Connected = true }
  layers[gui] = entry
  gui:SetAttribute("ExodusLayer", true)
  gui.DisplayOrder = Spec.DISPLAY_ORDER
  local entryScope = layerScope.child()
  function entry:Disconnect()
    if not self.Connected then
      return
    end
    self.Connected = false
    if layers[gui] == self then
      layers[gui] = nil
    end
    entryScope.destroy()
  end
  entryScope.connect(gui.Destroying, function()
    entry:Disconnect()
  end)
  entryScope.connect(gui:GetPropertyChangedSignal("DisplayOrder"), function()
    if gui.DisplayOrder ~= Spec.DISPLAY_ORDER then
      gui.DisplayOrder = Spec.DISPLAY_ORDER
    end
    reorderLayers()
  end)
  reorderLayers()
  scope.add(entry)
  return entry
end

-- create
function State.create(api, defaults)
  local config = assert(api.config, "api.config required")
  local values = {
    MobileNotifications = true,
    DesktopNotifications = true,
    DesktopShortcutNotifications = true,
    CornerNotifications = true,
    ExpandedControls = {},
  }
  for key, value in pairs(defaults or {}) do
    values[key] = value
  end
  local known, listeners, subscribed = {}, {}, {}
  local state = {}
  local hasObserveAll = config.observeAll ~= nil
  local batchDepth, batched, batchedNil = 0, nil, false

  -- emit
  local function emit(changes)
    if batchDepth > 0 then
      if type(changes) == "table" then
        batched = batched or {}
        for key, value in pairs(changes) do
          batched[key] = value
        end
      else
        batchedNil = true
      end
      return
    end
    for listener in pairs(listeners) do
      local ok, reason = pcall(listener, changes)
      if not ok then
        state.recordError("UI.state", reason)
      end
    end
  end
  function state.recordError(source, reason)
    if api.onError then
      api.onError(source, reason)
    elseif api.log then
      api.log(tostring(source) .. ": " .. tostring(reason))
    else
      warn("[Exodus UI] " .. tostring(source) .. ": " .. tostring(reason))
    end
  end

  -- config
  local localKeys = {}
  for key in pairs(values) do
    localKeys[key] = true
  end
  local configKeys = {}
  local function inConfig(key)
    local cached = configKeys[key]
    if cached ~= nil then
      return cached
    end
    local result
    if config.has then
      local ok, knownKey = pcall(config.has, key)
      result = ok and knownKey == true
    else
      result = not localKeys[key]
    end
    configKeys[key] = result
    return result
  end
  local function subscribe(key)
    if subscribed[key] or config.observeAll or not inConfig(key) then
      return
    end
    subscribed[key] = true
    if config.observe then
      local ok, disconnect = pcall(config.observe, key, function(changes)
        local value = type(changes) == "table" and changes[key] or changes
        if value == nil then
          local readOk, current = pcall(config.get, key)
          value = readOk and current or nil
        end
        emit(value == nil and nil or { [key] = value })
      end)
      if ok and disconnect then
        api.scope.add(disconnect)
      end
    end
  end

  -- access
  function state.get(key, fallback)
    if key == nil then
      return fallback
    end
    known[key] = true
    subscribe(key)
    local value
    if inConfig(key) then
      if config.has then
        value = config.get(key)
      else
        local ok, current = pcall(config.get, key)
        value = ok and current or nil
      end
    end
    if value == nil then
      value = values[key]
    end
    if value == nil then
      return fallback
    end
    return value
  end
  function state.set(key, value)
    known[key] = true
    subscribe(key)
    local inCfg = inConfig(key)
    if inCfg then
      local ok, accepted = pcall(config.set, key, value)
      if not ok or accepted == false then
        if not ok then
          state.recordError("UI.state", accepted)
        end
        return false
      end
    elseif localKeys[key] then
      values[key] = value
    else
      state.recordError("UI.state", "Unknown option: " .. tostring(key))
      return false
    end
    if not (inCfg and hasObserveAll) then
      emit({ [key] = value })
    end
    return true
  end
  function state.setPatch(patch)
    batchDepth += 1
    local ok, applied = pcall(function()
      for key, value in pairs(patch) do
        if not state.set(key, value) then
          return false
        end
      end
      return true
    end)
    batchDepth -= 1
    if batchDepth == 0 then
      local changes, notifyNil = batched, batchedNil
      batched, batchedNil = nil, false
      if changes and next(changes) then
        emit(changes)
      elseif notifyNil then
        emit(nil)
      end
    end
    if not ok then
      error(applied, 0)
    end
    return applied
  end

  -- observe
  function state.observe(listener)
    listeners[listener] = true
    local subscription = { Connected = true }
    function subscription:Disconnect()
      if self.Connected then
        self.Connected = false
        listeners[listener] = nil
      end
    end
    return subscription
  end
  function state.snapshot()
    local result = table.clone(values)
    for key in pairs(known) do
      local value = state.get(key)
      if value ~= nil then
        result[key] = value
      end
    end
    return result
  end
  if config.observeAll then
    local disconnect = config.observeAll(function(changes)
      if type(changes) == "table" then
        emit(changes)
      else
        emit(nil)
      end
    end)
    if disconnect then
      api.scope.add(disconnect)
    end
  end
  return state
end

return State
