local addonName, NS = ...

local WIDTH, HEIGHT = 860, 620
local MIN_WIDTH, MIN_HEIGHT = 700, 500
local TOP = 34               -- search, title, range
local PAD = 10
local CARD_HEIGHT, CARD_MIN_WIDTH, CARD_GAP = 100, 320, 8
local HEADER_HEIGHT = 58     -- zone name, levels, tabs
local LIST_WIDTH = 300
local QUEST_ROW, CHAIN_ROW = 50, 18
local BOSS_ROW, LOOT_ROW = 46, 42
local REWARD_WIDTH, REWARD_HEIGHT = 170, 42
local SCROLLBAR = 22
local MAP_ASPECT = 1002 / 668

local Public, Number, LevelColor = NS.Public, NS.Number, NS.LevelColor

local TEX = {
  available = "Interface\\GossipFrame\\AvailableQuestIcon",
  inLog = "Interface\\GossipFrame\\IncompleteQuestIcon",
  ready = "Interface\\GossipFrame\\ActiveQuestIcon",
  skull = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
  map = "Interface\\Icons\\INV_Misc_Map_01",
  back = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up",
  backDown = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down",
  alliance = "Interface\\FriendsFrame\\PlusManz-Alliance",
  horde = "Interface\\FriendsFrame\\PlusManz-Horde",
  parchment = "Interface\\QuestFrame\\QuestBG",
  pin = "Interface\\GossipFrame\\AvailableQuestIcon",
  xp = "Interface\\Icons\\INV_Misc_Book_09",
  itemMissing = "Interface\\Icons\\INV_Misc_QuestionMark",
}

local BACKDROP_WINDOW = {
  bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
  edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
  insets = { left = 6, right = 6, top = 6, bottom = 6 },
}
local BACKDROP_PANE = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local BACKDROP_FLAT = { bgFile = "Interface\\Buttons\\WHITE8x8" }

local panel
local view = "grid"        -- "grid" | "detail"
local current               -- section open in the detail view
local tab = "quests"        -- "quests" | "bosses" | "map"
local selectedQuest, selectedBoss
local artCache = {}         -- uiMapID -> { tiles = {...}, w, h } or false

local function Font(name, fallback)
  return _G[name] or _G[fallback] or GameFontNormal
end

-- Headers of the parchment page: the quest title's face, a size down. Keeps the title font if the file isn't there.
local headerFont
local function HeaderFont()
  if headerFont then return headerFont end
  headerFont = CreateFont and CreateFont("ChangaHeaderFont") or nil
  if not headerFont then return Font("QuestTitleFont", "GameFontNormalLarge") end
  headerFont:SetFontObject(Font("QuestTitleFont", "GameFontNormalLarge"))
  pcall(headerFont.SetFont, headerFont, "Fonts\\MORPHEUS.TTF", 15, "")
  return headerFont
end

local function Backdrop(f, backdrop, r, g, b, a, er, eg, eb)
  if not f.SetBackdrop then return end
  f:SetBackdrop(backdrop)
  if r then f:SetBackdropColor(r, g, b, a or 1) end
  if er and f.SetBackdropBorderColor then f:SetBackdropBorderColor(er, eg, eb) end
end

local function Frame(kind, parent, backdrop, name)
  local f = CreateFrame(kind or "Frame", name, parent, backdrop and BackdropTemplateMixin and "BackdropTemplate" or nil)
  return f
end

local function Text(parent, font, layer)
  if type(font) == "string" then font = Font(font, "GameFontNormal") end
  local fs = parent:CreateFontString(nil, layer or "OVERLAY")
  fs:SetFontObject(font)
  fs:SetWordWrap(false)
  return fs
end

