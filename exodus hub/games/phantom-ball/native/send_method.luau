-- [[ send_method ]]
--!optimize 2

-- state
local SendMethod = {}
local abilityAPI
local gameInfo
local native
local utils
local epoch = 0
local inputService

-- config
local config = {
  PARRY_METHOD = "Deflect",
  DARK_METHOD = "SendEvent",
  FIERCE_METHOD = "ActivateAndBlock",
  DASH_METHOD = "Dash",
}

-- lifecycle
function SendMethod.setup(api)
  local deps = api.import("games/phantom-ball/lifecycle").context(api)
  if type(deps) ~= "table" or type(deps.GameInfo) ~= "table" then
    return false, "dependência inválida: GameInfo"
  end
  if type(deps.Utils) ~= "table" then
    return false, "dependência inválida: Utils"
  end
  SendMethod.teardown()
  abilityAPI = deps.AbilityInfo
  gameInfo, utils, native = deps.GameInfo, deps.Utils, deps.NativeAccess
  return true
end

-- dispatch
local function send(ability, method, ...)
  if ability == nil then
    return false, method .. " não equipado ou indisponível"
  end
  local callback = ability[method]
  if type(callback) ~= "function" then
    error("API externa ausente: habilidade." .. method, 2)
  end
  local result = callback(ability, ...)
  if result == false then
    return false, method .. " recusado"
  end
  return true
end
local function allowed(guard)
  if type(guard) ~= "function" then
    return true
  end
  local result = guard()
  return result ~= nil and result ~= false
end

-- direct
local directSequence = math.random(0, 65535)

-- direct
local function directRemote()
  return native.getDeflectRemotes()
end
local function resendDirect(owner, remote, unreliable, guard, packet)
  if epoch == owner and gameInfo and unreliable.Parent == remote and remote.Parent ~= nil and allowed(guard) then
    pcall(unreliable.FireServer, unreliable, packet)
  end
end
local function fireDirect(guard, context)
  local time = os.clock()
  local remote, unreliable
  if context.remote and context.remote.Parent ~= nil and time >= context.checkedAt and time - context.checkedAt < 1 / 240 then
    remote, unreliable = context.remote, context.unreliable
    if unreliable and unreliable.Parent ~= remote then
      unreliable = nil
    end
  else
    remote, unreliable = directRemote()
    context.remote, context.unreliable, context.checkedAt = remote, unreliable, time
  end
  if not remote then
    return false, "Remote de Deflect indisponível"
  end
  local ability = abilityAPI.getDeflectAbility()
  if ability and type(ability.SendPress) == "function" then
    if not allowed(guard) then
      return false, "Deflect cancelado"
    end
    ability:SendPress(1)
    return true
  end
  local camera = workspace.CurrentCamera
  if not camera then
    return false, "Câmera indisponível"
  end
  local cf = camera.CFrame
  if not context.prefix or context.camera ~= camera or context.frame ~= cf then
    local prefix = buffer.create(25)
    buffer.writeu8(prefix, 0, 1)
    local pos, look = cf.Position, cf.LookVector
    buffer.writef32(prefix, 1, pos.X)
    buffer.writef32(prefix, 5, pos.Y)
    buffer.writef32(prefix, 9, pos.Z)
    buffer.writef32(prefix, 13, look.X)
    buffer.writef32(prefix, 17, look.Y)
    buffer.writef32(prefix, 21, look.Z)
    context.prefix, context.camera, context.frame = prefix, camera, cf
  end
  local packet = buffer.create(35)
  buffer.copy(packet, 0, context.prefix, 0, 25)
  directSequence = (directSequence + 1) % 65536
  buffer.writeu16(packet, 25, directSequence)
  buffer.writef64(packet, 27, workspace:GetServerTimeNow())
  if not allowed(guard) then
    return false, "Deflect cancelado"
  end
  remote:FireServer(packet)
  if unreliable and unreliable:IsA("UnreliableRemoteEvent") then
    pcall(unreliable.FireServer, unreliable, packet)
    task.delay(0.03, resendDirect, epoch, remote, unreliable, guard, packet)
  end
  return true
end

-- input
local function configuredInput()
  local ability = abilityAPI.getDeflectAbility()
  if ability and type(ability.GetKeybindBySlotID) == "function" then
    local binding = ability:GetKeybindBySlotID()
    if binding then
      for index = 1, 2 do
        local value = index == 1 and binding.Key or binding.AlternateKey
        if typeof(value) == "EnumItem" and value.EnumType == Enum.KeyCode and value ~= Enum.KeyCode.Unknown then
          return value
        end
      end
    end
  end
  local keybindObject = native.load("Core", "KeybindObject", "KeybindObject")
  if keybindObject and type(keybindObject.Get) == "function" then
    local binding = keybindObject:Get("Blocking")
    if binding then
      for index = 1, 2 do
        local value = index == 1 and binding.Key or binding.AlternateKey
        if typeof(value) == "EnumItem" and value ~= Enum.KeyCode.Unknown then
          if value.EnumType == Enum.KeyCode then
            return value
          end
        end
      end
    end
  end
  return Enum.KeyCode.F
