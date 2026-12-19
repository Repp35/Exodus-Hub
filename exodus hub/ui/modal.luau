-- [[ ui/modal: original instant modal with stacking, blur and footer actions ]]
--!optimize 2
--
-- modal.open(kit, definition, renderBody?) -> handle { scope, close,
-- content, panel, kit, controls, getValues() } or nil when there is no
-- PlayerGui yet. definition: title, description, name, width, height,
-- minWidth, minHeight, components (flat component definitions; values are
-- drafted unless component.live), actions ({id, label, primary?, width?},
-- 1-3), onAction(id, close, handle), onConfirm(values, handle),
-- onClose(confirmed), blur, blurSize, overlayTransparency, dismissOnOutside.
-- Animated like Fluent dialogs: the dark backdrop fades in WITH
-- backdrop blur behind it (UIBlur synced to the fade, scene
-- BlurEffect fallback), the panel scales/fades from the center,
-- and closing reverses both before the scope is destroyed and
-- onClose fires. Primary action accent, accent scrollbar.
-- Returning false from onAction/onConfirm keeps the modal open.

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local State = import("ui/state")
local Locale = import("ui/localization")
local T, FONT, TEXT = Theme.current, Spec.FONT, Spec.TEXT

local Modal = {}

local function finite(value)
  local number = tonumber(value)
  return number and number == number and number > -math.huge and number < math.huge and number or nil
end

