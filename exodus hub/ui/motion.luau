-- [[ ui/motion: the ONE animation system. TweenService lives only here. ]]
--!optimize 2
--
-- motion.create(scope, { reduced = boolean }) -> motion with:
--   play(object, preset, goals, onComplete?)   preset = theme name | seconds | {duration, style?, direction?}
--   group(canvasGroup, preset, goals, onComplete?)  like play, plus syncs EVERY descendant UIStroke
--   fade(root, preset, alpha, onComplete?)     per-descendant transparency fade (non-CanvasGroup roots)
--   enter(root, preset?, goals?, onComplete?)  Visible=true, then group/fade to opaque
--   exit(root, preset?, goals?, onComplete?)   group/fade to transparent, then Visible=false
--   cancel(tween) cancelAll(preserve?) pause() resume()
-- Size/Position/transparency of one card always share one preset in one call.
-- onComplete fires only on natural completion (never on cancel); when the
-- animation is instant (reduced motion, no change, dead scope) it fires now.

local Theme = import("ui/theme")
local TweenService = game:GetService("TweenService")

local Motion = {}
local tweenInfos = {}
-- Fade baselines live outside instances: a hidden state must never become
-- the baseline for the next entrance, and state is never stored in attributes.
local faded = setmetatable({}, { __mode = "k" }) -- object -> { field = baseline }
local fadeAlpha = setmetatable({}, { __mode = "k" }) -- root -> alpha 0..1
local strokeBase = setmetatable({}, { __mode = "k" }) -- UIStroke -> baseline Transparency
local fadeFields = setmetatable({}, { __mode = "k" })

