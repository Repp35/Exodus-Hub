"""Repository-wide static, internal API and startup checks without gameplay actions."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import json
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[2]
CHECKS=ROOT/'indeed/checks'
sys.path.insert(0,str(CHECKS))
from audit import audit, audit_models, load_model
from minify import ast, walk, minify, normalized
from runtime_api import smoke
from manifests import hub_profiles
from ui_boundary import violations

BUILTINS=set(('assert collectgarbage error getfenv getmetatable ipairs loadstring newproxy next pairs pcall print rawequal rawget rawlen rawset require select setfenv setmetatable tonumber tostring type typeof unpack xpcall _G _VERSION bit32 buffer coroutine debug math os string table task utf8 vector gcinfo').split())

class StructuralAudit(unittest.TestCase):
    def binary(self,key,name):
        value=os.environ.get(key) or shutil.which(name)
        self.assertTrue(value,f'Required tool missing: {name}')
        return value

    def compile_all(self,binary,paths,label):
        # One invocation for the whole tree; per-file only to name failures.
        result=subprocess.run([binary,'--null',*map(str,paths)],capture_output=True,text=True,timeout=120)
        if not result.returncode: return
        def check(path):
            result=subprocess.run([binary,'--null',str(path)],capture_output=True,text=True,timeout=30)
            return f'{path}: {result.stdout}{result.stderr}' if result.returncode else None
        with ThreadPoolExecutor(max_workers=min(8,(os.cpu_count() or 4))) as pool: errors=[value for value in pool.map(check,paths) if value]
        self.assertEqual(errors,[],'\n'.join(errors) or f'{label}: {result.stdout}{result.stderr}')

    def test_every_authored_source_compiles(self):
        binary=self.binary('LUAU_COMPILE_BIN','luau-compile')
        self.compile_all(binary,sorted(ROOT.rglob('*.luau')),'authored sources')

    def test_resolved_internal_api_reads_and_aliases(self):
        errors=audit()
        self.assertEqual(errors,[],'\n'.join(errors))

    def test_all_profiles_initialize_with_real_internal_apis(self):
        binary = self.binary('LUAU_BIN', 'luau')
        profiles = ['universal', *hub_profiles()]
        sources = json.loads((ROOT / 'dist/runtime.json').read_text())['sources']
        jobs=[(build,package,ident) for build,package in [('authored',None),('packaged',sources)] for ident in profiles]
        def run(job):
            build,package,ident=job
            try:
                smoke(binary, hub_id=ident, package=package)
            except AssertionError as error:
                return f'{build}/{ident}: {error}'
        with ThreadPoolExecutor(max_workers=min(8,(os.cpu_count() or 4))) as pool: errors=[value for value in pool.map(run,jobs) if value]
        self.assertEqual(errors,[],'\n'.join(errors))

    def test_runtime_audit_reports_independent_faults(self):
        binary = self.binary('LUAU_BIN', 'luau')
        sources = json.loads((ROOT / 'dist/runtime.json').read_text())['sources']
        first, second = 'ui/state.luau', 'ui/primitives.luau'
        broken = {**sources, first: 'error("audit fixture A")', second: 'error("audit fixture B")'}
        with self.assertRaises(AssertionError) as result:
            smoke(binary, package=broken)
        self.assertIn(f'{first} / load:', str(result.exception))
        self.assertIn(f'{second} / load:', str(result.exception))
        self.assertIn('audit fixture A', str(result.exception))
        self.assertIn('audit fixture B', str(result.exception))

    def test_runtime_audit_reports_recovered_information_error(self):
        binary = self.binary('LUAU_BIN', 'luau')
        sources = json.loads((ROOT / 'dist/runtime.json').read_text())['sources']
        path = 'core/services/information.luau'
        broken = dict(sources)
        broken[path] = (
            'local service = (function()\n' + sources[path] + '\nend)()\n'
            'function service.snapshot() error("audit fixture readout failure") end\n'
            'return service'
        )
        with self.assertRaisesRegex(AssertionError, r'UI\.Information.*audit fixture readout failure'):
            smoke(binary, package=broken)

    def test_runtime_audit_reports_independent_deferred_faults(self):
        binary = self.binary('LUAU_BIN', 'luau')
        sources = json.loads((ROOT / 'dist/runtime.json').read_text())['sources']
        path = 'ui/interface.luau'
        broken = dict(sources)
        broken[path] = (
            'local ui = (function()\n' + sources[path] + '\nend)()\n'
            'local create = ui.create\n'
            'function ui.create(options)\n'
            '  task.defer(function() error("audit deferred A") end)\n'
            '  task.defer(function() error("audit deferred B") end)\n'
            '  return create(options)\n'
            'end\n'
            'return ui'
        )
        with self.assertRaises(AssertionError) as result:
            smoke(binary, package=broken)
        self.assertRegex(str(result.exception), r'Deferred callback: .*audit deferred A')
        self.assertRegex(str(result.exception), r'Deferred callback: .*audit deferred B')

    def test_catalog_and_access_metadata(self):
        binary=self.binary('LUAU_BIN','luau')
        script=''
        for name,path in [('registry','hubs/registry.luau'),('access','hubs/access.luau'),('shared','core/catalog.luau'),('catalog','hubs/catalog.luau')]:
            script+='local '+name+'=(function()\n'+(ROOT/path).read_text()+'\nend)()\n'
        hashes={p.relative_to(ROOT).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in ROOT.rglob('*.luau') if 'indeed' not in p.relative_to(ROOT).parts}
        script+='local hashes={'+','.join('['+json.dumps(k)+']='+json.dumps(v) for k,v in sorted(hashes.items()))+'}\n'
        script+='''
local valid,reason=registry.validateAccess(access)
assert(valid,"Invalid access metadata: "..tostring(reason))
for _,profile in ipairs(catalog) do
 local seen={}
 for _,entry in ipairs(registry.manifest(shared,profile)) do
  assert(not seen[entry.name],"Duplicate module: "..entry.name)
  seen[entry.name]=true
  assert(hashes[entry.path] and hashes[entry.path]==entry.hash,"Invalid module source/hash: "..entry.path)
 end
end
assert(not pcall(registry.merge,{},{{name="invalid",path="hubs/example/../core.luau"}}),"Traversal was accepted")
assert(not registry.validateAccess({games={example={mode="invalid"}}}),"Invalid access mode was accepted")
local allowedUser={userId=1001,username="allowed"}
local blockedUser={userId=1002,username="blocked"}
local allow={mode="allowlist",userIds={allowedUser.userId}}
local deny={mode="disabled"}
for _,profile in ipairs(catalog) do
 for _,selector in ipairs({{ids=profile.placeIds,place=true},{ids=profile.universeIds}}) do
  for _,id in ipairs(selector.ids or {}) do
   local place,universe=selector.place and id or 0,not selector.place and id or 0
   local actual=registry.select(catalog,place,universe)
   assert(actual.id==profile.id,"Integration is not selected for its own ID: "..profile.id)
   local permit={games={[profile.id]=allow}}
   assert(registry.resolve(catalog,place,universe,allowedUser,permit).id==profile.id,"Allowed identity lost integration: "..profile.id)
   local fallback=registry.resolve(catalog,place,universe,blockedUser,permit)
   assert(fallback and fallback.id=="universal" and fallback.requestedHubId==profile.id and fallback.accessReason=="game_denied",
    "Game access failed to fall back to universal: "..profile.id)
   assert(not registry.resolve(catalog,place,universe,blockedUser,{exodus=allow}),"Global allowlist granted an unlisted identity")
   assert(not registry.resolve(catalog,place,universe,blockedUser,{games={[profile.id]=deny,universal=deny}}),"Universal denial was ignored")
  end
 end
end
assert(not registry.resolve(catalog,0,0,allowedUser,{exodus={mode="public",blockedUserIds={allowedUser.userId}}}),"Global blocklist was ignored")

'''
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'catalog_api.luau';path.write_text(script)
            result=subprocess.run([binary,str(path)],capture_output=True,text=True,timeout=30)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_globals_and_static_diagnostics(self):
        allowed=BUILTINS|set(json.loads((CHECKS/'roblox-globals.json').read_text()))
        failures=[]
        for path in sorted(ROOT.rglob('*.luau')):
            try:
                tree = ast(path.read_text())
            except ValueError as error:
                failures.append(f'{path.relative_to(ROOT)}: AST unavailable: {error}')
                continue
            for node in walk(tree):
                if node.get('type')=='AstExprGlobal' and node['global'] not in allowed:
                    line,column,*_=map(int,re.findall(r'\d+',node['location']))
                    failures.append(f'{path.relative_to(ROOT)}:{line+1}:{column+1}: undeclared global {node["global"]}')
        binary=self.binary('LUAU_ANALYZE_BIN','luau-analyze')
        # Fixtures are compiled above; their declarations are consumed by the
        # generated audit chunk, so standalone unused-variable lint is noise.
        paths=[p for p in sorted(ROOT.rglob('*.luau')) if 'indeed' not in p.relative_to(ROOT).parts]
        result=subprocess.run([binary,'--formatter=gnu',*map(str,paths)],capture_output=True,text=True,timeout=90)
        fatal=[]
        for line in (result.stdout+result.stderr).splitlines():
            if 'Unknown global' in line: continue # AST check above reports these with exact scope.
            if any(' '+name+':' in line for name in ('SyntaxError','UnbalancedAssignment','DuplicateFunction','UninitializedLocal','ForRange')): fatal.append(line)
            elif line:
                print('ANALYSIS:',line,flush=True)
        self.assertIn(result.returncode,(0,1),'Analyzer failed: '+result.stderr)
        self.assertEqual(failures + fatal, [], '\n'.join(failures + fatal))

    def test_minification_preserves_syntax_and_bindings(self):
        cases = [
            '--!optimize 2\nlocal shadow=1 do local shadow=2 print(shadow) end return shadow',
            'local value=1 local function f(value) return function() return value end end return f(value)',
            'local text=[==[-- untouched "]]\n]==] --[=[ comment ]=]\nreturn text.."\\z  hi"',
            'local n=0x1f+2 local t={n} return n // 2, n - -n, t[1] .. .5',
            'local value="Olá" return `text {value} {`nested {value}`}`',
            'type Value<T> = {value:T} local function f<T>(value:T):Value<T> return {value=value} end return f(1)',
            'local Object={} function Object:run(value) return self,value end return Object',
        ]
        for source in cases:
            with self.subTest(source=source): self.assertEqual(normalized(ast(source)), normalized(ast(minify(source))))

    def test_validator_rejects_invalid_permissions_and_graphs(self):
        binary=self.binary('LUAU_BIN','luau')
        permission_source=(ROOT/'core/security/permissions.luau').read_text()
        linker_source=(ROOT/'core/runtime/module_linker.luau').read_text()
        script='local permissions=(function()\n'+permission_source+'\nend)()\nlocal linker=(function()\n'+linker_source+'\nend)()\n'+'''
permissions.configure()
local function rejected(label,run)
 assert(not pcall(run),"Validator accepted invalid "..label)
end
local function candidate(contract) return {run=function() end,__contract=contract} end
for _,access in ipairs({
 {methods={missing="internal.read"}}, {methods={run="invented.permission"}},
 {default="invented.permission"}, {references={"missing"}}, {scoped={"missing"}},
 {references={"run","run"}}, {misspelled="internal.read"},
}) do
 rejected("access metadata",function()
  permissions.validate("candidate",candidate({provides={"run"},requires={},access=access}),"core/candidate.luau")
 end)
end
rejected("export",function() permissions.validate("candidate",candidate({provides={"missing"},requires={}}),"core/candidate.luau") end)
rejected("input",function() permissions.validate("candidate",candidate({provides={"run"},requires={Source="provider"},inputs={"Source"}}),"core/candidate.luau") end)
rejected("cycle",function()
 linker.order({{name="a"},{name="b"}},{a={__contract={requires={B="b"}}},b={__contract={requires={A="a"}}}})
end)
rejected("missing dependency",function()
 linker.order({{name="a"}},{a={__contract={requires={Missing="missing"}}}})
end)
local provider={run=function() end,__contract={provides={"run"},requires={},access={default="tooling.execute"}}}
local consumer={__contract={provides={},requires={Source="provider"},requiresMethods={Source={"run"}}}}
permissions.validate("provider",provider,"core/provider.luau")
permissions.validate("consumer",consumer,"universal/consumer.luau")
rejected("denied capability",function() permissions.resolve("consumer",{consumer=consumer,provider=provider}) end)
consumer.__contract.requiresMethods.Source={"missing"}
permissions.validate("consumer",consumer,"universal/consumer.luau")
rejected("missing imported API",function() permissions.resolve("consumer",{consumer=consumer,provider=provider}) end)
provider.__contract.access.default="internal.read"
consumer.__contract.requiresMethods.Source={}
permissions.validate("provider",provider,"core/provider.luau")
permissions.validate("consumer",consumer,"universal/consumer.luau")
local view=permissions.resolve("consumer",{consumer=consumer,provider=provider}).Source
rejected("undeclared API read",function() return view.run end)
rejected("API mutation",function() view.run=function() end end)
'''
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'invalid_contracts.luau';path.write_text(script)
            result=subprocess.run([binary,str(path)],capture_output=True,text=True,timeout=30)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_ui_contract_validator_rejects_invalid_references(self):
        binary=self.binary('LUAU_BIN','luau')
        source=(ROOT/'ui/navigation/pages.luau').read_text()
        script='local pages=(function()\n'+source+'\nend)()\n'+"""
