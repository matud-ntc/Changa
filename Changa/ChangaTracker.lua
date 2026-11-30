local addonName, NS = ...

-- Inside a dungeon: the quests of that dungeon you carry, with their objectives, and its bosses ticked as they fall.
-- The missing / in log / done idea comes from Forever Dungeon Quests (MIT, https://github.com/ImSundee/forever-dungeon-quest);
-- nothing of its code is used here.

local WIDTH = 240
local ROW = 16
local PAD = 8

local Public = NS.Public
local TEX_TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local TEX_SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local TEX_LOG = "Interface\\GossipFrame\\IncompleteQuestIcon"
local TEX_READY = "Interface\\GossipFrame\\ActiveQuestIcon"

local frame
local section          -- the dungeon the player stands in
local killed = {}      -- boss name -> true, for this visit
local closed = false   -- hidden by hand until the next instance or /changa tracker

local Tracker = {}
NS.Tracker = Tracker

local function Save()
  local point, _, rel, x, y = frame:GetPoint(1)
  if point then NS.Settings().tracker = { point = point, rel = rel, x = x, y = y } end
end

local function Create()
  local f = CreateFrame("Frame", "ChangaTracker", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetWidth(WIDTH)
  f:SetHeight(40)
  local saved = NS.Settings().tracker
  if saved and saved.point then
    f:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x or 0, saved.y or 0)
  else
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40, -220)
  end
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(0.05, 0.04, 0.03, 0.85)
    f:SetBackdropBorderColor(0.55, 0.45, 0.3)
  end
  f:SetFrameStrata("MEDIUM")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() Save() end)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", PAD, -PAD)
  f.title:SetWidth(WIDTH - 2 * PAD - 20)
  f.title:SetJustifyH("LEFT")
  f.title:SetWordWrap(false)
  f.open = CreateFrame("Button", nil, f)
  f.open:SetPoint("TOPLEFT", f.title, "TOPLEFT", 0, 0)
  f.open:SetPoint("BOTTOMRIGHT", f.title, "BOTTOMRIGHT", 0, 0)
  f.open:SetScript("OnClick", function() if section then NS.UI.Open(section.key) end end)
  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.close:SetPoint("TOPRIGHT", 2, 2)
  f.close:SetScale(0.7)
  f.close:SetScript("OnClick", function() closed = true f:Hide() end)
  f.rows = {}
  f:Hide()
  return f
end

local function Row(i)
  local row = frame.rows[i]
  if row then return row end
  row = CreateFrame("Frame", nil, frame)
  row:SetHeight(ROW)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(14, 14)
  row.icon:SetPoint("LEFT", 0, 0)
  row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
  row.text:SetPoint("RIGHT", 0, 0)
  row.text:SetJustifyH("LEFT")
  row.text:SetWordWrap(false)
  frame.rows[i] = row
  return row
end

local function Objectives(id)
  local ok, list = pcall(C_QuestLog.GetQuestObjectives, id)
  if not ok or type(list) ~= "table" then return {} end
  local out = {}
  for _, o in ipairs(list) do
    local text = Public(o.text)
    if text and text ~= "" then
      out[#out + 1] = { text = text, done = Public(o.finished) == true }
    end
  end
  return out
end

function Tracker.Refresh()
  if not (frame and section) then return end
  frame.title:SetText(section.title)
  local n, y = 0, PAD + 18
  local function Put(icon, text, indent, r, g, b)
    n = n + 1
    local row = Row(n)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", PAD + (indent or 0), -y)
    row:SetPoint("TOPRIGHT", -PAD, -y)
    row.icon:SetShown(icon ~= nil)
    if icon then row.icon:SetTexture(icon) end
    row.text:SetText(text)
    row.text:SetTextColor(r or 1, g or 1, b or 1)
    row:Show()
    y = y + ROW
  end
  for _, q in ipairs(section.quests) do
    if NS.OnQuest(q.id) then
      local ready = NS.Ready(q.id)
      Put(ready and TEX_READY or TEX_LOG, q.name, 0, 1, 0.82, 0)
      if not ready then
        for _, o in ipairs(Objectives(q.id)) do
          if o.done then Put(nil, o.text, 18, 0.5, 0.5, 0.5) else Put(nil, o.text, 18, 0.9, 0.9, 0.9) end
        end
      end
    end
  end
  local bosses = NS.Items.Bosses(section) or {}
  if #bosses > 0 then y = y + 4 end
  for _, b in ipairs(bosses) do
    if killed[b.name] then Put(TEX_TICK, b.name, 0, 0.5, 0.5, 0.5) else Put(TEX_SKULL, b.name, 0, 1, 1, 1) end
  end
  for i = n + 1, #frame.rows do frame.rows[i]:Hide() end
  frame:SetHeight(y + PAD)
end

function Tracker.Active()
  return section ~= nil and frame ~= nil and frame:IsShown()
end

function Tracker.Section()
  return section
end

function Tracker.Killed()
  return killed
end

-- Entering or leaving an instance: find the dungeon, or put the frame away.
function Tracker.Check()
  local inInstance = Public(IsInInstance and IsInInstance())
  if not inInstance then
    section = nil
    killed = {}
    closed = false
    if frame then frame:Hide() end
    return
  end
  if NS.Dirty() then
    NS.Ensure()
    return -- "built" brings us back here
  end
  local sec = NS.SectionHere()
  if sec and (not section or section.key ~= sec.key) then killed = {} end
  section = sec
  if not sec or closed then
    if frame then frame:Hide() end
    return
  end
  frame = frame or Create()
  frame:Show()
  Tracker.Refresh()
end

function Tracker.Toggle()
  if section and frame and frame:IsShown() then
    closed = true
    frame:Hide()
    return
  end
  closed = false
  Tracker.Check()
  if not section then NS.Print("no estás en una mazmorra de Changa") end
end

local function Fallen(name)
  if not (name and section and not killed[name]) then return end
  for _, b in ipairs(NS.Items.Bosses(section) or {}) do
    if b.name == name then
      killed[name] = true
      Tracker.Refresh()
      return
    end
  end
end

NS.Listen(function(what)
  if what == "built" then
    Tracker.Check()
  elseif section and (what == "items" or what == "log") then
    Tracker.Refresh()
  end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
for _, e in ipairs({ "ENCOUNTER_END", "BOSS_KILL" }) do pcall(events.RegisterEvent, events, e) end
if events.RegisterUnitEvent then
  pcall(events.RegisterUnitEvent, events, "UNIT_HEALTH", "target")
else
  events:RegisterEvent("UNIT_HEALTH")
end
events:SetScript("OnEvent", function(_, event, a, b, _, _, success)
  if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    C_Timer.After(1, Tracker.Check)
  elseif not section then
    return
  elseif event == "ENCOUNTER_END" then
    if Public(success) == 1 or Public(success) == true then Fallen(Public(b)) end
  elseif event == "BOSS_KILL" then
    Fallen(Public(b))
  elseif event == "PLAYER_TARGET_CHANGED" or (event == "UNIT_HEALTH" and a == "target") then
    if UnitIsDead and Public(UnitIsDead("target")) then Fallen(Public(UnitName("target"))) end
  end
end)
