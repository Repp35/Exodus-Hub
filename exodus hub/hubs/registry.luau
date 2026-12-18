-- [[ registry ]]
--!strict
--!optimize 2

-- code
export type ModuleEntry = { name: string, path: string, hash: string? }
export type HubProfile = {
  id: string,
  category: string?,
  title: string,
  version: string?,
  developers: { string }?,
  author: string?,
  notification: string?,
  requestedHubId: string?,
  accessReason: string?,
  placeIds: { number }?,
  universeIds: { number }?,
  fingerprint: { all: { any }, any: { any } }?,
  modules: { ModuleEntry }?,
}

export type Identity = { userId: number?, username: string? }
export type AccessRule = {
  mode: string?,
  userIds: { number }?,
  usernames: { string }?,
  blockedUserIds: { number }?,
  blockedUsernames: { string }?,
}
export type AccessPolicy = { version: number?, exodus: AccessRule?, games: { [string]: AccessRule }? }
local function matches(ids: { number }?, names: { string }?, identity: Identity): boolean
  if identity.userId and table.find(ids or {}, identity.userId) then
    return true
  end
  local username = string.lower(identity.username or "")
  for _, name in ipairs(names or {}) do
    if username ~= "" and string.lower(name) == username then
      return true
    end
  end
  return false
end
local function allowed(rule: AccessRule?, identity: Identity): boolean
  if not rule then
    return true
  end
  if matches(rule.blockedUserIds, rule.blockedUsernames, identity) then
    return false
  end
  if rule.mode == nil or rule.mode == "public" then
    return true
  end
  return rule.mode == "allowlist" and matches(rule.userIds, rule.usernames, identity)
end

local function matchesFingerprint(profile: HubProfile, getService: (string) -> any): boolean
  local fingerprint = profile.fingerprint
  if not fingerprint or type(fingerprint.all) ~= "table" or #fingerprint.all < 3 then
    return false
  end
  local function exists(probe: any): boolean
    local ok, result = pcall(function()
      for _, path in ipairs(probe.paths or { probe.path }) do
        local parent = getService(probe.service)
        for index, name in ipairs(path) do
          parent = parent and parent:FindFirstChild(name, index == 1 and probe.recursive == true)
        end
        if parent ~= nil and (not probe.class or parent:IsA(probe.class)) then
          return true
        end
      end
      return false
    end)
    return ok and result == true
  end
  for _, probe in ipairs(fingerprint.all) do
    if not exists(probe) then
      return false
    end
  end
  for _, probe in ipairs(fingerprint.any or {}) do
    if exists(probe) then
      return true
    end
  end
  return #(fingerprint.any or {}) == 0
end

local Registry = {}
function Registry.validateAccess(policy: any): (boolean, string?)
  if policy == nil then
    return true, nil
  end
  if type(policy) ~= "table" or policy.version ~= nil and policy.version ~= 1 then
    return false, "Política de acesso inválida"
  end
  local function validRule(rule: any): boolean
    if rule == nil then
      return true
    end
    if type(rule) ~= "table" then
      return false
    end
    if rule.mode ~= nil and rule.mode ~= "public" and rule.mode ~= "allowlist" and rule.mode ~= "disabled" then
      return false
    end
    for field in pairs(rule) do
      if field ~= "mode" and field ~= "userIds" and field ~= "usernames" and field ~= "blockedUserIds" and field ~= "blockedUsernames" then
        return false
      end
    end
    for _, field in ipairs({ "userIds", "usernames", "blockedUserIds", "blockedUsernames" }) do
      local values = rule[field]
      if values ~= nil then
        if type(values) ~= "table" then
          return false
        end
        local count = 0
        for index, value in pairs(values) do
          if type(index) ~= "number" or index % 1 ~= 0 or index < 1 then
            return false
          end
          count += 1
          if field == "userIds" or field == "blockedUserIds" then
            if type(value) ~= "number" or value <= 0 or value % 1 ~= 0 or value == math.huge then
              return false
            end
          elseif type(value) ~= "string" or not value:match("%S") then
            return false
          end
        end
        if count ~= #values then
          return false
        end
      end
    end
    return true
  end
  for field in pairs(policy) do
    if field ~= "version" and field ~= "exodus" and field ~= "games" then
      return false, "Campo de acesso desconhecido"
    end
  end
  if not validRule(policy.exodus) then
    return false, "Regra do Exodus inválida"
  end
  if policy.games ~= nil then
    if type(policy.games) ~= "table" then
      return false, "Regras dos jogos inválidas"
    end
    for id, rule in pairs(policy.games) do
      if type(id) ~= "string" or not id:match("^[%w%-]+$") or not validRule(rule) then
        return false, "Regra de jogo inválida"
      end
    end
  end
  return true, nil
