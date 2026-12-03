-- crt.lua: draws on the grid of the original 240-line picture, one "dot" per
-- line, with scanlines and a little phosphor glow, so mod UI looks like part of
-- a 240p picture under the game's CRT shader. Mods cannot share files, so the
-- same file sits in each mod that draws (minimap, statushud, spellkeys,
-- weaponswap, sprint, enemyhp); change one, copy it to the others.
--
-- Dots: x 0..319 and y 0..239 are the original 4:3 area, where the game's HUD
-- is; crt.left and crt.right reach the edges of a wider picture. Call
-- crt.begin() at the start of each on_draw.

local crt = {}

local ox, oy, g = 0, 0, 1
crt.left, crt.right = 0, 320
crt.scan = true

function crt.begin(scanlines)
  local x, y, _, h = kf.view_original()
  local vx, _, vw = kf.view()
  g = h / 240
  ox, oy = x, y
  crt.left = math.ceil((vx - x) / g - 0.001)
  crt.right = math.floor((vx + vw - x) / g + 0.001)
  crt.scan = scanlines ~= false
end

-- A point in window pixels, as dots.
function crt.to_dots(sx, sy)
  return (sx - ox) / g, (sy - oy) / g
end

-- One run of dots on one line, x0 to x1 inclusive.
function crt.span(x0, x1, y, r, gr, b, a)
  if x1 < x0 then return end
  a = a or 1
  local px, w, top = ox + x0 * g, (x1 - x0 + 1) * g, oy + y * g
  if not crt.scan then
    ui.draw_rect(px, top, w, g, r, gr, b, a, true)
    return
  end
  -- The glow: wider and fainter, reaching most of the line.
  ui.draw_rect(px - g * 0.2, top + g * 0.08, w + g * 0.4, g * 0.84, r, gr, b, a * 0.4, true)
  -- The beam: the bright middle of the line; the dark gap between lines is left alone.
  ui.draw_rect(px, top + g * 0.2, w, g * 0.6, r, gr, b, a, true)
end

-- A solid block with no scanline gaps: for backings, so the picture behind does not show through.
function crt.fill(x, y, w, h, r, gr, b, a)
  x, y = math.floor(x), math.floor(y)
  ui.draw_rect(ox + x * g, oy + y * g, w * g, h * g, r, gr, b, a or 1, true)
end

function crt.rect(x, y, w, h, r, gr, b, a)
  x, y = math.floor(x), math.floor(y)
  for line = y, y + h - 1 do crt.span(x, x + w - 1, line, r, gr, b, a) end
end

-- A one-dot outline.
function crt.frame(x, y, w, h, r, gr, b, a)
  x, y = math.floor(x), math.floor(y)
  crt.span(x, x + w - 1, y, r, gr, b, a)
  crt.span(x, x + w - 1, y + h - 1, r, gr, b, a)
  for line = y + 1, y + h - 2 do
    crt.span(x, x, line, r, gr, b, a)
    crt.span(x + w - 1, x + w - 1, line, r, gr, b, a)
  end
end

-- A 5x7 font, capitals, in a 6-dot advance -------------------------------------

