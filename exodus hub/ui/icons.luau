-- [[ ui/icons: generated icon set (build_ui_icons.py rewrites this file) ]]
--!optimize 2
-- Executor globals are reached only through core/env (SPEC rule).

local Theme = import("ui/theme")
local env = import("core/env")
local Icons = {}

-- configuration
local CONFIG = {
  VERSION = "c8bd572c814d",
  IMAGES = {
    logo = {
      png = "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",
      fallback = "",
    },
    assists = {
      png = "iVBORw0KGgoAAAANSUhEUgAAADAAAAAwCAYAAABXAvmHAAADaElEQVR42u2ZS2gUQRCGMzMbVzEuig8UcxAJ4gO8qDEKohcPweDFg+Sgt1w8avBqPAR8n2URBYUo3jQnAyaIBMSbYhBF8BAUHyBqUNDM7vg3VmHR9EzPZqd3Z3EbPvbB7E79VdXV1T0dURR1tDJ5NcwHXisLaNkI+PS6G2yg916zBHhp00AQ0Os4OEnvC60SARa7FPwAD7SoNEwA37APHNM8m0SBftsf/R1fwVr6zm+kAA55Gbwlz/oJXg+E8eq7G9G/wQ7o1K5xJoDzXqXBOzJipzDUlv/7wCdQJR6DLY1MIfb+oPBiOSaNlDdXgQPgPHgemcdv8AicAjtASRYHF/mvmKKbKy9+BqtFdDilVoDT4INmcDXmvRovwFFKKS9rAZyfPWCebj5PNz6eUBKXgUPgGpgVhjMz4BzoNf3eRfqcISOU8SEZ8TCmJOrrhIrKayHitiH1PBcCODWWgDdkQEUYosRsSxChjCzS5wsidfrpuyJd47mKAHtpQDM+Eml02bKysoG76Pr3lF6JK3rW+T9ONw8NE1EZ1GUxyCOBqpTeSbMIZpX7io3gp5h8crCgQRJbjBHB0bkqJr4TAZ4hJ89qKWMSMGUw2DNM0PVguYtu1Dd4ZDu4COZivB9ppfEWOKj9T5CyX1qQAPa2rB4lCvGElu+2IcU9A8Og23CvIIsdmcnbm8GIWHBkpammFBFq134H18EeQ1Xys4jAInAY3AO/NEPCGgzXR8UwX6bBEFhTTwpxGFU9vgJeWTxY76ga/lP1R2O0kC2udR3gWjxAXaDuNVcC9LmkeqATtsUsTZg2Ud7PGCIR1mF4xfD7WWq/+7KoQvpWrkDl7yb4ZkkB2yQOtQIwQVWtZEjluiexqRp102SbriMCL6lz3WqoPkHk4FzIi/nzvRT2OUoL20J2n6pa0bKyOz3YMt1wxNJKKOMnF1LrXTdznWRIT8KCFoqdWVIz17SjRZ7wkzHttGlvnKuzUf00IjRsaMo1HHI1XAB7tYs2LrJxqxC9aUtjs06nOQqXtE29Gk9sR4R5EBCIo/GK1qwNpzlpzsPzAfbyUzF51fqwLs3uKg8C2MNDYhKPuZi8rg93V4KPJGB/KwmQht4FX2p5YJcnAcrgI2DUpfddP2IKqM34L58T50aA145AW0BbQFtAIn8AralreVll6l8AAAAASUVORK5CYII=",
      fallback = "rbxasset://textures/ui/Settings/MenuBarIcons/GameSettingsTab.png",
    },
    settings = {
      png = "iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAADQUlEQVR42u2by05UQRCGCSSgYeLOKLA3YYjyDGqC+CaaERBfYLzwCMPlJeYRFFkoLlw5JgxblC3hMJjAqqwORYghTPc5p9u+/ZX8yUSg0tZ3pk93df8jRDQC+ROKAAAAAAEAAEAAAAAQAAAABAAAACUCYIK1yNpg7bD6rFNRX/5tXX5nAgDsaZq1xToh8yhYm6wpAKiuW6w11h+qHurb8V5yAUAJqSf3G9mL3Vy+DTaSzLN+k/34xXoEAMN1XwrlKg5ZMwBw85y/S+7jO+s2AFzXB/p/8RYAri81Tw2L94O1zGqyJkXq8wqrZ5hjINMdAIi2DIp2xnrJGh2SR/2sxTo3yLcBAFc73BOD4j8ukfOJAQS1WRsHAKLnBk/riwp5WwZ5nwHAxVSgm/NHK+QdK/FO8Bnq299lPfAFYEczwKUaA3pN8cSRDQhV/mhfM7DZGgOao7ii6wPAQDOoRo0BNSIDUKQG4A4A1J+CmpiC3AL4rBnUSo0BvcFLuP4ytCdLyirL0J9Yhuq1aDDIVoW8SwZ5F7ARu2hFFJpCnUt7wTTnU4NWxDFaEVfaNHhaVUFfaaajMXnyTZpx62jG/XsGbNqO7skOd06WqA35vFpizkc72vOBTBsHMv6OJL9Qwhe3bBzKHzg+lJ/GofxwqasjLm5GKLAPUy6+LQBKdw3a1GXia6ovXVcALt8J70qsjm5a7bQpo8u6LpJOSbuiKFH4Y1nn38ul8C4BXGpcWgcd1jZrT57wgXzelp8tpLjDDQEABAAAAAEAAEAAAAAQAABAaArCx5xj4YPyMedU+CB9zLkUP1gfcw7FD9rHnHrxg/cxpz7nB+9jThlAFD7mlJeaUfiYUwUQjY851R1uND7mFAFE5WO29Z9WZoVuye29r3DpY+74AKCKf0TxhEsf8ycfALoUV7j0Mfd9ACgiA+DSxzwAALcAdD7mAlOQPpqpTUGxvYRd+pg/YhmqD5c+5g5hIxaXjznVVkQ0PuZUm3HR+JhTPgOOwseMAxk70caBTKQ+5hwO5YP2MedwLSVoH3MuF7OC9THndjUxOB9zjpdzg/Ix53w9PQgfM0wSMGgAAAQAAAABAABAAAAAEAAAAAQA+egvqpN4KSMBBHQAAAAASUVORK5CYII=",
      fallback = "rbxasset://textures/ui/Settings/MenuBarIcons/GameSettingsTab.png",
    },
    chevron = {
      png = "iVBORw0KGgoAAAANSUhEUgAAADAAAAAwCAYAAABXAvmHAAABVElEQVR42u2YPQrCQBCFk2gjgvdQsNPCu1io4J3Ec1l5AEst7PxJHGEXRllxkrwplBd4uFi8fd/kbyZZVVXZLysjAAEIQAACEIAABCCAWXmQV6Da/nXMC7XuOIRv5F+nMtG4n9gQFV775yiAaD4R7UQH0Sr81wWEjx5T5b+0Fsl6TfZE++r1WAMgdPij8r6LRhYI66UzEJ1EN9E1/LaFSIV/el/Cema5HywbRYNFML6FCrWBSIWPxXkem1C8AnUTR6M1AOJb+K3aM0c+RrsACGv4DvIphIKAh2/aSjSBcAnfpheqA+EWvm0zZ4VwC4/oRr9BzEXj8A6Bh0e1058g4hv1rNbQ8Mh5IAVRqtag9AiPHmg+nYlStQfQ8B4T2TuEW+U9R0oNcVG9DTy850wcG8Ch6ipdxlHPgbtItOU/91WicJqf+V2IAAQgAAEIQAACEOAfAB6X5n3BjU9wiwAAAABJRU5ErkJggg==",
      fallback = "rbxasset://textures/ui/Settings/DropDown/DropDown.png",
    },
    minimize = {
      png = "iVBORw0KGgoAAAANSUhEUgAAADAAAAAwCAYAAABXAvmHAAAA1ElEQVR42u3WTQ7BQBiH8bZshLiGxL4LO5yES7kNt2BhLbbWiEz/kplEmmbUR9+SPE2exMa0P32nlTjnkn8uAQAAAAAAAAAAAAAAAAAAPw5IfVYXVvt8dRbLSp8tCufrfApIHxYaGN6BruqXruFlQPglcrVVB7VWG4N26qiWFVNQCxBmsKf2rr3jpsYxxLPRGaqTX+xi2NV3Pyax/RAbofCFhTq3dAdWFRv7rU08UnM1VTOj8iYeo9al33qRZX6krOOvBAAAAAAAAAAAAAAAAAAAaKoC/b1kd0qdb08AAAAASUVORK5CYII=",
      fallback = "rbxasset://textures/ui/Settings/Slider/Less.png",
    },
  },
}

