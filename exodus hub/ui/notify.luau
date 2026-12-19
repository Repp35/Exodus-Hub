-- [[ ui/notify: original corner card + toast/persistent surface.
-- Corner: solid card, progress tint line, newest first, same id
-- recreates. Toast: severity-colored bubble (transparency 0.12,
-- radius 10, no accent line), oldest first, same id updates in
-- place. State lives in Lua tables, never in instance attributes. ]]
--!optimize 2
--
-- notify.create({ scope, api, state, desktop = fn() -> boolean,
--   reducedMotion }) -> {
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
--     the card/bubble never cuts text. toast/persistent accept the same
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
local Motion = import("ui/motion")
local State = import("ui/state")
local C = Theme.COLORS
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

-- Original toast severity palette (ui-audit/appearance): the bubble
-- background IS the severity color at 0.12 transparency.
local function toastPalette(kind)
  if kind == "critical" then
    return Color3.fromRGB(153, 27, 27)
  end
  if kind == "success" then
    return Color3.fromRGB(20, 92, 58)
  end
  if kind == "warning" then
    return Color3.fromRGB(100, 67, 18)
  end
  return Color3.fromRGB(45, 55, 130)
end
-- Original corner progress tint: explicit color wins, then
-- warning/success, accent otherwise.
local function cornerTint(opts)
  if typeof(opts.color) == "Color3" then
    return opts.color
  end
  return opts.kind == "warning" and C.red or opts.kind == "success" and C.green or C.accent
end

function Notify.create(options)
  local scope = assert(options.scope, "notify scope required")
  local api, state = options.api, options.state
  local motion = Motion.create(scope, { reduced = options.reducedMotion })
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
      DisplayOrder = Theme.DISPLAY_ORDER,
      ZIndexBehavior = Enum.ZIndexBehavior.Global,
    }, parent)
    scope.add(gui)
    scope.add(State.mountLayer(scope, gui, parent, Theme.SCREEN_LAYERS.notifications))
    layerFrame = inst("Frame", { Name = "NotificationLayer", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 110 }, gui)
    return layerFrame
  end

  local function measure(card)
    local view = viewport()
    if card.channel == "toast" then
      local textSize = math.max(11, card.textSize or 11)
      local maxWidth = math.max(24, math.min(280, view.X - 24))
      local bounds = TextService:GetTextSize(card.plain, textSize, Theme.measureFont("medium"), Vector2.new(math.max(1, maxWidth - 20), 100000))
      local width = math.min(maxWidth, math.max(math.min(80, maxWidth), math.ceil(bounds.X) + 22))
      bounds = TextService:GetTextSize(card.plain, textSize, Theme.measureFont("medium"), Vector2.new(math.max(1, width - 20), 100000))
      local height = math.max(26, math.ceil(bounds.Y) + 14)
      -- Rich segments wrap differently from the plain text at one size;
      -- the laid-out label is the truth, never let the bubble cut it.
      -- Only once the root has a real size, though: measured at width 0
      -- the label wraps per character and TextBounds.Y explodes, which
      -- made the bubble be born giant and shrink into place (owner).
      local label = card.bodyLabel
      if label and card.Root.AbsoluteSize.X >= 40 and label.TextBounds.Y > 0 then
        height = math.max(height, math.ceil(label.TextBounds.Y) + 14)
        width = math.min(maxWidth, math.max(width, math.ceil(label.TextBounds.X) + 22))
      end
      return width, math.min(math.max(26, view.Y - 48), height)
    end
    local width = math.max(1, math.min(286, view.X - 28))
    local bounds =
      TextService:GetTextSize(card.plain, math.max(12, card.textSize or 12), Theme.measureFont("body"), Vector2.new(math.max(1, width - 30), 10000))
    return width, math.clamp(bounds.Y + 42, 64, 108)
  end

  local function targetPosition(card, offset)
    if card.channel == "toast" then
      return UDim2.new(0.5, 0, 1, -offset)
    end
    return UDim2.new(1, -14, 1, -offset)
  end

  -- Original reflow. Corner stack: newest first from offset 14,
  -- size on "control", position/fade on "panel". Toast stack:
  -- oldest first from offset 24, size instant, position/fade on
  -- "control" (0.32s) only when the target actually changes.
  local function reflow()
    local offset = 14
    for _, id in ipairs(order) do
      local card = cards[id]
      if card and card.channel == "corner" and not card.exiting then
        local width, height = measure(card)
        card.width, card.height = width, height
        motion.play(card.Root, "control", { Size = UDim2.fromOffset(width, height) })
        motion.group(card.Root, "panel", { Position = targetPosition(card, offset), GroupTransparency = 0 })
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
        local target = targetPosition(card, offset)
        if card.targetPosition ~= target or card.Root.GroupTransparency > 0 then
          card.targetPosition = target
          motion.group(card.Root, "control", { Position = target, GroupTransparency = 0 })
        end
        offset += height + 8
      end
    end
  end

  local dismiss
  local function armTimer(card)
    card.scope.remove("timer")
    card.scope.remove("expiry")
    if card.line then
      card.line.Size = UDim2.fromScale(1, 1)
    end
    if not card.duration then
      return
    end
    local enter = card.channel == "toast" and Theme.MOTION.control.duration or Theme.MOTION.panel.duration
    local timer = task.delay(enter, function()
      card.scope.forget("timer")
      if cards[card.id] ~= card or card.exiting then
        return
      end
      if card.line then
        motion.play(
          card.line,
          { duration = card.duration, style = Enum.EasingStyle.Linear, direction = Enum.EasingDirection.Out },
          { Size = UDim2.fromScale(0, 1) }
        )
      end
    end)
    card.scope.add("timer", function()
      task.cancel(timer)
    end)
    local expiry = task.delay(enter + card.duration, function()
      card.scope.forget("expiry")
      if cards[card.id] == card then
        dismiss(card.id)
      end
    end)
    card.scope.add("expiry", function()
      task.cancel(expiry)
    end)
  end

  dismiss = function(id, fadeOnly)
    local card = cards[id]
    if not card or card.exiting then
      return false
    end
    card.exiting = true
    card.targetPosition = nil
    if card.channel ~= "toast" or fadeOnly then
      cards[id] = nil
    end
    local index = table.find(order, id)
    if index then
      table.remove(order, index)
    end
    card.scope.remove("timer")
    card.scope.remove("expiry")
    -- fadeOnly is the global hub close: one fade, same preset/time
    -- as everything else, no slide of its own.
    local exitPosition = fadeOnly and card.Root.Position
      or card.channel == "toast" and card.Root.Position + UDim2.fromOffset(0, 12)
      or UDim2.new(1, card.width + 16, 1, card.Root.Position.Y.Offset)
    local preset = fadeOnly and "panel" or card.channel == "toast" and "control" or "panel"
    local done = false
    local function complete()
      if not done and card.exiting then
        done = true
        if cards[id] == card then
          cards[id] = nil
        end
        card.scope.destroy()
      end
    end
    motion.group(card.Root, preset, { Position = exitPosition, GroupTransparency = 1 }, complete)
    card.scope.delay((preset == "control" and Theme.MOTION.control.duration or Theme.MOTION.panel.duration) + 0.1, complete)
    if not fadeOnly then
      reflow()
    end
    return true
  end

  -- Original outline: inset frame, white stroke, hue gradient from
  -- the card background. Corner animates the gradient rotation like
  -- kit.stroke; the toast surface kept it static at 20 degrees.
  local function outline(root, radius, background, animated)
    local frame = inst("Frame", {
      Name = "Outline",
      Size = UDim2.new(1, -2, 1, -2),
      Position = UDim2.fromOffset(1, 1),
      BackgroundTransparency = 1,
      Active = false,
      ZIndex = 102,
    }, root)
    corner(frame, math.max(0, radius - 1))
    local line = inst("UIStroke", {
      Color = Color3.new(1, 1, 1),
      Thickness = 1,
      ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    local gradient = inst("UIGradient", { Color = Theme.borderGradient(background), Rotation = 20 }, line)
    if animated then
      motion.play(gradient, {
        duration = 8,
        style = Enum.EasingStyle.Sine,
        direction = Enum.EasingDirection.InOut,
        repeatCount = -1,
        reverses = true,
      }, { Rotation = 40 })
    end
    return gradient
  end

  local function buildCard(channel, title, bodyText, plain, rich, opts)
    local parent = layer()
    if not parent then
      return nil
    end
    local owner = scope.child()
    local tint = cornerTint(opts)
    local background = channel == "toast" and toastPalette(opts.kind) or C.card
    local radius = channel == "toast" and 10 or 12
    local root = inst("CanvasGroup", {
      Name = "Notice",
      AnchorPoint = channel == "toast" and Vector2.new(0.5, 1) or Vector2.new(1, 1),
      BackgroundColor3 = background,
      BackgroundTransparency = channel == "toast" and 0.12 or 0,
      GroupTransparency = 1,
      ClipsDescendants = true,
      ZIndex = 110,
    }, parent)
    owner.add(root)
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
      gradient = outline(root, radius, background, channel == "corner"),
    }
    if channel == "corner" then
      inst("TextLabel", {
        Name = "Title",
        Position = UDim2.fromOffset(14, 7),
        Size = UDim2.new(1, -48, 0, 20),
        BackgroundTransparency = 1,
        Text = tostring(title or ""),
        TextColor3 = Color3.new(1, 1, 1),
        Font = Theme.FONT.strong,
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
        TextColor3 = C.text,
        Font = Theme.FONT.body,
        TextSize = 12,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 112,
      }, body)
      local track = inst("Frame", {
        Position = UDim2.new(0, 12, 1, -6),
        Size = UDim2.new(1, -24, 0, 2),
        BackgroundColor3 = tint,
        BackgroundTransparency = 0.8,
        ZIndex = 111,
      }, root)
      card.line = inst("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = tint, ZIndex = 112 }, track)
      card.track = track
      corner(track, 2)
      corner(card.line, 2)
      card.close = inst("TextButton", {
        Position = UDim2.new(1, -30, 0, 4),
        Size = UDim2.fromOffset(26, 26),
        BackgroundTransparency = 1,
        Text = "×",
        TextColor3 = C.subtext,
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
        ScrollBarImageColor3 = Color3.new(1, 1, 1),
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Active = true,
        ClipsDescendants = true,
        ZIndex = 111,
      }, root)
      card.bodyLabel = inst("TextLabel", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = bodyText,
        RichText = rich,
        TextColor3 = Color3.new(1, 1, 1),
        Font = Theme.FONT.medium,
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
    local background = toastPalette(card.kind)
    card.Root.BackgroundColor3 = background
    card.Root.BackgroundTransparency = 0.12
    card.gradient.Color = Theme.borderGradient(background)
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
    -- Born below the edge at full measured size, transparent, then
    -- rise + fade in (original toast entrance); never born oversized.
    card.Root.Position = channel == "toast" and UDim2.new(0.5, 0, 1, 18) or UDim2.new(1, width + 16, 1, -14)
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
          if card.channel == "toast" then
            local background = toastPalette(nextKind)
            card.Root.BackgroundColor3 = background
            card.gradient.Color = Theme.borderGradient(background)
          elseif card.line then
            local tint = cornerTint({ kind = nextKind })
            card.line.BackgroundColor3 = tint
            if card.track then
              card.track.BackgroundColor3 = tint
            end
          end
        end
        reflow()
        return true
      end,
    }
    armTimer(card)
    reflow()
    if channel == "toast" and card.bodyLabel then
      -- First layout may land after measure(); grow once if the real
      -- text needs more room than the bubble got.
      card.scope.connect(card.bodyLabel:GetPropertyChangedSignal("TextBounds"), function()
        if cards[id] == card and not card.exiting and math.ceil(card.bodyLabel.TextBounds.Y) + 14 > (card.height or 0) + 1 then
          reflow()
        end
      end)
    end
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
      local any = false
      for id in pairs(cards) do
        local ok, dismissed = pcall(dismiss, id, true)
        any = ok and dismissed or any
      end
      if onComplete then
        if any and scope.alive then
          scope.delay(Theme.MOTION.panel.duration, onComplete)
        else
          pcall(onComplete)
        end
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
