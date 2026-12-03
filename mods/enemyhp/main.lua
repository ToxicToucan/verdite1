-- Enemy HP Bars: a bar over each monster hit in the last few seconds, built
-- from world shapes so it goes through the game's CRT shader and walls hide
-- it, with its HP in segment digits above it. The damage of each blow rises
-- from the monster in the 240p font. Read-only: it changes nothing in the game.

local crt = require("crt")

-- slot -> {kind, max, until_time, lift}: a monster that was hit.
local shown = {}
local hits = {}      -- {amount, at, x, y, z}: damage numbers in the air
local kind_hp = {}   -- kind -> the HP its definition wakes it with
local kinds_stale = true

-- Which way the screen's right is along the camera's side vector: worked out
-- in on_draw, where the camera can be asked, and used in on_update.
local side = 1

local function refresh_kinds()
  kind_hp = {}
  local ok, kinds = pcall(kf.actors.kinds)
  if not ok then return end
  for _, kind in ipairs(kinds) do kind_hp[kind.kind] = kind.hp end
  kinds_stale = false
end

-- The player's eye height above the floor at an actor's cell: the yardstick
-- for how far above a monster's feet its bar goes.
local function eye_height(actor)
  local ok, standing = pcall(kf.world.standing_y, actor.cell_x, actor.cell_z)
  if ok then
    local height = actor.y - standing   -- y grows downward
    if height > 200 and height < 4000 then return height end
  end
  return 1000
end

local function camera_axes()
  local angle = kf.player.yaw * 2 * math.pi / 4096
  local fx, fz = -math.sin(angle), math.cos(angle)
  return fx, fz, fz * side, -fx * side
end

function on_map_load()
  shown, hits, kinds_stale = {}, {}, true
end

function on_damage(e)
  if e.target ~= "actor" then return end
  if kinds_stale then refresh_kinds() end
  local entry = shown[e.actor]
  if not entry or entry.kind ~= e.kind then
    entry = {kind = e.kind, max = 0}
    shown[e.actor] = entry
  end
  entry.until_time = mod.time() + config.seconds
  local ok, actor = pcall(kf.actors.get, e.actor)
  if ok and actor then
    entry.lift = eye_height(actor)
    -- The event comes before the blow lands, so actor.hp is still the HP before it.
    entry.max = math.max(entry.max, actor.hp, kind_hp[actor.kind] or 0)
    hits[#hits + 1] = {amount = e.amount, at = mod.time(),
                       x = actor.x, y = actor.y - entry.lift * 0.9, z = actor.z}
  end
end

-- Segment digits in the world ----------------------------------------------

-- Segments in a digit's own box, 0..1 across and 0..1 up.
local SEGMENT = {
  a = {0, 1, 1, 1}, b = {1, 1, 1, 0.5}, c = {1, 0.5, 1, 0}, d = {0, 0, 1, 0},
  e = {0, 0, 0, 0.5}, f = {0, 0.5, 0, 1}, g = {0, 0.5, 1, 0.5}, ["/"] = {0, 0, 1, 1},
}
local DIGIT = {
  ["0"] = "abcdef", ["1"] = "bc", ["2"] = "abged", ["3"] = "abgcd", ["4"] = "fgbc",
  ["5"] = "afgcd", ["6"] = "afgedc", ["7"] = "abc", ["8"] = "abcdefg", ["9"] = "abcdfg", ["/"] = "/",
}