end
function Registry.select(profiles: { HubProfile }, placeId: number, universeId: number?, getService: ((string) -> any)?): HubProfile
  for _, profile in ipairs(profiles) do
    if table.find(profile.placeIds or {}, placeId) then
      return table.clone(profile)
    end
  end
  for _, profile in ipairs(profiles) do
    if universeId and universeId ~= 0 and table.find(profile.universeIds or {}, universeId) then
      return table.clone(profile)
    end
  end
  for _, profile in ipairs(profiles) do
    if getService and matchesFingerprint(profile, getService) then
      return table.clone(profile)
    end
  end
  return {
    id = "universal",
    title = "Universal",
    author = "deltapolinha_2915",
    notification = "Universal carregado.",
  }
end
function Registry.resolve(
  profiles: { HubProfile },
  placeId: number,
  universeId: number?,
  identity: Identity,
  access: AccessPolicy?,
  getService: ((string) -> any)?
): (HubProfile?, string?)
  local valid, policyError = Registry.validateAccess(access)
  if not valid then
    return nil, policyError
  end
  local policy: AccessPolicy = access or { exodus = nil, games = nil }
  if not allowed(policy.exodus, identity) then
    return nil, "Conta sem acesso ao Exodus Hub"
  end
  local games = policy.games or {}
  local profile = Registry.select(profiles, placeId, universeId, getService)
  local requestedId = profile.id
  local reason = profile.id == "universal" and "universal" or "game_allowed"
  if not allowed(games[profile.id], identity) then
    profile = Registry.select({}, placeId, universeId)
    reason = "game_denied"
    profile.notification = "Integração não liberada para esta conta. Universal carregado."
  end
  if not allowed(games[profile.id], identity) then
    return nil, "Conta sem acesso ao Universal"
  end
  profile.requestedHubId, profile.accessReason = requestedId, reason
  return profile, nil
end
function Registry.manifest(common: { ModuleEntry }, profile: HubProfile): { ModuleEntry }
  local category = profile.category
  assert(category == nil or type(category) == "string" and category:match("^[a-z0-9][a-z0-9%-]*$"), "Invalid hub category")
  local root = "hubs/" .. (category and category .. "/" or "") .. profile.id .. "/"
  for _, entry in ipairs(profile.modules or {}) do
    assert(entry.path:sub(1, #root) == root, "Game module belongs to another integration")
  end
  return Registry.merge(common, profile.modules)
end
function Registry.merge(common: { ModuleEntry }, profile: { ModuleEntry }?): { ModuleEntry }
  local result: { ModuleEntry } = {}
  local positions: { [string]: number } = {}
  for _, entry in ipairs(common) do
    assert(type(entry.name) == "string" and not positions[entry.name], "Duplicate base module")
    positions[entry.name] = #result + 1
    result[#result + 1] = table.clone(entry)
  end
  local seen: { [string]: boolean } = {}
  for _, entry in ipairs(profile or {}) do
    assert(type(entry.name) == "string" and type(entry.path) == "string" and not seen[entry.name], "Invalid or duplicate hub module")
    assert(entry.path:match("^hubs/[%w%-]+/") and not entry.path:find("..", 1, true), "Invalid hub path")
    assert(entry.name ~= "permissions" and entry.name ~= "gamecontext" and entry.name ~= "hubapi", "Reserved base module")
    assert(not positions[entry.name], "Game module duplicates shared module: " .. entry.name)
    seen[entry.name] = true
    local index = positions[entry.name] or #result + 1
    positions[entry.name] = index
    result[index] = table.clone(entry)
  end
  return result
end

return Registry