local function Icon(parent, tex, size, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  t:SetSize(size, size)
  t:SetTexture(tex)
  return t
end

local function Matches(query, ...)
  for i = 1, select("#", ...) do
    local text = select(i, ...)
    if text and tostring(text):lower():find(query, 1, true) then return true end
  end
  return false
end

local function RewardNames(q)
  local out = {}
  for _, id in ipairs(NS.Items.Rewards(q.id)) do out[#out + 1] = NS.Items.Name(id) end
  return table.concat(out, "|")
end

local function QuestMatches(query, q)
  if query == "" then return true end
  return Matches(query, q.name, q.giver, RewardNames(q))
end

local function Query()
  return (panel.search:GetText() or ""):lower()
end

-- The client knows the item (name, quality, icon, slot); until it answers, the database name in white.
local function ItemInfo(id)
  local get = C_Item and C_Item.GetItemInfo or GetItemInfo
  local name, _, quality, _, _, kind, subKind, _, slot, icon
  if get then
    local ok, a, b, c, d, e, f, g, h, i, j = pcall(get, id)
    if ok then name, quality, kind, subKind, slot, icon = Public(a), Public(c), Public(f), Public(g), Public(i), Public(j) end
  end
  if not icon then
    local iconOf = C_Item and C_Item.GetItemIconByID or GetItemIcon
    local ok, v = false, nil
    if iconOf then ok, v = pcall(iconOf, id) end
    icon = ok and Public(v) or nil
  end
  local color = "ffffff"
  if quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] then
    color = ITEM_QUALITY_COLORS[quality].hex and ITEM_QUALITY_COLORS[quality].hex:sub(5) or color
  elseif quality and GetItemQualityColor then
    local _, _, _, hex = GetItemQualityColor(quality)
    if hex then color = hex:sub(3) end
  end
  local where = slot and _G[slot] or nil
  local detail = where and (subKind and where .. ", " .. subKind or where) or subKind or kind
  return name or NS.Items.Name(id) or ("#" .. id), color, icon or TEX.itemMissing, detail or ""
end

local function ItemTooltip(owner, id)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  local ok = pcall(GameTooltip.SetItemByID, GameTooltip, id)
  if not ok then GameTooltip:SetText(NS.Items.Name(id) or tostring(id)) end
  GameTooltip:Show()
end

-- Cheap Upgrades' verdict for an item, the one its tooltip shows (CheapUpgrades:WatchedInfo). Returns nil
-- without the addon, for non-gear, or while the client hasn't loaded the item; else whether your class can
-- use it (class, armor, weapon, profession) and how much better or worse it is than what you wear.
local UNUSABLE = { unusable = true, noshots = true, armor = true }

local function Verdict(id)
  local cu = _G.CheapUpgrades
  if not (cu and cu.WatchedInfo) then return nil end
  local get = C_Item and C_Item.GetItemInfo or GetItemInfo
  local ok, _, link = pcall(get, id)
  link = ok and Public(link)
  if not link then return nil end
  local ok2, list = pcall(cu.WatchedInfo, cu, link)
  if not ok2 or type(list) ~= "table" or #list == 0 then return nil end
  local usable, gain, old = false, nil, nil
  for _, e in ipairs(list) do
    local i = e.info or {}
    if i.state and not UNUSABLE[i.state] then
      usable = true
      for _, p in ipairs(i.perSlot or { { gain = i.gain, old = i.old } }) do
        if p.gain and (not gain or p.gain > gain) then gain, old = p.gain, p.old end
      end
    end
  end
  return { usable = usable, gain = gain, old = old }
end

-- "+12%" in green, "-4%" in red; an empty slot is new.
local function PctText(v)
  if not (v and v.usable and v.gain) then return nil end
  if not v.old or v.old <= 0 then return v.gain > 0 and "|cff40ff40nuevo|r" or nil end
  local pct = v.gain / v.old * 100
  if pct >= 0.5 then return string.format("|cff40ff40+%d%%|r", math.floor(pct + 0.5)) end
  if pct <= -0.5 then return string.format("|cffff4040-%d%%|r", math.floor(-pct + 0.5)) end
  return "|cffaaaaaa0%|r"
end

local function Filtering()
  return _G.CheapUpgrades ~= nil and NS.Settings().usableOnly ~= false
end

-- With the filter on, only what your class can use; items not judged yet (not loaded, not gear) stay.
local function Keep(id)
  if not Filtering() then return true end
  local v = Verdict(id)
  return not v or v.usable
end

local function FactionOf(kind, id)
  if kind ~= 1 or not id then return nil end
  local f = NS.DB().Npc.Get(id, "friendlyToFaction")
  if f == "A" then return TEX.alliance elseif f == "H" then return TEX.horde end
end

local function State(q)
  if NS.Ready(q.id) then return TEX.ready, "PARA ENTREGAR" end
  if NS.OnQuest(q.id) then return TEX.inLog, "LA TENÉS" end
  return TEX.available, nil
end

-- Map art ---------------------------------------------------------------------------------------------

-- Tiles of a uiMap's first art layer; false when the client has none for it.
local function MapArt(map)
  if not map then return nil end
  if artCache[map] ~= nil then return artCache[map] or nil end
  local art = false
  if C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures then
    local ok, layers = pcall(C_Map.GetMapArtLayers, map)
    local layer = ok and type(layers) == "table" and layers[1]
    local ok2, tiles = false, nil
    if layer then ok2, tiles = pcall(C_Map.GetMapArtLayerTextures, map, 1) end
    if ok2 and type(tiles) == "table" and tiles[1] and type(layer.layerWidth) == "number" and layer.tileWidth then
      art = { tiles = tiles, w = layer.layerWidth, h = layer.layerHeight, tile = layer.tileWidth, tileH = layer.tileHeight }
    end
  end
  artCache[map] = art
  return art or nil
end

-- Draws a map's tiles inside `holder` at `scale`, anchored TOPLEFT at (ox, oy).
local function DrawArt(holder, art, scale, ox, oy)
  holder.tiles = holder.tiles or {}
  local cols = math.ceil(art.w / art.tile)
  for i, file in ipairs(art.tiles) do
    local t = holder.tiles[i]
    if not t then
      t = holder:CreateTexture(nil, "BACKGROUND")
      holder.tiles[i] = t
    end
    local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
    t:SetTexture(file)
    t:SetSize(art.tile * scale, art.tileH * scale)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", ox + col * art.tile * scale, oy - row * art.tileH * scale)
    t:Show()
  end
  for i = #art.tiles + 1, #holder.tiles do holder.tiles[i]:Hide() end
end

local function HideArt(holder)
  for _, t in ipairs(holder.tiles or {}) do t:Hide() end
end

-- Window -----------------------------------------------------------------------------------------------

local Refresh, Layout, ShowGrid, ShowDetail

local function SaveFrame()
  local point, _, rel, x, y = panel:GetPoint(1)
  if not point then return end
  NS.Settings().frame = { point = point, rel = rel, x = x, y = y, w = panel:GetWidth(), h = panel:GetHeight() }
end

local function Scroller(parent)
  local s = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  s:SetScript("OnMouseWheel", function(self, delta)
    local step = delta * 60
    local bar = self.ScrollBar
    if bar and bar.GetValue then
      bar:SetValue(bar:GetValue() - step)
    else
      local range = self:GetVerticalScrollRange() or 0
      self:SetVerticalScroll(math.max(0, math.min(range, (self:GetVerticalScroll() or 0) - step)))
    end
  end)
  s.content = CreateFrame("Frame", nil, s)
  s.content:SetSize(1, 1)
  s:SetScrollChild(s.content)
  return s
end

local function RedButton(parent, label, icon, width)
  local b = Frame("Button", parent, true)
  b:SetSize(width or 96, 24)
  Backdrop(b, BACKDROP_PANE, 0.45, 0.07, 0.07, 1, 0.8, 0.6, 0.3)
  b.label = Text(b, "GameFontHighlight")
  b.label:SetText(label)
  if icon then
    b.icon = Icon(b, icon, 16)
    b.icon:SetPoint("LEFT", 6, 0)
    b.label:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
  else
    b.label:SetPoint("CENTER")
  end
  b:SetHighlightTexture("Interface\\Buttons\\UI-Panel-Button-Highlight", "ADD")
  b.SetActive = function(self, on)
    if not self.SetBackdropColor then return end
    if on then self:SetBackdropColor(0.7, 0.12, 0.12, 1) else self:SetBackdropColor(0.35, 0.06, 0.06, 1) end
  end
  return b
end

local function Pane(parent)
  local p = Frame("Frame", parent, true)
  Backdrop(p, BACKDROP_PANE, 0.07, 0.05, 0.03, 0.9, 0.55, 0.45, 0.3)
  return p
end

local function CreatePanel()
  local f = Frame("Frame", UIParent, true, "ChangaFrame")
  local saved = NS.Settings().frame
  if saved and saved.w and saved.h then f:SetSize(saved.w, saved.h) else f:SetSize(WIDTH, HEIGHT) end
  if saved and saved.point then
    f:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x or 0, saved.y or 0)
  else
    f:SetPoint("CENTER")
  end
  Backdrop(f, BACKDROP_WINDOW, 1, 1, 1, 1)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT) elseif f.SetMinResize then f:SetMinResize(MIN_WIDTH, MIN_HEIGHT) end
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() SaveFrame() end)
  f:SetScript("OnSizeChanged", function() Layout() end)
  tinsert(UISpecialFrames, "ChangaFrame")

  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.close:SetPoint("TOPRIGHT", -2, -2)
  f.close:SetScript("OnClick", function() f:Hide() end)

  f.search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
  f.search:SetSize(220, 20)
  f.search:SetPoint("TOPLEFT", 16, -11)
  f.search:SetAutoFocus(false)
  f.search:HookScript("OnTextChanged", function() Refresh() end)

  f.title = Text(f, "GameFontNormalLarge")
  f.title:SetPoint("TOP", 0, -12)
  f.title:SetText("Changa")

  f.range = Text(f, "GameFontDisableSmall")
  f.range:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
  f.range:SetJustifyH("RIGHT")

  f.spinner = f:CreateTexture(nil, "OVERLAY")
  f.spinner:SetSize(16, 16)
  f.spinner:SetPoint("RIGHT", f.range, "LEFT", -8, 0)
  f.spinner:SetTexture("Interface\\COMMON\\StreamSpin")
  f.spinner:SetVertexColor(1, 0.82, 0)
  f.spin = f.spinner:CreateAnimationGroup()
  local spin = f.spin:CreateAnimation("Rotation")
  spin:SetDuration(1)
  spin:SetDegrees(-360)
  f.spin:SetLooping("REPEAT")
  f.spinner:Hide()

  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("TOPLEFT", PAD, -TOP)
  f.body:SetPoint("BOTTOMRIGHT", -PAD, PAD)

  -- Grid of zone cards
  f.grid = Scroller(f.body)
  f.grid:SetPoint("TOPLEFT", 0, 0)
  f.grid:SetPoint("BOTTOMRIGHT", -SCROLLBAR, 0)
  f.grid.cards = {}

  -- One zone: header, tabs, and the three tab bodies
  f.detail = CreateFrame("Frame", nil, f.body)
  f.detail:SetAllPoints()
  f.detail:Hide()
  local d = f.detail
  d.header = Pane(d)
  d.header:SetPoint("TOPLEFT", 0, 0)
  d.header:SetPoint("TOPRIGHT", 0, 0)
  d.header:SetHeight(HEADER_HEIGHT)
  d.back = CreateFrame("Button", nil, d.header)
  d.back:SetSize(26, 26)
  d.back:SetPoint("LEFT", 8, 0)
  d.back:SetNormalTexture(TEX.back)
  d.back:SetPushedTexture(TEX.backDown)
  d.back:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  d.back:SetScript("OnClick", function() ShowGrid() end)
  d.name = Text(d.header, "GameFontNormalHuge")
  d.name:SetPoint("TOPLEFT", d.back, "TOPRIGHT", 8, 2)
  d.levels = Text(d.header, "GameFontDisableSmall")
  d.levels:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 1, -2)
  d.crowd = Text(d.header, "GameFontHighlightSmall")
  d.crowd:SetPoint("LEFT", d.levels, "RIGHT", 10, 0)
  d.skull = Icon(d.header, TEX.skull, 20)
  d.skull:SetPoint("LEFT", d.name, "RIGHT", 6, 0)

  d.tabs = {}
  local function Tab(key, label, icon)
    local b = RedButton(d.header, label, icon)
    b:SetScript("OnClick", function() tab = key Refresh() end)
    d.tabs[key] = b
    return b
  end
  Tab("quests", "Misiones", TEX.available)
  Tab("bosses", "Jefes", TEX.skull)
  Tab("map", "Mapa", TEX.map)
  d.filter = RedButton(d.header, "Filtrar", nil, 110)
  d.filter:SetScript("OnClick", function()
    local s = NS.Settings()
    s.usableOnly = s.usableOnly == false
    Refresh()
  end)

  -- Quests tab: list on the left, parchment on the right
  d.quests = CreateFrame("Frame", nil, d)
  d.quests:SetPoint("TOPLEFT", d.header, "BOTTOMLEFT", 0, -6)
  d.quests:SetPoint("BOTTOMRIGHT", 0, 0)
  local qp = Pane(d.quests)
  qp:SetPoint("TOPLEFT", 0, 0)
  qp:SetPoint("BOTTOMLEFT", 0, 0)
  qp:SetWidth(LIST_WIDTH)
  d.questPane = qp
  qp.title = Text(qp, "GameFontNormalLarge")
  qp.title:SetPoint("TOPLEFT", 12, -10)
  qp.crowd = Text(qp, "GameFontHighlightSmall")
  qp.crowd:SetPoint("TOPRIGHT", -12, -12)
  qp.follow = RedButton(qp, "Seguir", nil, 70)
  qp.follow:SetPoint("TOPLEFT", qp.title, "BOTTOMLEFT", 0, -6)
  qp.follow:SetScript("OnClick", function()
    if selectedQuest and SlashCmdList.BAQUEANO then SlashCmdList.BAQUEANO(tostring(selectedQuest.id)) end
  end)
  qp.list = Scroller(qp)
  qp.list:SetPoint("TOPLEFT", 8, -66)
  qp.list:SetPoint("BOTTOMRIGHT", -SCROLLBAR - 4, 8)
  qp.list.rows = {}

  local page = Frame("Frame", d.quests, true)
  page:SetPoint("TOPLEFT", qp, "TOPRIGHT", 8, 0)
  page:SetPoint("BOTTOMRIGHT", 0, 0)
  Backdrop(page, BACKDROP_PANE, 0.78, 0.68, 0.5, 1, 0.5, 0.35, 0.15)
  page.art = page:CreateTexture(nil, "BACKGROUND", nil, 1)
  page.art:SetPoint("TOPLEFT", 3, -3)
  page.art:SetPoint("BOTTOMRIGHT", -3, 3)
  page.art:SetTexture(TEX.parchment)
  page.art:SetTexCoord(0.08, 0.66, 0.14, 0.82)
  page.art:SetAlpha(0.9)
  d.page = page
  page.scroll = Scroller(page)
  page.scroll:SetPoint("TOPLEFT", 14, -12)
  page.scroll:SetPoint("BOTTOMRIGHT", -SCROLLBAR - 6, 12)
  local c = page.scroll.content
  page.title = Text(c, Font("QuestTitleFont", "GameFontNormalLarge"))
  page.title:SetPoint("TOPLEFT", 0, 0)
  page.title:SetTextColor(0.25, 0.12, 0.02)
  page.title:SetWordWrap(true)
  page.title:SetJustifyH("LEFT")
  page.mapButton = CreateFrame("Button", nil, page)
  page.mapButton:SetSize(26, 26)
  page.mapButton:SetPoint("TOPRIGHT", -SCROLLBAR - 10, -10)
  page.mapButton:SetNormalTexture(TEX.map)
  page.mapButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  page.mapButton:SetScript("OnClick", function() if selectedQuest then NS.UI.ShowOnMap(selectedQuest) end end)
  page.level = Text(c, Font("QuestFontNormalSmall", "GameFontNormalSmall"))
  page.level:SetTextColor(0.3, 0.18, 0.05)
  page.level:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -4)
  page.crest = Icon(c, TEX.horde, 18)
  page.crest:SetPoint("LEFT", page.level, "RIGHT", 6, 0)
  page.lines = {}
  page.rewards = {}
  page.xp = Frame("Frame", c, true)
  page.xp:SetSize(110, 24)
  Backdrop(page.xp, BACKDROP_PANE, 0.42, 0.18, 0.62, 1, 0.75, 0.55, 0.9)
  page.xp.tag = Frame("Frame", page.xp, true)
  page.xp.tag:SetSize(22, 16)
  page.xp.tag:SetPoint("LEFT", 5, 0)
  Backdrop(page.xp.tag, BACKDROP_FLAT, 0.62, 0.35, 0.85, 1)
  page.xp.tagText = Text(page.xp.tag, "GameFontHighlightSmall")
  page.xp.tagText:SetPoint("CENTER")
  page.xp.tagText:SetText("XP")
  page.xp.text = Text(page.xp, "GameFontHighlight")
  page.xp.text:SetPoint("LEFT", page.xp.tag, "RIGHT", 6, 0)
  page.money = Frame("Frame", c, true)
  page.money:SetSize(90, 24)
  Backdrop(page.money, BACKDROP_PANE, 0.15, 0.1, 0.05, 1, 0.6, 0.5, 0.3)
  page.money.text = Text(page.money, "GameFontHighlight")
  page.money.text:SetPoint("CENTER")

  -- Bosses tab
  d.bosses = CreateFrame("Frame", nil, d)
  d.bosses:SetPoint("TOPLEFT", d.header, "BOTTOMLEFT", 0, -6)
  d.bosses:SetPoint("BOTTOMRIGHT", 0, 0)
  d.bosses:Hide()
  local bp = Pane(d.bosses)
  bp:SetPoint("TOPLEFT", 0, 0)
  bp:SetPoint("BOTTOMLEFT", 0, 0)
  bp:SetWidth(LIST_WIDTH)
  d.bossPane = bp
  bp.title = Text(bp, "GameFontNormalLarge")
  bp.title:SetPoint("TOPLEFT", 12, -10)
  bp.title:SetText("Jefes")
  bp.list = Scroller(bp)
  bp.list:SetPoint("TOPLEFT", 8, -36)
  bp.list:SetPoint("BOTTOMRIGHT", -SCROLLBAR - 4, 8)
  bp.list.rows = {}
  local lp = Pane(d.bosses)
  lp:SetPoint("TOPLEFT", bp, "TOPRIGHT", 8, 0)
  lp:SetPoint("BOTTOMRIGHT", 0, 0)
  d.lootPane = lp
  lp.portrait = Icon(lp, TEX.skull, 48)
  lp.portrait:SetPoint("TOPLEFT", 14, -12)
  lp.ring = Frame("Frame", lp, true)
  lp.ring:SetSize(24, 24)
  lp.ring:SetPoint("BOTTOMLEFT", lp.portrait, "BOTTOMLEFT", -6, -6)
  Backdrop(lp.ring, BACKDROP_PANE, 0.1, 0.08, 0.05, 1, 0.9, 0.75, 0.3)
  lp.level = Text(lp.ring, "GameFontHighlightSmall")
  lp.level:SetPoint("CENTER")
  lp.name = Text(lp, "GameFontNormalLarge")
  lp.name:SetPoint("LEFT", lp.portrait, "RIGHT", 10, 0)
  lp.name:SetJustifyH("LEFT")
  lp.list = Scroller(lp)
  lp.list:SetPoint("TOPLEFT", 8, -70)
  lp.list:SetPoint("BOTTOMRIGHT", -SCROLLBAR - 4, 8)
  lp.list.rows = {}

  -- Map tab
  d.map = Pane(d)
  d.map:SetPoint("TOPLEFT", d.header, "BOTTOMLEFT", 0, -6)
  d.map:SetPoint("BOTTOMRIGHT", 0, 0)
  d.map:Hide()
  d.map.holder = CreateFrame("Frame", nil, d.map)
  d.map.holder.pins = {}

  f.grip = CreateFrame("Button", nil, f)
  f.grip:SetSize(16, 16)
  f.grip:SetPoint("BOTTOMRIGHT", -5, 4)
  f.grip:SetFrameLevel((f:GetFrameLevel() or 0) + 10)
  f.grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  f.grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  f.grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  f.grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  f.grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing() SaveFrame() end)

  f:SetScript("OnShow", function()
    NS.Ensure()
    Refresh()
  end)
  f:Hide() -- frames are born shown, and the toggle would close it on the first /changa
  panel = f
  return f
