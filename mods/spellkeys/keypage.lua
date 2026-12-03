-- The key page (keys.rml): a text field per key, for API 2.0, where F1 no longer draws a mod's
-- own settings. The menu's EDIT KEYS switch (config.edit_keys) opens it; Close or the switch
-- shuts it. Keys are SDL key names, saved in the mod's config by the mod's set().
--
-- keypage.setup{title, help, rows = {{id, label, default}}, get(id), set(id, name), key_ok(name)}
-- then keypage.load() in on_load, keypage.draw() in on_draw, keypage.action(e) in on_ui_action
-- and keypage.unload() in on_unload.

local keypage = {}

local spec
local page = nil
local open = false
local errors = {}   -- id -> the rejected name, shown under its field

local function escaped(text)
  return (tostring(text):gsub("[&<>\"]", {["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;"}))
end

local function error_text(id)
  local bad = errors[id]
  return bad and ("Not a key name: " .. bad) or ""
end

-- The fields, written once when the page opens so typing is not reset.
local function rows_rml()
  local parts = {}
  for _, row in ipairs(spec.rows) do
    parts[#parts + 1] = string.format(
      '<div class="row"><span class="label">%s</span>'
      .. '<input type="text" id="field-%s" value="%s" data-enter="save"/></div>'
      .. '<p class="error" id="error-%s">%s</p>',
      escaped(row.label), row.id, escaped(spec.get(row.id) or ""), row.id, escaped(error_text(row.id)))
  end
  return table.concat(parts)
end

local function show_errors()
  for _, row in ipairs(spec.rows) do
    ui.set_text(page, "error-" .. row.id, error_text(row.id))
  end
end

-- ui.set_rml and ui.set_text skip a write that matches the last one, so after the rows are
-- written each field and error line is set again: set_field always writes, and show_errors
-- brings the error lines' cache in line with what is on screen.
local function fill()
  ui.set_text(page, "title", spec.title)
  ui.set_text(page, "help", spec.help)
  ui.set_rml(page, "rows", rows_rml())
  for _, row in ipairs(spec.rows) do
    ui.set_field(page, "field-" .. row.id, spec.get(row.id) or "")
  end
  show_errors()
  ui.set_text(page, "status", "")
end

-- Takes every field: a good name (or empty, for none) is kept, a bad one is shown and not kept.
local function save_fields()
  local kept = 0
  for _, row in ipairs(spec.rows) do
    local name = (ui.field(page, "field-" .. row.id) or ""):match("^%s*(.-)%s*$")
    if name == "" or spec.key_ok(name) then
      errors[row.id] = nil
      if name ~= spec.get(row.id) then
        spec.set(row.id, name)
        kept = kept + 1
      end
    else
      errors[row.id] = name
    end
  end
  mod.save_config()
  show_errors()
  ui.set_text(page, "status", kept > 0 and "Saved." or (next(errors) and "" or "No changes."))
end

-- While open the game is paused (as 1.x's F1 settings were) and the mod has the mouse.
local function set_open(want)
  if want == open or not page then return end
  open = want
  kf.game.mouse = open
  kf.game.paused = open
  if open then
    errors = {}
    fill()
    ui.show(page)
  else
    ui.hide(page)
  end
end

function keypage.setup(s) spec = s end

function keypage.load()
  page = ui.load("keys.rml")
  if not page then mod.log("keys.rml did not load; EDIT KEYS does nothing (kf.log says why)") end
  -- Never open at start: the switch is a button, not a setting to keep.
  config.edit_keys = false
  open = false
end

-- True while the page is open: the mod's hotkeys should wait.
function keypage.draw()
  set_open(config.edit_keys == true)
  return open
end

-- True when the press was the page's.
function keypage.action(e)
  if not page or e.document ~= page then return false end
  if e.name == "save" then
    save_fields()
  elseif e.name == "defaults" then
    for _, row in ipairs(spec.rows) do spec.set(row.id, row.default) end
    errors = {}
    mod.save_config()
    fill()
    ui.set_text(page, "status", "Back to the default keys.")
  elseif e.name == "close" then
    config.edit_keys = false
    mod.save_config()
    set_open(false)
  else
    return false
  end
  return true
end

function keypage.unload()
  if open then
    kf.game.mouse = false
    kf.game.paused = false
  end
  open = false
end

return keypage
