-- [[ movement: dash actions ]]
--!optimize 2

-- module
local Movement = {}
local abilityAPI
local utils
local remote

-- configuration
local CONFIG = {
  UP_DIRECTION = Vector3.new(0, 1, 0),
  MIN_DIRECTION_MAGNITUDE = 0.001,
}

-- dash-actions
local function performDash(direction, upward)
  if not utils or not abilityAPI or not remote or not utils.isActive() then
    return false, "Hub inativo"
  end
  if not abilityAPI.areAbilitiesEnabled() then
    return false, upward and "Habilidades indisponíveis nesta partida" or "Habilidades indisponíveis"
  end
  if not upward then
    if typeof(direction) ~= "Vector3" then
      return false, "Direção indisponível"
    end
    local magnitude = direction.Magnitude
    if magnitude ~= magnitude or magnitude == math.huge or magnitude <= CONFIG.MIN_DIRECTION_MAGNITUDE then
      return false, "Direção indisponível"
    end
  end
  local ability = abilityAPI.getDashAbility()
  if not ability then
    return false, upward and "Dash não está equipada ou ainda não carregou" or "Dash indisponível"
  end
  if ability.Dashing then
    return false, upward and "Dash já está em andamento" or "Dash indisponível"
  end
  local moveDir = ability.MoveDir
  local vectorValue = typeof(moveDir) == "Instance" and moveDir:IsA("Vector3Value")
  if not upward and not vectorValue and typeof(moveDir) ~= "Vector3" then
    return false, "Direção do dash indisponível"
  end
  local ok, err = remote.fireDash()
  if not ok then
    return false, tostring(err)
  end
  if not ability.Dashing then
    return false, "Dash indisponível ou em cooldown"
  end
  local targetDirection = upward and CONFIG.UP_DIRECTION or direction.Unit
  if vectorValue then
    moveDir.Value = targetDirection
  else
    ability.MoveDir = targetDirection
  end
  return true
end

-- public-api
function Movement.upDash() return performDash(CONFIG.UP_DIRECTION, true) end
function Movement.dashToward(direction) return performDash(direction, false) end

-- lifecycle
function Movement.setup(deps)
  if type(deps) ~= "table" or type(deps.Utils) ~= "table" or type(deps.Abilities) ~= "table" or type(deps.Remote) ~= "table" then
    return false, "dependências ausentes: Utils, Abilities ou Remote"
  end
  Movement.teardown()

  abilityAPI = deps.Abilities
  utils, remote = deps.Utils, deps.Remote
  return true
end
function Movement.teardown()
  utils, remote = nil, nil
  abilityAPI = nil
end

-- contract
Movement.__contract = {
  requires = {
    Abilities = "abilities",
    Utils = "utils",

    Remote = "remote",
  },
  requiresMethods = {
    Abilities = { "areAbilitiesEnabled", "getDashAbility" },
    Utils = { "isActive" },

    Remote = { "fireDash" },
  },
  provides = { "setup", "upDash", "dashToward", "teardown" },
}

return Movement
