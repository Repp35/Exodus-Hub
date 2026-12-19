-- [[ ui/components/keybind: keybind row with capture cap ]]
--!optimize 2
-- Fields: title, description, key (config key holding the binding),
-- default ("F" | Enum.KeyCode), shortcutKey (defaults to key), action /
-- onClick(api) fired by the shortcut, silentShortcut, shortcutPriority.
-- The cap captures keyboard, mouse and gamepad; Backspace/Delete clears,
-- Escape/ButtonB cancels. Duplicate bindings are rejected.

local Keybind = {}

function Keybind.install(context)
  local kit, components, Theme = context.kit, context.components, context.Theme
  local control, title, shortcut = context.control, context.title, context.shortcut

  function components.keybind(parent, definition)
    assert(kit.isDesktop(), "Keybind controls are unavailable in mobile mode; enable PC UI in settings")
    definition = definition or {}
    local height = definition.description and Theme.CARD_H + 22 or Theme.CARD_H
    local handle = control(parent, definition, height)
    title(handle, definition, 64, height)
    shortcut(handle, definition.shortcutKey or definition.key, -64)
    function handle.activate()
      if not handle.enabled or handle.locked or kit.isLocked(handle) or kit.isBlocked(handle) then
        return false
      end
      local callback = kit.resolveCallback(definition, "onClick")
      if type(callback) == "table" and type(callback.onToggle) == "function" then
        return callback.onToggle(context.api, true, kit.actionContext()) ~= false
      end
      if type(callback) == "function" then
        return callback(context.api) ~= false
      end
      return true
    end
    function handle.getValue()
      return context.keyBinding(context.read(definition.key, definition.default))
    end
    return handle
  end
end

return Keybind
