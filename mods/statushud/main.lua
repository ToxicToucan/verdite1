-- Status HUD: the player's ailments with the time each has left, and a
-- warning when HP is low, drawn on the 240-line grid with a CRT look.
-- Read-only: it changes nothing in the game.

local crt = require("crt")

local STATUS = {
  {bit = 4, field = "poison_timer", name = "POISON", r = 0.55, g = 0.9, b = 0.3},
  {bit = 1, field = "curse_timer", name = "CURSE", r = 0.75, g = 0.45, b = 0.95},
  {bit = 2, field = "darkness_timer", name = "DARK", r = 0.6, g = 0.65, b = 0.8},
  {bit = 8, field = "slowed_timer", name = "SLOW", r = 0.4, g = 0.75, b = 1},
}

-- What the last update saw, for on_draw.
local seen = nil

-- The game's timers count in its own units. How many go by in a second is
-- measured from a timer as it runs down, so the HUD can show seconds whatever
-- the update rate or game speed. Until one has been measured, no time is shown.
local rate = nil     -- timer units per second
local sample = {}    -- field -> {at, value}: where a measurement started

local function measure(field, value, now)
  local start = sample[field]
  if not start or value > start.value or now - start.at > 3 then
    sample[field] = {at = now, value = value}
  elseif now - start.at >= 1 then
    if start.value > value then
      local measured = (start.value - value) / (now - start.at)
      rate = rate and (rate * 0.5 + measured * 0.5) or measured
    end
    sample[field] = {at = now, value = value}
  end
end

function on_update()
  local context = kf.context()
  if context ~= "gameplay" then
    -- Menus and cutscenes stop the timers: a measurement across one would be wrong.
    sample = {}
    if context == "opening" then seen = nil end
    return
  end
  local player = kf.player
  local now = mod.time()
  local state = {hp = player.hp, max_hp = player.max_hp, flags = player.status_flags}
  for _, status in ipairs(STATUS) do
    local value = player[status.field]
    state[status.field] = value
    if value > 0 then measure(status.field, value, now) else sample[status.field] = nil end
  end
  seen = state
end

local function time_left(value)
  if not rate or rate <= 0 or value <= 0 then return nil end
  local seconds = math.ceil(value / rate)
  if seconds >= 60 then
    return string.format("%d:%02d", seconds // 60, seconds % 60)
  end
  return tostring(seconds)
end

-- Rows of 11 dots, below the game's HP and MP bars.
local function draw_statuses()
  local line = 0
  for _, status in ipairs(STATUS) do
    local value = seen[status.field]
    if seen.flags & status.bit ~= 0 or value > 0 then
      local left = time_left(value)
      local label = left and (status.name .. " " .. left) or status.name
      local width = 8 + crt.text_width(label)
      local x = config.side == "right" and (312 - width) or 8
      local y = 56 + line * 11
      crt.fill(x - 2, y - 2, width + 4, 11, 0, 0, 0, 0.6)
      crt.rect(x, y + 1, 5, 5, status.r, status.g, status.b, 1)
      crt.text(x + 8, y, label, status.r, status.g, status.b, 1)
      line = line + 1
    end
  end
end

local function draw_low_hp()
  if config.low_hp <= 0 or seen.max_hp <= 0 or seen.hp <= 0 then return end
  if seen.hp / seen.max_hp * 100 > config.low_hp then return end
  local pulse = 0.5 + 0.5 * math.sin(mod.time() * 5)

  if config.flash then
    -- A red frame, 3 dots wide, around the whole picture, beating.
    local alpha = 0.15 + 0.35 * pulse
    local left, right = crt.left, crt.right
    crt.rect(left, 0, right - left, 3, 0.9, 0.05, 0.05, alpha)
    crt.rect(left, 237, right - left, 3, 0.9, 0.05, 0.05, alpha)
    crt.rect(left, 3, 3, 234, 0.9, 0.05, 0.05, alpha)
    crt.rect(right - 3, 3, 3, 234, 0.9, 0.05, 0.05, alpha)
  end

  local label = "LOW HP " .. seen.hp .. "/" .. seen.max_hp
  local width = crt.text_width(label)
  crt.fill(160 - width / 2 - 3, 54, width + 6, 11, 0, 0, 0, 0.6)
  crt.text_centre(160, 56, label, 1, 0.25, 0.2, 0.6 + 0.4 * pulse)
end

function on_draw()
  if not seen or kf.context() ~= "gameplay" then return end
  crt.begin(config.crt)
  ui.layer("background")
  draw_statuses()
  draw_low_hp()
end
