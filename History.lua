--------------------------------------------------------------------------------
-- Roll history: a saved log of every item rolled for, where it dropped, what
-- everyone rolled and who won, plus the window that shows it.
--
-- Three sources feed the log:
--   OnStart    a roll opened for us (item, place)
--   OnDrop     C_LootHistory: the complete, authoritative list of rolls
--   OnMessage  roll messages in chat, for drops C_LootHistory doesn't cover
--
-- Every character has its own log, in SpoilsCharDB.history.
--
-- Entry: { id, link, quality, t, place, zone, sub, boss, rollID, key,
--          rolls = { { name, kind, roll, class }, ... }, winner, allPassed, done }
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

local History = {}
ns.History = History

local ROLL_WINDOW = 600     -- a roll is certainly over after this many seconds
local LATE_UPDATE = 120     -- updates this soon after the end are for the same drop

local entries = {}          -- oldest first; replaced by the saved list on load

local function Now() return GetServerTime and GetServerTime() or time() end
local function ItemID(link) return tonumber(link:match("item:(%d+)")) end

--------------------------------------------------------------------------------
-- Recording
--------------------------------------------------------------------------------
-- The log used to be one list for the whole account, with the player saved by
-- first name only. Takes over the entries this character rolled on; the rest
-- wait there, unseen, for the character they belong to.
local function ClaimShared()
    local shared = SpoilsHistoryDB and SpoilsHistoryDB.entries
    if not shared then return end
    local full, first = ns.PlayerName()
    local rest = {}
    for _, e in ipairs(shared) do
        local mine = false
        for _, r in ipairs(e.rolls) do
            if r.name == first or r.name == full then
                r.name, mine = full, true
            end
        end
        if e.winner == first then e.winner = full end
        -- placeholder the game uses for drops that have no boss
        if e.key and e.key:match("^0:") then e.boss = nil end
        if mine then entries[#entries + 1] = e else rest[#rest + 1] = e end
    end
    table.sort(entries, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return (a.rollID or 0) < (b.rollID or 0)
    end)
    SpoilsHistoryDB = #rest > 0 and { entries = rest } or nil
end

function History.Load()
    SpoilsCharDB.history = SpoilsCharDB.history or {}
    entries = SpoilsCharDB.history
    ClaimShared()
end

-- The item quality number behind the chosen option (Uncommon = 2).
function History.MinQuality()
    for i, label in ipairs(ns.LISTS.historyQuality) do
        if label == ns.db.historyQuality then return i + 1 end
    end
end

-- Deletes entries older than the chosen limit; returns how many.
function History.Purge()
    local days = tonumber(ns.global.historyKeep:match("^%d+"))
    if not days then return 0 end   -- "Forever"
    local cutoff, total, kept = Now() - days * 86400, #entries, 0
    for i = 1, total do
        local e = entries[i]
        entries[i] = nil
        if e.t >= cutoff then
            kept = kept + 1
            entries[kept] = e
        end
    end
    return total - kept
end

-- /spoils purge and the button in the options.
function History.PurgeNow()
    local n = History.Purge()
    local limit = ns.global.historyKeep
    if limit == "Forever" then
        print("|cff33ff99Spoils|r: history is kept forever, nothing to delete")
    else
        print(format("|cff33ff99Spoils|r: deleted %d history %s older than %s", n, n == 1 and "entry" or "entries", limit))
    end
    History.Changed()
end

local function QualityOf(link, quality)
    if quality then return quality end
    local fromLink = link:match("|cnIQ(%d+)")
    if fromLink then return tonumber(fromLink) end
    local _, _, q = ns.ItemInfo(link)
    return q
end

-- Do the options allow logging this item here?
local function Wanted(kind, quality)
    local db = ns.db
    if not (db.historyAll or (kind == "party" and db.historyDungeon) or (kind == "raid" and db.historyRaid)) then
        return false
    end
    -- an item whose quality the client can't tell yet is kept
    return not quality or quality >= History.MinQuality()
end

-- Returns nil when the options say not to log this item.
local function NewEntry(link, quality)
    local name, kind = GetInstanceInfo()
    quality = QualityOf(link, quality)
    if not Wanted(kind, quality) then return end

    History.Purge()
    local e = { id = ItemID(link), link = link, quality = quality, t = Now(), rolls = {} }
    if kind == "party" or kind == "raid" then
        e.place, e.zone = kind, name
    else
        e.place = (kind == nil or kind == "none") and "world" or "instance"
        e.zone = GetRealZoneText()
        local sub = GetSubZoneText()
        if sub and sub ~= "" and sub ~= e.zone then e.sub = sub end
    end
    entries[#entries + 1] = e
    return e
end

local function FindRoll(e, name)
    for _, r in ipairs(e.rolls) do
        if r.name == name then return r end
    end
end

local function SetRoll(e, name, kind, roll)
    local r = FindRoll(e, name)
    if not r then
        r = { name = name, class = ns.ClassOf(name) }
        e.rolls[#e.rolls + 1] = r
    end
    r.kind = kind or r.kind
    r.roll = roll or r.roll
end

local function Finish(e, winner)
    if winner then e.winner = winner else e.allPassed = true end
    e.done = e.done or Now()
end

-- Entries for this item from the last few minutes, oldest first.
local function Recent(id)
    local list, now = {}, Now()
    for i = #entries, 1, -1 do
        local e = entries[i]
        if now - e.t > ROLL_WINDOW then break end
        if e.id == id then table.insert(list, 1, e) end
    end
    return list
end

function History.OnStart(rollID, link, quality)
    if not link then return end   -- the other two sources will create the entry
    local recent = Recent(ItemID(link))
    for _, e in ipairs(recent) do
        if e.rollID == rollID then return end   -- same roll again, e.g. after a /reload
    end
    for _, e in ipairs(recent) do
        if not e.rollID and not e.done then     -- another source was faster
            e.rollID, e.quality = rollID, quality
            return
        end
    end
    local e = NewEntry(link, quality)
    if not e then return end
    e.rollID = rollID
    History.Changed()
end

-- Finds the entry for a C_LootHistory drop. Keys can come back when the same
-- boss is killed again, so an old entry only counts if nothing newer is waiting.
local function EntryForDrop(key, link)
    local recent = Recent(ItemID(link))
    local old
    for i = #recent, 1, -1 do
        local e = recent[i]
        if e.key == key then
            if not e.done or Now() - e.done <= LATE_UPDATE then return e end
            old = old or e
        end
    end
    local waiting
    for _, e in ipairs(recent) do
        if not e.key and not e.done then
            if e.link == link then return e end
            waiting = waiting or e
        end
    end
    if waiting or old then return waiting or old end
    -- chat may have finished an entry before its first C_LootHistory update
    for _, e in ipairs(recent) do
        if not e.key and Now() - e.done <= LATE_UPDATE then return e end
    end
    return NewEntry(link)
end

function History.OnDrop(encounterID, lootListID, info)
    local key = encounterID .. ":" .. lootListID
    local e = EntryForDrop(key, info.itemHyperlink)
    if not e then return end
    e.key = key

    -- encounter 0 is the game's "Miscellaneous" group for drops without a boss
    if not e.boss and encounterID ~= 0 and C_LootHistory.GetInfoForEncounter then
        local ok, enc = pcall(C_LootHistory.GetInfoForEncounter, encounterID)
        e.boss = ok and type(enc) == "table" and ns.Plain(enc.encounterName) or nil
    end

    local winner = info.winner and ns.Plain(info.winner.playerName)
    local over = winner or info.allPassed
    local rolls = {}
    for _, r in ipairs(info.rollInfos or {}) do
        local name = ns.Plain(r.playerName)
        -- no choice made: only worth noting once the roll is over
        local kind = ns.STATE_KIND[r.state] or (over and "none")
        if name and kind then
            name = ns.CanonicalName(name, r.isSelf)
            local prev = FindRoll(e, name)
            local roll = kind ~= "pass" and kind ~= "none" and ns.Plain(r.roll) or nil
            if not roll and prev and prev.kind == kind then roll = prev.roll end
            local class = ns.Plain(r.playerClass)
            if not (class and RAID_CLASS_COLORS[class]) then class = ns.ClassOf(name) end
            rolls[#rolls + 1] = { name = name, kind = kind, roll = roll, class = class }
        end
    end
    if #rolls > 0 then e.rolls = rolls end

    if winner then
        winner = ns.CanonicalName(winner, info.winner.isSelf)
        SetRoll(e, winner, ns.STATE_KIND[info.winner.state], ns.Plain(info.winner.roll))
        Finish(e, winner)
    elseif info.allPassed then
        Finish(e)
    end
    History.Changed()
end

-- Chat doesn't say which copy of an item it is about, so with several copies
-- up at once pick the one the message still makes sense for.
local function FitsMessage(e, m)
    local r = m.who and FindRoll(e, m.who)
    if m.kind == "won" then return r and r.kind ~= "pass" end
    if m.kind == "allpass" then
        for _, x in ipairs(e.rolls) do
            if x.kind ~= "pass" then return false end
        end
        return true
    end
    if m.roll then return r and not r.roll end
    return not r
end

function History.OnMessage(m)
    local recent = Recent(ItemID(m.link))
    local open, covered = {}, nil
    for _, e in ipairs(recent) do
        if not e.done then
            if e.key then covered = covered or e else open[#open + 1] = e end
        end
    end

    local e
    for _, o in ipairs(open) do
        if FitsMessage(o, m) then e = o break end
    end
    e = e or open[1]
    if not e then
        if covered then
            -- C_LootHistory has the rolls; only a missing result is of use
            if m.kind ~= "won" and m.kind ~= "allpass" then return end
            e = covered
        elseif #recent > 0 then
            return   -- late message about a finished roll
        else
            e = NewEntry(m.link)
            if not e then return end
        end
    end

    if m.kind == "allpass" then
        Finish(e)
    elseif m.who then
        if m.kind == "won" then
            SetRoll(e, m.who, m.with, m.roll)
            Finish(e, m.who)
        else
            SetRoll(e, m.who, m.kind, m.roll)
        end
    end
    History.Changed()
end

--------------------------------------------------------------------------------
-- Reading: entries -> text lines
--------------------------------------------------------------------------------
local KIND_ORDER = { need = 1, greed = 2, pass = 3, none = 4 }

-- Winner first, then highest roll to lowest, then those without a number.
function History.SortedRolls(e)
    local list = {}
    for i, r in ipairs(e.rolls) do list[i] = r end
    table.sort(list, function(a, b)
        local wa, wb = a.name == e.winner, b.name == e.winner
        if wa ~= wb then return wa end
        local ra, rb = a.roll or -1, b.roll or -1
        if ra ~= rb then return ra > rb end
        local ka, kb = KIND_ORDER[a.kind] or 5, KIND_ORDER[b.kind] or 5
        if ka ~= kb then return ka < kb end
        return a.name < b.name
    end)
    return list
end

local PLACE = { world = "World", party = "Dungeon", raid = "Raid", instance = "Instance" }

function History.PlaceText(e)
    local text = PLACE[e.place] or "Unknown"
    if e.zone and e.zone ~= "" then text = text .. ": " .. e.zone end
    if e.sub then text = text .. ", " .. e.sub end
    if e.boss and e.boss ~= "" then text = text .. " - " .. e.boss end
    return text
end

--------------------------------------------------------------------------------
-- Announcing a result in chat
--------------------------------------------------------------------------------
local ANNOUNCE_WIDTH = 30   -- characters per result line, periods included

-- In characters, not bytes, so names with accents line up too.
local function Len(s) return strlenutf8 and strlenutf8(s) or #s end

-- Chat can't show textures, so the roll type is written as a word.
-- Ranked like the game ranks them: winner, then Need, then Greed, each from the
-- highest roll down. Passes and players who didn't roll are left out.
function History.AnnounceLines(e)
    local rolled = {}
    for _, r in ipairs(e.rolls) do
        if r.kind == "need" or r.kind == "greed" then rolled[#rolled + 1] = r end
    end
    table.sort(rolled, function(a, b)
        local wa, wb = a.name == e.winner, b.name == e.winner
        if wa ~= wb then return wa end
        if a.kind ~= b.kind then return a.kind == "need" end
        local ra, rb = a.roll or -1, b.roll or -1
        if ra ~= rb then return ra > rb end
        return a.name < b.name
    end)

    -- "Name ....... [Need] 97": periods fill each line to the same width. The
    -- width grows for long names so every line keeps at least a few periods.
    local rows, width = {}, ANNOUNCE_WIDTH
    for i, r in ipairs(rolled) do
        local left = r.name:match("^([^-]+)") or r.name
        local right = "[" .. ns.ROLL_WORD[r.kind] .. "] " .. (r.roll and tostring(r.roll) or "?")
        rows[i] = { left, right }
        width = math.max(width, Len(left) + Len(right) + 5)   -- 3 periods and 2 spaces
    end

    local out = { "Spoils - " .. e.link, "Roll Results", string.rep("-", width) }
    for _, row in ipairs(rows) do
        local left, right = row[1], row[2]
        out[#out + 1] = left .. " " .. string.rep(".", width - Len(left) - Len(right) - 2) .. " " .. right
    end
    if #rolled == 0 then
        out[#out + 1] = e.allPassed and "Everyone passed" or "No rolls recorded"
    end
    return out
end

-- Label shown in the menu -> chat type. Only channels you can use right now.
local function AnnounceChoices()
    local list, map = {}, {}
    local function Add(label, chat)
        list[#list + 1] = label
        map[label] = chat
    end
    Add("Announce in Say", "SAY")
    if IsInGroup and IsInGroup() then Add("Announce in Party", "PARTY") end
    if IsInRaid and IsInRaid() then Add("Announce in Raid", "RAID") end
    if IsInGuild and IsInGuild() then Add("Announce in Guild", "GUILD") end
    return list, map
end

-- Sent straight from the click: Say outside instances needs a key or mouse press.
function History.Announce(e, chat)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    for _, line in ipairs(History.AnnounceLines(e)) do
        send(line, chat)
    end
end

local function OpenAnnounceMenu(owner, e)
    local list, map = AnnounceChoices()
    ns.UI.OpenPicker(owner, list, nil, nil, function(label)
        if map[label] then History.Announce(e, map[label]) end
    end)
end

--------------------------------------------------------------------------------
-- Filters. Not saved between sessions.
--------------------------------------------------------------------------------
local ANY_QUALITY, ANY_PLACE = "All qualities", "All locations"
local filter = { text = "", quality = ANY_QUALITY, place = ANY_PLACE }

local function ItemName(e)
    return e.link:match("%[(.-)%]") or ns.ItemInfo(e.link) or "?"
end

-- Looked up again for items the client didn't know yet when they were logged.
local function ItemQuality(e)
    if not e.quality then
        local _, _, quality = ns.ItemInfo(e.link)
        e.quality = quality
    end
    return e.quality
end

local function QualityLabel(q)
    return _G["ITEM_QUALITY" .. q .. "_DESC"] or "Quality " .. q
end

-- "Dungeon" and "Dungeon: Deadmines"; the second is nil without a zone.
local function PlaceLabels(e)
    local kind = PLACE[e.place] or "Unknown"
    return kind, e.zone and e.zone ~= "" and (kind .. ": " .. e.zone) or nil
end

-- The choices only offer what is in the log.
function History.QualityChoices()
    local seen, list = {}, {}
    for _, e in ipairs(entries) do
        local q = ItemQuality(e)
        if q and not seen[q] then
            seen[q] = true
            list[#list + 1] = q
        end
    end
    table.sort(list)
    for i, q in ipairs(list) do list[i] = QualityLabel(q) end
    table.insert(list, 1, ANY_QUALITY)
    return list
end

-- Sorting puts every kind of place right above its own zones.
function History.PlaceChoices()
    local seen, list = {}, {}
    local function Add(label)
        if label and not seen[label] then
            seen[label] = true
            list[#list + 1] = label
        end
    end
    for _, e in ipairs(entries) do
        local kind, zone = PlaceLabels(e)
        Add(kind)
        Add(zone)
    end
    table.sort(list)
    table.insert(list, 1, ANY_PLACE)
    return list
end

local function Filtered()
    return filter.text ~= "" or filter.quality ~= ANY_QUALITY or filter.place ~= ANY_PLACE
end

local function Matches(e)
    if filter.quality ~= ANY_QUALITY then
        local q = ItemQuality(e)
        if not q or QualityLabel(q) ~= filter.quality then return false end
    end
    if filter.place ~= ANY_PLACE then
        local kind, zone = PlaceLabels(e)
        if kind ~= filter.place and zone ~= filter.place then return false end
    end
    return filter.text == "" or ItemName(e):lower():find(filter.text, 1, true) ~= nil
end

-- Items are collapsed to one line until clicked. Not saved between sessions.
local expanded = setmetatable({}, { __mode = "k" })

function History.ToggleEntry(e)
    expanded[e] = not expanded[e] or nil
    History.Changed()
end

-- Everything shown below an expanded item.
local function AddDetails(Add, e)
    Add({ type = "place", entry = e })
    if not e.winner then
        local text = "No result recorded"
        if e.allPassed then
            text = "Everyone passed"
        elseif Now() - e.t <= ROLL_WINDOW then
            text = "Rolling..."
        end
        Add({ type = "note", text = text })
    end
    for _, r in ipairs(History.SortedRolls(e)) do
        Add({ type = "roll", roll = r, won = r.name == e.winner })
    end
    Add({ type = "gap" })
end

-- The window only draws the lines in view, so every line has the same height.
function History.BuildLines()
    local lines = {}
    local function Add(line) lines[#lines + 1] = line end
    for i = #entries, 1, -1 do
        local e = entries[i]
        if Matches(e) then
            Add({ type = "item", entry = e, open = expanded[e] })
            if expanded[e] then AddDetails(Add, e) end
        end
    end
    return lines
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local LINE_H, VISIBLE = 20, 24
local WIDTH = 440
local LIST_TOP = 72          -- below the title and the filters
local window, lines
local queued = false

local function ItemLook(e)
    local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.id)
        or GetItemIcon and GetItemIcon(e.id)
    return ItemName(e), icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function DrawLine(f, line)
    f.line = line
    f.icon:Hide()
    f.arrow:Hide()
    f.bg:Hide()
    f.left:SetText("")
    f.right:SetText("")
    f:EnableMouse(line ~= nil and line.type == "item")
    if not line then return end

    f.left:SetPoint("LEFT", 26, 0)
    f.left:SetTextColor(0.6, 0.6, 0.6)
    f.right:SetTextColor(0.6, 0.6, 0.6)

    if line.type == "item" then
        local name, icon = ItemLook(line.entry)
        f.arrow:SetTexture(line.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
        f.arrow:Show()
        f.icon:SetPoint("LEFT", 22, 0)
        f.icon:SetTexture(icon)
        f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        f.icon:Show()
        f.bg:SetColorTexture(1, 1, 1, line.open and 0.14 or 0.07)
        f.bg:Show()
        f.left:SetPoint("LEFT", 44, 0)
        f.left:SetText(name)
        f.left:SetTextColor(ns.QualityColor(ItemQuality(line.entry)))
        f.right:SetText(date("%b %d, %H:%M", line.entry.t))
    elseif line.type == "place" then
        f.left:SetText(History.PlaceText(line.entry))
    elseif line.type == "note" then
        f.left:SetText(line.text)
    elseif line.type == "roll" then
        local r = line.roll
        local word = ns.ROLL_WORD[r.kind]
        if line.won then
            f.bg:SetColorTexture(0.2, 0.8, 0.3, 0.18)
            f.bg:Show()
        end
        if word then
            f.icon:SetPoint("LEFT", 28, 0)
            f.icon:SetTexture(ns.RollIcon(r.kind))
            f.icon:SetTexCoord(0, 1, 0, 1)
            f.icon:Show()
        end
        f.left:SetPoint("LEFT", 50, 0)
        local me = r.name == ns.PlayerName() and " (me)" or ""
        f.left:SetText(ns.ColoredName(r.name, r.class) .. me .. (line.won and "  |cff33ff66Winner|r" or ""))
        f.left:SetTextColor(0.9, 0.9, 0.9)

        word = word or (r.kind == "none" and "No roll") or ""
        local c = ns.db.kindColors[r.kind]
        if c then f.right:SetTextColor(c[1], c[2], c[3]) end
        f.right:SetText(r.roll and (word .. "  |cffffffff" .. r.roll .. "|r") or word)
    end
end

local function Draw()
    local offset = math.floor(window.bar:GetValue() + 0.5)
    for i, f in ipairs(window.rows) do DrawLine(f, lines[offset + i]) end
end

local function Rebuild()
    lines = History.BuildLines()
    local max = math.max(0, #lines - VISIBLE)
    window.bar:SetMinMaxValues(0, max)   -- also clamps the current position
    window.bar:SetShown(max > 0)
    window.empty:SetText(#entries > 0 and "No items match these filters."
        or "Items your group rolls for will be listed here.")
    window.empty:SetShown(#lines == 0)
    window.reset:SetShown(Filtered())
    Draw()
end

-- Redraws an open window, once per burst of updates.
function History.Changed()
    if queued or not (window and window:IsShown()) then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        if window:IsShown() then Rebuild() end
    end)
end

local function CreateLine(parent, index)
    local f = CreateFrame("Button", nil, parent)
    f:SetSize(WIDTH - 40, LINE_H)
    f:SetPoint("TOPLEFT", 12, -LIST_TOP - (index - 1) * LINE_H)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetPoint("TOPLEFT", 0, -1)   -- leaves a thin line between collapsed items
    f.bg:SetPoint("BOTTOMRIGHT")
    f.arrow = f:CreateTexture(nil, "ARTWORK")
    f.arrow:SetSize(14, 14)
    f.arrow:SetPoint("LEFT", 4, 0)
    f:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    f:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(16, 16)
    f.right = ns.UI.NewText(f, 12)
    f.right:SetPoint("RIGHT", -6, 0)
    f.left = ns.UI.NewText(f, 12)
    f.left:SetPoint("RIGHT", f.right, "LEFT", -8, 0)
    f.left:SetJustifyH("LEFT")
    f.left:SetWordWrap(false)

    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnEnter", function(self)
        if not (self.line and self.line.type == "item") then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.line.entry.link)
        GameTooltip:AddLine("Right-click: announce the results in chat", 0.4, 0.8, 1)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:SetScript("OnClick", function(self, button)
        if not (self.line and self.line.type == "item") then return end
        if button == "RightButton" then
            GameTooltip:Hide()
            OpenAnnounceMenu(self, self.line.entry)
        elseif IsModifierKeyDown() then
            if HandleModifiedItemClick then HandleModifiedItemClick(self.line.entry.link) end
        else
            GameTooltip:Hide()   -- it would cover the details
            History.ToggleEntry(self.line.entry)
        end
    end)
    return f
end

-- After a filter changed: show the newest match.
local function ApplyFilters()
    window.bar:SetValue(0)
    Rebuild()
end

local function BuildFilters(f)
    local UI = ns.UI
    local search = UI.MakeEditBox(f, 140)
    search:SetPoint("TOPLEFT", 12, -42)
    local hint = UI.NewText(search, 12, 0.5, 0.5, 0.5)
    hint:SetPoint("LEFT", 8, 0)
    hint:SetText("Search items")
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        hint:SetShown(text == "")
        text = strtrim(text):lower()
        if text == filter.text then return end
        filter.text = text
        ApplyFilters()
    end)

    local function Choice(key, w, listFn)
        local b = UI.MakeDropdown(f, w, listFn, function() return filter[key] end, function(v)
            filter[key] = v
            ApplyFilters()
        end)
        b.text:SetText(filter[key])
        return b
    end
    local quality = Choice("quality", 110, History.QualityChoices)
    quality:SetPoint("LEFT", search, "RIGHT", 6, 0)
    local place = Choice("place", 154, History.PlaceChoices)
    place:SetPoint("LEFT", quality, "RIGHT", 6, 0)

    f.reset = UI.MakeButton(f, "Reset filters", 130, 24)
    f.reset:SetPoint("BOTTOMLEFT", 16, 12)
    f.reset:SetScript("OnClick", function()
        filter.text, filter.quality, filter.place = "", ANY_QUALITY, ANY_PLACE
        search:SetText("")
        search:ClearFocus()
        quality.text:SetText(ANY_QUALITY)
        place.text:SetText(ANY_PLACE)
        ApplyFilters()
    end)
end

local function BuildWindow()
    local UI = ns.UI
    local f = CreateFrame("Frame", "SpoilsHistory", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    window = f
    f:Hide()
    f:SetSize(WIDTH, LIST_TOP + VISIBLE * LINE_H + 46)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    UI.FlatBackdrop(f, { 0.07, 0.07, 0.08, 0.97 }, { 0, 0, 0, 1 })
    tinsert(UISpecialFrames, "SpoilsHistory")

    local title = UI.NewText(f, 15, 1, 1, 1)
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("Roll history")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    UI.AddScaler(f, "historyScale", 40)

    f.empty = UI.NewText(f, 13, 0.6, 0.6, 0.6)
    f.empty:SetPoint("CENTER")

    BuildFilters(f)

    f.rows = {}
    for i = 1, VISIBLE do f.rows[i] = CreateLine(f, i) end

    local bar = CreateFrame("Slider", nil, f)
    f.bar = bar
    bar:SetOrientation("VERTICAL")
    bar:SetPoint("TOPRIGHT", -10, -LIST_TOP)
    bar:SetSize(10, VISIBLE * LINE_H)
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(0, 0, 0, 0.4)
    local thumb = bar:CreateTexture(nil, "ARTWORK")
    thumb:SetColorTexture(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 0.8)
    thumb:SetSize(10, 40)
    bar:SetThumbTexture(thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:SetScript("OnValueChanged", function() if lines then Draw() end end)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        GameTooltip:Hide()
        bar:SetValue(bar:GetValue() - delta * 3)
    end)

    local clear = UI.MakeConfirmButton(f, "Clear all history", 130, 24, function()
        wipe(entries)
        Rebuild()
    end)
    clear:SetPoint("BOTTOMRIGHT", -16, 12)

    f:SetScript("OnShow", function()
        bar:SetValue(0)
        Rebuild()
    end)
    f:SetScript("OnHide", UI.HidePicker)
end

function History.Toggle()
    if not ns.db then return end
    if not window then BuildWindow() end
    window:SetShown(not window:IsShown())
end

-- Key binding (Bindings.xml): its script can only reach globals.
BINDING_NAME_SPOILS_HISTORY = "Toggle roll history"
function Spoils_ToggleHistory() History.Toggle() end
