-- [[ games/pvp/upgrade-per-kill/init ]]
--!optimize 2
-- +1 Upgrade per Kill: declaração; lógica em attack.luau/native.luau.
local declaration = {
  title = "+1 Upgrade per Kill",
  places = { 111681148421900 },
  universes = { 10776896401 },
  version = "1.1.0",
}
local miniBalls = {
  { id = "PERAttack", title = "Ataque automático", label = "ATAQUE", key = "PERAutoAttack" },
  { id = "PERCrit", title = "Crítico automático", label = "CRÍTICO", key = "PERAutoCrit" },
  { id = "PERAim", title = "Trava de mira", label = "MIRA", key = "PERAimLock" },
  { id = "PERHeal", title = "Cura de emergência", label = "CURA", key = "PERAutoHeal" },
  { id = "PERStopPvP", title = "Encerrar PvP", label = "ENCERRAR\nPVP", action = "onStopPvP" },
}
local miniControls = {}
local config = {
  schema = {
    PERAutoAttackKeybind = "keyCode",
    PERAutoCritKeybind = "keyCode",
    PERAimLockKeybind = "keyCode",
    PERAutoHealKeybind = "keyCode",
    PERStopPvPKeybind = "keyCode",
  },
  defaults = {
    PERAutoAttackKeybind = Enum.KeyCode.Unknown,
    PERAutoCritKeybind = Enum.KeyCode.Unknown,
    PERAimLockKeybind = Enum.KeyCode.Unknown,
    PERAutoHealKeybind = Enum.KeyCode.Unknown,
    PERStopPvPKeybind = Enum.KeyCode.Unknown,
  },
}
for _, mini in ipairs(miniBalls) do
  mini.mobileOnly, mini.defaultVisible, mini.textSize = true, false, 14
  mini.visibleKey, mini.scaleKey, mini.squareKey = mini.id .. "Visible", mini.id .. "Scale", mini.id .. "Square"
  mini.xKey, mini.yKey = mini.id .. "X", mini.id .. "Y"
  local schema, defaults = config.schema, config.defaults
  schema[mini.visibleKey], defaults[mini.visibleKey] = "boolean", false
  schema[mini.scaleKey], defaults[mini.scaleKey] = "miniScale", 1
  schema[mini.squareKey], defaults[mini.squareKey] = "boolean", true
  schema[mini.xKey], schema[mini.yKey] = "position", "position"
  miniControls[#miniControls + 1] = {
    kind = "toggle",
    title = "Mini UI " .. mini.title,
    key = mini.visibleKey,
    sectionChild = true,
    mobileOnly = true,
    description = "Mostra o botão flutuante desta função.",
  }
  miniControls[#miniControls + 1] = {
    kind = "slider",
    title = "Tamanho",
    key = mini.scaleKey,
    parentKey = mini.visibleKey,
    mobileOnly = true,
    min = 0.5,
    max = 2,
    increment = 0.05,
    valueName = "x",
  }
  miniControls[#miniControls + 1] = {
    kind = "toggle",
    title = "Formato quadrado",
    key = mini.squareKey,
    parentKey = mini.visibleKey,
    mobileOnly = true,
  }
