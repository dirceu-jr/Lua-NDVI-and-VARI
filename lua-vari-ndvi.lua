-- Install with 'luarocks install lua-vips' (requires LuaJIT and libvips)
local vips = require("vips")

-- Apply image manipulation algebra
-- VARI
local function vari(image)
  local r, g, b, alpha = unpack(image:bandsplit())
  local index = (g - r) / (g + r - b)
  return alpha, index
end

-- NDVI
local function ndvi(image)
  local r, g, nir, alpha = unpack(image:bandsplit())
  local index = (nir - r) / (nir + r)
  return alpha, index
end

-- Apply index with Contrast Stretching
local function apply_index(input_file, index)
  if not input_file or not index then
    error("Usage: luajit lua-vari-ndvi.lua <input_file> <NDVI|VARI>")
  end

  -- Load image
  local image = vips.Image.new_from_file("./" .. input_file)

  -- Call index method
  local alpha, result
  if index == "NDVI" then
    alpha, result = ndvi(image)
  elseif index == "VARI" then
    alpha, result = vari(image)
  else
    error("Unsupported index: " .. tostring(index) .. " (expected 'NDVI' or 'VARI')")
  end

  -- Find min/max and percentiles
  local min_val = result:min()
  local max_val = result:max()

  local nmin, nmax
  if max_val == min_val then
    nmin = min_val
    nmax = max_val
  else
    -- Scale to 0-65535 to use percent()
    local factor = 65535.0 / (max_val - min_val)
    local scaled = (result - min_val) * factor
    local scaled_ushort = scaled:cast("ushort")

    nmin = min_val + scaled_ushort:percent(3) / factor
    nmax = min_val + scaled_ushort:percent(97) / factor
  end

  if nmax == nmin then
    result = vips.Image.new_from_image(result, 0)
  else
    -- Apply image manipulation algebra to 'normalize' results
    -- Scale to 0-255 for 8-bit LUT
    result = ((result - nmin) / (nmax - nmin)) * 255
  end

  -- Apply Look-Up-Table (LUT)
  local rdylgn_image = vips.Image.new_from_file("./rdylgn.png")

  local rgb = result:maplut(rdylgn_image)

  -- Save to file
  rgb:extract_band(0, { n = 3 }):bandjoin(alpha):write_to_file("./" .. index:lower() .. ".png")
end

apply_index(arg[1], arg[2])
