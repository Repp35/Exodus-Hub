-- [[ Prison Life time controls ]]
--!optimize 2
local GameUI = {}
local clock
GameUI.definition = {
  pageOrder = { "prison-time" },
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
              parse = function(value) return clock.parseTime(value) end,
              format = function(value) return clock.formatTime(value) end,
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
            { kind = "button", title = "Reiniciar no horário escolhido", action = "prisonTimeRestart", parentKey = "PrisonTimeEnabled" },
            { kind = "button", title = "Sempre de dia", action = "prisonTimeDay", parentKey = "PrisonTimeEnabled" },
            { kind = "button", title = "Sempre de noite", action = "prisonTimeNight", parentKey = "PrisonTimeEnabled" },
          },
        },
      },
    },
  },
}
GameUI.__config = { schema = { PrisonTimeKeybind = "keyCode" }, defaults = { PrisonTimeKeybind = Enum.KeyCode.Unknown } }
function GameUI.setup(deps)
  clock = deps.Clock
  return true
end
GameUI.translations = {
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
}
GameUI.__contract = {
  provides = { "setup" },
  data = { "definition", "translations" },
  requires = { Clock = "localclock" },
  requiresMethods = { Clock = { "parseTime", "formatTime" } },
}
return GameUI