end
local definition = {
  minis = miniBalls,
  pages = {
    {
      id = "per-combat",
      title = "Combate",
      columns = 1,
      sections = {
        {
          title = "Ataque e mira",
          components = {
            {
              kind = "toggle",
              title = "Ataque automático",
              key = "PERAutoAttack",
              shortcutKey = "PERAutoAttackKeybind",
              description = "Ataca sem parar o alvo na mira, dentro do alcance real.",
            },
            {
              kind = "toggle",
              title = "Crítico automático",
              key = "PERAutoCrit",
              shortcutKey = "PERAutoCritKeybind",
              description = "Prepara o pulo para tentar crítico no próximo ataque, sem atrasar o ataque.",
            },
            {
              kind = "toggle",
              title = "Trava de mira",
              key = "PERAimLock",
              shortcutKey = "PERAimLockKeybind",
              description = "Mira rápido em quem está no alcance, priorizando quem está à frente.",
            },
          },
        },
        {
          title = "Sobrevivência e controle",
          components = {
            {
              kind = "toggle",
              title = "Cura de emergência",
              key = "PERAutoHeal",
              shortcutKey = "PERAutoHealKeybind",
              description = "Usa a Golden Head quando dois golpes podem te matar, e volta ao item anterior.",
            },
            {
              kind = "button",
              title = "Encerrar PvP",
              action = function()
                return import("games/pvp/upgrade-per-kill/attack").reset()
              end,
              shortcutKey = "PERStopPvPKeybind",
              shortcutPriority = 0,
              description = "Desliga ataque, crítico, mira e cura automáticos.",
            },
          },
        },
      },
    },
  },
}
-- Each Mini UI toggle sits immediately below the feature it serves
-- as its always-visible section child, before the next feature; its
-- own fine tuning (Tamanho/Formato) collapses inside it via
-- parentKey. There is no separate Mini UI page.
do
  for _, section in ipairs(definition.pages[1].sections) do
    local components = {}
    for _, component in ipairs(section.components) do
      components[#components + 1] = component
      for index, mini in ipairs(miniBalls) do
        if (mini.key and component.key == mini.key) or component.title == mini.title then
          for offset = 0, 2 do
            components[#components + 1] = miniControls[(index - 1) * 3 + offset + 1]
          end
        end
      end
    end
    section.components = components
  end
end
local translations = {
  ["en-US"] = {
    ["Combate"] = "Combat",
    ["Ataque e mira"] = "Attack and aim",
    ["Sobrevivência e controle"] = "Survival and control",
    ["Mostra o botão flutuante desta função."] = "Show the floating button for this feature.",
    ["Ataque automático"] = "Auto attack",
    ["Crítico automático"] = "Auto critical",
    ["Prepara o pulo para tentar crítico no próximo ataque, sem atrasar o ataque."] = "Prepare the jump to attempt a critical on the next attack, without delaying the attack.",
    ["ATAQUE"] = "ATTACK",
    ["CRÍTICO"] = "CRITICAL",
    ["MIRA"] = "AIM",
    ["Trava de mira"] = "Aim lock",
    ["Cura de emergência"] = "Emergency healing",
    ["CURA"] = "HEAL",
    ["Mini UI Cura de emergência"] = "Emergency healing Mini UI",
    ["Usa a Golden Head quando dois golpes podem te matar, e volta ao item anterior."] = "Use the Golden Head when two hits could kill you, then return to the previous item.",
    ["Mini UI Crítico automático"] = "Auto critical Mini UI",
    ["Mini UI Trava de mira"] = "Aim lock Mini UI",
    ["Mira rápido em quem está no alcance, priorizando quem está à frente."] = "Quickly aim at whoever is in range, prioritizing whoever is in front.",
    ["Encerrar PvP"] = "Stop PvP",
    ["ENCERRAR\nPVP"] = "STOP\nPVP",
    ["Botões flutuantes"] = "Floating buttons",
    ["Mini UI Ataque automático"] = "Auto attack Mini UI",
    ["Mini UI Encerrar PvP"] = "Stop PvP Mini UI",
    ["Tamanho"] = "Size",
    ["Formato quadrado"] = "Square shape",
    ["Ataca sem parar o alvo na mira, dentro do alcance real."] = "Attack the aimed target nonstop, within actual reach.",
    ["Desliga ataque, crítico, mira e cura automáticos."] = "Turn off auto attack, critical, aim lock and healing.",
  },
}

declaration.pages = definition.pages
declaration.minis = definition.minis
declaration.translations = translations
declaration.defaults = config.defaults
declaration.defaults.PERAutoAttack = false
declaration.defaults.PERAutoCrit = false
declaration.defaults.PERAimLock = false
declaration.defaults.PERAutoHeal = false
declaration.keys = {}
for key, kind in pairs(config.schema) do
  if declaration.defaults[key] == nil then
    declaration.keys[key] = kind
  end
end
local nativeRef, blockedFrames
function declaration.onLoad(api)
  nativeRef = api.import("games/pvp/upgrade-per-kill/native")
  blockedFrames = nil
  nativeRef.setup(api)
  local attack = api.import("games/pvp/upgrade-per-kill/attack")
  attack.setup(api)
  declaration.resetState = attack.reset
  declaration.controls = { onStopPvP = attack.reset }
  declaration.actions = declaration.controls
end
function declaration.onUnload(api)
  nativeRef, blockedFrames = nil, nil
  api.import("games/pvp/upgrade-per-kill/attack").teardown()
  api.import("games/pvp/upgrade-per-kill/native").teardown()
end
-- Blocked while a target is engaged or an emergency heal is running.
-- Not phase == "combat": that holds with a toggle on and no target.
-- Frozen-status guard: frames only advances while the watcher runs, so
-- the same frames on two blocker polls (~1s apart) means the watcher
-- stopped (or errored) with a stale target/heal latched -- unblock on
-- the second equal reading instead of blocking forever.
function declaration.updateBlocked()
  if not nativeRef then
    return false
  end
  local status = nativeRef.getStatus()
  if status.targetUserId == nil and status.phase ~= "healing" then
    blockedFrames = nil
    return false
  end
  if blockedFrames ~= nil and status.frames == blockedFrames then
    return false
  end
  blockedFrames = status.frames
  return true
end
return declaration