end

-- Grid -------------------------------------------------------------------------------------------------

local function CrowdTooltip(self)
  local c = self.crowdData
  if not c then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(self.title)
  GameTooltip:AddLine(NS.ICON_ALLIANCE .. " " .. c.alliance .. "     " .. NS.ICON_HORDE .. " " .. c.horde, 1, 1, 1)
  GameTooltip:Show()
end

local function Card(i)
  local grid = panel.grid
  local card = grid.cards[i]
  if card then return card end
  card = Frame("Button", grid.content, true)
  Backdrop(card, BACKDROP_PANE, 0.1, 0.08, 0.05, 1, 0.6, 0.5, 0.3)
  card:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  -- Children draw over the parent's own textures: the art is a clipped child, and the shades and text sit in a child above it.
  local clip = CreateFrame("Frame", nil, card)
  clip:SetPoint("TOPLEFT", 4, -4)
  clip:SetPoint("BOTTOMRIGHT", -4, 4)
  clip:SetClipsChildren(true)
  clip:SetAlpha(0.8)
  card.art = CreateFrame("Frame", nil, clip)
  card.art:SetAllPoints()
  card.clip = clip
  local top = CreateFrame("Frame", nil, card)
  top:SetAllPoints()
  top:SetFrameLevel((card:GetFrameLevel() or 0) + 2)
  card.top = top
  card.shade = top:CreateTexture(nil, "BACKGROUND")
  card.shade:SetPoint("TOPLEFT", 4, -4)
  card.shade:SetPoint("TOPRIGHT", -4, -4)
  card.shade:SetHeight(26)
  card.shade:SetColorTexture(0, 0, 0, 0.6)
  card.shadeBottom = top:CreateTexture(nil, "BACKGROUND")
  card.shadeBottom:SetPoint("BOTTOMLEFT", 4, 4)
  card.shadeBottom:SetPoint("BOTTOMRIGHT", -4, 4)
  card.shadeBottom:SetHeight(22)
  card.shadeBottom:SetColorTexture(0, 0, 0, 0.6)
  card.name = Text(top, "GameFontNormalLarge")
  card.name:SetPoint("TOPLEFT", 10, -7)
  card.name:SetJustifyH("LEFT")
  card.skull = Icon(top, TEX.skull, 18, "OVERLAY")
  card.skull:SetPoint("LEFT", card.name, "RIGHT", 4, 0)
  card.countIcon = Icon(top, TEX.available, 16, "OVERLAY")
  card.countIcon:SetPoint("TOPRIGHT", -10, -8)
  card.count = Text(top, "GameFontHighlight")
  card.count:SetPoint("RIGHT", card.countIcon, "LEFT", -3, 0)
  card.levels = Text(top, "GameFontHighlightSmall")
  card.levels:SetPoint("BOTTOMLEFT", 10, 7)
  card.xp = Text(top, "GameFontHighlight")
  card.xp:SetPoint("BOTTOMRIGHT", -10, 6)
  card.crowd = Text(top, "GameFontHighlightSmall")
  card.crowd:SetPoint("RIGHT", card.xp, "LEFT", -12, 0)
  card:SetScript("OnClick", function(self) ShowDetail(self.section) end)
  card:SetScript("OnEnter", function(self) CrowdTooltip(self) end)
  card:SetScript("OnLeave", function() GameTooltip:Hide() end)
  grid.cards[i] = card
  return card
