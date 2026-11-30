local addonName, NS = ...

local SLICE = 150        -- quests read per frame while building the list
local ITEM_SLICE = 1500  -- items read per frame while indexing loot and rewards
local REBUILD_DELAY = 1
local CALM, CROWDED = 0.25, 0.6 -- share of a zone's quests the Alliance can take: the Barrens is 0.15, Ashenvale 0.68
local SHARED_DROP = 3    -- an item dropped by this many creatures or fewer is somebody's own loot, not a world drop
local OWN_LOOT = 2       -- own loot pieces that make a creature a boss

-- Forever's new dungeon quests have no dungeon zone in the database; a few classic ones sit in another zone.
-- Same list as Ficha's tools/ficha.py (MAZMORRAS). A string is a section of its own, a number a dungeon AreaID.
local DUNGEON_QUESTS = {
  [544] = "City of Dalaran", [92434] = "City of Dalaran", [93680] = "City of Dalaran", [96984] = "City of Dalaran",
  [97287] = "City of Dalaran", [96986] = "City of Dalaran", [96987] = "City of Dalaran", [96988] = "City of Dalaran",
  [95776] = "The Drowned City", [95775] = "The Drowned City", [96774] = "The Drowned City",
  [95789] = "The Drowned City", [95791] = "The Drowned City",
  [94973] = "Krol'dok Stronghold", [94974] = "Krol'dok Stronghold", [94975] = "Krol'dok Stronghold",
  [94972] = "Krol'dok Stronghold", [94968] = "Krol'dok Stronghold",
  [6522] = 491, [1102] = 491, -- Razorfen Kraul
  [1951] = 796,               -- Scarlet Monastery
  [2418] = 1337, [709] = 1337, -- Uldaman
}

local FIELDS = { "name", "requiredLevel", "questLevel", "requiredRaces", "requiredClasses", "preQuestGroup",
  "preQuestSingle", "exclusiveTo", "startedBy", "requiredSkill", "requiredMaxLevel", "zoneOrSort" }

NS.ICON_ALLIANCE = "|TInterface\\FriendsFrame\\PlusManz-Alliance:18|t"
NS.ICON_HORDE = "|TInterface\\FriendsFrame\\PlusManz-Horde:16|t"

local sections = {} -- sorted, from the last build
local building, dirty = false, true
local rebuildQueued = false
local rangeLow, rangeHigh
local listeners = {}

-- 12.x clients can hand addons "secret" values; treat them as unknown instead of erroring.
local function Public(v)
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end
NS.Public = Public

local function Print(msg)
  print("|cffc8a060Changa|r " .. msg)
end
NS.Print = Print

local function DB()
  return _G.LibQuestieDB
end
NS.DB = DB

local function Done(id)
  return Public(C_QuestLog.IsQuestFlaggedCompleted(id)) == true
end
NS.Done = Done

local function OnQuest(id)
  return Public(C_QuestLog.IsOnQuest(id)) == true
end
NS.OnQuest = OnQuest

function NS.Ready(id)
  return OnQuest(id) and Public(C_QuestLog.IsComplete(id)) == true
end

local function Module(name)
  if not QuestieLoader then return nil end
  local ok, m = pcall(QuestieLoader.ImportModule, QuestieLoader, name)
  return ok and m or nil
end

local function Support(name)
  local lib = DB()
  local ok, data = pcall(lib.Support.Get, name)
  return ok and type(data) == "table" and data or nil
end

-- Questie's ZoneDB when Questie is loaded, else the same support data QuestieDB ships.
local function Dungeons()
  local zones = Module("ZoneDB")
  local ok, list = false, nil
  if zones and zones.GetDungeons then ok, list = pcall(zones.GetDungeons, zones) end
  if ok and type(list) == "table" then return list end
  local data = Support("ZoneDB")
  return data and data.private and type(data.private.dungeons) == "table" and data.private.dungeons or {}
end
NS.Dungeons = Dungeons

local function ParentZone(area)
  local zones = Module("ZoneDB")
  if not (zones and zones.GetParentZoneId) then return nil end
  local ok, parent = pcall(zones.GetParentZoneId, zones, area)
  return ok and type(parent) == "number" and parent > 0 and parent or nil
end

local function AreaName(area)
  return Public(C_Map.GetAreaInfo(area))
