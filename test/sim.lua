-- Runs model.lua and main.lua against stand-ins for the game.
local dir = arg[1]
local SHARED = {}
assert(loadfile(dir .. "/model.lua"))("gear_check", SHARED)
local M = SHARED.model
local function show(t, a, d) return string.format("total %+.1f%% attack %+.1f%% defence %+.1f%%", t*100, a*100, d*100) end

-- 1. The model alone: a level-30 warrior swapping a 10-30 DC sword for 12-40.
local base = {min_dc=20, max_dc=50, min_ac=10, max_ac=20, min_mr=5, max_mr=10, accuracy=15,
              agility=20, luck=1, attack_speed=1, critical_chance=3, max_health=600}
local foe = {agility=20, min_ac=5, max_ac=10, min_mr=0, max_mr=0}
print("warrior, better sword:   ", show(M.compare(0, base, {min_dc=10,max_dc=30}, {min_dc=12,max_dc=40}, foe)))
print("wizard, same swap:       ", show(M.compare(1, base, {min_dc=10,max_dc=30}, {min_dc=12,max_dc=40}, foe)))
print("warrior, +acc vs agile:  ", show(M.compare(0, base, {accuracy=0}, {accuracy=5}, {agility=40})))
print("warrior, +acc vs capped: ", show(M.compare(0, base, {accuracy=0}, {accuracy=5}, {agility=10})))
print("wizard, MC wand:         ", show(M.compare(1, {min_mc=10,max_mc=30,max_health=300,max_mana=500,min_ac=2,max_ac=4}, {min_mc=5,max_mc=15}, {min_mc=8,max_mc=25}, foe)))
print("taoist, SC vs DC:        ", show(M.compare(2, {min_sc=10,max_sc=30,min_dc=5,max_dc=10,max_health=400,max_mana=400}, {min_dc=4,max_dc=8}, {min_sc=3,max_sc=9}, foe)))
print("assassin, +2 speed:      ", show(M.compare(3, base, {attack_speed=0}, {attack_speed=2}, foe)))
print("warrior, armour AC trade:", show(M.compare(0, base, {min_ac=5,max_ac=10}, {min_ac=8,max_ac=16, min_dc=0}, foe)))

-- 2. The game side, with stubs.
slot = {none=0, weapon=1, armour=2, helmet=3, ring_l=4, ring_r=5}
local K = {weapon=1, armour=2, ring=3}
local defs = {
  sword1 = {kind=K.weapon, stats={{key="min_dc",value=10},{key="max_dc",value=30}}, required_level=1},
  sword2 = {kind=K.weapon, stats={{key="min_dc",value=12},{key="max_dc",value=40}}, required_level=1},
  sword3 = {kind=K.weapon, stats={{key="min_dc",value=2},{key="max_dc",value=5}}, required_level=1},
  big    = {kind=K.weapon, stats={{key="min_dc",value=50},{key="max_dc",value=90}}, required_level=60},
  ring1  = {kind=K.ring, stats={{key="accuracy",value=1}}, required_level=1},
  dcreq  = {kind=K.weapon, stats={{key="min_dc",value=40},{key="max_dc",value=80}}, required_level=1, requirement=4, requirement_amount=99},
  next1  = {kind=K.weapon, stats={{key="min_dc",value=15},{key="max_dc",value=45}}, required_level=31},
  next2  = {kind=K.weapon, stats={{key="min_dc",value=15},{key="max_dc",value=45}}, required_level=32},
  nextbad= {kind=K.weapon, stats={{key="min_dc",value=1},{key="max_dc",value=3}}, required_level=31},
  wizonly= {kind=K.weapon, stats={{key="min_dc",value=30},{key="max_dc",value=60}}, required_level=1, required_class=2},
  ring2  = {kind=K.ring, stats={{key="accuracy",value=3}}, required_level=1},
}
local rows = {
  {id=1, item="sword1", name="Old Sword", equipped=1, kind=K.weapon},
  {id=2, item="sword2", name="New Sword", equipped=0, kind=K.weapon},
  {id=3, item="sword3", name="Stick", equipped=0, kind=K.weapon},
  {id=4, item="big", name="Huge Blade", equipped=0, kind=K.weapon},
  {id=5, item="ring1", name="Ring A", equipped=4, kind=K.ring},
  {id=6, item="ring2", name="Ring B", equipped=0, kind=K.ring},
  {id=7, item="dcreq", name="Heavy Axe", equipped=0, kind=K.weapon},
  {id=8, item="next1", name="Lv31 Blade", equipped=0, kind=K.weapon},
  {id=9, item="next2", name="Lv32 Blade", equipped=0, kind=K.weapon},
  {id=10, item="nextbad", name="Lv31 Twig", equipped=0, kind=K.weapon},
  {id=11, item="wizonly", name="Wiz Staff", equipped=0, kind=K.weapon},
}
local decorators, besides, cmds = {}, {}, {}
tlom = {stats=function() return {class=0, min_damage=20, max_damage=50, min_armour=10, max_armour=20,
          min_mr=5, max_mr=10, accuracy=15, agility=20, luck=1, attack_speed=1, critical_chance=3,
          critical_damage=0, max_health=600} end,
        player=function() return {id=1, level=30, max_health=600} end,
        items=function() return rows end, item_info=function(id) return defs[id] end,
        target=function() return nil end, now=function() return 1000 end,
        nearby=function() return {
          {id=901, kind=4, x=10, y=20, owner=0, name="New Sword"},
          {id=902, kind=4, x=11, y=20, owner=0, name="Stick"},
          {id=903, kind=4, x=12, y=20, owner=77, name="Someone's"},
          {id=904, kind=4, x=13, y=20, owner=1, name="Lv31 Blade"},
          {id=50, kind=2, x=5, y=5}} end,
        ground_item=function(id)
          if id == 901 then return {id=9001, item="sword2", name="New Sword", kind=K.weapon} end
          if id == 902 then return {id=9002, item="sword3", name="Stick", kind=K.weapon} end
          if id == 904 then return {id=9004, item="next1", name="Lv31 Blade", kind=K.weapon} end
          if id == 903 then return {id=9003, item="sword2", name="Someone's", kind=K.weapon} end
        end,
        world_cells=function() return {x=0, y=0, width=48, height=32} end, creature=function() return nil end,
        notice=function(t) print("NOTICE", t) end, log=print}