local FONT = {
  A = {" ### ", "#   #", "#   #", "#####", "#   #", "#   #", "#   #"},
  B = {"#### ", "#   #", "#   #", "#### ", "#   #", "#   #", "#### "},
  C = {" ### ", "#   #", "#    ", "#    ", "#    ", "#   #", " ### "},
  D = {"#### ", "#   #", "#   #", "#   #", "#   #", "#   #", "#### "},
  E = {"#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#####"},
  F = {"#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#    "},
  G = {" ### ", "#   #", "#    ", "# ###", "#   #", "#   #", " ####"},
  H = {"#   #", "#   #", "#   #", "#####", "#   #", "#   #", "#   #"},
  I = {" ### ", "  #  ", "  #  ", "  #  ", "  #  ", "  #  ", " ### "},
  J = {"  ###", "   # ", "   # ", "   # ", "   # ", "#  # ", " ##  "},
  K = {"#   #", "#  # ", "# #  ", "##   ", "# #  ", "#  # ", "#   #"},
  L = {"#    ", "#    ", "#    ", "#    ", "#    ", "#    ", "#####"},
  M = {"#   #", "## ##", "# # #", "# # #", "#   #", "#   #", "#   #"},
  N = {"#   #", "#   #", "##  #", "# # #", "#  ##", "#   #", "#   #"},
  O = {" ### ", "#   #", "#   #", "#   #", "#   #", "#   #", " ### "},
  P = {"#### ", "#   #", "#   #", "#### ", "#    ", "#    ", "#    "},
  Q = {" ### ", "#   #", "#   #", "#   #", "# # #", "#  # ", " ## #"},
  R = {"#### ", "#   #", "#   #", "#### ", "# #  ", "#  # ", "#   #"},
  S = {" ####", "#    ", "#    ", " ### ", "    #", "    #", "#### "},
  T = {"#####", "  #  ", "  #  ", "  #  ", "  #  ", "  #  ", "  #  "},
  U = {"#   #", "#   #", "#   #", "#   #", "#   #", "#   #", " ### "},
  V = {"#   #", "#   #", "#   #", "#   #", "#   #", " # # ", "  #  "},
  W = {"#   #", "#   #", "#   #", "# # #", "# # #", "# # #", " # # "},
  X = {"#   #", "#   #", " # # ", "  #  ", " # # ", "#   #", "#   #"},
  Y = {"#   #", "#   #", " # # ", "  #  ", "  #  ", "  #  ", "  #  "},
  Z = {"#####", "    #", "   # ", "  #  ", " #   ", "#    ", "#####"},
  ["0"] = {" ### ", "#   #", "#  ##", "# # #", "##  #", "#   #", " ### "},
  ["1"] = {"  #  ", " ##  ", "  #  ", "  #  ", "  #  ", "  #  ", " ### "},
  ["2"] = {" ### ", "#   #", "    #", "   # ", "  #  ", " #   ", "#####"},
  ["3"] = {"#####", "   # ", "  #  ", "   # ", "    #", "#   #", " ### "},
  ["4"] = {"   # ", "  ## ", " # # ", "#  # ", "#####", "   # ", "   # "},
  ["5"] = {"#####", "#    ", "#### ", "    #", "    #", "#   #", " ### "},
  ["6"] = {"  ## ", " #   ", "#    ", "#### ", "#   #", "#   #", " ### "},
  ["7"] = {"#####", "    #", "   # ", "  #  ", " #   ", " #   ", " #   "},
  ["8"] = {" ### ", "#   #", "#   #", " ### ", "#   #", "#   #", " ### "},
  ["9"] = {" ### ", "#   #", "#   #", " ####", "    #", "   # ", " ##  "},
  [" "] = {"     ", "     ", "     ", "     ", "     ", "     ", "     "},
  ["."] = {"     ", "     ", "     ", "     ", "     ", " ##  ", " ##  "},
  [","] = {"     ", "     ", "     ", "     ", " ##  ", "  #  ", " #   "},
  [":"] = {"     ", " ##  ", " ##  ", "     ", " ##  ", " ##  ", "     "},
  ["/"] = {"     ", "    #", "   # ", "  #  ", " #   ", "#    ", "     "},
  ["-"] = {"     ", "     ", "     ", "#####", "     ", "     ", "     "},
  ["'"] = {"  #  ", "  #  ", " #   ", "     ", "     ", "     ", "     "},
  ["("] = {"   # ", "  #  ", " #   ", " #   ", " #   ", "  #  ", "   # "},
  [")"] = {" #   ", "  #  ", "   # ", "   # ", "   # ", "  #  ", " #   "},
  ["%"] = {"##   ", "##  #", "   # ", "  #  ", " #   ", "#  ##", "   ##"},
  ["!"] = {"  #  ", "  #  ", "  #  ", "  #  ", "  #  ", "     ", "  #  "},
  ["?"] = {" ### ", "#   #", "    #", "   # ", "  #  ", "     ", "  #  "},
  ["+"] = {"     ", "  #  ", "  #  ", "#####", "  #  ", "  #  ", "     "},
  ["x"] = {"     ", "     ", "#   #", " # # ", "  #  ", " # # ", "#   #"},
}

-- Each glyph as runs per row: {row, x0, x1}.
local RUNS = {}
for ch, rows in pairs(FONT) do
  local runs = {}
  for row = 1, 7 do
    local line, start = rows[row], nil
    for col = 1, 6 do
      local on = col <= 5 and line:sub(col, col) == "#"
      if on and not start then start = col end
      if not on and start then
        runs[#runs + 1] = {row - 1, start - 1, col - 2}
        start = nil
      end
    end
  end
  RUNS[ch] = runs
end

local function glyph(ch)
  return RUNS[ch] or RUNS[ch:upper()] or RUNS["?"]
end

function crt.text_width(s, scale)
  scale = scale or 1
  return math.max(0, #s * 6 - 1) * scale
end

local function draw_text(x, y, s, r, gr, b, a, scale)
  for i = 1, #s do
    local ch = s:sub(i, i)
    if ch == "*" then ch = "x" else ch = ch:upper() end
    local gx = x + (i - 1) * 6 * scale
    for _, run in ipairs(glyph(ch)) do
      for k = 0, scale - 1 do
        crt.span(gx + run[2] * scale, gx + (run[3] + 1) * scale - 1, y + run[1] * scale + k, r, gr, b, a)
      end
    end
  end
end

-- Text from its top-left dot, 7 dots tall at scale 1, with a dark shadow a dot down and right.
function crt.text(x, y, s, r, gr, b, a, scale)
  scale = scale or 1
  a = a or 1
  x, y = math.floor(x), math.floor(y)
  draw_text(x + scale, y + scale, s, 0, 0, 0, a * 0.85, scale)
  draw_text(x, y, s, r, gr, b, a, scale)
end

function crt.text_centre(cx, y, s, r, gr, b, a, scale)
  crt.text(math.floor(cx - crt.text_width(s, scale) / 2 + 0.5), y, s, r, gr, b, a, scale)
end

-- Small dot pictures, rows of "#" ----------------------------------------------

function crt.sprite(x, y, rows, r, gr, b, a)
  for row = 1, #rows do
    local line, start = rows[row], nil
    for col = 1, #line + 1 do
      local on = col <= #line and line:sub(col, col) == "#"
      if on and not start then start = col end
      if not on and start then
        crt.span(x + start - 1, x + col - 2, y + row - 1, r, gr, b, a)
        start = nil
      end
    end
  end
end

return crt
