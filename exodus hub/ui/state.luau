-- [[ ui/state: config adapter, input mode, screen layers, shared ticker ]]
--!optimize 2
--
-- state.create(api, defaults) adapts core's api.config { get, set, observe }
-- to what the UI needs: get(key, fallback), set(key, value) -> boolean,
-- setPatch(patch) -> boolean, observe(fn(changes)) -> disconnect,
-- snapshot(), recordError(source, reason). Keys the UI reads are subscribed
-- individually unless api.config.observeAll(fn) is provided. UI-internal
-- keys fall back to `defaults` when config has no value yet.
-- state.inputMode() -> "touch" | "gamepad" | "pointer"; state.isBlocked()
-- state.mountLayer(scope, gui, parent, rank): keeps hub ScreenGuis above
-- game ScreenGuis at max DisplayOrder, ordered by rank then insertion.
-- state.every(scope, interval, fn): one shared Heartbeat for all pollers.
-- state.isVisible(object): ancestor Visible/Enabled chain.

local Theme = import("ui/theme")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")

local State = {}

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

-- Shared ticker -------------------------------------------------------------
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

-- Screen layers -------------------------------------------------------------
-- PlayerGui stays below Roblox CoreGui. Equal display orders use insertion
-- order, so hub layers re-insert themselves whenever a game GUI reaches the
-- same DisplayOrder.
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
    if gui.DisplayOrder >= Theme.DISPLAY_ORDER then
      reorderLayers()
    end
  end)
  scope.add(function()
    gameLayers[gui] = nil
  end)
  if gui.DisplayOrder >= Theme.DISPLAY_ORDER then
    reorderLayers()
  end
end

function State.mountLayer(scope, gui, parent, rank)
  assert(parent:IsA("PlayerGui"), "Hub layers must remain in PlayerGui")
  if not layerScope or not layerScope.alive then
    local Lifetime = import("core/lifetime")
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
  assert(parent == layerParent, "Mixed PlayerGui layer owners")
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
  gui.DisplayOrder = Theme.DISPLAY_ORDER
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
    if gui.DisplayOrder ~= Theme.DISPLAY_ORDER then
      gui.DisplayOrder = Theme.DISPLAY_ORDER
    end
    reorderLayers()
  end)
  reorderLayers()
  scope.add(entry)
  return entry
end

-- Config adapter ------------------------------------------------------------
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

  local function emit(changes)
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

  local function subscribe(key)
    if subscribed[key] or config.observeAll then
      return
    end
    subscribed[key] = true
    if config.observe then
      local disconnect = config.observe(key, function(value)
        if value == nil then
          value = config.get(key)
        end
        emit({ [key] = value })
      end)
      if disconnect then
        api.scope.add(disconnect)
      end
    end
  end

  function state.get(key, fallback)
    if key == nil then
      return fallback
    end
    known[key] = true
    subscribe(key)
    local value = config.get(key)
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
    if config.set(key, value) == false then
      return false
    end
    -- api.config.observe may not echo our own write; notify locally either
    -- way. Duplicate emits are harmless: refreshes are value-guarded.
    emit({ [key] = value })
    return true
  end

  function state.setPatch(patch)
    local applied = {}
    for key, value in pairs(patch) do
      known[key] = true
      subscribe(key)
      if config.set(key, value) == false then
        return false
      end
      applied[key] = value
    end
    if next(applied) then
      emit(applied)
    end
    return true
  end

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
      result[key] = state.get(key)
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