end
NS.AreaName = AreaName

-- Support tables arrive as "return {...}" strings; decode once.
local decoded = {}
local function Decode(key)
  if decoded[key] == nil then
    local data = Support("ZoneDB")
    local src = data and data.private and data.private[key]
    local ok, t = false, nil
    if type(src) == "string" then
      local chunk = loadstring and loadstring(src) or load and load(src)
      if chunk then ok, t = pcall(chunk) end
    elseif type(src) == "table" then ok, t = true, src end
    decoded[key] = ok and type(t) == "table" and t or false
  end
  return decoded[key] or {}
end

function NS.MapOfArea(area)
  if type(area) ~= "number" then return nil end
  local zones = Module("ZoneDB")
  if zones and zones.GetUiMapIdByAreaId then
    local ok, map = pcall(zones.GetUiMapIdByAreaId, zones, area)
    if ok and type(map) == "number" and map > 0 then return map end
  end
  local map = Decode("areaIdToUiMapIdOverride")[area] or Decode("areaIdToUiMapId")[area]
  return type(map) == "number" and map > 0 and map or nil
end

function NS.AreaOfInstance(instanceID)
  local zones = Module("ZoneDB")
  local list = zones and zones.instanceIdToAreaId
  if type(list) ~= "table" then
    local data = Support("ZoneDB")
    list = data and data.instanceIdToAreaId
  end
  return type(list) == "table" and list[instanceID] or nil
end

-- Questie's QuestXP.getAdjustedXP: the reduction for quests under your level, without its temporary buffs.
local function AdjustedXP(xp, questLevel, level)
  if level >= (Public(GetMaxPlayerLevel()) or 60) then return 0 end
  local mult = 2 * (questLevel - level) + 20
  if mult < 1 then mult = 1 elseif mult > 10 then mult = 10 end
  xp = xp * mult / 10
  if xp <= 100 then
    xp = 5 * floor((xp + 2) / 5)
  elseif xp <= 500 then
    xp = 10 * floor((xp + 5) / 10)
  elseif xp <= 1000 then
    xp = 25 * floor((xp + 12) / 25)
  else
    xp = 50 * floor((xp + 25) / 50)
  end
  return floor(xp)
end

local function XPTable()
  local questXP = Module("QuestXP")
  if questXP and type(questXP.db) == "table" then return questXP.db end
  local data = Support("QuestXP")
  return data and type(data.db) == "table" and data.db or {}
end

local function QuestXP(xpDB, id, level, inLog)
  if inLog and GetQuestLogRewardXP then
    local ok, xp = pcall(GetQuestLogRewardXP, id)
    xp = ok and Public(xp)
    if type(xp) == "number" and xp > 0 then return xp end
  end
  local row = xpDB[id]
  if type(row) == "table" and type(row[1]) == "number" and type(row[2]) == "number" and row[1] > 0 and row[2] > 0 then
    return AdjustedXP(row[2], row[1], level)
  end
end

-- Race masks reach past 32 bits, beyond what bit.band handles.
local function HasBit(mask, index)
  return floor(mask / 2 ^ (index - 1)) % 2 == 1
end

