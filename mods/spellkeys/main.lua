-- Spell Hotkeys: select a learned spell with a key instead of the spell menu.
-- Keys are SDL key names in config.keys, typed on the key page (keys.rml) that the
-- mod's EDIT KEYS switch opens.

local crt = require("crt")
local keypage = require("keypage")

-- The spell menu's five spells, in its order (the game's ids 4 to 8).
local FIRST, COUNT = 4, 5
local NAMES = {
  [4] = "Lightning Bolt", [5] = "Fire Ball", [6] = "Fire Wall",
  [7] = "Wind Cutter", [8] = "Light Needle",
}

local ROWS = {
  {action = "spell1", label = NAMES[4], default = "1"},
  {action = "spell2", label = NAMES[5], default = "2"},
  {action = "spell3", label = NAMES[6], default = "3"},
  {action = "spell4", label = NAMES[7], default = "4"},
  {action = "spell5", label = NAMES[8], default = "5"},
  {action = "next", label = "Next learned spell", default = "Z"},
}

config.keys = config.keys or {}
for _, row in ipairs(ROWS) do
  if type(config.keys[row.action]) ~= "string" then
    config.keys[row.action] = row.default
  end
end

-- kf.key_down raises on a name SDL does not know; pcall tells the two apart.
local valid = {}
local function key_ok(name)
  if type(name) ~= "string" or name == "" then return false end
  if valid[name] == nil then valid[name] = pcall(kf.key_down, name) end
  return valid[name]
end

-- True on the frame a key goes down. Call once a frame for each key.
local held = {}
local function tapped(action)
  local name = config.keys[action]
  if not key_ok(name) then return false end
  local down = kf.key_down(name)
  local hit = down and not held[action]
  held[action] = down
  return hit
end

local toast, toast_until = nil, 0
local function say(text)
  toast, toast_until = text, mod.time() + 1.5
end

local function select_spell(spell)
  if not kf.magic.learned(spell) then
    say(NAMES[spell] .. " - not learned")
    return
  end
  local ok, err = pcall(kf.magic.select, spell)
  if ok then say(NAMES[spell]) else mod.log("select failed: " .. tostring(err)) end
end

local function next_spell()
  local current = kf.magic.selected()
  if not current or current < FIRST then current = FIRST - 1 end
  for step = 1, COUNT do
    local spell = FIRST + (current - FIRST + step) % COUNT
    if kf.magic.learned(spell) then
      select_spell(spell)
      return
    end
  end
  say("No spells learned")
end

-- A key is seen in on_draw (every frame) and acted on in the next on_update,
-- where game state may change.
local pending, pending_at = nil, 0
local function queue(what)
  pending, pending_at = what, mod.time()
end

-- Other mods may select too: mods.get("spellkeys").select(1) to (5), .next().
function exports.select(index)
  if type(index) == "number" and index >= 1 and index <= COUNT then
    queue(FIRST + math.floor(index) - 1)
  end
end
function exports.next() queue("next") end

function on_update()
  if not pending then return end
  local what = pending
  pending = nil
  if kf.context() ~= "gameplay" or mod.time() - pending_at > 0.5 then return end
  if what == "next" then next_spell() else select_spell(what) end
end

function on_draw()
  if keypage.draw() then return end   -- page open: no hotkeys, no toast
  local playing = kf.context() == "gameplay"
  for index = 1, COUNT do
    if tapped("spell" .. index) and playing then queue(FIRST + index - 1) end
  end
  if tapped("next") and playing then queue("next") end

  if playing and config.toast and toast and mod.time() < toast_until then
    -- On the 240-line grid, above the weapon swap's line.
    crt.begin(config.crt)
    ui.layer("background")
    local width = crt.text_width(toast)
    crt.fill(160 - width / 2 - 3, 177, width + 6, 11, 0, 0, 0, 0.6)
    crt.text_centre(160, 179, toast, 0.75, 0.85, 1, 1)
  end
end

local page_rows = {}
for _, row in ipairs(ROWS) do
  page_rows[#page_rows + 1] = {id = row.action, label = row.label, default = row.default}
end
keypage.setup{
  title = "Spell Hotkeys: keys",
  help = "Key names as SDL spells them: 1, Z, F5, Left Ctrl, Keypad 1. Empty for none. Enter or Save keeps them. Close this before turning on Classic mode.",
  rows = page_rows,
  get = function(id) return config.keys[id] end,
  set = function(id, name)
    config.keys[id] = name
    held[id] = nil
  end,
  key_ok = key_ok,
}

function on_load() keypage.load() end
function on_ui_action(e) keypage.action(e) end
function on_unload() keypage.unload() end
