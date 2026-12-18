"""Evaluate module declarations and permission views, without starting game behavior."""
from pathlib import Path
import json
import re
import subprocess
import tempfile
from manifests import common, hub_entries, hub_profiles, ROOT


def smoke(binary, universal=True, hub_id=None):
    ident = hub_id or 'universal'
    profile = {'id': ident} if ident == 'universal' else hub_profiles()[ident]
    entries = common() + ([] if ident == 'universal' else hub_entries(profile))
    fixture = Path(__file__).with_name('engine_api.luau').read_text()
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
    code += '\nlocal paths={}\n'
    for name,path in entries:
        code += f'paths[{json.dumps(name)}]={json.dumps(path)}\n'
    code += '''
local definitions={}
for name,path in pairs(paths) do definitions[#definitions+1]={name=name,path=path} end
local order=loaded.bootstrap.prepare(loaded,definitions)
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
    components=set()
    for source in [*(ROOT/'ui/components').glob('*.luau'), ROOT/'ui/toolkit.luau']:
        components.update(re.findall(r'function\s+(?:context\.)?components\.([A-Za-z_]\w*)\s*\(|(?:context\.)?components\.([A-Za-z_]\w*)\s*=',source.read_text()))
    components={name for pair in components for name in pair if name}
    code += '\nlocal registeredComponents={'+','.join('['+json.dumps(name)+']=function() end' for name in sorted(components))+'}\n'
    code += '''
loaded.hubapi.configure(loaded,boundary)
local hostPages,sections,locks,minis={},{},{},{}
for _,name in ipairs(order) do
 local module=loaded[name]
 if module.__contract.page then hostPages[#hostPages+1]={name=name,order=module.__contract.page,definition=module.definition} end
 if module.__contract.section then sections[#sections+1]={name=name,order=module.__contract.section,definition=module.definition,miniBalls=module.miniBalls} end
 for key,kind in pairs(module.__config and module.__config.schema or {}) do
  if kind=="miniScale" and key:sub(-5)=="Scale" and key~="MiniUIScale" then locks[key]=key.."Locked" end
 end
end
local function ordered(a,b) return a.order==b.order and a.name<b.name or a.order<b.order end
table.sort(hostPages,ordered); table.sort(sections,ordered)
local pages,universal={},{}
for _,entry in ipairs(hostPages) do pages[#pages+1]=entry.definition end
for _,entry in ipairs(sections) do
 universal[#universal+1]=entry.definition
 for _,mini in ipairs(entry.miniBalls or {}) do minis[#minis+1]=mini end
end
loaded.uiconfig.configure(pages,universal,locks)
local definition=loaded.hubapi.getUIConfig()
definition.miniBalls=definition.miniBalls or {}
for _,mini in ipairs(minis) do definition.miniBalls[#definition.miniBalls+1]=mini end
local ids={}
for _,mini in ipairs(definition.miniBalls) do
 local id=assert(mini.id or mini.prefix,"Mini UI id required")
 assert(not ids[id],"Duplicate Mini UI: "..id); ids[id]=true
 for _,field in ipairs({"key","option","visibleKey","xKey","yKey","scaleKey","squareKey","widthKey","heightKey","modeKey","lockKey","invisibleKey"}) do
  local key=mini[field]
  if key then assert(loaded.config.describe(key),"Unregistered Mini UI setting: "..id.."."..field.."="..key) end
 end
end
local composedPages=loaded.uiconfig.getPages(definition)
loaded.uipages.validate(composedPages,registeredComponents)
local function checkSetting(key, location)
 if type(key)=="string" then assert(loaded.config.describe(key),"Unregistered UI setting: "..location.."="..key) end
end
local function checkSections(page, sections)
 for _,section in ipairs(sections or {}) do
  for _,component in ipairs(section.components or {}) do
   for _,field in ipairs({"key","shortcutKey","parentKey","colorKey","visibleWhen"}) do checkSetting(component[field],page.id.."."..field) end
   for _,choice in ipairs(component.options or {}) do if type(choice)=="table" then checkSetting(choice.valueKey,page.id..".valueKey") end end
  end
 end
end
for _,page in ipairs(composedPages) do
 checkSections(page,page.sections)
 for _,block in ipairs(page.blocks or {}) do checkSections(page,block.sections) end
end
local function included(item,desktop,touch,capabilities)
 return not (item.requiresCapability and not capabilities) and not (item.touchOnly and not touch)
  and not (desktop and item.mobileOnly) and not (not desktop and item.desktopOnly)
end
for _,desktop in ipairs({false,true}) do
 for _,touch in ipairs({false,true}) do
  for _,capabilities in ipairs({false,true}) do
   for _,page in ipairs(composedPages) do
    local keys,pending={},{}
    local blocks={}
    if not page.blocks or #(page.sections or {})>0 then blocks[#blocks+1]=page end
    for _,block in ipairs(page.blocks or {}) do blocks[#blocks+1]=block end
    for _,block in ipairs(blocks) do
     if included(block,desktop,touch,capabilities) then
      for _,section in ipairs(block.sections or {}) do
       if included(section,desktop,touch,capabilities) then
        for _,item in ipairs(section.components or {}) do
         if included(item,desktop,touch,capabilities) then
          if item.key then keys[item.key]=true end
          if item.action then keys["action:"..item.action]=true end
          if item.kind=="group" then keys["group:"..item.id]=true end
          local parent=item.parentKey or item.parentAction and "action:"..item.parentAction or item.parentId and "group:"..item.parentId
          if parent then pending[#pending+1]=parent end
         end
        end
       end
      end
     end
    end
    for _,parent in ipairs(pending) do assert(keys[parent],"Missing visible parent in "..page.id..": "..parent) end
   end
  end
 end
end
print("Module declarations, dependency graph, exports, configuration, permissions and page definitions OK")
'''
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'module_api.luau';path.write_text(code)
        result=subprocess.run([binary,str(path)],capture_output=True,text=True,timeout=30)
    if result.returncode: raise AssertionError(result.stdout+result.stderr)
    return result.stdout
