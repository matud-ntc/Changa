-- luajit test/simular.lua [nivel]   (from ~/dev/Changa): builds the grid for the character in Ficha and walks the window.
dofile("test/wow.lua")
if arg[1] then sim.char.level = tonumber(arg[1]) end
GetQuestDifficultyColor = function(l)
  local d = l - sim.char.level
  if d >= 5 then return { r = 1, g = .1, b = .1 } elseif d >= 3 then return { r = 1, g = .5, b = .25 }
  elseif d >= -2 then return { r = 1, g = 1, b = 0 } else return { r = .25, g = .75, b = .25 } end
end
-- Log XP from the client: give one quest a known value to see it win over the database.
GetQuestLogRewardXP = function(id) if id == 701 then return sim.Secret(9999) end if id == 639 then return 1234 end return 0 end
sim.money = { [701] = 13050 }
local baqueano = {}
SlashCmdList.BAQUEANO = function(msg) baqueano[#baqueano + 1] = msg end
-- Every uiMap has art; dungeons have no uiMap, so no art.
setmetatable(sim.mapArt, { __index = function(_, map) return type(map) == "number" and map > 0 end })

local ns = {}
for _, file in ipairs({ "Changa.lua", "ChangaUI.lua", "ChangaTracker.lua" }) do
  assert(loadfile("Changa/" .. file))("Changa", ns)
end
sim.Fire("ADDON_LOADED", "Changa")
local t0 = os.clock()
SlashCmdList.CHANGA("")
local frames = sim.RunTimers()
io.stderr:write(string.format("lista e índice armados en %d frames, %.2fs\n", frames, os.clock() - t0))

local function Clean(s)
  s = tostring(s or "")
  s = s:gsub("|T[^|]*Skull[^|]*|t", "[M]"):gsub("|T[^|]*Alliance[^|]*|t", "A"):gsub("|T[^|]*Horde[^|]*|t", "H")
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local panel = ChangaFrame
local d = panel.detail
local function Fail(msg) io.stderr:write("FALLA: " .. msg .. "\n") os.exit(1) end
local function Check(cond, msg) if not cond then Fail(msg) end print("ok  " .. msg) end
local function Shown(list) local out = {} for _, w in ipairs(list) do if w.shown then out[#out + 1] = w end end return out end

print("== grilla ==")
local cards = Shown(panel.grid.cards)
for _, c in ipairs(cards) do
  print(string.format("  %-32s %3s  %-9s %10s  %s", Clean(c.name.text) .. (c.skull.shown and " [M]" or ""), c.count.text, c.levels.text, c.xp.text, Clean(c.crowd.text)))
end
Check(#cards > 5, #cards .. " tarjetas")
Check(panel.grid.shown and not d.shown, "vista grilla")
local dungeonCard, zoneCard
for _, c in ipairs(cards) do
  if c.skull.shown and not dungeonCard then dungeonCard = c end
  if not c.skull.shown and c.crowd.text ~= "" and not zoneCard then zoneCard = c end
end
Check(dungeonCard and zoneCard, "hay tarjeta de zona con % de Alianza y de mazmorra")
Check(cards[1].xp.text ~= "" and cards[1].section.xp >= cards[2].section.xp, "ordenadas por XP")
Check(zoneCard.art.tiles and #zoneCard.art.tiles == 12 and zoneCard.art.tiles[1].shown, "arte del mapa en la tarjeta de zona")
Check(not (dungeonCard.art.tiles and dungeonCard.art.tiles[1] and dungeonCard.art.tiles[1].shown), "sin arte en la mazmorra")
zoneCard.scripts.OnEnter(zoneCard)
print("tooltip:", Clean(table.concat(GameTooltip.lines, " / ")))
Check(GameTooltip.lines[2] and Clean(GameTooltip.lines[2]):match("A %d+%s+H %d+"), "tooltip con cuentas A/H")
print("rango:", panel.range.text)

print("\n== zona: " .. Clean(zoneCard.name.text) .. " ==")
zoneCard:Click()
Check(d.shown and not panel.grid.shown, "vista detalle")
print("encabezado:", Clean(d.name.text), d.levels.text, Clean(d.crowd.text))
local tabs = {}
for k, b in pairs(d.tabs) do if b.shown then tabs[#tabs + 1] = k end end
table.sort(tabs)
print("pestañas:", table.concat(tabs, ", "))
Check(d.tabs.quests.shown and d.tabs.map.shown and not d.tabs.bosses.shown, "zona: Misiones y Mapa, sin Jefes")
local rows = Shown(d.questPane.list.rows)
print(Clean(d.questPane.title.text))
for i, r in ipairs(rows) do
  if i <= 8 then print(string.format("  %-44s %-26s %10s %s", Clean(r.name.text), Clean(r.sub.text), r.xp.text, r.state.text .. (r.chain.shown and "  <- " .. r.chain.text.text or ""))) end
end
Check(#rows > 0 and rows[1].quest, #rows .. " misiones listadas")
local page = d.page
local function PrintPage()
  print("  título:", page.title.text, "|", page.level.text, page.crest.shown and page.crest.texture:match("Manz%-(%a+)") or "")
  for _, l in ipairs(Shown(page.lines)) do print("   " .. (l.text:gsub("\n", " "))) end
  for _, b in ipairs(Shown(page.rewards)) do print("   [recompensa] " .. Clean(b.name.text) .. "  icono " .. tostring(b.icon.texture)) end
  if page.xp.shown then print("   [XP] " .. page.xp.text.text) end
  if page.money.shown then print("   [dinero] " .. page.money.text.text) end
end
PrintPage()
Check(page.title.text == rows[1].quest.name, "detalle de la primera misión")
-- A quest with rewards: pick one in this section
local withRewards
for _, r in ipairs(rows) do if #ns.Items.Rewards(r.quest.id) > 0 then withRewards = r break end end
if withRewards then
  withRewards:Click()
  print("\n== misión con recompensas ==")
  PrintPage()
  local rw = Shown(page.rewards)
  Check(#rw == #ns.Items.Rewards(withRewards.quest.id), #rw .. " recompensas")
  Check(rw[1].name.text:find("|cffffffff", 1, true), "nombre blanco hasta que el cliente conteste")
  sim.ReceiveItem(rw[1].item, 3, "INVTYPE_CLOAK")
  sim.RunTimers()
  rw = Shown(page.rewards)
  Check(rw[1].name.text:find("|cff0070dd", 1, true), "tras GET_ITEM_INFO_RECEIVED: nombre azul")
  rw[1].scripts.OnEnter(rw[1])
  Check(GameTooltip.item == rw[1].item, "tooltip SetItemByID")
end
-- A quest in the log shows its state and the client's money
local inLog
for _, r in ipairs(rows) do if r.state.text ~= "" then inLog = r break end end
if inLog then
  print("\nen el registro:", Clean(inLog.name.text), inLog.state.text)
  Check(inLog.state.text == "LA TENÉS" or inLog.state.text == "PARA ENTREGAR", "rótulo de estado")
end
-- Follow -> Baqueano, map button -> waypoint
rows[1]:Click()
d.questPane.follow:Click()
Check(baqueano[#baqueano] == tostring(rows[1].quest.id), "Seguir -> Baqueano " .. baqueano[#baqueano])
local how = ns.UI.ShowOnMap(rows[1].quest)
print("mapa de la misión:", how, sim.waypoint and (sim.waypoint.uiMapID .. " " .. string.format("%.2f %.2f", sim.waypoint.x, sim.waypoint.y)) or "")
Check(how == "waypoint" and WorldMapFrame.shown and WorldMapFrame.mapID == sim.waypoint.uiMapID, "waypoint y mapa del mundo abierto")
-- Map tab
d.tabs.map:Click()
local pins = Shown(d.map.holder.pins)
print("pestaña mapa:", #d.map.holder.tiles .. " tiles", #pins .. " pins", "tamaño", d.map.holder.width, d.map.holder.height)
Check(d.map.shown and #pins > 0, "mapa con pins")
Check(math.abs(d.map.holder.width / d.map.holder.height - 1002 / 668) < 0.01, "proporción del mapa")
pins[1]:Click()
Check(d.quests.shown and page.title.text == pins[1].quest.name, "clic en pin vuelve a la misión")

print("\n== mazmorra: " .. Clean(dungeonCard.name.text) .. " ==")
d.back:Click()
Check(panel.grid.shown, "volver a la grilla")
dungeonCard:Click()
Check(d.tabs.bosses.shown and not d.tabs.map.shown, "mazmorra: Jefes sí, Mapa no")
rows = Shown(d.questPane.list.rows)
for _, r in ipairs(rows) do print(string.format("  %-44s %-26s %10s %s", Clean(r.name.text), Clean(r.sub.text), r.xp.text, r.state.text)) end
PrintPage()
Check(d.questPane.crowd.text == "", "sin % de Alianza en mazmorras")
d.tabs.bosses:Click()
local bosses = Shown(d.bossPane.list.rows)
print(Clean(d.bossPane.title.text))
for _, b in ipairs(bosses) do print("  " .. b.level.text .. "  " .. b.name.text) end
if #bosses > 0 then
  local loot = Shown(d.lootPane.list.rows)
  print("loot de " .. d.lootPane.name.text .. " (" .. d.lootPane.level.text .. "):")
  for _, l in ipairs(loot) do print("   " .. Clean(l.name.text) .. "  " .. l.sub.text) end
  Check(#loot >= 2, "jefe con loot")
  sim.ReceiveItem(loot[1].item, 3, "INVTYPE_WRIST", "Leather")
  sim.RunTimers()
  loot = Shown(d.lootPane.list.rows)
  Check(loot[1].sub.text == "Wrist, Leather", "slot y tipo tras GET_ITEM_INFO_RECEIVED: " .. loot[1].sub.text)
  bosses[#bosses]:Click()
  Check(d.lootPane.name.text == bosses[#bosses].name.text, "elegir otro jefe")
  sim.target = { name = bosses[#bosses].name.text, dead = false }
  sim.Fire("PLAYER_TARGET_CHANGED")
  Check(d.lootPane.portrait.portrait == "target", "retrato del jefe cuando es el objetivo")
  sim.target = nil
end

-- Cheap Upgrades filter: a stand-in with its public surface (WatchedInfo). Cloth is usable (better or worse), plate not.
if #bosses > 0 then
  CheapUpgrades = {
    WatchedInfo = function(_, link)
      local id = tonumber(link:match("item:(%d+)"))
      local it = sim.knownItems[id]
      if type(it) ~= "table" then return {} end
      if it.sub == "Cloth" then return { { info = { state = id % 2 == 0 and "upgrade" or "worse", gain = id % 2 == 0 and 12 or -4, old = 100 } } } end
      return { { info = { state = "unusable" } } }
    end,
  }
  local all = {}
  local sel = d.lootPane.name.text
  for _, b in ipairs(bosses) do if b.boss and b.boss.name == sel then all = b.boss.loot end end
  for i, id in ipairs(all) do sim.ReceiveItem(id, 2, "INVTYPE_CHEST", i % 2 == 1 and "Cloth" or "Plate") end
  sim.RunTimers()
  local loot = Shown(d.lootPane.list.rows)
  print("filtro en " .. sel .. " (" .. Clean(d.filter.label.text) .. "):")
  for _, l in ipairs(loot) do print("   " .. Clean(l.name.text) .. "  " .. l.sub.text .. "  " .. Clean(l.pct.text)) end
  Check(d.filter.shown and d.filter.label.text == "Quitar filtro", "botón Quitar filtro con el filtro puesto")
  Check(#loot == math.ceil(#all / 2), "filtro: solo lo usable (" .. #loot .. " de " .. #all .. ")")
  local signs = {}
  for _, l in ipairs(loot) do signs[#signs + 1] = Clean(l.pct.text) end
  Check(table.concat(signs, " "):find("[+-]%d+%%"), "% de mejora o empeora: " .. table.concat(signs, " "))
  d.filter:Click()
  loot = Shown(d.lootPane.list.rows)
  Check(#loot == #all and d.filter.label.text == "Filtrar", "Filtrar apagado: todo el loot")
  local withPct = 0
  for _, l in ipairs(loot) do if l.pct.text ~= "" then withPct = withPct + 1 end end
  Check(withPct == math.ceil(#all / 2), "% solo en lo usable, sin filtro también")
  d.filter:Click()
  Check(ChangaDB.usableOnly ~= false, "filtro guardado")
  CheapUpgrades = nil
  d.tabs.quests:Click()
  d.tabs.bosses:Click()
  Check(#Shown(d.lootPane.list.rows) == #all and not d.filter.shown, "sin Cheap Upgrades: sin botón ni filtro")
end

-- Bosses of the dungeons at his level, derived from loot
print("\n== jefes por loot ==")
for _, dz in ipairs({ { 491, { 1717 } }, { 721, { 133, 10030, 10031, 10032 } } }) do
  local sec = { key = "d:" .. dz[1], dungeon = true, area = dz[1], alts = dz[2] }
  local list = ns.Items.Bosses(sec)
  local names = {}
  for _, b in ipairs(list) do names[#names + 1] = b.name .. " " .. b.level .. " (" .. #b.loot .. ")" end
  print("  " .. C_Map.GetAreaInfo(dz[1]) .. ": " .. table.concat(names, ", "))
  Check(#list >= 5, C_Map.GetAreaInfo(dz[1]) .. ": " .. #list .. " jefes")
end
local function Has(list, name) for _, b in ipairs(list) do if b.name == name then return b end end end
local rfk = ns.Items.Bosses({ key = "d:491", dungeon = true, area = 491, alts = { 1717 } })
Check(Has(rfk, "Charlga Razorflank") and #Has(rfk, "Charlga Razorflank").loot == 6, "Charlga suelta 6")
local gnome = ns.Items.Bosses({ key = "d:721", dungeon = true, area = 721, alts = { 133, 10030, 10031, 10032 } })
Check(Has(gnome, "Mekgineer Thermaplugg"), "Thermaplugg en Gnomeregan")

-- Search: zone, quest, NPC, reward item
print("\n== búsqueda ==")
d.back:Click()
local function Grid(text)
  panel.search:SetText(text)
  local out = {}
  for _, c in ipairs(Shown(panel.grid.cards)) do out[#out + 1] = Clean(c.name.text) .. " " .. c.count.text end
  return out
end
print("'stranglethorn':", table.concat(Grid("stranglethorn"), "; "))
Check(#Grid("stranglethorn") == 1, "búsqueda por zona")
local q1 = cards[1].section.quests[1]
print("'" .. q1.name .. "':", table.concat(Grid(q1.name), "; "))
Check(#Grid(q1.name) >= 1 and tonumber(Shown(panel.grid.cards)[1].count.text) < #cards[1].section.quests, "búsqueda por misión")
print("'" .. q1.giver .. "':", table.concat(Grid(q1.giver), "; "))
Check(#Grid(q1.giver) >= 1, "búsqueda por NPC")
local rewardName
for _, sec in ipairs(ns.Sections()) do
  for _, q in ipairs(sec.quests) do
    local r = ns.Items.Rewards(q.id)[1]
    if r and not rewardName then rewardName = LibQuestieDB.Item.Get(r, "name") end
  end
end
print("'" .. rewardName .. "':", table.concat(Grid(rewardName), "; "))
Check(#Grid(rewardName) >= 1, "búsqueda por item de recompensa")
Check(#Grid("zzzzzz") == 0, "sin resultados")
panel.search:SetText("")
SlashCmdList.CHANGA("dalaran")
print("'/changa dalaran':", table.concat(Grid("dalaran"), "; "))
panel.search:SetText("")

-- Dungeon tracker
print("\n== tracker ==")
local dsec = dungeonCard.section
local logged = {}
for _, q in ipairs(dsec.quests) do if sim.log[q.id] then logged[#logged + 1] = q end end
if #logged == 0 then
  local q = dsec.quests[1]
  sim.log[q.id] = { id = q.id, title = q.name, complete = false }
  sim.objectives[q.id] = { { text = "0/1 Cosa rara", finished = false }, { text = "Hablar con alguien", finished = true } }
  logged[1] = q
  sim.Fire("QUEST_ACCEPTED", q.id)
  sim.RunTimers()
end
sim.objectives[logged[1].id] = sim.objectives[logged[1].id] or { { text = "0/1 Cosa rara", finished = false }, { text = "Hablar con alguien", finished = true } }
sim.instance = { name = dsec.title, id = (function() for inst, area in pairs(LibQuestieDB.Support.Get("ZoneDB").instanceIdToAreaId) do if area == dsec.area then return inst end end return 0 end)() }
sim.Fire("PLAYER_ENTERING_WORLD")
sim.RunTimers()
local tracker = ChangaTracker
Check(tracker and tracker.shown and ns.Tracker.Section() and ns.Tracker.Section().key == dsec.key, "tracker abierto en " .. dsec.title)
local function Lines() local out = {} for _, r in ipairs(Shown(tracker.rows)) do out[#out + 1] = (r.icon.shown and ((r.icon.texture:find("Ready") and "[v] ") or (r.icon.texture:find("Skull") and "[M] ") or "[?] ") or "    ") .. r.text.text end return out end
print("  " .. tracker.title.text .. "\n  " .. table.concat(Lines(), "\n  "))
Check(Lines()[1]:find(logged[1].name, 1, true), "misión del registro en el tracker")
Check(Lines()[2] == "    0/1 Cosa rara" and tracker.rows[3].text.color[1] == 0.5, "objetivos: pendiente en blanco, hecho en gris")
tracker.open:Click()
Check(panel.shown and d.shown and d.name.text == dsec.title, "clic en el título abre la mazmorra en Changa")
d.back:Click()
local tbosses = ns.Items.Bosses(dsec)
if #tbosses > 0 then
  sim.target = { name = tbosses[1].name, dead = true }
  sim.Fire("PLAYER_TARGET_CHANGED")
  Check(ns.Tracker.Killed()[tbosses[1].name], "tilde al morir el objetivo " .. tbosses[1].name)
  sim.target = nil
  if #tbosses > 1 then
    sim.Fire("ENCOUNTER_END", 1, tbosses[2].name, 1, 5, 1)
    Check(ns.Tracker.Killed()[tbosses[2].name], "tilde por ENCOUNTER_END " .. tbosses[2].name)
  end
  print("  " .. table.concat(Lines(), "\n  "))
  local ticks = 0 for _, l in ipairs(Lines()) do if l:find("%[v%]") then ticks = ticks + 1 end end
  Check(ticks == math.min(2, #tbosses), ticks .. " tildes dibujados")
end
tracker.close:Click()
Check(not tracker.shown, "cerrar el tracker")
SlashCmdList.CHANGA("tracker")
Check(tracker.shown, "/changa tracker lo reabre")
tracker.GetPoint = function() return "TOPRIGHT", UIParent, "TOPRIGHT", -40, -220 end
tracker.scripts.OnDragStop(tracker)
Check(ChangaDB.tracker and ChangaDB.tracker.point == "TOPRIGHT", "posición del tracker guardada")
sim.instance = nil
sim.Fire("ZONE_CHANGED_NEW_AREA")
sim.RunTimers()
Check(not tracker.shown and ns.Tracker.Section() == nil, "al salir se esconde")

-- Turning in a quest in the log unlocks its follow-up (The Corrupter 1482 -> 1484)
print("\n== entregar / subir de nivel / rango ==")
sim.done[1482], sim.log[1482] = true, nil
sim.Fire("QUEST_TURNED_IN", 1482)
sim.RunTimers()
local found
for _, sec in ipairs(ns.Sections()) do for _, q in ipairs(sec.quests) do if q.id == 1484 then found = sec end end end
print("después de entregar The Corrupter:", found and found.title or "(1484 no aparece)")
sim.char.level = 36
sim.Fire("PLAYER_LEVEL_UP", 36)
sim.RunTimers()
local low, high = ns.Range()
Check(low == 33 and high == 40 and panel.range.text == "33-40", "nivel 36: rango " .. panel.range.text)
SlashCmdList.CHANGA("1 2")
sim.RunTimers()
low, high = ns.Range()
Check(low == 35 and high == 38 and panel.range.text == "35-38", "/changa 1 2: rango " .. panel.range.text)
print("tarjetas con rango corto:", #Shown(panel.grid.cards))

-- Size and position survive in ChangaDB
panel.GetPoint = function() return "CENTER", UIParent, "CENTER", 12, -34 end
panel.width, panel.height = 900, 650
panel.grip.scripts.OnMouseUp(panel.grip)
local fr = ChangaDB.frame
Check(fr.point == "CENTER" and fr.x == 12 and fr.w == 900 and fr.h == 650, "tamaño y posición guardados")
SlashCmdList.CHANGA("")
Check(not panel.shown, "/changa cierra")
if os.getenv("ERRORES") then for _, l in ipairs(sim.printed) do print(l) end end
print("\nTODO OK")
