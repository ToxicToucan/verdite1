-- Minimap: a corner map of the cells the player has seen, and the whole floor
-- on the "full_map" action (M, the touch Map button), both drawn dot by dot on
-- the 240-line grid with a CRT look. Locked doors, chests, save points,
-- fountains, people, warps and items show once the player has seen where they
-- are. A locked door (or chest) shows which key opens it only once that key is
-- in the pack: it takes the key's colour, listed in the full map's legend.
-- Read-only: it changes nothing in the game but the pause while the full map is open.
--
-- MAP ITEM (the Keeper's or Magician's map in the pack). The game itself counts
-- the whole floor as seen once the player holds it.
--   optional  explored cells always show
--   required  nothing shows until the map item is in the pack

local crt = require("crt")

local N = 128                -- cells scanned each way; the disc's floors are 100
local ROWS_PER_UPDATE = 16   -- the whole floor is read again every half second
local DIM = 10               -- palette offset for cells shown by the map item, not yet seen

local PALETTE = {
  {0.80, 0.74, 0.60},  -- 1 floor
  {0.30, 0.28, 0.26},  -- 2 wall
  {0.92, 0.60, 0.18},  -- 3 door
  {0.62, 0.48, 0.30},  -- 4 door, open
  {0.16, 0.16, 0.34},  -- 5 chasm
  {0.72, 0.72, 0.92},  -- 6 harp bridge
  {0.36, 0.36, 0.52},  -- 7 harp bridge, raised
  {0.78, 0.42, 0.22},  -- 8 pit
  {0.48, 0.72, 0.30},  -- 9 poison
  {0.34, 0.22, 0.48},  -- 10 bottomless
}
for i = 1, DIM do
  local c = PALETTE[i]
  PALETTE[i + DIM] = {c[1] * 0.5, c[2] * 0.5, c[3] * 0.5}
end

local CELL_COLOUR = {
  floor = 1, wall = 2, door = 3, door_open = 4, chasm = 5,
  harp_bridge = 6, harp_bridge_raised = 7,
}
local HAZARD_COLOUR = {pit = 8, poison = 9, bottomless = 10}

-- A diagonal half cell: whether a point (u east, v north, 0..1 in the cell) is
-- in its walkable half.
local HALF = {
  half_x_ge_z = function(u, v) return u >= v end,
  half_z_ge_x = function(u, v) return v >= u end,
  half_sum_le = function(u, v) return u + v <= 1 end,
  half_sum_ge = function(u, v) return u + v >= 1 end,
}

-- 3x3 dot pictures for the markers.
local SHAPE = {
  square = {"###", "###", "###"},
  ring = {"###", "# #", "###"},
  plus = {" # ", "###", " # "},
  cross = {"# #", " # ", "# #"},
  dot = {"#"},
}

-- What a marker looks like and is called. `fixed` ones are part of the floor,
-- so the map item shows them; the rest need the player to have seen the place.
local MARKS = {
  locked_door = {name = "LOCKED DOOR", r = 0.95, g = 0.20, b = 0.20, shape = "square", fixed = true},
  chest = {name = "CHEST", r = 1.00, g = 0.85, b = 0.20, shape = "square"},
  save_point = {name = "SAVE POINT", r = 0.35, g = 0.55, b = 1.00, shape = "ring", fixed = true},
  fountain = {name = "FOUNTAIN", r = 0.30, g = 0.90, b = 0.95, shape = "plus", fixed = true},
  warp = {name = "WARP", r = 0.95, g = 0.40, b = 0.95, shape = "cross", fixed = true},
  npc = {name = "PERSON", r = 0.35, g = 0.90, b = 0.40, shape = "plus"},
  item = {name = "ITEM", r = 1.00, g = 1.00, b = 1.00, shape = "dot"},
  enemy = {name = "ENEMY", r = 1.00, g = 0.45, b = 0.20, shape = "dot"},
}
local LEGEND = {"locked_door", "chest", "save_point", "fountain", "warp", "npc", "item", "enemy"}

-- Colours for the keys the player holds, given out in item order on each floor.
local KEY_COLOURS = {
  {1.00, 0.55, 0.10}, {0.30, 0.65, 1.00}, {0.95, 0.35, 0.80}, {0.25, 0.95, 0.75},
  {0.95, 0.95, 0.35}, {0.65, 1.00, 0.35}, {0.85, 0.60, 1.00}, {1.00, 0.75, 0.60},
}

