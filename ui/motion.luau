-- [[ ui/motion: the ONE animation system. TweenService lives only here. ]]
--!optimize 2
--
-- motion.create(scope, { reduced = boolean }) -> motion with:
--   play(object, preset, goals, onComplete?)   preset = theme name | seconds | {duration, style?, direction?}
--   group(canvasGroup, preset, goals, onComplete?)  like play, for CanvasGroup roots
--   fade(root, preset, alpha, onComplete?)     per-descendant transparency fade (non-CanvasGroup roots)
--   enter(root, preset?, goals?, onComplete?)  Visible=true, then group/fade to opaque
--   exit(root, preset?, goals?, onComplete?)   group/fade to transparent, then Visible=false
--   cascade(nodes, options?) -> handle { cancel() }
--     Hierarchical stagger: parents before children on enter, exact reverse
--     on exit. node = Instance | { root?, children?, preset?, from? (enter
--     start props, snapped only while hidden; exit goals), goals? (enter
--     goals), fade? (default when no goals/from), hide? (exit Visible=false
--     at the end, default true), delay? (absolute, overrides stagger),
--     action?(direction), duration? (action-only node completion delay) }.
--     options = { direction = "in"|"out", preset?, stagger?, maxStagger?,
--     settleOnCancel?, onComplete? }. Visible flips only at node ends,
--     CanvasGroups go through group(), reduced
--     motion removes stagger and duration, cancel() drops pending delays
--     and tweens without firing onComplete (settleOnCancel snaps endpoints).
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
local fadeFields = setmetatable({}, { __mode = "k" })
-- Shared across motion instances: baselines above are global, so the
-- "this goal came from a fade" flag must be too, or another instance's
-- fade goal becomes the baseline and text never comes back.
local applyingFade = false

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
  local linked = {} -- tween -> { child tweens } (fade descendants)
  local cascades = {} -- cascade handle -> true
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
    local handles = {}
    for handle in pairs(cascades) do
      if not preserve or not handle.preservedBy(preserve) then
        handles[#handles + 1] = handle
      end
    end
    for _, handle in ipairs(handles) do
      handle.cancel()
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
  -- but NOT the stroke on the group root itself -- left alone it
  -- stays at full strength while the contents fade and only vanishes
  -- when Visible flips at the end (owner: outline disappears after
  -- the rest). Sync the root stroke in the same call, same preset,
  -- same start/end, linked so cancelling the group tween cancels it.
  local strokeBase = setmetatable({}, { __mode = "k" })
  function motion.group(object, preset, goals, onComplete)
    local alpha = goals and goals.GroupTransparency
    local strokeTweens = {}
    if alpha ~= nil and object and object:IsA("CanvasGroup") then
      local current = object.GroupTransparency
      for _, child in ipairs(object:GetChildren()) do
        if child:IsA("UIStroke") then
          local base = strokeBase[child]
          if base == nil then
            -- Recover the resting transparency from the current
            -- value at the current group alpha; a stroke created
            -- under a fully faded group rests at the universal 0.25.
            base = current < 1 and math.clamp((child.Transparency - current) / (1 - current), 0, 1) or 0.25
            strokeBase[child] = base
          end
          local tween = motion.play(child, preset, { Transparency = base + (1 - base) * alpha })
          if tween then
            strokeTweens[#strokeTweens + 1] = tween
          end
        end
      end
    end
    local tween = motion.play(object, preset, goals, onComplete)
    if tween and #strokeTweens > 0 then
      linked[tween] = strokeTweens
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
            -- First seen under an already-faded ancestor: the current
            -- value is the faded one, not the baseline. Invert it so
            -- restoring opacity brings the original back.
            local ancestorOpacity = opacityOf(object.Parent, true)
            if ancestorOpacity > 0 and ancestorOpacity < 1 then
              saved[field] = math.clamp((object[field] - (1 - ancestorOpacity)) / ancestorOpacity, 0, 1)
            elseif ancestorOpacity == 0 then
              -- Created under a fully faded ancestor: a resting value
              -- below 1 is the creator's baseline (white-transparent
              -- text must stay transparent); only a fully transparent
              -- field is an entrance state resting at opaque.
              saved[field] = object[field] < 1 and object[field] or field == "BackgroundTransparency" and object[field] or 0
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

  function motion.cascade(nodes, options)
    options = options or {}
    local entering = options.direction ~= "out"
    local preset = options.preset or "cascade"
    local step = reduced and 0 or (options.stagger or Theme.CASCADE.step)
    local cap = options.maxStagger or Theme.CASCADE.max
    local flat = {}
    local function flatten(list)
      for _, node in ipairs(list or {}) do
        if typeof(node) == "Instance" then
          node = { root = node }
        end
        flat[#flat + 1] = node
        if node.children then
          flatten(node.children)
        end
      end
    end
    flatten(nodes)
    local order = {}
    for index = 1, #flat do
      order[index] = flat[entering and index or #flat - index + 1]
    end
    local handle = { tweens = {}, threads = {} }
    local remaining, cancelled, finished = #order, false, false
    cascades[handle] = true
    function handle.preservedBy(preserve)
      for _, node in ipairs(order) do
        if not node.root or not preserve(node.root) then
          return false
        end
      end
      return #order > 0
    end
    local function settleNode(node)
      local root = node.root
      if not root then
        return
      end
      local goals = entering and node.goals or (node.exit or node.from)
      if node.fade or not goals then
        if root:IsA("CanvasGroup") then
          motion.group(root, 0, { GroupTransparency = entering and 0 or 1 })
        else
          motion.fade(root, 0, entering and 0 or 1)
        end
      end
      if goals and next(goals) then
        if root:IsA("CanvasGroup") then
          motion.group(root, 0, goals)
        else
          motion.play(root, 0, goals)
        end
      end
      if root:IsA("GuiObject") and node.hide ~= false then
        root.Visible = entering
      end
    end
    function handle.cancel()
      if cancelled or finished then
        return
      end
      cancelled = true
      cascades[handle] = nil
      for _, thread in ipairs(handle.threads) do
        scope.remove(thread)
      end
      for _, tween in ipairs(handle.tweens) do
        motion.cancel(tween)
      end
      if options.settleOnCancel then
        for _, node in ipairs(order) do
          pcall(settleNode, node)
        end
      end
    end
    local function nodeDone()
      if cancelled or finished then
        return
      end
      remaining -= 1
      if remaining <= 0 then
        finished = true
        cascades[handle] = nil
        if options.onComplete then
          pcall(options.onComplete)
        end
      end
    end
    local function startNode(node)
      if cancelled then
        return
      end
      local done = false
      local function complete()
        if not done then
          done = true
          nodeDone()
        end
      end
      if node.action then
        pcall(node.action, entering and "in" or "out")
      end
      local root = node.root
      if not root then
        local duration = reduced and 0 or (node.duration or 0)
        if duration > 0 and scope.alive and not paused then
          handle.threads[#handle.threads + 1] = scope.delay(duration, complete)
        else
          complete()
        end
        return
      end
      if paused or not scope.alive then
        -- Suspended/dead motion never completes tweens; keep sequencing
        -- (and the Visible endpoint) instead of hanging the caller.
        if root:IsA("GuiObject") and node.hide ~= false then
          root.Visible = entering
        end
        complete()
        return
      end
      local goals = entering and node.goals or (node.exit or node.from)
      local wantsFade = node.fade or not goals
      if entering and root:IsA("GuiObject") then
        if node.from and not root.Visible then
          for key, value in pairs(node.from) do
            root[key] = value
          end
        end
        if node.hide ~= false then
          root.Visible = true
        end
      end
      local nodePreset = node.preset or preset
      local function finishVisible()
        if not entering and node.hide ~= false and root.Parent then
          pcall(function()
            if root:IsA("GuiObject") then
              root.Visible = false
            end
          end)
        end
        complete()
      end
      if wantsFade then
        local alpha = entering and 0 or 1
        local tween
        if root:IsA("CanvasGroup") then
          local merged = table.clone(goals or {})
          merged.GroupTransparency = alpha
          tween = motion.group(root, nodePreset, merged, finishVisible)
        else
          if goals and next(goals) then
            local extra = motion.play(root, nodePreset, goals)
            if extra then
              handle.tweens[#handle.tweens + 1] = extra
            end
          end
          tween = motion.fade(root, nodePreset, alpha, finishVisible)
        end
        if tween then
          handle.tweens[#handle.tweens + 1] = tween
        end
      elseif goals and next(goals) then
        local tween
        if root:IsA("CanvasGroup") then
          tween = motion.group(root, nodePreset, goals, finishVisible)
        else
          tween = motion.play(root, nodePreset, goals, finishVisible)
        end
        if tween then
          handle.tweens[#handle.tweens + 1] = tween
        end
      else
        finishVisible()
      end
    end
    if remaining == 0 then
      finished = true
      cascades[handle] = nil
      if options.onComplete then
        options.onComplete()
      end
      return handle
    end
    for index, node in ipairs(order) do
      local delay = reduced and 0 or (node.delay or math.min((index - 1) * step, cap))
      if delay > 0 and scope.alive then
        handle.threads[#handle.threads + 1] = scope.delay(delay, function()
          startNode(node)
        end)
      else
        startNode(node)
      end
      if cancelled then
        break
      end
    end
    return handle
  end

  scope.add(motion.cancelAll)
  return motion
end

return Motion
