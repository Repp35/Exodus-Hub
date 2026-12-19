-- [[ registry ]]
--!optimize 2

-- state
local Registry = {}

-- games
Registry.games = {
  { id = "blitz-ball", title = "Blitz Ball", module = "games/blitz-ball/pages", fingerprint = true },
  { id = "phantom-ball", title = "Phantom Ball", module = "games/phantom-ball/pages" },
  { id = "mm2", title = "Murder Mystery", module = "games/mm2/pages", fingerprint = true },
  { id = "prison-life", title = "Prison Life", module = "games/prison-life/pages" },
  { id = "mcpvp", title = "Kit PvP", module = "games/mcpvp/pages" },
  { id = "upgrade-per-kill", title = "+1 Upgrade per Kill", module = "games/upgrade-per-kill/pages" },
}
Registry.universal = { id = "universal", title = "Universal", author = "deltapolinha_2915", notification = "Universal carregado." }

-- access
local function matches(ids, names, identity)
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
local function allowed(rule, identity)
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
Registry.allowed = allowed

-- profiles
function Registry.profiles(bundleGames)
  local byId, profiles = {}, {}
  for _, entry in ipairs(bundleGames or {}) do
    if type(entry) == "table" and type(entry.id) == "string" then
      byId[entry.id] = entry
    end
  end
  local seen = {}
  for _, game in ipairs(Registry.games) do
    seen[game.id] = true
    local entry = byId[game.id] or {}
    profiles[#profiles + 1] = {
      id = game.id,
      title = entry.title or game.title,
      module = entry.module or game.module,
      places = entry.places or entry.placeIds or {},
      universes = entry.universes or entry.universeIds or {},
      access = entry.access,
      version = entry.version,
      author = entry.author,
      notification = entry.notification,
      developers = entry.developers,
      fingerprint = game.fingerprint or entry.fingerprint == true or nil,
    }
  end
  for _, entry in ipairs(bundleGames or {}) do
    if type(entry) == "table" and type(entry.id) == "string" and not seen[entry.id] and entry.id ~= "universal" then
      profiles[#profiles + 1] = {
        id = entry.id,
        title = entry.title or entry.id,
        module = entry.module or ("games/" .. entry.id .. "/pages"),
        places = entry.places or entry.placeIds or {},
        universes = entry.universes or entry.universeIds or {},
        access = entry.access,
        version = entry.version,
        author = entry.author,
        notification = entry.notification,
        developers = entry.developers,
        fingerprint = entry.fingerprint == true or nil,
      }
    end
  end
  return profiles
end

-- select
function Registry.select(profiles, placeId, universeId, importModule)
  for _, profile in ipairs(profiles) do
    if table.find(profile.places or {}, placeId) then
      return table.clone(profile)
    end
  end
  for _, profile in ipairs(profiles) do
    if universeId and universeId ~= 0 and table.find(profile.universes or {}, universeId) then
      return table.clone(profile)
    end
  end
  if importModule then
    for _, profile in ipairs(profiles) do
      if profile.fingerprint and profile.module then
        local ok, declaration = pcall(importModule, profile.module)
        if ok and type(declaration) == "table" and type(declaration.fingerprint) == "function" then
          local matched, result = pcall(declaration.fingerprint)
          if matched and result == true then
            return table.clone(profile)
          end
        end
      end
    end
  end
  return table.clone(Registry.universal)
end

-- resolve
function Registry.resolve(bundleGames, placeId, universeId, identity, access, importModule)
  if access ~= nil and (type(access) ~= "table" or access.version ~= nil and access.version ~= 1) then
    return nil, "Política de acesso inválida"
  end
  local policy = access or {}
  if not allowed(policy.exodus, identity) then
    return nil, "Conta sem acesso ao Exodus Hub"
  end
  local games = policy.games or {}
  local profile = Registry.select(Registry.profiles(bundleGames), placeId, universeId, importModule)
  local requestedId = profile.id
  local reason = profile.id == "universal" and "universal" or "game_allowed"
  if not allowed(games[profile.id], identity) then
    profile = table.clone(Registry.universal)
    reason = "game_denied"
    profile.notification = "Integração não liberada para esta conta. Universal carregado."
  end
  if not allowed(games[profile.id], identity) then
    return nil, "Conta sem acesso ao Universal"
  end
  profile.requestedId, profile.accessReason = requestedId, reason
  return profile, nil
end

return Registry