local function Bits(mask)
  local out, i = {}, 1
  while mask and mask > 0 do
    if mask % 2 == 1 then out[#out + 1] = i end
    mask, i = floor(mask / 2), i + 1
  end
  return out
end

local function AnyBit(mask, bits)
  if not mask or mask == 0 then return true end
  for _, b in ipairs(bits) do
    if HasBit(mask, b) then return true end
  end
  return false
end

local function HiddenQuests()
  local corrections = Module("QuestieCorrections")
  return corrections and corrections.hiddenQuests or {}
end

local function GroupDone(group)
  for _, p in ipairs(group or {}) do
    if p < 0 then
      if not Done(-p) then return false end
    elseif not Done(p) then
      -- Questie counts a prerequisite as met when one of its exclusive alternatives was done instead.
      local alt = DB().Quest.Get(p, "exclusiveTo")
      local any = false
      for _, x in ipairs(alt or {}) do any = any or Done(x) end
      if not any then return false end
    end
  end
  return true
end

local function SingleDone(single)
  if not (single and single[1]) then return true end
  for _, p in ipairs(single) do
    if Done(p) then return true end
  end
  return false
end

-- First known name among the NPCs, objects and items that start or finish a quest.
local function Giver(who)
  local lib = DB()
  for i, entity in ipairs({ lib.Npc, lib.Object, lib.Item }) do
    for _, id in ipairs(who and who[i] or {}) do
      local name = entity.Get(id, "name")
      if name then return name, i, id end
    end
  end
end
NS.Giver = Giver

-- Factions that can talk to whoever gives the quest; objects and items serve both.
local function FriendlyTo(who)
  local npcs = who and who[1]
  if not (npcs and npcs[1]) then return "AH" end
  local out = ""
  for _, id in ipairs(npcs) do
    local f = DB().Npc.Get(id, "friendlyToFaction") or "AH"
    if f:find("A") and not out:find("A") then out = out .. "A" end
    if f:find("H") and not out:find("H") then out = out .. "H" end
  end
  return out
end

-- First zone where an NPC or object stands.
local function GiverZone(kind, id)
  local lib = DB()
  local entity = kind == 1 and lib.Npc or kind == 2 and lib.Object
  local spawns = entity and entity.Get(id, "spawns")
  for area in pairs(type(spawns) == "table" and spawns or {}) do
    if type(area) == "number" and area > 0 then return area end
  end
end
NS.GiverZone = GiverZone

-- Map positions (0-1) of an NPC or object on a given uiMap.
function NS.SpotsOn(kind, id, map)
  local lib = DB()
  local entity = kind == 1 and lib.Npc or kind == 2 and lib.Object
  local spawns = entity and entity.Get(id, "spawns")
  local out = {}
  for area, points in pairs(type(spawns) == "table" and spawns or {}) do
    if NS.MapOfArea(area) == map then
      for _, p in ipairs(type(points) == "table" and points or {}) do
        if type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 and p[2] >= 0 then
          out[#out + 1] = { x = p[1] / 100, y = p[2] / 100 }
        end
      end
    end
  end
  return out
end

local function Settings()
  ChangaDB = ChangaDB or {}
  ChangaDB.below = ChangaDB.below or 3
  ChangaDB.above = ChangaDB.above or 4
  return ChangaDB
end
NS.Settings = Settings

function NS.Sections() return sections end
function NS.Range() return rangeLow, rangeHigh end
function NS.Building() return building end
function NS.Dirty() return dirty end

-- UI parts register here; (event, ...) is "built", "items", "log".
function NS.Listen(f) listeners[#listeners + 1] = f end
local function Notify(what, ...)
  for _, f in ipairs(listeners) do f(what, ...) end
end

local function BuildList()
  if building or not DB() then return end
  building, dirty = true, false
  Notify("building")
  local lib = DB()
  local ids = lib.Quest.GetAllIds()
  local s = Settings()
  local level = Public(UnitLevel("player")) or 1
  local raceID = Public(select(3, UnitRace("player")))
  local classID = Public(select(3, UnitClass("player")))
  local green = Public(GetQuestGreenRange and GetQuestGreenRange()) or 8
  local low = math.max(level - s.below, level - green)
  local high = level + s.above
  rangeLow, rangeHigh = low, high
  local hidden, xpDB, dungeons = HiddenQuests(), XPTable(), Dungeons()
  local masks = lib.Enum and lib.Enum.factionRaceMasks or {}
  local allianceBits, hordeBits = Bits(masks.Alliance), Bits(masks.Horde)

  local altDungeon = {}
  for area, d in pairs(dungeons) do
    for _, alt in ipairs(type(d) == "table" and d[2] or {}) do altDungeon[alt] = area end
  end

  local byKey, crowd = {}, {}

  local function SectionFor(id, area, giverKind, giverID)
    local extra = DUNGEON_QUESTS[id]
    if type(extra) == "string" then return "x:" .. extra, extra, true end
    if type(extra) == "number" then area = extra end
    if area and area < 0 then area = giverID and GiverZone(giverKind, giverID) end
    if not area or area == 0 then return "z:0", "?", false end
    local dungeon = dungeons[area] and area or altDungeon[area]
    if dungeon then
      return "d:" .. dungeon, AreaName(dungeon) or dungeons[dungeon][1], true, dungeon
    end
    area = ParentZone(area) or area
    return "z:" .. area, AreaName(area) or tostring(area), false, area
  end

  local function Consider(id)
    if hidden[id] then return end
    local quest = lib.Quest
    local area = quest.Get(id, "zoneOrSort") or 0

    -- A zone where the Alliance has quests, at any level, is a contested one.
    if area > 0 and not dungeons[area] and not altDungeon[area] and not DUNGEON_QUESTS[id] then
      local races = quest.Get(id, "requiredRaces")
      local friendly = FriendlyTo(quest.Get(id, "startedBy"))
      local zone = ParentZone(area) or area
      local c = crowd[zone] or { alliance = 0, horde = 0 }
      crowd[zone] = c
      if friendly:find("A") and AnyBit(races, allianceBits) then c.alliance = c.alliance + 1 end
      if friendly:find("H") and AnyBit(races, hordeBits) then c.horde = c.horde + 1 end
    end

    -- What's already in the log shows even above the range; nothing gray does.
    local questLevel = quest.Get(id, "questLevel")
    if type(questLevel) ~= "number" or questLevel < low then return end
    local inLog = OnQuest(id)
    if questLevel > high and not inLog then return end
    local v = quest.GetAll(id, FIELDS)
    if not v or not v[1] then return end

    if not inLog then
      if (v[2] or 0) > level then return end
      if v[11] and v[11] > 0 and v[11] < level then return end
      if type(v[10]) == "table" and v[10][1] then return end
      if v[4] and v[4] > 0 and raceID and not HasBit(v[4], raceID) then return end
      if v[5] and v[5] > 0 and classID and not HasBit(v[5], classID) then return end
      if Done(id) then return end
      if not GroupDone(v[6]) or not SingleDone(v[7]) then return end
      for _, x in ipairs(v[8] or {}) do
        if Done(x) or OnQuest(x) then return end
      end
    end
    local giver, giverKind, giverID = Giver(v[9])
    if not giver and not inLog then return end

    local key, title, dungeon, sectionArea = SectionFor(id, area, giverKind, giverID)
    local sec = byKey[key]
    if not sec then
      sec = { key = key, title = title, dungeon = dungeon, area = sectionArea, quests = {}, xp = 0 }
      if dungeon and sectionArea then
        sec.alts = type(dungeons[sectionArea]) == "table" and dungeons[sectionArea][2] or nil
        sec.parent = type(dungeons[sectionArea]) == "table" and dungeons[sectionArea][3] or nil
      end
      byKey[key] = sec
    end
    local xp = QuestXP(xpDB, id, level, inLog)
    local prev = v[7] and v[7][1] or v[6] and v[6][1]
    sec.quests[#sec.quests + 1] = { id = id, name = v[1], level = questLevel, xp = xp, giver = giver,
      giverKind = giverKind, giverID = giverID, req = v[2], prev = prev and math.abs(prev) or nil }
    sec.xp = sec.xp + (xp or 0)
  end

  local i = 1
  local function Step()
    local stop = math.min(i + SLICE - 1, #ids)
    for n = i, stop do
      local ok, err = pcall(Consider, ids[n])
      if not ok and not ChangaDB.quietErrors then
        ChangaDB.quietErrors = true
        Print("|cffff4040error leyendo " .. tostring(ids[n]) .. ":|r " .. tostring(err))
      end
    end
    i = stop + 1
    if i <= #ids then
      C_Timer.After(0, Step)
      return
    end
    local list = {}
    for _, sec in pairs(byKey) do
      sec.crowd = not sec.dungeon and sec.area and crowd[sec.area] or nil
      table.sort(sec.quests, function(a, b)
        if (a.xp ~= nil) ~= (b.xp ~= nil) then return a.xp ~= nil end
        if a.xp and a.xp ~= b.xp then return a.xp > b.xp end
        if a.level ~= b.level then return a.level > b.level end
        return a.id < b.id
      end)
      sec.minLevel, sec.maxLevel = nil, nil
      for _, q in ipairs(sec.quests) do
        sec.minLevel = math.min(sec.minLevel or q.level, q.level)
        sec.maxLevel = math.max(sec.maxLevel or q.level, q.level)
      end
      sec.map = not sec.dungeon and NS.MapOfArea(sec.area) or nil
      list[#list + 1] = sec
    end
    table.sort(list, function(a, b)
      if a.xp ~= b.xp then return a.xp > b.xp end
      if #a.quests ~= #b.quests then return #a.quests > #b.quests end
      return a.title < b.title
    end)
    sections, building = list, false
    if dirty then
      C_Timer.After(0, BuildList)
    else
      Notify("built")
      NS.Items.Build()
    end
  end
  Step()
end
NS.BuildList = BuildList

local function QueueRebuild()
  dirty = true
  if not NS.Wanted() or rebuildQueued then return end
  rebuildQueued = true
  C_Timer.After(REBUILD_DELAY, function()
    rebuildQueued = false
    BuildList()
  end)
end

-- Whether anybody is looking at the list right now: the panel or the dungeon tracker.
function NS.Wanted()
  return (NS.UI and NS.UI.IsShown()) or (NS.Tracker and NS.Tracker.Active()) or false
end

function NS.Ensure()
  if dirty and not building then BuildList() end
end

function NS.Invalidate()
  dirty = true
end

function NS.LevelColor(level)
  local c = GetQuestDifficultyColor and GetQuestDifficultyColor(level)
  if not c then return "ffffff" end
  return string.format("%02x%02x%02x", floor(c.r * 255), floor(c.g * 255), floor(c.b * 255))
end

function NS.Number(n)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

-- Alliance crest and the share of the zone's quests they can take, colored by how contested that makes it.
function NS.CrowdText(c)
  if not c or c.alliance + c.horde == 0 then return nil end
  local share = c.alliance / (c.alliance + c.horde)
  local color = share <= CALM and "40ff40" or share >= CROWDED and "ff4040" or "ffd100"
  return NS.ICON_ALLIANCE .. " |cff" .. color .. floor(share * 100 + 0.5) .. "%|r"
end

function NS.Section(key)
  for _, sec in ipairs(sections) do
    if sec.key == key then return sec end
  end
end

-- Section matching the instance the player stands in.
function NS.SectionHere()
  local inInstance = Public(IsInInstance and IsInInstance())
  if not inInstance then return nil end
  local ok, name, _, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
  if not ok then return nil end
  name, instanceID = Public(name), Public(instanceID)
  local area = instanceID and NS.AreaOfInstance(instanceID)
  for _, sec in ipairs(sections) do
    if sec.dungeon and ((area and sec.area == area) or (name and sec.title == name)) then return sec end
  end
end

-- Where somebody stands, as text: "Zone" or "adentro de Dungeon".
function NS.Where(kind, id)
  local area = id and GiverZone(kind, id)
  if not area then return nil, nil end
  local dungeons = Dungeons()
  local d = dungeons[area] and area or nil
  if not d then
    for key, entry in pairs(dungeons) do
      for _, alt in ipairs(type(entry) == "table" and entry[2] or {}) do
        if alt == area then d = key end
      end
    end
  end
  if d then return "adentro de " .. (AreaName(d) or dungeons[d][1]), d end
  local zone = ParentZone(area) or area
  return AreaName(zone) or AreaName(area) or tostring(area), zone
end

-- Everything the detail panel shows for one quest.
function NS.QuestDetail(id)
  local lib = DB()
  local v = lib.Quest.GetAll(id, { "name", "requiredLevel", "questLevel", "objectivesText", "startedBy", "finishedBy",
    "preQuestSingle", "preQuestGroup" })
  if not v then return nil end
  local out = { id = id, name = v[1], req = v[2], level = v[3] }
  out.objective = type(v[4]) == "table" and table.concat(v[4], "\n") or nil
  out.giver, out.giverKind, out.giverID = Giver(v[5])
  out.giverWhere = NS.Where(out.giverKind, out.giverID)
  out.taker, out.takerKind, out.takerID = Giver(v[6])
  out.takerWhere = NS.Where(out.takerKind, out.takerID)
  local prev = v[7] and v[7][1] or v[8] and v[8][1]
  if prev then
    prev = math.abs(prev)
    out.prev, out.prevName = prev, lib.Quest.Get(prev, "name")
  end
  out.rewards = NS.Items.Rewards(id)
  if OnQuest(id) and GetQuestLogRewardMoney then
    local ok, money = pcall(GetQuestLogRewardMoney, id)
    money = ok and Public(money)
    if type(money) == "number" and money > 0 then out.money = money end
  end
  return out
end

-- Item index: who drops which piece of equipment, and which items reward which quest.
-- Built in slices off the first list, since it reads every item in the database.
local Items = { byNpc = {}, drops = {}, rewards = {}, ready = false, building = false, bosses = {} }
NS.Items = Items

function Items.Build()
  if Items.ready or Items.building or not DB() then return end
  Items.building = true
  local lib = DB()
  local ids = lib.Item.GetAllIds()
  local i = 1
  local function Step()
    local stop = math.min(i + ITEM_SLICE - 1, #ids)
    for n = i, stop do
      local id = ids[n]
      local ok, v = pcall(lib.Item.GetAll, id, { "class", "npcDrops", "questRewards" })
      if ok and v then
        if (v[1] == 2 or v[1] == 4) and type(v[2]) == "table" and v[2][1] then
          Items.drops[id] = #v[2]
          for _, npc in ipairs(v[2]) do
            local list = Items.byNpc[npc]
            if not list then list = {} Items.byNpc[npc] = list end
            list[#list + 1] = id
          end
        end
        if type(v[3]) == "table" then
          for _, q in ipairs(v[3]) do
            local list = Items.rewards[q]
            if not list then list = {} Items.rewards[q] = list end
            list[#list + 1] = id
          end
        end
      end
    end
    i = stop + 1
    if i <= #ids then
      C_Timer.After(0, Step)
      return
    end
    Items.ready, Items.building = true, false
    Notify("items")
  end
  Step()
end

function Items.Rewards(questID)
  return Items.rewards[questID] or {}
end

-- Creatures of a dungeon with loot of their own, by level. Cached per section.
function Items.Bosses(sec)
  if not Items.ready or not sec.dungeon or not sec.area then return nil end
  if Items.bosses[sec.key] then return Items.bosses[sec.key] end
  local lib = DB()
  local areas = { [sec.area] = true }
  for _, alt in ipairs(sec.alts or {}) do areas[alt] = true end
  local out = {}
  for npc, items in pairs(Items.byNpc) do
    local spawns = lib.Npc.Get(npc, "spawns")
    local here = false
    for area in pairs(type(spawns) == "table" and spawns or {}) do
      if areas[area] then here = true break end
    end
    if here then
      local own, shared = {}, {}
      for _, id in ipairs(items) do
        if (Items.drops[id] or 99) <= SHARED_DROP then own[#own + 1] = id else shared[#shared + 1] = id end
      end
      if #own >= OWN_LOOT then
        table.sort(own)
        table.sort(shared)
        for _, id in ipairs(shared) do own[#own + 1] = id end -- the creature's own pieces first, world drops after
        out[#out + 1] = { id = npc, name = lib.Npc.Get(npc, "name") or tostring(npc),
          level = lib.Npc.Get(npc, "maxLevel") or 0, loot = own }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.level ~= b.level then return a.level < b.level end
    return a.name < b.name
  end)
  Items.bosses[sec.key] = out
  return out
end

-- Item names from the database, for the search; the client's own info comes later and async.
function Items.Name(id)
  return DB().Item.Get(id, "name")
end

SLASH_CHANGA1 = "/changa"
SLASH_CHANGA2 = "/changas"
SlashCmdList.CHANGA = function(msg)
  msg = strtrim(msg or "")
  local below, above = msg:match("^%-?(%d+)%s+%+?(%d+)$")
  if msg == "" then
    NS.UI.Toggle()
  elseif msg == "tracker" then
    NS.Tracker.Toggle()
  elseif below then
    local s = Settings()
    s.below, s.above = tonumber(below), tonumber(above)
    local level = Public(UnitLevel("player")) or 1
    Print((level - s.below) .. " a " .. (level + s.above))
    dirty = true
    NS.UI.Show()
    BuildList()
  else
    NS.UI.Show()
    NS.UI.Search(msg)
  end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, arg)
  if event == "ADDON_LOADED" then
    if arg ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    Settings().quietErrors = nil
    for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "PLAYER_LEVEL_UP", "QUEST_LOG_UPDATE" }) do
      self:RegisterEvent(e)
    end
    return
  end
  if event == "QUEST_LOG_UPDATE" then
    if not building then Notify("log") end
  else
    QueueRebuild()
  end
end)