-- Text centred on (x, z), its foot at height y, across the side vector (rx, rz).
local function world_digits(text, x, y, z, rx, rz, height, r, g, b)
  local width = height * 0.5
  local advance = height * 0.8
  local start = -((#text - 1) * advance + width) / 2
  local thickness = math.max(8, height * 0.13)
  for i = 1, #text do
    local segments = DIGIT[text:sub(i, i)]
    if segments then
      local u = start + (i - 1) * advance
      for s = 1, #segments do
        local seg = SEGMENT[segments:sub(s, s)]
        local u0, u1 = u + seg[1] * width, u + seg[3] * width
        kf.scene.line(math.floor(x + rx * u0), math.floor(y - seg[2] * height), math.floor(z + rz * u0),
                      math.floor(x + rx * u1), math.floor(y - seg[4] * height), math.floor(z + rz * u1),
                      r, g, b, 1, thickness)
      end
    end
  end
end

-- The bar: a dark back, the HP in front of it a little nearer the camera.
local function world_bar(entry, actor)
  local fx, fz, rx, rz = camera_axes()
  local half = 330 * config.bar_size
  local thick = 55 * config.bar_size
  -- drop: how far on_draw found the bar must come down to stay under the game's gauges.
  local y = math.floor(actor.y - entry.lift * config.height + (entry.drop or 0))
  local x, z = actor.x - fx * 30, actor.z - fz * 30

  kf.scene.line(math.floor(x - rx * (half + 18)), y, math.floor(z - rz * (half + 18)),
                math.floor(x + rx * (half + 18)), y, math.floor(z + rz * (half + 18)),
                0.07, 0.04, 0.04, 1, thick + 36)

  local fraction = math.max(0, math.min(1, actor.hp / entry.max))
  if fraction > 0 then
    -- Green when full, through yellow, to red when nearly dead.
    local r = fraction < 0.5 and 0.9 or 0.9 * (1 - fraction) * 2
    local g = fraction > 0.5 and 0.8 or 0.8 * fraction * 2
    local nx, nz = x - fx * 30, z - fz * 30
    local right = -half + 2 * half * fraction
    kf.scene.line(math.floor(nx - rx * half), y, math.floor(nz - rz * half),
                  math.floor(nx + rx * right), y, math.floor(nz + rz * right),
                  r, g, 0.15, 1, thick)
  end

  if config.hp_text then
    -- Digits grow with distance, so a far monster's stay big enough to read at 240 lines.
    local p = kf.player
    local distance = math.sqrt((actor.x - p.x) ^ 2 + (actor.z - p.z) ^ 2)
    local grow = math.max(1, math.min(3, distance / 2600))
    world_digits(actor.hp .. "/" .. entry.max, x - fx * 30, y - thick / 2 - 55 * config.bar_size * grow, z - fz * 30,
                 rx, rz, 130 * config.bar_size * grow, 0.95, 0.92, 0.85)
  end
end

function on_update()
  if kf.context() == "opening" then
    shown, hits = {}, {}
    return
  end
  local now = mod.time()
  for slot, entry in pairs(shown) do
    local ok, actor = pcall(kf.actors.get, slot)
    if not ok or not actor or actor.kind ~= entry.kind or now > entry.until_time then
      shown[slot] = nil
    elseif actor.action ~= "dying" and kf.context() == "gameplay" then
      entry.max = math.max(entry.max, actor.hp)
      entry.pos = {actor.x, actor.y, actor.z}
      if entry.max > 0 then world_bar(entry, actor) end
    end
  end
end

-- Damage numbers, in the 240p font ------------------------------------------

local function learn_side()
  local ok, fx, fz, rx, rz = pcall(camera_axes)
  if not ok then return end
  local p = kf.player
  local ax = ui.world_to_screen(p.x + fx * 3000, p.y, p.z + fz * 3000)
  local bx = ui.world_to_screen(p.x + fx * 3000 + rx * 600, p.y, p.z + fz * 3000 + rz * 600)
  if ax and bx and math.abs(bx - ax) > 1 then
    if bx < ax then side = -side end
  end
end

-- The game draws its HP, MP, POWER and MAGIC gauges down to about line 48, and
-- world shapes draw over them; a bar whose top (with its digits) would reach
-- above this line is brought down.
local CLEAR_LINE = 66

local function keep_under_gauges()
  for _, entry in pairs(shown) do
    entry.drop = 0
    if entry.pos and entry.lift then
      local x, y, z = entry.pos[1], entry.pos[2], entry.pos[3]
      local rise = entry.lift * config.height
      local _, foot = ui.world_to_screen(x, y, z)
      local _, top = ui.world_to_screen(x, y - rise, z)
      if foot and top then
        local _, foot_line = crt.to_dots(0, foot)
        local _, top_line = crt.to_dots(0, top)
        if top_line < CLEAR_LINE and foot_line > top_line then
          entry.drop = rise * math.min(0.9, (CLEAR_LINE - top_line) / (foot_line - top_line))
        end
      end
    end
  end
end

function on_draw()
  if kf.context() ~= "gameplay" then return end
  crt.begin(config.crt)
  learn_side()
  keep_under_gauges()
  if not config.numbers or #hits == 0 then return end
  local now = mod.time()
  local kept = {}
  for _, hit in ipairs(hits) do
    local age = now - hit.at
    if age < 1.2 then
      kept[#kept + 1] = hit
      local sx, sy = ui.world_to_screen(hit.x, hit.y, hit.z)
      if sx then
        local dx, dy = crt.to_dots(sx, sy)
        -- A blow that did nothing is grey: the weapon does not work on this monster.
        local r, g, b = 1, 0.85, 0.2
        if hit.amount == 0 then r, g, b = 0.7, 0.7, 0.7 end
        local fade = math.min(1, (1.2 - age) * 2.5)
        crt.text_centre(dx, math.max(CLEAR_LINE - 8, math.floor(dy - 10 - age * 14)), tostring(hit.amount), r, g, b, fade)
      end
    end
  end
  hits = kept
end