function Modal.open(kit, definition, renderBody)
  assert(kit.scope.alive, "Kit is destroyed")
  definition = definition or {}
  assert(type(definition) == "table", "Modal definition must be a table")
  local fields = {
    title = true,
    description = true,
    name = true,
    width = true,
    height = true,
    minWidth = true,
    minHeight = true,
    components = true,
    actions = true,
    onAction = true,
    onConfirm = true,
    onClose = true,
    blur = true,
    blurSize = true,
    overlayTransparency = true,
    dismissOnOutside = true,
  }
  for key in pairs(definition) do
    assert(fields[key], "Unknown modal option: " .. tostring(key))
  end
  for _, field in ipairs({ "width", "height", "minWidth", "minHeight", "blurSize" }) do
    assert(
      definition[field] == nil or type(definition[field]) == "number" and finite(definition[field]) and definition[field] > 0,
      "Modal " .. field .. " must be a positive number"
    )
  end
  local controlIds = {}
  for index, component in ipairs(definition.components or {}) do
    assert(type(component) == "table" and type(kit.Components[component.kind]) == "function", "Unknown modal component at " .. index)
    assert(component.kind ~= "group", "Groups require page children; modal components are flat")
    if component.kind ~= "readout" and component.kind ~= "divider" and component.kind ~= "progressBar" and component.kind ~= "display" then
      local caption = component.title or component.text
      assert(type(caption) == "string" and caption:match("%S"), "Modal component requires a title or text")
    end
    local id = component.id or component.key or tostring(index)
    assert(type(id) == "string" and id ~= "" and not controlIds[id], "Duplicate or invalid modal component id")
    controlIds[id] = true
  end
  local actions = definition.actions or {
    { id = "cancel", label = "Cancelar" },
    { id = "confirm", label = "Concluir", primary = true },
  }
  assert(#actions >= 1 and #actions <= 3, "Modal footer requires one to three actions")
  local actionIds, primary = {}, 0
  for _, action in ipairs(actions) do
    assert(type(action.id) == "string" and action.id ~= "" and not actionIds[action.id], "Duplicate or invalid modal action id")
    assert(type(action.label) == "string" and action.label:match("%S"), "Modal action requires a label")
    actionIds[action.id] = true
    primary += action.primary and 1 or 0
  end
  assert(primary <= 1, "Modal footer can have only one primary action")

  local previous = kit.modal
  kit.suspend()
  -- Everything after suspend is guarded: any throw before the modal
  -- is presented restores the previous state instead of leaving
  -- kit.suspended stuck behind an invisible modal.
  local owner
  local setupOk, setupError = pcall(function()
    owner = (previous and previous.scope or kit.scope).child()
  end)
  if not setupOk then
    if previous and previous.scope.alive then
      kit.suspended = true
    else
      kit.resume()
    end
    error(setupError, 0)
  end
  local playerGui = kit.parent and kit.parent.Parent
  if not playerGui then
    pcall(owner.destroy)
    if previous and previous.scope.alive then
      kit.suspended = true
      kit.resumeMotions()
    else
      kit.resume()
    end
    return nil
  end
  local depth = previous and (previous.depth or 0) + 1 or 0
  local closed, presented, busy = false, false, false
  local backdrop, panel, panelScale, entrance, sceneBlur, modalMotion
  local overlay = definition.overlayTransparency or Theme.TRANSPARENCY.DialogHolder
  local handle = { scope = owner, kit = kit, controls = {} }

  local function restorePrevious()
    if kit.modal and kit.modal.scope == owner then
      kit.modal = previous
      if previous and previous.scope.alive then
        kit.resumeMotions()
        kit.suspended = true -- previous modal still owns the suspension
      else
        kit.resume()
      end
    elseif not kit.modal then
      -- Nobody owns the suspension anymore: never leave it stuck.
      kit.resume()
    end
  end

  local function finishClose(confirmed)
    pcall(owner.destroy)
    pcall(restorePrevious)
    if definition.onClose then
      local okClose, closeError = pcall(definition.onClose, confirmed == true)
      if not okClose and kit.state and kit.state.recordError then
        pcall(kit.state.recordError, "UI.modal", closeError)
      end
    end
  end

  local function closeModal(confirmed)
    if closed then
      return
    end
    closed = true
    if not presented or not panel or not panel.Parent or not modalMotion then
      finishClose(confirmed)
      return
    end
    -- Reverse the entrance: panel shrinks/fades, backdrop (and its
    -- blur, mirrored by ui/blur) fades out, then teardown runs.
    backdrop.Active = false
    panel.Active = false
    local done = false
    local function finish()
      if not done then
        done = true
        finishClose(confirmed)
      end
    end
    if entrance then
      modalMotion.play(entrance, "surface", { Value = 0.97 })
    end
    if sceneBlur then
      modalMotion.play(sceneBlur, "surface", { Size = 0 })
    end
    modalMotion.group(panel, "surface", { GroupTransparency = 1 })
    modalMotion.play(backdrop, "surface", { BackgroundTransparency = 1 }, finish)
    owner.delay(Spec.MOTION.surface.duration * 1.6 + 0.2, finish)
  end
  handle.close = closeModal
  kit.modal = { scope = owner, close = closeModal, root = nil, depth = depth, presented = false }
  owner.add(function()
    if not closed then
      closed = true
      local notify = presented
      pcall(restorePrevious)
      if notify and definition.onClose then
        pcall(definition.onClose, false)
      end
    end
  end)

  local ok, result = xpcall(function()
    local inst = kit.instance
    local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(800, 600)
    local width = math.min(definition.width or 420, math.max(definition.minWidth or 280, viewport.X - 24))
    local height = definition.height or 200
    local portal = inst("ScreenGui", {
      Name = definition.name or "ExodusModal",
      ResetOnSpawn = false,
      IgnoreGuiInset = true,
      DisplayOrder = Spec.DISPLAY_ORDER,
      ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, playerGui)
    owner.add(portal)
    owner.add(State.mountLayer(owner, portal, playerGui, Spec.SCREEN_LAYERS.modal + depth))
    backdrop = inst("TextButton", {
      Name = "ModalBlocker",
      Size = UDim2.fromScale(1, 1),
      BackgroundColor3 = T.DialogHolder,
      BackgroundTransparency = 1,
      Text = "",
      Active = true,
      ZIndex = 1,
    }, portal)
    panel = inst("CanvasGroup", {
      Name = "Panel",
      AnchorPoint = Vector2.new(0.5, 0.5),
      Position = UDim2.fromScale(0.5, 0.5),
      Size = UDim2.fromOffset(width, height),
      BackgroundColor3 = T.Dialog,
      BackgroundTransparency = Theme.TRANSPARENCY.Dialog,
      GroupTransparency = 1,
      ZIndex = 3,
    }, portal)
    handle.panel = panel
    kit.modal.root = panel
    panelScale = inst("UIScale", { Scale = math.min(1, math.max(0.1, (viewport.X - 24) / width), math.max(0.1, (viewport.Y - 24) / height)) }, panel)
    modalMotion = kit.createMotion(owner)
    entrance = inst("NumberValue", { Name = "ModalEntrance", Value = 0.97 }, panel)
    if definition.blur ~= false and Theme.BLUR.Enabled ~= false then
      -- The dark backdrop itself carries backdrop blur, synced to
      -- its fade by ui/blur (modifier transparency mirrors the
      -- backdrop), so the game behind the modal is blurred, not
      -- just darkened. Clients without UIBlur get the scene
      -- BlurEffect fallback, animated in/out with the modal.
      if not kit.blur(backdrop) then
        sceneBlur = Instance.new("BlurEffect")
        sceneBlur.Name, sceneBlur.Size = "ExodusModalBlur", 0
        sceneBlur.Parent = game:GetService("Lighting")
        owner.add(sceneBlur)
      end
    end
    kit.blur(panel)
    owner.connect(backdrop.Activated, function()
      if kit.modal and kit.modal.scope == owner and definition.dismissOnOutside == true then
        closeModal(false)
      end
    end)
    kit.corner(panel, Theme.RADIUS.Panel)
    kit.stroke(panel) -- CanvasGroup surface: generic outer outline
    kit.typography(panel, Locale.translate(definition.title or "Modal"), "page", {
      Name = "Title",
      Position = UDim2.fromOffset(18, 14),
      Size = UDim2.new(1, -80, 0, 30),
      TextSize = TEXT.title,
      Font = FONT.strong,
      ZIndex = 5,
    })
    local close = kit.button(panel, "", {
      Name = "Close",
      Position = UDim2.new(1, -48, 0, 12),
      Size = UDim2.fromOffset(32, 30),
      TextSize = 20,
      ZIndex = 6,
    })
    kit.icon(close, "close", { Size = UDim2.fromOffset(14, 14) })
    owner.connect(close.Activated, function()
      closeModal(false)
    end)
    local content = inst("ScrollingFrame", {
      CanvasSize = UDim2.new(),
      AutomaticCanvasSize = Enum.AutomaticSize.Y,
      ScrollBarThickness = Spec.SCROLLBAR,
      ScrollBarImageColor3 = T.DialogScrollbar,
      ScrollingDirection = Enum.ScrollingDirection.Y,
      Name = "Content",
      Position = UDim2.fromOffset(18, 54),
      Size = UDim2.new(1, -36, 1, -122),
      BackgroundTransparency = 1,
      ZIndex = 4,
    }, panel)
    handle.content = content
    function handle.getValues()
      local values = {}
      for id, control in pairs(handle.controls) do
        if control.getValue then
          values[id] = control.getValue()
        end
      end
      return values
    end
    local contentLayout
    if definition.description or definition.components or renderBody then
      inst("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, content)
      contentLayout = inst("UIListLayout", {
        Padding = UDim.new(0, Spec.CARD_GAP),
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
      }, content)
      if definition.description then
        kit.typography(content, Locale.translate(definition.description, true), "description", {
          Name = "Description",
          Size = UDim2.new(1, -8, 0, 0),
          AutomaticSize = Enum.AutomaticSize.Y,
          TextWrapped = true,
          TextTruncate = Enum.TextTruncate.None,
          TextYAlignment = Enum.TextYAlignment.Top,
          LayoutOrder = 0,
          ZIndex = 5,
        })
      end
      for index, component in ipairs(definition.components or {}) do
        local id = component.id or component.key or tostring(index)
        local draft = table.clone(component)
        if component.live ~= true then
          if draft.value == nil and draft.key then
            draft.value = kit.read(draft.key, draft.default)
          end
          draft.key = nil
          draft.shortcutKey = nil
        end
        local control = kit.Components[component.kind](content, draft)
        control.Root.LayoutOrder = index
        handle.controls[id] = control
        if control.enabled == false or control.locked then
          control.setEnabled(control.enabled)
        end
        owner.add(control, control.destroy)
      end
    end
    local slot = math.max(1, math.floor((width - 36 - (#actions - 1) * 8) / math.max(1, #actions)))
    local actionWidths, totalWidth = {}, math.max(0, #actions - 1) * 8
    for index, action in ipairs(actions) do
      actionWidths[index] = math.min(action.width or 112, slot)
      totalWidth += actionWidths[index]
    end
    local actionX = width - 18 - totalWidth
    for index, action in ipairs(actions) do
      local size, x = actionWidths[index], actionX
      actionX += size + 8
      local item = kit.button(panel, action.label or action.id, {
        Name = "Action_" .. tostring(action.id),
        Position = UDim2.new(0, x, 1, -52),
        Size = UDim2.fromOffset(size, 34),
        BackgroundColor3 = action.primary and T.DialogButtonPrimary or T.DialogButton,
        ZIndex = 6,
      })
      local restY = item.Position.Y.Offset
      item.Position = UDim2.new(0, x, 1, restY + 8)
      modalMotion.play(item, "control", { Position = UDim2.new(0, x, 1, restY) })
      owner.connect(item.Activated, function()
        if not kit.modal or kit.modal.scope ~= owner or busy or closed then
          return
        end
        busy, item.Active = true, false
        local acceptedOk, accepted = pcall(function()
          local actionResult = definition.onAction and definition.onAction(action.id, closeModal, handle)
          if not owner.alive or closed then
            return false
          end
          if actionResult ~= false and action.primary and definition.onConfirm then
            actionResult = definition.onConfirm(handle.getValues(), handle)
          end
          return actionResult
        end)
        busy = false
        if not owner.alive or closed then
          return
        end
        item.Active = true
        if not acceptedOk then
          pcall(kit.notify, tostring(accepted), true)
          return
        end
        if accepted ~= false then
          closeModal(action.primary == true)
        end
      end)
    end
    if renderBody then
      renderBody(content, owner, handle)
    end
    local function resize()
      if not owner.alive or closed then
        return
      end
      local camera = workspace.CurrentCamera
      local view = camera and camera.ViewportSize or viewport
      if contentLayout and definition.height == nil then
        height = math.clamp(
          math.ceil(contentLayout.AbsoluteContentSize.Y / math.max(0.01, panelScale.Scale)) + 130,
          definition.minHeight or 170,
          math.max(definition.minHeight or 170, math.min(520, view.Y - 32))
        )
        local size = UDim2.fromOffset(width, height)
        if panel.Size ~= size then
          panel.Size = size
        end
      end
      panelScale.Scale = math.max(0.1, math.min(1, (view.X - 24) / width, (view.Y - 24) / height)) * entrance.Value
    end
    owner.connect(entrance:GetPropertyChangedSignal("Value"), resize)
    if contentLayout then
      owner.connect(contentLayout:GetPropertyChangedSignal("AbsoluteContentSize"), resize)
    end
    if workspace.CurrentCamera then
      owner.connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), resize)
    end
    resize()
    owner.defer(resize)
    -- Entrance: backdrop + blur fade in, panel pops from center.
    modalMotion.play(backdrop, "surface", { BackgroundTransparency = overlay })
    if sceneBlur then
      modalMotion.play(sceneBlur, "surface", { Size = definition.blurSize or Theme.BLUR.ModalSceneSize })
    end
    modalMotion.group(panel, "surface", { GroupTransparency = 0 })
    owner.delay(Spec.MOTION.surface.duration * 2 + 0.3, function()
      if not closed and panel.Parent then
        panel.GroupTransparency = 0
        backdrop.BackgroundTransparency = overlay
      end
    end)
    modalMotion.play(entrance, "surface", { Value = 1 })
    presented = true
    if kit.modal and kit.modal.scope == owner then
      kit.modal.presented = true
    end
    return handle
  end, function(reason)
    return debug.traceback(tostring(reason), 2)
  end)
  if not ok then
    closed = true
    pcall(owner.destroy)
    pcall(restorePrevious)
    error(result, 0)
  end
  return result
end

return Modal
