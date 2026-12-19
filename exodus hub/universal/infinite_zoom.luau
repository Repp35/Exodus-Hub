-- [[ infinite zoom ]]
--!optimize 2
local InfiniteZoom = {}
local controller, binding, player, originalMin, originalMax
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
  local Runtime = api.import("universal/runtime")
  local Binding = api.import("universal/property")
  binding = Binding.create(function()
    return player
  end, function()
    return { CameraMaxZoomDistance = 1000000 }
  end)
  controller = Runtime.controller(api, {
    key = "UniversalInfiniteZoom",
    start = function(scope)
      player = assert(api.player, "LocalPlayer indisponível")
      -- The MCPvP game module owns both camera modes and the native transition.
      -- Do not compete with it for CameraMaxZoomDistance.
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
InfiniteZoom.defaults = { UniversalInfiniteZoom = false }
InfiniteZoom.components = {
  { kind = "toggle", title = "Zoom sem limite", description = "Libera a distância máxima do zoom.", key = "UniversalInfiniteZoom", default = false },
}
return InfiniteZoom
