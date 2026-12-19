-- [[ readouts ]]
--!optimize 2

-- state
local Theme = import("ui/theme/theme")
local Spec = import("ui/foundation/spec")
local State = import("ui/foundation/state")
local TextService = game:GetService("TextService")
local Readouts = {}
local T = Theme.current

-- create
function Readouts.create(env)
  local kit, state, buildScope, refs = env.kit, env.state, env.buildScope, env.refs
  local declarations, api, instance, playerGui = env.declarations, env.api, env.instance, env.playerGui
  local inst = kit.instance

  -- readouts
  if declarations.readouts and #declarations.readouts > 0 then
    local gui = inst("ScreenGui", {
      Name = "ExodusInformationOverlay",
      DisplayOrder = Spec.DISPLAY_ORDER,
      ResetOnSpawn = false,
      IgnoreGuiInset = true,
      ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, playerGui)
    buildScope.add(gui)
    buildScope.add(State.mountLayer(buildScope, gui, playerGui, Spec.SCREEN_LAYERS.information))
    refs.informationGui = gui
    local entries, panelCache = {}, {}
    for _, definition in ipairs(declarations.readouts) do
      local label = inst("TextLabel", {
        Name = definition.id,
        Size = UDim2.fromOffset(1, 1),
        AnchorPoint = definition.anchor,
        Position = definition.position,
        BackgroundColor3 = T.Readout,
        Text = "",
        TextColor3 = T.Text,
        TextSize = 14,
        Font = Spec.FONT.label,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextTransparency = 1,
        BackgroundTransparency = 1,
        Active = false,
        Visible = false,
        ZIndex = 100,
      }, gui)
      kit.corner(label, Theme.RADIUS.Readout)
      kit.blur(label)
      inst("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5) }, label)
      entries[#entries + 1] = { label = label, definition = definition, shown = false }
    end
    local function refreshReadouts()
      for _, entry in ipairs(entries) do
        local label, definition = entry.label, entry.definition
        local text = ""
        if state.get(definition.key) == true then
          local function resolve()
            if definition.panels then
              local cached = panelCache[definition.panels]
              local now = os.clock()
              if not cached or now - cached.at >= (definition.refresh or 0.05) then
                cached = { at = now, panels = definition.panels(api) }
                panelCache[definition.panels] = cached
              end
              local lines = type(cached.panels) == "table" and cached.panels[definition.id] or nil
              return type(lines) == "table" and table.concat(lines, "\n") or tostring(lines or "")
            end
            if definition.lines then
              local lines = definition.lines(api)
              return type(lines) == "table" and table.concat(lines, "\n") or tostring(lines or "")
            end
            return tostring(definition.read(api) or "")
          end
          local ok, value = pcall(resolve)
          if ok then
            text = value
            entry.failed = false
          elseif not entry.failed then
            state.recordError("Readout." .. definition.id, value)
            entry.failed = true
          end
          if text == "" and definition.keepLast then
            text = entry.lastText or ""
          elseif text ~= "" then
            entry.lastText = text
          end
        end
        if label.Text ~= text and text ~= "" then
          label.Text = text
          local bounds = TextService:GetTextSize(text, label.TextSize, label.Font, Vector2.new(1000, 1000))
          label.Size = UDim2.fromOffset(math.ceil(bounds.X) + 16, math.ceil(bounds.Y) + 10)
        end
        local shown = text ~= "" and not env.closing()
        if entry.shown ~= shown then
          entry.shown = shown
          label.Position = definition.position
          label.TextTransparency = shown and 0 or 1
          label.BackgroundTransparency = shown and Theme.TRANSPARENCY.Readout or 1
          label.Visible = shown
        end
      end
    end
    State.every(buildScope, 0.05, function()
      if not env.closing() then
        refreshReadouts()
      end
    end)
    buildScope.add(state.observe(refreshReadouts))
    refreshReadouts()
    instance.refreshReadouts = refreshReadouts
  end

  -- information
  if declarations.information and declarations.information.snapshot then
    local previous, reported, snapshotFailure = {}, {}, nil
    local function refreshDetails()
      local ok, values = pcall(declarations.information.snapshot, api)
      if not ok or type(values) ~= "table" then
        local reason = ok and ("Expected a table from information.snapshot, got " .. type(values)) or tostring(values)
        if snapshotFailure ~= reason then
          snapshotFailure = reason
          state.recordError("UI.Information", reason)
        end
        return
      end
      snapshotFailure = nil
      local changed = false
      local function render(key, value)
        if (previous[key] ~= value or reported[key]) and instance.pages.getReadout(key) then
          local rendered, reason = pcall(instance.pages.setReadout, key, value)
          if not rendered and not reported[key] then
            warn("[Exodus Readout] " .. tostring(reason))
          end
          reported[key] = not rendered
          changed = changed or rendered
        end
      end
      for key, value in pairs(values) do
        render(key, value)
      end
      for key in pairs(previous) do
        if values[key] == nil then
          render(key, nil)
        end
      end
      previous = table.clone(values)
      if changed then
        instance.pages.refresh()
      end
    end
    refreshDetails()
    State.every(buildScope, 0.5, function()
      if instance.panelOpen then
        refreshDetails()
      end
    end)
  end
end

return Readouts