end

local function FillCard(card, sec, shown, xp, width)
  card.section, card.crowdData, card.title = sec, sec.crowd, sec.title
  card.name:SetText(sec.title)
  card.name:SetWidth(width - 90)
  card.skull:SetShown(sec.dungeon or false)
  card.count:SetText(tostring(shown))
  card.levels:SetText(sec.minLevel and ("LV " .. sec.minLevel .. "-" .. sec.maxLevel) or "")
  card.xp:SetText(xp > 0 and Number(xp) .. " XP" or "")
  card.crowd:SetText(NS.CrowdText(sec.crowd) or "")
  local art = MapArt(sec.map)
  if art then
    local scale = (width - 8) / art.w
    local mapH = art.h * scale
    DrawArt(card.art, art, scale, 0, (mapH - (CARD_HEIGHT - 8)) / 2)
  else
    HideArt(card.art)
  end
end

local function RefreshGrid()
  local query = Query()
  local width = panel:GetWidth()
  if not width or width == 0 then width = WIDTH end
  local inner = width - 2 * PAD - SCROLLBAR
  local cols = math.max(1, math.floor((inner + CARD_GAP) / (CARD_MIN_WIDTH + CARD_GAP)))
  local cardW = (inner - CARD_GAP * (cols - 1)) / cols
  panel.grid.content:SetWidth(inner)
  local n = 0
  for _, sec in ipairs(NS.Sections()) do
    local whole = query == "" or Matches(query, sec.title)
    local shown, xp = 0, 0
    for _, q in ipairs(sec.quests) do
      if whole or QuestMatches(query, q) then
        shown = shown + 1
        xp = xp + (q.xp or 0)
      end
    end
    if shown > 0 then
      n = n + 1
      local card = Card(n)
      local col, row = (n - 1) % cols, math.floor((n - 1) / cols)
      card:SetSize(cardW, CARD_HEIGHT)
      card:ClearAllPoints()
      card:SetPoint("TOPLEFT", col * (cardW + CARD_GAP), -row * (CARD_HEIGHT + CARD_GAP))
      FillCard(card, sec, shown, xp, cardW)
      card:Show()
    end
  end
  for i = n + 1, #panel.grid.cards do panel.grid.cards[i]:Hide() end
  local rows = math.ceil(n / cols)
  panel.grid.content:SetHeight(math.max(1, rows * (CARD_HEIGHT + CARD_GAP)))
