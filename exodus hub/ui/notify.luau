-- [[ ui/notify: corner card + toast/persistent surface.
-- Both channels are the same material as the menu panel: Panel
-- base color, Panel transparency with backdrop blur behind it,
-- and the one generic outline (theme Outline Thickness, inset by
-- that thickness, gradient derived from the Panel base by the
-- borderGradient algorithm, outer border a little less bright --
-- exactly the panel's border, same as a component's outline).
-- No bubble: no severity-tinted bright outline, no extra
-- translucency, no pill radius. Corner: newest first, same id
-- recreates. Toast: oldest first, same id updates in place.
-- No animations: cards appear at their final measured size and
-- position and disappear instantly on expiry/dismiss. ]]
--!optimize 2
--
-- notify.create({ scope, api, state, desktop = fn() -> boolean,
--   }) -> {
--   show(title, body, opts?) -> handle { id, dismiss(), update(body, kind?) } | false
--     opts: channel = "corner" (default) | "toast", id, kind
--     ("info"|"success"|"warning"|"critical"), duration (seconds | false =
--     manual), color, segments, important, category, topic, force
--     (skip policy)
--   Text API (standard): body is a string, or segments = { part, ... }
--     where part is a string or
--     { text, color = Color3?, size = px?, bold = bool?,
--       transparency = 0..1? }
--     size is absolute TextSize px (clamped 8..24; channel defaults are
--     corner 12, toast 11), so hierarchy reads the same in both channels:
--       segments = {
--         { text = "Exodus Hub\n", size = 10, bold = true,
--           transparency = 0.25 },
--         { text = "Murder Mystery", size = 13, bold = true },
--       }
--     Text is always escaped; measurement uses the largest part size so
--     the card never cuts text. toast/persistent accept the same
--     string-or-segments message.
--   toast(message, important?, event?, duration?)  -- interaction balloon
--   persistent(message, id?, kind?, duration?)     -- toast channel, by id
--   clear(id) dismiss(id) clearManual() exitAll(onComplete?) destroy()
-- }
-- Policy (opt-in): critical/lifecycle always show; every other
-- channel needs its config key == true (corner: CornerNotifications;
-- toast: Desktop/MobileNotifications, system only, shortcut toasts
-- also DesktopShortcutNotifications on desktop).

local Theme = import("ui/theme")
local Spec = import("ui/spec")
local Blur = import("ui/blur")
local State = import("ui/state")
local T = Theme.current
local TextService = game:GetService("TextService")

local Notify = {}

local function escape(value)
  local text = tostring(value):gsub("&", "&amp;")
  text = text:gsub("<", "&lt;")
  text = text:gsub(">", "&gt;")
  text = text:gsub("\"", "&quot;")
  return text
end

