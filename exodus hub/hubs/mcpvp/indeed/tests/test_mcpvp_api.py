"""Reuse internal API contract checks for the MCPvP integration."""
from pathlib import Path
import sys
import unittest
import os
import re
import json
import shutil
import subprocess
import tempfile
ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / 'indeed/tests'))
import test_api_contracts as contracts
from manifests import manifest

class MCPvPContracts(contracts.InternalAPIContracts):
    @classmethod
    def setUpClass(cls):
        original = contracts.MANIFEST
        try:
            contracts.MANIFEST = manifest(universal=False, hub_id='mcpvp')
            cls.contracts = contracts.load_contracts()
        finally:
            contracts.MANIFEST = original

    def test_organizer_confirms_before_marking_kit_used(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/inventory/mcp_organizer.luau').read_text()
        script = 'local source = ' + json.dumps(source, ensure_ascii=False) + '\n' + r"""
local organizer = assert(loadstring(source))()
local backpack = {}
local function character()
  return {GetAttribute = function(_, key) if key == "EquippedClass" then return "sword" end end}
end
local char = character()
local function tool(name)
  return {Name = name, Parent = backpack, GetAttribute = function() return nil end}
end
local sword, extra = tool("Sword"), tool("Extra")
local slots = {[1] = extra, [2] = sword}
local observer, enabled, arranged, errors = nil, true, 0, 0
local inv = {
  slots = function() return slots end,
  manual = function() return false end,
  open = function() return true end,
  close = function() return true end,
  pending = function() return false end,
  step = function() end,
  arrange = function(_, order)
    assert(order[1] == sword and order[2] == extra, "optional/overflow slot must preserve every item")
    arranged += 1
    slots = table.clone(order)
    return true
  end,
  offhand = function() error("unexpected offhand request") end,
}
local options = {
  get = function(key) if key == "MCAutoOrganize" then return enabled end end,
  observe = function(_, callback) observer = callback; return {} end,
}
local deps = {
  Inventory = inv, Supplies = {rebase = function() end}, Options = options,
  Utils = {recordError = function() errors += 1 end},
  Lifetime = {scope = function() return {add = function() end, destroy = function() end} end},
  Layouts = {value = {version = 1, slotBase = 0, slotCount = 36, kits = {sword = {
    slots = {{slot = 0, match = {name = "Sword"}}, {slot = 1, match = {name = "Optional"}, optional = true}},
    overflow = {},
  }}}},
}
assert(organizer.setup(deps))
local snap = {character = char, player = {FindFirstChild = function() return backpack end}, selection = 0, now = 0}
local function step(now) snap.now = now; return organizer.step(snap, true) end
assert(not step(0))
assert(step(0.31) and organizer.busy())
-- The attempt expires before arrangement, but must not permanently consume the kit.
assert(not step(7) and errors == 1 and arranged == 0)
assert(not step(10.1))
assert(step(10.5))
assert(step(10.6) and arranged == 1)
assert(not step(10.7) and not organizer.busy())
-- A confirmed kit remains one-shot per session, even after a respawn.
snap.character = character()
assert(not step(11) and not step(12) and arranged == 1)
enabled = false; observer({MCAutoOrganize = false})
enabled = true; observer({MCAutoOrganize = true})
assert(not step(13) and step(13.4))
assert(step(13.5) and arranged == 2)
assert(not step(13.6))
organizer.teardown()
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'organizer.luau'
            path.write_text(script, encoding='utf-8')
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_kit_layout_identifiers_match_native_items(self):
        data = json.loads((ROOT / 'hubs/mcpvp/inventory/mcp_layouts.data.json').read_text())
        self.assertEqual(set(data['kits']), {'sword', 'mace', 'spearmace', 'archer', 'crystal', 'tnt', 'elytra'})
        for preset in data['kits'].values():
            slots = [entry['slot'] for entry in preset['slots']] + preset['overflow']
            self.assertEqual(len(slots), len(set(slots)))
            self.assertTrue(all(0 <= slot < 36 for slot in slots))
        self.assertIn({'name': 'Bow'}, [entry.get('match') for entry in data['kits']['archer']['slots']])
        self.assertIn({'ClassItem': 'SwapChestplate'}, [entry.get('match') for entry in data['kits']['elytra']['slots']])

    def test_collision_adapter_cleanup_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/noclip_adapter.luau').read_text()
        script = 'local source = ' + json.dumps(source, ensure_ascii=False) + '\n' + r"""
local native = { Resolve = function(...) return ... end }
local base = native.Resolve
local storage = { FindFirstChild = function() return {} end }
local game = { GetService = function(_, name)
  if name == "ReplicatedStorage" then return storage end
  return { LocalPlayer = {} }
end }
local loader = assert(loadstring(source))
setfenv(loader, setmetatable({game = game, require = function() return native end}, {__index = getfenv()}))
local adapter = loader()
local dependencies = {
  Noclip = {isEnabled = function() return false end},
  Utils = {recordError = function() error("unexpected setup failure") end},
}
assert(adapter.setup(dependencies))
local installed = native.Resolve
assert(installed ~= base)
local external = function(...) return installed(...) end
native.Resolve = external
assert(adapter.teardown())
assert(native.Resolve == external) -- preserve a later owner's wrapper
assert(installed(11, 22) == 11) -- retained callbacks still delegate after teardown
assert(adapter.teardown())
assert(adapter.setup(dependencies))
assert(installed(33, 44) == 33) -- a new setup cannot revive a retired callback
assert(adapter.teardown())
assert(native.Resolve == external)
assert(external(55, 66) == 55)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'collision_cleanup_api.luau'
            path.write_text(script)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_native_action_confirmation(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/input/mcp_native.luau').read_text()
        start = source.index('function Native.useState(')
        end = source.index('function Native.attack(', start)
        harness = r"""
local Native = {}
local pendingAttacks = {}
local geometry = {swordMode = function() return false end, stats = function() return {type = "mace"} end}
local lastAttack = -math.huge
local dispatchAccepted = true
local attackClock = {attack = function() end}
local call = function() return dispatchAccepted end
local actions = assert(loadstring(actionSource))()
local workspace = {GetServerTimeNow = function() return 100 end}
local count, effect, swing = 5, 120, 0
local character = {}
local tool = {Parent = character}
function tool:GetAttribute(key)
  if key == "Count" then return count end
end
function character:GetAttribute(key)
  if key == "Effect_strength" then return effect end
  if key == "LocalAttackSwing" then return swing end
end
function character:FindFirstChildOfClass() return tool end
"""
        assertions = r"""
local snap = {character = character, now = 10}
local action = actions.create(snap, "use", {tool = tool})
Native.use = function() swing += 1; return false, true end
assert(Native.beginUse(snap, action, nil))
assert(Native.useState(snap, action) == nil)
snap.now = 11
assert(Native.useState(snap, action) == nil)
count = 4
assert(Native.useState(snap, action) == true)
action = actions.create(snap, "potion", {tool = tool})
assert(Native.beginUse(snap, action, nil, "strength"))
assert(Native.useState(snap, action, "strength") == nil)
count = 3
assert(Native.useState(snap, action, "strength") == nil)
effect = 140
assert(Native.useState(snap, action, "strength") == true)
action = actions.create(snap, "use", {tool = tool})
assert(Native.beginUse(snap, action, nil))
snap.now = 14
assert(Native.useState(snap, action) == false)
assert(Native.useState({character = {}, now = 14}, action) == false)
action = actions.create(snap, "use", {tool = tool})
Native.use = function() return false end
assert(not Native.beginUse(snap, action, nil))
assert(action.requestAt == nil)
Native.face = function() return true end
assert(submitAttack(snap, nil, nil, "mace"))
assert(Native.attackPending(snap))
assert(not submitAttack(snap, nil, nil, "mace")) -- native throttle
snap.now += 0.07
assert(submitAttack(snap, nil, nil, "mace")) -- an outstanding acknowledgement is not an input lock
assert(#pendingAttacks == 2)
assert(Native.attackFeedback(snap, false).confirmed == true)
assert(#pendingAttacks == 1)
snap.now += 2
assert(not Native.attackPending(snap))
dispatchAccepted = false
local sent, operation = submitAttack(snap, nil, nil, "mace")
assert(sent == false and operation == nil)
assert(not Native.attackPending(snap)) -- a rejected command is not pending feedback
dispatchAccepted = true
assert(submitAttack(snap, nil, nil, "mace")) -- retry did not consume a native input interval
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'action_confirmation.luau'
            path.write_text("local actionSource = " + json.dumps((ROOT / "hubs/mcpvp/actions/mcp_action.luau").read_text()) + "\n" + harness + source[start:end] + assertions)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_native_attack_dispatch_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/input/mcp_native.luau').read_text()
        helpers = source[source.index('local function attackValues('):source.index('local function call(')]
        harness = r"""
local remote, values = {}, nil
local bridge = {upvalues = function() return values end}
local storage = {FindFirstChild = function(_, name)
  assert(name == "VoxelCombat")
  return {FindFirstChild = function(_, key) assert(key == "Attack"); return remote end}
end}
"""
        assertions = r"""
local fn = function() end
assert(attackValues(fn) == nil)
values = {clock = 1, sequence = 0}
assert(attackValues(fn) == nil) -- unrelated closures cannot prove dispatch
values = {remote = remote, sequence = 0, clock = 10.1}
local before = attackValues(fn)
values.clock = 10.2
assert(attackSent(before, attackValues(fn)) == false) -- a local clock is not a submitted request
values.sequence = 1
assert(attackSent(before, attackValues(fn)) == true)
assert(before.sequence == 0) -- executor tables may be reused between reads
assert(attackSent(nil, attackValues(fn)) == nil)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'native_dispatch_api.luau'
            path.write_text(harness + helpers + assertions)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_native_auto_suspension_cleanup_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/input/mcp_bridge.luau').read_text()
        harness = r"""
local Bridge
local function instance(name, parent, class)
  return {Name = name, Parent = parent, instance = true, IsA = function(_, value) return value == class end}
end
local scripts, storage, heartbeat = {}, {}, {}
local player = instance("LocalPlayer", nil, "Player")
function player:FindFirstChild(name) assert(name == "PlayerScripts"); return scripts end
local combatSource = instance("VoxelCombatClient", scripts, "LocalScript")
local controllerSource = instance("ControllerInput", storage, "ModuleScript")
local chargeSource = instance("HeldItemFov", storage, "ModuleScript")
local controller, charge = {InputBegan = {}}, {}
local emitter = instance("InputBegan", nil, "BindableEvent")
emitter.Event = controller.InputBegan
local function attack() end
local function smash() end
local function maceLoop() return Bridge.isAutomaticAttack() end
local function chargeLoop() return Bridge.isAutomaticAttack() end
local function repeatLoop() return Bridge.isAutomaticAttack() end
local function navigation() return Bridge.isAutomaticAttack() end
local function manualInput() return Bridge.isAutomaticAttack() end
local function beginTouch() end
for _, fn in ipairs({maceLoop, chargeLoop, manualInput}) do
  setfenv(fn, setmetatable({script = combatSource}, {__index = getfenv()}))
end
for _, fn in ipairs({repeatLoop, navigation, beginTouch}) do
  setfenv(fn, setmetatable({script = controllerSource}, {__index = getfenv()}))
end
local values = {
  [maceLoop] = {player, controller, smash, attack},
  [chargeLoop] = {controller, charge, attack},
  [repeatLoop] = {player, controller, {}, emitter},
  [navigation] = {controller, {}},
  [manualInput] = {controller, charge, attack, 10, 11},
  [beginTouch] = {controller, {}, emitter},
}
local function connection(fn, rejects)
  local item = {Function = fn, Enabled = true, enables = 0, disables = 0}
  function item:Disable()
    self.disables += 1
    if rejects then return false end
    self.Enabled = false
  end
  function item:Enable() self.enables += 1; self.Enabled = true end
  return item
end
local maceConnection, chargeConnection, repeatConnection = connection(maceLoop), connection(chargeLoop, true), connection(repeatLoop)
local menuConnection = connection(navigation)
local connections = {maceConnection, chargeConnection, menuConnection}
local objects = {manualInput, beginTouch, navigation, chargeLoop, repeatLoop}
local hooks, originals = {}, {}
local executor = {
  getupvalues = function(fn) return values[fn] end,
  getconnections = function(signal) assert(signal == heartbeat); return connections end,
  getgc = function() return objects end,
  hookfunction = function(fn, replacement)
    hooks[fn] = replacement
    local original = function(...) return fn(...) end
    originals[fn] = originals[fn] or original
    return original
  end,
}
function storage:FindFirstChild(name)
  if name == "ControllerInput" then return controllerSource end
  if name == "HeldItemFov" then return chargeSource end
end
local environment = setmetatable({
  game = {GetService = function(_, name)
    if name == "ReplicatedStorage" then return storage end
    assert(name == "RunService"); return {Heartbeat = heartbeat}
  end},
  typeof = function(value) return type(value) == "table" and value.instance and "Instance" or type(value) end,
  getgenv = function() return executor end,
  require = function(source) return source == controllerSource and controller or charge end,
}, {__index = getfenv()})
local chunk = assert(loadstring(source))
setfenv(chunk, environment)
Bridge = chunk()
Bridge.setup({Utils = {getLocalPlayer = function() return player end}})
Bridge.get = function(key) return key == "attack" and attack or key == "autoSmash" and smash or nil end
local function scope()
  local item = {alive = true, callbacks = {}}
  function item.add(fn) item.callbacks[#item.callbacks + 1] = fn end
  function item.destroy()
    if not item.alive then return end
    item.alive = false
    for index = #item.callbacks, 1, -1 do item.callbacks[index]() end
  end
  return item
end
local lifetime = scope()
assert(Bridge.suspendAuto(lifetime))
local state = Bridge.autoState()
assert(state.ready and state.mace and state.charged and state.repeated)
assert(maceConnection.Enabled == false)
assert(hooks[chargeLoop] and hooks[repeatLoop]) -- callback fallback when connections are unavailable or reject Disable
assert(hooks[manualInput] == nil and hooks[beginTouch] == nil and hooks[navigation] == nil)
assert(menuConnection.Enabled and menuConnection.disables == 0)
assert(chargeLoop() == true and manualInput() == false)
assert(Bridge.suspendAuto(lifetime)) -- retained GC hooks remain confirmed between scans
-- Executor hooks may replace debug names/environments. Keep the identified origin.
setfenv(chargeLoop, {})
connections[#connections + 1] = repeatConnection
maceConnection.Enabled = true
assert(Bridge.suspendAuto(lifetime))
assert(maceConnection.Enabled == false and repeatConnection.Enabled == false)
lifetime.destroy()
assert(maceConnection.Enabled and repeatConnection.Enabled)
assert(maceConnection.enables == 1 and repeatConnection.enables == 1)
assert(menuConnection.enables == 0)
assert(hooks[chargeLoop] == originals[chargeLoop] and hooks[repeatLoop] == originals[repeatLoop])
assert(chargeLoop() == false)
Bridge.teardown(); Bridge.teardown(); lifetime.destroy()
assert(maceConnection.enables == 1 and repeatConnection.enables == 1)
connections, objects = {}, {}
local partial = scope()
local ready, reason = Bridge.suspendAuto(partial)
assert(not ready and reason:find("charged") and reason:find("repeated"))
assert(Bridge.autoState().ready == false) -- one successful hook is not full suppression
Bridge.teardown(); partial.destroy()
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'native_auto_cleanup_api.luau'
            path.write_text('local source = ' + json.dumps(source) + '\n' + harness)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_weapon_charge_clock_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/input/mcp_attackclock.luau').read_text()
        script = 'local source = ' + json.dumps(source) + '\n' + r"""
local clock = assert(loadstring(source))()
clock.setup({Geometry = {stats = function(tool) return {speed = tool and tool.speed or 4} end}})
local sword, axe, spear, wind = {speed = 1.6}, {speed = 0.8}, {speed = 1 / 1.05}, {}
local snap = {character = {}, tool = sword, now = 0}
assert(clock.value(snap) == 1)
clock.attack(snap)
assert(clock.value(snap) == 0)
snap.now = 0.5
assert(math.abs(clock.value(snap) - 0.8) < 1e-9)
snap.now, snap.tool = 2, axe
assert(clock.value(snap) == 1) -- native swap grace carries the charged previous weapon
assert(math.abs(clock.value(snap, 0.3) - 0.24) < 1e-9) -- jump planning must account for grace expiring
snap.now = 3.25
assert(clock.value(snap) == 1)
clock.attack(snap)
snap.now = 3.75
assert(math.abs(clock.value(snap) - 0.4) < 1e-9)
axe.speed = 1
assert(math.abs(clock.value(snap) - 0.5) < 1e-9) -- live attack-speed changes
snap.now, snap.tool = 5, wind
clock.observe(snap)
snap.now, snap.tool = 5.02, spear
assert(clock.value(snap) == 1) -- a use animation is not a weapon attack
clock.attack(snap)
assert(clock.value(snap) == 0)
snap.now = 6.07
assert(clock.value(snap) > 0.999999)
snap.now, snap.tool = 8, wind
clock.observe(snap)
snap.now, snap.tool = 8.1, spear
assert(math.abs(clock.value(snap) - 0.4) < 1e-9) -- the expired earlier swap cannot borrow the sword's old full charge
assert(clock.value(snap, 0.1) < 0.1) -- after this swap's grace only the spear's own clock applies
clock.reset(); clock.reset()
assert(clock.value({character = {}, now = 0, tool = sword}) == 1)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'weapon_charge_api.luau'
            path.write_text(script)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_shared_runtime_and_game_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        sys.path.insert(0, str(ROOT / 'indeed/checks'))
        from runtime_api import smoke
        smoke(runtime, hub_id='mcpvp', assertions="""
local controls = loaded.hubapi.getControls()
for _, name in ipairs({ "onStopPvP", "onWindFeet", "onThrowPearl", "onPursue", "onSpearLunge", "onBreakBlock" }) do
  assert(type(controls[name]) == "function", name)
end
for _, name in ipairs({ "mcpaction", "mcpitemcycle", "mcpinput", "mcpcontrols", "mcpspear", "mcpmining" }) do
  assert(type(loaded[name].setup) == "function", name)
end
assert(loaded.config.defaults().MCAutoSword == true)
assert(loaded.config.defaults().MCTotemNoInventory == false)
assert(loaded.config.defaults().MiniUIsAllowed == true)
assert(loaded.config.defaults().MCAutoOrganize == false)
assert(loaded.config.defaults().MCOrganizeMace == "Wind Burst")
assert(loaded.config.validatePatch({ MCAutoOrganize = true, MCOrganizeMace = "Breach" }))
assert(not loaded.config.validatePatch({ MCOrganizeMace = "unknown" }))
local organizerDependencies = loaded.permissions.resolve("mcporganizer", loaded)
assert(type(organizerDependencies.Inventory.arrange) == "function")
assert(type(organizerDependencies.Layouts.value.kits.sword) == "table")
assert(type(organizerDependencies.Layouts.value.kits.mace) == "table")
assert(type(organizerDependencies.Layouts.value.kits.spearmace) == "table")
assert(loaded.config.describe("MCAutoApple") == nil)
assert(loaded.config.describe("MCMaceWindSwap") == nil)
assert(loaded.config.defaults().MCBreakBlockBallVisible == false)
assert(type(loaded.permissions.resolve("mcpcombat", loaded).Mining.step) == "function")
assert(type(loaded.permissions.resolve("mcpinput", loaded).Mining.busy) == "function")
assert(type(loaded.permissions.resolve("mcpmining", loaded).Bridge.get) == "function")
assert(loaded.config.defaults().MCSpearReturnMace == true)
assert(loaded.config.defaults().MCMaceCombo == true)
assert(loaded.config.validatePatch({MCMaceCombo = false}))
assert(type(loaded.permissions.resolve("mcpmace", loaded).Native.equipCombat) == "function")
assert(loaded.config.validatePatch({ MCSpearReturnMace = false, MCSpearMaceKind = "Breach" }))
assert(type(loaded.permissions.resolve("mcpspear", loaded).Native.lunge) == "function")
assert(loaded.config.describe("MCFreeControls") == nil)
assert(controls.onRecoverControls == nil)
assert(type(loaded.permissions.resolve("mcpsurvival", loaded).Controls.moving) == "function")
for _, mini in ipairs(loaded.hubapi.getUIConfig().miniBalls) do
  local lockKey = mini.scaleKey .. "Locked"
  local descriptor = loaded.config.describe(lockKey)
  assert(descriptor and descriptor.kind == "boolean" and descriptor.scope == "mcpvp")
  assert(loaded.config.defaults()[lockKey] == false)
  assert(loaded.config.validatePatch({ [lockKey] = true }))
end
local miniKeys = {}
for _, mini in ipairs(loaded.hubapi.getUIConfig().miniBalls) do
  assert(type(mini.title) == "string" and mini.title:match("%S"))
  assert(type(mini.label) == "string" and mini.label:match("%S"))
  assert(type(mini.description) == "string" and mini.description:match("%S"), mini.id)
  assert(mini.ability == (mini.key or mini.action))
  assert(type(loaded.hubapi.getAbilityAvailability(mini.ability)) == "boolean")
  miniKeys[mini.visibleKey] = true
end
assert(type(loaded.permissions.resolve("mcpnative", loaded).AttackClock.value) == "function")
local nativeDependencies = loaded.permissions.resolve("mcpnative", loaded)
assert(type(nativeDependencies.Geometry.point) == "function")
for _, name in ipairs({ "mcpnative", "mcpmelee", "mcpmace", "mcpcombat", "mcptarget", "autopearl", "mcpinput" }) do
  assert(type(loaded.permissions.resolve(name, loaded).Geometry.swordMode) == "function", name)
end
""")

    def test_reserve_combat_equip_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/input/mcp_native.luau').read_text()
        helper = source[source.index('function Native.equipCombat('):source.index('function Native.restore(')]
        script = r"""
local Native = {}
local backpack, char, expected, dispatching, itemLock = {}, {}, nil, false, nil
local held, manual, equipped, hotbar = nil, false, 0, 0
local reserve = {Parent = backpack, kind = "mace"}
local axe = {Parent = backpack, kind = "axe"}
local unowned = {Parent = {}, kind = "mace"}
local slots = {[14] = reserve, [2] = axe, [15] = unowned}
local inventory = {slots = function() return slots end, manual = function() return manual end}
local geometry = {stats = function(tool) return {type = tool and tool.kind} end}
local player = {FindFirstChild = function() return backpack end}
local attackClock = {observe = function() end}
function char:FindFirstChildOfClass() return held end
local snap = {character = char, humanoid = {EquipTool = function(_, tool)
  equipped += 1; held = tool; tool.Parent = char
end}}
function Native.equip(_, tool) hotbar += 1; return tool == axe end
""" + helper + r"""
assert(Native.equipCombat(snap, reserve))
assert(equipped == 1 and hotbar == 0 and snap.tool == reserve and expected == reserve)
assert(slots[14] == reserve and slots[2] == axe) -- reserve selection does not rearrange the hotbar
assert(Native.equipCombat(snap, reserve) and equipped == 1)
slots[14] = nil
assert(Native.equipCombat(snap, reserve) and equipped == 1) -- actual ownership survives an incomplete slot cache
assert(Native.equipCombat(snap, axe) and hotbar == 1)
assert(not Native.equipCombat(snap, unowned))
manual = true
assert(not Native.equipCombat(snap, reserve))
manual = false
itemLock = {character = char, tool = axe}
assert(not Native.equipCombat(snap, reserve))
itemLock = nil; dispatching = true
assert(not Native.equipCombat(snap, reserve))
assert(not Native.equipCombat(snap, nil))
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'reserve_equip_api.luau'
            path.write_text(script)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_target_weapon_context_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/combat/mcp_target.luau').read_text()
        script = 'local source = ' + json.dumps(source) + '\n' + r"""
local players = {}
local own = {GetAttribute = function() end}
local human = {Health = 20}
local root = {Position = 0}
local other = {Parent = {}, GetAttribute = function() end}
function other:FindFirstChild(name) return name == "HumanoidRootPart" and root end
function other:FindFirstChildOfClass(name) return name == "Humanoid" and human end
local player = {Character = other, Parent = players}
local snap = {character = own, root = root, humanoid = human, now = 1, tool = "mace"}
local environment = setmetatable({game = {GetService = function() return players end}}, {__index = getfenv()})
local chunk = assert(loadstring(source)); setfenv(chunk, environment)
local target = chunk()
target.setup({
  Geometry = {allowed = function() return true end,
    swordMode = function(current) return current.tool == "sword" or current.tool == "groundBreach" end,
    stats = function(tool) return {type = tool == "groundBreach" and "mace" or tool} end},
  Native = {snapshot = function() return snap end}, Units = {distance = function() return 1 end},
  Options = {tuning = {focusRangeBlocks = 10}},
  Aim = {reset = function() end, looking = function() return true end},
})
local mace = assert(target.engage(snap, {player = player, character = other}, "mace"))
assert(target.current(snap).mode == "mace")
assert(target.confirmed(snap, "mace") == nil) -- submission is not a confirmed hit
snap.tool = "sword"
target.observe(snap)
assert(target.current(snap) == nil and target.near(snap) == nil)
assert(target.state() == "idle") -- equipping a Sword cannot convert the Mace context
snap.now = 1.1
target.hit(snap.now, false, {mode = "mace", target = mace})
assert(target.confirmed(snap, "mace").character == other)
assert(target.current(snap) == nil) -- delayed Mace feedback still grants no Sword permission
local sword = assert(target.engage(snap, {player = player, character = other}, "melee"))
assert(sword.mode == "melee" and sword.id ~= mace.id)
assert(mace.mode == "mace") -- candidate caching must not alias contexts
assert(target.current(snap).id == sword.id)
snap.tool = "mace"
assert(target.current(snap).id == mace.id)
assert(target.confirmed(snap, "melee") == nil)
target.hit(1.2, true, {mode = "melee", target = sword})
assert(target.confirmed(snap, "melee") == nil) -- rejected feedback cannot confirm a context
assert(target.confirmed(snap, "mace").id == mace.id)
snap.tool = "groundBreach"
assert(target.current(snap).id == sword.id) -- mode follows the combat API, not just the item's type
snap.tool = "spear"
assert(target.current(snap).id == mace.id)
target.reset()
assert(target.current(snap) == nil and target.confirmed(snap, "mace") == nil)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'target_context_api.luau'
            path.write_text(script)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_native_and_mace_consumed_apis_are_declared(self):
        bindings = {
            'mcpnative': {'geometry': 'Geometry', 'inventory': 'Inventory', 'bridge': 'Bridge',
                          'utils': 'Utils', 'actions': 'Actions', 'attackClock': 'AttackClock'},
            'mcpmace': {'native': 'Native', 'geometry': 'Geometry', 'target': 'Target',
                        'inventory': 'Inventory', 'units': 'Units', 'utils': 'Utils', 'cycle': 'Cycle'},
            'mcpspear': {'native': 'Native', 'geometry': 'Geometry', 'target': 'Target',
                         'inventory': 'Inventory', 'actions': 'Actions', 'utils': 'Utils'},
            'mcpmining': {'native': 'Native', 'bridge': 'Bridge', 'inventory': 'Inventory',
                          'actions': 'Actions', 'cycle': 'Cycle', 'utils': 'Utils'},
        }
        for name, aliases in bindings.items():
            module = self.contracts[name]
            for variable, alias in aliases.items():
                consumed = set(re.findall(r'\b' + variable + r'\.(\w+)\s*\(', module['source']))
                declared = set(module['methods'].get(alias, []))
                self.assertFalse(consumed - declared, f'{name}.{alias}: undeclared {sorted(consumed - declared)}')

    def test_action_result_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/actions/mcp_action.luau').read_text()
        script = 'local source = ' + json.dumps(source) + '\n' + r"""
local Action = assert(loadstring(source))()
local snap = {character = {}, selection = 1, now = 0}
local pending = Action.create(snap, "use")
assert(Action.submit(pending, snap, 1))
assert(not Action.submit(pending, snap, 1))
assert(Action.resolve(pending, snap, nil) == nil)
snap.now = 1
assert(Action.resolve(pending, snap, nil) == false)
assert(pending.status == "timed_out")
assert(Action.resolve(pending, snap, true) == false) -- late evidence cannot rewrite an outcome
local cancelled = Action.create(snap, "use")
assert(Action.submit(cancelled, snap, 1))
snap.selection = 2
assert(Action.resolve(cancelled, snap, true) == false)
assert(cancelled.status == "cancelled")
local confirmed = Action.create(snap, "use")
assert(Action.submit(confirmed, snap, 1))
assert(Action.resolve(confirmed, snap, true))
Action.cancel(confirmed, 3)
assert(confirmed.status == "confirmed")
for i = 1, 40 do Action.cancel(Action.create(snap, "use"), i) end
local history = Action.history()
assert(#history == 32)
history[1] = nil
assert(#Action.history() == 32)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'action_api.luau'
            path.write_text(script)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_item_cycle_confirmation_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        sources = {name: (ROOT / 'hubs/mcpvp/actions' / file).read_text()
                   for name, file in [('actionSource', 'mcp_action.luau'), ('cycleSource', 'mcp_itemcycle.luau')]}
        script = '\n'.join('local ' + name + ' = ' + json.dumps(value, ensure_ascii=False) for name, value in sources.items()) + r"""
local actions = assert(loadstring(actionSource))()
local cycle = assert(loadstring(cycleSource))()
local sent, restored, proof, held = 0, 0, nil, false
local snap = {character = {}, selection = 1, now = 0, tool = {}}
local tool = {Parent = snap.character}
function tool:GetAttribute() return 3 end
local native = {
  equip = function() return true end,
  blocked = function() return false end,
  holdUse = function(_, value) held = value; return true end,
  appleDuration = function() return 1.6 end,
  restore = function() restored += 1; return true end,
  beginUse = function(current, action)
    assert(actions.submit(action, current, 3)); sent += 1; return true
  end,
  useState = function(current, action) return actions.resolve(action, current, proof) end,
}
cycle.setup({Native = native, Inventory = {manual = function() return false end, close = function() return true end},
  Actions = actions, Utils = {recordError = function() error("unexpected cleanup failure") end}})
local operation = cycle.create(snap, "potion", tool)
assert(not cycle.step(operation, snap, nil, true))
assert(operation.phase == "confirm" and sent == 1 and restored == 0)
for i = 1, 10 do assert(not cycle.step(operation, snap, nil, true)) end
assert(sent == 1 and restored == 0) -- no duplicate submissions while acknowledgement is outstanding
proof = true
assert(cycle.step(operation, snap, nil, true))
assert(operation.confirmed and operation.phase == "done" and restored == 1)
assert(cycle.step(operation, snap, nil, true) and restored == 1)
proof = nil
local timed = cycle.create(snap, "wind", tool)
assert(not cycle.step(timed, snap, nil, true))
snap.now = 4
assert(cycle.step(timed, snap, nil, true))
assert(timed.confirmed == false and timed.status == "timed_out")
local cancelled = cycle.create(snap, "apple", tool, {hold = true})
assert(not cycle.step(cancelled, snap, nil, true) and held)
snap.selection += 1
local before = restored
assert(cycle.step(cancelled, snap, nil, true))
assert(cancelled.status == "cancelled" and not held and restored == before)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'item_cycle_api.luau'
            path.write_text(script)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_block_units_api(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        source = (ROOT / 'hubs/mcpvp/game/mcp_units.luau').read_text()
        script = 'local source = ' + json.dumps(source) + '\n' + r"""
local Vector = {}
local meta = {}
function Vector.new(x, y, z) return setmetatable({X = x, Y = y, Z = z}, meta) end
meta.__index = function(v, key)
  if key == "Magnitude" then return math.sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) end
end
meta.__mul = function(v, n) return Vector.new(v.X*n, v.Y*n, v.Z*n) end
meta.__div = function(v, n) return Vector.new(v.X/n, v.Y/n, v.Z/n) end
meta.__sub = function(a, b) return Vector.new(a.X-b.X, a.Y-b.Y, a.Z-b.Z) end
local block = 4
local environment = setmetatable({
  Vector3 = Vector,
  game = {GetService = function(_, name)
    assert(name == "ReplicatedStorage")
    return {FindFirstChild = function(_, key) assert(key == "VoxelWeapons") return {} end}
  end},
  require = function() return {Block = block} end,
}, {__index = getfenv()})
local chunk = assert(loadstring(source))
setfenv(chunk, environment)
local units = chunk()
assert(units.setup() == true)
assert(units.toWorld(0.5) == 2 and units.toBlocks(2) == 0.5)
local converted = units.toWorld(Vector.new(0.5, -1.25, 2.75))
assert(converted.X == 2 and converted.Y == -5 and converted.Z == 11)
local restored = units.toBlocks(converted)
assert(restored.X == 0.5 and restored.Y == -1.25 and restored.Z == 2.75)
assert(units.distance(Vector.new(0, 0, 0), units.offset(3, 4, 0)) == 5)
block = 3.2
assert(units.setup() == true)
assert(math.abs(units.toBlocks(units.toWorld(0.125)) - 0.125) < 1e-12)
assert(math.abs(units.toWorld(0.125) - 0.4) < 1e-12)
block = 0
assert(units.setup() == true)
assert(math.abs(units.toWorld(1) - 3.2) < 1e-12)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'units_api.luau'
            path.write_text(script)
            result = subprocess.run([runtime, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_game_luau_syntax_and_globals(self):
        compiler = os.environ.get('LUAU_COMPILE_BIN') or shutil.which('luau-compile')
        analyzer = os.environ.get('LUAU_ANALYZE_BIN') or shutil.which('luau-analyze')
        if not compiler or not analyzer:
            self.skipTest('Luau compiler and analyzer required')
        paths = [ROOT / path for _, path in manifest(universal=False, hub_id='mcpvp')
                 if path.startswith('hubs/mcpvp/')]
        for path in paths:
            with self.subTest(path=str(path.relative_to(ROOT))):
                result = subprocess.run([compiler, '--null', str(path)], capture_output=True, text=True, timeout=30)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        allowed = set(json.loads((ROOT / 'indeed/checks/roblox-globals.json').read_text()))
        result = subprocess.run([analyzer, *map(str, paths)], capture_output=True, text=True, timeout=60)
        self.assertIn(result.returncode, (0, 1), result.stdout + result.stderr)
        errors = []
        for line in (result.stdout + result.stderr).splitlines():
            match = re.search(r"Unknown global '([^']+)'", line)
            if match and match[1] not in allowed:
                errors.append(line)
        self.assertEqual(errors, [], '\n'.join(errors))

    def test_manifest_has_unique_existing_modules(self):
        entries = manifest(universal=False, hub_id='mcpvp')
        self.assertEqual(len(entries), len(self.contracts))
        self.assertEqual(len(entries), len({name for name, _ in entries}))
        for _, path in entries:
            self.assertTrue((ROOT / path).is_file(), path)

if __name__ == '__main__':
    unittest.main()