local components={button=function() end,toggle=function() end}
local function rejected(componentsList, expected)
 local definition={{id="sample",title="Sample",sections={{components=componentsList}}}}
 local ok,reason=pcall(pages.validate,definition,components)
 assert(not ok and tostring(reason):find(expected,1,true),"Invalid UI declaration was not rejected: "..tostring(reason))
end
rejected({{kind="button",action="same"},{kind="button",key="shortcut",action="same"}},"Duplicate UI key/action")
rejected({{kind="toggle",key="child",parentKey="missing"}},"Missing, cyclic or cross-block parent")
rejected({{kind="unknown",key="feature"}},"Unknown UI component")
"""
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'ui_contract.luau';path.write_text(script)
            result=subprocess.run([binary,str(path)],capture_output=True,text=True,timeout=30)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_generated_runtime_integrity_and_syntax(self):
        runtime=json.loads((ROOT/'dist/runtime.json').read_text())
        index=json.loads((ROOT/'dist/index.json').read_text())
        self.assertEqual(runtime['scopes'],index['scopes'])
        self.assertEqual(runtime['revision'],index['revision'])
        binary=self.binary('LUAU_COMPILE_BIN','luau-compile')
        with tempfile.TemporaryDirectory() as directory:
            paths=[]
            for relative,source in runtime['sources'].items():
                path=Path(directory)/relative;path.parent.mkdir(parents=True,exist_ok=True);path.write_text(source);paths.append(path)
            self.compile_all(binary,paths,'packaged sources')

    def test_validator_rejects_invalid_api_declarations(self):
        provider = """local API={}
