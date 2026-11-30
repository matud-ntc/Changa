-- Simulated WoW client: loads the real QuestieDB (Forever files of its TOC) and the character from Ficha's SavedVariables.
-- luajit test/wow.lua  (from ~/dev/Changa)
local ADDONS = os.getenv("HOME") .. "/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
local FICHA = os.getenv("HOME") .. "/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/WTF/Account/137685858#1/SavedVariables/Ficha.lua"

sim = { timers = {}, frames = {}, printed = {} }

-- Character from Ficha
local env = {}
assert(loadfile(FICHA, "t", env))()
local F = env.FichaDB
local C = F.chars[F.last]
sim.char = C
local done, log = {}, {}
for _, id in ipairs(C.quests.done) do done[id] = true end
for _, q in ipairs(C.quests.log) do log[q.id] = q end
sim.done, sim.log = done, log
local RACES = { Human = 1, Orc = 2, Dwarf = 3, NightElf = 4, Scourge = 5, Tauren = 6, Gnome = 7, Troll = 8 }
local CLASSES = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }

-- Secret values: the sim marks some as secret to check they don't break anything.
local secrets = setmetatable({}, { __mode = "k" })
function sim.Secret(v) local t = { v = v } secrets[t] = true return t end
function issecretvalue(v) return type(v) == "table" and secrets[v] == true end

local function noop() end
local Widget = {}
-- Unknown methods (Capitalized) do nothing; unknown fields are nil, as on real frames.
Widget.__index = function(t, k)
  if Widget[k] then return Widget[k] end
  if type(k) == "string" and k:match("^%u") then return noop end
end
local function NewWidget(kind, name, parent)
  local w = setmetatable({ kind = kind, scripts = {}, shown = true, text = "", children = {}, parent = parent, events = {} }, Widget)
  if name then _G[name] = w end
  sim.frames[#sim.frames + 1] = w
  return w
end
function Widget:SetScript(k, f) self.scripts[k] = f end
function Widget:HookScript(k, f)
  local old = self.scripts[k]
  self.scripts[k] = function(...) if old then old(...) end f(...) end
end
function Widget:GetScript(k) return self.scripts[k] end
function Widget:Show() local was = self.shown self.shown = true if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function Widget:Hide() local was = self.shown self.shown = false if was and self.scripts.OnHide then self.scripts.OnHide(self) end end
function Widget:SetShown(v) if v then self:Show() else self:Hide() end end
function Widget:IsShown() return self.shown end
function Widget:IsVisible() local w = self while w do if not w.shown then return false end w = w.parent end return true end
function Widget:SetText(t) self.text = t == nil and "" or tostring(t)
  if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, true) end end
