-- [[ Universal ]]
--!optimize 2
-- The universal is a game that runs everywhere: same declarative format,
-- same hooks and same permission-by-construction api as every game.
-- This init only declares the pages (Universal, plus the extra
-- Utilidades page the core places right after it in the nav) and wires
-- the feature modules beside it; each feature module owns its logic,
-- defaults and component declarations.

local speed = import("universal/speed")
local fly = import("universal/fly")
local noclip = import("universal/noclip")
local jumpPower = import("universal/jump_power")
local infiniteJump = import("universal/infinite_jump")
local autojump = import("universal/auto_jump")
local gravity = import("universal/gravity")
local fov = import("universal/fov")
local camera = import("universal/camera")
local infiniteZoom = import("universal/infinite_zoom")
local invisicam = import("universal/invisi_cam")
local shiftLock = import("universal/shift_lock")
local fullbright = import("universal/full_bright")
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
        { title = "Pulos e gravidade", column = 1, components = components(jumpPower, infiniteJump, autojump, gravity) },
        { title = "Câmera", column = 1, components = components(fov, camera, infiniteZoom, invisicam, shiftLock) },
        { title = "Visibilidade", column = 1, components = components(fullbright, noFog) },
      },
    },
    {
      id = "utilidades",
      title = "Utilidades",
      columns = 1,
      sections = {
        { title = "Utilidades", column = 1, components = components(antiAfk, dumper) },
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
      mobileOnly = true,
      onColor = "jumpOn",
      offColor = "jumpOff",
      textSize = 15,
      defaultX = 86,
      offsetY = -32,
    },
  },
  translations = {
    ["en-US"] = {
      ["Movimento"] = "Movement",
      ["Pulos e gravidade"] = "Jumping and gravity",
      ["Câmera"] = "Camera",
      ["Visibilidade"] = "Visibility",
      ["Utilidades"] = "Utilities",
      ["Velocidade ao andar"] = "Walking speed",
      ["Velocidade (studs/s)"] = "Speed (studs/s)",
      ["Voar"] = "Fly",
      ["Velocidade do voo"] = "Flight speed",
      ["1x = 50 studs por segundo."] = "1x = 50 studs per second.",
      ["Atravessar objetos"] = "Noclip",
      ["Passa por paredes e partes sólidas."] = "Pass through walls and solid parts.",
      ["Força do pulo"] = "Jump power",
      ["Força"] = "Power",
      ["Pular no ar"] = "Infinite jump",
      ["Pula de novo sem tocar o chão."] = "Jump again without touching the ground.",
      ["Pular automaticamente"] = "Auto jump",
      ["Pula de novo ao tocar o chão."] = "Jump again on landing.",
      ["Mini UI Pular automaticamente"] = "Auto Jump Mini UI",
      ["Mostra o botão flutuante desta função."] = "Show this feature's floating button.",
      ["Tamanho da Mini UI"] = "Mini UI size",
      ["Formato quadrado"] = "Square shape",
      ["Gravidade"] = "Gravity",
      ["Valores menores deixam a queda mais lenta."] = "Lower values slow down falling.",
      ["Intensidade (studs/s²)"] = "Strength (studs/s²)",
      ["Campo de visão (FOV)"] = "Field of view (FOV)",
      ["Quanto do cenário aparece na tela."] = "How much of the scene appears on screen.",
      ["Ângulo (°)"] = "Angle (°)",
      ["Sensibilidade da câmera"] = "Camera sensitivity",
      ["Multiplica a sensibilidade. 1 mantém o padrão."] = "Scale sensitivity. 1 keeps the default.",
      ["Zoom sem limite"] = "Unlimited zoom",
      ["Libera a distância máxima do zoom."] = "Remove the maximum zoom distance.",
      ["Ocultar obstáculos da câmera"] = "Hide camera obstacles",
      ["Deixa transparente o que fica entre a câmera e o personagem."] = "Make whatever sits between the camera and the character transparent.",
      ["Shift Lock universal"] = "Universal Shift Lock",
      ["Shift Lock próprio, independente do jogo."] = "Its own Shift Lock, independent of the game.",
      ["Shift Lock ativo"] = "Shift Lock active",
      ["Liga e desliga o Shift Lock agora, igual à tecla."] = "Turn Shift Lock on and off now, just like the key.",
      ["Tecla do Shift Lock"] = "Shift Lock key",
      ["Atalho adicional. O Shift Lock do jogo continua independente."] = "Additional shortcut. The game's Shift Lock stays independent.",
      ["Tamanho do botão"] = "Button size",
      ["Travar posição do botão"] = "Lock button position",
      ["Fixa a posição sem desativar o botão."] = "Lock the position without disabling the button.",
      ["Vibração"] = "Vibration",
      ["Vibra ao ligar e desligar, se o aparelho suportar."] = "Vibrates when toggling on and off, if your device supports it.",
      ["Iluminar cenário (Fullbright)"] = "Brighten scene (Fullbright)",
      ["Clareia áreas escuras."] = "Brighten dark areas.",
      ["Remover neblina"] = "Remove fog",
      ["Enxerga mais longe, sem neblina."] = "See farther, without fog.",
      ["Manter sessão ativa (Anti AFK)"] = "Stay connected (Anti AFK)",
      ["Evita desconexão por inatividade."] = "Prevent disconnection while idle.",
      ["Exportar scripts (Dumper)"] = "Export scripts (Dumper)",
      ["Salva scripts, remotes, animações, assets e a estrutura do jogo."] = "Save scripts, remotes, animations, assets and the game's structure.",
      ["Iniciar exportação"] = "Start export",
      ["Usa as opções abaixo."] = "Uses the options below.",
      ["Decompilar pelo executor"] = "Decompile with executor",
      ["Salva só o código decompilado, sem bytecode."] = "Save decompiled source only, without bytecode.",
      ["Otimização extrema"] = "Extreme optimization",
      ["Apaga a tela 3D e desliga sombras, luzes, partículas e sons durante a coleta. Restaura no fim."] = "Blanks the 3D screen and turns off shadows, lights, particles and sounds while collecting. Restores everything at the end.",
      ["Salvar interfaces (UIs)"] = "Save interfaces (UIs)",
      ["Salva cada Gui em ui/. Desligar acelera em jogo com muita interface."] = "Save each Gui to ui/. Turning this off speeds things up in games with lots of interface.",
      ["Salvar modelos 3D"] = "Save 3D models",
      ["Salva cada Model/Tool em models/. Pode demorar em mapa grande."] = "Save each Model/Tool to models/. May take a while on large maps.",
      ["Salvar animações (keyframes)"] = "Save animations (keyframes)",
      ["Salva as KeyframeSequences em animations/keyframes/."] = "Save KeyframeSequences to animations/keyframes/.",
      ["Propriedades das instâncias"] = "Instance properties",
      ["Salva propriedades e atributos no índice. Desligar acelera muito."] = "Save properties and attributes to the index. Turning this off speeds things up a lot.",
      ["Árvore de hierarquia"] = "Hierarchy tree",
      ["Salva index/tree.txt legível."] = "Save a readable index/tree.txt.",
      ["Coletar instâncias do executor"] = "Collect executor instances",
      ["Inclui nil instances. Desligar acelera, mas perde essas instâncias."] = "Include nil instances. Turning this off speeds things up, but loses those instances.",
    },
    -- Source titles are PT now; identity entries keep the core catalog's
    -- legacy pt-BR renames (e.g. Movimento -> Locomoção) from applying.
    ["pt-BR"] = { ["Movimento"] = "Movimento" },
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
