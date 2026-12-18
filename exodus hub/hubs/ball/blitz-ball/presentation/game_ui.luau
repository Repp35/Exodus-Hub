--!optimize 2
local GameUI = {}
local function createActions(context)
  local utils, controls = context.utils, context.controls
  return {
    callbacks = {
      manualSpam = function(enabled)
        if context.desktop then
          if utils.getConfigValue("BlitzManualMode") == "Hold" then
            return false
          end
          context.setPrimaryActive(enabled)
        else
          context.showPrimary(enabled)
        end
        return true
      end,
    },
    states = {
      manualSpam = function()
        if context.desktop then
          return controls.isManualSpamActive()
        end
        return utils.getConfigValue("BlitzMiniSpamVisible") == true
      end,
    },
    resolve = function(definition)
      if definition.action == "manualSpam" and not context.desktop then
        definition.key = "BlitzMiniSpamVisible"
      end
      if definition.action == "manualSpam" then
        definition.silentShortcut = true
      end
    end,
  }
end

GameUI.definition = {
  createActions = createActions,
  input = {
    primary = {
      visibleKey = "BlitzMiniSpamVisible",
      bindingKey = "BlitzSpamKeybind",
      modeKey = "BlitzManualMode",
      read = "isManualSpamActive",
      write = "setManualSpam",
    },
    reserved = { { enabledKey = "BlitzDynamicParry", bindingKey = "BlitzDynamicKey" } },
  },
  miniBalls = {
    {
      id = "blitzParry",
      label = "PARRY",
      key = "BlitzAutoParry",
      visibleKey = "BlitzParryMiniVisible",
      xKey = "BlitzParryMiniX",
      yKey = "BlitzParryMiniY",
      scaleKey = "BlitzParryMiniScale",
      squareKey = "BlitzParryMiniSquare",
      defaultX = 14,
      offsetY = -104,
    },
    {
      id = "blitzClash",
      onText = "ON",
      offText = "OFF",
      key = "BlitzAutoSpam",
      visibleKey = "BlitzClashMiniVisible",
      xKey = "BlitzClashMiniX",
      yKey = "BlitzClashMiniY",
      scaleKey = "BlitzClashMiniScale",
      squareKey = "BlitzClashMiniSquare",
      pulse = true,
      defaultX = 14,
      offsetY = -32,
    },
    {
      id = "blitzJump",
      label = "JUMP",
      option = "AutoJump",
      visibleKey = "BlitzJumpMiniVisible",
      xKey = "BlitzJumpMiniX",
      yKey = "BlitzJumpMiniY",
      scaleKey = "BlitzJumpMiniScale",
      squareKey = "BlitzJumpMiniSquare",
      onColor = "jumpOn",
      offColor = "jumpOff",
      defaultX = 86,
      offsetY = -32,
    },
    {
      id = "blitzManual",
      panel = true,
      title = "Spam",
      onText = "ON",
      offText = "OFF",
      action = "setManualSpam",
      read = "isManualSpamActive",
      modeKey = "BlitzManualMode",
      visibleKey = "BlitzMiniSpamVisible",
      xKey = "BlitzMiniX",
      yKey = "BlitzMiniY",
      scaleKey = "BlitzMiniSpamScale",
      squareKey = "BlitzMiniSpamSquare",
      widthKey = "BlitzMiniSpamWidth",
      heightKey = "BlitzMiniSpamHeight",
    },
  },
  pages = {
    {
      id = "blitz-combat",
      title = "Blitz Ball",
      columns = 2,
      sections = {
        {
          title = "Auto Parry",
          column = 1,
          components = {
            { kind = "toggle", title = "Auto Parry", key = "BlitzAutoParry", shortcutKey = "BlitzAutoParryKeybind" },
            { kind = "toggle", title = "Re-enable AP on death", key = "BlitzParryOnDeath", parentKey = "BlitzAutoParry" },
            { kind = "toggle", title = "Mini Parry UI", key = "BlitzParryMiniVisible" },
            {
              kind = "slider",
              title = "Mini Parry Size",
              key = "BlitzParryMiniScale",
              parentKey = "BlitzParryMiniVisible",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            { kind = "toggle", title = "Square shape", key = "BlitzParryMiniSquare", parentKey = "BlitzParryMiniVisible" },
          },
        },
        {
          title = "Dynamic Parry",
          column = 1,
          components = {
            { kind = "toggle", title = "Dynamic Parry", key = "BlitzDynamicParry" },
            {
              kind = "segmented",
              title = "Activation Mode",
              key = "BlitzDynamicMode",
              parentKey = "BlitzDynamicParry",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            { kind = "toggle", title = "Stop on miss cooldown", key = "BlitzDynamicDeactivation", parentKey = "BlitzDynamicParry" },
            { kind = "keybind", title = "PC / Controller Button", key = "BlitzDynamicKey", parentKey = "BlitzDynamicParry" },
          },
        },
        {
          title = "Spam",
          column = 2,
          components = {
            {
              kind = "rate_selector",
              title = "Spam Rate",
              key = "BlitzSpamRateMode",
              options = {
                { value = "CPS", label = "CPS", valueKey = "BlitzCPS" },
                { value = "CPF", label = "CPF", valueKey = "BlitzCPF" },
                { value = "MS", label = "MS", valueKey = "BlitzMS" },
                { value = "Auto", label = "Auto", readOnly = true },
              },
            },
            {
              kind = "dropdown",
              title = "Click Method",
              key = "BlitzClickMethod",
              options = {
                { value = "Standard", label = "Standard" },
                { value = "Key", label = "Key input" },
                { value = "Mouse", label = "Mouse click" },
              },
            },
            { kind = "toggle", title = "Auto Spam", key = "BlitzAutoSpam", shortcutKey = "BlitzAutoSpamKeybind" },
            { kind = "toggle", title = "Mini Clash UI", key = "BlitzClashMiniVisible" },
            {
              kind = "slider",
              title = "Mini Clash Size",
              key = "BlitzClashMiniScale",
              parentKey = "BlitzClashMiniVisible",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            { kind = "toggle", title = "Square shape", key = "BlitzClashMiniSquare", parentKey = "BlitzClashMiniVisible" },
          },
        },
        {
          title = "Manual Spam",
          column = 2,
          components = {
            { kind = "toggle", title = "Manual Spam", action = "manualSpam", shortcutKey = "BlitzSpamKeybind" },
            {
              kind = "segmented",
              title = "Activation Mode",
              key = "BlitzManualMode",
              parentAction = "manualSpam",
              options = { { value = "Toggle", label = "Toggle" }, { value = "Hold", label = "Hold" } },
            },
            { kind = "toggle", title = "Show Spam Panel", key = "BlitzMiniSpamVisible", desktopOnly = true },
            {
              kind = "slider",
              title = "Spam Panel Size",
              key = "BlitzMiniSpamScale",
              parentAction = "manualSpam",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Spam Panel Width",
              key = "BlitzMiniSpamWidth",
              parentAction = "manualSpam",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "slider",
              title = "Spam Panel Height",
              key = "BlitzMiniSpamHeight",
              parentAction = "manualSpam",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            {
              kind = "toggle",
              title = "Show spam panel in duels",
              description = "Automatically shows the panel while two living players remain; it does not activate spam.",
              key = "BlitzManualUIOnDuel",
              parentAction = "manualSpam",
            },
            { kind = "button", title = "Stop assists", action = "onBlitzStop" },
            {
              kind = "keybind",
              title = "Stop assists shortcut",
              key = "BlitzStopKeybind",
              shortcutKey = "BlitzStopKeybind",
              action = "onBlitzStop",
              desktopOnly = true,
            },
          },
        },
      },
    },
    {
      id = "blitz-utilities",
      title = "Utilities",
      columns = 1,
      sections = {
        {
          title = "Quick controls",
          components = {
            { kind = "toggle", title = "Mini Auto Jump", key = "BlitzJumpMiniVisible" },
            {
              kind = "slider",
              title = "Mini Auto Jump Size",
              key = "BlitzJumpMiniScale",
              parentKey = "BlitzJumpMiniVisible",
              min = 0.5,
              max = 2,
              increment = 0.05,
              valueName = "x",
            },
            { kind = "toggle", title = "Square shape", key = "BlitzJumpMiniSquare", parentKey = "BlitzJumpMiniVisible" },
          },
        },
        { title = "Audio", components = { { kind = "toggle", title = "Mute sword sounds", key = "BlitzMuteSword" } } },
      },
    },
    {
      id = "blitz-info",
      title = "Info",
      columns = 1,
      sections = {
        {
          title = "Indicators",
          components = {
            { kind = "toggle", title = "AP CPS and maximum", key = "BlitzAPInfoVisible" },
            { kind = "toggle", title = "Spam CPS", key = "BlitzSpamInfoVisible" },
            { kind = "toggle", title = "Ball and clash", key = "BlitzBallInfoVisible" },
            { kind = "toggle", title = "Clash distance", key = "BlitzClashDistanceVisible", shortcutKey = "BlitzDistanceKeybind" },
            { kind = "toggle", title = "Ball travel time", key = "BlitzTravelVisible", shortcutKey = "BlitzTravelKeybind" },
            { kind = "toggle", title = "Auto Spam gates", key = "BlitzGateVisible", shortcutKey = "BlitzGateKeybind" },
          },
        },
      },
    },
  },
}

GameUI.__config = {
  schema = {
    BlitzAutoParryKeybind = "keyCode",
    BlitzAutoSpamKeybind = "keyCode",
    BlitzSpamKeybind = "keyCode",
    BlitzStopKeybind = "keyCode",
    BlitzDistanceKeybind = "keyCode",
    BlitzTravelKeybind = "keyCode",
    BlitzGateKeybind = "keyCode",
    BlitzParryOnDeath = "boolean",
    BlitzManualUIOnDuel = "boolean",
    BlitzMuteSword = "boolean",
    BlitzClashDistanceVisible = "boolean",
    BlitzTravelVisible = "boolean",
    BlitzGateVisible = "boolean",
    BlitzJumpMiniVisible = "boolean",
    BlitzJumpMiniX = "position",
    BlitzJumpMiniY = "position",
    BlitzJumpMiniScale = "miniScale",
    BlitzJumpMiniSquare = "boolean",
    BlitzDynamicParry = "boolean",
    BlitzDynamicMode = "text",
    BlitzDynamicDeactivation = "boolean",
    BlitzDynamicKey = "keyCode",
    BlitzManualMode = "text",
    BlitzSpamRateMode = "text",
    BlitzCPS = "rate",
    BlitzCPF = "rate",
    BlitzMS = "rate",
    BlitzClickMethod = "text",
    BlitzAPInfoVisible = "boolean",
    BlitzSpamInfoVisible = "boolean",
    BlitzBallInfoVisible = "boolean",
    BlitzParryMiniVisible = "boolean",
    BlitzParryMiniX = "position",
    BlitzParryMiniY = "position",
    BlitzParryMiniScale = "miniScale",
    BlitzParryMiniSquare = "boolean",
    BlitzClashMiniVisible = "boolean",
    BlitzClashMiniX = "position",
    BlitzClashMiniY = "position",
    BlitzClashMiniScale = "miniScale",
    BlitzClashMiniSquare = "boolean",
    BlitzMiniSpamVisible = "boolean",
    BlitzMiniX = "position",
    BlitzMiniY = "position",
    BlitzMiniSpamScale = "miniScale",
    BlitzMiniSpamWidth = "miniScale",
    BlitzMiniSpamHeight = "miniScale",
    BlitzMiniSpamSquare = "boolean",
  },
  defaults = {
    BlitzAutoParryKeybind = Enum.KeyCode.F6,
    BlitzAutoSpamKeybind = Enum.KeyCode.F7,
    BlitzSpamKeybind = Enum.KeyCode.F8,
    BlitzStopKeybind = Enum.KeyCode.F9,
    BlitzDistanceKeybind = Enum.KeyCode.Unknown,
    BlitzTravelKeybind = Enum.KeyCode.Unknown,
    BlitzGateKeybind = Enum.KeyCode.Unknown,
    BlitzParryOnDeath = false,
    BlitzManualUIOnDuel = false,
    BlitzMuteSword = false,
    BlitzClashDistanceVisible = false,
    BlitzTravelVisible = false,
    BlitzGateVisible = false,
    BlitzJumpMiniVisible = false,
    BlitzJumpMiniScale = 1,
    BlitzJumpMiniSquare = true,
    BlitzDynamicParry = false,
    BlitzDynamicMode = "Toggle",
    BlitzDynamicDeactivation = true,
    BlitzDynamicKey = Enum.KeyCode.F,
    BlitzManualMode = "Toggle",
    BlitzSpamRateMode = "Auto",
    BlitzCPS = 40,
    BlitzCPF = 1,
    BlitzMS = 25,
    BlitzClickMethod = "Standard",
    BlitzAPInfoVisible = false,
    BlitzSpamInfoVisible = false,
    BlitzBallInfoVisible = false,
    BlitzParryMiniVisible = false,
    BlitzParryMiniScale = 1,
    BlitzParryMiniSquare = true,
    BlitzClashMiniVisible = false,
    BlitzClashMiniScale = 1,
    BlitzClashMiniSquare = true,
    BlitzMiniSpamVisible = false,
    BlitzMiniSpamScale = 1,
    BlitzMiniSpamWidth = 1,
    BlitzMiniSpamHeight = 1,
    BlitzMiniSpamSquare = true,
  },
  constraints = {
    BlitzDynamicMode = { choices = { "Toggle", "Hold" } },
    BlitzManualMode = { choices = { "Toggle", "Hold" } },
    BlitzSpamRateMode = { choices = { "Auto", "CPS", "CPF", "MS" } },
    BlitzClickMethod = { choices = { "Standard", "Key", "Mouse" } },
    BlitzCPS = { max = 1000 },
    BlitzCPF = { max = 100 },
    BlitzMS = { max = 10000 },
  },
}
function GameUI.setup() return true end
GameUI.__contract = { provides = { "setup" }, data = { "definition" }, requires = {} }
return GameUI
