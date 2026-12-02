-- [[ client snapshot serializer ]]
--!optimize 2
-- @modules dumpersnapshot

local Snapshot = {}
local Schema
local CHUNK_BYTES = 256 * 1024
local BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local CFRAME_KEYS = { "X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22" }
local PROTECTED = { Source = true, CachedRemoteSource = true, SandboxedSource = true }
local SERIALIZED_ALIASES =
  { Color3uint8 = "Color", size = "Size", shape = "Shape", MaterialVariantSerialized = "MaterialVariant", WorldPivotData = "WorldPivot", ScaleFactor = "Scale" }
local function number(value)
  if value ~= value then
    return "NAN"
  elseif value == math.huge then
    return "INF"
  elseif value == -math.huge then
    return "-INF"
  end
  return string.format("%.17g", value)
end
local function xml(value)
  return tostring(value):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"):gsub("'", "&apos;"):gsub("\r", "&#13;")
end
local function validText(value) return utf8.len(value) ~= nil and not value:find("[%z\1-\8\11\12\14-\31]") end
local function element(kind, key, value) return "<" .. kind .. ' name="' .. xml(key) .. '">' .. value .. "</" .. kind .. ">" end
local function components(keys, values)
  local parts = {}
  for i, key in ipairs(keys) do
    parts[i] = "<" .. key .. ">" .. number(values[i]) .. "</" .. key .. ">"
  end
  return table.concat(parts)
