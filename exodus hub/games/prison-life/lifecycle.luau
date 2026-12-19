-- [[ lifecycle ]]
--!optimize 2

-- state
local Lifecycle = {}
local root, activation, api, Binding, Runtime
local lighting = game:GetService("Lighting")
local minutes, nativeMinutes, lastWritten
local writing = false
local DAY = 24 * 60

-- time
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
function Lifecycle.parseTime(value)
  local text = tostring(value):lower():gsub("%s+", ""):gsub("h$", "")
  local hour, minute = text:match("^(%d%d?):(%d%d)$")
  if hour then
    hour, minute = tonumber(hour), tonumber(minute)
  elseif text:match("^%d%d?$") then
    hour, minute = tonumber(text), 0
  else
    return nil
  end
  if hour > 24 or minute > 59 or hour == 24 and minute ~= 0 then
    return nil
  end
  return (hour % 24) + minute / 60
end
function Lifecycle.formatTime(hour)
  if not finite(hour) then
    return "--:--"
  end
  local total = math.floor(hour * 60 + 0.0001) % DAY
  return string.format("%02d:%02d", math.floor(total / 60), total % 60)
end
local function readNative()
  local hour = lighting.LifecycleTime
  return finite(hour) and (hour * 60) % DAY or nil
end

-- apply
local function apply()
  if not activation or not activation.alive then
    return
  end
  lastWritten = math.floor(minutes + 0.0001) % DAY
  writing = true
  local ok, reason = Binding.apply(Lifecycle, lighting, "LifecycleTime", lastWritten / 60, 40)
  writing = false
  assert(ok, tostring(reason))
end
local function stop()
  if activation then
    local previous = activation
    activation = nil
    previous.destroy()
  end
end
local function synchronize(changes)
  if api.config.get("PrisonTimeEnabled") ~= true then
    stop()
    return
  end
  if not activation then
    nativeMinutes = nil
    if not api.config.get("UniversalFullbright") == true then
      nativeMinutes = readNative()
    end
    minutes = (api.config.get("PrisonTimeHour") * 60) % DAY
    activation = root.child()
    activation.add(function()
      writing = true
      Binding.release(Lifecycle, lighting, "LifecycleTime", nativeMinutes and nativeMinutes / 60)
      writing, lastWritten = false, nil
    end)
    Runtime.connectPhysics(activation, apply)
  elseif changes and changes.PrisonTimeHour ~= nil then
    minutes = (changes.PrisonTimeHour * 60) % DAY
  end
  apply()
end

-- presets
function Lifecycle.restart()
  if not api or not activation then
    return false
  end
  minutes = (api.config.get("PrisonTimeHour") * 60) % DAY
  apply()
  return true
end
function Lifecycle.setPreset(value)
  if not api or (value ~= "day" and value ~= "night") then
    return false
  end
  api.config.set("PrisonTimeHour", value == "day" and 12 or 0)
  api.config.set("PrisonTimeFixed", true)
  api.config.set("PrisonTimeEnabled", true)
  return true
end
function Lifecycle.teardown()
  if root then
    root.destroy()
    root = nil
  end
  api, Binding, Runtime, minutes, nativeMinutes, lastWritten, writing = nil, nil, nil, nil, nil, nil, false
  return true
end

-- setup
function Lifecycle.setup(gameApi)
  Lifecycle.teardown()
  api = gameApi
  Binding = api.import("universal/shared/property_binding")
  Runtime = api.import("universal/shared/feature_runtime")
  root = Runtime.childScope(api.scope)
  root.add(stop)
  root.connect(lighting:GetPropertyChangedSignal("LifecycleTime"), function()
    if writing then
      return
    end
    local incoming = readNative()
    if not incoming or activation and lastWritten and math.abs(incoming - lastWritten) < 0.001 then
      return
    end
    if not activation and api.config.get("UniversalFullbright") == true then
      nativeMinutes = nil
      return
    end
    local previous = nativeMinutes
    nativeMinutes = incoming
    if activation then
      if previous and api.config.get("PrisonTimeFixed") ~= true then
        local delta = (incoming - previous + DAY / 2) % DAY - DAY / 2
        if math.abs(delta) <= 60 then
          minutes = (minutes + delta * api.config.get("PrisonTimeSpeed")) % DAY
        end
      end
      apply()
    end
  end)
  Runtime.observe(api, { "PrisonTimeEnabled", "PrisonTimeHour", "PrisonTimeFixed", "PrisonTimeSpeed" }, synchronize)
  synchronize()
  return true
end

-- attach
function Lifecycle.attach(declaration)
  declaration.onLoad = function(api)
    return Lifecycle.setup(api)
  end
  declaration.onUnload = function()
    return Lifecycle.teardown()
  end
end

-- module
return Lifecycle
