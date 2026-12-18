-- [[ autofierce ]]
--!optimize 2

-- code
local AutoFierce = {}
local abilityAPI, latencyAPI
local utils
local gameInfo
local geometry
local cooldown
local remote
local autoParry
local autoSpam
local generation = 0
local pending = false
local lastEpisode, errorAt = 0, -math.huge
local function enabled() return utils and utils.isActive() and utils.getConfigValue("AutoFierce") == true and abilityAPI.areAbilitiesEnabled() end
local function fierceReady()
  local ability = abilityAPI.getFierceDeflectAbility()
  if
    type(ability) ~= "table"
    or type(ability.ActivateAndBlock) ~= "function"
    or type(ability.Cooldown) ~= "number"
    or ability.Cooldown ~= ability.Cooldown
    or math.abs(ability.Cooldown) == math.huge
    or ability.Cooldown > 0
  then
    return false
  end
  if type(ability.IsOwnerAlive) == "function" and not ability:IsOwnerAlive() then
    return false
  end
  return type(ability.IsAvailable) ~= "function" or ability:IsAvailable(false)
end
local function eligible()
  if not enabled() or not fierceReady() then
    return nil
  end
  -- Recovery is independent of trajectory. Avoid all snapshot and timing
  -- work unless a confirmed miss actually requires a rescue.
  local recovery = cooldown.getDeflectRecoveryState()
  if not recovery or not recovery.needsFierce then
    return nil
  end
  local now = os.clock()
  local value = gameInfo.getDefenseSnapshot(now)
  local player = utils.getLocalPlayer()
  local character = player and player.Character
  local root = character and character:FindFirstChild("HumanoidRootPart")
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  if
    not value
    or value.mode == "training"
    or not player
    or value.targetId ~= player.UserId
    or not root
    or not root.Parent
    or not humanoid
    or humanoid.Health <= 0
  then
    return nil
  end
  local t = geometry.getParryTiming(value, root.Position, {
    profile = "autoParry",
    factor = 0.3,
    ping = latencyAPI.getAveragePing(),
    frameLead = 1 / 60,
    rootVelocity = root.AssemblyLinearVelocity,
  })
  if not t or not t.ready or (not t.approaching and t.timeToKill ~= 0) then
    return nil
  end
  local observedCooldown = recovery.cooldown
  if not observedCooldown or observedCooldown.source ~= "local" or observedCooldown.blocking ~= true or observedCooldown.miss ~= true then
    return nil
  end
  local episode = observedCooldown.episode
  if type(episode) ~= "number" or episode <= lastEpisode then
    return nil
  end
  local pressAt, accepted = observedCooldown.pressAt, abilityAPI.getLastAcceptedDeflectAt()
  if type(pressAt) ~= "number" or type(accepted) ~= "number" or math.abs(accepted - pressAt) > 0.01 then
    return nil
  end
  return value, episode, pressAt, observedCooldown.confirmationVersion
end
local function update()
  if pending then
    return
  end
  local value, episode, pressAt, confirmation = eligible()
  if not value then
    return
  end
  local owner, token = generation, nil
  local boundParry = autoParry
  pending = true
  local ok, sent = pcall(remote.fireFierce, function()
    if owner ~= generation then
      return false
    end
    local current, currentEpisode, currentPress, currentConfirmation = eligible()
    if not current or current.ball ~= value.ball or currentEpisode ~= episode or currentPress ~= pressAt or currentConfirmation ~= confirmation then
      return false
    end
    if not token then
      token = boundParry.beginFierce()
      autoSpam.stopSpam("fierce_rescue")
    end
    return true
  end)
  if owner ~= generation then
    return
  end
  pending = false
  if ok and sent == true then
    lastEpisode = episode
  else
    boundParry.cancelFierce(token)
  end
  if not ok and os.clock() - errorAt >= 1 then
    errorAt = os.clock()
    utils.recordError("AutoFierce", tostring(sent))
  end
end
local function safeUpdate()
  local ok, detail = pcall(update)
  if not ok and utils and os.clock() - errorAt >= 1 then
    errorAt = os.clock()
    utils.recordError("AutoFierce", tostring(detail))
  end
end
function AutoFierce.setup(deps)
  if type(deps) ~= "table" then
    return false, "dependências ausentes"
  end
  for _, name in ipairs({ "Utils", "GameInfo", "DeflectGeometry", "Cooldown", "Remote", "AutoParry", "AutoSpam" }) do
    if type(deps[name]) ~= "table" then
      return false, "dependência ausente: " .. name
    end
  end
  AutoFierce.teardown()

  abilityAPI, latencyAPI = deps.Abilities, deps.Latency
  utils, gameInfo, geometry, cooldown, remote, autoParry, autoSpam =
    deps.Utils, deps.GameInfo, deps.DeflectGeometry, deps.Cooldown, deps.Remote, deps.AutoParry, deps.AutoSpam
  return true
end
function AutoFierce.onBallSync()
  safeUpdate()
  return true
end
function AutoFierce.teardown()
  generation += 1
  pending, lastEpisode, errorAt = false, 0, -math.huge
  utils, gameInfo, geometry, cooldown, remote, autoParry, autoSpam = nil, nil, nil, nil, nil, nil, nil
  abilityAPI, latencyAPI = nil, nil
end
AutoFierce.__contract = {
  requires = {
    Latency = "networklatency",
    Abilities = "abilities",
    Utils = "utils",
    GameInfo = "gameinfo",
    DeflectGeometry = "deflectgeometry",
    Cooldown = "cooldown",
    Remote = "remote",
    AutoParry = "autoparry",
    AutoSpam = "autospam",
  },
  requiresMethods = {
    Latency = { "getAveragePing" },
    Abilities = { "areAbilitiesEnabled", "getLastAcceptedDeflectAt", "getFierceDeflectAbility" },
    Utils = { "isActive", "getConfigValue", "getLocalPlayer", "recordError" },
    GameInfo = { "getDefenseSnapshot" },
    DeflectGeometry = { "getParryTiming" },
    Cooldown = { "getDeflectRecoveryState", "observeDeflect" },
    Remote = { "fireFierce" },
    AutoParry = { "beginFierce", "cancelFierce" },
    AutoSpam = { "stopSpam" },
  },
  provides = { "setup", "teardown", "onBallSync" },
}

return AutoFierce
