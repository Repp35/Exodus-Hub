-- [[ access ]]
--!optimize 2

-- helpers
local function public()
  return { mode = "public", userIds = {}, usernames = {}, blockedUserIds = {}, blockedUsernames = {} }
end

-- module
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
