"""Evaluate module declarations and permission views, without starting game behavior."""
from pathlib import Path
import json
import subprocess
import tempfile
from manifests import manifest, ROOT


def smoke(binary, universal=True, hub_id=None):
    ident = hub_id or 'universal'
    entries = manifest(ident == 'universal', ident)
    fixture = (Path(__file__).with_name('engine_api.luau')).read_text()
    profile_path = ROOT/'hubs'/ident/'hub.json'
    profile = json.loads(profile_path.read_text()) if profile_path.exists() else {'id': ident}
    def literal(value):
        if isinstance(value, dict): return '{'+','.join('['+json.dumps(k)+']='+literal(v) for k,v in value.items())+'}'
        if isinstance(value, list): return '{'+','.join(map(literal,value))+'}'
        if value is None: return 'nil'
        return json.dumps(value,ensure_ascii=False)
    code = fixture + '\nlocal files={}\n'
    for name,path in entries:
        key=json.dumps(path)
        code += f'if not files[{key}] then files[{key}]=(function()\n{(ROOT/path).read_text()}\nend)() end\n'
        code += f'loaded[{json.dumps(name)}]=files[{key}].__bundle and files[{key}].__bundle[{json.dumps(name)}] or files[{key}]\n'
    code += '\nloaded.permissions.configure()\nlocal paths={}\n'
    for name,path in entries:
        code += f'paths[{json.dumps(name)}]={json.dumps(path)};loaded.permissions.validate({json.dumps(name)},loaded[{json.dumps(name)}],{json.dumps(path)})\n'
    code += '''
local definitions={}
for name,path in pairs(paths) do definitions[#definitions+1]={name=name,path=path} end
local order=loaded.modulelinker.order(definitions,loaded)
local positions={}
for index,name in ipairs(order) do
 assert(loaded[name] and not positions[name],"Dependency graph contains an unknown or duplicate module: "..name)
 positions[name]=index
end
for name,module in pairs(loaded) do
 if name~="permissions" then
  assert(positions[name],"Dependency graph lost module: "..name)
  for _,source in pairs(module.__contract.requires or {}) do
   assert(source=="permissions" or positions[source] and positions[source]<positions[name],name..": dependency is initialized too late: "..source)
  end
 end
end
'''
    code += 'local boundary=loaded.gamescope.create(loaded,'+literal(profile)+')\n'
    code += '''
boundary.validateDefaults('''+literal(profile.get('defaults', {}))+''')
loaded.config.reset()
for name,module in pairs(loaded) do
 if module.__config then
  local ok,reason=loaded.config.register(name,module.__config,boundary.configScope(name))
  assert(ok,name..": invalid configuration schema: "..tostring(reason))
 end
end
for name,module in pairs(loaded) do
 local view=boundary.dependencies(name,loaded.permissions.resolve(name,loaded))
 for alias,methods in pairs(module.__contract.requiresMethods or {}) do
  for _,method in ipairs(methods) do
   assert(type(view[alias][method])=="function",name..": "..alias.."."..method)
  end
 end
 for alias,fields in pairs(module.__contract.requiresData or {}) do
  for _,field in ipairs(fields) do assert(view[alias][field]~=nil,name..": "..alias.."."..field) end
 end
end
'''
    code += '\nprint("Module declarations, dependency graph, exports, configuration and permission views OK")\n'
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'module_api.luau';path.write_text(code)
        result=subprocess.run([binary,str(path)],capture_output=True,text=True,timeout=30)
    if result.returncode: raise AssertionError(result.stdout+result.stderr)
    return result.stdout