end

-- Quest list -------------------------------------------------------------------------------------------

local function QuestRow(i)
  local list = panel.detail.questPane.list
  local row = list.rows[i]
  if row then return row end
  row = Frame("Button", list.content, true)
  Backdrop(row, BACKDROP_PANE, 0.16, 0.12, 0.07, 1, 0.5, 0.4, 0.25)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.icon = Icon(row, TEX.available, 18)
  row.icon:SetPoint("TOPLEFT", 8, -8)
  row.name = Text(row, "GameFontNormal")
  row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
  row.name:SetJustifyH("LEFT")
  row.sub = Text(row, "GameFontDisableSmall")
  row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
  row.xp = Text(row, "GameFontHighlightSmall")
  row.xp:SetPoint("BOTTOMRIGHT", -8, 7)
  row.state = Text(row, "GameFontNormalSmall")
  row.state:SetPoint("TOPRIGHT", -8, -8)
  row.chain = Frame("Frame", row, true)
  Backdrop(row.chain, BACKDROP_FLAT, 0, 0, 0, 0.35)
  row.chain:SetPoint("BOTTOMLEFT", 8, 5)
  row.chain:SetPoint("BOTTOMRIGHT", -8, 5)
  row.chain:SetHeight(CHAIN_ROW - 2)
  row.chain.text = Text(row.chain, "GameFontDisableSmall")
  row.chain.text:SetPoint("LEFT", 8, 0)
  row.chain.text:SetJustifyH("LEFT")
  row.SetSelected = function(self, on)
    if not self.SetBackdropColor then return end
    if on then self:SetBackdropColor(0.35, 0.27, 0.15, 1) else self:SetBackdropColor(0.16, 0.12, 0.07, 1) end
  end
  row:SetScript("OnClick", function(self)
    selectedQuest = self.quest
    Refresh()
  end)
  list.rows[i] = row
  return row
end