-- assets
local cache = {}
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local digits = {}
for index = 1, #alphabet do
  digits[string.byte(alphabet, index)] = index - 1
end
local function decode(payload)
  local bytes = {}
  for index = 1, #payload, 4 do
    local a, b, c, d = string.byte(payload, index, index + 3)
    local value = digits[a] * 262144 + digits[b] * 4096 + (digits[c] or 0) * 64 + (digits[d] or 0)
    bytes[#bytes + 1] = string.char(math.floor(value / 65536) % 256)
    if c ~= 61 then
      bytes[#bytes + 1] = string.char(math.floor(value / 256) % 256)
    end
    if d ~= 61 then
      bytes[#bytes + 1] = string.char(value % 256)
    end
  end
  return table.concat(bytes)
end
local function resolve(name)
  local definition = assert(CONFIG.IMAGES[name], "Unknown UI icon: " .. tostring(name))
  if cache[name] then
    return cache[name]
  end
  local image = definition.fallback ~= "" and definition.fallback or nil
  local asset = env.get("getcustomasset") or env.get("getsynasset")
  local writefile, makefolder = env.get("writefile"), env.get("makefolder")
  local isfolder, isfile = env.get("isfolder"), env.get("isfile")
  if type(writefile) == "function" and type(asset) == "function" then
    local ok, result = pcall(function()
      local folder = "exodus hub"
      if type(makefolder) == "function" and (type(isfolder) ~= "function" or not isfolder(folder)) then
        pcall(makefolder, folder)
      end
      local path = folder .. "/ui_" .. name .. "_" .. CONFIG.VERSION .. ".png"
      if type(isfile) ~= "function" or not isfile(path) then
        writefile(path, decode(definition.png))
      end
      return asset(path)
    end)
    if ok and type(result) == "string" and result ~= "" then
      image = result
    end
  end
  if image then
    cache[name] = image
  end
  return image
end

-- Brand logo (ghost): image URI or nil when the executor has
-- no getcustomasset -- callers show nothing then, no substitute.
function Icons.logo()
  return resolve("logo")
end

-- public-api
function Icons.create(parent, name, properties)
  if name == "close" or name == "check" then
    local icon = Instance.new("Frame")
    icon.Name = "Icon_" .. name
    icon.BackgroundTransparency, icon.BorderSizePixel = 1, 0
    icon.Active, icon.Selectable = false, false
    icon.AnchorPoint, icon.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
    icon.Size, icon.ZIndex = UDim2.fromOffset(16, 16), parent.ZIndex + 1
    for key, value in pairs(properties or {}) do
      icon[key] = value
    end
    local lines = name == "close" and { { 0.5, 0.5, 0.85, 45 }, { 0.5, 0.5, 0.85, -45 } } or { { 0.29, 0.59, 0.43, 45 }, { 0.62, 0.48, 0.78, -45 } }
    for _, data in ipairs(lines) do
      local line = Instance.new("Frame")
      line.AnchorPoint, line.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(data[1], data[2])
      line.Size, line.Rotation = UDim2.new(data[3], 0, 0, 2), data[4]
      line.BackgroundColor3, line.BorderSizePixel = Theme.COLORS.icon, 0
      line.Active, line.ZIndex = false, icon.ZIndex
      local corner = Instance.new("UICorner")
      corner.CornerRadius, corner.Parent = UDim.new(0, 1), line
      line.Parent = icon
    end
    icon.Parent = parent
    return icon
  end
  if name == "information" then
    local icon = Instance.new("Frame")
    icon.Name = "Icon_information"
    icon.BackgroundTransparency = 1
    icon.BorderSizePixel = 0
    icon.Active = false
    icon.AnchorPoint = Vector2.new(0.5, 0.5)
    icon.Position = UDim2.fromScale(0.5, 0.5)
    icon.Size = UDim2.fromOffset(18, 18)
    icon.ZIndex = parent.ZIndex + 1
    for key, value in pairs(properties or {}) do
      icon[key] = value
    end
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0.5, 0)
    corner.Parent = icon
    local outline = Instance.new("UIStroke")
    outline.Color = Theme.COLORS.icon
    outline.Thickness = Theme.STROKE.thickness
    outline.Parent = icon
    for _, shape in ipairs({ { 3, 3, 0.28 }, { 2, 6, 0.62 } }) do
      local mark = Instance.new("Frame")
      mark.AnchorPoint = Vector2.new(0.5, 0.5)
      mark.Position = UDim2.fromScale(0.5, shape[3])
      mark.Size = UDim2.fromOffset(shape[1], shape[2])
      mark.BackgroundColor3 = Theme.COLORS.icon
      mark.BorderSizePixel = 0
      mark.ZIndex = icon.ZIndex
      local radius = Instance.new("UICorner")
      radius.CornerRadius = UDim.new(0.5, 0)
      radius.Parent = mark
      mark.Parent = icon
    end
    icon.Parent = parent
    return icon
  end
  local icon = Instance.new("ImageLabel")
  icon.Name = "Icon_" .. name
  icon.BackgroundTransparency = 1
  icon.Active = false
  icon.Selectable = false
  icon.BorderSizePixel = 0
  icon.Image = resolve(name)
  icon.ImageColor3 = Theme.COLORS.icon
  icon.ScaleType = Enum.ScaleType.Fit
  icon.AnchorPoint = Vector2.new(0.5, 0.5)
  icon.Position = UDim2.fromScale(0.5, 0.5)
  icon.Size = UDim2.fromOffset(18, 18)
  icon.ZIndex = parent.ZIndex + 1
  for key, value in pairs(properties or {}) do
    icon[key] = value
  end
  icon.ImageColor3 = Theme.COLORS.icon
  icon.Parent = parent
  return icon
end

return Icons
