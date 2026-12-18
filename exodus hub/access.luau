-- [[ access ]]
-- Private-game allowlists, data only. A game with no entry here is public;
-- "allowlist" entries only load their integration for the listed accounts
-- (everyone else gets Universal). Blocked lists win over everything.
--!optimize 2

local function public()
  return { mode = "public", userIds = {}, usernames = {}, blockedUserIds = {}, blockedUsernames = {} }
end

return {
  version = 1,
  exodus = public(),
  games = {
    universal = public(),
    ["blitz-ball"] = public(),
    ["phantom-ball"] = public(),
    mm2 = public(),
    ["prison-life"] = public(),
    mcpvp = { mode = "allowlist", userIds = {}, usernames = { "renannnhh" }, blockedUserIds = {}, blockedUsernames = {} },
    ["upgrade-per-kill"] = public(),
  },
}
