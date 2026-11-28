-- [[ mcpshield ]]
--!optimize 2
local Shield = {}
local native, geometry, utils
local pending, retryAt = nil, 0
Shield.__config = { schema = { MCShieldBreak = "boolean" }, defaults = { MCShieldBreak = true } }
function Shield.setup(deps)
  native, geometry, utils = deps.Native, deps.Geometry, deps.Utils
  return true
end
function Shield.reset()
  pending, retryAt = nil, 0
end
function Shield.busy() return pending ~= nil end
function Shield.attackAt() return pending and pending.at end
function Shield.canFollow(snap, value, interval)
  return pending ~= nil
    and pending.character == snap.character
    and value ~= nil
    and pending.target.character == value.character
    and snap.now - pending.at >= math.max(1 / 15, interval)
    and snap.now - pending.at <= 0.4
end
function Shield.needed(snap, value)
  if utils.getConfigValue("MCShieldBreak") ~= true or not value or not geometry.blocking(value.character) then
    return false
  end
  local offset = (snap.root.Position - value.root.Position) * Vector3.new(1, 0, 1)
  local facing = value.root.CFrame.LookVector * Vector3.new(1, 0, 1)
  return offset.Magnitude > 0.001 and offset:Dot(facing) > 0
end
function Shield.prepare(snap, value, weapon)
  if pending and (pending.character ~= snap.character or not value or value.character ~= pending.target.character) then
    Shield.reset()
  end
  if pending then
    -- Queue the return weapon immediately; confirmation must not add an equipment round trip.
    native.equip(snap, weapon or pending.weapon)
    if not Shield.needed(snap, value) then
      native.equip(snap, weapon or pending.weapon)
      pending = nil
      return false
    end
    if snap.now - pending.at > 0.65 then
      native.equip(snap, weapon or pending.weapon)
      pending, retryAt = nil, snap.now + 0.5
      return false
    end
    return true
  end
  if not Shield.needed(snap, value) or snap.now < retryAt then
    return false
  end
  local axe = native.find(snap, "axe", true)
  if not axe or not geometry.direction(snap, value, axe) then
    return false
  end
  if not native.equip(snap, axe) then
    return false
  end
  local direction = geometry.direction(snap, value, axe)
  if not direction or not geometry.hit(snap, value, axe, native.realAim(snap)) then
    return true
  end
  -- Confirmation comes from ShieldRules/ShieldDisabledUntil, never from the swing alone.
  if native.attack(snap, value, native.realAim(snap), 1 / 15) then
    pending = { character = snap.character, target = value, weapon = weapon, at = snap.now }
  end
  return true
end
Shield.__contract = {
  provides = { "setup", "reset", "busy", "needed", "prepare", "attackAt", "canFollow" },
  requires = { Native = "mcpnative", Geometry = "mcpgeometry", Utils = "utils" },
  requiresMethods = {
    Native = { "equip", "find", "attack", "realAim" },
    Geometry = { "blocking", "direction", "hit" },
    Utils = { "getConfigValue" },
  },
}
return Shield
