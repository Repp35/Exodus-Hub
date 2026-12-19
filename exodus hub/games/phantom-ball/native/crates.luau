-- [[ crates ]]
--!optimize 2

-- state
local Crates = {}
local native, utils, ids

-- lifecycle
function Crates.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  native, utils, ids = deps.NativeAccess, deps.Utils, deps.GameRules.constants.ids
  return true
end
function Crates.teardown()
  native, utils, ids = nil, nil, nil
end

-- create
function Crates.createCrateNetwork()
  local source = native.load("Network", "Network", "Network")
  return source and type(source.new) == "function" and source.new() or nil
end
function Crates.spinCrate(network, crate, guard)
  local owned = network:CSendFunction(ids.CRATE_CHECK, crate)
  if type(guard) == "function" and not guard() then
    return false
  end
  network:CSendEvent(owned == true and ids.CRATE_OWNED or ids.CRATE_NEW, crate)
  return true
end
function Crates.create(loaded, context)
  local scope, Utils = context.scope, utils
  local callbacks, states, handles = {}, {}, {}
  local spinActive, spinGeneration = nil, 0
  local config = { SPIN_INTERVAL = 0.3 }
  local modes = { spinSword = "SwordCrate", spinEmote = "EmoteCrate", spinExplosion = "FinisherCrate" }

  -- spinning
  local function paintSpin()
    for action, crate in pairs(modes) do
      if handles[action] then
        handles[action].setValue(spinActive == crate)
      end
    end
  end
  for action, crate in pairs(modes) do
    states[action] = function()
      return spinActive == crate
    end
    callbacks[action] = function(enabled)
      spinGeneration += 1
      if enabled then
        spinActive = crate
      elseif spinActive == crate then
        spinActive = nil
      end
      paintSpin()
      if not enabled then
        return true
      end
      local generation = spinGeneration
      task.spawn(function()
        local network
        while scope.alive and generation == spinGeneration and spinActive == crate and Utils.isActive() do
          network = network or Crates.createCrateNetwork()
          if network and scope.alive and generation == spinGeneration and spinActive == crate and Utils.isActive() then
            local sent = Crates.spinCrate(network, crate, function()
              return scope.alive and generation == spinGeneration and spinActive == crate
            end)
            if not sent then
              break
            end
          end
          task.wait(config.SPIN_INTERVAL)
        end
        if scope.alive and generation == spinGeneration then
          spinActive = nil
          paintSpin()
        end
      end)
      return true
    end
  end
  scope.add(function()
    spinGeneration += 1
  end)
  return {
    callbacks = callbacks,
    states = states,
    attach = function(definition, handle)
      if definition.action then
        handles[definition.action] = handle
      end
    end,
  }
end

-- module
return Crates
