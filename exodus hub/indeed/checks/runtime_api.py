"""Audit every profile's declarations, permissions and UI initialization in Luau."""
from pathlib import Path
import json
import subprocess
import tempfile
from manifests import common, hub_entries, hub_profiles, ROOT


def smoke(binary, hub_id=None, package=None, exercise_runtime=True):
    ident = hub_id or 'universal'
    profile = {'id': ident} if ident == 'universal' else hub_profiles()[ident]
    entries = common() + ([] if ident == 'universal' else hub_entries(profile))
    fixture_folder = Path(__file__).parent
    fixture = (fixture_folder / 'engine_api.luau').read_text()
    if exercise_runtime:
        fixture += '\nlocal setupFixture = (function()\n' + (fixture_folder / 'ui_engine.luau').read_text() + '\nend)()\n'
        fixture += '''
local fixture = setupFixture({
  signal = signal, node = node, services = services, player = player, workspace = workspace, game = game,
  task = task, Enum = Enum, Vector2 = Vector2, UDim = UDim, UDim2 = UDim2, Color3 = Color3, typeof = typeof,
})
'''
    else:
        fixture += '\nlocal fixture = { typeof = typeof, warn = warn }\n'
    def source_literal(source):
        marker = '='
        while ']' + marker + ']' in source:
            marker += '='
        return '[' + marker + '[\n' + source + ']' + marker + ']'
    def literal(value):
        if isinstance(value, dict): return '{'+','.join('['+json.dumps(k)+']='+literal(v) for k,v in value.items())+'}'
        if isinstance(value, list): return '{'+','.join(map(literal,value))+'}'
        if value is None: return 'nil'
        return json.dumps(value,ensure_ascii=False)
    code = fixture + '''
local files, findings = {}, {}
local function check(context, run)
  local ok, result = pcall(run)
  if not ok then
    findings[#findings + 1] = context .. ": " .. tostring(result)
    return nil
  end
  return result
end
local function stopIfFailed(phase)
  if #findings == 0 then return end
  for _, finding in ipairs(findings) do print(finding) end
  error(phase .. " blocked by " .. #findings .. " audit finding(s)", 0)
end
local moduleEnvironment = setmetatable({
    game = game, workspace = workspace, Enum = Enum, Instance = fixture.instance, Color3 = Color3, Vector3 = Vector3,
    Vector2 = Vector2, UDim = UDim, UDim2 = UDim2, CFrame = CFrame, NumberSequence = NumberSequence,
    ColorSequence = ColorSequence, ColorSequenceKeypoint = ColorSequenceKeypoint, NumberRange = NumberRange,
    Random = Random, TweenInfo = TweenInfo, typeof = fixture.typeof, task = task, warn = fixture.warn, require = require, _G = _G,
}, {
    __index = getfenv(),
    __newindex = function(_, key) error("Module assigned an undeclared global: " .. tostring(key), 2) end,
})
local function loadSource(path, source)
  local chunk = assert(loadstring(source, "@" .. path))
  setfenv(chunk, moduleEnvironment)
  return chunk()
end
'''
    for name, path in entries:
        key = json.dumps(path)
        source = package.get(path) if package is not None else (ROOT / path).read_text()
        name_literal = json.dumps(name)
        if source is None:
            code += f'findings[#findings+1]={key}.." is missing from the published package"\n'
            continue
        code += f'''
if files[{key}] == nil then
  files[{key}] = check({key} .. " / load", function()
    local module = loadSource({key}, {source_literal(source)})
    assert(type(module) == "table", "module must export a table")
    return module
  end) or false
end
if files[{key}] then
  loaded[{name_literal}] = check({key} .. " / " .. {name_literal}, function()
    local file = files[{key}]
    local module = file.__bundle and file.__bundle[{name_literal}] or (not file.__bundle and file)
    assert(type(module) == "table", "manifest export is missing")
    return module
  end)
end
'''
    code += '\nstopIfFailed("Module preparation")\n'
    code += '\nlocal definitions='+literal([{'name': name, 'path': path} for name, path in entries])+'\nlocal paths={}\n'
    for name,path in entries:
        code += f'paths[{json.dumps(name)}]={json.dumps(path)}\n'
    code += '''
local order=check("Module preparation", function() return loaded.bootstrap.prepare(loaded,definitions) end)
if not order then
 loaded.permissions.configure()
 for _,entry in ipairs(definitions) do
  check(entry.path .. " / contract", function()
   loaded.permissions.validate(entry.name,loaded[entry.name],entry.path)
  end)
 end
end
stopIfFailed("Module setup")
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
    code += 'local profile='+literal(profile)+'\nlocal boundary=loaded.gamescope.create(loaded,profile)\n'
    code += '''
check("Profile defaults",function() boundary.validateDefaults(profile.defaults or {}) end)
loaded.config.reset()
for _,name in ipairs(order) do
 local module=loaded[name]
 if module.__config then
  check(paths[name] .. " / configuration", function()
   local scope=boundary.configScope(name)
   local category=scope~="hub" and "game" or paths[name]:sub(1,10)=="universal/" and "universal" or "config"
   local ok,reason=loaded.config.register(name,module.__config,scope,category)
   assert(ok,name..": invalid configuration schema: "..tostring(reason))
  end)
 end
end
for _,entry in ipairs(definitions) do
 local name,module=entry.name,loaded[entry.name]
 check(entry.path .. " / permission view", function()
  local view=boundary.dependencies(name,loaded.permissions.resolve(name,loaded))
  for alias,methods in pairs(module.__contract.requiresMethods or {}) do
   for _,method in ipairs(methods) do
    assert(type(view[alias][method])=="function",name..": "..alias.."."..method)
   end
  end
  for alias,fields in pairs(module.__contract.requiresData or {}) do
   for _,field in ipairs(fields) do assert(view[alias][field]~=nil,name..": "..alias.."."..field) end
  end
 end)
end
stopIfFailed("Profile initialization")
'''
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
local function checkSetting(key, location)
 if type(key)=="string" and not loaded.config.describe(key) then
  findings[#findings + 1] = "Unregistered UI setting: "..location.."="..key
 end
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
definition.pages = composedPages
stopIfFailed("UI initialization")
'''
    if exercise_runtime:
        code += '\nlocal startup = (function()\n' + (fixture_folder / 'ui_runtime.luau').read_text() + '\nend)()\n'
        code += """
startup({
  loaded = loaded, order = order, paths = paths, profile = profile, boundary = boundary,
  fixture = fixture, definition = definition, player = player, input = input, workspace = workspace, Enum = Enum, Vector2 = Vector2,
})
"""
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'module_api.luau';path.write_text(code)
        result=subprocess.run([binary,str(path)],capture_output=True,text=True,timeout=30)
    if result.returncode: raise AssertionError(result.stdout+result.stderr)
    return result.stdout
