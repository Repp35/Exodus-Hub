-- [[ loader ]]
--!optimize 2

-- configuration
local CONFIG = {
  REPOSITORY_NAME = "Repp35/Exodus-Hub",
  DEFAULT_BRANCH = "main",
  BRANCH = false,
  REVISION = false,
  ENTRY_POINT = "loader.luau",
  RATE_LIMIT_DEFAULT_DELAY = 5,
  MAX_AUTO_RETRY_DELAY = 60,
  PLAYER_TIMEOUT = 10,
  DEBUG = false,
  REQUEST_TIMEOUT = 5,
  MAX_START_RETRIES = 2,
  PROJECT_PATH = "exodus%20hub/",
  RAW_BASE_URL = "https://raw.githubusercontent.com/",
  REGISTRY_PATH = "hubs/registry.luau",
  ACCESS_PATH = "hubs/access.luau",
  CATALOG_PATH = "hubs/catalog.luau",
  MANIFEST_PATH = "core/catalog.luau",
  INDEX_PATH = "dist/index.json",
  BUNDLE_PATH = "dist/runtime.json",
  NOTIFICATIONS = {
    DEFAULT_DURATION = 2.5,
    STARTUP_WARNING_DURATION = 2.5,
    NAVIGATION_DURATION = 5,
    HUB_LOADED_DURATION = 5,
    DISPLAY_ORDER = 2147483647,
  },
}

-- module
local Loader = {}
local function printRawError(moduleName, message, filePath)
  local output = ("[%s] %s: %s"):format(tostring(filePath or CONFIG.ENTRY_POINT), tostring(moduleName), tostring(message))
  if type(warn) == "function" then
    warn(output)
  elseif type(print) == "function" then
    print(output)
  end
end
local function printStartup(message)
  if type(print) == "function" then
    print(message)
  end
