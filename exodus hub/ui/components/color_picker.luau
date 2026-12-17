--!optimize 2
-- @modules uicolorpicker
local Picker = {}
function Picker.setup() return true end
function Picker.install(context)
  function context.components.colorPicker(parent, definition)
    local kit, C = context.kit, context.C
    local handle = context.control(parent, definition, definition.description and 70 or 48)
    context.title(handle, definition, 110, handle.Root.Size.Y.Offset)
    local swatch = context.button(handle.Root, "", { Name = "Color", Size = UDim2.fromOffset(86, 28), Position = UDim2.new(1, -100, 0.5, -14), ZIndex = 14 })
    local value
    function handle.setValue(nextValue)
      if typeof(nextValue) == "Color3" then
        nextValue = { r = nextValue.R, g = nextValue.G, b = nextValue.B, a = 1 }
      end
      nextValue = nextValue or { r = 1, g = 1, b = 1, a = 1 }
      value = { r = nextValue.r, g = nextValue.g, b = nextValue.b, a = nextValue.a or 1 }
      local color = Color3.new(value.r, value.g, value.b)
      swatch.BackgroundColor3 = color
      swatch.Text = "#" .. color:ToHex():upper()
      swatch.TextColor3 = color.R * 0.299 + color.G * 0.587 + color.B * 0.114 > 0.6 and Color3.new(0, 0, 0) or C.text
    end
    function handle.getValue() return table.clone(value) end
    handle.scope.connect(swatch.Activated, function()
      if not handle.enabled or kit.isBlocked(handle) then
        return
      end
      kit.openColorModal(value, function(color)
        if context.commit(handle, definition, color) then
          handle.setValue(color)
        else
          return false
        end
      end)
    end)
    handle.setValue(context.read(definition.key, definition.value or definition.color))
    context.bind(handle, definition.key, handle.setValue)
    return handle
  end
end
Picker.__contract = { component = true, provides = { "setup", "install" }, requires = {} }
return Picker
