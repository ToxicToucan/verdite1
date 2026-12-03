-- Sprint: the game's "run" action (Shift, left stick click, touch Run button)
-- raises the walking speed limit while it is held, or toggles it.
-- With STAMINA on, sprinting drains either the game's power gauge (the attack
-- charge bar) or a bar of the mod's own.
-- Settings are in the title's MODS page, the pause menu and F1 > Mods.

local crt = require("crt")

local toggled = false

-- Run dry, the player is winded and cannot sprint again until this much is back.
local WINDED_UNTIL = 0.3

-- The game's power gauge (player_core.cpp): full at 5000. It refills by itself
-- at a rate set by the power stat and the weapon, once weapon_charge_delay has
-- counted down, and only with a weapon in hand. A swing spends all of it.
local CHARGE_FULL = 5000
local CHARGE_DELAY = 10      -- the pause the game itself takes after a swing
local NO_WEAPON = 0xff
local SWING_INACTIVE = -1
local ps = kf.raw.player_state

-- The mod's own bar: 1 is full.
local stamina, winded = 1, false
local last_update = nil

-- Moving is a change of position, so the stick and the keys both count.
local last_x, last_z = nil, nil
local function moved()
  local x, z = kf.player.x, kf.player.z
  local changed = last_x ~= nil and (x ~= last_x or z ~= last_z)
  last_x, last_z = x, z
  return changed
end

local function wants_sprint(moving)
  if config.mode == "toggle" then
    if kf.action_pressed("run") then toggled = not toggled end
    -- Standing still drops the toggle, so the next walk starts at a walk.
    if toggled and not moving then toggled = false end
    return toggled
  end
  toggled = false
  return kf.action_down("run")
end

-- The power gauge only refills with a weapon, so bare hands use the own bar.
local function uses_power()
  return config.drain == "power" and ps.equipped_weapon_id ~= NO_WEAPON
end

-- Sprinting spends the power gauge and holds off its refill; the game refills
-- it as usual once the player stops. Returns whether sprinting may go on.
local function power_stamina(sprinting, moving, elapsed)
  local charge = ps.attack_charge_state.current
  -- Mid-swing the game owns the gauge: leave it alone.
  if ps.weapon_attack_phase ~= SWING_INACTIVE then
    return sprinting and not winded
  end
  if winded and charge >= CHARGE_FULL * WINDED_UNTIL then winded = false end
  if not sprinting or winded then return false end
  if moving then
    charge = math.max(0, charge - CHARGE_FULL * elapsed / config.stamina_seconds)
    ps.attack_charge_state.current = math.floor(charge)
    if ps.weapon_charge_delay < CHARGE_DELAY then ps.weapon_charge_delay = CHARGE_DELAY end
    if charge <= 0 then
      winded = true
      return false
    end
  end
  return true
end

local function bar_stamina(sprinting, moving, elapsed)
  if sprinting and winded then return false end
  if sprinting and moving then
    stamina = math.max(0, stamina - elapsed / config.stamina_seconds)
    if stamina <= 0 then
      winded = true
      return false
    end
  elseif not sprinting then
    stamina = math.min(1, stamina + elapsed / config.recover_seconds)
    if stamina >= WINDED_UNTIL then winded = false end
  end
  return sprinting
end

local was_power = nil
function on_update()
  local now = mod.time()
  local elapsed = last_update and math.min(now - last_update, 0.25) or 0
  last_update = now

  if kf.context() ~= "gameplay" then
    kf.play.top_speed = 1
    last_x, last_z = nil, nil
    return
  end

  local moving = moved()
  local sprinting = wants_sprint(moving)

  if config.stamina then
    local power = uses_power()
    -- Switching source (a weapon put away or drawn) starts the other one fresh.
    if power ~= was_power then winded, was_power = false, power end
    if power then
      stamina = 1
      sprinting = power_stamina(sprinting, moving, elapsed)
    else
      sprinting = bar_stamina(sprinting, moving, elapsed)
    end
    if not sprinting then toggled = false end
  else
    stamina, winded, was_power = 1, false, nil
  end

  -- top_speed has no effect while the player is slowed; the game sees to that.
  kf.play.top_speed = sprinting and config.speed or 1
end

-- The own bar: shown while it is not full, low on the picture's centre.
-- With the power gauge, the game's own gauge shows it.
function on_draw()
  if not config.stamina or stamina >= 1 or kf.context() ~= "gameplay" then return end
  -- 64 dots by 3 on the 240-line grid, low in the middle.
  crt.begin(config.crt)
  ui.layer("background")
  local left, top, bar_w = 128, 212, 64
  crt.fill(left - 1, top - 1, bar_w + 2, 5, 0, 0, 0, 0.8)
  local filled = math.floor(bar_w * stamina + 0.5)
  if filled > 0 then
    if winded then
      crt.rect(left, top, filled, 3, 0.85, 0.3, 0.2, 1)
    else
      crt.rect(left, top, filled, 3, 0.95, 0.85, 0.35, 1)
    end
  end
  -- The mark a winded player must refill past before sprinting again.
  if winded then
    crt.rect(left + math.floor(bar_w * WINDED_UNTIL), top - 1, 1, 5, 1, 1, 1, 0.9)
  end
end

function on_unload()
  kf.play.top_speed = 1
end