end
local function releaseInput(vim, input)
  vim:SendKeyEvent(false, input, false, game)
end
local function fireInput(guard)
  local input = configuredInput()
  inputService = inputService or game:GetService("VirtualInputManager")
  local vim = inputService
  if not allowed(guard) then
    return false, "Deflect cancelado"
  end
  vim:SendKeyEvent(true, input, false, game)
  task.defer(releaseInput, vim, input)
  return true
end

-- parry
local function dispatchParry(info, guard, context, native, checked)
  if checked then
    local input = game:GetService("UserInputService")
    if input and type(input.GetFocusedTextBox) == "function" and input:GetFocusedTextBox() then
      return false, "entrada de texto ativa"
    end
  end
  local method = native and "Deflect" or utils.getConfigValue("ClickMethod")
  if method == "Input" then
    return fireInput(guard)
  end
  if info.isTrainingArea() then
    if not allowed(guard) then
      return false, "Deflect cancelado"
    end
    local endpoint, camera = native.getRemote("training", "Block"), workspace.CurrentCamera
    if not endpoint or not endpoint:IsA("RemoteEvent") or not camera then
      return false, "bloqueio de treino indisponível"
    end
    endpoint:FireServer(camera.CFrame.Position, camera.CFrame.LookVector)
    return true
  end
  if method == "Direct" then
    return fireDirect(guard, context)
  end
  local ability = abilityAPI.getDeflectAbility()
  if not allowed(guard) then
    return false, "Deflect cancelado"
  end
  if not ability then
    return false, "Deflect não equipado ou indisponível"
  end
  if checked then
    local nativeBefore = ability.LastDeflectCallAt
    local before = abilityAPI.getDeflectCallStamp(ability)
    local clicks = type(ability.ClickInstances) == "table" and #ability.ClickInstances
    local result = ability:Deflect()
    if result == false then
      return false, "Deflect recusado pelo cliente"
    end
    if clicks and type(ability.ClickInstances) == "table" and #ability.ClickInstances <= clicks then
      return false, "Deflect recusado pelo limite de cliques"
    end
    local after = abilityAPI.getDeflectCallStamp(ability)
    if type(nativeBefore) == "number" or type(ability.LastDeflectCallAt) == "number" then
      if ability.LastDeflectCallAt == nativeBefore then
        return false, "Deflect recusado pelo cliente"
      end
      return true
    end
    if type(before) == "number" or type(after) == "number" then
      if after == before then
        return false, "Deflect recusado pelo cliente"
      end
    end
    return true
  end
  ability:Deflect()
  return true
end
function SendMethod.prepareParry(callerGuard)
  local owner, info, context = epoch, gameInfo, {}
  local function guard()
    return owner == epoch and gameInfo == info and allowed(callerGuard)
  end
  return function()
    if not info or owner ~= epoch or gameInfo ~= info then
      return false, "Remote não inicializado"
    end
    return dispatchParry(info, guard, context)
  end
end
function SendMethod.fireNativeParry(guard)
  return dispatchParry(gameInfo, guard, {}, true)
end
function SendMethod.fireParry(_flag, callerGuard)
  return SendMethod.prepareParry(callerGuard)()
end
function SendMethod.fireCheckedParry(guard)
  return dispatchParry(gameInfo, guard, {}, false, true)
end

-- abilities
function SendMethod.fireDark(eventId, cameraFrame)
  return send(gameInfo and abilityAPI.getDarkSealAbility(), config.DARK_METHOD, eventId, cameraFrame)
end
function SendMethod.fireFierce(guard)
  local owner = epoch
  local ability = gameInfo and abilityAPI.getFierceDeflectAbility()
  if owner ~= epoch or not gameInfo or not allowed(guard) then
    return false, "Fierce cancelado"
  end
  return send(ability, config.FIERCE_METHOD)
end
function SendMethod.fireDash()
  return send(gameInfo and abilityAPI.getDashAbility(), config.DASH_METHOD)
end
function SendMethod.teardown()
  epoch += 1
  native, inputService, gameInfo, utils = nil, nil, nil, nil
  abilityAPI = nil
  return true
end

-- module
return SendMethod
