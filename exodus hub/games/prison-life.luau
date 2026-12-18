-- [[ Prison Life ]]
--!optimize 2
-- One-file declarative game: local clock control (definition + logic).
-- The clock writes Lighting.ClockTime through the shared property binding
-- (priority 40) so it composes with Universal Fullbright exactly as before.

local Clock = {}
local root, activation, api, Binding, Runtime
local lighting = game:GetService("Lighting")
local minutes, nativeMinutes, lastWritten
local writing = false
local DAY = 24 * 60

local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
function Clock.parseTime(value)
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
function Clock.formatTime(hour)
  if not finite(hour) then
    return "--:--"
  end
  local total = math.floor(hour * 60 + 0.0001) % DAY
  return string.format("%02d:%02d", math.floor(total / 60), total % 60)
end
local function readNative()
  local hour = lighting.ClockTime
  return finite(hour) and (hour * 60) % DAY or nil
end
local function apply()
  if not activation or not activation.alive then
    return
  end
  -- Whole minutes keep the game's own Lighting.Changed clock formatter intact.
  lastWritten = math.floor(minutes + 0.0001) % DAY
  writing = true
  local ok, reason = Binding.apply(Clock, lighting, "ClockTime", lastWritten / 60, 40)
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
      Binding.release(Clock, lighting, "ClockTime", nativeMinutes and nativeMinutes / 60)
      writing, lastWritten = false, nil
    end)
    Runtime.connectPhysics(activation, apply)
  elseif changes and changes.PrisonTimeHour ~= nil then
    minutes = (changes.PrisonTimeHour * 60) % DAY
  end
  apply()
end
function Clock.restart()
  if not api or not activation then
    return false
  end
  minutes = (api.config.get("PrisonTimeHour") * 60) % DAY
  apply()
  return true
end
function Clock.setPreset(value)
  if not api or (value ~= "day" and value ~= "night") then
    return false
  end
  api.config.set("PrisonTimeHour", value == "day" and 12 or 0)
  api.config.set("PrisonTimeFixed", true)
  api.config.set("PrisonTimeEnabled", true)
  return true
end
function Clock.teardown()
  if root then
    root.destroy()
    root = nil
  end
  api, Binding, Runtime, minutes, nativeMinutes, lastWritten, writing = nil, nil, nil, nil, nil, nil, false
  return true
end
function Clock.setup(gameApi)
  Clock.teardown()
  api = gameApi
  Binding = api.import("universal/property")
  Runtime = api.import("universal/runtime")
  root = Runtime.childScope(api.scope)
  root.add(stop)
  root.connect(lighting:GetPropertyChangedSignal("ClockTime"), function()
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
        -- Follow the real game's ticks, including midnight, with a local offset.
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

local definition = {
  pages = {
    {
      id = "prison-time",
      title = "Horário",
      columns = 1,
      sections = {
        {
          title = "Horário do dia",
          components = {
            {
              kind = "toggle",
              title = "Controlar horário local",
              key = "PrisonTimeEnabled",
              shortcutKey = "PrisonTimeKeybind",
              description = "Altera o horário apenas para você.",
            },
            {
              kind = "textInput",
              title = "Horário (24h)",
              key = "PrisonTimeHour",
              parentKey = "PrisonTimeEnabled",
              description = "Aceita 8, 08:30 ou 8h. 24 equivale a 00:00.",
              placeholder = "12:00",
              parse = function(value)
                return Clock.parseTime(value)
              end,
              format = function(value)
                return Clock.formatTime(value)
              end,
            },
            {
              kind = "toggle",
              title = "Horário fixo",
              key = "PrisonTimeFixed",
              parentKey = "PrisonTimeEnabled",
              description = "Desligado: o tempo avança a partir do horário escolhido.",
            },
            {
              kind = "slider",
              title = "Velocidade do ciclo",
              key = "PrisonTimeSpeed",
              parentKey = "PrisonTimeEnabled",
              min = 0.1,
              max = 20,
              increment = 0.1,
              valueName = "x",
              description = "1x usa o ritmo normal com horário fixo desligado.",
            },
            {
              kind = "button",
              title = "Reiniciar no horário escolhido",
              action = function()
                return Clock.restart()
              end,
              parentKey = "PrisonTimeEnabled",
            },
            {
              kind = "button",
              title = "Sempre de dia",
              action = function()
                return Clock.setPreset("day")
              end,
              parentKey = "PrisonTimeEnabled",
            },
            {
              kind = "button",
              title = "Sempre de noite",
              action = function()
                return Clock.setPreset("night")
              end,
              parentKey = "PrisonTimeEnabled",
            },
          },
        },
      },
    },
  },
}
local defaults = {
  PrisonTimeEnabled = false,
  PrisonTimeHour = 12,
  PrisonTimeFixed = true,
  PrisonTimeSpeed = 1,
  PrisonTimeKeybind = Enum.KeyCode.Unknown,
}
for _, page in ipairs(definition.pages) do
  for _, section in ipairs(page.sections) do
    for _, component in ipairs(section.components) do
      if component.key and defaults[component.key] ~= nil then
        component.default = defaults[component.key]
      end
    end
  end
end

return {
  title = "Prison Life",
  places = { 155615604 },
  universes = { 73885730 },
  defaults = defaults,
  pages = definition.pages,
  translations = {
    ["en-US"] = {
      ["Aceita 8, 08:30 ou 8h. 24, 24h e 24:00 equivalem a 00:00."] = "Accepts 8, 08:30 or 8h. 24, 24h and 24:00 mean 00:00.",
      ["Com horário fixo desligado, 1x segue o ritmo normal do jogo."] = "With fixed time off, 1x follows the game's normal pace.",
      ["Controlar horário local"] = "Control local time",
      ["Desligado: o tempo avança a partir do horário escolhido."] = "Off: time progresses from the chosen hour.",
      ["Horário"] = "Time",
      ["Horário (24h)"] = "Time (24h)",
      ["Horário do dia"] = "Time of day",
      ["Horário fixo"] = "Fixed time",
      ["Muda o céu e o relógio do jogo só para você. Desligue para seguir o horário do servidor."] = "Change the sky and clock only for you. Turn off to follow server time.",
      ["Reiniciar no horário escolhido"] = "Restart at selected time",
      ["Sempre de dia"] = "Always daytime",
      ["Sempre de noite"] = "Always nighttime",
      ["Velocidade do ciclo"] = "Cycle speed",
      ["1x usa o ritmo normal com horário fixo desligado."] = "1x uses normal speed when fixed time is off.",
      ["Aceita 8, 08:30 ou 8h. 24 equivale a 00:00."] = "Accepts 8, 08:30 or 8h. 24 means 00:00.",
      ["Altera o horário apenas para você."] = "Change time only for you.",
    },
  },
  actions = {
    prisonTimeRestart = function()
      return Clock.restart()
    end,
    prisonTimeDay = function()
      return Clock.setPreset("day")
    end,
    prisonTimeNight = function()
      return Clock.setPreset("night")
    end,
  },
  onLoad = function(api)
    return Clock.setup(api)
  end,
  onUnload = function()
    return Clock.teardown()
  end,
}