end
-- generated-start
local Appearance = (function()
  -- [[ shared surface appearance ]]

  local Appearance = {}
  function Appearance.setup() return true end
  function Appearance.borderColor(background, light)
    local hue, saturation, value = background:ToHSV()
    if saturation < 0.1 then
      hue, saturation = 0.69, 0.50
    end
    saturation = math.clamp(saturation, 0.45, 0.80)
    local brightness = value > 0.72 and value * 0.70 or math.clamp(value + 0.14, 0.25, 0.55)
    return Color3.fromHSV(hue, saturation, brightness)
  end
  function Appearance.interactionColor(background, pressed)
    local hue, saturation, value = Appearance.borderColor(background):ToHSV()
    return Color3.fromHSV(hue, saturation, math.min(0.72, value + (pressed and 0.09 or 0.05)))
  end
  function Appearance.borderGradient(background, strength)
    local hue, saturation = background:ToHSV()
    local color = strength and strength > 0 and Appearance.interactionColor(background, strength > 1) or Appearance.borderColor(background)
    local _, tint, value = color:ToHSV()
    if saturation < 0.1 then
      hue = 0.69
    end
    local first = (hue - 0.025) % 1
    local last = (hue + 0.025) % 1
    return ColorSequence.new(Color3.fromHSV(first, tint, value), Color3.fromHSV(last, tint, value))
  end
  local function instance(class, properties, parent)
    local object = Instance.new(class)
    for key, value in pairs(properties) do
      object[key] = value
    end
    object.Parent = parent
    return object
  end
  local function palette(kind)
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
  function Appearance.notification(parent, name)
    local card = instance("CanvasGroup", {
      Name = name,
      AnchorPoint = Vector2.new(0.5, 1),
      Position = UDim2.new(0.5, 0, 1, 18),
      Size = UDim2.fromOffset(80, 26),
      BackgroundTransparency = 0.12,
      BorderSizePixel = 0,
      GroupTransparency = 1,
      ClipsDescendants = true,
      ZIndex = 100,
    }, parent)
    instance("UICorner", { CornerRadius = UDim.new(0, 10) }, card)
    local outline = instance("Frame", {
      Name = "Outline",
      Size = UDim2.new(1, -2, 1, -2),
      Position = UDim2.fromOffset(1, 1),
      BackgroundTransparency = 1,
      BorderSizePixel = 0,
      ZIndex = 102,
    }, card)
    instance("UICorner", { CornerRadius = UDim.new(0, 9) }, outline)
    instance("UIStroke", { Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, outline)
    local content = instance("ScrollingFrame", {
      Name = "Content",
      Size = UDim2.new(1, -20, 1, -12),
      Position = UDim2.fromOffset(10, 6),
      BackgroundTransparency = 1,
      BorderSizePixel = 0,
      CanvasSize = UDim2.new(),
      ScrollBarThickness = 0,
      ScrollingDirection = Enum.ScrollingDirection.Y,
      Active = true,
      ClipsDescendants = true,
      ZIndex = 101,
    }, card)
    instance("TextLabel", {
      Name = "Message",
      BackgroundTransparency = 1,
      BorderSizePixel = 0,
      Size = UDim2.new(1, 0, 1, 0),
      Text = "",
      TextColor3 = Color3.new(1, 1, 1),
      TextSize = 11,
      Font = Enum.Font.GothamMedium,
      TextWrapped = true,
      TextTruncate = Enum.TextTruncate.None,
      TextXAlignment = Enum.TextXAlignment.Center,
      TextYAlignment = Enum.TextYAlignment.Center,
      RichText = false,
      ZIndex = 101,
    }, content)
    return card
  end
  function Appearance.updateNotification(card, message, kind, viewport)
    local content = card:FindFirstChild("Content")
    -- Replace cards created by older notification surfaces rather than retain an incompatible layout.
    assert(content and content:IsA("ScrollingFrame"), "Unsupported notification surface")
    local label = content:FindFirstChild("Message")
    local maxWidth = math.max(24, math.min(280, viewport.X - 24))
    local padding = math.min(10, math.max(2, (maxWidth - 4) / 4))
    local measure = game:GetService("TextService")
    local value = tostring(message)
    local function bounds(width) return measure:GetTextSize(value, 11, Enum.Font.GothamMedium, Vector2.new(math.max(1, width), 100000)) end
    local size = bounds(maxWidth - padding * 2)
    local width = math.min(maxWidth, math.max(math.min(80, maxWidth), math.ceil(size.X) + padding * 2 + 2))
    size = bounds(width - padding * 2)
    local maxHeight = math.max(26, viewport.Y - 48)
    local height = math.min(maxHeight, math.max(26, math.ceil(size.Y) + 14))
    local overflow = size.Y + 12 > height
    if overflow then
      size = bounds(width - padding * 2 - 4)
    end
    card.Size = UDim2.fromOffset(width, height)
    card.BackgroundColor3 = palette(kind)
    card.BackgroundTransparency = 0.12
    local outline = card:FindFirstChild("Outline")
    local line = outline:FindFirstChildOfClass("UIStroke")
    line.Color = Color3.new(1, 1, 1)
    local gradient = line:FindFirstChildOfClass("UIGradient") or instance("UIGradient", { Rotation = 20 }, line)
    gradient.Color = Appearance.borderGradient(card.BackgroundColor3)
    content.Position = UDim2.fromOffset(padding, 6)
    content.Size = UDim2.new(1, -padding * 2, 1, -12)
    content.ScrollingEnabled, content.ScrollBarThickness = overflow, overflow and 2 or 0
    content.ScrollBarImageColor3 = Color3.new(1, 1, 1)
    content.CanvasSize = UDim2.fromOffset(0, math.ceil(size.Y) + 2)
    content.CanvasPosition = Vector2.new(0, 0)
    label.Text = value
    label.Size = UDim2.new(1, overflow and -4 or 0, 0, math.max(height - 12, math.ceil(size.Y) + 2))
    return card
  end
  Appearance.__contract = { provides = { "setup", "borderColor", "interactionColor", "borderGradient", "notification", "updateNotification" }, requires = {} }
  return Appearance

end)()
local Surface = (function()
  -- [[ notification surface ]]

  local Surface = {}
  local Appearance
  function Surface.setup(deps)
    Appearance = deps.Appearance
    return true
  end
  -- false is manual lifetime; nil selects the channel default.
  function Surface.duration(value, default)
    if value == false then
      return false
    end
    local seconds = tonumber(value)
    if not seconds or seconds ~= seconds or seconds <= 0 or seconds == math.huge then
      seconds = default
    end
    return math.clamp(seconds, 0.5, 60)
  end
  function Surface.create(appearance, options)
    appearance, options = appearance or Appearance, options or {}
    local service = game:GetService("TweenService")
    local entering = 0.32
    local function layer()
      local player = game:GetService("Players").LocalPlayer
      local parent = player and player:FindFirstChildOfClass("PlayerGui")
      if not parent then
        return nil
      end
      local gui = parent:FindFirstChild("ExodusPersistentNotifications")
      if not gui then
        gui = Instance.new("ScreenGui")
        gui.Name, gui.DisplayOrder = "ExodusPersistentNotifications", options.displayOrder or 2147483647
        gui.ResetOnSpawn, gui.IgnoreGuiInset = false, true
        gui.ZIndexBehavior, gui.Parent = Enum.ZIndexBehavior.Global, parent
      end
      local frame = gui:FindFirstChild("NotificationLayer")
      if not frame then
        frame = Instance.new("Frame")
        frame.Name, frame.Size, frame.BackgroundTransparency, frame.Parent = "NotificationLayer", UDim2.fromScale(1, 1), 1, gui
      end
      return frame
    end
    local function key(value) return tostring(value or "general"):gsub("[^%w_%-]", "_") end
    local function animate(card, goals, done)
      local tween = service:Create(card, TweenInfo.new(entering, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out), goals)
      if done then
        tween.Completed:Once(function(status)
          if status == Enum.PlaybackState.Completed then
            done()
          end
        end)
      end
      tween:Play()
      return tween
    end
    local function reflow()
      local parent = layer()
      if not parent then
        return
      end
      local offset = 24
      for _, card in ipairs(parent:GetChildren()) do
        if card:IsA("CanvasGroup") and card:GetAttribute("ExodusNotificationKey") and not card:GetAttribute("ExodusNotificationExiting") then
          local target = UDim2.new(0.5, 0, 1, -offset)
          if card:GetAttribute("ExodusNotificationTarget") ~= target then
            card:SetAttribute("ExodusNotificationTarget", target)
            if card.GroupTransparency > 0 then
              card:SetAttribute("ExodusNotificationEnteredAt", os.clock() + entering)
            end
            animate(card, { Position = target, GroupTransparency = 0 })
          end
          offset += card.Size.Y.Offset + 8
        end
      end
    end
    local function clear(id)
      local parent = layer()
      local card = parent and parent:FindFirstChild("Notification_" .. key(id))
      if not card then
        return nil
      end
      local generation = (card:GetAttribute("ExodusNotificationGeneration") or 0) + 1
      card:SetAttribute("ExodusNotificationGeneration", generation)
      card:SetAttribute("ExodusNotificationExiting", true)
      card:SetAttribute("ExodusNotificationTarget", nil)
      local function remove()
        if card.Parent and card:GetAttribute("ExodusNotificationGeneration") == generation then
          card:Destroy()
          reflow()
        end
      end
      -- A canceled tween must not prevent the card from being destroyed.
      task.delay(entering + 0.1, remove)
      return animate(card, { GroupTransparency = 1, Position = card.Position + UDim2.fromOffset(0, 12) }, remove)
    end
    local function show(message, id, kind, duration)
      local parent = layer()
      if not parent then
        return false
      end
      id = key(id)
      local card = parent:FindFirstChild("Notification_" .. id)
      if not card then
        card = appearance.notification(parent, "Notification_" .. id)
        card:SetAttribute("ExodusNotificationEnteredAt", os.clock() + entering)
      end
      card:SetAttribute("ExodusNotificationKey", id)
      card:SetAttribute("ExodusNotificationMessage", tostring(message))
      card:SetAttribute("ExodusNotificationKind", kind or "info")
      card:SetAttribute("ExodusNotificationExiting", false)
      duration = Surface.duration(duration, 2.5)
      local generation = (card:GetAttribute("ExodusNotificationGeneration") or 0) + 1
      card:SetAttribute("ExodusNotificationGeneration", generation)
      card:SetAttribute("ExodusNotificationManual", duration == false)
      card:SetAttribute("ExodusNotificationExpiresAt", duration and os.clock() + entering + duration or nil)
      local function alive() return card.Parent ~= nil and card:GetAttribute("ExodusNotificationGeneration") == generation end
      local function dismiss()
        if alive() then
          clear(id)
          return true
        end
        return false
      end
      local function update(nextMessage, nextKind)
        if not alive() then
          return false
        end
        kind = nextKind or kind
        card:SetAttribute("ExodusNotificationMessage", tostring(nextMessage))
        card:SetAttribute("ExodusNotificationKind", kind or "info")
        local camera = workspace.CurrentCamera
        appearance.updateNotification(card, nextMessage, kind, camera and camera.ViewportSize or Vector2.new(1920, 1080))
        card.Visible = true
        reflow()
        return true
      end
      if duration then
        task.delay(entering + duration, dismiss)
      end
      update(message, kind)
      return { id = id, dismiss = dismiss, update = update }
    end
    local function finish(id)
      local parent = layer()
      local card = parent and parent:FindFirstChild("Notification_" .. key(id))
      if card then
        local generation = card:GetAttribute("ExodusNotificationGeneration")
        local remaining = (card:GetAttribute("ExodusNotificationEnteredAt") or 0) - os.clock()
        if remaining > 0 then
          task.wait(remaining)
        end
        if not card.Parent or card:GetAttribute("ExodusNotificationGeneration") ~= generation then
          return
        end
        local tween = clear(id)
        if tween then
          tween.Completed:Wait()
        end
      end
    end
    -- Remove cards left behind by earlier versions without an expiration.
    local parent = layer()
    if parent then
      for _, card in ipairs(parent:GetChildren()) do
        if
          card:IsA("CanvasGroup")
          and card:GetAttribute("ExodusNotificationKey")
          and not card:GetAttribute("ExodusNotificationExpiresAt")
          and not card:GetAttribute("ExodusNotificationManual")
        then
          card:Destroy()
        end
      end
    end
    local function clearManual()
      local root = layer()
      if root then
        for _, card in ipairs(root:GetChildren()) do
          local id = card:GetAttribute("ExodusNotificationKey")
          if id and card:GetAttribute("ExodusNotificationManual") then
            clear(id)
          end
        end
      end
    end
    return { show = show, clear = clear, finish = finish, layer = layer, clearManual = clearManual }
  end
  Surface.__contract = {
    provides = { "setup", "create", "duration" },
    requires = { Appearance = "uiappearance" },
    requiresMethods = { Appearance = { "notification", "updateNotification" } },
  }
  return Surface

end)()
-- generated-end
local notificationSurface = Surface.create(Appearance, { displayOrder = CONFIG.NOTIFICATIONS.DISPLAY_ORDER })
local function notifyPersistent(message, key, kind, duration) return notificationSurface.show(message, key, kind, duration) end
local function clearPersistent(key) return notificationSurface.clear(key) end
local Exodus = type(_G.Exodus) == "table" and _G.Exodus or {}
local Modules = type(Exodus.Modules) == "table" and Exodus.Modules or {}
local PROJECT_PATH = CONFIG.PROJECT_PATH
local BASE_URL = CONFIG.RAW_BASE_URL .. CONFIG.REPOSITORY_NAME .. "/"
local HttpService = game:GetService("HttpService")
local workDeadline = os.clock() + 0.003
local function yieldWork()
  if os.clock() >= workDeadline then
    task.wait()
    workDeadline = os.clock() + 0.003
  end
end
local MODULE_MANIFEST = {}
local selectedHub = {}
local MODULE_ORDER = {}
local MODULE_BY_NAME = {}
for _, entry in ipairs(MODULE_MANIFEST) do
  MODULE_BY_NAME[entry.name] = entry
  if entry.name ~= "ui" and entry.name ~= "permissions" then
    MODULE_ORDER[#MODULE_ORDER + 1] = entry.name
  end
end

local sourceCache = type(_G.ExodusSourceCache) == "table" and _G.ExodusSourceCache or { sources = {}, bytes = 0 }
sourceCache.sources, sourceCache.bytes = sourceCache.sources or {}, sourceCache.bytes or 0
sourceCache.chunks, sourceCache.verified = sourceCache.chunks or {}, sourceCache.verified or {}
_G.ExodusSourceCache = sourceCache
local sourceDigest
local preparedBundle

-- http
local function headerValue(headers, expected)
  for key, value in pairs(type(headers) == "table" and headers or {}) do
    if string.lower(tostring(key)) == string.lower(expected) then
      return value
    end
  end
  return nil
end
local function rateLimitedResponse(code, headers, body)
  return code == 429
    or code == 403
      and (tonumber(headerValue(headers, "x-ratelimit-remaining")) == 0 or headerValue(headers, "retry-after") ~= nil or string
        .lower(tostring(body or ""))
        :find("rate limit", 1, true) ~= nil)
end
local function getRequestFunction()
  local environment = type(getgenv) == "function" and getgenv() or _G
  local candidates, seen = {}, {}
  local function add(candidate)
    if type(candidate) == "function" and not seen[candidate] then
      seen[candidate] = true
      candidates[#candidates + 1] = candidate
    end
  end
  add(environment.request)
  add(environment.http_request)
  for _, name in ipairs({ "syn", "fluxus", "http" }) do
    local api = environment[name]
    if type(api) == "table" then
      add(api.request)
    end
  end
  add(function(options) return { StatusCode = 200, Body = game:HttpGet(options.Url) } end)
  add(function(options) return { StatusCode = 200, Body = game:HttpGetAsync(options.Url) } end)
  add(function(options) return { StatusCode = 200, Body = HttpService:GetAsync(options.Url, true, options.Headers) } end)
  local preferred, running = {}, {}
  return function(options)
    local key = options.Url:match("^https://([^/]+)") or ""
    local first = preferred[key] or 1
    local deadline = os.clock() + CONFIG.REQUEST_TIMEOUT
    local lastResponse, reason
    for offset = 0, #candidates - 1 do
      local index = (first + offset - 1) % #candidates + 1
      if os.clock() >= deadline then
        break
      end
      if running[index] then
        continue
      end
      local ok, response
      if type(task) == "table" and type(task.spawn) == "function" and type(task.wait) == "function" then
        local finished = false
        local adapterDeadline = deadline
        running[index] = true
        task.spawn(function()
          ok, response = pcall(candidates[index], options)
          running[index], finished = nil, true
        end)
        while not finished and os.clock() < adapterDeadline do
          task.wait()
        end
        if not finished then
          reason = "Tempo limite do transporte HTTP"
          continue
        end
      else
        ok, response = pcall(candidates[index], options)
      end
      if not ok then
        reason = tostring(response)
        local code = tonumber(reason:match("[Hh][Tt][Tt][Pp]%s*:?%s*(%d%d%d)"))
        if code then
          response, ok = { StatusCode = code, Body = reason }, true
        end
      elseif type(response) == "string" and response ~= "" then
        response = { StatusCode = 200, Body = response }
      end
      if ok and type(response) == "table" then
        local code = tonumber(response.StatusCode or response.status_code or response.Status or response.status)
        local body = response.Body or response.body or response.ResponseBody
        if not code and type(body) == "string" and body ~= "" and response.Success ~= false then
          code = 200
        end
        if code then
          response.StatusCode = code
          if code >= 200 and code < 300 and type(body) == "string" and body ~= "" then
            preferred[key] = index
            return response
          end
          if code < 200 or code >= 300 then
            lastResponse = response
            if rateLimitedResponse(code, response.Headers or response.headers, body) or code == 401 or code == 404 or code == 451 then
              return response
            end
          end
        end
      end
    end
    if lastResponse then
      return lastResponse
    end
    error(reason or "Nenhum transporte HTTP disponível", 0)
  end
end
local requestFunction = getRequestFunction()
local function validateExecutor()
  if type(requestFunction) ~= "function" then
    return false, "executor sem request HTTP suportado"
  end
  if type(loadstring) ~= "function" then
    return false, "executor sem loadstring"
  end
  if type(game) ~= "userdata" and type(game) ~= "table" then
    return false, "ambiente Roblox indisponível"
  end
  if type(game.GetService) ~= "function" then
    return false, "executor sem acesso aos serviços Roblox"
  end
  return true
end
local function retryAfter(headers)
  local delay = tonumber(headerValue(headers, "retry-after"))
  if delay and delay >= 0 then
    return delay
  end
  local reset = tonumber(headerValue(headers, "x-ratelimit-reset"))
  return reset and math.max(0, reset - os.time()) or CONFIG.RATE_LIMIT_DEFAULT_DELAY
end
local requestState = type(_G.ExodusRequestState) == "table" and _G.ExodusRequestState or {}
if type(requestState.cooldowns) ~= "table" then
  requestState.cooldowns = {}
  if type(requestState.retryAt) == "number" then
    requestState.cooldowns["github.com"] = requestState.retryAt
  end
end
_G.ExodusRequestState = requestState
local function host(url) return url:match("^https://([^/]+)") or "" end
local function blocked(url)
  local deadline = requestState.cooldowns[host(url)] or 0
  if deadline > os.time() then
    requestState.retryAt = deadline
    return { rateLimited = true, retryAfter = deadline - os.time() }
  end
  return nil
end
local function requestOnce(url, headers)
  if not requestFunction then
    return nil, "Nenhum serviço HTTP disponível"
  end
  local cooldown = blocked(url)
  if cooldown then
    return nil, "Aguardando limite HTTP", cooldown
  end
  local ok, response = pcall(requestFunction, { Url = url, Method = "GET", Headers = headers })
  if not ok then
    return nil, tostring(response)
  end
  if type(response) ~= "table" then
    return nil, "Resposta HTTP inválida"
  end
  local statusCode = tonumber(response.StatusCode or response.status_code)
  local responseHeaders = response.Headers or response.headers
  local responseBody = response.Body or response.body or response.ResponseBody
  if not statusCode or statusCode < 200 or statusCode >= 300 then
    local limited = rateLimitedResponse(statusCode, responseHeaders, responseBody)
    return nil,
      "HTTP " .. tostring(statusCode or "sem status"),
      limited and { rateLimited = true, retryAfter = retryAfter(responseHeaders), statusCode = statusCode } or {
        statusCode = statusCode,
      }
  end
  if type(responseBody) ~= "string" or responseBody == "" then
    return nil, "Corpo HTTP vazio ou inválido"
  end
  return responseBody
end
local function requestSingle(url, headers)
  if type(url) ~= "string" or url == "" then
    return nil, "URL inválida"
  end
  local body, reason, meta = requestOnce(url, headers)
  if body then
    requestState.retryAt = nil
    return body
  end
  if meta and meta.rateLimited then
    local key = host(url)
    requestState.cooldowns[key] = math.max(requestState.cooldowns[key] or 0, os.time() + math.max(1, meta.retryAfter or CONFIG.RATE_LIMIT_DEFAULT_DELAY))
    requestState.retryAt = requestState.cooldowns[key]
  end
  return nil, reason, meta
end
local function validRevision(value: any): boolean return type(value) == "string" and (#value == 40 or #value == 64) and value:match("^[%x]+$") ~= nil end
local function runtimeRef()
  if CONFIG.REVISION then
    assert(validRevision(CONFIG.REVISION) and #CONFIG.REVISION == 40, "Invalid configured commit")
    return CONFIG.REVISION
  end
  return CONFIG.BRANCH or CONFIG.DEFAULT_BRANCH
end
local function resolveAPICommit(ref)
  local url = "https://api.github.com/repos/" .. CONFIG.REPOSITORY_NAME .. "/commits/" .. HttpService:UrlEncode(ref)
  local body = requestSingle(url, { ["Cache-Control"] = "no-cache", Pragma = "no-cache", Accept = "application/vnd.github+json" })
  if body then
    local ok, value = pcall(HttpService.JSONDecode, HttpService, body)
    local commit = ok and type(value) == "table" and value.sha
    if validRevision(commit) and #commit == 40 then
      return commit
    end
  end
end
local function resolveCommit()
  local ref = runtimeRef()
  if #ref == 40 and validRevision(ref) then
    return ref
  end
  local url = "https://github.com/" .. CONFIG.REPOSITORY_NAME .. "/commits/" .. HttpService:UrlEncode(ref) .. ".atom?_=" .. HttpService:GenerateGUID(false)
  local body = requestSingle(url)
  local commit = body and (body:match("Grit::Commit/(%x+)") or body:match("/commit/(%x+)"))
  if validRevision(commit) and #commit == 40 then
    return commit
  end
  -- Resolve independently if the public feed is unavailable.
  return resolveAPICommit(ref) or ref
end
local function runtimeURLs(ref, path)
  local suffix = CONFIG.REPOSITORY_NAME .. "@" .. ref .. "/" .. PROJECT_PATH .. path
  local raw = BASE_URL .. ref .. "/" .. PROJECT_PATH .. path
  local cdn = "https://cdn.jsdelivr.net/gh/" .. suffix
  if not (validRevision(ref) and #ref == 40) then
    local query = "?exodus_version=" .. HttpService:GenerateGUID(false)
    raw ..= query
    cdn ..= query
  end
  return { raw, cdn }
end
local function readJSON(ref, path, expectedRevision)
  if type(path) ~= "string" or not path:match("^dist/[%w%-%./]+%.json$") or path:find("..", 1, true) then
    return nil, "Caminho de distribuição inválido"
  end
  local reason
  for _, url in ipairs(runtimeURLs(ref, path)) do
    local body, err = requestSingle(url, { ["Cache-Control"] = "no-cache", Pragma = "no-cache" })
    if body then
      yieldWork()
      local ok, value = pcall(HttpService.JSONDecode, HttpService, body)
      if ok and type(value) == "table" then
        if not expectedRevision or value.revision == expectedRevision then
          yieldWork()
          return value
        end
        err = "Runtime recebido não corresponde ao índice atualizado (esperado "
          .. tostring(expectedRevision)
          .. ", recebido "
          .. tostring(value.revision)
          .. ")"
      else
        err = "JSON de distribuição inválido"
      end
    end
    reason = err
  end
  return nil, reason
end
local function sourceTable(source, name)
  if type(source) ~= "string" then
    return nil, "Fonte ausente: " .. name
  end
  local chunk, reason = loadstring(source, name)
  if not chunk then
    return nil, reason
  end
  local ok, value = pcall(chunk)
  if not ok or type(value) ~= "table" then
    return nil, tostring(value)
  end
  return value
end
local function scopeRevision(scopes, id)
  if type(scopes) ~= "table" or not validRevision(scopes.shared) or type(scopes.games) ~= "table" or not validRevision(scopes.games[id]) then
    return nil
  end
  return sourceDigest(scopes.shared .. ":" .. id .. ":" .. scopes.games[id])
end
local function publishedIndex(ref)
  local index, reason = readJSON(ref, CONFIG.INDEX_PATH)
  if not index or index.version ~= 1 or not validRevision(index.revision) then
    return nil, reason or "Índice do runtime inválido"
  end
  return index
end
local function publishedBundle(ref, index)
  local bundle, reason = readJSON(ref, CONFIG.BUNDLE_PATH, index.revision)
  if not bundle then
    return nil, reason
  end
  if bundle.version ~= 1 or type(bundle.sources) ~= "table" then
    return nil, "Runtime inválido"
  end
  for path, source in pairs(bundle.sources) do
    if type(path) ~= "string" or type(source) ~= "string" then
      return nil, "Fonte inválida no runtime"
    end
  end
  for _, path in ipairs({ CONFIG.REGISTRY_PATH, CONFIG.ACCESS_PATH, CONFIG.CATALOG_PATH, CONFIG.MANIFEST_PATH, CONFIG.ENTRY_POINT }) do
    if type(bundle.sources[path]) ~= "string" then
      return nil, "Fonte ausente: " .. path
    end
  end
  bundle.commit, bundle.checkedRevision = ref, index.revision
  return bundle
end
local function fetchRuntime(cached)
  if preparedBundle and preparedBundle.scopeVersion == 1 and preparedBundle.ref == runtimeRef() then
    cached = preparedBundle
  end
  local ref = runtimeRef()
  local immutable = validRevision(ref) and #ref == 40
  local cacheValid = cached and cached.scopeVersion == 1 and cached.ref == ref
  if cacheValid and immutable and cached.checkedCommit == ref then
    return cached
  end

  local function sameScope(index)
    if not cacheValid or not index then
      return false
    end
    local revision = scopeRevision(index.scopes, cached.profileId)
    if revision and revision == cached.revision then
      cached.checkedRevision = index.revision
      return true
    end
    return false
  end

  local reason, fallbackCommit, wantedIndex
  for attempt = 1, 2 do
    local index, indexError = publishedIndex(ref)
    wantedIndex = index or wantedIndex
    if sameScope(index) then
      return cached
    end
    local commit = immutable and ref or resolveCommit()
    if commit ~= ref then
      fallbackCommit = commit
    end

    -- The branch index is a freshness hint, not an immutable download URL.
    -- Prefer a package from the resolved commit that matches the branch index.
    if index then
      local bundle, bundleError = publishedBundle(commit, index)
      if not bundle and commit ~= ref then
        bundle, bundleError = publishedBundle(ref, index)
      end
      if bundle then
        bundle.checkedCommit = immutable and ref or nil
        return bundle
      end
      reason = bundleError
    else
      reason = indexError
    end
    if immutable or attempt == 2 then
      break
    end
  end

  -- Branch URLs and the Atom feed may be cached independently. If their
  -- revisions disagree, use the index and runtime from one immutable commit;
  -- never accept an archive against an unrelated index. Keep a running
  -- session on its verified package rather than downgrade it on a stale feed.
  if not immutable then
    local freshCommit = resolveAPICommit(ref)
    if freshCommit and freshCommit ~= fallbackCommit then
      local index = publishedIndex(freshCommit)
      if index and (not wantedIndex or index.revision == wantedIndex.revision) then
        if sameScope(index) then
          return cached
        end
        local bundle, bundleError = publishedBundle(freshCommit, index)
        if bundle then
          return bundle
        end
        reason = bundleError or reason
      end
      fallbackCommit = freshCommit
    end
    if cacheValid then
      return cached
    end
  end
  if fallbackCommit then
    local index, indexError = publishedIndex(fallbackCommit)
    if index then
      local bundle, bundleError = publishedBundle(fallbackCommit, index)
      if bundle then
        return bundle
      end
      reason = bundleError or reason
    else
      reason = indexError or reason
    end
  end
  return nil, reason
end

-- registry
local function clearRegistry()
  table.clear(Modules)
  Modules.Loader = Loader
  Exodus.Utils = nil
  Exodus.State = nil
  Exodus.Config = nil
  Exodus.ModuleURLs = nil
  Exodus.Runtime = nil
  Exodus.Context = nil
  Exodus.UI = nil
  Exodus.Diagnostics = nil
  Exodus.Version = nil
  Exodus.Revision = nil
  Exodus.StartError = nil
  Exodus.StartErrorModule = nil
  Exodus.UIReady = false
  Exodus.Started = false
end
local function cleanupCall(name, action)
  local ok, result, detail = pcall(action)
  if not ok or result == false then
    printRawError(name, "falha na limpeza: " .. tostring(ok and detail or result))
  end
  return ok and result ~= false, result
end
local function stopPreviousRuntime()
  if type(_G.ExodusStop) == "function" then
    local ok, result = cleanupCall("Session", _G.ExodusStop)
    return ok and result ~= false
  end
  if type(_G.ExodusUICleanup) == "function" then
    return cleanupCall("UI", _G.ExodusUICleanup)
  end
  return true
end

-- loading
local function compile(name, source)
  if type(loadstring) ~= "function" then
    return nil, "loadstring indisponível"
  end
  local chunk, compileError = loadstring(source, name)
  if not chunk then
    return nil, compileError
  end
  return chunk
end
local executionCache = {}
local function execute(name, chunk)
  local module = executionCache[chunk]
  if not module then
    module = chunk()
    executionCache[chunk] = module
  end
  if type(module) == "table" and module.__bundle then
    module = module.__bundle[name]
  end
  if type(module) ~= "table" then
    error(name .. " não retornou uma tabela", 2)
  end
  return module
end
local resolveLatestRevision
local prepareRevision
local function buildURLs(revision)
  local root = BASE_URL .. revision .. "/" .. PROJECT_PATH
  local urls = {}
  for _, entry in ipairs(MODULE_MANIFEST) do
    urls[entry.name] = root .. entry.path
  end
  return urls
end
local sourceBundle
local function bundledSource(path, url)
  local root = url:sub(1, #url - #path)
  if not sourceBundle or sourceBundle.root ~= root then
    return nil, "Runtime não preparado"
  end
  local source = sourceBundle.sources[path]
  return source, not source and ("Módulo ausente no runtime: " .. path) or nil
end
-- Source verification belongs to the transport; catalogs already declare SHA-256.
local nativeSourceDigest
sourceDigest = function(source)
  if nativeSourceDigest == nil then
    nativeSourceDigest = false
    local environment = type(getgenv) == "function" and getgenv() or _G
    local cryptAPI = environment.crypt or (type(environment.syn) == "table" and environment.syn.crypt)
    if type(cryptAPI) == "table" and type(cryptAPI.hash) == "function" then
      local ok, value = pcall(cryptAPI.hash, "abc", "sha256")
      if ok and type(value) == "string" and string.lower(value) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" then
        nativeSourceDigest = cryptAPI.hash
      end
    end
  end
  if nativeSourceDigest then
    local ok, value = pcall(nativeSourceDigest, source, "sha256")
    if ok and type(value) == "string" and #value == 64 and value:match("^[%x]+$") then
      return string.lower(value)
    end
    nativeSourceDigest = false
  end
  local band, bxor, bnot, rshift, rrotate = bit32.band, bit32.bxor, bit32.bnot, bit32.rshift, bit32.rrotate
  local constants = {
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  }
  local hash = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
  local function word(value) return string.char(band(rshift(value, 24), 255), band(rshift(value, 16), 255), band(rshift(value, 8), 255), band(value, 255)) end
  local length = #source
  source = source .. string.char(128) .. string.rep(string.char(0), (55 - length) % 64) .. word(math.floor(length / 536870912)) .. word(length * 8)
  local words = table.create(64)
  for offset = 1, #source, 64 do
    if offset % 4096 == 1 then
      yieldWork()
    end
    for index = 1, 16 do
      local a, b, c, d = string.byte(source, offset + (index - 1) * 4, offset + (index - 1) * 4 + 3)
      words[index] = ((a * 256 + b) * 256 + c) * 256 + d
    end
    for index = 17, 64 do
      local a, b = words[index - 15], words[index - 2]
      words[index] = band(
        words[index - 16] + bxor(rrotate(a, 7), rrotate(a, 18), rshift(a, 3)) + words[index - 7] + bxor(rrotate(b, 17), rrotate(b, 19), rshift(b, 10)),
        0xffffffff
      )
    end
    local a, b, c, d, e, f, g, h = table.unpack(hash)
    for index = 1, 64 do
      local one =
        band(h + bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25)) + bxor(band(e, f), band(bnot(e), g)) + constants[index] + words[index], 0xffffffff)
      local two = band(bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22)) + bxor(band(a, b), band(a, c), band(b, c)), 0xffffffff)
      h, g, f, e, d, c, b, a = g, f, e, band(d + one, 0xffffffff), c, b, a, band(one + two, 0xffffffff)
    end
    hash[1], hash[2], hash[3], hash[4] =
      band(hash[1] + a, 0xffffffff), band(hash[2] + b, 0xffffffff), band(hash[3] + c, 0xffffffff), band(hash[4] + d, 0xffffffff)
    hash[5], hash[6], hash[7], hash[8] =
      band(hash[5] + e, 0xffffffff), band(hash[6] + f, 0xffffffff), band(hash[7] + g, 0xffffffff), band(hash[8] + h, 0xffffffff)
  end
  local result = {}
  for _, value in ipairs(hash) do
    result[#result + 1] = string.format("%08x", value)
  end
  return table.concat(result)
end

-- Revisions identify the exact downloaded package, not a moving Git branch.
local function identifyBundle(bundle)
  local placeId, universeId = game.PlaceId, game.GameId
  if
    bundle.scopeVersion == 1
    and bundle.ref == runtimeRef()
    and bundle.profileId ~= "universal"
    and bundle.placeId == placeId
    and bundle.universeId == universeId
  then
    return bundle
  end
  local sources = bundle.sources
  local registry, registryError = sourceTable(sources[CONFIG.REGISTRY_PATH], CONFIG.REGISTRY_PATH)
  if not registry or type(registry.resolve) ~= "function" then
    return nil, registryError or "Registro de jogos inválido"
  end
  local catalog, catalogError = sourceTable(sources[CONFIG.CATALOG_PATH], CONFIG.CATALOG_PATH)
  if not catalog then
    return nil, catalogError
  end
  local access, accessError = sourceTable(sources[CONFIG.ACCESS_PATH], CONFIG.ACCESS_PATH)
  if not access then
    return nil, accessError
  end
  local player = game:GetService("Players").LocalPlayer
  local profile, reason = registry.resolve(
    catalog,
    placeId,
    universeId,
    { userId = player and player.UserId, username = player and player.Name },
    access,
    function(name) return game:GetService(name) end
  )
  if not profile then
    return nil, reason
  end
  bundle.packageRevision = bundle.packageRevision or bundle.revision
  bundle.revision = scopeRevision(bundle.scopes, profile.id) or bundle.packageRevision
  bundle.profileId, bundle.scopeVersion = profile.id, bundle.scopes and 1 or nil
  bundle.placeId, bundle.universeId = placeId, universeId
  bundle.root = BASE_URL .. bundle.revision .. "/" .. PROJECT_PATH
  bundle.ref = runtimeRef()
  return bundle
end
local function acquireBundle()
  local bundle, reason = fetchRuntime(sourceCache.bundle)
  if bundle then
    return identifyBundle(bundle)
  end
  return nil, reason
end
resolveLatestRevision = function()
  local bundle, reason = acquireBundle()
  if not bundle then
    return nil, reason
  end
  preparedBundle = bundle
  return bundle.revision
end
prepareRevision = function(revision)
  local bundle = preparedBundle
  if not bundle or bundle.revision ~= revision then
    return nil, "Runtime da revisão não preparado"
  end
  local source = bundle.sources[CONFIG.ENTRY_POINT]
  if type(source) ~= "string" then
    return nil, "Loader ausente no pacote; execute o loader atualizado"
  end
  local chunk, reason = compile(CONFIG.ENTRY_POINT, source)
  if not chunk then
    return nil, reason
  end
  local previous = sourceCache.bundle
  local restore = previous and previous.sources and compile("previous loader", previous.sources[CONFIG.ENTRY_POINT])
  return function()
    local token = _G.ExodusLoaderSessionToken
    local request = _G.ExodusRequestedRevision
    local oldSession = Exodus.Context
    _G.ExodusPreparedBundle = bundle
    local ok, result = pcall(chunk)
    if ok and _G.ExodusLastLoadedRevision == revision and _G.ExodusLoaderSessionToken ~= token then
      _G.ExodusFailedUpdate = nil
      return true
    end
    local stillActive = oldSession and oldSession.utils.isActive()
    if stillActive and request and request.automatic and oldSession.utils.getConfigValue("AutoExecute") ~= true then
      return false, "cancelled"
    end
    local reason = not ok and tostring(result) or tostring(Exodus.StartError or "A nova versão não iniciou")
    _G.ExodusFailedUpdate = { revision = revision, error = reason }
    if not stillActive and restore then
      _G.ExodusPreparedBundle = previous
      _G.ExodusRequestedRevision = { revision = previous.revision, automatic = false }
      local restored, detail = pcall(restore)
      if not restored then
        reason ..= "; restauração: " .. tostring(detail)
      end
    end
    error(reason, 0)
  end
end

local function loadModule(name, relativePath, url, fingerprint)
  local source, reason = bundledSource(relativePath, url)
  if not source then
    return nil, reason
  end
  local key = relativePath .. ":" .. (fingerprint or sourceDigest(source))
  if fingerprint and sourceCache.verified[key] ~= source then
    if sourceDigest(source) ~= fingerprint then
      sourceCache.bundle = nil
      return nil, "Integridade inválida do módulo: " .. relativePath
    end
    sourceCache.verified[key] = source
  end
  if sourceCache.sources[key] == source and sourceCache.chunks[key] then
    return sourceCache.chunks[key]
  end
  local chunk
  chunk, reason = compile(relativePath, source)
  if not chunk then
    return nil, reason
  end
  if sourceCache.bytes + #source > 8 * 1024 * 1024 then
    sourceCache.sources, sourceCache.chunks, sourceCache.verified, sourceCache.bytes = {}, {}, {}, 0
  end
  if not sourceCache.sources[key] then
    sourceCache.bytes += #source
  end
  sourceCache.sources[key], sourceCache.chunks[key] = source, chunk
  return chunk
end
local function selectHub(revision)
  local root = BASE_URL .. revision .. "/" .. PROJECT_PATH
  local registryChunk, registryError = loadModule("hub registry", CONFIG.REGISTRY_PATH, root .. CONFIG.REGISTRY_PATH)
  if not registryChunk then
    return false, registryError
  end
  local registry = execute("hub registry", registryChunk)
  local catalogChunk, catalogError = loadModule("hub catalog", CONFIG.CATALOG_PATH, root .. CONFIG.CATALOG_PATH)
  if not catalogChunk then
    return false, catalogError
  end
  local catalog = execute("hub catalog", catalogChunk)
  local accessChunk, accessError = loadModule("hub access", CONFIG.ACCESS_PATH, root .. CONFIG.ACCESS_PATH)
  if not accessChunk then
    return false, accessError
  end
  local player = game:GetService("Players").LocalPlayer
  local selectionError
  selectedHub, selectionError = registry.resolve(catalog, game.PlaceId, game.GameId, {
    userId = player and player.UserId,
    username = player and player.Name,
  }, execute("hub access", accessChunk), function(name) return game:GetService(name) end)
  if not selectedHub then
    return false, selectionError
  end
  local manifestChunk, manifestError = loadModule("shared manifest", CONFIG.MANIFEST_PATH, root .. CONFIG.MANIFEST_PATH)
  if not manifestChunk then
    return false, manifestError
  end
  MODULE_MANIFEST = registry.manifest(execute("shared manifest", manifestChunk), selectedHub)
  table.clear(MODULE_ORDER)
  table.clear(MODULE_BY_NAME)
  for _, entry in ipairs(MODULE_MANIFEST) do
    MODULE_BY_NAME[entry.name] = entry
    if entry.name ~= "ui" and entry.name ~= "permissions" then
      MODULE_ORDER[#MODULE_ORDER + 1] = entry.name
    end
  end
  return true
end
local activeLoaded
local function loadModules(urls, prepared)
  local loaded, results = {}, prepared or {}
  if not prepared then
    local function load(name)
      local entry = MODULE_BY_NAME[name]
      local chunk, loadError = loadModule(name, entry.path, urls[name], entry.hash)
      results[name] = { chunk = chunk, error = loadError }
    end
    for _, entry in ipairs(MODULE_MANIFEST) do
      load(entry.name)
      yieldWork()
    end
    for _, entry in ipairs(MODULE_MANIFEST) do
      local result = results[entry.name]
      if not result or not result.chunk then
        return nil, entry.name, result and result.error or "carregamento incompleto"
      end
    end
    return results
  end
  for _, entry in ipairs(MODULE_MANIFEST) do
    local name = entry.name
    loaded[name] = results[name].module or execute(name, results[name].chunk)
    yieldWork()
  end
  MODULE_ORDER = loaded.bootstrap.prepare(loaded, MODULE_MANIFEST)
  return loaded
end

-- startup
local function waitForLocalPlayer(timeout)
  local players = game:GetService("Players")
  if players.LocalPlayer then
    return true
  end
  local deadline = os.clock() + timeout
  repeat
    task.wait()
    if players.LocalPlayer then
      return true
    end
  until os.clock() >= deadline
  return false, "LocalPlayer indisponível após esperar " .. timeout .. "s"
end
local function prepareLoader()
  local revision, revisionError = resolveLatestRevision()
  if not revision then
    return nil, revisionError
  end
  local chunk, err = prepareRevision(revision)
  return chunk, err, revision
end
local reloadInFlight, reloadGeneration = false, 0
local function reloadLatest(onFailure)
  if reloadInFlight then
    return false, "reload already in progress"
  end
  reloadInFlight = true
  reloadGeneration += 1
  local generation = reloadGeneration
  local session = _G.ExodusLoaderSessionToken
  task.spawn(function()
    local ok, detail = xpcall(function()
      local chunk, prepareError, revision = prepareLoader()
      if not chunk then
        error(prepareError, 0)
      end
      if _G.ExodusLoaderSessionToken ~= session then
        return
      end
      _G.ExodusRequestedRevision = { revision = revision, automatic = false }
      chunk()
    end, function(err) return debug.traceback(tostring(err), 2) end)
    reloadInFlight = false
    if not ok then
      local delay = requestState.retryAt and requestState.retryAt > os.time() and (requestState.retryAt - os.time()) or 10
      if delay > CONFIG.MAX_AUTO_RETRY_DELAY then
        pcall(
          notifyPersistent,
          ("Exodus · Limite HTTP: espera de %ds. Atualização cancelada; execute novamente mais tarde."):format(math.ceil(delay)),
          "loader_retry",
          "critical",
          10
        )
        return
      end
      if delay > 5 then
        pcall(notifyPersistent, ("Exodus · Erro na atualização. Nova tentativa em %ds."):format(math.ceil(delay)), "loader_retry", "critical", 0)
      end
      if type(onFailure) == "function" then
        task.defer(onFailure, detail)
      end
      task.delay(delay, function()
        if generation == reloadGeneration and _G.ExodusLoaderSessionToken == session and Exodus.Context and Exodus.Context.utils.isActive() then
          reloadLatest(onFailure)
        end
      end)
    end
  end)
  return true
end
local startToken = {}
local startupPerformed = false
local function startInternal()
  local wasStarted = Exodus.Started == true
  local requested = _G.ExodusRequestedRevision
  _G.ExodusRequestedRevision = nil
  local incoming = _G.ExodusPreparedBundle
  _G.ExodusPreparedBundle = nil
  local playerReady, playerError = waitForLocalPlayer(CONFIG.PLAYER_TIMEOUT)
  if not playerReady then
    return false, "Loader", playerError
  end
  local bundle, revisionError
  if
    type(requested) == "table"
    and type(incoming) == "table"
    and incoming.revision == requested.revision
    and incoming.ref == runtimeRef()
    and incoming.version == 1
  then
    bundle, revisionError = identifyBundle(incoming)
  else
    bundle, revisionError = acquireBundle()
  end
  if not bundle then
    return false, "Loader", revisionError or "runtime indisponível"
  end
  sourceBundle = bundle
  local version = bundle.revision
  local selected, selectionError = selectHub(version)
  if not selected then
    return false, "Loader", selectionError
  end
  local urls = buildURLs(version)
  local prepared, prepareModule, prepareError = loadModules(urls)
  if not prepared then
    return false, prepareModule, prepareError
  end
  local loaded, moduleName, loadError = loadModules(urls, prepared)
  if not loaded then
    return false, moduleName, loadError
  end
  if type(requested) == "table" and requested.automatic and Exodus.Context then
    local previous = Exodus.Context
    _G.ExodusLoaderStartToken = nil
    local safe = previous.updates.awaitSafe(function() return Exodus.Context == previous and previous.utils.getConfigValue("AutoExecute") == true end)
    if not safe or Exodus.Context ~= previous or _G.ExodusLoaderStartToken then
      return true
    end
    _G.ExodusLoaderStartToken = startToken
  end
  printStartup("Exodus: Initializing...")
  _G.ExodusShutdownReason = "restart"
  if not stopPreviousRuntime() then
    _G.ExodusShutdownReason = nil
    return false, "Loader", "failed to stop the previous session"
  end
  _G.ExodusShutdownReason = nil
  startupPerformed = true
  clearRegistry()
  for name, module in pairs(loaded) do
    Modules[name] = module
  end
  activeLoaded = loaded
  local uiReady, runtime = loaded.bootstrap.start(loaded, MODULE_ORDER, urls, selectedHub, {
    revision = version,
    yieldWork = yieldWork,
    entryURL = function() return BASE_URL .. runtimeRef() .. "/" .. PROJECT_PATH .. CONFIG.ENTRY_POINT end,
    reload = reloadLatest,
    latest = resolveLatestRevision,
    prepare = prepareRevision,
    present = function()
      notificationSurface.finish("loading")
      notifyPersistent(
        selectedHub.notification or ("Exodus Hub · " .. selectedHub.title .. " carregado."),
        "hub_loaded",
        "info",
        CONFIG.NOTIFICATIONS.HUB_LOADED_DURATION
      )
    end,
    report = printRawError,
  })
  local utils = loaded.utils
  Exodus.Runtime = runtime
  Exodus.Hub = table.clone(selectedHub)
  Exodus.Context = loaded
  Exodus.UIReady = uiReady == true
  Exodus.UI = Modules.ui
  utils.setLifecyclePhase(uiReady == true and "ready" or "runtime_ready")
  Exodus.Started = true
  Exodus.Version = utils.version()
  Exodus.Revision = version
  _G.ExodusLastLoadedRevision = version
  _G.ExodusRepositoryBaseURL = BASE_URL
  sourceCache.bundle = sourceBundle
  if wasStarted then
    printStartup("Exodus: Reloaded.")
  else
    printStartup("Exodus: Initialized.")
  end
  return true
end

-- rollback
local function rollbackLoaded(loaded)
  if type(loaded) ~= "table" then
    return
  end
  if type(loaded.utils) == "table" and type(loaded.utils.stop) == "function" then
    cleanupCall("Session", loaded.utils.stop)
  end
end
local startLock = false
function Loader.start()
  if startLock or _G.ExodusLoaderStartToken then
    local message = "Inicialização já em andamento. Aguarde o carregamento atual."
    if type(warn) == "function" then
      warn("[Exodus] " .. message)
    else
      printStartup(message)
    end
    pcall(notifyPersistent, message, "startup_in_progress", "warning", CONFIG.NOTIFICATIONS.STARTUP_WARNING_DURATION)
    return true, nil, nil, "in_progress"
  end
  local ready, reason = validateExecutor()
  if not ready then
    return false, "Loader", reason
  end
  pcall(notifyPersistent, "Exodus · Executando…", "loading", "info", 0)
  startLock = true
  startupPerformed = false
  _G.ExodusLoaderStartToken = startToken
  Exodus.Modules = Modules
  _G.Exodus = Exodus
  _G.ExodusModules = Modules
  local ok, started, moduleName, startError = xpcall(startInternal, function(err) return debug.traceback(tostring(err), 2) end)
  if not ok or started ~= true then
    pcall(clearPersistent, "loading")
  end
  startLock = false
  if _G.ExodusLoaderStartToken == startToken then
    _G.ExodusLoaderStartToken = nil
  end
  if not ok then
    if startupPerformed then
      rollbackLoaded(activeLoaded)
      clearRegistry()
    end
    activeLoaded = nil
    return false, "Loader", started
  end
  if started ~= true then
    if startupPerformed then
      rollbackLoaded(activeLoaded)
      clearRegistry()
    end
    activeLoaded = nil
    return started, moduleName, startError
  end
  if startupPerformed then
    Exodus.Loader = Loader
    Modules.Loader = Loader
    _G.ExodusLoaderSessionToken = startToken
  end
  activeLoaded = nil
  return started, moduleName, startError
end
local retryCount = 0
local recoveryToken = {}
local function startSafely()
  local started, moduleName, startError, status = Loader.start()
  if status == "in_progress" then
    return nil
  end
  _G.ExodusLoaderRecoveryToken = recoveryToken
  if started ~= true then
    moduleName = moduleName or "Loader"
    startError = startError or started
    local entry = MODULE_BY_NAME[moduleName]
    Loader.lastError = startError
    Loader.lastErrorModule = moduleName
    Exodus.StartError = startError
    Exodus.StartErrorModule = moduleName
    retryCount += 1
    if retryCount > CONFIG.MAX_START_RETRIES then
      _G.ExodusLoaderRecoveryToken = nil
      printRawError(moduleName, startError, entry and entry.path or CONFIG.ENTRY_POINT)
      pcall(notifyPersistent, "Exodus · Falha ao carregar runtime. Execute novamente mais tarde.", "loader_retry", "critical", 10)
      return nil
    end
    local delay = requestState.retryAt and requestState.retryAt > os.time() and (requestState.retryAt - os.time())
      or math.min(60, 5 * 2 ^ math.min(retryCount - 1, 4))
    if delay > 5 then
      printRawError(moduleName, startError, entry and entry.path or CONFIG.ENTRY_POINT)
    end
    if delay > CONFIG.MAX_AUTO_RETRY_DELAY then
      _G.ExodusLoaderRecoveryToken = nil
      pcall(
        notifyPersistent,
        ("Exodus · Limite HTTP: espera de %ds. Carga cancelada; execute novamente mais tarde."):format(math.ceil(delay)),
        "loader_retry",
        "critical",
        10
      )
      return nil
    end
    if delay > 5 then
      pcall(
        notifyPersistent,
        ("Exodus · Erro: %s. Nova tentativa em %ds."):format(tostring(startError):match("[^\n]+") or tostring(startError), math.ceil(delay)),
        "loader_retry",
        "critical",
        0
      )
    else
      pcall(clearPersistent, "loader_retry")
    end
    task.delay(delay, function()
      if _G.ExodusLoaderRecoveryToken == recoveryToken and not _G.ExodusLoaderStartToken then
        startSafely()
      end
    end)
    return nil
  end
  retryCount = 0
  pcall(clearPersistent, "loader_retry")
  Loader.lastError = nil
  Loader.lastErrorModule = nil
  Exodus.StartError = nil
  Exodus.StartErrorModule = nil
  return true
end
local started = startSafely()
if started ~= nil then
  Exodus.Started = started == true
end

return Loader
