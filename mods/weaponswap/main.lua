-- Weapon Swap: one key flips between the weapon in hand and the one held
-- before it ("last"), or steps through every weapon carried ("cycle").
-- The weapon held before is kept with each save, in save.previous.

local crt = require("crt")
local keypage = require("keypage")   -- the key page (keys.rml), opened by EDIT KEYS

if type(config.key) ~= "string" then config.key = "R" end

-- kf.key_down raises on a name SDL does not know; pcall tells the two apart.
local valid = {}
local function key_ok(name)
  if type(name) ~= "string" or name == "" then return false end
  if valid[name] == nil then valid[name] = pcall(kf.key_down, name) end
  return valid[name]
end

local toast, toast_until = nil, 0
local function say(text)
  toast, toast_until = text, mod.time() + 1.5
end

local function carried(item)
  return item ~= nil and kf.items.slot(item) == "weapon" and kf.items.count(item) > 0
end

-- The carried weapon after `current` in id order, wrapping; nil when there is no other.
local function next_weapon(current)
  local start = current or -1
  for step = 1, 80 do
    local item = (start + step) % 80
    if item ~= current and carried(item) then return item end
  end
  return nil
end

-- The weapon in hand as last seen, to notice a change made here or in the menu.
local seen, seen_known = nil, false

local function track()
  local current = kf.equipped("weapon")
  if seen_known and current ~= seen and seen ~= nil then
    save.previous = seen
  end
  seen, seen_known = current, true
end

local function swap()
  local current = kf.equipped("weapon")
  local target
  if config.mode ~= "cycle" and save.previous ~= current and carried(save.previous) then
    target = save.previous
  else
    target = next_weapon(current)
  end
  if not target then
    say("No other weapon")
    return
  end
  local ok, err = pcall(kf.equip, "weapon", target)
  if ok then
    say(kf.items.name(target) or ("Weapon " .. target))
  else
    mod.log("equip failed: " .. tostring(err))
  end
end

-- The key is seen in on_draw (every frame) and acted on in the next on_update.
local pending, pending_at = false, 0
local function queue()
  pending, pending_at = true, mod.time()
end

-- Other mods may swap too: mods.get("weaponswap").swap().
function exports.swap() queue() end

function on_load_game() seen_known = false end

function on_update()
  local context = kf.context()
  if context == "opening" then
    seen_known, pending = false, false
    return
  end
  track()
  if pending then
    pending = false
    if context == "gameplay" and mod.time() - pending_at <= 0.5 then swap() end
  end
end

local held = false
function on_draw()
  if keypage.draw() then return end   -- page open: no hotkeys, no toast
  local playing = kf.context() == "gameplay"
  if key_ok(config.key) then
    local down = kf.key_down(config.key)
    if down and not held and playing then queue() end
    held = down
  end

  if playing and config.toast and toast and mod.time() < toast_until then
    -- On the 240-line grid, below the spell hotkeys' line.
    crt.begin(config.crt)
    ui.layer("background")
    local width = crt.text_width(toast)
    crt.fill(160 - width / 2 - 3, 189, width + 6, 11, 0, 0, 0, 0.6)
    crt.text_centre(160, 191, toast, 1, 0.9, 0.7, 1)
  end
end

keypage.setup{
  title = "Weapon Swap: key",
  help = "Key name as SDL spells it: R, X, F5, Left Ctrl. Empty for none. Enter or Save keeps it. Close this before turning on Classic mode.",
  rows = {{id = "key", label = "Swap key", default = "R"}},
  get = function() return config.key end,
  set = function(_, name)
    config.key = name
    held = false
  end,
  key_ok = key_ok,
}

function on_load() keypage.load() end
function on_ui_action(e) keypage.action(e) end
function on_unload() keypage.unload() end
