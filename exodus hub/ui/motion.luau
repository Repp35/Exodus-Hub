-- [[ ui/motion: the ONE animation system. TweenService lives only here.
--
-- ARCHITECTURE (Renan): every animatable surface is ONE root object
-- (a CanvasGroup) that CONTAINS everything -- background, outline,
-- text, icon, children. The text IS part of the object, never a
-- separate layer above/outside it. Animation applies ONLY to the
-- root; this system does not know what a component, modal or page
-- is, it receives an object and animates the object. No per-piece
-- tweens for text/outline/blur/labels to "make it work" -- if a
-- fade leaves something behind, the tree is wrong, not the fade.
-- The animated root is the surface itself, never its surroundings:
-- a page transition animates the page object only, while nav,
-- header, panel background and footer stay put. ]]
--!optimize 2
--
-- motion.create(scope, { reduced = boolean }) -> motion with:
--   play(object, preset, goals, onComplete?)   preset = spec name | seconds | {duration, style?, direction?, delay?}
--   group(canvasGroup, preset, goals, onComplete?)  like play, for CanvasGroup roots
--   fade(root, preset, alpha, onComplete?)     fade the root object itself
--   cancel(tween) cancelAll(preserve?) pause() resume()
-- Size/Position/transparency of one card always share one preset in one call.
-- onComplete fires only on natural completion (never on cancel); when the
-- animation is instant (reduced motion, no change, dead scope) it fires now.

local Spec = import("ui/spec")
local TweenService = game:GetService("TweenService")

local Motion = {}
local tweenInfos = {}
-- Resting transparency of a non-CanvasGroup root faded directly
-- (a lone label/button whose text is the object itself).
local ownBase = setmetatable({}, { __mode = "k" })

local function profileOf(preset)
  if type(preset) == "table" then
    return preset
  end
  local profile = Spec.MOTION[type(preset) == "string" and preset or "control"]
  assert(profile, "Unknown motion preset: " .. tostring(preset))
  return profile
end

function Motion.create(scope, options)
  options = options or {}
  local reduced = options.reduced == true
  local owners = setmetatable({}, { __mode = "k" }) -- object -> { property = tween }
  local active = {} -- tween -> { object, goals, connection }
  local paused = false
  local motion = { reduced = reduced }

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

  local function playImpl(object, preset, goals, onComplete)
    if not object then
      if onComplete then
        onComplete()
      end
      return nil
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
    local delay = reduced and 0 or profile.delay or 0
    local cacheKey = tostring(profile.style) .. "/" .. tostring(profile.direction) .. "/" .. tostring(profile.repeatCount) .. "/" .. tostring(profile.reverses)
    local infos = tweenInfos[cacheKey]
    if not infos then
      infos = {}
      tweenInfos[cacheKey] = infos
    end
    local infoKey = duration .. "/" .. delay
    local info = infos[infoKey]
    if not info then
      info = TweenInfo.new(
        duration,
        profile.style or Enum.EasingStyle.Cubic,
        profile.direction or Enum.EasingDirection.Out,
        profile.repeatCount or 0,
        profile.reverses == true,
        delay
      )
      infos[infoKey] = info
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

  -- A tween that cannot even start (destroyed object, bad goal) must
  -- never take the caller's completion down with it: close/reload
  -- sequencing hangs on onComplete, so it fires exactly once either
  -- way. Paused/dead-scope plays keep their no-complete semantics.
  function motion.play(object, preset, goals, onComplete)
    local fired = false
    local function complete()
      if not fired then
        fired = true
        if onComplete then
          onComplete()
        end
      end
    end
    local ok, tween = pcall(playImpl, object, preset, goals, onComplete and complete or nil)
    if not ok then
      pcall(complete)
      return nil
    end
    return tween
  end

  -- Animate the root object, only the root. Everything the
  -- surface shows -- background, outline, text, icon, children --
  -- lives inside it, so the group fade carries all of it on one
  -- curve. Nothing here knows or cares what the object is.
  function motion.group(object, preset, goals, onComplete)
    return motion.play(object, preset, goals, onComplete)
  end

  -- Fade a root object to alpha (0 shown, 1 hidden). A CanvasGroup
  -- root fades as one object; a lone label/button (its text is the
  -- object itself) fades its own transparency fields. Descendants
  -- are never tweened individually -- they belong to the root.
  function motion.fade(root, preset, alpha, onComplete)
    if root and root:IsA("CanvasGroup") then
      return motion.group(root, preset, { GroupTransparency = alpha }, onComplete)
    end
    if not root then
      if onComplete then
        onComplete()
      end
      return nil
    end
    local bases = ownBase[root]
    if not bases then
      bases = {}
      ownBase[root] = bases
      for _, field in ipairs({
        "BackgroundTransparency",
        "TextTransparency",
        "TextStrokeTransparency",
        "ImageTransparency",
        "ScrollBarImageTransparency",
      }) do
        local ok, value = pcall(function()
          return root[field]
        end)
        if ok and type(value) == "number" then
          bases[field] = value
        end
      end
    end
    local goals = {}
    for field, base in pairs(bases) do
      goals[field] = base + (1 - base) * alpha
    end
    return motion.play(root, preset, goals, onComplete)
  end

  -- A named preset with a start delay, for cascades: rows/cards
  -- enter one after another without any of them waiting on a timer
  -- the caller has to manage. Reduced motion zeroes the delay too.
  function motion.delayed(preset, delay)
    local profile = profileOf(preset)
    return {
      duration = type(preset) == "number" and preset or profile.duration,
      style = profile.style,
      direction = profile.direction,
      delay = math.min(delay or 0, Spec.MOTION_STAGGER_MAX),
    }
  end

  scope.add(motion.cancelAll)
  return motion
end

return Motion
