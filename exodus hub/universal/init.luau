-- [[ Universal ]]
--!optimize 2
-- The universal is a game that runs everywhere: same declarative format,
-- same hooks and same permission-by-construction api as every game.
-- This init only declares the page (sections/components in the exact
-- order they had) and wires the feature modules beside it; each feature
-- module owns its logic, defaults and component declarations.

local speed = import("universal/speed")
local fly = import("universal/fly")
local noclip = import("universal/noclip")
local jumpPower = import("universal/jump_power")
local infiniteJump = import("universal/infinitejump")
local autojump = import("universal/autojump")
local gravity = import("universal/gravity")
local fov = import("universal/fov")
local camera = import("universal/camera")
local infiniteZoom = import("universal/infinite_zoom")
local invisicam = import("universal/invisicam")
local shiftLock = import("universal/shift_lock")
local fullbright = import("universal/fullbright")
local noFog = import("universal/no_fog")
local antiAfk = import("universal/anti_afk")
local dumper = import("universal/dumper")
local servers = import("universal/servers")

local features = {
  speed,
  fly,
  noclip,
  jumpPower,
  infiniteJump,
  autojump,
  gravity,
  fov,
  camera,
  infiniteZoom,
  invisicam,
  shiftLock,
  fullbright,
  noFog,
  antiAfk,
  dumper,
  servers,
}

local defaults = {}
for _, feature in ipairs(features) do
  for key, value in pairs(feature.defaults or {}) do
    defaults[key] = value
  end
end

local function components(...)
  local result = {}
  for _, feature in ipairs({ ... }) do
    for _, component in ipairs(feature.components or {}) do
      if component.key and component.default == nil and defaults[component.key] ~= nil then
        component.default = defaults[component.key]
      end
      result[#result + 1] = component
    end
  end
  return result
end

return {
  title = "Universal",
  defaults = defaults,
  -- Schema-only keys with no default (nil until the user moves the button).
  keys = {
    UniversalAutoJumpMiniX = "position",
    UniversalAutoJumpMiniY = "position",
    ShiftLockButtonX = "rate",
    ShiftLockButtonY = "rate",
  },
  pages = {
    {
      id = "indeed",
      title = "Universal",
      columns = 1,
      sections = {
        { title = "Movimento", column = 1, components = components(speed, fly, noclip) },
        { title = "Jump & Gravity", column = 1, components = components(jumpPower, infiniteJump, autojump, gravity) },
        { title = "Câmera", column = 1, components = components(fov, camera, infiniteZoom, invisicam) },
        { title = "Shift Lock", column = 1, components = components(shiftLock) },
        { title = "Visual", column = 1, components = components(fullbright, noFog) },
        { title = "Ferramentas", column = 1, components = components(antiAfk, dumper) },
      },
    },
  },
  minis = {
    {
      id = "universalAutoJump",
      label = "JUMP",
      option = "AutoJump",
      visibleKey = "UniversalAutoJumpMiniVisible",
      xKey = "UniversalAutoJumpMiniX",
      yKey = "UniversalAutoJumpMiniY",
      scaleKey = "UniversalAutoJumpMiniScale",
      squareKey = "UniversalAutoJumpMiniSquare",
      onColor = "jumpOn",
      offColor = "jumpOff",
      textSize = 15,
      defaultX = 86,
      offsetY = -32,
    },
  },
  translations = {
    ["en-US"] = {
      ["Mostra o botão flutuante de Auto Jump."] = "Shows the Auto Jump floating button.",
      ["Tamanho da Mini UI"] = "Mini UI size",
      ["Formato quadrado"] = "Square shape",
      ["Controles"] = "Controls",
      ["Botão no mobile"] = "Mobile button",
      ["Shift Lock universal"] = "Universal Shift Lock",
      ["Adiciona um Shift Lock independente do jogo."] = "Adds a Shift Lock independent of the game's controls.",
      ["Ativado"] = "Active",
      ["Tecla do Shift Lock"] = "Shift Lock key",
      ["Atalho adicional. O Shift Lock do jogo continua independente."] = "Additional shortcut. The game's Shift Lock stays independent.",
      ["Vibração"] = "Vibration",
      ["Vibra ao ligar e desligar, se o aparelho oferecer suporte."] = "Vibrates when toggling on and off, if supported by your device.",
      ["Tamanho do botão"] = "Button size",
    },
    ["pt-BR"] = { ["Mini Auto Jump"] = "Mini UI do Auto Jump" },
  },
  -- Dynamic defaults (the game's own speed/gravity/FOV/jump power),
  -- applied by core only when the user has no saved value, as the old
  -- resolveDefaults did.
  resolveDefaults = function(context)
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
  end,
  -- A running dump must finish (or be cancelled) before an update
  -- restarts the session; isRunning is a plain token check, never throws.
  updateBlocked = function()
    return dumper.isRunning() == true
  end,
  onLoad = function(api)
    for _, feature in ipairs(features) do
      feature.setup(api)
    end
  end,
  onUnload = function()
    for _, feature in ipairs(features) do
      if feature.teardown then
        feature.teardown()
      end
    end
  end,
}
