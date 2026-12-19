-- [[ deflect_cooldown ]]
--!optimize 2

-- state
local DeflectCooldown = {}

-- create
function DeflectCooldown.create(player)
  local instance = {}
  function instance.getState()
    return {
      blockEndsAt = player:GetAttribute("BlockCooldownEndsAt") or 0,
      missEndsAt = player:GetAttribute("BlockMissCooldownEndsAt") or 0,
      returnUntil = player:GetAttribute("BlitzReturnUntil") or 0,
      drumArmedUntil = player:GetAttribute("BlitzDrumArmedUntil") or 0,
    }
  end
  return instance
end

-- module
return DeflectCooldown
