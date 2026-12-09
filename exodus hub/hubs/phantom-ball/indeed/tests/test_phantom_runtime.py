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
        helper().smoke(binary, hub_id='phantom-ball', assertions='assert(loaded.options.describe("PhantomRemoveSwordSounds").scope == "hub")')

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
        self.assertGreater(len(checks), 0, 'Dependency audit did not discover the integration APIs')
        helper().smoke(binary, hub_id='phantom-ball', assertions='\n'.join(checks))

    def test_native_module_loading_has_one_boundary(self):
        for path in HUB.rglob('*.luau'):
            relative = path.relative_to(HUB)
            if 'indeed' in relative.parts or relative.as_posix() == 'game/native/native_api.luau': continue
            self.assertNotRegex(path.read_text(), r'\brequire\s*\(|\bpcall\s*\(\s*require\b', str(relative))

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