-- The floor as last read ----------------------------------------------------

local colours = {}    -- z -> {[x] = palette index, 0 for nothing drawn}
local halves = {}     -- z -> {[x] = half-cell kind}
local signature = {}  -- z -> a string of the row, to notice a change
local version = 0     -- counts changes to the cells, for the full map's cache
local seen_at = {}    -- z * N + x -> true for a cell the player has seen
local bounds = nil    -- {min_x, max_x, min_z, max_z} of the cells that are not void
local floor = 0
local cursor = 0
local marks = {}      -- {mark, x, z, key}: the markers to draw
local keys = {}       -- the held keys that open something on this floor: {item, name, colour}
local blank = false   -- "required" and no map item: nothing shows
local pose = nil      -- {x, z, yaw, at} of the player at the last update, and the one before
local pose_before = nil

local function reset()
  colours, halves, signature, seen_at, bounds, cursor, marks, keys = {}, {}, {}, {}, nil, 0, {}, {}
  pose, pose_before = nil, nil
  version = version + 1
end

local function grow_bounds(x, z)
  if not bounds then
    bounds = {x, x, z, z}
    return
  end
  if x < bounds[1] then bounds[1] = x end
  if x > bounds[2] then bounds[2] = x end
  if z < bounds[3] then bounds[3] = z end
  if z > bounds[4] then bounds[4] = z end
end

