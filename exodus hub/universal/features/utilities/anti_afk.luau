-- [[ anti_afk ]]
--!optimize 2

-- state
local AntiAFK = {}
local controller

-- control
function AntiAFK.setEnabled(value)
  if not controller then
    return false, "recurso indisponível"
  end
  return controller.setEnabled(value)
end
function AntiAFK.teardown()
  if controller then
    controller.destroy()
    controller = nil
  end
  return true
end

-- setup
function AntiAFK.setup(api)
  AntiAFK.teardown()
  local Runtime = api.import("universal/shared/feature_runtime")
  controller = Runtime.controller(api, {
    key = "AntiAFK",
    start = function(scope)
      local player = assert(api.player, "LocalPlayer indisponível")
      local available, virtualUser = pcall(game.GetService, game, "VirtualUser")
      virtualUser = available and virtualUser or nil
      local pending, releaseThread
      local idle, lastInput, lastError = false, -math.huge, -math.huge

      -- input
      local function release()
        local value = pending
        pending = nil
        if value then
          pcall(value.User.Button2Up, value.User, value.Position, value.Frame)
        end
      end
      scope.add(function()
        if releaseThread then
          pcall(task.cancel, releaseThread)
          releaseThread = nil
        end
        release()
      end)
      local function sendUser()
        assert(virtualUser, "VirtualUser indisponível")
        virtualUser:CaptureController()
        if type(virtualUser.ClickButton2) == "function" then
          local ok = pcall(virtualUser.ClickButton2, virtualUser, Vector2.zero)
          if ok then
            return
          end
        end
        local camera = workspace.CurrentCamera
        release()
        local value = { User = virtualUser, Position = Vector2.zero, Frame = camera and camera.CFrame or CFrame.new() }
        virtualUser:Button2Down(value.Position, value.Frame)
        pending = value
        releaseThread = task.delay(0.15, function()
          releaseThread = nil
          if pending == value then
            release()
          end
        end)
      end

      -- idle
      scope.connect(player.Idled, function()
        idle = true
      end)
      Runtime.connectPhysics(scope, function()
        if not idle or os.clock() - lastInput < 30 then
          return
        end
        idle, lastInput = false, os.clock()
        local ok, reason = pcall(sendUser)
        if ok then
          return
        end
        release()
        local fallback, detail = pcall(function()
          local input = game:GetService("VirtualInputManager")
          local down, downError = pcall(input.SendMouseButtonEvent, input, 0, 0, 0, true, game, 0)
          local up, upError = pcall(input.SendMouseButtonEvent, input, 0, 0, 0, false, game, 0)
          assert(down and up, tostring(downError) .. " | " .. tostring(upError))
        end)
        if not fallback and os.clock() - lastError >= 5 then
          lastError = os.clock()
          api.log("AntiAFK", tostring(reason) .. " | " .. tostring(detail))
        end
      end)
    end,
  })
  return controller.sync()
end

-- interface
AntiAFK.defaults = { AntiAFK = true, AntiAFKKeybind = Enum.KeyCode.Unknown }
AntiAFK.components = {
  {
    kind = "toggle",
    title = "Manter sessão ativa (Anti AFK)",
    description = "Evita desconexão por inatividade.",
    key = "AntiAFK",
    default = true,
    shortcutKey = "AntiAFKKeybind",
  },
}

-- module
return AntiAFK