end
local function b64(bytes, checkpoint)
  local parts = {}
  for first = 1, #bytes, 3072 do
    local chunk = {}
    for i = first, math.min(#bytes, first + 3071), 3 do
      local a, b, c = bytes:byte(i, i + 2)
      local value = a * 65536 + (b or 0) * 256 + (c or 0)
      chunk[#chunk + 1] = BASE64:sub(math.floor(value / 262144) % 64 + 1, math.floor(value / 262144) % 64 + 1)
        .. BASE64:sub(math.floor(value / 4096) % 64 + 1, math.floor(value / 4096) % 64 + 1)
        .. (b and BASE64:sub(math.floor(value / 64) % 64 + 1, math.floor(value / 64) % 64 + 1) or "=")
        .. (c and BASE64:sub(value % 64 + 1, value % 64 + 1) or "=")
    end
    parts[#parts + 1] = table.concat(chunk)
    checkpoint()
  end
  return table.concat(parts)
end
local function writer(context, prefix, extension, destination)
  local parts, size, files = {}, 0, {}
  local append = destination and context.lookup("appendfile")
  if append then
    local ok, reason = context.save(context.folder .. "/" .. destination, "")
    if not ok then
      error(tostring(reason), 0)
    end
    files[1] = destination
  end
  local function flush()
    if #parts == 0 then
      return
    end
    local relative = append and destination or ("%s/%06d.%s"):format(prefix, #files + 1, extension)
    local ok, reason
    if append then
      ok, reason = pcall(append, context.folder .. "/" .. relative, table.concat(parts))
    else
      ok, reason = context.save(context.folder .. "/" .. relative, table.concat(parts))
    end
    if not ok then
      error("Cannot save " .. relative .. ": " .. tostring(reason), 0)
    end
    if not append then
      files[#files + 1] = relative
    end
    table.clear(parts)
    size = 0
    context.checkpoint()
  end
  local function push(value)
    parts[#parts + 1] = value
    size += #value
    if size >= CHUNK_BYTES then
      flush()
    end
  end
  return { push = push, flush = flush, files = files, destination = append and destination or nil }
end
local function propertiesFor(context)
  local cache, reflection = {}, nil
  pcall(function() reflection = game:GetService("ReflectionService") end)
  local function get(class)
    if cache[class] then
      return cache[class]
    end
    local found, byName = {}, {}
    local chain, visited, current = {}, {}, class
    while Schema.classes[current] and not visited[current] do
      visited[current] = true
      chain[#chain + 1] = current
      current = Schema.classes[current][1]
    end
    for index = #chain, 1, -1 do
      for name, kind, save in Schema.classes[chain[index]][2]:gmatch("([^:;]+):([^:;]+):([01])") do
        if not PROTECTED[name] then
          byName[name] = { name = name, kind = kind, save = save == "1" }
        end
      end
    end
    if reflection then
      -- Supplement bundled metadata for classes/properties added by a newer client.
      local ok, names = pcall(function() return reflection:GetPropertyNames(class) end)
      if not ok or type(names) ~= "table" then
        ok, names = pcall(function() return reflection:GetPropertiesOfClass(class) end)
      end
      if ok and type(names) == "table" then
        for _, property in ipairs(names) do
          local name = type(property) == "string" and property or property.Name
          if type(name) == "string" and not byName[name] and not PROTECTED[name] then
            byName[name] = { name = name, kind = "runtime", save = false }
          end
        end
      end
    end
    for _, property in pairs(byName) do
      found[#found + 1] = property
    end
    table.sort(found, function(a, b) return a.name < b.name end)
    cache[class] = found
    context.checkpoint()
    return found
  end
  return get
end

function Snapshot.capture(context)
  local http = game:GetService("HttpService")
  local hidden = context.lookup("gethiddenproperty")
  local readfileAPI = context.lookup("readfile")
  local properties = propertiesFor(context)
  local graph = writer(context, "snapshot/instances", "jsonl")
  local issues = writer(context, "snapshot/issues", "jsonl")
  local place = writer(context, "snapshot/place", "part", "client.rbxlx")
  local shared = writer(context, "snapshot/shared", "part")
  local stats = { propertyReadErrors = 0, unsupportedValues = 0, xmlOmissions = 0, properties = 0, blobs = 0, instances = 0 }
  local sharedCount, assets, children, roots, emitted = 0, {}, {}, {}, {}
  local function issue(item, name, category, reason)
    issues.push(http:JSONEncode({ id = item.id, property = name, category = category, reason = tostring(reason) }) .. "\n")
  end
  local function blob(item, key, bytes)
    if #bytes == 0 then
      return { type = "bytes", bytes = 0 }
    end
    stats.blobs += 1
    local path = ("snapshot/blobs/%06d_%06d.bin"):format(item.id, stats.blobs)
    local ok, reason = context.save(context.folder .. "/" .. path, bytes)
    if not ok then
      error("Cannot save " .. path .. ": " .. tostring(reason), 0)
    end
    return { type = "bytes", file = path, bytes = #bytes, property = key }
  end
  local function reference(value)
    local id = context.ids[value]
    if id then
      return { type = "Ref", id = id }, "RBX" .. id
    end
    local ok, path = pcall(function() return value:GetFullName() end)
    return { type = "externalRef", path = ok and tostring(path) or tostring(value) }, nil
  end
  local function tuple(kind, values)
    local result = {}
    for i, value in ipairs(values) do
      result[i] = type(value) == "number" and (value ~= value or math.abs(value) == math.huge) and number(value) or value
    end
    return { type = kind, value = result }
  end
  local encode
  encode = function(value, kind, item, key, visited)
    local actual = typeof(value)
    if kind == "Ref" or actual == "Instance" then
      if value == nil then
        return { type = "Ref", id = 0 }, "null", "Ref"
      end
      local encoded, referent = reference(value)
      if not referent then
        stats.xmlOmissions += 1
        issue(item, key, "reference_outside_game_snapshot", "Reference targets an excluded or undiscovered client object")
      end
      return encoded, referent, "Ref"
    elseif kind == "BinaryString" or kind == "SharedString" or kind == "NetAssetRef" or actual == "buffer" then
      local bytes = actual == "buffer" and buffer.tostring(value) or value
      if type(bytes) ~= "string" then
        error("Binary API value is " .. actual, 0)
      end
      local encoded = blob(item, key, bytes)
      encoded.valueType = kind
      if kind == "SharedString" or kind == "NetAssetRef" then
        sharedCount += 1
        -- XML referent keys need to be unique; they need not be hashes of their data.
        local id = b64(string.format("SrcDump%09d", sharedCount), context.checkpoint)
        shared.push('<SharedString md5="' .. id .. '">' .. b64(bytes, context.checkpoint) .. "</SharedString>\n")
        return encoded, id, kind
      end
      return encoded, b64(bytes, context.checkpoint), "BinaryString"
    elseif value == nil then
      if kind == "PhysicalProperties" then
        return { type = kind, null = true }, "<CustomPhysics>false</CustomPhysics>", kind
      elseif kind == "OptionalCoordinateFrame" or kind == "Optional<CFrame>" then
        return { type = kind, null = true }, "", "OptionalCoordinateFrame"
      end
      return { type = kind, null = true }, nil, kind
    elseif actual == "boolean" then
      return value, tostring(value), "bool"
    elseif actual == "number" then
      local encoded = value
      if value ~= value or math.abs(value) == math.huge then
        encoded = { type = "number", value = number(value) }
      end
      local xmlType = kind == "int" and "int" or kind == "int64" and "int64" or kind == "float" and "float" or "double"
      return encoded, number(value), xmlType
    elseif actual == "string" then
      if not validText(value) then
        return blob(item, key, value), nil, "string"
      end
      if kind == "ContentId" then
        if value ~= "" then
          assets[value] = true
        end
        return { type = kind, value = value }, value == "" and "<null></null>" or "<url>" .. xml(value) .. "</url>", "ContentId"
      elseif kind == "UniqueId" or kind == "SecurityCapabilities" then
        return { type = kind, value = value }, xml(value), kind
      end
      return value, xml(value), "string"
    elseif actual == "EnumItem" then
      return { type = "EnumItem", enum = tostring(value.EnumType), name = value.Name, value = value.Value }, tostring(value.Value), "token"
    elseif actual == "Vector3" or actual == "Vector3int16" then
      local values = { value.X, value.Y, value.Z }
      return tuple(actual, values), components({ "X", "Y", "Z" }, values), actual
    elseif actual == "Vector2" or actual == "Vector2int16" then
      local values = { value.X, value.Y }
      return tuple(actual, values), components({ "X", "Y" }, values), actual
    elseif actual == "Color3" then
      local values = { value.R, value.G, value.B }
      if kind == "Color3uint8" then
        local packed = 4278190080
          + math.round(math.clamp(value.R, 0, 1) * 255) * 65536
          + math.round(math.clamp(value.G, 0, 1) * 255) * 256
          + math.round(math.clamp(value.B, 0, 1) * 255)
        return tuple(actual, values), tostring(packed), "Color3uint8"
      end
      return tuple(actual, values), components({ "R", "G", "B" }, values), actual
    elseif actual == "CFrame" then
      local values = { value:GetComponents() }
      local body = components(CFRAME_KEYS, values)
      if kind == "OptionalCoordinateFrame" or kind == "Optional<CFrame>" then
        return tuple(actual, values), "<CFrame>" .. body .. "</CFrame>", "OptionalCoordinateFrame"
      end
      return tuple(actual, values), body, "CoordinateFrame"
    elseif actual == "UDim" then
      return tuple(actual, { value.Scale, value.Offset }), components({ "S", "O" }, { value.Scale, value.Offset }), actual
    elseif actual == "UDim2" then
      local values = { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }
      return tuple(actual, values), components({ "XS", "XO", "YS", "YO" }, values), actual
    elseif actual == "BrickColor" then
      return { type = actual, value = value.Number }, tostring(value.Number), "int"
    elseif actual == "NumberRange" then
      return tuple(actual, { value.Min, value.Max }), number(value.Min) .. " " .. number(value.Max), actual
    elseif actual == "NumberSequence" or actual == "ColorSequence" then
      local points, text = {}, {}
      for _, point in ipairs(value.Keypoints) do
        local values = actual == "NumberSequence" and { point.Time, point.Value, point.Envelope }
          or { point.Time, point.Value.R, point.Value.G, point.Value.B, 0 }
        points[#points + 1] = tuple("keypoint", values).value
        for _, component in ipairs(values) do
          text[#text + 1] = number(component)
        end
      end
      return { type = actual, keypoints = points }, table.concat(text, " ") .. " ", actual
    elseif actual == "Rect" then
      local values = { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y }
      return tuple(actual, values),
        "<min>" .. components({ "X", "Y" }, { value.Min.X, value.Min.Y }) .. "</min><max>" .. components({ "X", "Y" }, { value.Max.X, value.Max.Y }) .. "</max>",
        "Rect2D"
    elseif actual == "PhysicalProperties" then
      local values = { value.Density, value.Friction, value.Elasticity, value.FrictionWeight, value.ElasticityWeight, value.AcousticAbsorption }
      return tuple(actual, values),
        "<CustomPhysics>true</CustomPhysics>" .. components(
          { "Density", "Friction", "Elasticity", "FrictionWeight", "ElasticityWeight", "AcousticAbsorption" },
          values
        ),
        actual
    elseif actual == "Font" then
      assets[value.Family] = true
      return { type = actual, family = value.Family, weight = value.Weight.Value, style = value.Style.Name },
        "<Family><url>" .. xml(value.Family) .. "</url></Family><Weight>" .. value.Weight.Value .. "</Weight><Style>" .. xml(value.Style.Name) .. "</Style>",
        actual
    elseif actual == "Ray" then
      local origin, direction = value.Origin, value.Direction
      return tuple(actual, { origin.X, origin.Y, origin.Z, direction.X, direction.Y, direction.Z }),
        "<origin>" .. components({ "X", "Y", "Z" }, { origin.X, origin.Y, origin.Z }) .. "</origin><direction>" .. components(
          { "X", "Y", "Z" },
          { direction.X, direction.Y, direction.Z }
        ) .. "</direction>",
        actual
    elseif actual == "Axes" or actual == "Faces" then
      local names = actual == "Axes" and { "X", "Y", "Z" } or { "Right", "Top", "Back", "Left", "Bottom", "Front" }
      local mask = 0
      for i, name in ipairs(names) do
        if value[name] then
          mask += 2 ^ (i - 1)
        end
      end
      local lower = actual:lower()
      return { type = actual, value = mask }, "<" .. lower .. ">" .. mask .. "</" .. lower .. ">", actual
    elseif actual == "DateTime" then
      return { type = actual, unixMilliseconds = value.UnixTimestampMillis }, nil, actual
    elseif actual == "Region3" then
      return { type = actual, cframe = encode(value.CFrame, "CFrame", item, key), size = encode(value.Size, "Vector3", item, key) }, nil, actual
    elseif actual == "Region3int16" then
      return { type = actual, min = encode(value.Min, "Vector3int16", item, key), max = encode(value.Max, "Vector3int16", item, key) }, nil, actual
    elseif actual == "Content" then
      local source = value.SourceType.Name
      if source == "None" then
        return { type = actual, sourceType = source }, "<null></null>", actual
      elseif source == "Uri" then
        assets[value.Uri] = true
        return { type = actual, sourceType = source, uri = value.Uri }, "<uri>" .. xml(value.Uri) .. "</uri>", actual
      elseif source == "Object" then
        local ref, referent = reference(value.Object)
        return { type = actual, sourceType = source, object = ref }, referent and "<Ref>" .. referent .. "</Ref>" or nil, actual
      end
    elseif actual == "UniqueId" or actual == "SecurityCapabilities" then
      local text = tostring(value)
      return { type = actual, value = text }, xml(text), actual
    elseif actual == "table" then
      visited = visited or {}
      if visited[value] then
        error("Cyclic property value", 0)
      end
      visited[value] = true
      local entries = {}
      for keyValue, member in pairs(value) do
        entries[#entries + 1] = { key = encode(keyValue, "runtime", item, key, visited), value = encode(member, "runtime", item, key, visited) }
        context.checkpoint()
      end
      visited[value] = nil
      return { type = kind, entries = entries }, nil, kind
    end
    error("Unsupported property type: " .. actual .. " (" .. kind .. ")", 0)
  end
  local function read(object, property)
    local ok, value
    if property.hidden and hidden then
      ok, value = pcall(hidden, object, property.name)
      if ok then
        return true, value
      end
    end
    ok, value = pcall(function() return object[property.name] end)
    if ok then
      return true, value
    end
    if not property.hidden and hidden then
      local success, result = pcall(hidden, object, property.name)
      if success then
        property.hidden = true
        return true, result
      end
      value = result
    end
    -- Fall back to public aliases only after reading the actual serialized property fails.
    local alias = SERIALIZED_ALIASES[property.name]
    if alias then
      local success, result = pcall(function() return object[alias] end)
      if success then
        return true, result
      end
    end
    return false, value
  end
  local function capture(item)
    local record = {
      id = item.id,
      class = item.class,
      parent = context.ids[item.parent] or 0,
      origin = item.origin,
      properties = {},
      attributes = {},
      tags = {},
      bytecode = item.bytecode,
      bytecodeStatus = item.bytecodeStatus,
      source = item.source,
    }
    local xmlProperties = {}
    for _, property in ipairs(properties(item.class)) do
      local ok, value = read(item.instance, property)
      if ok then
        local encoded, encodedValue, body, kind = pcall(encode, value, property.kind, item, property.name)
        if encoded then
          record.properties[property.name] = { valueType = property.kind, value = encodedValue }
          stats.properties += 1
          if property.save and body ~= nil then
            xmlProperties[#xmlProperties + 1] = element(kind, property.name, body)
          elseif property.save then
            stats.xmlOmissions += 1
            issue(item, property.name, "xml_omission", "Value preserved in snapshot graph; XML representation unavailable")
          end
        else
          stats.unsupportedValues += 1
          record.properties[property.name] = { valueType = property.kind, unavailable = true, representation = tostring(value) }
          issue(item, property.name, "encode_error", encodedValue)
        end
      else
        stats.propertyReadErrors += 1
        issue(item, property.name, "read_error", value)
      end
      context.checkpoint()
    end
    local attrOk, attributes = pcall(function() return item.instance:GetAttributes() end)
    if attrOk then
      for key, value in pairs(attributes) do
        local ok, encoded = pcall(encode, value, "attribute", item, key)
        if ok then
          record.attributes[key] = encoded
        else
          stats.unsupportedValues += 1
          issue(item, key, "attribute_error", encoded)
        end
      end
    else
      stats.propertyReadErrors += 1
      issue(item, "attributes", "read_error", attributes)
    end
    local tagsOk, tags = pcall(function() return item.instance:GetTags() end)
    if tagsOk then
      record.tags = tags
    else
      stats.propertyReadErrors += 1
      issue(item, "tags", "read_error", tags)
    end
    if item.source then
      local ok, source = false, nil
      if readfileAPI then
        ok, source = pcall(readfileAPI, context.folder .. "/" .. item.source.file)
      end
      if ok and type(source) == "string" and validText(source) then
        xmlProperties[#xmlProperties + 1] = element("ProtectedString", "Source", xml(source))
      else
        stats.xmlOmissions += 1
        issue(item, "Source", "xml_omission", "Decompiled source retained in " .. item.source.file .. "; could not embed it into XML")
      end
    end
    graph.push(http:JSONEncode(record) .. "\n")
    stats.instances += 1
    if stats.instances % 250 == 0 then
      context.onProgress(stats.instances, #context.catalog)
    end
    return table.concat(xmlProperties, "\n")
  end
  for _, item in ipairs(context.catalog) do
    local parentId = context.ids[item.parent]
    if parentId then
      local list = children[parentId] or {}
      children[parentId] = list
      list[#list + 1] = item.id
    else
      roots[#roots + 1] = item.id
    end
    context.checkpoint()
  end
  place.push('<roblox version="4"><External>null</External><External>nil</External>\n')
  local stack = {}
  for index = #roots, 1, -1 do
    stack[#stack + 1] = roots[index]
  end
  while #stack > 0 do
    local id = table.remove(stack)
    if id == 0 then
      place.push("</Item>\n")
    elseif not emitted[id] then
      emitted[id] = true
      local item = context.catalog[id]
      local body = capture(item)
      if item.instance ~= game then
        place.push('<Item class="' .. xml(item.class) .. '" referent="RBX' .. item.id .. '"><Properties>\n' .. body .. "\n</Properties>\n")
        stack[#stack + 1] = 0
      end
      local list = children[id] or {}
      for index = #list, 1, -1 do
        stack[#stack + 1] = list[index]
      end
    end
    context.checkpoint()
  end
  shared.flush()
  if #shared.files > 0 then
    if not readfileAPI then
      stats.xmlOmissions += sharedCount
    else
      place.push("<SharedStrings>\n")
      for _, file in ipairs(shared.files) do
        place.push(readfileAPI(context.folder .. "/" .. file))
        context.checkpoint()
      end
      place.push("</SharedStrings>\n")
    end
  end
  place.push("</roblox>\n")
  place.flush()
  graph.flush()
  issues.flush()
  local assetList = {}
  for uri in pairs(assets) do
    assetList[#assetList + 1] = uri
  end
  table.sort(assetList)
  local index = {
    format = 1,
    instances = graph.files,
    issues = issues.files,
    xmlParts = place.files,
    sharedStringParts = shared.files,
    placeFile = place.destination,
    partsOrder = "Concatenate xmlParts in listed order. Scripts remain in bytecode/*.bin and scripts.json.",
    assetReferences = assetList,
    assetPayloadsDownloaded = false,
    statistics = stats,
  }
  local ok, reason = context.save(context.folder .. "/snapshot/index.json", http:JSONEncode(index))
  if not ok then
    error(tostring(reason), 0)
  end
  context.onProgress(stats.instances, #context.catalog)
  stats.placeFile, stats.indexFile = index.placeFile, "snapshot/index.json"
  return stats
end
function Snapshot.setup(deps)
  Schema = deps.Schema
  return true
end
Snapshot.__contract = {
  access = { default = "tooling.execute" },
  requires = { Schema = "dumperschema" },
  requiresData = { Schema = { "classes" } },
  provides = { "setup", "capture" },
}
return Snapshot