local function RefreshQuestList(sec)
  local qp = panel.detail.questPane
  local query = Query()
  local list, n, y = qp.list, 0, 0
  local width = LIST_WIDTH - SCROLLBAR - 12
  list.content:SetWidth(width)
  local shown = {}
  for _, q in ipairs(sec.quests) do
    if QuestMatches(query, q) then shown[#shown + 1] = q end
  end
  local stillThere = false
  for _, q in ipairs(shown) do if selectedQuest and q.id == selectedQuest.id then stillThere = true end end
  if not stillThere then selectedQuest = shown[1] end
  for _, q in ipairs(shown) do
    n = n + 1
    local row = QuestRow(n)
    local h = QUEST_ROW + (q.prev and CHAIN_ROW or 0)
    row:SetSize(width, h)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    y = y + h + 4
    row.quest = q
    local icon, label = State(q)
    row.icon:SetTexture(icon)
    row.name:SetText(q.name)
    row.name:SetWidth(width - 110)
    row.sub:SetText("|cff" .. LevelColor(q.level) .. "[" .. q.level .. "]|r  Desde el nivel " .. (q.req and q.req > 0 and q.req or q.level))
    row.xp:SetText(q.xp and Number(q.xp) .. " XP" or "")
    row.state:SetText(label or "")
    if q.prev then
      row.chain.text:SetText("1. " .. (NS.DB().Quest.Get(q.prev, "name") or ("#" .. q.prev)))
      row.chain.text:SetWidth(width - 32)
      row.chain:Show()
    else
      row.chain:Hide()
    end
    row:SetSelected(selectedQuest and selectedQuest.id == q.id)
    row:Show()
  end
  for i = n + 1, #list.rows do list.rows[i]:Hide() end
  list.content:SetHeight(math.max(1, y))
  qp.title:SetText("Misiones  |  " .. #shown)
  qp.crowd:SetText(NS.CrowdText(sec.crowd) or "")
  qp.follow:SetShown(SlashCmdList.BAQUEANO ~= nil)
end

-- Quest page -------------------------------------------------------------------------------------------

local function PageLine(i)
  local page = panel.detail.page
  local fs = page.lines[i]
  if fs then return fs end
  fs = Text(page.scroll.content, Font("QuestFontNormalSmall", "GameFontNormalSmall"))
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(true)
  page.lines[i] = fs
  return fs
end

local function RewardButton(i)
  local page = panel.detail.page
  local b = page.rewards[i]
  if b then return b end
  b = Frame("Button", page.scroll.content, true)
  b:SetSize(REWARD_WIDTH, REWARD_HEIGHT)
  Backdrop(b, BACKDROP_PANE, 0.12, 0.09, 0.05, 1, 0.5, 0.4, 0.25)
  b.icon = Icon(b, TEX.itemMissing, 32)
  b.icon:SetPoint("LEFT", 5, 0)
  b.name = Text(b, "GameFontNormalSmall")
  b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
  b.name:SetPoint("RIGHT", -4, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(true)
  b:SetScript("OnEnter", function(self) ItemTooltip(self, self.item) end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  page.rewards[i] = b
  return b
end

local function RefreshPage()
  local page = panel.detail.page
  local c = page.scroll.content
  local width = (panel:GetWidth() or WIDTH)
  if width == 0 then width = WIDTH end
  width = width - 2 * PAD - LIST_WIDTH - 8 - 14 - SCROLLBAR - 6 - 12
  c:SetWidth(width)
  for _, fs in ipairs(page.lines) do fs:Hide() end
  for _, b in ipairs(page.rewards) do b:Hide() end
  page.xp:Hide()
  page.money:Hide()
  page.crest:Hide()
  local q = selectedQuest and NS.QuestDetail(selectedQuest.id)
  if not q then
    page.title:SetText("")
    page.level:SetText("")
    page.mapButton:Hide()
    c:SetHeight(1)
    return
  end
  page.mapButton:Show()
  page.title:SetText(q.name)
  page.title:SetWidth(width - 30)
  page.level:SetText("Desde el nivel " .. (q.req and q.req > 0 and q.req or q.level))
  local crest = FactionOf(q.giverKind, q.giverID)
  if crest then
    page.crest:SetTexture(crest)
    page.crest:Show()
  end
  local y = (page.title:GetStringHeight() or 16) + 4 + 14 + 14
  local n = 0
  local function Line(text, header)
    n = n + 1
    local fs = PageLine(n)
    fs:SetFontObject(header and HeaderFont() or Font("QuestFontNormalSmall", "GameFontNormalSmall"))
    if header then fs:SetTextColor(0.45, 0.22, 0.04) else fs:SetTextColor(0.15, 0.08, 0.02) end
    fs:SetText(text)
    fs:SetWidth(width)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", 0, -y)
    fs:Show()
    y = y + (fs:GetStringHeight() or 14) + (header and 3 or 6)
    return fs
  end
  if q.objective and q.objective ~= "" then
    y = y + 4
    Line("Objetivo", true)
    Line(q.objective)
  end
  if q.giver then
    y = y + 4
    Line("Empieza en", true)
    Line(q.giver .. (q.giverWhere and ", " .. q.giverWhere or ""))
  end
  if q.taker then
    y = y + 4
    Line("Entregar en", true)
    Line(q.taker .. (q.takerWhere and ", " .. q.takerWhere or ""))
  end
  if q.prevName then
    y = y + 4
    Line("Viene de", true)
    Line(q.prevName)
  end
  local rewards = {}
  for _, id in ipairs(q.rewards) do
    if Keep(id) then rewards[#rewards + 1] = id end
  end
  if #rewards > 0 then
    y = y + 6
    Line(#q.rewards > 1 and "Elegí una recompensa" or "Recompensa", true)
    local perRow = math.max(1, math.floor((width + 8) / (REWARD_WIDTH + 8)))
    for i, id in ipairs(rewards) do
      local b = RewardButton(i)
      local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
      b.item = id
      local name, color, icon = ItemInfo(id)
      b.icon:SetTexture(icon)
      local pct = PctText(Verdict(id))
      b.name:SetText("|cff" .. color .. name .. "|r" .. (pct and "\n" .. pct or ""))
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", col * (REWARD_WIDTH + 8), -(y + row * (REWARD_HEIGHT + 6)))
      b:Show()
    end
    y = y + math.ceil(#rewards / perRow) * (REWARD_HEIGHT + 6)
  end
  if (selectedQuest.xp and selectedQuest.xp > 0) or q.money then
    y = y + 6
    Line("También recibís", true)
    local x = 0
    if selectedQuest.xp and selectedQuest.xp > 0 then
      page.xp.text:SetText(Number(selectedQuest.xp) .. " XP")
      page.xp:ClearAllPoints()
      page.xp:SetPoint("TOPLEFT", 0, -y)
      page.xp:Show()
      x = 118
    end
    if q.money then
      page.money.text:SetText(GetCoinTextureString and GetCoinTextureString(q.money) or tostring(q.money))
      page.money:ClearAllPoints()
      page.money:SetPoint("TOPLEFT", x, -y)
      page.money:Show()
    end
    y = y + 30
  end
  c:SetHeight(math.max(1, y + 10))
end

-- Bosses -----------------------------------------------------------------------------------------------

local function Portrait(tex, name)
  local target = Public(UnitName and UnitName("target"))
  if target and target == name and SetPortraitTexture and pcall(SetPortraitTexture, tex, "target") then return end
  tex:SetTexture(TEX.skull)
end

local function BossRow(i)
  local list = panel.detail.bossPane.list
  local row = list.rows[i]
  if row then return row end
  row = Frame("Button", list.content, true)
  Backdrop(row, BACKDROP_PANE, 0.16, 0.12, 0.07, 1, 0.5, 0.4, 0.25)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.portrait = Icon(row, TEX.skull, 32)
  row.portrait:SetPoint("LEFT", 8, 2)
  row.ring = Frame("Frame", row, true)
  row.ring:SetSize(20, 20)
  row.ring:SetPoint("BOTTOMLEFT", row.portrait, "BOTTOMLEFT", -5, -6)
  Backdrop(row.ring, BACKDROP_PANE, 0.1, 0.08, 0.05, 1, 0.9, 0.75, 0.3)
  row.level = Text(row.ring, "GameFontHighlightSmall")
  row.level:SetPoint("CENTER")
  row.name = Text(row, "GameFontNormal")
  row.name:SetPoint("LEFT", row.portrait, "RIGHT", 10, 0)
  row.name:SetPoint("RIGHT", -8, 0)
  row.name:SetJustifyH("LEFT")
  row.SetSelected = function(self, on)
    if not self.SetBackdropColor then return end
    if on then self:SetBackdropColor(0.35, 0.27, 0.15, 1) else self:SetBackdropColor(0.16, 0.12, 0.07, 1) end
  end
  row:SetScript("OnClick", function(self)
    selectedBoss = self.boss
    Refresh()
  end)
  list.rows[i] = row
  return row
end

local function LootRow(i)
  local list = panel.detail.lootPane.list
  local row = list.rows[i]
  if row then return row end
  row = Frame("Button", list.content, true)
  Backdrop(row, BACKDROP_PANE, 0.14, 0.11, 0.06, 1, 0.5, 0.4, 0.25)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.icon = Icon(row, TEX.itemMissing, 32)
  row.icon:SetPoint("LEFT", 6, 0)
  row.name = Text(row, "GameFontNormal")
  row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
  row.name:SetPoint("RIGHT", -8, 0)
  row.name:SetJustifyH("LEFT")
  row.sub = Text(row, "GameFontDisableSmall")
  row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
  row.pct = Text(row, "GameFontHighlight")
  row.pct:SetPoint("RIGHT", -10, 0)
  row.pct:SetJustifyH("RIGHT")
  row.name:SetPoint("RIGHT", row.pct, "LEFT", -8, 0)
  row:SetScript("OnEnter", function(self) ItemTooltip(self, self.item) end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  list.rows[i] = row
  return row
end

local function RefreshBosses(sec)
  local bp, lp = panel.detail.bossPane, panel.detail.lootPane
  local bosses = NS.Items.Bosses(sec) or {}
  local width = LIST_WIDTH - SCROLLBAR - 12
  bp.list.content:SetWidth(width)
  bp.title:SetText(NS.Items.ready and "Jefes  |  " .. #bosses or "Jefes")
  local stillThere = false
  for _, b in ipairs(bosses) do if selectedBoss and b.id == selectedBoss.id then stillThere = true end end
  if not stillThere then selectedBoss = bosses[1] end
  local y = 0
  for i, b in ipairs(bosses) do
    local row = BossRow(i)
    row:SetSize(width, BOSS_ROW)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    y = y + BOSS_ROW + 4
    row.boss = b
    local any = not Filtering()
    for _, id in ipairs(b.loot or {}) do any = any or Keep(id) end
    row:SetAlpha(any and 1 or 0.45)
    row.name:SetText(b.name)
    row.level:SetText(tostring(b.level))
    Portrait(row.portrait, b.name)
    row:SetSelected(selectedBoss and selectedBoss.id == b.id)
    row:Show()
  end
  for i = #bosses + 1, #bp.list.rows do bp.list.rows[i]:Hide() end
  bp.list.content:SetHeight(math.max(1, y))

  local panelWidth = panel:GetWidth() or WIDTH
  if panelWidth == 0 then panelWidth = WIDTH end
  local lootWidth = panelWidth - 2 * PAD - LIST_WIDTH - 8 - 16 - SCROLLBAR - 4
  lp.list.content:SetWidth(lootWidth)
  local b = selectedBoss
  lp.name:SetText(b and b.name or "")
  lp.level:SetText(b and tostring(b.level) or "")
  lp.ring:SetShown(b ~= nil)
  lp.portrait:SetShown(b ~= nil)
  if b then Portrait(lp.portrait, b.name) end
  local loot = {}
  for _, id in ipairs(b and b.loot or {}) do
    if Keep(id) then loot[#loot + 1] = id end
  end
  y = 0
  for i, id in ipairs(loot) do
    local row = LootRow(i)
    row:SetSize(lootWidth, LOOT_ROW)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    y = y + LOOT_ROW + 4
    row.item = id
    local name, color, icon, detail = ItemInfo(id)
    row.icon:SetTexture(icon)
    row.name:SetText("|cff" .. color .. name .. "|r")
    row.sub:SetText(detail)
    row.pct:SetText(PctText(Verdict(id)) or "")
    row:Show()
  end
  for i = #loot + 1, #lp.list.rows do lp.list.rows[i]:Hide() end
  lp.list.content:SetHeight(math.max(1, y))
end

-- Map --------------------------------------------------------------------------------------------------

local function Pin(i)
  local holder = panel.detail.map.holder
  local pin = holder.pins[i]
  if pin then return pin end
  pin = CreateFrame("Button", nil, holder)
  pin:SetSize(18, 18)
  pin:SetFrameLevel((holder:GetFrameLevel() or 0) + 5)
  pin.icon = Icon(pin, TEX.pin, 18, "OVERLAY")
  pin.icon:SetAllPoints()
  pin:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.quest.name, 1, 1, 1)
    GameTooltip:AddLine(self.quest.giver or "", 1, 0.82, 0)
    GameTooltip:Show()
  end)
  pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pin:SetScript("OnClick", function(self)
    selectedQuest = self.quest
    tab = "quests"
    Refresh()
  end)
  holder.pins[i] = pin
  return pin
end

local function RefreshMap(sec)
  local m = panel.detail.map
  local holder = m.holder
  local art = MapArt(sec.map)
  local w = panel:GetWidth() or WIDTH
  local h = panel:GetHeight() or HEIGHT
  if w == 0 then w = WIDTH end
  if h == 0 then h = HEIGHT end
  local areaW, areaH = w - 2 * PAD - 12, h - TOP - PAD - HEADER_HEIGHT - 6 - 12
  local scale = math.min(areaW / (art and art.w or 1002), areaH / (art and art.h or 668))
  local mapW, mapH = (art and art.w or 1002) * scale, (art and art.h or 668) * scale
  holder:SetSize(mapW, mapH)
  holder:ClearAllPoints()
  holder:SetPoint("CENTER")
  if art then DrawArt(holder, art, scale, 0, 0) else HideArt(holder) end
  local n = 0
  for _, q in ipairs(sec.quests) do
    if q.giverID and QuestMatches(Query(), q) then
      local spot = NS.SpotsOn(q.giverKind, q.giverID, sec.map)[1]
      if spot then
        n = n + 1
        local pin = Pin(n)
        pin.quest = q
        pin.icon:SetTexture(State(q))
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", holder, "TOPLEFT", spot.x * mapW, -spot.y * mapH)
        pin:Show()
      end
    end
  end
  for i = n + 1, #holder.pins do holder.pins[i]:Hide() end
end

-- Views ------------------------------------------------------------------------------------------------

local function RefreshDetail()
  local d, sec = panel.detail, current
  if not sec then ShowGrid() return end
  d.name:SetText(sec.title)
  d.levels:SetText(sec.minLevel and ("LV " .. sec.minLevel .. "-" .. sec.maxLevel) or "")
  d.crowd:SetText(NS.CrowdText(sec.crowd) or "")
  d.skull:SetShown(sec.dungeon or false)
  local hasBosses = sec.dungeon and sec.area ~= nil
  local hasMap = MapArt(sec.map) ~= nil
  if tab == "bosses" and not hasBosses then tab = "quests" end
  if tab == "map" and not hasMap then tab = "quests" end
  local x = -8
  for _, key in ipairs({ "quests", "bosses", "map" }) do
    local b = d.tabs[key]
    local on = key == "quests" or (key == "bosses" and hasBosses) or (key == "map" and hasMap)
    b:SetShown(on)
    if on then
      b:ClearAllPoints()
      b:SetPoint("RIGHT", d.header, "RIGHT", x, 0)
      x = x - 102
      b:SetActive(tab == key)
    end
  end
  d.filter:SetShown(_G.CheapUpgrades ~= nil and tab ~= "map")
  d.filter:ClearAllPoints()
  d.filter:SetPoint("RIGHT", d.header, "RIGHT", x - 8, 0)
  d.filter.label:SetText(Filtering() and "Quitar filtro" or "Filtrar")
  d.quests:SetShown(tab == "quests")
  d.bosses:SetShown(tab == "bosses")
  d.map:SetShown(tab == "map")
  if tab == "quests" then
    RefreshQuestList(sec)
    RefreshPage()
  elseif tab == "bosses" then
    RefreshBosses(sec)
  else
    RefreshMap(sec)
  end
end

Refresh = function()
  if not (panel and panel:IsShown()) then return end
  local low, high = NS.Range()
  panel.range:SetText(low and low .. "-" .. high or "")
  if view == "grid" then
    panel.grid:Show()
    panel.detail:Hide()
    RefreshGrid()
  else
    panel.grid:Hide()
    panel.detail:Show()
    RefreshDetail()
  end
end

Layout = function()
  Refresh()
end

ShowGrid = function()
  view = "grid"
  current = nil
  Refresh()
end

ShowDetail = function(sec)
  if not sec then return end
  view, current, tab = "detail", sec, "quests"
  selectedQuest, selectedBoss = nil, nil
  Refresh()
end

local function SetBusy(flag)
  if not panel then return end
  panel.spinner:SetShown(flag)
  if flag then panel.spin:Play() else panel.spin:Stop() end
  panel.body:SetAlpha(flag and 0.5 or 1)
end

-- After a rebuild the open section is a new table; find it again by key.
NS.Listen(function(what)
  if what == "building" then
    SetBusy(true)
  elseif what == "built" then
    SetBusy(false)
    if current then current = NS.Section(current.key) end
    Refresh()
  elseif what == "items" or what == "log" then
    Refresh()
  end
end)

-- Public ---------------------------------------------------------------------------------------------

local UI = {}
NS.UI = UI

function UI.IsShown()
  return panel ~= nil and panel:IsShown()
end

function UI.Show()
  panel = panel or CreatePanel()
  if not panel:IsShown() then panel:Show() else Refresh() end
end

function UI.Toggle()
  panel = panel or CreatePanel()
  panel:SetShown(not panel:IsShown())
end

function UI.Search(text)
  view = "grid"
  panel.search:SetText(text)
  Refresh()
end

function UI.Open(key)
  UI.Show()
  ShowDetail(NS.Section(key))
end

-- Where the quest is taken, on the world map: a waypoint when the client has them, else a route.
function UI.ShowOnMap(q)
  local area = q.giverID and NS.GiverZone(q.giverKind, q.giverID)
  local map = area and NS.MapOfArea(area)
  local spot = map and NS.SpotsOn(q.giverKind, q.giverID, map)[1]
  if not spot then
    if SlashCmdList.BAQUEANO then SlashCmdList.BAQUEANO(tostring(q.id)) end
    return "baqueano"
  end
  if C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates and WorldMapFrame then
    local ok = pcall(function()
      C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, spot.x, spot.y))
      if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
      if WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(map) end
      if ShowUIPanel then ShowUIPanel(WorldMapFrame) else WorldMapFrame:Show() end
    end)
    if ok then return "waypoint" end
  end
  local api = ShortestPathForever and ShortestPathForever.API
  if api and api.NavigateRoute then
    local ok, went = pcall(api.NavigateRoute, "Changa", { { map = map, x = spot.x, y = spot.y, title = "Tomar: " .. q.name } })
    if ok and went then return "route" end
  end
  if SlashCmdList.BAQUEANO then SlashCmdList.BAQUEANO(tostring(q.id)) end
  return "baqueano"
end

-- Item names, icons and qualities arrive async; redraw what shows them.
local events = CreateFrame("Frame")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:SetScript("OnEvent", function(_, event)
  if not UI.IsShown() or view ~= "detail" then return end
  if event == "GET_ITEM_INFO_RECEIVED" and tab ~= "map" then
    if not events.queued then
      events.queued = true
      C_Timer.After(0.2, function() events.queued = false Refresh() end)
    end
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    -- Cheap Upgrades judges again against the new gear; let it go first
    C_Timer.After(1, Refresh)
  elseif event == "PLAYER_TARGET_CHANGED" and tab == "bosses" then
    Refresh()
  end
end)
