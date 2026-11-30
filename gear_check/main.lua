-- Gear Check: the game side.
--
-- 1. Beside the tooltip of any wearable item that is not on you: better or
--    worse than what you wear in that slot, for your class, with the attack
--    and defence change and the plain stat differences.
-- 2. A green mark on every cell (bag, storage, anything that draws item
--    cells) holding an upgrade you could put on now.
-- 3. /gear lists the upgrades in your bag and in any storage you have opened
--    this session.
--
-- The foe the numbers are worked against is the monster you target (its AC,
-- MR and agility, from tlom.creature), or the last one you targeted, or a
-- plain one with the agility set on this addon's page.

local ADDON, SHARED = ...
local model = SHARED.model

local kBetter, kWorse = 0.005, -0.005     -- within half a percent is "the same"

local db = saved.open(ADDON)
local settings = db and db:get("settings", {}) or {}
if type(settings) ~= "table" then settings = {} end
if type(settings.marks) ~= "boolean" then settings.marks = true end
if type(settings.agility) ~= "number" then settings.agility = 20 end
if type(settings.ground) ~= "boolean" then settings.ground = true end
local function save() if db then db:set("settings", settings) end end

-- Only these slots are fighting gear. Farming, fishing and mining slots
-- are left to their own windows.
local kSlots = {}
for _, name in ipairs({"weapon", "armour", "helmet", "necklace", "bracelet_l", "bracelet_r",
                       "ring_l", "ring_r", "shoes", "shield", "belt"}) do
  if slot[name] then kSlots[#kSlots + 1] = slot[name] end
end

local kClassNames = {
  [model.WARRIOR] = "Warrior", [model.WIZARD] = "Wizard",
  [model.TAOIST] = "Taoist", [model.ASSASSIN] = "Assassin",
}

-- --- this frame's picture of the character --------------------------------

local ctx = nil              -- rebuilt each frame by the panel below
local cache = {}             -- item instance id -> verdict, while ctx.sig holds
local last_sig = nil
local last_foe = nil         -- the last monster targeted, kept after it dies
local seen_storage = {}      -- id -> row copy, from storage cells drawn this session

local function info_of(item)
  return item and item.item and tlom.item_info(item.item) or nil
end

local function stats_of(item, info)
  return item and tooltip.item_stats(item, info) or nil
end

-- The character's totals, in the keys an item's stats use.
local function base_stats(st, player, worn)
  local b = {
    min_dc = st.min_damage, max_dc = st.max_damage,
    min_mc = st.min_mc, max_mc = st.max_mc, min_sc = st.min_sc, max_sc = st.max_sc,
    min_ac = st.min_armour, max_ac = st.max_armour, min_mr = st.min_mr, max_mr = st.max_mr,
    accuracy = st.accuracy, agility = st.agility, luck = st.luck,
    attack_speed = st.attack_speed, critical_chance = st.critical_chance,
    critical_tenths = (st.critical_damage or 0) * 10 + (st.critical_damage_tenths or 0),
    max_health = st.max_health or (player and player.max_health),
    max_mana = st.max_mana or (player and player.max_mana),
  }
  -- Percentage bonuses are not in the totals: add up what is worn.
  b.dc_percent, b.mc_percent, b.sc_percent = 0, 0, 0
  for _, row in pairs(worn) do
    local s = stats_of(row)
    if s then
      b.dc_percent = b.dc_percent + (s.dc_percent or 0)
      b.mc_percent = b.mc_percent + (s.mc_percent or 0)
      b.sc_percent = b.sc_percent + (s.sc_percent or 0)
    end
  end
  return b
end

local function current_foe()
  local t = tlom.target()
  if t and t.kind == 2 and not t.dead then
    local c = tlom.creature(t.id)
    if c and c.found ~= false and c.agility then
      last_foe = {name = t.name, min_ac = c.min_ac, max_ac = c.max_ac,
                  min_mr = c.min_mr, max_mr = c.max_mr, agility = c.agility}
    end
  end
  return last_foe or {name = nil, agility = settings.agility}
end

local function build_ctx()
  local st, player = tlom.stats(), tlom.player()
  if st == nil or player == nil then return nil end
  local worn, carried = {}, {}
  local ids = {}
  for _, row in ipairs(tlom.items() or {}) do
    if row.equipped ~= nil and row.equipped ~= slot.none then
      worn[row.equipped] = row
      ids[#ids + 1] = tostring(row.id)
    else
      carried[#carried + 1] = row
    end
  end
  local foe = current_foe()
  local c = {class = st.class or 0, level = player.level or 0, worn = worn,
             carried = carried, foe = foe, base = base_stats(st, player, worn)}
  local b = c.base
  c.sig = table.concat(ids, ",") .. "|" .. table.concat({
    c.class, c.level, b.min_dc or 0, b.max_dc or 0, b.min_mc or 0, b.max_mc or 0,
    b.min_sc or 0, b.max_sc or 0, b.min_ac or 0, b.min_mr or 0, b.accuracy or 0,
    b.agility or 0, b.luck or 0, b.attack_speed or 0, b.max_health or 0,
    foe.agility or 0, foe.min_ac or 0, foe.min_mr or 0}, ",")
  return c
end

-- --- the verdict for one item ---------------------------------------------

-- {state = "better" | "worse" | "same" | "cannot" | "none", total, attack,
--  defence, slot, worn = row or nil, reason}
local function judge(item)
  if ctx == nil or item == nil or item.item == nil then return nil end
  if item.equipped ~= nil and item.equipped ~= slot.none then return nil end
  local hit = cache[item.id]
  if hit then return hit end

  local info = info_of(item)
  if info == nil then return nil end           -- still on its way: ask next frame
  local kind = item.kind or info.kind
  local fits = {}
  for _, s in ipairs(kSlots) do
    if items.goes_in(kind, s, item) then fits[#fits + 1] = s end
  end
  local v
  if #fits == 0 then
    v = {state = "none"}
  elseif item.max_durability and item.max_durability > 0 and (item.durability or 1) <= 0 then
    v = {state = "cannot", reason = L("It is broken.")}
  elseif not items.can_use(info) then
    if (info.required_level or 0) > ctx.level then
      v = {state = "cannot", reason = L("Needs level {level}.", {level = info.required_level})}
    else
      v = {state = "cannot", reason = L("Your class cannot use it.")}
    end
  else
    local on = stats_of(item, info)
    -- Two ring or bracelet slots: compare with whichever it would best replace.
    for _, s in ipairs(fits) do
      local worn = ctx.worn[s]
      local total, da, dd = model.compare(ctx.class, ctx.base, stats_of(worn), on, ctx.foe)
      if v == nil or total > v.total then
        v = {total = total, attack = da, defence = dd, slot = s, worn = worn}
      end
    end
    if v.total > kBetter then v.state = "better"
    elseif v.total < kWorse then v.state = "worse"
    else v.state = "same" end
  end
  cache[item.id] = v
  return v
end

local function pct(x)
  local p = math.floor(x * 1000 + (x >= 0 and 0.5 or -0.5)) / 10
  if p > 0 then return "+" .. tostring(p) .. "%" end
  return tostring(p) .. "%"
end

-- --- 1. beside the tooltip ------------------------------------------------

if tooltip and tooltip.beside then
  tooltip.beside(function(lines)
    local item = lines and lines.item
    local v = judge(item)
    if v == nil or v.state == "none" then return nil end
    local class = L(kClassNames[ctx.class] or "your class")
    local box = {}
    if v.state == "cannot" then
      box[#box + 1] = {L("Gear Check"), theme.primary}
      box[#box + 1] = {v.reason, theme.grey}
      return {box}
    end
    local head, colour
    if v.state == "better" then
      head, colour = L("Better for your {class}", {class = class}), theme.lime
    elseif v.state == "worse" then
      head, colour = L("Worse for your {class}", {class = class}), theme.red
    else
      head, colour = L("About the same for your {class}", {class = class}), theme.text
    end
    box[#box + 1] = {head, colour}
    if v.worn then
      box[#box + 1] = {L("than {name}", {name = ui.readable(v.worn.name or v.worn.item or "?")}), theme.grey}
    else
      box[#box + 1] = {L("nothing is worn there"), theme.grey}
    end
    box[#box + 1] = {L("Overall {p}", {p = pct(v.total)}), colour}
    box[#box + 1] = {L("Attack {p}", {p = pct(v.attack)}),
                     v.attack > 0.0005 and theme.lime or (v.attack < -0.0005 and theme.red or theme.text)}
    box[#box + 1] = {L("Defence {p}", {p = pct(v.defence)}),
                     v.defence > 0.0005 and theme.lime or (v.defence < -0.0005 and theme.red or theme.text)}
    if ctx.foe.name then
      box[#box + 1] = {L("against {name}", {name = ui.readable(ctx.foe.name)}), theme.grey}
    end
    if tooltip.change_lines then
      local changes = tooltip.change_lines(stats_of(v.worn), stats_of(item))
      for i = 1, math.min(#changes, 10) do box[#box + 1] = changes[i] end
    end
    return {box}
  end)
end

-- --- 2. marks on cells ----------------------------------------------------

local kGreen = {0.35, 0.95, 0.35, 0.95}

local function mark(x, y, w, h)
  -- A green frame and a small up arrow in the top right corner.
  art.rect(x, y, w, 1, kGreen)
  art.rect(x, y + h - 1, w, 1, kGreen)
  art.rect(x, y, 1, h, kGreen)
  art.rect(x + w - 1, y, 1, h, kGreen)
  local ax, ay = x + w - 9, y + 3
  art.rect(ax + 3, ay, 2, 1, kGreen)
  art.rect(ax + 2, ay + 1, 4, 1, kGreen)
  art.rect(ax + 1, ay + 2, 6, 1, kGreen)
  art.rect(ax + 3, ay + 3, 2, 4, kGreen)
end

if items.decorate then
  items.decorate(ADDON, function(cell)
    if not settings.marks or cell.ghost then return end
    local item = cell.item
    if item == nil then return end
    if cell.window == "storage" and seen_storage[item.id] == nil then
      local copy = {}
      for k, val in pairs(item) do copy[k] = val end
      seen_storage[item.id] = copy
    end
    local v = judge(item)
    if v and v.state == "better" then mark(cell.x, cell.y, cell.width, cell.height) end
  end)
end


-- --- 4. upgrades lying on the floor --------------------------------------
--
-- tlom.ground_item gives a pile as picking it up would: what it rolled, as a
-- bag row, so it is judged exactly like a bag item. It is nil until the
-- client has asked the server, so a new drop is marked a moment after it
-- lands. Other people's loot (an owner who is not you) is left alone.

local kScanMs = 300
local next_scan = 0
local floor_marks = {}       -- {cx, cy, total, name}
local announced = {}         -- ground object id -> true, once told

local function scan_floor()
  floor_marks = {}
  if ctx == nil or not settings.ground then return end
  local me = tlom.player()
  local my_id = me and me.id
  for _, thing in ipairs(tlom.nearby() or {}) do
    if thing.kind == 4 and tlom.ground_item then
      local owner = thing.owner
      local mine = owner == nil or owner == 0 or owner == my_id
      local row = mine and tlom.ground_item(thing.id) or nil
      if row and not row.missing then
        local v = judge(row)
        if v and v.state == "better" then
          local name = ui.readable(row.name or row.item or thing.name or "?")
          floor_marks[#floor_marks + 1] = {cx = thing.x, cy = thing.y, total = v.total, name = name}
          if not announced[thing.id] then
            announced[thing.id] = true
            tlom.notice(L("Gear Check: {name} on the floor is an upgrade ({p}).",
                          {name = name, p = pct(v.total)}))
          end
        end
      end
    end
  end
end

local kFloorFill = {0.35, 0.95, 0.35, 0.28}

local function draw_floor()
  if #floor_marks == 0 then return end
  local cells = tlom.world_cells()
  if cells == nil or (cells.width or 0) <= 0 then return end
  local w, h = cells.width, cells.height
  art.on_ground(function()
    for _, m in ipairs(floor_marks) do
      local x, y = cells.x + m.cx * w, cells.y + m.cy * h
      art.rect(x, y, w, h, kFloorFill)
      art.rect(x, y, w, 1, kGreen)
      art.rect(x, y + h - 1, w, 1, kGreen)
      art.rect(x, y, 1, h, kGreen)
      art.rect(x + w - 1, y, 1, h, kGreen)
    end
  end)
  for _, m in ipairs(floor_marks) do
    local words = L("Upgrade {p}", {p = pct(m.total)})
    local x = cells.x + m.cx * w + math.floor((w - theme.measure(words)) / 2)
    local y = cells.y + m.cy * h - theme.line() - 2
    art.text(x, y, words, theme.lime)
  end
end

-- --- the frame ------------------------------------------------------------

panels[#panels + 1] = function()
  if window.scene ~= "game" then ctx = nil; return end
  ctx = build_ctx()
  if ctx and ctx.sig ~= last_sig then
    cache = {}
    last_sig = ctx.sig
    next_scan = 0
  end
  local now = tlom.now()
  if now >= next_scan then
    next_scan = now + kScanMs
    scan_floor()
  end
  if settings.ground then draw_floor() end
end

-- --- 3. /gear -------------------------------------------------------------

local function list_upgrades()
  if ctx == nil then return end
  local found = {}
  local function consider(row, where)
    local v = judge(row)
    if v and v.state == "better" then
      found[#found + 1] = {row = row, v = v, where = where}
    end
  end
  for _, row in ipairs(ctx.carried) do consider(row, L("bag")) end
  for _, row in pairs(seen_storage) do consider(row, L("storage")) end
  table.sort(found, function(a, b) return a.v.total > b.v.total end)
  if #found == 0 then
    tlom.notice(L("Gear Check: nothing in your bag or the storage you have opened beats what you wear."))
    return
  end
  tlom.notice(L("Gear Check: {n} upgrades, best first:", {n = #found}))
  for i = 1, math.min(#found, 8) do
    local f = found[i]
    tlom.notice(L("{name} ({where}): {p} over {worn}", {
      name = ui.readable(f.row.name or f.row.item or "?"), where = f.where, p = pct(f.v.total),
      worn = f.v.worn and ui.readable(f.v.worn.name or f.v.worn.item or "?") or L("nothing")}))
  end
end

commands.register("gear", function(rest)
  local word = (rest or ""):match("^%s*(%S*)") or ""
  if word == "ground" then
    settings.ground = not settings.ground
    save()
    tlom.notice(settings.ground and L("Gear Check floor marks on.") or L("Gear Check floor marks off."))
    return
  end
  if word == "marks" then
    settings.marks = not settings.marks
    save()
    tlom.notice(settings.marks and L("Gear Check marks on.") or L("Gear Check marks off."))
    return
  end
  list_upgrades()
end, {use = "/gear [marks|ground]", about = L("List gear you carry or store that beats what you wear.")})

-- --- settings page --------------------------------------------------------

addons.register({
  id = ADDON,
  name = "Gear Check",
  summary = "Is this better than what I wear, for my class?",
  panel = function(w, x, y, width, height)
    local line = theme.line()
    if ui.checkbox({x = x, y = y, checked = settings.marks,
                    text = L("Mark upgrades in the bag and storage"), owner = w.id}) then
      settings.marks = not settings.marks
      save()
    end
    if ui.checkbox({x = x, y = y + line * 1.5, checked = settings.ground,
                    text = L("Mark upgrades lying on the floor"), owner = w.id}) then
      settings.ground = not settings.ground
      save()
    end
    art.text(x, y + line * 3.5, L("Monster agility to plan for when nothing is targeted: {n}",
             {n = settings.agility}), theme.text)
    local a = ui.slider({id = "gear_check.agility", x = x, y = y + line * 4.5 + 6,
                         width = math.min(220, width), value = settings.agility,
                         min = 1, max = 80, owner = w.id})
    if a ~= settings.agility then
      settings.agility = a
      save()
      cache = {}
    end
    art.text(x, y + line * 6.5,
             L("Target a monster and the numbers are worked out against it instead."), theme.grey)
    art.text(x, y + line * 7.5,
             L("Set bonuses, elements and weight limits are not counted."), theme.grey)
    if ui.button({x = x, y = y + line * 9.5, width = 140, height = 18,
                  text = L("List upgrades (/gear)"), owner = w.id}) then
      list_upgrades()
    end
  end,
})
