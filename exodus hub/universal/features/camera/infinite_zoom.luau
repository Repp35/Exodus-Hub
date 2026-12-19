-- [[ infinite_zoom ]]
--!optimize 2

-- state
local InfiniteZoom = {}
local controller, binding, player, originalMin, originalMax

-- control
local function restore()
  if player and originalMin ~= nil and originalMax ~= nil then
    if player.CameraMinZoomDistance > originalMax then
      player.CameraMinZoomDistance = math.min(originalMin, originalMax)
    end
  end
  if binding then
    binding.restore()
  end
  player, originalMin, originalMax = nil, nil, nil
end
function InfiniteZoom.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function InfiniteZoom.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  restore()
  binding = nil
  return true
end
function InfiniteZoom.setup(api)
  InfiniteZoom.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  local Binding = api.import("universal/shared/property_binding")
  binding = Binding.create(function()
    return player
  end, function()
    return { CameraMaxZoomDistance = 1000000 }
  end)
  controller = Runtime.controller(api, {
    key = "UniversalInfiniteZoom",
    start = function(scope)
      player = assert(api.player, "LocalPlayer indisponível")
      if game.GameId == 10774244015 or game.PlaceId == 75260404327641 then
        player = nil
        return
      end
      originalMin, originalMax = player.CameraMinZoomDistance, player.CameraMaxZoomDistance
      Runtime.connectPhysics(scope, binding.update)
      binding.update()
    end,
    stop = restore,
  })
  return controller.sync()
end

-- interface
InfiniteZoom.defaults = { UniversalInfiniteZoom = false }
InfiniteZoom.components = {
  { kind = "toggle", title = "Zoom sem limite", description = "Libera a distância máxima do zoom.", key = "UniversalInfiniteZoom", default = false },
}

-- module
return InfiniteZoom