local function read_row(z, reveal)
  local automap = kf.automap
  local row, row_halves, parts = {}, {}, {}
  for x = 0, N - 1 do
    local kind = automap.cell(x, z)
    local c = 0
    if kind ~= "void" then
      grow_bounds(x, z)
      local seen = automap.seen(x, z)
      seen_at[z * N + x] = seen or nil
      if not blank and (seen or (reveal and kind ~= "wall")) then
        local shade = seen and 0 or DIM
        if HALF[kind] then
          c = (HAZARD_COLOUR[automap.hazard(x, z)] or 1) + shade
          row_halves[x] = kind
        else
          c = CELL_COLOUR[kind] or 1
          if kind == "floor" then c = HAZARD_COLOUR[automap.hazard(x, z)] or c end
          c = c + shade
        end
      end
    end
    row[x] = c
    parts[#parts + 1] = row_halves[x] and (c .. kind:sub(-3)) or c
  end
  local text = table.concat(parts, ",")
  if text ~= signature[z] then
    signature[z] = text
    version = version + 1
  end
  colours[z], halves[z] = row, row_halves
end

-- Seen, or beside a seen cell: a chest or a save point may sit in a wall.
local function near_seen(x, z)
  local cell_x, cell_z = math.floor(x), math.floor(z)
  for dz = -1, 1 do
    for dx = -1, 1 do
      local nx, nz = cell_x + dx, cell_z + dz
      if nx >= 0 and nx < N and nz >= 0 and nz < N and seen_at[nz * N + nx] then return true end
    end
  end
  return false
end

-- The key a lock takes, when the player holds it: label below 128 is the key's
-- item id, 255 is open, and anything else opens by other means.
local function held_key(label)
  if label < 128 and kf.items.count(label) > 0 then return label end
  return nil
end

local function read_markers(reveal)
  marks, keys = {}, {}
  if blank then return end
  local found = {}
  for _, marker in ipairs(kf.automap.markers()) do
    local mark = MARKS[marker.kind]
    local wanted = mark ~= nil
    if marker.kind == "enemy" then wanted = config.enemies end
    if marker.kind == "item" then wanted = config.items end
    if wanted and (near_seen(marker.x, marker.z) or (reveal and mark.fixed)) then
      local key = nil
      if marker.kind == "locked_door" or marker.kind == "chest" then key = held_key(marker.label) end
      if key then found[key] = true end
      marks[#marks + 1] = {mark = mark, x = marker.x, z = marker.z, key = key,
                           empty = marker.kind == "chest" and #marker.items == 0}
    end
  end
  local ids = {}
  for item in pairs(found) do ids[#ids + 1] = item end
  table.sort(ids)
  local colour_of = {}
  for i, item in ipairs(ids) do
    local colour = KEY_COLOURS[(i - 1) % #KEY_COLOURS + 1]
    colour_of[item] = colour
    keys[#keys + 1] = {item = item, name = kf.items.name(item) or ("KEY " .. item), colour = colour}
  end
  for _, m in ipairs(marks) do
    if m.key then m.key_colour = colour_of[m.key] end
  end
end

function on_map_load() reset() end

function on_update()
  if kf.context() == "opening" then
    reset()
    floor = 0
    return
  end
  local automap = kf.automap
  if automap.floor ~= floor then
    reset()
    floor = automap.floor
  end
  if floor == 0 then return end

  local was_blank = blank
  blank = config.map_item == "required" and not automap.owns_map
  if blank ~= was_blank then version = version + 1 end
  local reveal = automap.owns_map

  -- The rows around the player every update, so the map fills in as they walk;
  -- the rest of the floor a few rows at a time.
  local player_z = math.floor(automap.player_z)
  for z = math.max(0, player_z - 3), math.min(N - 1, player_z + 3) do read_row(z, reveal) end
  for _ = 1, ROWS_PER_UPDATE do
    read_row(cursor, reveal)
    cursor = (cursor + 1) % N
  end
  read_markers(reveal)

  pose_before = pose
  pose = {x = automap.player_x, z = automap.player_z, yaw = automap.player_yaw, at = mod.time()}
end

-- Drawing -------------------------------------------------------------------

local function clamp(value, low, high)
  return math.max(low, math.min(high, value))
end

-- The player this frame: between the last two updates, so the map glides.
local function player_now()
  if not pose_before then return pose.x, pose.z, pose.yaw end
  local span = pose.at - pose_before.at
  local t = span > 0 and clamp((mod.time() - pose.at) / span, 0, 1) or 1
  local turn = (pose.yaw - pose_before.yaw + math.pi) % (2 * math.pi) - math.pi
  return pose_before.x + (pose.x - pose_before.x) * t,
         pose_before.z + (pose.z - pose_before.z) * t,
         pose_before.yaw + turn * t
end

-- The map in a region of dots: (left, top) its first dot, w by h dots, s dots
-- to a cell, and the cell point (cx, cz) at its middle. North is up. Each dot
-- takes the cell under its centre. Returns runs {line, x0, x1, palette index}.
local function raster(left, top, w, h, s, cx, cz)
  local runs = {}
  for j = 0, h - 1 do
    local zc = cz + (h / 2 - (j + 0.5)) / s
    local z = math.floor(zc)
    local row, row_halves = colours[z], halves[z]
    local v = zc - z
    local run_colour, run_start = nil, 0
    for i = 0, w do
      local c = nil
      if row and i < w then
        local xc = cx + ((i + 0.5) - w / 2) / s
        local x = math.floor(xc)
        local value = row[x]
        if value and value > 0 then
          local half = row_halves[x]
          if half and not HALF[half](xc - x, v) then
            value = value > DIM and (2 + DIM) or 2
          end
          c = value
        end
      end
      if c ~= run_colour then
        if run_colour then runs[#runs + 1] = {top + j, left + run_start, left + i - 1, run_colour} end
        run_colour, run_start = c, i
      end
    end
  end
  return runs
end

local function draw_runs(runs)
  for _, run in ipairs(runs) do
    local c = PALETTE[run[4]]
    crt.span(run[2], run[3], run[1], c[1], c[2], c[3], 1)
  end
end

-- A marker: a dark backing, its shape, and for a lock whose key is held, the key's colour.
local function draw_mark(m, x, y)
  local mark = m.mark
  local shape = SHAPE[mark.shape]
  local r, g, b = mark.r, mark.g, mark.b
  if m.empty then r, g, b = 0.5, 0.5, 0.5 end
  if mark.shape == "dot" then
    crt.span(x, x, y, r, g, b, 1)
    return
  end
  crt.fill(x - 2, y - 2, 5, 5, 0, 0, 0, 0.9)
  if m.key_colour and mark == MARKS.locked_door then
    r, g, b = m.key_colour[1], m.key_colour[2], m.key_colour[3]
  end
  crt.sprite(x - 1, y - 1, shape, r, g, b, 1)
  if m.key_colour and mark == MARKS.chest then
    crt.span(x, x, y, m.key_colour[1], m.key_colour[2], m.key_colour[3], 1)
  end
end

local function draw_marks(left, top, w, h, s, cx, cz)
  for _, m in ipairs(marks) do
    local x = math.floor(left + w / 2 + (m.x - cx) * s)
    local y = math.floor(top + h / 2 - (m.z - cz) * s)
    if x >= left + 1 and x <= left + w - 2 and y >= top + 1 and y <= top + h - 2 then
      draw_mark(m, x, y)
    end
  end
end

local function in_triangle(px, py, ax, ay, bx, by, cx, cy)
  local d1 = (px - bx) * (ay - by) - (ax - bx) * (py - by)
  local d2 = (px - cx) * (by - cy) - (bx - cx) * (py - cy)
  local d3 = (px - ax) * (cy - ay) - (cx - ax) * (py - ay)
  local negative = d1 < 0 or d2 < 0 or d3 < 0
  local positive = d1 > 0 or d2 > 0 or d3 > 0
  return not (negative and positive)
end

-- The player: an arrow of dots with a dark edge. yaw 0 faces north (up), and grows turning west.
local function draw_player(x, y, yaw, size)
  local dx, dy = -math.sin(yaw), -math.cos(yaw)
  local ax, ay = x + dx * size * 1.3, y + dy * size * 1.3
  local bx, by = x - dx * size - dy * size * 0.85, y - dy * size + dx * size * 0.85
  local cx, cy = x - dx * size + dy * size * 0.85, y - dy * size - dx * size * 0.85
  local reach = math.ceil(size * 1.4) + 1
  local set = {}
  for j = -reach, reach do
    for i = -reach, reach do
      if in_triangle(math.floor(x) + i + 0.5, math.floor(y) + j + 0.5, ax, ay, bx, by, cx, cy) then
        set[j * 100 + i] = true
      end
    end
  end
  local base_x, base_y = math.floor(x), math.floor(y)
  for j = -reach - 1, reach + 1 do
    for i = -reach - 1, reach + 1 do
      if not set[j * 100 + i] and (set[j * 100 + i - 1] or set[j * 100 + i + 1] or set[(j - 1) * 100 + i] or set[(j + 1) * 100 + i]) then
        crt.span(base_x + i, base_x + i, base_y + j, 0, 0, 0, 1)
      end
    end
  end
  for j = -reach, reach do
    for i = -reach, reach do
      if set[j * 100 + i] then crt.span(base_x + i, base_x + i, base_y + j, 1, 1, 1, 1) end
    end
  end
end

-- The minimap ---------------------------------------------------------------

local function draw_minimap()
  local side = config.box
  local margin = 10
  local left = (config.corner == "tl" or config.corner == "bl") and margin or (320 - margin - side)
  -- The top corners start below the game's HP bars and compass.
  local top = (config.corner == "tl" or config.corner == "tr") and 54 or (240 - margin - side)
  local px, pz, yaw = player_now()

  crt.frame(left - 1, top - 1, side + 2, side + 2, 0.75, 0.65, 0.35, 1)
  crt.fill(left, top, side, side, 0.03, 0.03, 0.04, 0.9)
  if blank then
    crt.text_centre(left + side / 2, top + side / 2 - 4, "NO MAP", 0.8, 0.75, 0.6, 1)
    return
  end
  local s = config.zoom
  draw_runs(raster(left, top, side, side, s, px, pz))
  draw_marks(left, top, side, side, s, px, pz)
  draw_player(left + side / 2, top + side / 2, yaw, clamp(s * 1.1, 2.2, 4))
end

-- The full map --------------------------------------------------------------

local full_open = false
local zoom = 1
local centre_x, centre_z = nil, nil
local cache = {key = nil, runs = nil}
local last_frame = nil

-- Other mods may open and close the full map: mods.get("minimap").toggle().
local toggle_asked, zoom_asked = false, false
function exports.toggle() toggle_asked = true end
function exports.zoom() zoom_asked = true end

local function close_full()
  full_open = false
  kf.game.paused = false
end

local function draw_legend(x, top, bottom)
  local y = top
  for _, kind in ipairs(LEGEND) do
    if (kind ~= "enemy" or config.enemies) and (kind ~= "item" or config.items) then
      local mark = MARKS[kind]
      draw_mark({mark = mark}, x + 2, y + 3)
      crt.text(x + 8, y, mark.name, 0.85, 0.82, 0.72, 1)
      y = y + 10
    end
  end
  if #keys > 0 then
    y = y + 4
    crt.text(x, y, "KEYS HELD", 0.95, 0.85, 0.5, 1)
    y = y + 10
    for _, key in ipairs(keys) do
      if y > bottom - 34 then break end
      crt.rect(x, y, 5, 7, key.colour[1], key.colour[2], key.colour[3], 1)
      crt.text(x + 8, y, key.name:sub(1, 15), key.colour[1], key.colour[2], key.colour[3], 1)
      y = y + 10
    end
  end
  local hints = {"M  CLOSE", "F  ZOOM " .. zoom .. "X"}
  if zoom > 1 and config.pause then hints[#hints + 1] = "WASD  LOOK" end
  for i, hint in ipairs(hints) do
    crt.text(x, bottom - (#hints - i + 1) * 10 + 3, hint, 0.6, 0.6, 0.6, 1)
  end
end

local function draw_full_map(dt)
  local left_edge, right_edge = crt.left, crt.right
  crt.fill(left_edge, 0, right_edge - left_edge, 240, 0.02, 0.02, 0.03, 0.97)

  local legend_w = 100
  local legend_x = right_edge - legend_w - 6
  local area_l, area_t = left_edge + 6, 16
  local area_w, area_h = legend_x - 8 - area_l, 240 - 6 - area_t
  crt.text_centre(area_l + area_w / 2, 5, "FLOOR " .. floor, 0.95, 0.85, 0.5, 1)
  draw_legend(legend_x, 16, 236)

  if blank or not bounds then
    local message = blank and "NO MAP OF THIS FLOOR" or "READING THE FLOOR"
    crt.text_centre(area_l + area_w / 2, 116, message, 0.8, 0.75, 0.6, 1)
    return
  end

  local cells_w, cells_h = bounds[2] - bounds[1] + 1, bounds[4] - bounds[3] + 1
  local base = math.max(1, math.floor(math.min(area_w / cells_w, area_h / cells_h)))
  local s = base * zoom
  local px, pz, yaw = player_now()

  local cx, cz
  if zoom == 1 then
    cx, cz = (bounds[1] + bounds[2] + 1) / 2, (bounds[3] + bounds[4] + 1) / 2
  else
    if not centre_x then centre_x, centre_z = px, pz end
    if config.pause then
      local speed = 40 / zoom * dt
      if kf.action_down("forward") then centre_z = centre_z + speed end
      if kf.action_down("backward") then centre_z = centre_z - speed end
      if kf.action_down("strafe_left") or kf.action_down("turn_left") then centre_x = centre_x - speed end
      if kf.action_down("strafe_right") or kf.action_down("turn_right") then centre_x = centre_x + speed end
    else
      centre_x, centre_z = px, pz
    end
    centre_x = clamp(centre_x, bounds[1], bounds[2] + 1)
    centre_z = clamp(centre_z, bounds[3], bounds[4] + 1)
    -- Whole dots, so the cache holds while nothing moves.
    cx = math.floor(centre_x * s + 0.5) / s
    cz = math.floor(centre_z * s + 0.5) / s
  end

  -- The region: as big as the floor at this scale, no bigger than the area.
  local w = math.min(area_w, cells_w * s)
  local h = math.min(area_h, cells_h * s)
  local left = math.floor(area_l + (area_w - w) / 2)
  local top = math.floor(area_t + (area_h - h) / 2)

  local key = table.concat({version, s, cx, cz, left, top, w, h}, ":")
  if cache.key ~= key then
    cache.key, cache.runs = key, raster(left, top, w, h, s, cx, cz)
  end
  draw_runs(cache.runs)
  draw_marks(left, top, w, h, s, cx, cz)
  local x = left + w / 2 + (px - cx) * s
  local y = top + h / 2 - (pz - cz) * s
  if x >= left and x < left + w and y >= top and y < top + h then
    draw_player(x, y, yaw, clamp(s * 1.2, 2.2, 5))
  end
end

function on_draw()
  local now = mod.time()
  local dt = last_frame and math.min(now - last_frame, 0.1) or 0
  last_frame = now

  if kf.context() ~= "gameplay" or floor == 0 or not pose then
    if full_open then close_full() end
    return
  end
  if kf.action_pressed("full_map") or toggle_asked then
    toggle_asked = false
    if full_open then
      close_full()
    else
      full_open, zoom, centre_x = true, 1, nil
    end
  elseif full_open and kf.action_pressed("back") then
    close_full()
  end
  if full_open and (kf.action_pressed("confirm") or zoom_asked) then
    zoom_asked = false
    zoom = zoom % 3 + 1
    centre_x = nil
  end
  -- The game does not update while paused, so the pause is set, and lifted, here.
  kf.game.paused = full_open and config.pause

  crt.begin(config.crt)
  ui.layer("background")
  if full_open then
    draw_full_map(dt)
  elseif config.minimap then
    draw_minimap()
  end
end

function on_unload()
  kf.game.paused = false
end
