local cst_io = require("customskirmishtrails.io")
local storage = require("customskirmishtrails.storage")

local tgx = {}

---The width and height in a TGX file, or nil.
function tgx.size(path)
  local ok, handle = pcall(io.open, path, "rb")
  if not ok or handle == nil then return nil end
  local header = handle:read(8)
  handle:close()
  if header ~= nil and #header == 8 then
    local width, height = string.unpack("<I4I4", header)
    return width, height
  end
end

---Converts the image at `path` to a TGX file the game can open by name.
function tgx.convert(path, name)
  local image, reason = cst_io.readBytes(path)
  if image == nil then error(string.format("cannot read %s: %s", path, tostring(reason))) end

  local picture = modules.gmResourceModifier:EncodeImageAsTgx(image)
  if picture == nil then error("cannot decode " .. path) end

  local target = storage.path(name)
  if target == nil then error("the user data folder is not ready") end
  local written, writeError = storage.write(name, picture.bytes)
  if not written then error(writeError) end
  return target, picture.width, picture.height
end

---The .tgx file to show for the picture at `path` in place of the game's `original` (a .tgx path,
---or nil with `originalWidth` and `originalHeight`): a .tgx is used as it is, any other picture is
---turned into the .tgx `name` in the user data folder. A size other than the original's is logged.
---Returns nil and the problem when the picture can't be read.
function tgx.ready(path, name, original, originalWidth, originalHeight)
  local result, width, height = path, nil, nil
  if not path:lower():match("%.tgx$") then
    local ok, made, madeWidth, madeHeight = pcall(tgx.convert, path, name)
    if not ok or made == nil then return nil, tostring(made) end
    result, width, height = made, madeWidth, madeHeight
  else
    width, height = tgx.size(path)
    if width == nil then return nil, string.format("%s cannot be read as a .tgx file", tostring(path)) end
  end
  if original ~= nil then originalWidth, originalHeight = tgx.size(original) end
  if originalWidth ~= nil and (width ~= originalWidth or height ~= originalHeight) then
    log(WARNING, string.format("%s is %d x %d, not %d x %d", path, width, height, originalWidth, originalHeight))
  end
  return result
end

return tgx
