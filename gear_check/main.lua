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
local kAmberText = theme.orange or {1.00, 0.72, 0.20, 1}

local db = saved.open(ADDON)
local settings = db and db:get("settings", {}) or {}
if type(settings) ~= "table" then settings = {} end
if type(settings.marks) ~= "boolean" then settings.marks = true end
if type(settings.agility) ~= "number" then settings.agility = 20 end
if type(settings.ground) ~= "boolean" then settings.ground = true end
-- Gear needing up to this many levels more than you have is shown in amber
-- when it would be an upgrade then. 0 turns it off.
if type(settings.ahead) ~= "number" then settings.ahead = 1 end
-- A small +/-% on every piece of gear's cell, better or worse, to compare at a glance.
if type(settings.numbers) ~= "boolean" then settings.numbers = true end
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

-- An item may also ask for a stat (the tooltip's "Requires 20 Destruction"):
-- kinds 2-10, checked against your totals now. Nil when you meet it.
local kRequires = {
  [2] = {"max_ac", "Armour"}, [3] = {"max_mr", "Magic Resistance"},
  [4] = {"max_dc", "Destruction"}, [5] = {"max_mc", "Magic"}, [6] = {"max_sc", "Soul"},
  [7] = {"max_health", "Health"}, [8] = {"max_mana", "Mana"},
  [9] = {"accuracy", "Accuracy"}, [10] = {"agility", "Agility"},
}
local function short_of(info)
  local need = kRequires[info.requirement or 0]
  local amount = info.requirement_amount or 0
  if need == nil or amount <= 0 then return nil end
  local have = tonumber(ctx.base[need[1]]) or 0
  if have >= amount then return nil end
  return L("Needs {amount} {stat}. You have {have}.", {amount = amount, stat = L(need[2]), have = have})
end

-- Whether the item's class mask lets this class wear it at all.
local function class_ok(info)
  local mask = info.required_class or 0
  if mask == 0 or (mask & 15) == 15 then return true end
  return (mask & (1 << ctx.class)) ~= 0
end

-- The verdict for wearing it in whichever of its slots it does most for.
local function best_swap(item, info, fits)
  local on = stats_of(item, info)
  local v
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
  return v
end

-- {state = "better" | "worse" | "same" | "cannot" | "none", total, attack,
--  defence, slot, worn = row or nil, reason}
-- New verdicts worked out per frame, at most: a storage window of 200 cold
-- cells must not take one frame past the interface's time limit. A cell
-- over the budget is simply judged on a later frame.
local kJudgePerFrame = 25
local budget = kJudgePerFrame

local function judge(item, unbudgeted)
  if ctx == nil or item == nil or item.item == nil then return nil end
  if item.equipped ~= nil and item.equipped ~= slot.none then return nil end
  -- A shop shelf or a guide page draws items nobody owns: no instance id.
  local key = item.id or ("kind:" .. tostring(item.item))
  local hit = cache[key]
  if hit then return hit end
  if not unbudgeted then
    if budget <= 0 then return nil end
    budget = budget - 1
  end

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
    v = {state = "cannot", reason = L("It is broken."), hypo = false}
  elseif not class_ok(info) then
    v = {state = "cannot", reason = L("Your class cannot use it.")}
  elseif (info.required_level or 0) > ctx.level then
    local need = info.required_level
    if need - ctx.level <= settings.ahead then
      v = best_swap(item, info, fits)
      if v.state == "better" then
        v.state, v.level = "soon", need
      else
        v = {state = "cannot", reason = L("Needs level {level}, and is no upgrade then.", {level = need})}
      end
    else
      v = {state = "cannot", reason = L("Needs level {level}. You are {mine}.",
                                        {level = need, mine = ctx.level})}
    end
  elseif not items.can_use(info) then
    v = {state = "cannot", reason = L("Your class cannot use it.")}
  elseif short_of(info) then
    v = {state = "cannot", reason = short_of(info)}
  else
    v = best_swap(item, info, fits)
  end
  -- Something you cannot wear yet still gets its numbers, as "if you could".
  if v.state == "cannot" and v.total == nil and v.hypo ~= false and #fits > 0 and class_ok(info) then
    local h = best_swap(item, info, fits)
    v.total, v.attack, v.defence, v.worn = h.total, h.attack, h.defence, h.worn
  end
  cache[key] = v
  return v
end

local function pct(x)
  local p = (x < 0 and -1 or 1) * math.floor(math.abs(x) * 1000 + 0.5) / 10
  if p > 0 then return "+" .. tostring(p) .. "%" end
  return tostring(p) .. "%"
end

-- Whole percent, for the little figure on a cell: "+12%", "-3%".
local function pct_short(x)
  local p = (x < 0 and -1 or 1) * math.floor(math.abs(x) * 100 + 0.5)
  if p > 0 then return "+" .. tostring(p) .. "%" end
  if p == 0 then return "=" end
  return tostring(p) .. "%"
end

-- --- 1. beside the tooltip ------------------------------------------------

if tooltip and tooltip.beside then
  tooltip.beside(function(lines)
    local item = lines and lines.item
    local v = judge(item, true)
    if v == nil or v.state == "none" then return nil end
    local class = L(kClassNames[ctx.class] or "your class")
    local box = {}
    if v.state == "cannot" then
      box[#box + 1] = {L("Gear Check"), theme.primary}
      box[#box + 1] = {v.reason, theme.grey}
      if v.total then
        box[#box + 1] = {L("If you could wear it, against {worn}:", {
          worn = v.worn and ui.readable(v.worn.name or v.worn.item or "?") or L("nothing")}), theme.grey}
        box[#box + 1] = {L("Overall {p}", {p = pct(v.total)}), theme.grey}
        box[#box + 1] = {L("Attack {p}", {p = pct(v.attack)}), theme.grey}
        box[#box + 1] = {L("Defence {p}", {p = pct(v.defence)}), theme.grey}
      end
      return {box}
    end
    local head, colour
    if v.state == "better" then
      head, colour = L("Better for your {class}", {class = class}), theme.lime
    elseif v.state == "soon" then
      head, colour = L("An upgrade for your {class} at level {level}", {class = class, level = v.level}), kAmberText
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
local kAmber = {1.00, 0.72, 0.20, 0.95}

local function mark(x, y, w, h, c)
  local kGreen = c or kGreen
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
    if v == nil then return end
    if v.state == "better" then
      mark(cell.x, cell.y, cell.width, cell.height, kGreen)
    elseif v.state == "soon" then
      mark(cell.x, cell.y, cell.width, cell.height, kAmber)
    end
    if settings.numbers and v.total and v.state ~= "cannot" then
      local words = pct_short(v.total)
      local colour = v.state == "soon" and kAmberText
                     or (v.state == "better" and theme.lime)
                     or (v.state == "worse" and theme.red) or theme.text
      art.text(cell.x + 2, cell.y + cell.height - theme.line() - 1, words, colour)
    end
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
        if v and (v.state == "better" or v.state == "soon") then
          local name = ui.readable(row.name or row.item or thing.name or "?")
          floor_marks[#floor_marks + 1] = {cx = thing.x, cy = thing.y, total = v.total,
                                           name = name, level = v.level}
          if not announced[thing.id] then
            announced[thing.id] = true
            if v.level then
              tlom.notice(L("Gear Check: {name} on the floor is an upgrade at level {level} ({p}).",
                            {name = name, level = v.level, p = pct(v.total)}))
            else
              tlom.notice(L("Gear Check: {name} on the floor is an upgrade ({p}).",
                            {name = name, p = pct(v.total)}))
            end
          end
        end
      end
    end
  end
end

local kFloorFill = {0.35, 0.95, 0.35, 0.28}
local kFloorFillAmber = {1.00, 0.72, 0.20, 0.28}

local function draw_floor()
  if #floor_marks == 0 then return end
  local cells = tlom.world_cells()
  if cells == nil or (cells.width or 0) <= 0 then return end
  local w, h = cells.width, cells.height
  art.on_ground(function()
    for _, m in ipairs(floor_marks) do
      local x, y = cells.x + m.cx * w, cells.y + m.cy * h
      local edge = m.level and kAmber or kGreen
      art.rect(x, y, w, h, m.level and kFloorFillAmber or kFloorFill)
      art.rect(x, y, w, 1, edge)
      art.rect(x, y + h - 1, w, 1, edge)
      art.rect(x, y, 1, h, edge)
      art.rect(x + w - 1, y, 1, h, edge)
    end
  end)
  for _, m in ipairs(floor_marks) do
    local words = m.level and L("Upgrade at {level}: {p}", {level = m.level, p = pct(m.total)})
                  or L("Upgrade {p}", {p = pct(m.total)})
    local x = cells.x + m.cx * w + math.floor((w - theme.measure(words)) / 2)
    local y = cells.y + m.cy * h - theme.line() - 2
    art.text(x, y, words, m.level and kAmberText or theme.lime)
  end
end

-- --- the frame ------------------------------------------------------------

panels[#panels + 1] = function()
  budget = kJudgePerFrame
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
    local v = judge(row, true)
    if v and (v.state == "better" or v.state == "soon") then
      found[#found + 1] = {row = row, v = v, where = where}
    end
  end
  for _, row in ipairs(ctx.carried) do consider(row, L("bag")) end
  for _, row in pairs(seen_storage) do consider(row, L("storage")) end
  -- Wear-now first, then the ones for coming levels; best first within each.
  table.sort(found, function(a, b)
    local la, lb = a.v.level or 0, b.v.level or 0
    if la ~= lb then return la < lb end
    return a.v.total > b.v.total
  end)
  if #found == 0 then
    tlom.notice(L("Gear Check: nothing in your bag or the storage you have opened beats what you wear, now or in the next {n} levels.", {n = settings.ahead}))
    return
  end
  tlom.notice(L("Gear Check: {n} upgrades, best first:", {n = #found}))
  for i = 1, math.min(#found, 8) do
    local f = found[i]
    local words = {
      name = ui.readable(f.row.name or f.row.item or "?"), where = f.where, p = pct(f.v.total),
      worn = f.v.worn and ui.readable(f.v.worn.name or f.v.worn.item or "?") or L("nothing"),
      level = f.v.level}
    if f.v.level then
      tlom.notice(L("{name} ({where}): {p} over {worn}, from level {level}", words))
    else
      tlom.notice(L("{name} ({where}): {p} over {worn}", words))
    end
  end
end

commands.register("gear", function(rest)
  local word = (rest or ""):match("^%s*(%S*)") or ""
  if word == "numbers" then
    settings.numbers = not settings.numbers
    save()
    tlom.notice(settings.numbers and L("Gear Check figures on.") or L("Gear Check figures off."))
    return
  end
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
end, {use = "/gear [marks|ground|numbers]", about = L("List gear you carry or store that beats what you wear.")})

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
    if ui.checkbox({x = x + 260, y = y, checked = settings.numbers,
                    text = L("Show +/-% on every piece of gear"), owner = w.id}) then
      settings.numbers = not settings.numbers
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
    art.text(x, y + line * 6.5, L("Show upgrades needing up to {n} more levels, in amber",
             {n = settings.ahead}), theme.text)
    local ahead = ui.slider({id = "gear_check.ahead", x = x, y = y + line * 7.5 + 6,
                             width = math.min(220, width), value = settings.ahead,
                             min = 0, max = 10, owner = w.id})
    if ahead ~= settings.ahead then
      settings.ahead = ahead
      save()
      cache = {}
    end
    art.text(x, y + line * 9.5,
             L("Target a monster and the numbers are worked out against it instead."), theme.grey)
    art.text(x, y + line * 10.5,
             L("Set bonuses, elements and weight limits are not counted."), theme.grey)
    if ui.button({x = x, y = y + line * 12.5, width = 140, height = 18,
                  text = L("List upgrades (/gear)"), owner = w.id}) then
      list_upgrades()
    end
  end,
})

-- --- for other addons -----------------------------------------------------
--
-- addons.use("gear_check") hands this out (Junk Value uses it):
--   judge(row)  the same verdict the tooltip shows, or nil while unknown:
--               {state = "better" | "soon" | "worse" | "same" | "cannot" | "none",
--                total, attack, defence, worn, level, reason}
--   ready()     whether the character is known yet (false on the login screen)
if addons.api then
  addons.api(ADDON, {
    judge = function(row) return judge(row) end,
    ready = function() return ctx ~= nil end,
  })
end
