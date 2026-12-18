-- [[ Abilities ]]
--!optimize 2

local Abilities = {}
local native, utils, registry, world, constants
local admitted = setmetatable({}, { __mode = "k" })
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
local function child(parent, name) return parent and parent:FindFirstChild(name) end
local function storage() return utils and utils.getReplicatedStorage() end
local function getAbilities()
  local value = native.load("Abilities", "ClientAbilities")
  return value and type(value.Abilities) == "table" and value.Abilities or nil
end
function Abilities.getAbilityList() return getAbilities() end
local function getAbility(index, method)
  local list = getAbilities()
  local ability = list and list[index]
  if ability == nil then
    return nil
  end
  if type(ability) == "table" and ability[method] == nil then
    return nil
  end
  if type(ability) ~= "table" or type(ability[method]) ~= "function" then
    error(("API externa ausente: ClientAbilities[%d].%s"):format(index, method), 2)
  end
  return ability
end
function Abilities.areAbilitiesEnabled() return world:GetAttribute("CurGamemode") ~= constants.match.ZERO_ABILITIES end
function Abilities.getNativeButtonAnimations()
  local value = native.load("UI", "ButtonAnimations")
  local animations = value and value.ButtonAnimations
  if type(animations) == "table" and type(animations.Bind) == "function" and type(animations.Unbind) == "function" then
    return animations
  end
  return nil
end
function Abilities.getAbilityAvailability(name)
  local ids = { dark = constants.ids.DARK, dash = constants.ids.DASH, fierce = constants.ids.FIERCE }
  local labels = { dark = "Dark Seal", dash = "Dash", fierce = "Fierce Deflect" }
  local id = ids[name]
  if not id then
    return false, "Habilidade desconhecida."
  end
  if not Abilities.areAbilitiesEnabled() then
    return false, "Esta partida está no modo sem habilidades."
  end
  local equipped = getAbilities()
  if not equipped or not equipped[id] then
    return false, "Você precisa equipar " .. labels[name] .. " para usar esta opção."
  end
  return true
end
function Abilities.observeAbilityMode(callback)
  return world:GetAttributeChangedSignal("CurGamemode"):Connect(function() callback(Abilities.areAbilitiesEnabled()) end)
end
function Abilities.getParrySignal()
  local source = native.load("BallReplicator", "BallFeel")
  return source and source.Hit or nil