function Widget:GetText() return self.text end
function Widget:SetFormattedText(f, ...) self:SetText(f:format(...)) end
function Widget:CreateFontString() local fs = NewWidget("FontString", nil, self) return fs end
function Widget:CreateTexture() return NewWidget("Texture", nil, self) end
function Widget:CreateAnimationGroup() return NewWidget("AnimationGroup", nil, self) end
function Widget:CreateAnimation(kind) return NewWidget(kind or "Animation", nil, self) end
function Widget:GetFrameLevel() return 1 end
function Widget:RegisterEvent(e) self.events[e] = true end
function Widget:UnregisterEvent(e) self.events[e] = nil end
function Widget:SetEnabled(v) self.enabled = v end
function Widget:Click(button) if self.scripts.OnClick then self.scripts.OnClick(self, button or "LeftButton") end end
function Widget:SetHeight(h) self.height = h end
function Widget:GetHeight() return self.height or 0 end
function Widget:SetWidth(w) self.width = w end
function Widget:GetWidth() return self.width or 0 end
function Widget:SetSize(w, h) self.width, self.height = w, h end
function Widget:SetPoint(...) self.point = { ... } end
function Widget:GetVerticalScroll() return 0 end
function Widget:SetScrollChild(c) self.child = c end
function Widget:GetName() return nil end
function Widget:GetParent() return self.parent end
function Widget:SetTexture(t) self.texture = t end
function Widget:GetTexture() return self.texture end
function Widget:SetTextColor(r, g, b) self.color = { r, g, b } end
function Widget:SetBackdrop(b) self.backdrop = b end
function Widget:SetBackdropColor(r, g, b, a) self.bg = { r, g, b, a } end
function Widget:SetBackdropBorderColor(r, g, b) self.border = { r, g, b } end
function Widget:GetStringHeight() local _, n = (self.text or ""):gsub("\n", "") return 14 * (n + 1) end
function Widget:SetFrameStrata(s) self.strata = s end
function Widget:GetFrameStrata() return self.strata or "MEDIUM" end
function Widget:SetScale(s) self.scale = s end
function Widget:GetPoint() local p = self.point or {} return p[1], p[2], p[3], p[4], p[5] end
function Widget:ClearAllPoints() self.point = nil end
function CreateFrame(kind, name, parent, template) local w = NewWidget(kind, name, parent) w.template = template return w end
BackdropTemplateMixin = {}
CreateFont = function(name) return NewWidget("Font", name) end
function sim.Fire(event, ...)
  for _, w in ipairs(sim.frames) do
    if w.events[event] and w.scripts.OnEvent then w.scripts.OnEvent(w, event, ...) end
  end
end

