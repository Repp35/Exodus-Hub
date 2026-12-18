-- [[ executor environment lookup ]]
-- The only module that names executor globals (besides the standalone
-- loader, which runs before any module exists). Everything else asks here.
--!optimize 2

local Env = {}

local roots = {}
local function addRoot(value)
  if type(value) == "table" and not table.find(roots, value) then
    roots[#roots + 1] = value
  end
end

-- getgenv is reached through the chunk environment, never as a bare global
-- contract: if the executor does not provide it, _G is the only root.
local chunkEnv = type(getfenv) == "function" and getfenv(1) or nil
if type(chunkEnv) == "table" and type(chunkEnv.getgenv) == "function" then
  local ok, root = pcall(chunkEnv.getgenv)
  if ok then
    addRoot(root)
  end
end
addRoot(chunkEnv)
addRoot(_G)

function Env.root()
  return roots[1]
end

function Env.get(name)
  for _, root in ipairs(roots) do
    local ok, value = pcall(function()
      return root[name]
    end)
    if ok and value ~= nil then
      return value
    end
  end
  return nil
end

function Env.has(name)
  return Env.get(name) ~= nil
end

-- First callable among several executor spellings, e.g.
-- env.fn("queue_on_teleport", "queueonteleport") or nested env.fn("syn.request").
function Env.fn(...)
  for _, name in ipairs({ ... }) do
    local value = Env.get(name)
    if type(value) ~= "function" and name:find(".", 1, true) then
      local current = nil
      for part in name:gmatch("[^%.]+") do
        current = current == nil and Env.get(part) or type(current) == "table" and current[part] or nil
        if current == nil then
          break
        end
      end
      value = current
    end
    if type(value) == "function" then
      return value
    end
  end
  return nil
end

return Env
