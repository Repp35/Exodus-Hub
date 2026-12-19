-- [[ ui/motion: the ONE animation system. All animation lives only here.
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
local RunService = game:GetService("RunService")

local Motion = {}
-- One RenderStepped for every motion instance: instances register
-- their stepper while they have live jobs, never one connection
-- per component.
local steppers = {}
local stepperConnection = nil
local lastRenderStep = 0
local function stepSteppers(dt)
  for fn in pairs(steppers) do
    -- One broken job must never freeze every other surface's
    -- animation (and with it the state waiting on completion).
    local ok, reason = pcall(fn, dt)
    if not ok then
      warn("[Exodus Motion] " .. tostring(reason))
    end
  end
end
local function registerStepper(step)
  steppers[step] = true
  if not stepperConnection then
    stepperConnection = RunService.RenderStepped:Connect(function(dt)
      lastRenderStep = os.clock()
      stepSteppers(dt)
    end)
    -- Watchdog: environments where RenderStepped never fires
    -- (headless validation) still animate via task.wait; in a
    -- live client RenderStepped always wins and this stays idle.
    task.spawn(function()
      while true do
        task.wait(1 / 60)
        if os.clock() - lastRenderStep > 0.05 then
          stepSteppers(1 / 60)
        end
      end
    end)
  end
end
-- Resting transparency of a non-CanvasGroup root faded directly
-- (a lone label/button whose text is the object itself).
local ownBase = setmetatable({}, { __mode = "k" })
-- Every live motion instance, so a drag can cancel the Position
-- spring on its root no matter which instance owns it.
local instances = setmetatable({}, { __mode = "k" })

function Motion.cancelProperty(object, key)
  for instance in pairs(instances) do
    instance.cancelProperty(object, key)
  end
end

local function profileOf(preset)
  if type(preset) == "table" then
    return preset
  end
  local profile = Spec.MOTION[type(preset) == "string" and preset or "control"]
  assert(profile, "Unknown motion preset: " .. tostring(preset))
  return profile
end

-- SMOOTHNESS IS CONTINUITY, NOT DURATION. The old engine handed
-- every play() to a fresh TweenService tween: retargeting mid-flight
-- (interrupt a page swap, toggle back, hover off) cancelled the
-- tween and restarted the easing curve from rest, so velocity
-- snapped to zero and built up again -- that restart is the hard,
-- dry feel, and making the tween longer only made it slower.
-- This engine integrates a critically damped spring per property
-- on RenderStepped instead: value AND velocity carry across
-- retargets, so reversing or redirecting mid-animation continues
-- from the current speed with no jerk, starts moving on the first
-- frame, and lands asymptotically with a long soft tail instead of
-- a dry cut at the end. One omega per play() call keeps every
-- property of the object (fade, position, size) on the same curve.
-- A preset duration is the spring's characteristic time: most of
-- the travel lands inside it, the tail settles just after.
local function componentsOf(value)
  local kind = typeof(value)
  if kind == "number" then
    return { value }, { 0.0006 }
  elseif kind == "Color3" then
    return { value.R, value.G, value.B }, { 0.0015, 0.0015, 0.0015 }
  elseif kind == "UDim2" then
    return { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }, { 0.0006, 0.06, 0.0006, 0.06 }
  elseif kind == "UDim" then
    return { value.Scale, value.Offset }, { 0.0006, 0.06 }
  elseif kind == "Vector2" then
    return { value.X, value.Y }, { 0.06, 0.06 }
  elseif kind == "Vector3" then
    return { value.X, value.Y, value.Z }, { 0.06, 0.06, 0.06 }
  end
  return nil
end

local function valueOf(kind, c)
  if kind == "number" then
    return c[1]
  elseif kind == "Color3" then
    return Color3.new(math.clamp(c[1], 0, 1), math.clamp(c[2], 0, 1), math.clamp(c[3], 0, 1))
  elseif kind == "UDim2" then
    return UDim2.new(c[1], c[2], c[3], c[4])
  elseif kind == "UDim" then
    return UDim.new(c[1], c[2])
  elseif kind == "Vector2" then
    return Vector2.new(c[1], c[2])
  elseif kind == "Vector3" then
    return Vector3.new(c[1], c[2], c[3])
  end
  return nil
end

function Motion.create(scope, options)
  options = options or {}
  local reduced = options.reduced == true
  local states = setmetatable({}, { __mode = "k" }) -- object -> { property = spring state }
  local jobs = {} -- job -> true
  local paused = false
  local motion = { reduced = reduced }
  instances[motion] = true
  local stepping = false

  local function finishJob(job, completed)
    if job.done then
      return
    end
    job.done = true
    job.state = completed and Enum.PlaybackState.Completed or Enum.PlaybackState.Cancelled
    jobs[job] = nil
    for key in pairs(job.goals) do
      local props = states[job.object]
      if props and props[key] and props[key].job == job then
        props[key].job = nil
        if completed then
          props[key].velocity = table.create(#props[key].velocity, 0)
        end
      end
    end
    local state = completed and Enum.PlaybackState.Completed or Enum.PlaybackState.Cancelled
    for _, callback in ipairs(job.listeners) do
      task.spawn(callback, state)
    end
    for _, thread in ipairs(job.waiters) do
      task.spawn(thread, state)
    end
    job.listeners, job.waiters = {}, {}
    if completed and job.onComplete then
      job.onComplete()
    end
  end

  function motion.cancel(job)
    if job and jobs[job] then
      finishJob(job, false)
    end
  end

  -- Drop one property's spring without touching the object's
  -- other properties: direct manipulation (drag) owns it now.
  function motion.cancelProperty(object, key)
    local props = states[object]
    local state = props and props[key]
    if not state or not state.job then
      return
    end
    local job = state.job
    state.job = nil
    state.velocity = table.create(#state.velocity, 0)
    local live = componentsOf(object[key])
    if live then
      state.value, state.written = live, table.clone(live)
    end
    job.goals[key] = nil
    if next(job.goals) == nil then
      finishJob(job, false)
    end
  end

  function motion.cancelAll(preserve)
    local pending = {}
    for job in pairs(jobs) do
      if not preserve or not preserve(job.object) then
        pending[#pending + 1] = job
      end
    end
    for _, job in ipairs(pending) do
      motion.cancel(job)
    end
  end

  function motion.pause()
    paused = true
    motion.cancelAll()
  end

  function motion.resume()
    paused = false
  end

  local function step(dt)
    dt = math.clamp(dt, 1 / 480, 1 / 20)
    local finished = {}
    for job in pairs(jobs) do
      if job.paused then
        continue
      end
      if job.delay > 0 then
        job.delay -= dt
        continue
      end
      local object = job.object
      if not object.Parent then
        finished[#finished + 1] = { job, true }
        continue
      end
      job.age += dt
      if job.age > job.maxAge then
        -- A spring must never hold state hostage: snap to the
        -- goal and complete, whatever kept it from settling.
        for key, goal in pairs(job.goals) do
          object[key] = goal
        end
        finished[#finished + 1] = { job, true }
        continue
      end
      local props = states[object]
      local settled = true
      for key in pairs(job.goals) do
        local state = props and props[key]
        if not state or state.job ~= job then
          continue
        end
        -- External writes WIN (drag, layout clamp): if the live
        -- value moved away from what the spring last wrote, the
        -- outside world owns the property now and the spring lets
        -- go. Adopting the value but keeping the old target pulled
        -- dragged minis straight back to where they were.
        local live = componentsOf(object[key])
        local external = false
        if live then
          for i = 1, #live do
            if math.abs(live[i] - state.written[i]) > state.epsilon[i] * 8 then
              external = true
              break
            end
          end
        end
        if external then
          state.value, state.written = live, table.clone(live)
          state.velocity = table.create(#live, 0)
          state.job = nil
          job.goals[key] = nil
          job.external = true
          if next(job.goals) == nil then
            finished[#finished + 1] = { job, false }
          end
          continue
        end
        local omega = state.omega
        if state.linear then
          for i = 1, #state.value do
            local remaining = state.target[i] - state.value[i]
            local stepSize = state.linear[i] * dt
            if math.abs(stepSize) >= math.abs(remaining) then
              state.value[i] = state.target[i]
            else
              state.value[i] += stepSize
              settled = false
            end
            state.velocity[i] = state.linear[i]
          end
        else
          local decay = math.exp(-omega * dt)
          for i = 1, #state.value do
            local distance = state.value[i] - state.target[i]
            local temp = (state.velocity[i] + omega * distance) * dt
            state.value[i] = state.target[i] + (distance + temp) * decay
            state.velocity[i] = (state.velocity[i] - omega * temp) * decay
            if math.abs(state.value[i] - state.target[i]) > state.epsilon[i] or math.abs(state.velocity[i]) > state.epsilon[i] * omega then
              settled = false
            end
          end
        end
        state.written = table.clone(state.value)
        object[key] = valueOf(state.kind, state.value)
      end
      if settled then
        for key, goal in pairs(job.goals) do
          object[key] = goal
          local state = props and props[key]
          if state then
            state.value = componentsOf(goal)
            state.written = table.clone(state.value)
          end
        end
        if next(job.goals) ~= nil or not job.external then
          finished[#finished + 1] = { job, true }
        end
      end
    end
    for _, entry in ipairs(finished) do
      finishJob(entry[1], entry[2])
    end
  end

  local function ensureStepping()
    if stepping then
      return
    end
    stepping = true
    registerStepper(function(dt)
      if next(jobs) ~= nil then
        step(dt)
      end
    end)
  end

  local jobMeta = {
    __index = {
      Play = function(job)
        job.paused = false
      end,
      Pause = function(job)
        job.paused = true
      end,
      Cancel = function(job)
        motion.cancel(job)
      end,
    },
  }

  local function playImpl(object, preset, goals, onComplete)
    if not object then
      if onComplete then
        onComplete()
      end
      return nil
    end
    local profile = profileOf(preset)
    local duration = reduced and 0 or (type(preset) == "number" and preset or profile.duration or 0.32)
    if paused or not scope.alive or not object.Parent or duration <= 0 then
      if scope.alive and not paused then
        for key, value in pairs(goals) do
          object[key] = value
          local props = states[object]
          if props and props[key] then
            props[key].value = componentsOf(value) or props[key].value
            props[key].written = table.clone(props[key].value)
            props[key].velocity = table.create(#props[key].value, 0)
            props[key].job = nil
          end
        end
        if onComplete then
          onComplete()
        end
      end
      return nil
    end
    local props = states[object]
    if not props then
      props = {}
      states[object] = props
    end
    local job = setmetatable({
      object = object,
      goals = goals,
      onComplete = onComplete,
      delay = reduced and 0 or profile.delay or 0,
      age = 0,
      maxAge = profile.linear and duration + 2 or duration * 4 + 0.5,
      paused = false,
      done = false,
      listeners = {},
      waiters = {},
    }, jobMeta)
    -- Tween-shaped completion signal (Connect/Wait), fired once.
    job.Completed = {
      Connect = function(_, callback)
        if job.done then
          task.spawn(callback, job.state or Enum.PlaybackState.Completed)
        else
          job.listeners[#job.listeners + 1] = callback
        end
        return {
          Disconnect = function()
            local index = table.find(job.listeners, callback)
            if index then
              table.remove(job.listeners, index)
            end
          end,
        }
      end,
      Wait = function()
        if job.done then
          return job.state or Enum.PlaybackState.Completed
        end
        if not coroutine.isyieldable() or lastRenderStep == 0 then
          -- Non-yieldable caller (headless validation): step the
          -- springs synchronously until this job lands.
          local guard = 0
          while not job.done and guard < 3600 do
            guard += 1
            stepSteppers(1 / 60)
          end
          return Enum.PlaybackState.Completed
        end
        job.waiters[#job.waiters + 1] = coroutine.running()
        return coroutine.yield()
      end,
    }
    local omega = 5.2 / duration
    for key, goal in pairs(goals) do
      local target, epsilon = componentsOf(goal)
      assert(target, "Unsupported motion goal type: " .. typeof(goal))
      local state = props[key]
      if state and state.job and state.job ~= job then
        -- Steal the property: the previous job loses this key but
        -- keeps its other properties; velocity carries over.
        state.job.goals[key] = nil
        if next(state.job.goals) == nil then
          finishJob(state.job, false)
        end
      end
      if not state or state.kind ~= typeof(goal) then
        state = { kind = typeof(goal), velocity = table.create(#target, 0) }
        props[key] = state
      end
      -- Start from the live value, keep the live velocity: this is
      -- what makes interruption continuous instead of a restart.
      state.value = componentsOf(object[key]) or table.clone(target)
      state.written = table.clone(state.value)
      state.target = target
      state.epsilon = epsilon
      state.omega = omega
      state.linear = nil
      if profile.linear then
        state.linear = {}
        for i = 1, #target do
          state.linear[i] = (target[i] - state.value[i]) / duration
        end
      end
      state.job = job
      if #state.velocity ~= #target then
        state.velocity = table.create(#target, 0)
      end
    end
    jobs[job] = true
    ensureStepping()
    return job
  end

  -- A play that cannot even start (destroyed object, bad goal) must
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
    local ok, job = pcall(playImpl, object, preset, goals, onComplete and complete or nil)
    if not ok then
      pcall(complete)
      return nil
    end
    return job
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
