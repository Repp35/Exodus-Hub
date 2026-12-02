-- [[ access ]]
--!strict
--!optimize 2

local function public() return { mode = "public", userIds = {}, usernames = {}, blockedUserIds = {}, blockedUsernames = {} } end
return {
  version = 1,
  exodus = public(),
  games = {
    universal = public(),
    ["phantom-ball"] = public(),
    mm2 = public(),
    ["prison-life"] = public(),
    mcpvp = { mode = "allowlist", userIds = {}, usernames = { "renannnhh" }, blockedUserIds = {}, blockedUsernames = {} },
  },
}
