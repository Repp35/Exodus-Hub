-- [[ actions ]]
--!optimize 2

-- state
local Locale = import("ui/foundation/localization")
local T = import("ui/theme/theme").current
local UIS = game:GetService("UserInputService")
local Actions = {}

-- install
function Actions.install(context)
  local kit, api, scope, options = context.kit, context.api, context.kitScope, context.options
  local desktop, inputMode = context.desktop, context.inputMode
  local read, bind, button, components = context.read, context.bind, context.button, context.components
  local drags, popup, feedback, equal = context.drags, context.popup, context.feedback, context.equal
  local shortcuts, actionHandles, states = {}, {}, {}

  -- capture
  function kit.focusable(lifetime, input)
    lifetime.connect(input.Focused, function()
      if not kit.isLocked(input) then
        input:SetAttribute("ExodusBorderHover", 2)
      end
    end)
    lifetime.connect(input.FocusLost, function()
      input:SetAttribute("ExodusBorderHover", 0)
    end)
    if input.SelectionGained then
      lifetime.connect(input.SelectionGained, function()
        input:SetAttribute("ExodusBorderHover", 2)
      end)
      lifetime.connect(input.SelectionLost, function()
        if not UIS:GetFocusedTextBox() then
          input:SetAttribute("ExodusBorderHover", 0)
        end
      end)
    end
  end
  function kit.isCapturing(input)
    return context.capture ~= nil or (input ~= nil and context.capturedInput == input)
  end
  function kit.cancelCapture()
    local pending = context.capture
    context.capture = nil
    if pending then
      pending.restore()
      if options.onCapture then
        options.onCapture(false)
      end
    end
  end
  function kit.back()
    if context.capture then
      kit.cancelCapture()
      return true
    end
    if popup.close then
      pcall(popup.close)
      return true
    end
    if kit.modal then
      pcall(kit.modal.close, false)
      return true
    end
    return false
  end
  function kit.dismiss()
    for _, reset in pairs(feedback) do
      reset()
    end
    for cancel in pairs(drags) do
      cancel()
    end
    if popup.close then
      popup.close()
    end
    kit.cancelCapture()
  end
  function kit.suspend()
    kit.suspended = true
    pcall(kit.dismiss)
  end
  function kit.resume()
    kit.suspended = false
    pcall(kit.refresh)
  end

  -- lifecycle
  function kit.destroy()
    if kit.modal then
      pcall(kit.modal.close, false)
    end
    kit.suspended = false
    pcall(kit.dismiss)
    scope.destroy()
  end
  scope.add(kit.dismiss)
  scope.connect(UIS.InputBegan, function(input)
    if not context.capture then
      if (kit.modal or popup.close) and not UIS:GetFocusedTextBox() and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
        context.capturedInput = input
        kit.back()
      end
      return
    end
    local binding
    if input.UserInputType == Enum.UserInputType.Keyboard or input.UserInputType.Name:match("^Gamepad") then
      if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
        context.capturedInput = input
        kit.cancelCapture()
        return
      end
      if input.KeyCode == Enum.KeyCode.ButtonStart or input.KeyCode == Enum.KeyCode.ButtonSelect or input.KeyCode == Enum.KeyCode.Menu then
        return
      end
      if input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Delete then
        binding = Enum.KeyCode.Unknown
      elseif input.KeyCode ~= Enum.KeyCode.Unknown then
        binding = input.KeyCode
      end
    elseif
      input.UserInputType == Enum.UserInputType.MouseButton1
      or input.UserInputType == Enum.UserInputType.MouseButton2
      or input.UserInputType == Enum.UserInputType.MouseButton3
    then
      binding = input.UserInputType
    end
    if binding then
      context.capturedInput = input
      local pending = context.capture
      kit.cancelCapture()
      pending.pick(binding)
    end
  end)
  scope.connect(UIS.WindowFocusReleased, kit.cancelCapture)

  -- actions
  function kit.resolveCallback(definition, field)
    local callback = definition[field or "onClick"] or definition.action
    if type(callback) == "function" then
      return callback
    end
    if type(callback) == "string" and api then
      local found = (api.actions and api.actions[callback]) or (api.controls and api.controls[callback])
      assert(found, "Unknown action: " .. callback)
      return found
    end
    return nil
  end
  local function actionContext()
    local context = { desktop = desktop, notify = kit.notify }
    if options.actionContext then
      for key, value in pairs(options.actionContext()) do
        context[key] = value
      end
    end
    return context
  end
  kit.actionContext = actionContext
  local function actionTable(definition)
    if type(definition.action) ~= "string" or not api then
      return nil
    end
    local found = (api.actions and api.actions[definition.action]) or (api.controls and api.controls[definition.action])
    return type(found) == "table" and found or nil
  end
  function kit.getStateOf(definition)
    local getState = definition.getState
    if type(getState) == "function" then
      return getState(api)
    end
    if type(getState) == "string" and states[getState] then
      return states[getState](api)
    end
    if definition.action and type(definition.action) == "string" and states[definition.action] then
      return states[definition.action](api)
    end
    local action = actionTable(definition)
    if action and type(action.state) == "function" then
      return action.state(api, actionContext())
    end
    return nil
  end
  function kit.hasState(definition)
    if definition.getState ~= nil or (type(definition.action) == "string" and states[definition.action] ~= nil) then
      return true
    end
    local action = actionTable(definition)
    return action ~= nil and type(action.state) == "function"
  end
  function kit.setStates(nextStates)
    states = nextStates or {}
  end

  -- commit
  local function commit(handle, definition, value)
    if not handle.enabled or handle.locked or definition.locked or kit.isLocked(handle) or (kit.isBlocked(handle) and not kit.confirming) then
      return false
    end
    if definition.key then
      if kit.write(definition.key, value) == false then
        kit.notify("Unable to update " .. tostring(definition.title or definition.key), true)
        return false
      end
      if not equal(read(definition.key), value) then
        return false
      end
    end
    local onChange = definition.onChange
    if type(onChange) == "string" then
      onChange = kit.resolveCallback(definition, "onChange")
    end
    if type(onChange) == "function" then
      local result = onChange(api, value)
      if result == false and not definition.key then
        return false
      end
    end
    local action = actionTable(definition)
    if action and type(action.onToggle) == "function" then
      if action.onToggle(api, value, actionContext()) == false then
        return false
      end
    elseif type(definition.action) == "string" and not definition.key and not onChange then
      local callback = kit.resolveCallback(definition, "action")
      if type(callback) == "function" and callback(api, value) == false then
        return false
      end
    end
    return true
  end
  kit.commit, context.commit = commit, commit

  -- shortcut
  local function shortcut(handle, key, xOffset, topAligned)
    if not key or not desktop then
      return
    end
    local cap = button(handle.Root, context.keyName(context.keyBinding(read(key))), {
      Name = "Shortcut_" .. key,
      Position = topAligned and UDim2.new(1, xOffset or -108, 0, 10) or UDim2.new(1, xOffset or -108, 0.5, -13),
      Size = UDim2.fromOffset(40, 26),
      BackgroundColor3 = T.Keybind,
      TextSize = 11,
      ZIndex = 12,
    })
    local function paint(value)
      cap.Text = context.keyName(context.keyBinding(value))
      cap:SetAttribute("ExodusBorderHover", 0)
    end
    bind(handle, key, paint)
    handle.scope.connect(cap.Activated, function()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return
      end
      kit.cancelCapture()
      cap.Text = "..."
      cap:SetAttribute("ExodusBorderHover", 2)
      if inputMode == "gamepad" then
        kit.notify("Pressione um botão do controle. B cancela a captura.", false, { category = "system" })
      end
      context.capture = {
        restore = function()
          if cap.Parent then
            paint(read(key))
          end
        end,
        owner = handle,
        pick = function(value)
          if not handle.enabled or handle.locked or kit.isLocked(handle) then
            return
          end
          local ok, reason = kit.validateShortcut(key, value)
          if not ok then
            kit.notify(reason or "Shortcut already assigned", true, { category = "system" })
            return
          end
          if kit.write(key, value) ~= false then
            paint(value)
          end
        end,
      }
      if options.onCapture then
        options.onCapture(true)
      end
    end)
    handle.scope.add(function()
      if context.capture and context.capture.owner == handle then
        kit.cancelCapture()
      end
    end)
    return cap
  end
  kit.shortcut, context.shortcut = shortcut, shortcut
  function kit.attach(definition, handle)
    if definition.shortcutKey then
      local entry = { definition = definition, handle = handle }
      if definition.shortcutPriority == 0 then
        table.insert(shortcuts, 1, entry)
      else
        shortcuts[#shortcuts + 1] = entry
      end
      handle.scope.add(function()
        local index = table.find(shortcuts, entry)
        if index then
          table.remove(shortcuts, index)
        end
      end)
    end
    if type(definition.action) == "string" then
      actionHandles[definition.action] = handle
      handle.scope.add(function()
        if actionHandles[definition.action] == handle then
          actionHandles[definition.action] = nil
        end
      end)
    end
  end

  -- triggering
  function kit.validateShortcut(key, binding)
    if binding == Enum.KeyCode.Unknown then
      return true
    end
    for _, entry in ipairs(shortcuts) do
      if entry.definition.shortcutKey ~= key and context.keyBinding(read(entry.definition.shortcutKey)) == binding then
        return false, "Atalho já usado: " .. tostring(entry.definition.title or entry.definition.shortcutKey)
      end
    end
    if options.validateShortcut then
      return options.validateShortcut(key, binding)
    end
    return true
  end
  function kit.triggerShortcut(binding, priorityOnly)
    if binding == nil or binding == Enum.KeyCode.Unknown then
      return false
    end
    for _, entry in ipairs(shortcuts) do
      local definition, handle = entry.definition, entry.handle
      if (not priorityOnly or definition.shortcutPriority == 0) and context.keyBinding(read(definition.shortcutKey)) == binding then
        if handle.locked or definition.locked or kit.isLocked(handle) then
          return false
        end
        if definition.abilityOnly and options.abilitiesEnabled and not options.abilitiesEnabled() then
          return false
        end
        if not handle.activate or not handle.activate() then
          return false
        end
        if not definition.silentShortcut then
          local message = tostring(Locale.translate(definition.title or definition.key or "Option"))
          if definition.kind == "toggle" or definition.kind == "checkbox" then
            message = message .. " " .. (handle.getValue() and "On" or "Off")
          end
          kit.notify(message, false, { category = "shortcut", topic = definition.action or definition.key })
        end
        return true
      end
    end
    return false
  end
  function kit.refreshStates()
    for name, readState in pairs(states) do
      local handle = actionHandles[name]
      if handle and handle.setValue then
        handle.setValue(readState(api))
      end
    end
  end

  -- modal
  function kit.openModal(definition, renderBody)
    return import("ui/overlay/modal").open(kit, definition, renderBody)
  end
  function kit.confirm(definition)
    definition = table.clone(definition or {})
    definition.title = definition.title or "Confirmar ação"
    definition.actions = definition.actions
      or {
        { id = "cancel", label = "Cancelar" },
        { id = "confirm", label = definition.confirmText or "Confirmar", primary = true },
      }
    definition.confirmText = nil
    return kit.openModal(definition)
  end
  function kit.openColorModal(initial, onCommit)
    return components.__openColorModal(initial, onCommit)
  end
end

return Actions
