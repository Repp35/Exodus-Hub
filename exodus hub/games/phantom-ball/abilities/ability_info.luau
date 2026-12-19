-- [[ ability_info ]]
--!optimize 2

-- state
local AbilityInfo = {}
local native, utils, world, constants
local admitted = setmetatable({}, { __mode = "k" })

-- lookup
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function child(parent, name)
  return parent and parent:FindFirstChild(name)
end
local function storage()
  return utils and utils.getReplicatedStorage()
end
local function getAbilityInfo()
  local value = native.load("Abilities", "ClientAbilities")
  return value and type(value.AbilityInfo) == "table" and value.AbilityInfo or nil
end
function AbilityInfo.getAbilityList()
  return getAbilityInfo()
end
local function getAbility(index, method)
  local list = getAbilityInfo()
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

-- availability
function AbilityInfo.areAbilitiesEnabled()
  return world:GetAttribute("CurGamemode") ~= constants.match.ZERO_ABILITIES
end
function AbilityInfo.getNativeButtonAnimations()
  local value = native.load("UI", "ButtonAnimations")
  local animations = value and value.ButtonAnimations
  if type(animations) == "table" and type(animations.Bind) == "function" and type(animations.Unbind) == "function" then
    return animations
  end
  return nil
end
function AbilityInfo.getAbilityAvailability(name)
  local ids = { dark = constants.ids.DARK, dash = constants.ids.DASH, fierce = constants.ids.FIERCE }
  local labels = { dark = "Dark Seal", dash = "Dash", fierce = "Fierce Deflect" }
  local id = ids[name]
  if not id then
    return false, "Habilidade desconhecida."
  end
  if not AbilityInfo.areAbilitiesEnabled() then
    return false, "Esta partida está no modo sem habilidades."
  end
  local equipped = getAbilityInfo()
  if not equipped or not equipped[id] then
    return false, "Você precisa equipar " .. labels[name] .. " para usar esta opção."
  end
  return true
end
function AbilityInfo.observeAbilityMode(callback)
  return world:GetAttributeChangedSignal("CurGamemode"):Connect(function()
    callback(AbilityInfo.areAbilitiesEnabled())
  end)
end
function AbilityInfo.getParrySignal()
  local source = native.load("BallReplicator", "BallFeel")
  return source and source.Hit or nil
end

-- deflect
function AbilityInfo.getLastAcceptedDeflectAt()
  local ability = AbilityInfo.getDeflectAbility()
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
function AbilityInfo.getDeflectAbility()
  return getAbility(constants.ids.DEFLECT, "Deflect")
end

-- timing
function AbilityInfo.getDeflectCallStamp(ability)
  ability = ability or AbilityInfo.getDeflectAbility()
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
function AbilityInfo.getLastDeflectPressAt()
  local ability = AbilityInfo.getDeflectAbility()
  if not ability then
    return nil
  end
  local pressedAt = AbilityInfo.getDeflectCallStamp(ability)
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

-- abilities
function AbilityInfo.getDashAbility()
  return getAbility(constants.ids.DASH, "Dash")
end
function AbilityInfo.getDeflectAnimationCatalog()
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
function AbilityInfo.getDeflectAttemptAnimationIds()
  local ids = {}
  for id, phase in pairs(AbilityInfo.getDeflectAnimationCatalog()) do
    if phase ~= "parry" then
      ids[id] = true
    end
  end
  return ids
end
function AbilityInfo.getFierceDeflectAbility()
  return getAbility(constants.ids.FIERCE, "ActivateAndBlock")
end
function AbilityInfo.getDarkSealAbility()
  return getAbility(constants.ids.DARK, "SendEvent")
end

-- lifecycle
function AbilityInfo.teardown()
  table.clear(admitted)
  native, utils, world, constants = nil, nil, nil, nil
end
function AbilityInfo.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  AbilityInfo.teardown()
  native, utils, constants = deps.NativeAccess, deps.Utils, deps.GameRules.constants
  world = utils.getWorkspace()
  return true
end

-- module
return AbilityInfo
