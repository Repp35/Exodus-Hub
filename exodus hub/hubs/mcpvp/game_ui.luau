-- [[ gameui ]]
--!optimize 2
local GameUI = {}
GameUI.__config = { schema = {}, defaults = {}, legacy = {} }
local schema, defaults = GameUI.__config.schema, GameUI.__config.defaults
local function fold(list, title, key, parent)
  schema[key], defaults[key] = "boolean", false
  list[#list + 1] = { kind = "toggle", title = title, key = key, parentKey = parent, toast = false }
end
local function toggle(list, title, key, parent) list[#list + 1] = { kind = "toggle", title = title, key = key, parentKey = parent, toast = false } end
local function slider(list, title, key, low, high, step, unit, parent)
  list[#list + 1] = { kind = "slider", title = title, key = key, min = low, max = high, increment = step, valueName = unit, parentKey = parent }
end
local function choice(list, title, key, values, parent)
  local choices = {}
  for _, pair in ipairs(values) do
    choices[#choices + 1] = { value = pair[1], label = pair[2] }
  end
  list[#list + 1] = { kind = "dropdown", title = title, key = key, options = choices, parentKey = parent }
end
local miniBalls = {}
local function mini(list, title, caption, key, action, prefix, parent, read, shown)
  local d = {
    id = prefix,
    prefix = prefix,
    title = title,
    label = caption,
    key = key,
    action = action,
    read = read,
    mobileOnly = true,
    textSize = 13,
    onText = caption,
    offText = caption,
    visibleKey = prefix .. "Visible",
    scaleKey = prefix .. "Scale",
    squareKey = prefix .. "Square",
    xKey = prefix .. "X",
    yKey = prefix .. "Y",
  }
  if action then
    d.onText, d.offText, d.offColor = caption, caption, "accent"
  end
  miniBalls[#miniBalls + 1] = d
  schema[d.visibleKey], defaults[d.visibleKey] = "boolean", shown == true
  schema[d.scaleKey], defaults[d.scaleKey] = "miniScale", 1
  schema[d.squareKey], defaults[d.squareKey] = "boolean", false
  schema[d.xKey], schema[d.yKey] = "position", "position"
  toggle(list, title, d.visibleKey, parent)
  slider(list, "Tamanho", d.scaleKey, 0.5, 2, 0.05, "x", d.visibleKey)
  toggle(list, "Formato quadrado", d.squareKey, d.visibleKey)
end
local sword = {}
toggle(sword, "Ataque automático", "MCAutoSword")
toggle(sword, "Crítico automático", "MCAutoCrit")
choice(sword, "Mira", "MCSwordAimMode", { { "none", "Sem ajuda" }, { "assist", "Assistida" }, { "lock", "Travada" } })
toggle(sword, "Perseguir com pearl", "MCAutoPearl")
fold(sword, "Ajustes avançados", "MCSwordAdvanced")
slider(sword, "Força da mira", "MCSwordAimStrength", 0.2, 2, 0.1, "x", "MCSwordAdvanced")
slider(sword, "Distância para acompanhar", "MCSwordFocus", 3, 12, 0.5, "blocos", "MCSwordAdvanced")
slider(sword, "Alcance da assistência", "MCSwordAssistRange", 3, 12, 0.5, "blocos", "MCSwordAdvanced")
slider(sword, "Tempo para esquecer oponente", "MCSwordForget", 0.5, 5, 0.25, "s", "MCSwordAdvanced")
fold(sword, "Botões flutuantes", "MCSwordButtons")
mini(sword, "Ataque", "ATAQUE", "MCAutoSword", nil, "MCSwordBall", "MCSwordButtons")
mini(sword, "Crítico", "CRÍTICO", "MCAutoCrit", nil, "MCCritBall", "MCSwordButtons")
mini(sword, "Mira", "MIRA", nil, "onCycleSwordAim", "MCAimBall", "MCSwordButtons")
mini(sword, "Perseguir com pearl", "PEARL", "MCAutoPearl", nil, "MCPearlBall", "MCSwordButtons")
local mace = {}
toggle(mace, "Auto Mace de Density", "MCAutoMace")
for _, entry in ipairs({
  { "Vento", "onMaceWind", "MCMaceWindKey" },
  { "Foguete", "onMaceRocket", "MCMaceRocketKey" },
  { "Pearl + vento", "onMacePearl", "MCMacePearlKey" },
}) do
  schema[entry[3]], defaults[entry[3]] = "keyCode", Enum.KeyCode.Unknown
  mace[#mace + 1] = { kind = "button", title = entry[1], action = entry[2], shortcutKey = entry[3], silentShortcut = true }
end
toggle(mace, "Continuar após acertar", "MCMaceContinue")
slider(mace, "Velocidade do combo", "MCMaceTempo", 0.5, 2, 0.1, "x")
toggle(mace, "Usar lança", "MCMaceLance")
toggle(mace, "Usar elytra", "MCMaceElytra")
choice(mace, "Mira na aproximação", "MCMaceAimMode", { { "assist", "Assistida" }, { "auto", "Automática" } })
fold(mace, "Ajustes avançados", "MCMaceAdvanced")
fold(mace, "Vento e lança", "MCMaceWindSettings", "MCMaceAdvanced")
toggle(mace, "Pular junto com o vento", "MCMaceWindJump", "MCMaceWindSettings")
slider(mace, "Máximo de impulsos da lança", "MCMaceLunges", 1, 2, 1, "", "MCMaceWindSettings")
fold(mace, "Foguete", "MCMaceRocketSettings", "MCMaceAdvanced")
choice(mace, "Direção inicial", "MCMaceLaunchAim", { { "view", "Minha mira" }, { "target", "Oponente" } }, "MCMaceRocketSettings")
slider(mace, "Inclinação da subida", "MCMaceClimbPitch", 20, 85, 5, "°", "MCMaceRocketSettings")
toggle(mace, "Foguete na aproximação", "MCMaceApproachRocket", "MCMaceRocketSettings")
fold(mace, "Pearl + vento", "MCMacePearlSettings", "MCMaceAdvanced")
toggle(mace, "Vento inicial nos pés", "MCMacePearlWind", "MCMacePearlSettings")
slider(mace, "Altura para lançar pearl", "MCMacePearlHeight", 0, 16, 0.5, "blocos", "MCMacePearlSettings")
slider(mace, "Atraso do vento após a pearl", "MCMacePearlDelay", 0.05, 1.5, 0.05, "s", "MCMacePearlSettings")
fold(mace, "Escolha do alvo", "MCMaceTargetSettings", "MCMaceAdvanced")
toggle(mace, "Priorizar oponente recente", "MCMaceRecent", "MCMaceTargetSettings")
slider(mace, "Lembrar oponente por", "MCMaceMemory", 0.5, 5, 0.25, "s", "MCMaceTargetSettings")
toggle(mace, "Trocar ao mirar em outro jogador", "MCMaceRetarget", "MCMaceTargetSettings")
slider(mace, "Tempo mirando em outro jogador", "MCMaceSwitchDelay", 0.3, 3, 0.1, "s", "MCMaceTargetSettings")
fold(mace, "Momento do golpe", "MCMaceHitSettings", "MCMaceAdvanced")
slider(mace, "Antecedência do peitoral", "MCMaceSwapLead", 0.05, 0.5, 0.01, "s", "MCMaceHitSettings")
slider(mace, "Margem dentro do alcance", "MCMaceHitMargin", 0, 0.5, 0.05, "blocos", "MCMaceHitSettings")
slider(mace, "Intervalo entre machado e mace", "MCMaceShieldGap", 0.07, 0.3, 0.01, "s", "MCMaceHitSettings")
slider(mace, "Área de seleção na mira", "MCMaceCone", 5, 75, 5, "°", "MCMaceHitSettings")
slider(mace, "Velocidade da mira", "MCMaceAimSpeed", 90, 1800, 90, "°/s", "MCMaceHitSettings")
toggle(mace, "Preferir a cabeça", "MCMaceHead", "MCMaceHitSettings")
toggle(mace, "Mostrar estado do combo", "MCMaceStatus", "MCMaceAdvanced")
fold(mace, "Botões flutuantes", "MCMaceButtons")
mini(mace, "Auto Mace", "AUTO\nMACE", "MCAutoMace", nil, "MCAutoMaceBall", "MCMaceButtons")
mini(mace, "Vento", "VENTO", nil, "onMaceWind", "MCMaceWindBall", "MCMaceButtons", "maceWindActive", true)
mini(mace, "Foguete", "FOGUETE", nil, "onMaceRocket", "MCMaceRocketBall", "MCMaceButtons", "maceRocketActive", true)
mini(mace, "Pearl + vento", "PEARL\nVENTO", nil, "onMacePearl", "MCMacePearlBall", "MCMaceButtons", "macePearlActive", true)
local assistance = {}
toggle(assistance, "Quebrar escudo", "MCShieldBreak")
toggle(assistance, "Totem automático", "MCAutoTotem")
toggle(assistance, "Repor hotbar", "MCAutoRefill")
toggle(assistance, "Poções automáticas", "MCAutoPotion")
toggle(assistance, "Força", "MCAutoStrength", "MCAutoPotion")
toggle(assistance, "Velocidade", "MCAutoSpeed", "MCAutoPotion")
toggle(assistance, "Fuga automática", "MCAutoEscape")
assistance[#assistance + 1] = { kind = "button", title = "Lançar pearl na mira", action = "onThrowPearl" }
assistance[#assistance + 1] = { kind = "button", title = "Parar PvP", action = "onStopPvP" }
fold(assistance, "Botões flutuantes", "MCAssistanceButtons")
mini(assistance, "Quebrar escudo", "ESCUDO", "MCShieldBreak", nil, "MCShieldBall", "MCAssistanceButtons")
mini(assistance, "Poções", "POÇÕES", "MCAutoPotion", nil, "MCStrengthBall", "MCAssistanceButtons")
mini(assistance, "Fuga", "FUGA", "MCAutoEscape", nil, "MCEscapeBall", "MCAssistanceButtons")
mini(assistance, "Totem", "TOTEM", "MCAutoTotem", nil, "MCTotemBall", "MCAssistanceButtons")
mini(assistance, "Reposição", "REPOR", "MCAutoRefill", nil, "MCRefillBall", "MCAssistanceButtons")
mini(assistance, "Lançar pearl", "LANÇAR\nPEARL", nil, "onThrowPearl", "MCThrowPearlBall", "MCAssistanceButtons")
mini(assistance, "Parar PvP", "PARAR\nPVP", nil, "onStopPvP", "MCStopPvPBall", "MCAssistanceButtons")
for _, prefix in ipairs({ "MCAimLockBall", "MCAimAssistBall" }) do
  for _, suffix in ipairs({ "Visible", "Scale", "Square", "X", "Y" }) do
    GameUI.__config.legacy[#GameUI.__config.legacy + 1] = prefix .. suffix
  end
end
GameUI.definition = {
  miniBalls = miniBalls,
  pageOrder = { "mcpvp-sword", "mcpvp-mace", "mcpvp-assistance" },
  pages = {
    { id = "mcpvp-sword", title = "Espada", columns = 1, sections = { { title = "Combate com espada", components = sword } } },
    { id = "mcpvp-mace", title = "Mace", columns = 1, sections = { { title = "Combate aéreo", components = mace } } },
    { id = "mcpvp-assistance", title = "Assistência", columns = 1, sections = { { title = "Apoio ao PvP", components = assistance } } },
  },
}
function GameUI.migrateConfig(data)
  local changed = false
  for _, suffix in ipairs({ "Visible", "Scale", "Square", "X", "Y" }) do
    local old = data["MCAimLockBall" .. suffix]
    if old == nil then
      old = data["MCAimAssistBall" .. suffix]
    end
    if old ~= nil and data["MCAimBall" .. suffix] == nil then
      data["MCAimBall" .. suffix] = old
    end
    for _, prefix in ipairs({ "MCAimLockBall", "MCAimAssistBall" }) do
      if data[prefix .. suffix] ~= nil then
        data[prefix .. suffix], changed = nil, true
      end
    end
  end
  return changed
end
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup", "migrateConfig" }, data = { "definition" }, requires = {} }
return GameUI