local function fieldsFor(object)
  local fields = fadeFields[object]
  if fields then
    return fields
  end
  fields = {}
  if object:IsA("GuiObject") then
    fields[#fields + 1] = "BackgroundTransparency"
  end
  if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
    fields[#fields + 1] = "TextTransparency"
  end
  if object:IsA("ImageLabel") or object:IsA("ImageButton") then
    fields[#fields + 1] = "ImageTransparency"
  end
  if object:IsA("UIStroke") then
    fields[#fields + 1] = "Transparency"
  end
  if object:IsA("ScrollingFrame") then
    fields[#fields + 1] = "ScrollBarImageTransparency"
  end
  fadeFields[object] = fields
  return fields
end

local function profileOf(preset)
  if type(preset) == "table" then
    return preset
  end
  local profile = Theme.MOTION[type(preset) == "string" and preset or "control"]
  assert(profile, "Unknown motion preset: " .. tostring(preset))
  return profile
end

function Motion.create(scope, options)
  options = options or {}
  local reduced = options.reduced == true
  local owners = setmetatable({}, { __mode = "k" }) -- object -> { property = tween }
  local active = {} -- tween -> { object, goals, connection }
  local paused, applyingFade = false, false
  local motion = {}

  local function release(tween)
    local entry = active[tween]
    if not entry then
      return
    end
    active[tween] = nil
    if entry.connection then
      scope.remove(entry.connection)
    end
    local properties = owners[entry.object]
    if properties then
      for key in pairs(entry.goals) do
        if properties[key] == tween then
          properties[key] = nil
        end
      end
    end
  end

  function motion.cancel(tween)
    if tween and active[tween] then
      release(tween)
      tween:Cancel()
    end
  end

  function motion.cancelAll(preserve)
    local pending = {}
    for tween, entry in pairs(active) do
      if not preserve or not preserve(entry.object) then
        pending[#pending + 1] = tween
      end
    end
    for _, tween in ipairs(pending) do
      motion.cancel(tween)
    end
  end

  function motion.pause()
    paused = true
    motion.cancelAll()
  end

  function motion.resume()
    paused = false
  end

  function motion.play(object, preset, goals, onComplete)
    if not object then
      if onComplete then
        onComplete()
      end
      return nil
    end
    -- A direct goal on a faded field becomes its new baseline.
    if not applyingFade and faded[object] then
      for key, value in pairs(goals) do
        if faded[object][key] ~= nil then
          faded[object][key] = value
        end
      end
    end
    if object:IsA("UIStroke") and goals.Transparency ~= nil and not applyingFade then
      strokeBase[object] = goals.Transparency
    end
    local profile = profileOf(preset)
    local duration = reduced and 0 or (type(preset) == "number" and preset or profile.duration or 0.32)
    local properties = owners[object] or {}
    owners[object] = properties
    local changed = false
    for key, value in pairs(goals) do
      motion.cancel(properties[key])
      if object[key] ~= value then
        changed = true
      end
    end
    if paused or not scope.alive or not object.Parent or duration <= 0 or (not changed and not onComplete) then
      if scope.alive and not paused then
        for key, value in pairs(goals) do
          object[key] = value
        end
        if onComplete then
          onComplete()
        end
      end
      return nil
    end
    local cacheKey = profile
    local infos = tweenInfos[cacheKey]
    if not infos then
      infos = {}
      tweenInfos[cacheKey] = infos
    end
    local info = infos[duration]
    if not info then
      info = TweenInfo.new(duration, profile.style or Enum.EasingStyle.Cubic, profile.direction or Enum.EasingDirection.Out)
      infos[duration] = info
    end
    local tween = TweenService:Create(object, info, goals)
    local entry = { object = object, goals = goals }
    active[tween] = entry
    for key in pairs(goals) do
      properties[key] = tween
    end
    entry.connection = scope.connect(tween.Completed, function(state)
      release(tween)
      if state == Enum.PlaybackState.Completed and onComplete then
        onComplete()
      end
    end)
    tween:Play()
    return tween
  end

  -- CanvasGroup fade. GroupTransparency does not fade UIStroke, so every
  -- descendant stroke (not just direct children: kit.stroke nests its stroke
  -- inside an Outline frame) is tweened with the same preset. This is the
  -- fix for the notification outline appearing before / leaving after its card.
  function motion.group(object, preset, goals, onComplete)
    if goals.GroupTransparency ~= nil then
      local from, to = object.GroupTransparency, goals.GroupTransparency
      for _, descendant in ipairs(object:GetDescendants()) do
        if descendant:IsA("UIStroke") then
          if strokeBase[descendant] == nil then
            strokeBase[descendant] = descendant.Transparency
          end
          local base = strokeBase[descendant]
          descendant.Transparency = base + (1 - base) * from
          applyingFade = true
          motion.play(descendant, preset, { Transparency = base + (1 - base) * to })
          applyingFade = false
        end
      end
    end
    return motion.play(object, preset, goals, onComplete)
  end

  -- Transparency fade for roots that are not CanvasGroups. Nested fade roots
  -- compose: effective opacity is the product of ancestor alphas.
  function motion.fade(root, preset, alpha, onComplete)
    fadeAlpha[root] = alpha
    local objects = root:GetDescendants()
    table.insert(objects, 1, root)
    local opacityCache = {}
    local function opacityOf(object)
      if not object then
        return 1
      end
      if opacityCache[object] == nil then
        opacityCache[object] = opacityOf(object.Parent) * (1 - (fadeAlpha[object] or 0))
      end
      return opacityCache[object]
    end
    local rootTween
    for _, object in ipairs(objects) do
      local fields = fieldsFor(object)
      if #fields > 0 then
        local saved = faded[object] or {}
        faded[object] = saved
        local goals = {}
        local opacity = opacityOf(object)
        for _, field in ipairs(fields) do
          if saved[field] == nil then
            saved[field] = object[field]
          end
          goals[field] = saved[field] + (1 - saved[field]) * (1 - opacity)
        end
        applyingFade = true
        local tween = motion.play(object, preset, goals, object == root and onComplete or nil)
        applyingFade = false
        if object == root then
          rootTween = tween
        end
      end
    end
    if not rootTween and onComplete and #fieldsFor(root) == 0 then
      onComplete()
    end
    return rootTween
  end

  local function animateAlpha(root, preset, alpha, goals, onComplete)
    goals = table.clone(goals or {})
    if root:IsA("CanvasGroup") then
      goals.GroupTransparency = alpha
      return motion.group(root, preset, goals, onComplete)
    end
    if next(goals) then
      motion.play(root, preset, goals)
    end
    return motion.fade(root, preset, alpha, onComplete)
  end

  function motion.enter(root, preset, goals, onComplete)
    root.Visible = true
    return animateAlpha(root, preset or "control", 0, goals, onComplete)
  end

  function motion.exit(root, preset, goals, onComplete)
    return animateAlpha(root, preset or "control", 1, goals, function()
      if root.Parent then
        root.Visible = false
      end
      if onComplete then
        onComplete()
      end
    end)
  end

  scope.add(motion.cancelAll)
  return motion
end

return Motion