-- Returns richText, plainText, isRich, largestPartSize (nil when no part
-- declares a size, so channels keep their default).
local function render(message)
  if type(message) ~= "table" then
    return tostring(message or ""), tostring(message or ""), false, nil
  end
  local rich, plain, largest = {}, {}, nil
  for _, part in ipairs(message) do
    local value = type(part) == "table" and tostring(part.text or "") or tostring(part)
    plain[#plain + 1] = value
    local text = escape(value)
    if type(part) == "table" then
      local attrs = {}
      if typeof(part.color) == "Color3" then
        local color = part.color
        attrs[#attrs + 1] = string.format("color=\"rgb(%d,%d,%d)\"", math.round(color.R * 255), math.round(color.G * 255), math.round(color.B * 255))
      end
      local size = tonumber(part.size)
      if size and size == size then
        size = math.clamp(math.round(size), 8, 24)
        largest = math.max(largest or 0, size)
        attrs[#attrs + 1] = string.format("size=\"%d\"", size)
      end
      local transparency = tonumber(part.transparency)
      if transparency and transparency == transparency then
        attrs[#attrs + 1] = string.format("transparency=\"%.2f\"", math.clamp(transparency, 0, 1))
      end
      if #attrs > 0 then
        text = "<font " .. table.concat(attrs, " ") .. ">" .. text .. "</font>"
      end
      if part.bold then
        text = "<b>" .. text .. "</b>"
      end
    end
    rich[#rich + 1] = text
  end
  return table.concat(rich), table.concat(plain), true, largest
end

local function durationOf(value, default)
  if value == false then
    return false
  end
  local seconds = tonumber(value)
  if not seconds or seconds ~= seconds or seconds <= 0 or seconds == math.huge then
    seconds = default
  end
  return math.clamp(seconds, 0.5, 60)
end
Notify.duration = durationOf

function Notify.shouldShow(config, desktop, event)
  config = config or {}
  event = event or {}
  if event.category == "critical" or event.category == "lifecycle" then
    return true
  end
  if event.channel == "corner" then
    return config.CornerNotifications == true
  end
  local enabled = config[desktop and "DesktopNotifications" or "MobileNotifications"] == true
  if not enabled then
    return false
  end
  if event.category == "system" then
    return true
  end
  return desktop and event.category == "shortcut" and config.DesktopShortcutNotifications == true
end

local function inst(class, properties, parent)
  local object = Instance.new(class)
  if object:IsA("GuiObject") then
    object.BorderSizePixel = 0
    object.AutoLocalize = false
  end
  if object:IsA("GuiButton") then
    object.AutoButtonColor = false
  end
  for key, value in pairs(properties or {}) do
    if key == "Font" and (typeof(value) == "FontFace" or typeof(value) == "Font") then
      object.FontFace = value
    else
      object[key] = value
    end
  end
  object.Parent = parent
  return object
end

local function corner(root, radius)
  return inst("UICorner", { CornerRadius = UDim.new(0, radius) }, root)
end

function Notify.create(options)
  local scope = assert(options.scope, "notify scope required")
  local api, state = options.api, options.state
  local cards, order = {}, {} -- id -> card, order = newest first per channel stack
  local sequence = 0
  local gui, layerFrame

  local function viewport()
    local camera = workspace.CurrentCamera
    return camera and camera.ViewportSize or Vector2.new(1920, 1080)
  end

  local function layer()
    if layerFrame and layerFrame.Parent then
      return layerFrame
    end
    local player = api and api.player or game:GetService("Players").LocalPlayer
    local parent = player and player:FindFirstChildOfClass("PlayerGui")
    if not parent then
      return nil
    end
    gui = inst("ScreenGui", {
      Name = "ExodusPersistentNotifications",
      ResetOnSpawn = false,
      IgnoreGuiInset = true,
      DisplayOrder = Spec.DISPLAY_ORDER,
      ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, parent)
    scope.add(gui)
    scope.add(State.mountLayer(scope, gui, parent, Spec.SCREEN_LAYERS.notifications))
    -- Full-screen layer must never sink input meant for minis,
    -- the panel or the game: cards are the only interactive part.
    layerFrame =
      inst("CanvasGroup", { Name = "NotificationLayer", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Active = false, ZIndex = 110 }, gui)
    return layerFrame
  end

  local function measure(card)
    local view = viewport()
    if card.channel == "toast" then
      local textSize = math.max(11, card.textSize or 11)
      local maxWidth = math.max(24, math.min(280, view.X - 24))
      -- Measure with the strong face: rich segments may be bold, and
      -- the plain text at the largest segment size in a bold face is
      -- the conservative bound, deterministic from the first frame.
      local bounds = TextService:GetTextSize(card.plain, textSize, Spec.measureFont("strong"), Vector2.new(math.max(1, maxWidth - 20), 100000))
      local width = math.min(maxWidth, math.max(math.min(80, maxWidth), math.ceil(bounds.X) + 22))
      bounds = TextService:GetTextSize(card.plain, textSize, Spec.measureFont("strong"), Vector2.new(math.max(1, width - 20), 100000))
      local height = math.max(26, math.ceil(bounds.Y) + 14)
      return width, math.min(math.max(26, view.Y - 48), height)
    end
    local width = math.max(1, math.min(286, view.X - 28))
    local bounds =
      TextService:GetTextSize(card.plain, math.max(12, card.textSize or 12), Spec.measureFont("strong"), Vector2.new(math.max(1, width - 30), 10000))
    return width, math.clamp(bounds.Y + 42, 64, 108)
  end

  local function targetPosition(card, offset)
    if card.channel == "toast" then
      return UDim2.new(0.5, 0, 1, -offset)
    end
    return UDim2.new(1, -14, 1, -offset)
  end

  -- Reflow, instant: corner stack newest first from offset 14,
  -- toast stack oldest first from offset 24. Size and position
  -- land on their final values immediately.
  local function reflow()
    local offset = 14
    for _, id in ipairs(order) do
      local card = cards[id]
      if card and card.channel == "corner" and not card.exiting then
        local width, height = measure(card)
        card.width, card.height = width, height
        card.Root.Size = UDim2.fromOffset(width, height)
        card.Root.Position = targetPosition(card, offset)
        card.Root.GroupTransparency = 0
        card.Root.Visible = true
        offset += height + 8
      end
    end
    offset = 24
    for index = #order, 1, -1 do
      local card = cards[order[index]]
      if card and card.channel == "toast" and not card.exiting then
        local width, height = measure(card)
        card.width, card.height = width, height
        card.Root.Size = UDim2.fromOffset(width, height)
        card.Root.Position = targetPosition(card, offset)
        card.Root.GroupTransparency = 0
        card.Root.Visible = true
        offset += height + 8
      end
    end
  end

  local dismiss
  local function armTimer(card)
    card.scope.remove("expiry")
    if not card.duration then
      return
    end
    local expiry = task.delay(card.duration, function()
      card.scope.forget("expiry")
      if cards[card.id] == card then
        dismiss(card.id)
      end
    end)
    card.scope.add("expiry", function()
      task.cancel(expiry)
    end)
  end

  dismiss = function(id)
    local card = cards[id]
    if not card or card.exiting then
      return false
    end
    card.exiting = true
    cards[id] = nil
    local index = table.find(order, id)
    if index then
      table.remove(order, index)
    end
    card.scope.destroy()
    reflow()
    return true
  end

  -- The one generic outline, built exactly as kit.stroke builds
  -- it for any surface: an inset frame (inset = outline
  -- thickness) whose stroke gradient comes from borderGradient
  -- over the surface's own background -- here the Panel base, so
  -- the notification border is the menu border: same thickness
  -- and behavior as a component outline, a little less bright.
  -- (The old bubble derived the gradient from a bright severity
  -- accent, which is why it read as a pale glowing contour.)
  local function outline(root, radius)
    local inset = Theme.OUTLINE.Thickness
    local frame = inst("Frame", {
      Name = "Outline",
      Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
      Position = UDim2.fromOffset(inset, inset),
      BackgroundTransparency = 1,
      Active = false,
      ZIndex = 114,
    }, root)
    corner(frame, math.max(0, radius - inset))
    local line = inst("UIStroke", {
      Color = Color3.new(1, 1, 1),
      Thickness = Theme.OUTLINE.Thickness,
      Transparency = 0,
      ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    inst("UIGradient", { Rotation = Theme.OUTLINE.GradientRotation, Color = Theme.borderGradient(root.BackgroundColor3, 0, true) }, line)
    return line
  end

  local function buildCard(channel, title, bodyText, plain, rich, opts)
    local parent = layer()
    if not parent then
      return nil
    end
    local owner = scope.child()
    local background = T.Panel
    local radius = channel == "toast" and Theme.RADIUS.Toast or Theme.RADIUS.Notification
    local root = inst("CanvasGroup", {
      Name = "Notice",
      AnchorPoint = channel == "toast" and Vector2.new(0.5, 1) or Vector2.new(1, 1),
      BackgroundColor3 = background,
      BackgroundTransparency = Theme.TRANSPARENCY.Notification,
      GroupTransparency = 0,
      Active = false,
      Visible = false,
      ClipsDescendants = true,
      ZIndex = 110,
    }, parent)
    owner.add(root)
    Blur.apply(root, owner)
    corner(root, radius)
    local card = {
      Root = root,
      scope = owner,
      channel = channel,
      plain = plain,
      manual = false,
      exiting = false,
      width = 0,
      height = 0,
      kind = opts.kind,
      outline = nil,
    }
    card.outline = outline(root, radius)
    if channel == "corner" then
      inst("TextLabel", {
        Name = "Title",
        Position = UDim2.fromOffset(14, 7),
        Size = UDim2.new(1, -48, 0, 20),
        BackgroundTransparency = 1,
        Text = tostring(title or ""),
        TextColor3 = T.NotificationTitle,
        Font = Spec.FONT.strong,
        TextSize = 13,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 111,
      }, root)
      local body = inst("ScrollingFrame", {
        Name = "Body",
        Position = UDim2.fromOffset(14, 30),
        Size = UDim2.new(1, -28, 1, -40),
        BackgroundTransparency = 1,
        CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 2,
        ZIndex = 111,
      }, root)
      card.bodyLabel = inst("TextLabel", {
        Size = UDim2.new(1, -4, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = bodyText,
        RichText = rich,
        TextColor3 = T.NotificationText,
        Font = Spec.FONT.body,
        TextSize = 12,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 112,
      }, body)
      card.close = inst("TextButton", {
        Position = UDim2.new(1, -30, 0, 4),
        Size = UDim2.fromOffset(26, 26),
        BackgroundTransparency = 1,
        Text = "×",
        TextColor3 = T.NotificationText,
        TextTransparency = Theme.TRANSPARENCY.SecondaryText,
        TextSize = 20,
        ZIndex = 113,
      }, root)
      owner.connect(card.close.Activated, function()
        if cards[card.id] == card then
          dismiss(card.id)
        end
      end)
    else
      local body = inst("ScrollingFrame", {
        Name = "Body",
        Position = UDim2.fromOffset(10, 6),
        Size = UDim2.new(1, -20, 1, -12),
        BackgroundTransparency = 1,
        CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 0,
        ScrollBarImageColor3 = T.NotificationScrollbar,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Active = false,
        ClipsDescendants = true,
        ZIndex = 111,
      }, root)
      card.bodyLabel = inst("TextLabel", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = bodyText,
        RichText = rich,
        TextColor3 = T.ToastText,
        Font = Spec.FONT.medium,
        TextSize = 11,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 112,
      }, body)
    end
    return card
  end

  -- Same-id toast update / revival, original surface behavior:
  -- message, kind, size and expiry refresh on the live card.
  local function updateToast(card, text, plain, rich, textSize, opts)
    card.exiting = false
    card.plain = plain
    card.textSize = textSize
    card.kind = opts.kind or card.kind
    card.bodyLabel.Text = text
    card.bodyLabel.RichText = rich
    card.Root.BackgroundColor3 = T.Panel
    card.Root.BackgroundTransparency = Theme.TRANSPARENCY.Notification
    card.Root.Visible = true
    card.duration = durationOf(opts.duration, 2.5)
    card.manual = card.duration == false
    if not table.find(order, card.id) then
      table.insert(order, card.id)
    end
    armTimer(card)
    reflow()
    return card.handle
  end

  local function show(title, body, opts)
    if not scope.alive then
      return false
    end
    opts = opts or {}
    local channel = opts.channel == "toast" and "toast" or "corner"
    local snapshotOk, snapshot = pcall(function()
      return state and state.snapshot()
    end)
    local config = snapshotOk and type(snapshot) == "table" and snapshot or {}
    local event = { category = opts.category or (opts.important and "critical" or "system"), topic = opts.topic or opts.id, channel = channel }
    if not opts.force and not Notify.shouldShow(config, options.desktop and options.desktop() or true, event) then
      if opts.id then
        dismiss(opts.id)
      end
      return false
    end
    sequence += 1
    local id = opts.id or (channel .. ":" .. sequence)
    local text, plain, rich, textSize = render(opts.segments or body)
    local existing = cards[id]
    if existing and existing.channel == "toast" and channel == "toast" then
      return updateToast(existing, text, plain, rich, textSize, opts)
    end
    dismiss(id)
    if channel == "corner" then
      local count = 0
      for _, otherId in ipairs(order) do
        if cards[otherId] and cards[otherId].channel == "corner" then
          count += 1
        end
      end
      while count >= 3 do
        local victim
        for index = #order, 1, -1 do
          local candidate = cards[order[index]]
          if candidate and candidate.channel == "corner" and not candidate.manual then
            victim = order[index]
            break
          end
        end
        if not victim then
          break
        end
        dismiss(victim)
        count -= 1
      end
    end
    local card = buildCard(channel, title, text, plain, rich, opts)
    if not card then
      return false
    end
    card.textSize = textSize
    card.id = id
    card.duration = durationOf(opts.duration, channel == "corner" and 5 or 2.5)
    card.manual = card.duration == false
    if card.close then
      card.close.Visible = card.duration ~= false
    end
    local width, height = measure(card)
    card.width, card.height = width, height
    card.Root.Size = UDim2.fromOffset(width, height)
    card.Root.Visible = true
    cards[id] = card
    table.insert(order, 1, id)
    card.handle = {
      id = id,
      dismiss = function()
        if cards[id] == card then
          return dismiss(id)
        end
        return false
      end,
      update = function(nextBody, nextKind)
        if cards[id] ~= card or card.exiting then
          return false
        end
        local nextText, nextPlain, nextRich, nextSize = render(nextBody)
        card.plain = nextPlain
        card.textSize = nextSize
        card.bodyLabel.Text = nextText
        card.bodyLabel.RichText = nextRich
        if nextKind then
          card.kind = nextKind
        end
        reflow()
        return true
      end,
    }
    armTimer(card)
    reflow()
    return card.handle
  end

  local function toast(message, important, event, duration)
    event = important and { category = "critical" } or event or { category = "interaction" }
    local _, plain = render(message)
    local off = plain:find(" Off", 1, true)
    return show(nil, message, {
      channel = "toast",
      id = "toast",
      kind = important and "critical" or (off and "warning" or "info"),
      category = event.category,
      topic = event.topic,
      duration = duration,
    })
  end

  local function persistent(message, id, kind, duration)
    local _, plain = render(message)
    id = tostring(id or plain):gsub("[^%w_%-]", "_")
    return show(nil, message, {
      channel = "toast",
      id = id,
      kind = kind or "info",
      category = kind == "critical" and "critical" or "system",
      topic = id,
      duration = duration == nil and 2.5 or duration,
    })
  end

  scope.connect(workspace:GetPropertyChangedSignal("CurrentCamera"), function()
    local camera = workspace.CurrentCamera
    if camera then
      scope.connect(camera:GetPropertyChangedSignal("ViewportSize"), reflow)
    end
    reflow()
  end)
  if workspace.CurrentCamera then
    scope.connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), reflow)
  end
  layer()

  return {
    show = show,
    toast = toast,
    persistent = persistent,
    dismiss = dismiss,
    clear = dismiss,
    clearManual = function()
      for id, card in pairs(cards) do
        if card.manual then
          dismiss(id)
        end
      end
    end,
    exitAll = function(onComplete)
      for id in pairs(cards) do
        pcall(dismiss, id)
      end
      if onComplete then
        pcall(onComplete)
      end
    end,
    layer = layer,
    root = function()
      return gui
    end,
    destroy = function()
      scope.destroy()
    end,
  }
end

return Notify
