-- [[ shared native protection state; consumers choose their own gates ]]
--!optimize 2
local Guard = {}
local native, abilities, utils, ids, scope, boundScope, endpoints
local active, hooked = {}, {}
local registry, rootScope, cachedRoot, hookScope
local rootChildren = {}
local PROTECTION_IDS = { 4, 19, 25 }
local boundAt, character = 0, nil
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < math.huge end
local function update(id, event, remaining)
  if id ~= 4 and id ~= 19 and id ~= 25 then
    return
  end
  if event == ids.COOLDOWN_EVENT and finite(remaining) then
    if remaining <= 0 then
      active[id] = nil
    elseif id ~= 4 or not (active[id] and active[id].confirmed) then
      active[id] = { untilAt = os.clock() + (id == 19 and 5 or id == 25 and 0.85 or 0.25) }
    end
  elseif event == 1.853637948345756e76 then
    active[id] = nil
  end
end
local function bind()
  local now, player = os.clock(), utils.getLocalPlayer()
  if character ~= player.Character then
    if hookScope then
      hookScope.destroy()
    end
    hookScope = scope.child()
    table.clear(hooked)
    active, boundAt = {}, 0
    character = player.Character
  end
  if now < boundAt then
    return
  end
  boundAt = now + 0.2
  local nextEndpoints = {
    native.getRemote("generated", ids.COOLDOWN_REMOTE),
    native.getRemote("generated", 5.2881199306010444e76),
    native.getRemote("generated", 3.5970522122095045e76),
  }
  if not endpoints or endpoints[1] ~= nextEndpoints[1] or endpoints[2] ~= nextEndpoints[2] or endpoints[3] ~= nextEndpoints[3] then
    if boundScope then
      boundScope.destroy()
    end
    boundScope, endpoints = scope.child(), nextEndpoints
    if endpoints[1] then
      boundScope.connect(endpoints[1].OnClientEvent, update)
    end
    if endpoints[2] then
      boundScope.connect(endpoints[2].OnClientEvent, function(owner)
        if owner == player.UserId then
          active[4] = { untilAt = os.clock() + 15, confirmed = true }
        end
      end)
    end
    if endpoints[3] then
      boundScope.connect(endpoints[3].OnClientEvent, function(owner)
        if owner == player.UserId then
          active[4] = nil
        end
      end)
    end
  end
  if not hookScope then
    hookScope = scope.child()
  end
  local list = abilities.getAbilityList()
  for _, id in ipairs(PROTECTION_IDS) do
    local object = list and list[id]
    local method = id == 4 and "ClientImmunity" or "ActivateAndBlock"
    if object and not hooked[object] and type(object[method]) == "function" then
      local original = object[method]
      local wrapper = function(self, ...)
        if self:IsOwnerAlive() and self:IsAvailable(false) then
          local ping = player:GetNetworkPing()
          active[id] = { untilAt = os.clock() + math.max(0, ping) * 2 + 0.285 }
        end
        return original(self, ...)
      end
      object[method], hooked[object] = wrapper, true
      hookScope.add(function()
        if object[method] == wrapper then
          object[method] = original
        end
      end)
    end
  end
end
local function immunityRoot(player)
  local _, _, _, root = registry.getParts(player.UserId)
  if root ~= cachedRoot then
    if rootScope then
      rootScope.destroy()
    end
    cachedRoot, rootChildren = root, root and root:GetChildren() or {}
    rootScope = scope.child()
    if root then
      rootScope.connect(root.ChildAdded, function(child) rootChildren[#rootChildren + 1] = child end)
      rootScope.connect(root.ChildRemoved, function(child)
        local index = table.find(rootChildren, child)
        if index then
          table.remove(rootChildren, index)
        end
      end)
    end
  end
  return rootChildren
end
function Guard.getState()
  bind()
  local player, now = utils.getLocalPlayer(), os.clock()
  local source = native.load("Core", "GameData", "GameData")
  local automatic = source and type(source.GetFallback) == "function" and source:GetFallback(player, "AutoParry", false) or player:GetAttribute("AutoParry")
  local result = { blocked = automatic == true, reason = automatic == true and "native_auto_parry" or nil }
  for id, value in pairs(active) do
    if now >= value.untilAt then
      active[id] = nil
    else
      result.blocked, result.reason = true, result.reason or tostring(id)
    end
  end
  for _, node in ipairs(immunityRoot(player)) do
    if node:GetAttribute("ImmunityVFX") == true and not node:GetAttribute("FadingOut") then
      result.blocked, result.reason = true, "immunity"
      break
    end
  end
  return result
end
function Guard.teardown()
  if scope then
    scope.destroy()
  end
  native, abilities, utils, ids, scope, boundScope, endpoints, character = nil, nil, nil, nil, nil, nil, nil, nil
  active, hooked, boundAt = {}, {}, 0
  registry, rootScope, cachedRoot, hookScope, rootChildren = nil, nil, nil, nil, {}
end
function Guard.setup(deps)
  Guard.teardown()
  native, abilities, utils, ids = deps.Native, deps.Abilities, deps.Utils, deps.Rules.constants.ids
  registry = deps.PlayerRegistry
  scope = deps.Lifetime.scope()
  return true
end
Guard.__contract = {
  provides = { "setup", "teardown", "getState" },
  requires = { PlayerRegistry = "playerregistry", Native = "nativeapi", Abilities = "abilities", Utils = "utils", Rules = "rules", Lifetime = "lifetime" },
  requiresMethods = {
    PlayerRegistry = { "getParts" },
    Native = { "getRemote", "load" },
    Abilities = { "getAbilityList" },
    Utils = { "getLocalPlayer" },
    Lifetime = { "scope" },
  },
  requiresData = { Rules = { "constants" } },
  access = { default = "internal.read", methods = { getState = "game.write" } },
}
return Guard
