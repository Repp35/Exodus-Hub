"""Shared input, language, menu and shortcut API contracts across integrations."""
from pathlib import Path
import os
import shutil
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'indeed/checks'))
from runtime_api import smoke

class PlatformAPI(unittest.TestCase):
    def binary(self):
        binary = os.environ.get('LUAU_BIN') or shutil.which('luau')
        if not binary:
            self.skipTest('Luau required')
        return binary

    def test_input_modes_and_localization_api(self):
        smoke(self.binary(), assertions=r'''
local modes = loaded.uiinputmode
for _, case in ipairs({
  { { TouchEnabled=true }, "touch" },
  { { KeyboardEnabled=true, TouchEnabled=true }, "pointer" },
  { { GamepadEnabled=true, TouchEnabled=true }, "gamepad" },
  { { PreferredInput=Enum.PreferredInput.Touch, KeyboardEnabled=true }, "touch" },
  { { PreferredInput=Enum.PreferredInput.Gamepad, KeyboardEnabled=true }, "gamepad" },
  { { PreferredInput=Enum.PreferredInput.MicroGamepad }, "gamepad" },
  { { PreferredInput=Enum.PreferredInput.KeyboardAndMouse, TouchEnabled=true }, "pointer" },
}) do assert(modes.detect(case[1])==case[2],case[2]) end
local language=loaded.uilocalization
assert(language.resolve("mixed","en-us")=="mixed")
assert(language.resolve("auto","pt-pt")=="pt-BR")
assert(language.resolve("auto","en-gb")=="en-US")
assert(language.resolve("auto","fr-fr")=="en-US")
assert(language.resolve("pt-BR","en-us")=="pt-BR")
local catalogs={loaded.hubtranslations.translations}
language.configure("pt-BR",catalogs)
local changes=0
local connection=language.observe(function() changes+=1 end)
language.configure("en-US",catalogs)
assert(language.getLocale()=="en-US" and language.translate("Configurações")=="Settings")
local declaration={title="Configurações",key="Configurações",options={{value="Configurações",label="Configurações"}}}
local translated=language.localize(declaration)
assert(translated.title=="Settings" and translated.key=="Configurações")
assert(translated.options[1].value=="Configurações" and translated.options[1].label=="Settings")
assert(declaration.title=="Configurações")
assert(language.translate("unregistered text")=="unregistered text")
language.configure("pt-BR",catalogs)
assert(changes==2)
connection:Disconnect()
language.configure("en-US",catalogs)
assert(changes==2)
language.configure("mixed",{{["pt-BR"]={Fly="Voar",["Fly through the air."]="Permite voar."}}})
local mixed=language.localize({title="Fly",description="Fly through the air.",key="Fly"})
assert(mixed.title=="Fly" and mixed.description=="Permite voar." and mixed.key=="Fly")
assert(language.translate("Fly")=="Fly")
''')

    def test_every_game_menu_on_touch_keyboard_and_controller(self):
        hubs=['universal']+[p.parent.name for p in sorted((ROOT/'hubs').glob('*/hub.json'))]
        for hub in hubs:
            with self.subTest(hub=hub):
                smoke(self.binary(), hub_id=hub, assertions=r'''
local declarations=loaded.uiconfig.getPages(loaded.hubapi.getUIConfig())
local catalogs={loaded.hubtranslations.translations}
if loaded.gameui and loaded.gameui.translations then catalogs[#catalogs+1]=loaded.gameui.translations end
local function filtered(mode,force,touch)
 local result={}
 local desktop=force or mode~="touch"
 local function included(d)
  return not (d.mobileOnly and desktop) and not (d.desktopOnly and not desktop) and not (d.touchOnly and not touch)
 end
 for _,page in ipairs(declarations) do
  local copy=table.clone(page);copy.sections={}
  for _,section in ipairs(page.sections) do
   if included(section) then
    local group=table.clone(section);group.components={}
    for _,control in ipairs(section.components) do
     if included(control) then
      assert(desktop or control.kind~="keybind","Keybind leaked into touch menu")
      group.components[#group.components+1]=control
     end
    end
    copy.sections[#copy.sections+1]=group
   end
  end
  result[#result+1]=copy
 end
 return result
end
local function signature(definitions)
 local result={}
 for _,page in ipairs(definitions) do
  result[#result+1]=page.id
  for _,section in ipairs(page.sections) do
   for _,control in ipairs(section.components) do result[#result+1]=control.key or control.action or control.kind end
  end
 end
 return table.concat(result,";")
end
assert(signature(filtered("pointer",false,false))==signature(filtered("gamepad",false,false)),"PC and controller menus diverged")
for _,language in ipairs({"mixed","pt-BR","en-US"}) do
 loaded.uilocalization.configure(language,catalogs)
 for _,mode in ipairs({"pointer","gamepad","touch"}) do
  for _,force in ipairs({false,true}) do
   local definitions=filtered(mode,force,mode=="touch")
   local ok,reason=pcall(loaded.uipages.validate,loaded.uilocalization.localize(definitions),components)
   assert(ok, mode .. ": force=" .. tostring(force) .. ": " .. tostring(reason))
  end
 end
end
loaded.uilocalization.configure("mixed",catalogs)
local names={UniversalSpeedEnabled="Speed",UniversalFly="Fly",UniversalJumpPowerEnabled="Jump Power",CameraSensitivity="Camera Sensitivity"}
for _,page in ipairs(declarations) do
 for _,section in ipairs(page.sections) do
  local positions={}
  for index,control in ipairs(section.components) do
   if control.key then positions[control.key]=index end
   if names[control.key] then assert(control.title==names[control.key],"Original mixed title changed") end
   if control.action=="manualSpam" then assert(not control.childrenExpanded) end
  end
  for _,mini in ipairs(loaded.hubapi.getUIConfig().miniBalls or {}) do
   if mini.scaleKey and positions[mini.scaleKey] and positions[mini.scaleKey.."Locked"] then
    local lock=positions[mini.scaleKey.."Locked"]
    assert(lock>positions[mini.scaleKey],"Lock precedes size")
    if mini.squareKey and positions[mini.squareKey] then assert(lock>positions[mini.squareKey],"Lock precedes shape") end
    if mini.heightKey then assert(lock>positions[mini.heightKey],"Lock splits dimension controls") end
   end
  end
 end
end
if loaded.gameui and loaded.gameui.definition.createActions then
 local mode,active,visible,writes="Hold",false,false,0
 local actions=loaded.gameui.definition.createActions({desktop=true,
  utils={getConfigValue=function(key) return key=="ManualSpamMode" and mode or visible end},
  controls={isManualSpamActive=function() return active end},hub={},
  setPrimaryActive=function(value) active=value;writes+=1 end,
  showPrimary=function(value) visible=value end,
 })
 assert(not actions.states.manualSpam())
 actions.callbacks.manualSpam(true)
 assert(actions.states.manualSpam() and not active and writes==0,"Hold settings triggered gameplay")
 actions.callbacks.manualSpam(false)
 assert(not actions.states.manualSpam() and writes==0)
 mode="Toggle";actions.callbacks.manualSpam(true)
 assert(actions.states.manualSpam() and active and writes==1)
end
local game=loaded.hubapi.getUIConfig()
for _,mini in ipairs(game.miniBalls or {}) do
 if mini.action then
  assert(not mini.key and not mini.desktopOnly,"Touch action was converted into a configuration toggle")
 end
end
for _,page in ipairs(game.pages or {}) do
 for _,section in ipairs(page.sections) do
  for _,control in ipairs(section.components) do
   if control.kind=="button" then
    assert(control.action~="upDash" and control.action~="panic" and control.action~="mm2Shoot" and control.action~="mm2Throw")
    assert(not control.action or not control.action:match("^on"),"Gameplay action exposed as menu button")
   end
  end
 end
end
''')

    def test_keybind_rows_configure_and_dispatch_without_click_actions(self):
        smoke(self.binary(), assertions=r'''
local clicked,hitboxes,captures=0,0,0
local components={}
loaded.uicontrols.install({
 kit={isDesktop=function() return true end},Theme={CARD_H=48},options={},components=components,C={},
 control=function() return {enabled=true} end,title=function() end,
 hitbox=function() hitboxes+=1 end,shortcut=function() captures+=1 end,
})
local handle=components.keybind({}, {key="test",onClick=function() clicked+=1;return true end})
assert(clicked==0 and hitboxes==0 and captures==1,"Keybind row became a clickable gameplay action")
assert(handle.activate() and clicked==1,"Shortcut dispatch unavailable")
''')

    def test_controller_shortcuts_menu_and_disconnect_release(self):
        smoke(self.binary(), assertions=r'''
local input=game:GetService("UserInputService")
local gui=game:GetService("GuiService")
local state={desktop=true,inputMode="gamepad",panelOpen=false,keyCapture=false}
local calls,held,opened=0,false,0
local lifetime=loaded.uiruntime.scope()
local context={
 deps={State={getConfigValue=function(key)
  if key=="bind" then return Enum.KeyCode.ButtonR2 elseif key=="mode" then return "Hold" end
 end},Controls={set=function(value) held=value end,read=function() return held end}},
 state=state,services={UIS=input,RunService=game:GetService("RunService")},
 inputDefinition={primary={write="set",read="read",bindingKey="bind",modeKey="mode"}},
 scope=lifetime,trackConn=lifetime.add,
 kit={isCapturing=function() return false end,back=function() return false end,getFocusRoot=function() return nil end},
 refs={screenGui={Enabled=true}},window={toggle=function() opened+=1 end},
 actions={triggerShortcut=function() calls+=1;return false end},
}
loaded.uiinput.create(context)
local event={UserInputType=Enum.UserInputType.Gamepad1,KeyCode=Enum.KeyCode.ButtonR2}
input.InputBegan:Fire(event,false)
assert(held)
input.GamepadDisconnected:Fire(Enum.UserInputType.Gamepad1)
assert(not held,"Held action stuck after controller disconnected")
state.panelOpen=true
input.InputBegan:Fire(event,false)
assert(not held,"Gameplay action fired while menu was open")
input.InputBegan:Fire({UserInputType=Enum.UserInputType.Gamepad1,KeyCode=Enum.KeyCode.ButtonB},false)
assert(opened==1)
state.panelOpen=false;gui.MenuIsOpen=true
input.InputBegan:Fire(event,false)
assert(not held,"Gameplay action fired in Roblox menu")
input.InputBegan:Fire({UserInputType=Enum.UserInputType.Gamepad1,KeyCode=Enum.KeyCode.ButtonSelect},false)
assert(opened==1,"Hub intercepted the Roblox menu")
gui.MenuIsOpen=false
lifetime.destroy()
''')

    def test_controller_focus_respects_popups_and_native_menus(self):
        smoke(self.binary(), assertions=r'''
local input=game:GetService("UserInputService")
local gui=game:GetService("GuiService")
local run=game:GetService("RunService")
local function object(kind,parent)
 local value={Parent=parent,Visible=true,Selectable=true,Active=true}
 function value:IsA(class) return class==kind or class=="GuiObject" end
 function value:IsDescendantOf(root)
  local item=self
  while type(item)=="table" do if item==root then return true end;item=item.Parent end
  return false
 end
 return value
end
local playerGui=object("PlayerGui",nil)
local screen=object("ScreenGui",playerGui);screen.Enabled=true
local panel=object("Frame",screen)
local ordinary=object("GuiButton",panel)
function panel:GetDescendants() return {ordinary} end
local portal=object("ScreenGui",playerGui)
local popup=object("Frame",portal)
local choice=object("GuiButton",popup)
function popup:GetDescendants() return {choice} end
local focusRoot=popup
local lifetime=loaded.uiruntime.scope()
gui.GuiNavigationEnabled=false;gui.AutoSelectGuiEnabled=false
local context={
 deps={State={getConfigValue=function() return nil end},Controls={}},
 state={desktop=true,inputMode="gamepad",panelOpen=true},
 services={UIS=input,RunService=run},scope=lifetime,trackConn=lifetime.add,
 refs={screenGui=screen,configPanel=panel},window={toggle=function() end},
 kit={getFocusRoot=function() return focusRoot end,isCapturing=function() return false end,back=function() return false end},
 actions={triggerShortcut=function() return false end},
}
loaded.uiinput.create(context)
run.Heartbeat:Fire(1/60)
assert(gui.SelectedObject==choice,"Selection escaped the popup")
focusRoot=screen
run.Heartbeat:Fire(1/60)
assert(gui.SelectedObject==ordinary,"Selection did not return to the menu")
local native=object("GuiButton",playerGui)
gui.SelectedObject=native;gui.MenuIsOpen=true
run.Heartbeat:Fire(1/60)
assert(gui.SelectedObject==native,"Hub stole selection from the Roblox menu")
assert(gui.GuiNavigationEnabled==false)
gui.MenuIsOpen=false;gui.SelectedObject=nil
lifetime.destroy()
''')