UIParent = NewWidget("Frame", "UIParent")
UISpecialFrames = {}
SlashCmdList = {}
tinsert, tremove, wipe = table.insert, table.remove, function(t) for k in pairs(t) do t[k] = nil end return t end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
format = string.format
BreakUpLargeNumbers = function(n) local s = tostring(n) local r repeat s, r = s:gsub("^(%d+)(%d%d%d)", "%1,%2") until r == 0 return s end
function print(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end sim.printed[#sim.printed + 1] = table.concat(t, " ") io.stderr:write(table.concat(t, " "), "\n") end
GetLocale = function() return "enUS" end
GetBuildInfo = function() return "1.60.1", "70291", "Nov 2026", 16001 end
WOW_PROJECT_ID, WOW_PROJECT_CLASSIC = 2, 2
UnitFactionGroup = function() return "Horde", "Horde" end
UnitLevel = function() return C.level end
UnitRace = function() return C.race, C.race, RACES[C.race] end
UnitClass = function() return C.class, C.class, CLASSES[C.class] end
GetMaxPlayerLevel = function() return 60 end
UnitClassBase = function() return C.class, CLASSES[C.class] end
UnitRaceBase = function() return C.race, RACES[C.race] end
GetQuestGreenRange = function() return sim.Secret(8) end -- a secret on purpose
InCombatLockdown = function() return false end
-- Instance: sim.instance = { name =, id = } puts the character inside one.
sim.instance = nil
IsInInstance = function() if sim.instance then return true, "party" end return false, "none" end
GetInstanceInfo = function()
  if sim.instance then return sim.instance.name, "party", 1, "Normal", 5, 0, false, sim.instance.id, 5 end
  return C.zone, "none", 0, "", 0, 0, false, 0, 0
end
sim.target = nil -- { name =, dead = }
UnitName = function(unit) if unit == "target" then return sim.target and sim.target.name end return C.name or "Dalsev" end
UnitIsDead = function(unit) return unit == "target" and sim.target and sim.target.dead or false end
SetPortraitTexture = function(tex, unit) tex.portrait = unit end
GetRealZoneText = function() return C.zone end
GetTime = function() return os.clock() end
C_Seasons = { GetActiveSeason = function() return 0 end, HasActiveSeason = function() return false end }
C_AddOns = { IsAddOnLoaded = function(n) return sim.loaded[n] or false end }
sim.loaded = {}
C_Timer = { After = function(_, f) sim.timers[#sim.timers + 1] = f end }
function sim.RunTimers()
  local n = 0
  while #sim.timers > 0 do
    local list = sim.timers
    sim.timers = {}
    for _, f in ipairs(list) do f() n = n + 1 end
  end
  return n
end
C_QuestLog = {
  IsQuestFlaggedCompleted = function(id) return done[id] == true end,
  IsOnQuest = function(id) return log[id] ~= nil end,
  IsComplete = function(id) return log[id] ~= nil and log[id].complete == true end,
  GetTitleForQuestID = function(id) return log[id] and log[id].title end,
  -- Objectives of a quest in the log: sim.objectives[id] = { { text =, finished = }, ... }
  GetQuestObjectives = function(id) return sim.objectives[id] or {} end,
}
sim.objectives = {}
GetQuestLogRewardXP = function() return 0 end
GetQuestLogRewardMoney = function(id) return sim.money and sim.money[id] or 0 end
GetCoinTextureString = function(c) return string.format("%dg %ds %dc", math.floor(c / 10000), math.floor(c / 100) % 100, c % 100) end
GameTooltip = NewWidget("GameTooltip", "GameTooltip")
GameTooltip.lines = {}
function GameTooltip:SetOwner() self.lines = {} end
function GameTooltip:AddLine(t) self.lines[#self.lines + 1] = t end
function GameTooltip:AddDoubleLine(a, b) self.lines[#self.lines + 1] = a .. " | " .. b end
function GameTooltip:SetText(t) self.lines = { t } end
function GameTooltip:SetItemByID(id) self.lines = { "item:" .. id } self.item = id end

-- Items: the client knows an item only after it's asked once (GET_ITEM_INFO_RECEIVED), like the real one.
sim.knownItems = {}
ITEM_QUALITY_COLORS = { [0] = { hex = "|cff9d9d9d" }, { hex = "|cffffffff" }, { hex = "|cff1eff00" }, { hex = "|cff0070dd" }, { hex = "|cffa335ee" } }
INVTYPE_CLOAK, INVTYPE_CHEST, INVTYPE_ROBE, INVTYPE_FEET, INVTYPE_WRIST, INVTYPE_SHIELD = "Back", "Chest", "Chest", "Feet", "Wrist", "Off Hand"
GetItemInfo = function(id)
  if not sim.knownItems[id] then sim.knownItems[id] = "asked" return nil end
  if sim.knownItems[id] == "asked" then return nil end
  local it = sim.knownItems[id]
  return it.name, "|cff0070dd|Hitem:" .. id .. "|h[" .. it.name .. "]|h|r", it.quality, 30, 25, it.kind, it.sub, 1, it.slot, 135000 + id
end
function sim.ReceiveItem(id, quality, slot, sub)
  sim.knownItems[id] = { name = LibQuestieDB.Item.Get(id, "name"), quality = quality or 2, kind = "Armor", sub = sub or "Cloth", slot = slot or "INVTYPE_CHEST" }
  sim.Fire("GET_ITEM_INFO_RECEIVED", id, true)
end
C_Item = { GetItemInfo = GetItemInfo, GetItemIconByID = function(id) return 135000 + id end }

-- Area names from QuestieDB's own zone enum, like the client's C_Map.GetAreaInfo.
local areaNames = {}
-- Map art: sim.mapArt[uiMapID] = true gives that map 12 tiles like an outdoor zone.
sim.mapArt = {}
C_Map = {
  GetAreaInfo = function(a) return areaNames[a] end,
  GetMapArtLayers = function(map)
    if not sim.mapArt[map] then return {} end
    return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256, minScale = 1, maxScale = 1 } }
  end,
  GetMapArtLayerTextures = function(map)
    if not sim.mapArt[map] then return {} end
    local t = {} for i = 1, 12 do t[i] = 100000 + map * 100 + i end return t
  end,
  SetUserWaypoint = function(p) sim.waypoint = p end,
}
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, x = x, y = y } end }
C_SuperTrack = { SetSuperTrackedUserWaypoint = function(v) sim.superTracked = v end }
WorldMapFrame = NewWidget("Frame", "WorldMapFrame")
function WorldMapFrame:SetMapID(m) self.mapID = m end
WorldMapFrame:Hide()
ShowUIPanel = function(f) f:Show() end

-- LuaJIT caps a function at 65536 constants and the NPC table passes it; WoW's Lua doesn't. Decode it in pieces.
local rawLoadstring = loadstring
function loadstring(src, name)
  local chunk, err = rawLoadstring(src, name)
  if chunk or not tostring(err):find("constants") then return chunk, err end
  local body = src:match("^%s*return%s*(%b{})%s*$")
  assert(body, err)
  local lines, out = {}, {}
  for line in body:sub(2, -2):gmatch("[^\n]+") do
    lines[#lines + 1] = line
    if #lines >= 2000 and line:match("},%s*$") then
      for k, v in pairs(assert(rawLoadstring("return {" .. table.concat(lines, "\n") .. "}"))()) do out[k] = v end
      lines = {}
    end
  end
  for k, v in pairs(assert(rawLoadstring("return {" .. table.concat(lines, "\n") .. "}"))()) do out[k] = v end
  return function() return out end
end

-- Load the Forever entries of an addon's TOC.
local function LoadToc(dir, toc, name, ns)
  local skip = { "AllowLoadGameType", "l10n\\" }
  for line in io.lines(dir .. "/" .. toc) do
    line = line:gsub("\r", "")
    if line ~= "" and not line:match("^#") and not line:match("%.xml") then
      local file, cond = line:match("^(%S+)%s*(.*)$")
      local ok = not cond:find("AllowLoadGameType") and not file:find("^l10n")
      if ok then
        local chunk = assert(loadfile(dir .. "/" .. file:gsub("\\", "/")))
        chunk(name, ns)
      end
    end
  end
  sim.loaded[name] = true
end
sim.LoadToc = LoadToc

local t0 = os.clock()
-- The installed QuestieDB is "baked" (data in its TOC metadata): load a "source" checkout of the same version.
LoadToc(os.getenv("QUESTIEDB_SRC") or (os.getenv("HOME") .. "/dev/QuestieDB-src"), "QuestieDB.toc", "QuestieDB", {})
for k, v in pairs(LibQuestieDB.Enum.zoneIDs) do
  if not areaNames[v] then
    areaNames[v] = k:gsub("_", " "):lower():gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)
  end
end
io.stderr:write(string.format("QuestieDB cargada en %.1fs\n", os.clock() - t0))

-- Questie's ZoneDB, as the game builds it from the same support data.
local zoneSupport = LibQuestieDB.Support.Get("ZoneDB")
local ZoneDB = {}
function ZoneDB:GetDungeons() return zoneSupport.private.dungeons end
function ZoneDB.IsDungeonZone(a) return zoneSupport.private.dungeons[a] ~= nil end
local parents = load(zoneSupport.private.subZoneToParentZone)()
for k, v in pairs(load(zoneSupport.private.subZoneToParentZoneOverride)()) do parents[k] = v end
function ZoneDB:GetParentZoneId(a) return parents[a] end
local uiMaps = load(zoneSupport.private.areaIdToUiMapId)()
for k, v in pairs(load(zoneSupport.private.areaIdToUiMapIdOverride)()) do uiMaps[k] = v end
function ZoneDB:GetUiMapIdByAreaId(a) return uiMaps[a] end
ZoneDB.instanceIdToAreaId = zoneSupport.instanceIdToAreaId
QuestieLoader = { ImportModule = function(_, name)
  if name == "ZoneDB" then return ZoneDB end
  if name == "QuestieCorrections" then return { hiddenQuests = {} } end
end }
