-- [[ ui/motion: the ONE animation system. TweenService lives only here. ]]
--!optimize 2
--
-- motion.create(scope, { reduced = boolean }) -> motion with:
--   play(object, preset, goals, onComplete?)   preset = spec name | seconds | {duration, style?, direction?, delay?}
--   group(canvasGroup, preset, goals, onComplete?)  like play, for CanvasGroup roots
--   fade(root, preset, alpha, onComplete?)     per-descendant transparency fade (non-CanvasGroup roots)
--   cancel(tween) cancelAll(preserve?) pause() resume()
-- Size/Position/transparency of one card always share one preset in one call.
-- onComplete fires only on natural completion (never on cancel); when the
-- animation is instant (reduced motion, no change, dead scope) it fires now.

local Spec = import("ui/spec")
local TweenService = game:GetService("TweenService")

local Motion = {}
local tweenInfos = {}
-- Fade baselines live outside instances: a hidden state must never become
-- the baseline for the next entrance, and state is never stored in attributes.
local faded = setmetatable({}, { __mode = "k" }) -- object -> { field = baseline }
local fadeAlpha = setmetatable({}, { __mode = "k" }) -- root -> alpha 0..1
local fadeFields = setmetatable({}, { __mode = "k" })
-- Shared across motion instances: baselines above are global, so the
-- "this goal came from a fade" flag must be too, or another instance's
-- fade goal becomes the baseline and text never comes back.
local applyingFade = false
-- Resting Transparency of UIStroke/UIBlur modifiers, shared across
-- motion instances like the fade baselines: a direct Transparency
-- goal on a stroke is its new resting value (dropdown item borders
-- rest transparent until hovered/selected), while group sync goals
-- are alpha-combined and must never become the baseline.
local modifierBase = setmetatable({}, { __mode = "k" })
local applyingGroupSync = false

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
  if object:IsA("ScrollingFrame") then
    fields[#fields + 1] = "ScrollBarImageTransparency"
  end
  -- The outline fades with everything else, same preset, same time:
  -- a stroke left at full strength while its surface fades is the
  -- one part that would still read as present.
  if object:IsA("UIStroke") then
    fields[#fields + 1] = "Transparency"
  end
  -- Backdrop blur fades with its surface: no blurred patch may
  -- survive after the surface itself is gone.
  if object:IsA("UIBlur") then
    fields[#fields + 1] = "Transparency"
  end
  fadeFields[object] = fields
  return fields
end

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
  local linked = {} -- tween -> { child tweens } (fade descendants)
  local paused = false
  local motion = { reduced = reduced }

  local function release(tween)
    local entry = active[tween]
    if not entry then
      return
    end
    active[tween] = nil
    linked[tween] = nil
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
      -- Cancelling a fade/group root also stops its descendant tweens, so
      -- no child keeps animating after its parent was cancelled.
      local children = linked[tween]
      release(tween)
      tween:Cancel()
      if children then
        for _, child in ipairs(children) do
          motion.cancel(child)
        end
      end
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
    -- A direct goal on a faded field becomes its new baseline.
    if not applyingFade and faded[object] then
      for key, value in pairs(goals) do
        if faded[object][key] ~= nil then
          faded[object][key] = value
        end
      end
    end
    if not applyingGroupSync and not applyingFade and object:IsA("UIStroke") and goals.Transparency ~= nil then
      modifierBase[object] = goals.Transparency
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

  -- CanvasGroup fade: GroupTransparency carries every descendant,
  -- but NOT UIStroke/UIBlur modifiers -- left alone the outline
  -- stays at full strength while the contents fade and only vanishes
  -- when Visible flips at the end (owner: outline disappears after
  -- the rest), and the backdrop blur leaves a blurred patch behind.
  -- The outlines are nested (kit.stroke/notify put the stroke inside
  -- an inset Outline frame, control borders sit deep in the panel),
  -- so sync every UIStroke and UIBlur among the descendants in the
  -- same call,
  -- same preset, same start/end, linked so cancelling the group
  -- tween cancels them. They snap to the current alpha first, so an
  -- entrance never flashes outline/blur over a still-faded group,
  -- and they end at their resting transparency (outline: 0).
  function motion.group(object, preset, goals, onComplete)
    local alpha = goals and goals.GroupTransparency
    local modifierTweens = {}
    if alpha ~= nil and object and object:IsA("CanvasGroup") then
      local current = object.GroupTransparency
      local descendants = object:GetDescendants()
      table.insert(descendants, 1, object)
      for _, child in ipairs(descendants) do
        if child:IsA("UIStroke") or child:IsA("UIBlur") then
          local base = modifierBase[child]
          if base == nil then
            local declared = child:GetAttribute("ExodusBlurBase")
            if type(declared) == "number" then
              base = math.clamp(declared, 0, 1)
            elseif current < 1 then
              -- Recover the resting transparency from the current
              -- value at the current group alpha.
              base = math.clamp((child.Transparency - current) / (1 - current), 0, 1)
            else
              -- Created under a fully faded group: outlines rest
              -- opaque (a stroke that rests transparent declares it
              -- through a direct Transparency goal, recorded above).
              base = 0
            end
            modifierBase[child] = base
          end
          child.Transparency = base + (1 - base) * current
          applyingGroupSync = true
          local tween = motion.play(child, preset, { Transparency = base + (1 - base) * alpha })
          applyingGroupSync = false
          if tween then
            modifierTweens[#modifierTweens + 1] = tween
          end
        end
      end
    end
    local tween = motion.play(object, preset, goals, onComplete)
    if tween and #modifierTweens > 0 then
      linked[tween] = modifierTweens
    end
    return tween
  end

  -- Transparency fade for roots that are not CanvasGroups. Nested fade roots
  -- compose: effective opacity is the product of ancestor alphas.
  function motion.fade(root, preset, alpha, onComplete)
    -- Baselines are inferred from the opacity BEFORE this fade: using
    -- the target alpha here made a first fade-out (present() snaps to
    -- alpha 1, then fades in) read every resting transparency as
    -- already faded and save 0 -- white-transparent text like the
    -- "hub" in the brand came back fully opaque.
    local previousAlpha = fadeAlpha[root] or 0
    fadeAlpha[root] = alpha
    local objects = root:GetDescendants()
    table.insert(objects, 1, root)
    local opacityCache, previousCache = {}, {}
    local function opacityOf(object, previous)
      if not object then
        return 1
      end
      local cache = previous and previousCache or opacityCache
      if cache[object] == nil then
        local own = object == root and previous and previousAlpha or fadeAlpha[object] or 0
        cache[object] = opacityOf(object.Parent, previous) * (1 - own)
      end
      return cache[object]
    end
    local rootTween, descendants = nil, {}
    -- Completion rides the root when it fades itself, else the first
    -- fading descendant: firing it before the descendants finish (or
    -- never) breaks close sequencing built on the fade.
    local completionObject = #fieldsFor(root) > 0 and root or nil
    for _, object in ipairs(objects) do
      local fields = fieldsFor(object)
      if #fields > 0 then
        completionObject = completionObject or object
        local saved = faded[object] or {}
        faded[object] = saved
        local goals = {}
        local opacity = opacityOf(object)
        for _, field in ipairs(fields) do
          if saved[field] == nil then
            -- Creators always write resting transparency, even under
            -- a faded ancestor (a card built while its row is hidden,
            -- a control disabled before its children exist): the
            -- current value IS the baseline. Only modifiers created
            -- alpha-combined (outline/blur under a faded group) need
            -- inverting, and a fully transparent text/image field
            -- under a fully faded ancestor is an entrance state
            -- resting at opaque.
            local ancestorOpacity = opacityOf(object.Parent, true)
            if (object:IsA("UIStroke") or object:IsA("UIBlur")) and ancestorOpacity > 0 and ancestorOpacity < 1 then
              saved[field] = math.clamp((object[field] - (1 - ancestorOpacity)) / ancestorOpacity, 0, 1)
            elseif ancestorOpacity == 0 and field ~= "BackgroundTransparency" and object[field] >= 1 then
              saved[field] = 0
            else
              saved[field] = object[field]
            end
          end
          goals[field] = saved[field] + (1 - saved[field]) * (1 - opacity)
        end
        applyingFade = true
        local tween = motion.play(object, preset, goals, object == completionObject and onComplete or nil)
        applyingFade = false
        if object == completionObject then
          rootTween = tween
        elseif tween then
          descendants[#descendants + 1] = tween
        end
      end
    end
    if rootTween and #descendants > 0 then
      linked[rootTween] = descendants
    end
    if not completionObject and onComplete then
      onComplete()
    end
    return rootTween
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