end
function Abilities.getLastAcceptedDeflectAt()
  local ability = Abilities.getDeflectAbility()
  local stamp = ability and ability.LastDeflectCallAt
  if not finite(stamp) or stamp < 0 then
    return nil
  end
  if type(ability.ClickInstances) ~= "table" then
    return stamp
  end
  local latest = ability.ClickInstances[#ability.ClickInstances]
  local record = admitted[ability]
  if latest and (not record or record.click ~= latest) then
    local now, remaining = os.clock(), latest.Time
    local acceptedAt = finite(remaining) and now - math.max(0, 1 - remaining) or stamp
    record = { click = latest, at = math.abs(stamp - acceptedAt) <= 0.03 and stamp or acceptedAt }
    admitted[ability] = record
  end
  return record and record.at
end
function Abilities.getDeflectAbility() return getAbility(constants.ids.DEFLECT, "Deflect") end
local function rawDeflectRange(player)
  if not player then
    return nil
  end
  local range = player:GetAttribute("DeflectRange")
  return finite(range) and math.clamp(range, constants.defense.RANGE_BASE, constants.defense.RANGE_MAX) or constants.defense.RANGE_BASE
end
function Abilities.getPlayerRawDeflectRange(id) return rawDeflectRange(registry.getParts(id)) end
function Abilities.getPlayerDeflectRange(id)
  local player = registry.getParts(id)
  local range = rawDeflectRange(player)
  if not range then
    return nil
  end
  if range <= constants.defense.RANGE_BASE then
    return range
  end
  local deflectSource = native.load("Abilities", "DeflectAbility")
  if deflectSource and type(deflectSource.IsCloseRally) == "function" then
    local ok, close = pcall(deflectSource.IsCloseRally, player, range)
    if ok then
      return close and constants.defense.RANGE_BASE or range
    end
  end
  local source = native.getDefenseSource()
  if source and type(source.IsInClash) == "function" and source:IsInClash(player) then
    local by, target = world:GetAttribute("LastParryBy"), world:GetAttribute("LastParryTarget")
    local partner = by == id and target or by
    local _, _, _, own = registry.getParts(id)
    local _, _, _, other = registry.getParts(partner)
    local kill = type(source.GetKillDistance) == "function" and source:GetKillDistance() or constants.defense.KILL_RADIUS
    if own and other and (own.Position - other.Position).Magnitude <= math.max(20, range + kill + 4) then
      return constants.defense.RANGE_BASE
    end
  end
  return range
end
function Abilities.getDeflectCallStamp(ability)
  ability = ability or Abilities.getDeflectAbility()
  if not ability then
    return nil
  end
  local called, pressed = ability.LastDeflectCallAt, ability.LastPressClock
  if not finite(called) or called < 0 then
    called = nil
  end
  if not finite(pressed) or pressed < 0 then
    pressed = nil
  end
  return called and pressed and math.max(called, pressed) or called or pressed
end
function Abilities.getLastDeflectPressAt()
  local ability = Abilities.getDeflectAbility()
  if not ability then
    return nil
  end
  local pressedAt = Abilities.getDeflectCallStamp(ability)
  if finite(pressedAt) and pressedAt > 0 then
    return pressedAt
  end
  local latest
  if type(ability.ClickInstances) == "table" then
    for _, click in ipairs(ability.ClickInstances) do
      local remaining = type(click) == "table" and click.Time
      if finite(remaining) and remaining > 0 and remaining <= 1 then
        latest = latest and math.max(latest, remaining) or remaining
      end
    end
  end
  return latest and (os.clock() - (1 - latest)) or 0
end
function Abilities.getMinimumSpamInterval() return constants.parry.MIN_INTERVAL end
function Abilities.getAutoSpamDelay()
  local ability = Abilities.getDeflectAbility()
  if not ability then
    return nil
  end
  local time = os.clock()
  local last = ability.LastDeflectCallAt or ability.LastPressClock
  local delay = finite(last) and math.max(0, constants.parry.MIN_INTERVAL - (time - last)) or 0
  local limit = world:GetAttribute("CPS_LIMIT")
  if not finite(limit) then
    limit = constants.parry.CPS_LIMIT
  end
  limit = math.floor(limit)
  if limit <= 0 then
    return nil
  end
  local clicks = ability.ClickInstances
  if type(clicks) ~= "table" then
    return nil
  end
  if #clicks >= limit then
    local remaining
    for _, click in ipairs(clicks) do
      if type(click) == "table" and finite(click.Time) then
        remaining = remaining and math.min(remaining, click.Time) or click.Time
      end
    end
    if not remaining then
      return nil
    end
    delay = math.max(delay, remaining > 0 and remaining or 1 / 240)
  end
  return delay
end
function Abilities.getDashAbility() return getAbility(constants.ids.DASH, "Dash") end
function Abilities.getDeflectAnimationCatalog()
  local animations = child(child(storage(), "Animations"), "Deflect")
  local catalog = {}
  if not animations then
    return catalog
  end
  local phases = { BlockStart = "start", BlockLoop = "loop", Parry = "parry" }
  for _, animation in ipairs(animations:GetDescendants()) do
    local phase = phases[animation.Name]
    if phase and animation:IsA("Animation") then
      local id = animation.AnimationId:match("[?&]id=(%d+)") or animation.AnimationId:match("%d+")
      if id and (not catalog[id] or phase == "start") then
        catalog[id] = phase
      end
    end
  end
  return catalog
end
function Abilities.getDeflectAttemptAnimationIds()
  local ids = {}
  for id, phase in pairs(Abilities.getDeflectAnimationCatalog()) do
    if phase ~= "parry" then
      ids[id] = true
    end
  end
  return ids
end
function Abilities.getFierceDeflectAbility() return getAbility(constants.ids.FIERCE, "ActivateAndBlock") end
function Abilities.getDarkSealAbility() return getAbility(constants.ids.DARK, "SendEvent") end
function Abilities.teardown()
  table.clear(admitted)
  native, utils, registry, world, constants = nil, nil, nil, nil, nil
end
function Abilities.setup(deps)
  Abilities.teardown()
  native, utils, registry, constants = deps.Native, deps.Utils, deps.PlayerRegistry, deps.Rules.constants
  world = utils.getWorkspace()
  return true
end

Abilities.__contract = {
  provides = {
    "setup",
    "teardown",
    "getAbilityList",
    "areAbilitiesEnabled",
    "getNativeButtonAnimations",
    "getAbilityAvailability",
    "observeAbilityMode",
    "getParrySignal",
    "getLastAcceptedDeflectAt",
    "getDeflectAbility",
    "getPlayerDeflectRange",
    "getPlayerRawDeflectRange",
    "getDeflectCallStamp",
    "getLastDeflectPressAt",
    "getMinimumSpamInterval",
    "getAutoSpamDelay",
    "getDashAbility",
    "getDeflectAnimationCatalog",
    "getDeflectAttemptAnimationIds",
    "getFierceDeflectAbility",
    "getDarkSealAbility",
  },
  requires = { Native = "nativeapi", Utils = "utils", PlayerRegistry = "playerregistry", Rules = "rules" },
  requiresMethods = { Native = { "load", "getDefenseSource" }, Utils = { "getWorkspace", "getReplicatedStorage" }, PlayerRegistry = { "getParts" } },
  requiresData = { Rules = { "constants" } },
  access = {
    references = { "getAbilityList", "getDeflectAbility", "getDashAbility", "getFierceDeflectAbility", "getDarkSealAbility", "getNativeButtonAnimations" },
  },
}

return Abilities
