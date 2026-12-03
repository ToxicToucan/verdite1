-- Fast Dialogue: after a page, the game sets the person's page_delay to 40 and
-- counts it down one step every 4 updates (about 11 seconds at 15 updates a
-- second). Until it reaches 0, talking to them again repeats the same page.
-- The page turns when the game's own countdown takes the delay from 1 to 0
-- (set straight to 0, it never turns), so this holds the delay to WAIT SECONDS,
-- and never below 1: at 0 seconds the next page is ready within 4 updates.
--
-- kf.raw names follow the decomp and may change in a later Verdite1 version;
-- if they do, the mod logs it once and does nothing, and the game plays as usual.

local STEPS_PER_SECOND = 15 / 4

local events = kf.raw.map_runtime_state.events
local broken = false

function on_update()
  if broken or kf.context() ~= "gameplay" then return end
  local limit = math.max(1, math.floor((config.wait or 0) * STEPS_PER_SECOND + 0.5))
  local ok, err = pcall(function()
    for slot = 0, #events - 1 do
      local dialogue = events[slot].dialogue
      if dialogue.page_delay > limit then dialogue.page_delay = limit end
    end
  end)
  if not ok then
    broken = true
    mod.log("cannot reach the dialogue state, so dialogue keeps its usual pace: " .. tostring(err))
  end
end
