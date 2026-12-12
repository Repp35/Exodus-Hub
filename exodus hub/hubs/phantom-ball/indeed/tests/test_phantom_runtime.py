from pathlib import Path
import importlib.util
import json
import os
import shutil
import subprocess
import unittest
import re
ROOT = Path(__file__).resolve().parents[4]
HUB = ROOT / 'hubs/phantom-ball'

def helper():
    spec = importlib.util.spec_from_file_location('runtime_api', ROOT / 'indeed/checks/runtime_api.py')
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    return module

class PhantomRuntime(unittest.TestCase):
    def test_optional_permissions(self):
        result = subprocess.run(['python3', str(ROOT / 'indeed/tools/check_permissions.py'), '--hub', 'phantom-ball'], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_phantom_api_loading(self):
        binary = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not binary: self.skipTest('Luau required')
        helper().smoke(binary, hub_id='phantom-ball', assertions='assert(type(loaded.gameinfo.getGameContext()) == "table")')

    def test_consumed_dependency_members_are_declared(self):
        binary = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not binary: self.skipTest('Luau required')
        checks = []
        for path in sorted(HUB.rglob('*.luau')):
            if 'indeed' in path.relative_to(HUB).parts: continue
            source = path.read_text()
            body = source.split('.__contract =', 1)[0]
            bindings = set()
            for match in re.finditer(r'(?m)^\s*(?:local\s+)?(\w+(?:\s*,\s*\w+)*)\s*=\s*([^\n]+)', body):
                names = [name.strip() for name in match[1].split(',')]
                values = [value.strip() for value in match[2].split(',')]
                if len(names) != len(values): continue
                for name, value in zip(names, values):
                    dependency = re.fullmatch(r'deps\.(\w+)', value)
                    if dependency: bindings.add((name, dependency[1]))
            members = {(alias, member) for name, alias in bindings for member in re.findall(r'\b' + re.escape(name) + r'\.(\w+)', body)}
            members.update(re.findall(r'\bdeps\.(\w+)\.(\w+)', body))
            module = path.stem.replace('_', '')
            for alias, member in sorted(members):
                label = f'{path.relative_to(HUB)}: {alias}.{member}'
                checks.append('''do
  local module, alias, member = loaded[%s], %s, %s
  if module.__contract.requires[alias] then
    local view = loaded.permissions.resolve(%s, loaded)[alias]
    local ok, value = pcall(function() return view[member] end)
    assert(ok and value ~= nil, %s .. " is missing from its dependency contract")
  end
end''' % tuple(map(json.dumps, (module, alias, member, module, label))))
        self.assertGreater(len(checks), 100, 'Dependency audit did not discover the integration APIs')
        helper().smoke(binary, hub_id='phantom-ball', assertions='\n'.join(checks))

    def test_native_module_loading_has_one_boundary(self):
        for path in HUB.rglob('*.luau'):
            relative = path.relative_to(HUB)
            if 'indeed' in relative.parts or relative.as_posix() == 'game/native/native_api.luau': continue
            self.assertNotRegex(path.read_text(), r'\brequire\s*\(|\bpcall\s*\(\s*require\b', str(relative))

    def test_internal_operation_categories(self):
        binary = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not binary: self.skipTest('Luau required')
        helper().smoke(binary, hub_id='phantom-ball', assertions='''local policy = loaded.permissions
local spamUtils = policy.resolve("autospam", loaded).Utils
local enabledOption = loaded.utils.getConfigValue("AutoSpam")
assert(not pcall(function() spamUtils.setConfig({ AutoSpam = false }) end), "AutoSpam changed its UI option")
policy.resolve("autospam", loaded).InputState.setAutoSpamActive(true)
policy.resolve("autospam", loaded).InputState.setAutoSpamActive(false)
assert(loaded.utils.getConfigValue("AutoSpam") == enabledOption, "Runtime state changed UI option")
local state = { value = 7, nested = { value = 8 } }
local uiChanged = false
local newAPI = { getUnrelatedData = function() return state end,
  hideMenu = function() uiChanged = true end,
  setOption = function(patch) for key, value in pairs(patch) do state[key] = value end; return true end,
  __contract = { provides = { "getUnrelatedData", "hideMenu", "setOption" }, requires = {},
    access = { methods = { hideMenu = "ui.write", setOption = "config.write" }, scoped = { "setOption" } } } }
local reader = { __contract = { provides = {}, requires = { API = "brandNewAPI" }, requiresMethods = { API = { "getUnrelatedData" } } } }
local feature = { __config = { schema = { OwnOption = "boolean" } }, __contract = { provides = {}, requires = { API = "brandNewAPI" }, requiresMethods = { API = { "setOption" } } } }
policy.validate("brandNewAPI", newAPI, "hubs/phantom-ball/game/brand_new_api.luau")
policy.validate("unrelatedCombat", reader, "hubs/phantom-ball/combat/unrelated.luau")
policy.validate("independentFeature", feature, "universal/independent.luau")
local modules = { brandNewAPI = newAPI, unrelatedCombat = reader, independentFeature = feature }
local api = policy.resolve("unrelatedCombat", modules).API
assert(api.getUnrelatedData().value == 7, "Generic internal reading denied")
assert(not pcall(function() api.hideMenu() end) and not uiChanged, "Unauthorized UI access")
assert(not pcall(function() api.setOption({ value = 99 }) end), "Unauthorized settings write")
assert(not pcall(function() api.getUnrelatedData().nested.value = 99 end), "Mutable internal state leaked")
assert(state.nested.value == 8)
assert(not pcall(function() api.getUnrelatedData = function() end end), "Mutable API")
assert(not pcall(rawset, api, "getUnrelatedData", function() end), "rawset bypassed API protection")
local own = policy.resolve("independentFeature", modules).API
assert(own.setOption({ OwnOption = true }))
assert(not pcall(own.setOption, { OtherOption = false }), "Other feature settings writable")
''')

    def test_game_has_no_undeclared_globals(self):
        binary = os.environ.get('LUAU_ANALYZE_BIN') or shutil.which('luau-analyze')
        if not binary: self.skipTest('Luau analyzer required')
        import re
        allowed = set(json.loads((ROOT / 'indeed/checks/roblox-globals.json').read_text()))
        result = subprocess.run([binary, *map(str, HUB.rglob('*.luau'))], capture_output=True, text=True, timeout=30)
        errors = []
        for line in (result.stdout + result.stderr).splitlines():
            match = re.search(r"Unknown global '([^']+)'", line)
            if match and match[1] not in allowed: errors.append(line)
        self.assertEqual(errors, [], '\n'.join(errors))

    def test_game_source_compiles(self):
        binary = os.environ.get('LUAU_COMPILE_BIN') or shutil.which('luau-compile')
        if not binary: self.skipTest('Luau compiler required')
        for path in HUB.rglob('*.luau'):
            result = subprocess.run([binary, '--null', str(path)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_game_event_subscription_api(self):
        binary = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not binary: self.skipTest('Luau required')
        helper().smoke(binary, hub_id='phantom-ball', assertions='''
local event = loaded.gameevents.create("API check")
local calls = 0
local connection = event.connect(function() calls += 1 end)
event.emit(); assert(calls == 1 and connection.Connected)
connection:Disconnect(); connection:Disconnect()
event.emit(); assert(calls == 1 and not connection.Connected)
local second = event.connect(function() calls += 1 end)
event.clear(); event.clear(); event.emit()
assert(calls == 1 and not second.Connected)
loaded.inputstate.setManualSpamActive(true)
assert(loaded.inputstate.stopAllSpam() and not loaded.inputstate.isSpamActive())
''')

    def test_snapshot_reference_api_is_immutable(self):
        binary = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not binary: self.skipTest('Luau required')
        helper().smoke(binary, hub_id='phantom-ball', assertions='''
local position = { __kind = "Vector3", X = 1, Y = 0, Z = 0, Magnitude = 1 }
local ball = { Parent = true, Position = position, AssemblyLinearVelocity = position }
local report = table.freeze({ targetId = 1, known = true, targeted = true, source = "api" })
local sync
local builder = loaded.snapshots.create({
  utils = { isFiniteNumber = function(v) return type(v) == "number" and v == v and math.abs(v) < math.huge end },
  world = services.Workspace, players = services.Players, config = loaded.rules.constants.ball,
  inEvaluation = function() return false end, inTrainingArea = function() return false end,
  getBall = function() return ball end, getReplicator = function() return nil end,
  syncData = function() return sync end, resolveTarget = function() return report end,
  getReceivedAt = function() return 0.99 end, getBallFrozen = function() return false end,
  syncSequence = function() return 1 end, getVersion = function() return 1 end,
  getPlayerParts = function() return nil, nil, nil, {} end,
})
local first = builder.get(1)
assert(first and table.isfrozen(first) and first.motion == nil)
assert(builder.get(1) == first, "Cached snapshots must preserve identity")
assert(not pcall(function() first.targetId = 99 end))
builder.invalidate()
sync = { Speed = 16, TargetPlayerID = 1, RealPosition = position, ForcedDirection = position }
-- No target root: the immutable motion contract is independent of projection.
local second = builder.get(1)
assert(second ~= first and table.isfrozen(second) and table.isfrozen(second.motion))
assert(not pcall(function() second.motion.speed = 99 end))
''')