function API.getValue() return 1 end
API.__contract={provides={"getValue"},requires={}}
return API"""
        template = """local API={}
local source
function API.setup(deps) source=deps.Source return true end
%s
API.__contract={provides={"setup","read"},requires={Source="provider"},requiresMethods={Source={%s}}}
return API"""
        cases = [
            ('function API.read() return source.missing() end', '\"getValue\"', 'API does not exist'),
            ('function API.read() return source.getValue() end', '', 'undeclared API'),
            ('local function forward(value) return value.missing() end\nfunction API.read() return forward(source) end', '\"getValue\"', 'API does not exist'),
            ('function API.read() local wrapper={api=source} return wrapper.api["missing"]() end', '\"getValue\"', 'API does not exist'),
            ('function API.read(key) return source[key]() end', '\"getValue\"', 'unresolved dynamic API member'),
            ('function API.read() return source.Unknown.Value end', '\"getValue\"', 'API does not exist'),
            ('function API.read() return source.getValue() end', '\"missing\"', 'missing declared API'),
        ]
        with tempfile.TemporaryDirectory() as directory:
            a,b=Path(directory)/'provider.luau',Path(directory)/'consumer.luau'
            a.write_text(provider)
            for body,methods,message in cases:
                b.write_text(template % (body,methods))
                errors=audit_models({'provider':load_model('provider',str(a)),'consumer':load_model('consumer',str(b))})
                self.assertTrue(any(message in error for error in errors), '\n'.join(errors) or 'Invalid API was not detected')

    def test_source_ownership(self):
        self.assertEqual(violations(),[])

    def test_distribution_and_catalogs_are_current(self):
        def check(filename):
            result=subprocess.run([sys.executable,str(ROOT/'indeed/tools'/filename),'--check'],capture_output=True,text=True,timeout=120)
            return None if result.returncode==0 else f'{filename}: {result.stdout}{result.stderr}'
        with ThreadPoolExecutor(max_workers=3) as pool: errors=[value for value in pool.map(check,('build_notification_surface.py','build_hub_catalog.py','build_ui_icons.py')) if value]
        self.assertEqual(errors,[],'\n'.join(errors))

if __name__=='__main__': unittest.main()
