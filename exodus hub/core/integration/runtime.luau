--!optimize 2
-- @modules runtime

local Runtime = {}
function Runtime.setup() return true end
function Runtime.bind(loaded, boundary, ...)
  if loaded.gameruntime then
    return loaded.gameruntime.bind(boundary.modules, ...)
  end
  return {
    mode = loaded.gamecontext.getProfile().id,
  }
end
Runtime.__contract = { provides = { "setup", "bind" }, requires = {} }
return Runtime
