-- Install with 'luarocks install lua-vips' (requires LuaJIT/Lua and libvips)
local vips = require("vips")

local DEFAULT_RED = "AMAZONIA_1_WFI_20261111_035_019_L2_BAND3.tif" -- Red
local DEFAULT_NIR = "AMAZONIA_1_WFI_20261111_035_019_L2_BAND4.tif" -- NIR
local DEFAULT_LUT = "rdylgn.png"
local DEFAULT_OUTPUT = "amazonia_ndvi.png"

-- Compute a percentile over valid (non-zero bin) quantized NDVI values in [-1, 1].
local function valid_ndvi_percentile(hist, pct)
  local width = hist:width()
  local total = 0
  local bins = {}
  for x = 1, width - 1 do
    local count = hist(x, 0)
    if type(count) == "table" then
      count = count[1]
    end
    bins[x] = count
    total = total + count
  end

  if total == 0 then
    return 0.0
  end

  local target = total * pct
  local acc = 0
  for x = 1, width - 1 do
    acc = acc + bins[x]
    if acc >= target then
      return ((x - 1) / 65534.0) * 2.0 - 1.0
    end
  end

  return 1.0
end

local function build_ndvi_png(red_path, nir_path, output_path, max_width)
  local r_raw = vips.Image.new_from_file(red_path)
  local nir_raw = vips.Image.new_from_file(nir_path)

  local r = r_raw:more(0):ifthenelse(r_raw, 0):cast("float")
  local nir = nir_raw:more(0):ifthenelse(nir_raw, 0):cast("float")

  -- Valid mask excludes nodata border pixels where both Red and NIR are <= 0
  local valid = r_raw:more(0):bandor(nir_raw:more(0))
  local denom = nir + r
  local ndvi = denom:more(0):ifthenelse((nir - r) / denom, 0)

  -- Quantize valid NDVI [-1, 1] into [1, 65535] (bin 0 reserved for nodata)
  local quantized = valid:ifthenelse(((ndvi + 1.0) * 0.5) * 65534.0 + 1.0, 0):cast("ushort")
  local hist = quantized:hist_find()
  local nmin = valid_ndvi_percentile(hist, 0.03)
  local nmax = valid_ndvi_percentile(hist, 0.97)

  -- Apply linear contrast stretching to 0-255 for 8-bit LUT mapping
  local stretched
  if nmax <= nmin then
    stretched = vips.Image.new_from_image(ndvi, 0):cast("uchar")
  else
    stretched = (((ndvi - nmin) / (nmax - nmin)) * 255.0):cast("uchar")
  end

  local lut = vips.Image.new_from_file(DEFAULT_LUT)
  local mapped = stretched:maplut(lut)
  local out = mapped:extract_band(0, { n = 3 }):bandjoin(valid):copy({ interpretation = "srgb" })

  if max_width and max_width > 0 and max_width < out:width() then
    out = out:resize(max_width / out:width())
  end

  out:write_to_file(output_path, { compression = 6 })
end

local function main()
  local red_path, nir_path, output_path, max_width

  if #arg == 0 then
    red_path = DEFAULT_RED
    nir_path = DEFAULT_NIR
    output_path = DEFAULT_OUTPUT
  elseif #arg >= 2 then
    red_path = arg[1]
    nir_path = arg[2]
    output_path = arg[3] or DEFAULT_OUTPUT
    if arg[4] then
      max_width = tonumber(arg[4])
      if not max_width or max_width <= 0 then
        error("Invalid max_width: " .. tostring(arg[4]))
      end
    end
  else
    error("Usage: luajit test-2.lua [<band3_red> <band4_nir> [output.png] [max_width]]")
  end

  build_ndvi_png(red_path, nir_path, output_path, max_width)
  print("Saved NDVI PNG to " .. output_path)
end

main()
