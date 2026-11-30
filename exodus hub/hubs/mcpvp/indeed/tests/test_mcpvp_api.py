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
local call = function() return true end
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
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'action_confirmation.luau'
            path.write_text("local actionSource = " + json.dumps((ROOT / "hubs/mcpvp/actions/mcp_action.luau").read_text()) + "\n" + harness + source[start:end] + assertions)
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
for _, name in ipairs({ "onStopPvP", "onWindFeet", "onThrowPearl", "onPursue" }) do
  assert(type(controls[name]) == "function", name)
end
for _, name in ipairs({ "mcpaction", "mcpitemcycle", "mcpinput", "mcpcontrols" }) do
  assert(type(loaded[name].setup) == "function", name)
end
assert(loaded.config.defaults().MCAutoSword == true)
assert(loaded.config.defaults().MCAutoApple == false)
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
local foguete
for _, mini in ipairs(loaded.hubapi.getUIConfig().miniBalls) do
  if mini.key == "MCFoguete" then foguete = mini end
end
assert(foguete and foguete.visibleKey == nil and foguete.mobileOnly == false)
for _, page in ipairs(loaded.hubapi.getUIConfig().pages) do
  for _, section in ipairs(page.sections) do
    for _, component in ipairs(section.components or {}) do
      assert(component.key ~= "MCFoguete" and component.key ~= "MCFogueteBallVisible")
    end
  end
end
local nativeDependencies = loaded.permissions.resolve("mcpnative", loaded)
assert(type(nativeDependencies.Geometry.point) == "function")
for _, name in ipairs({ "mcpnative", "mcpmelee", "mcpmace", "mcpcombat", "mcptarget", "autopearl", "mcpinput" }) do
  assert(type(loaded.permissions.resolve(name, loaded).Geometry.swordMode) == "function", name)
end
""")

    def test_native_and_mace_consumed_apis_are_declared(self):
        bindings = {
            'mcpnative': {'geometry': 'Geometry', 'inventory': 'Inventory', 'bridge': 'Bridge',
                          'utils': 'Utils', 'actions': 'Actions'},
            'mcpmace': {'native': 'Native', 'geometry': 'Geometry', 'target': 'Target',
                        'inventory': 'Inventory', 'units': 'Units', 'utils': 'Utils', 'cycle': 'Cycle'},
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

    def test_native_air_client_api_without_hooks(self):
        runtime = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not runtime:
            self.skipTest('Luau runtime required')
        native = (ROOT / 'hubs/mcpvp/input/mcp_native.luau').read_text()
        geometry = (ROOT / 'hubs/mcpvp/game/mcp_geometry.luau').read_text()
        script = 'local bridgeSource = ' + json.dumps((ROOT / 'hubs/mcpvp/input/mcp_bridge.luau').read_text()) + '\n'
        script += r"""
local attributes, serverAttributes = {LocalGliding = true}, {Gliding = true}
local sent, writes, jumps = {}, {}, 0
local player = {}
function player:GetAttribute(key) return attributes[key] end
function player:SetAttribute(key, value) attributes[key] = value end
local remote = {}
function remote:FireServer(value)
  sent[#sent + 1] = value
end
local folder = {FindFirstChild = function(_, name) assert(name == "Glide"); return remote end}
local storage = {FindFirstChild = function(_, name) assert(name == "VoxelCombat"); return folder end}
local scriptObject = {Name = "VoxelAirMovement"}
local scripts = {FindFirstChild = function(_, name) return name == scriptObject.Name and scriptObject end}
scriptObject.Parent = scripts
function player:FindFirstChild(name) return name == "PlayerScripts" and scripts end
local air = function() end
local state = {[36] = player, [37] = true, [38] = 1, [39] = remote, [45] = false}
local host = {get_signal_cons = function() return {{Function = air}} end, debug = {
  getupvalue = function(fn, index)
    assert(fn == air)
    if index > 53 then error("out of bounds") end
    return "upvalue" .. index, state[index]
  end,
  setupvalue = function(fn, index, value)
    assert(fn == air)
    writes[#writes + 1] = index
    state[index] = value
  end,
  info = function(fn, mode) assert(fn == air and mode == "s"); return "Players.Local.PlayerScripts.VoxelAirMovement" end,
}}
local chunk = assert(loadstring(bridgeSource))
setfenv(chunk, setmetatable({
  game = {GetService = function(_, name)
    if name == "ReplicatedStorage" then return storage end
    assert(name == "RunService"); return {PreSimulation = {}}
  end},
  getgenv = function() return host end,
  getfenv = function(fn) return fn and {} or host end,
  typeof = function(value) return value == scriptObject and "Instance" or type(value) end,
}, {__index = getfenv()}))
local bridge = chunk()
bridge.setup({Utils = {getLocalPlayer = function() return player end}})
assert(bridge.get("air") == air) -- source path fallback, alternate connection API, no hookfunction
assert(bridge.upvalues(air)[45] == false) -- name, false must retain the boolean
assert(bridge.writeUpvalue(air, 45, true))
assert(state[45] == true)
state[45] = false
writes = {}
local Geometry = {}
"""
        script += geometry[geometry.index('function Geometry.gliding('):geometry.index('function Geometry.grounded(')]
        script += r"""
local geometry = Geometry
local Native = {blocked = function() return false end}
local dispatching, dispatchUntil
local controller = {BeginTouch = function(action) assert(action == "Jump"); jumps += 1; return true end,
  EndTouch = function(action) assert(action == "Jump") end}
local human = {}
local snap = {player = player, now = 2, humanoid = human, character = {
  GetAttribute = function(_, key) return serverAttributes[key] end,
}}
"""
        script += native[native.index('function Native.setGliding('):native.index('function Native.smash(')]
        script += r"""
assert(Native.stopGlide(snap))
assert(jumps == 1 and human.Jump == true)
assert(state[37] == false and state[38] == snap.now and state[45] == true)
assert(writes[1] == 45 and sent[1] == false)
assert(attributes.LocalGliding == false and serverAttributes.Gliding == true)
assert(not geometry.gliding(snap)) -- native local acknowledgement overrides older replication
assert(Native.setGliding(snap, true))
assert(state[37] == true and attributes.LocalGliding == true and sent[2] == true)
local count = #writes
state[39] = {} -- incompatible layout must fail before touching any upvalue
assert(not Native.setGliding(snap, false))
assert(#writes == count and #sent == 2)
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'native_air_api.luau'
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