tooltip = {item_stats=function(item, info) info = info or defs[item.item]; local v = {}
             for _, s in ipairs(info.stats) do v[s.key] = s.value end; return v end,
           beside=function(fn) besides[#besides+1] = fn end, change_lines=function() return {} end}
items = {goes_in=function(kind, s) return (kind==K.weapon and s==1) or (kind==K.ring and (s==4 or s==5)) end,
         can_use=function(info) return true end,
         decorate=function(_, fn) decorators[#decorators+1] = fn end}
saved = {open=function() return {get=function(_,_,d) return d end, set=function() end} end}
commands = {register=function(name, fn) cmds[name] = fn end}
addons = {register=function() end}
window = {scene="game"}; panels, overlays = {}, {}
theme = {measure=function(s) return #s * 6 end, lime="LIME", red="RED", text="TEXT", grey="GREY", primary="PRIMARY", line=function() return 12 end}
ui = {readable=function(s) return s end}
L = function(s, t) return (s:gsub("{(%w+)}", function(k) return tostring((t or {})[k]) end)) end
local marked, colours, celltext = {}, {}, {}
local ground_rects, texts = {}, {}
art = {rect=function(x, y, w, h, c) marked[x] = true; colours[x] = c; if w == 48 and h == 32 then ground_rects[#ground_rects+1] = x .. "," .. y end end,
       on_ground=function(f) f() end, text=function(x, y, s, c) texts[#texts+1] = s; celltext[x] = s end}
player_id = 1
assert(loadfile(dir .. "/main.lua"))("gear_check", SHARED)
panels[1]()
for _, r in ipairs(rows) do
  local box = besides[1]({item=r})
  local text = {}
  for _, l in ipairs(box and box[1] or {}) do text[#text+1] = l[1] end
  print(string.format("%-11s %s", r.name, box and table.concat(text, " / ") or "(no box)"))
end
for i, r in ipairs(rows) do decorators[1]({item=r, x=i*100, y=0, width=36, height=36, window="inventory"}) end
local m = {}
for i, r in ipairs(rows) do if marked[i*100] then m[#m+1] = r.name .. (colours[i*100][1] == 1 and "(amber)" or "(green)") end end
print("marked:", table.concat(m, ", "))
local f = {}
for i, r in ipairs(rows) do if celltext[i*100+2] then f[#f+1] = r.name .. " " .. celltext[i*100+2] end end
print("cell figures:", table.concat(f, ", "))
cmds.gear("")

-- floor: one frame scans and draws
texts = {}; ground_rects = {}
panels[1]()
print("floor cells filled:", table.concat(ground_rects, " "), "(expect 480,640 and 624,640)")
print("floor labels:", table.concat(texts, " | "))

-- A shop shelf item: no instance id.
local box = besides[1]({item = {item = "sword2", name = "Shop Sword", kind = K.weapon}})
print("shop item (no id):", box and box[1][1][1] or "(no box)")
decorators[1]({item = {item = "sword3", name = "Shop Stick", kind = K.weapon}, x = 5000, y = 0, width = 36, height = 36, window = "npc"})
print("shop cell decorated without error")
