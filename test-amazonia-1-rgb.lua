-- Install with 'luarocks install lua-vips' (requires LuaJIT/Lua and libvips)
local vips = require("vips")

local DEFAULT_BAND1 = "AMAZONIA_1_WFI_20261111_035_019_L2_BAND1.tif" -- Blue
local DEFAULT_BAND2 = "AMAZONIA_1_WFI_20261111_035_019_L2_BAND2.tif" -- Green
local DEFAULT_BAND3 = "AMAZONIA_1_WFI_20261111_035_019_L2_BAND3.tif" -- Red
local DEFAULT_OUTPUT = "amazonia_rgb.png"

-- Find the dark-point percentile over non-zero pixels to reduce atmospheric haze
-- while keeping nodata (0) excluded from the histogram.
local function nonzero_percentile(hist, pct)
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
    return 0
  end

  local target = total * pct
  local acc = 0
  for x = 1, width - 1 do
    acc = acc + bins[x]
    if acc >= target then
      return x
    end
  end

  return width - 1
end

-- Normalize a single 10-bit/16-bit band to 8-bit [0, 255] with dark-haze stretch.
local function stretch_band(band)
  local clean = band:more(0):ifthenelse(band, 0)
  local max_val = clean:max()
  if max_val <= 0 then
    return vips.Image.new_from_image(clean, 0):cast("uchar")
  end

  local hist = clean:hist_find()
  local lo = nonzero_percentile(hist, 0.005)
  local hi = max_val
  if hi <= lo then
    lo = 0
  end

  local scale = 255.0 / (hi - lo)
  local offset = -lo * scale
  return clean:linear(scale, offset):cast("uchar")
end

local function build_rgb_png(band1_path, band2_path, band3_path, output_path, max_width)
  -- Band mapping: Band 1 = Blue, Band 2 = Green, Band 3 = Red
  local b_raw = vips.Image.new_from_file(band1_path)
  local g_raw = vips.Image.new_from_file(band2_path)
  local r_raw = vips.Image.new_from_file(band3_path)

  local r = stretch_band(r_raw)
  local g = stretch_band(g_raw)
  local b = stretch_band(b_raw)

  -- Apply mild gamma correction so dark vegetation/terrain remain visible
  local rgb = r:bandjoin({ g, b }):copy({ interpretation = "srgb" }):gamma({ exponent = 1.6 })

  -- Set nodata border (pixels <= 0 in all bands) to transparent alpha
  local alpha = b_raw:more(0):bandor(g_raw:more(0)):bandor(r_raw:more(0))
  local out = rgb:bandjoin(alpha):copy({ interpretation = "srgb" })

  if max_width and max_width > 0 and max_width < out:width() then
    out = out:resize(max_width / out:width())
  end

  out:write_to_file(output_path, { compression = 6 })
end

local function main()
  local band1_path, band2_path, band3_path, output_path, max_width

  if #arg == 0 then
    band1_path = DEFAULT_BAND1
    band2_path = DEFAULT_BAND2
    band3_path = DEFAULT_BAND3
    output_path = DEFAULT_OUTPUT
  elseif #arg >= 3 then
    band1_path = arg[1]
    band2_path = arg[2]
    band3_path = arg[3]
    output_path = arg[4] or DEFAULT_OUTPUT
    if arg[5] then
      max_width = tonumber(arg[5])
      if not max_width or max_width <= 0 then
        error("Invalid max_width: " .. tostring(arg[5]))
      end
    end
  else
    error("Usage: luajit test.lua [<band1_blue> <band2_green> <band3_red> [output.png] [max_width]]")
  end

  build_rgb_png(band1_path, band2_path, band3_path, output_path, max_width)
  print("Saved RGB PNG to " .. output_path)
end

main()
