-- Gear Check: the model. Pure arithmetic, no game calls, so it can be tested
-- outside the game. main.lua feeds it numbers.
--
-- Everything here follows the Legendary Mir guide
-- (legendarymir.uk/guide/combat.html and character.html):
--
--   * A weapon blow rolls your DC range and the target's AC comes off it.
--   * A spell rolls its power plus MC (wizard) or SC (taoist); the target's MR
--     comes off instead, and spells never roll accuracy.
--   * A blow lands when a roll of 0 .. agility-1 is no higher than your
--     accuracy: hit chance = (accuracy + 1) / target agility, capped at 1.
--   * Luck pulls each damage roll towards the top of your range.
--   * Against a monster a critical does double damage plus Critical Damage.
--   * A swing waits 1.4 s; each point of attack speed takes 47 ms off, down
--     to 0.8 s. Spells have their own 2 s gap, so speed is a melee stat.
--   * AC/MR take damage off blows/spells; agility makes you harder to hit.
--
-- What the guide does not say, and is a judgement here (README lists them):
-- how far luck pulls (taken as: luck 10 always rolls the top), what unit an
-- item's Critical Damage is in (taken as tenths of a percent, as a hermit
-- point is), the attack/defence balance per class, and how the defence
-- stats weigh against each other.

local ADDON, SHARED = ...

local M = {}

M.WARRIOR, M.WIZARD, M.TAOIST, M.ASSASSIN = 0, 1, 2, 3

-- How much of a class's strength is attack and how much staying alive.
-- Wizards are glass cannons; warriors stand in the thick of it.
M.balance = {
  [0] = {attack = 0.60, defence = 0.40},   -- warrior
  [1] = {attack = 0.80, defence = 0.20},   -- wizard
  [2] = {attack = 0.65, defence = 0.35},   -- taoist
  [3] = {attack = 0.75, defence = 0.25},   -- assassin
}

local function n(v) return tonumber(v) or 0 end

-- The average of a range once luck has pulled it up.
local function lucky_mean(low, high, luck)
  low, high = n(low), n(high)
  if high < low then high = low end
  local pull = math.max(0, math.min(10, n(luck))) / 10
  return low + (high - low) * (0.5 + 0.5 * pull)
end

local function crit_factor(s)
  local chance = math.max(0, math.min(1, n(s.critical_chance) / 100))
  local extra = n(s.critical_tenths) / 1000          -- tenths of a percent
  return 1 + chance * (1 + extra)
end

local function physical(s, foe)
  local per_hit = lucky_mean(s.min_dc, s.max_dc, s.luck) - (n(foe.min_ac) + n(foe.max_ac)) / 2
  per_hit = math.max(1, per_hit) * (1 + n(s.dc_percent) / 100)
  local agility = math.max(1, n(foe.agility))
  local hit = math.min(1, (n(s.accuracy) + 1) / agility)
  local wait = math.max(0.8, 1.4 - 0.047 * n(s.attack_speed))
  return per_hit * hit * (1.4 / wait) * crit_factor(s)
end

local function spell(s, foe, which)
  local per_cast = lucky_mean(s["min_" .. which], s["max_" .. which], s.luck)
                   - (n(foe.min_mr) + n(foe.max_mr)) / 2
  return math.max(1, per_cast) * (1 + n(s[which .. "_percent"]) / 100) * crit_factor(s)
end

-- How hard this character hits, in arbitrary units: only ratios matter.
function M.attack(class, s, foe)
  if class == M.WIZARD then return spell(s, foe, "mc") end
  if class == M.TAOIST then return 0.8 * spell(s, foe, "sc") + 0.2 * physical(s, foe) end
  return physical(s, foe)                         -- warrior, assassin
end

-- How hard this character is to kill, in arbitrary units.
function M.defence(class, s)
  local ac = (n(s.min_ac) + n(s.max_ac)) / 2
  local mr = (n(s.min_mr) + n(s.max_mr)) / 2
  local d = ac + mr + n(s.agility) * 0.5 + n(s.max_health) / 10
  if class == M.WIZARD or class == M.TAOIST then
    d = d + n(s.max_mana) / 20                    -- a caster with no mana is a target
  end
  return math.max(1, d)
end

-- The stats a character would have after taking `off` off and putting `on`
-- on. `base` is the character's totals in item-stat keys; `off`/`on` are
-- {stat = value} bags as tooltip.item_stats gives them (either may be nil).
local kKeys = {
  "min_dc", "max_dc", "min_mc", "max_mc", "min_sc", "max_sc",
  "min_ac", "max_ac", "min_mr", "max_mr",
  "accuracy", "agility", "luck", "attack_speed", "critical_chance",
  "max_health", "max_mana", "dc_percent", "mc_percent", "sc_percent",
}
function M.swap(base, off, on)
  local out = {}
  for _, k in ipairs(kKeys) do
    out[k] = n(base[k]) - n(off and off[k]) + n(on and on[k])
  end
  out.critical_tenths = n(base.critical_tenths)
                        - n(off and off.critical_damage) + n(on and on.critical_damage)
  return out
end

-- The verdict for wearing `on` in place of `off`:
--   total, attack, defence  as fractions (+0.06 is 6% better)
function M.compare(class, base, off, on, foe)
  local before = M.swap(base, nil, nil)
  local after = M.swap(base, off, on)
  local a0, a1 = M.attack(class, before, foe), M.attack(class, after, foe)
  local d0, d1 = M.defence(class, before), M.defence(class, after)
  local da, dd = a1 / a0 - 1, d1 / d0 - 1
  local b = M.balance[class] or M.balance[0]
  return b.attack * da + b.defence * dd, da, dd
end

SHARED.model = M
return M
