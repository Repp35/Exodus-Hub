-- [[ lifecycle ]]
--!optimize 2

-- imports
local walkSpeed = import("universal/features/movement/walk_speed")
local fly = import("universal/features/movement/fly")
local noclip = import("universal/features/movement/noclip")
local jumpPower = import("universal/features/movement/jump_power")
local infiniteJump = import("universal/features/movement/infinite_jump")
local autojump = import("universal/features/movement/auto_jump")
local gravity = import("universal/features/movement/gravity")
local fieldOfView = import("universal/features/camera/field_of_view")
local cameraSensitivity = import("universal/features/camera/camera_sensitivity")
local infiniteZoom = import("universal/features/camera/infinite_zoom")
local cameraObstacles = import("universal/features/camera/camera_obstacles")
local shiftLock = import("universal/features/camera/shift_lock")
local fullbright = import("universal/features/camera/fullbright")
local noFog = import("universal/features/camera/no_fog")
local antiAfk = import("universal/features/utilities/anti_afk")
local dumper = import("universal/features/utilities/dumper/dumper")
local serverHop = import("universal/features/utilities/server_hop")

-- state
local Lifecycle = {}

-- features
local features = {
  walkSpeed,
  fly,
  noclip,
  jumpPower,
  infiniteJump,
  autojump,
  gravity,
  fieldOfView,
  cameraSensitivity,
  infiniteZoom,
  cameraObstacles,
  shiftLock,
  fullbright,
  noFog,
  antiAfk,
  dumper,
  serverHop,
}

-- attachment
function Lifecycle.attach(declaration)
  declaration.resolveDefaults = function(context)
    local player = context and (context.player or context.Player) or game:GetService("Players").LocalPlayer
    local resolved = {}
    for _, feature in ipairs(features) do
      if feature.resolveDefaults then
        for key, value in pairs(feature.resolveDefaults(player)) do
          resolved[key] = value
        end
      end
    end
    return resolved
  end
  declaration.updateBlocked = function()
    return dumper.isRunning() == true
  end
  declaration.onLoad = function(api)
    for _, feature in ipairs(features) do
      feature.setup(api)
    end
  end
  declaration.onUnload = function()
    for _, feature in ipairs(features) do
      if feature.teardown then
        feature.teardown()
      end
    end
  end
  return declaration
end

-- module
Lifecycle.features = features
Lifecycle.walkSpeed = walkSpeed
Lifecycle.fly = fly
Lifecycle.noclip = noclip
Lifecycle.jumpPower = jumpPower
Lifecycle.infiniteJump = infiniteJump
Lifecycle.autojump = autojump
Lifecycle.gravity = gravity
Lifecycle.fieldOfView = fieldOfView
Lifecycle.cameraSensitivity = cameraSensitivity
Lifecycle.infiniteZoom = infiniteZoom
Lifecycle.cameraObstacles = cameraObstacles
Lifecycle.shiftLock = shiftLock
Lifecycle.fullbright = fullbright
Lifecycle.noFog = noFog
Lifecycle.antiAfk = antiAfk
Lifecycle.dumper = dumper
Lifecycle.serverHop = serverHop

return Lifecycle
