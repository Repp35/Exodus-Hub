-- [[ read-only option state ]]
--!optimize 2
-- @modules options
local Options = {}
local utils, config
function Options.setup(deps)
  utils, config = deps.Utils, deps.Config
  return true
end
function Options.get(key)
  assert(config.hasKey(key), "Unknown option: " .. tostring(key))
  return utils.getConfigValue(key)
end
function Options.isEnabled(key) return Options.get(key) == true end
function Options.describe(key) return config.describe(key) end
function Options.observe(keys, callback)
  assert(type(callback) == "function", "Option observer required")
  keys = type(keys) == "string" and { keys } or keys
  assert(type(keys) == "table" and #keys > 0, "Option keys required")
  local selected = {}
  for _, key in ipairs(keys) do
    assert(config.hasKey(key), "Unknown option: " .. tostring(key))
    selected[key] = true
  end
  return utils.observeConfig(function(changes)
    local result
    for key, value in pairs(changes) do
      if selected[key] then
        result = result or {}
        result[key] = value
      end
    end
    if result then
      callback(table.freeze(result))
    end
  end)
end
function Options.bind(key)
  assert(type(key) == "string" and key ~= "", "Option key required")
  return table.freeze({
    read = function() return Options.get(key) end,
    observe = function(callback) return Options.observe(key, callback) end,
  })
end
Options.__contract = {
  access = { default = "internal.read" },
  provides = { "setup", "get", "isEnabled", "describe", "observe", "bind" },
  requires = { Utils = "utils", Config = "config" },
  requiresMethods = { Utils = { "getConfigValue", "observeConfig" }, Config = { "describe", "hasKey" } },
}
return Options
