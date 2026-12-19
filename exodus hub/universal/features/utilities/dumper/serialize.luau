-- [[ serialize ]]
--!optimize 2

-- state
local Serialize = {}

-- creation
function Serialize.create(safeProperty, objectPath)
  local serializeValue
  serializeValue = function(value, ids, depth)
    local kind = typeof(value)
    if kind == "nil" or kind == "boolean" or kind == "string" then
      return value
    end
    if kind == "number" then
      return value == value and value ~= math.huge and value ~= -math.huge and value or tostring(value)
    end
    if kind == "EnumItem" then
      return { __type = "EnumItem", enum = tostring(value.EnumType), name = value.Name, value = value.Value }
    end
    if kind == "Vector3" or kind == "Vector3int16" then
      return { __type = kind, x = value.X, y = value.Y, z = value.Z }
    end
    if kind == "Vector2" or kind == "Vector2int16" then
      return { __type = kind, x = value.X, y = value.Y }
    end
    if kind == "CFrame" then
      return { __type = "CFrame", components = { value:GetComponents() } }
    end
    if kind == "Color3" then
      return { __type = "Color3", r = value.R, g = value.G, b = value.B }
    end
    if kind == "BrickColor" then
      return { __type = "BrickColor", name = value.Name, number = value.Number }
    end
    if kind == "UDim" then
      return { __type = "UDim", scale = value.Scale, offset = value.Offset }
    end
    if kind == "UDim2" then
      return {
        __type = "UDim2",
        x = { scale = value.X.Scale, offset = value.X.Offset },
        y = { scale = value.Y.Scale, offset = value.Y.Offset },
      }
    end
    if kind == "Rect" then
      return {
        __type = "Rect",
        min = { x = value.Min.X, y = value.Min.Y },
        max = { x = value.Max.X, y = value.Max.Y },
      }
    end
    if kind == "NumberRange" then
      return { __type = "NumberRange", min = value.Min, max = value.Max }
    end
    if kind == "NumberSequence" or kind == "ColorSequence" then
      local keypoints = {}
      for _, keypoint in ipairs(value.Keypoints) do
        keypoints[#keypoints + 1] = {
          time = keypoint.Time,
          value = serializeValue(keypoint.Value, ids, depth + 1),
          envelope = safeProperty(keypoint, "Envelope"),
        }
      end
      return { __type = kind, keypoints = keypoints }
    end
    if kind == "Font" then
      return {
        __type = "Font",
        family = safeProperty(value, "Family"),
        weight = serializeValue(safeProperty(value, "Weight"), ids, depth + 1),
        style = serializeValue(safeProperty(value, "Style"), ids, depth + 1),
      }
    end
    if kind == "PhysicalProperties" then
      return {
        __type = "PhysicalProperties",
        density = value.Density,
        friction = value.Friction,
        elasticity = value.Elasticity,
        frictionWeight = value.FrictionWeight,
        elasticityWeight = value.ElasticityWeight,
      }
    end
    if kind == "Instance" then
      return { __type = "InstanceRef", id = ids[value], path = objectPath(value) }
    end
    if kind == "buffer" then
      local ok, size = pcall(function()
        return buffer.len(value)
      end)
      return { __type = "buffer", bytes = ok and size or nil }
    end
    if kind == "table" then
      if depth >= 4 then
        return { __type = "table", truncated = true }
      end
      local result, count = {}, 0
      for key, item in pairs(value) do
        count += 1
        if count > 200 then
          result.__truncated = true
          break
        end
        result[tostring(key)] = serializeValue(item, ids, depth + 1)
      end
      return result
    end
    return { __type = kind, value = tostring(value) }
  end
  return serializeValue
end

-- module
return Serialize
