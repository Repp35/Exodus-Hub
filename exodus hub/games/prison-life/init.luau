-- [[ init ]]
--!optimize 2

-- state
local definition = {
  pages = {
    {
      id = "prison-time",
      title = "Horário",
      description = "Muda o céu e o relógio só para você.",
      columns = 1,
      sections = {
        {
          title = "Relógio local",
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
                return import("games/prison-life/clock").parseTime(value)
              end,
              format = function(value)
                return import("games/prison-life/clock").formatTime(value)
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
              description = "Só vale com o horário fixo desligado. 1x = ritmo normal do jogo.",
            },
            {
              kind = "button",
              title = "Reiniciar no horário escolhido",
              action = function()
                return import("games/prison-life/clock").restart()
              end,
              sectionChild = true,
              description = "Volta o relógio para o horário acima. Só com o controle ligado.",
            },
            {
              kind = "button",
              title = "Sempre de dia",
              action = function()
                return import("games/prison-life/clock").setPreset("day")
              end,
              sectionChild = true,
              description = "Liga o controle e fixa em 12:00.",
            },
            {
              kind = "button",
              title = "Sempre de noite",
              action = function()
                return import("games/prison-life/clock").setPreset("night")
              end,
              sectionChild = true,
              description = "Liga o controle e fixa em 00:00.",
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

-- code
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
      ["Aceita 8, 08:30 ou 8h. 24 equivale a 00:00."] = "Accepts 8, 08:30 or 8h. 24 means 00:00.",
      ["Altera o horário apenas para você."] = "Change time only for you.",
      ["Controlar horário local"] = "Control local time",
      ["Desligado: o tempo avança a partir do horário escolhido."] = "Off: time progresses from the chosen hour.",
      ["Horário"] = "Time",
      ["Horário (24h)"] = "Time (24h)",
      ["Horário fixo"] = "Fixed time",
      ["Liga o controle e fixa em 00:00."] = "Turns the control on and fixes it at 00:00.",
      ["Liga o controle e fixa em 12:00."] = "Turns the control on and fixes it at 12:00.",
      ["Muda o céu e o relógio só para você."] = "Change the sky and clock only for you.",
      ["Reiniciar no horário escolhido"] = "Restart at selected time",
      ["Relógio local"] = "Local clock",
      ["Sempre de dia"] = "Always daytime",
      ["Sempre de noite"] = "Always nighttime",
      ["Só vale com o horário fixo desligado. 1x = ritmo normal do jogo."] = "Only applies with fixed time off. 1x = the game's normal pace.",
      ["Velocidade do ciclo"] = "Cycle speed",
      ["Volta o relógio para o horário acima. Só com o controle ligado."] = "Returns the clock to the time above. Only with the control on.",
    },
  },
  actions = {
    prisonTimeRestart = function()
      return import("games/prison-life/clock").restart()
    end,
    prisonTimeDay = function()
      return import("games/prison-life/clock").setPreset("day")
    end,
    prisonTimeNight = function()
      return import("games/prison-life/clock").setPreset("night")
    end,
  },
  onLoad = function(api)
    return import("games/prison-life/clock").setup(api)
  end,
  onUnload = function()
    return import("games/prison-life/clock").teardown()
  end,
}
