--[[---------------------------------------------------------------------------
  Spoils - core
  Replaces Blizzard's group loot roll frames with a compact, customizable design.

  Slash commands:  /spoils            open the options window
                   /spoils move       unlock / lock the frame position
                   /spoils test       show fake rolls to preview the look
                   /spoils history    show the log of past rolls
                   /spoils profile    list profiles, or switch: /spoils profile <name>
                   /spoils purge      delete history older than the chosen limit
                   /spoils minimap    show / hide the minimap button
                   /spoils reset      reset the frame position
-----------------------------------------------------------------------------]]

local ADDON_NAME, ns = ...
local Media = ns.Media
local db

local BTN  = "Interface\\Buttons\\UI-GroupLoot-"
local FLAT = "Interface\\Buttons\\WHITE8X8"
local FADE_TIME = 0.4

--------------------------------------------------------------------------------
-- Static data
--------------------------------------------------------------------------------
local ROLL = {
    need  = { id = 1, tex = "Dice", label = NEED or "Need" },
    greed = { id = 2, tex = "Coin", label = GREED or "Greed" },
    pass  = { id = 0, tex = "Pass", label = PASS or "Pass" },
}
local KINDS  = { "need", "greed", "pass" }
local LETTER = { need = "N", greed = "G", pass = "X" }
local WORD   = { need = NEED or "Need", greed = GREED or "Greed", pass = PASS or "Pass" }

local function RollIcon(kind) return BTN .. ROLL[kind].tex .. "-Up" end
ns.RollIcon, ns.ROLL_WORD = RollIcon, WORD

ns.LISTS = {
    outline     = { "None", "Outline", "Thick Outline" },
    barColor    = { "Item quality", "Custom color" },
    buttonStyle = { "Classic", "Flat Icons", "Letters", "Pills", "Minimal" },
    tipName      = { "Full name", "First name", "First name, last initial", "Last name" },
    tipNameColor = { "Class", "Roll type", "Custom color" },
    -- starts at item quality 2, see MinQuality in History.lua
    historyQuality = { "Uncommon (green)", "Rare (blue)", "Epic (purple)", "Legendary (orange)" },
    historyKeep = { "1 day", "3 days", "7 days", "14 days", "30 days", "60 days", "90 days", "180 days", "365 days", "Forever" },
}
local OUTLINE_FLAGS = { ["None"] = "", ["Outline"] = "OUTLINE", ["Thick Outline"] = "THICKOUTLINE" }

-- Button styles. icon = draw the Blizzard dice/coin art, bg = background box
-- ("kind" = tinted with the roll color, true = dark box with colored edge),
-- label = "letter" or "word", wide/tall = size multipliers for non-square.
local STYLES = {
    ["Classic"]    = { icon = true },
    ["Flat Icons"] = { icon = true, inset = 3, bg = true },
    ["Letters"]    = { bg = true, label = "letter" },
    ["Pills"]      = { bg = "kind", label = "word", wide = 2.0, tall = 0.72 },
    ["Minimal"]    = { label = "word", wide = 1.7, tall = 0.6 },
}

ns.DEFAULTS = {
    -- layout
    scale = 1, width = 340, iconSize = 58, spacing = 6, growUp = false, fadeDelay = 4,
    showIlvl = true, showCount = true, showPass = true, showPassesTooltip = false,
    lockPosition = false,
    hideNative = true,
    -- text
    font = "Friz Quadrata", outline = "Outline", nameSize = 13, smallSize = 11,
    -- bar
    showTimer = true, barTexture = "Flat", barHeight = 16, barColorMode = "Item quality",
    barColor = { 0.25, 0.6, 1, 1 }, barBgColor = { 0.08, 0.08, 0.08, 0.9 }, barBorder = true,
    -- background
    bgTexture = "None", bgColor = { 0.05, 0.05, 0.06, 0.85 },
    borderTexture = "None", borderColor = { 0, 0, 0, 1 }, borderSize = 8, bgPadding = 4,
    qualityBorder = false,
    -- buttons
    btnStyle = "Classic", btnSize = 28, btnSpacing = 4,
    kindColors = {
        need  = { 0.25, 0.85, 0.35, 1 },
        greed = { 1.00, 0.82, 0.20, 1 },
        pass  = { 0.85, 0.30, 0.30, 1 },
    },
    -- roll tooltips
    tipName = "Full name", tipNameColor = "Class", tipCustomColor = { 1, 1, 1, 1 },
    tipFont = "Friz Quadrata", tipOutline = "None", tipSize = 12,
    tipBgTexture = "Blizzard Tooltip", tipBgColor = { 0.09, 0.09, 0.19, 1 },
    tipBorderTexture = "Blizzard Tooltip", tipBorderColor = { 1, 1, 1, 1 }, tipBorderSize = 12,
    -- roll history
    historyAll = true, historyDungeon = true, historyRaid = true,
    historyQuality = "Uncommon (green)",
    -- minimap button
    minimap = { hide = false, angle = 215 },
}

-- Shared by every profile, so that trying out a profile can't shorten how long
-- history is kept.
ns.GLOBAL_DEFAULTS = {
    historyKeep = "90 days",
    configScale = 1, historyScale = 1,   -- size of the windows themselves
}

local function CopyTable(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = CopyTable(v) end
    return c
end

local function MergeDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = CopyTable(v)
        elseif type(v) == "table" and type(target[k]) == "table" then
            MergeDefaults(target[k], v)
        end
    end
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
local active, pool = {}, {}

-- Some clients hand addons protected ("secret") values that can't be read or saved.
local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
ns.Plain = Plain

-- WoW Forever characters have a first and a last name. Unit functions return
-- them separately; roll messages and C_LootHistory use "First Last".
local function FullName(unit)
    local first, last = (UnitNameUnmodified or UnitName)(unit)
    first, last = Plain(first), Plain(last)
    if first and last and last ~= "" and RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
        return first .. " " .. last, first
    end
    return first, first
end

local playerName, playerFirst = FullName("player")
function ns.PlayerName() return playerName, playerFirst end

--------------------------------------------------------------------------------
-- Anchor (movable)
--------------------------------------------------------------------------------
local anchor = CreateFrame("Frame", "SpoilsAnchor", UIParent)
anchor:SetSize(340, 58)
anchor:SetPoint("LEFT", UIParent, "LEFT", 220, 0)
anchor:SetClampedToScreen(true)
anchor:SetMovable(true)
anchor:RegisterForDrag("LeftButton")

anchor.bg = anchor:CreateTexture(nil, "BACKGROUND")
anchor.bg:SetAllPoints()
anchor.bg:SetColorTexture(0.1, 0.8, 0.2, 0.35)
anchor.bg:Hide()

anchor.label = anchor:CreateFontString(nil, "OVERLAY")
anchor.label:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
anchor.label:SetPoint("BOTTOM", anchor, "TOP", 0, 6)
anchor.label:SetText("Spoils - drag to move, /spoils move to lock")
anchor.label:Hide()

local function SavePosition()
    local p, _, rp, x, y = anchor:GetPoint()
    if db and p then db.pos = { p, rp, x, y } end
end

anchor:SetScript("OnDragStart", function(self) self:StartMoving() end)
anchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
end)

function ns.SetUnlocked(unlocked)
    anchor:EnableMouse(unlocked)
    if ns.RefreshHandle then C_Timer.After(0, ns.RefreshHandle) end
    anchor.bg:SetShown(unlocked)
    anchor.label:SetShown(unlocked)
end
function ns.IsUnlocked() return anchor:IsMouseEnabled() end
function ns.ToggleMove() ns.SetUnlocked(not anchor:IsMouseEnabled()) end

local function PlaceAnchor()
    anchor:ClearAllPoints()
    if db and db.pos then
        anchor:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
    else
        anchor:SetPoint("LEFT", UIParent, "LEFT", 220, 0)
    end
end

function ns.ResetPosition()
    if db then db.pos = nil end
    PlaceAnchor()
end

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------
local classCache = {}
local function ClassOf(name)
    local short = name:match("^([^-]+)") or name
    local class = classCache[short]
    if class then return class end

    local unit
    if short == playerName then
        unit = "player"
    else
        local n, prefix
        if IsInRaid() then n, prefix = GetNumGroupMembers(), "raid"
        else n, prefix = GetNumSubgroupMembers(), "party" end
        for i = 1, n do
            local u = prefix .. i
            if FullName(u) == short then unit = u break end
        end
    end
    if unit then
        local _, c = UnitClass(unit)
        class = c
        if class then classCache[short] = class end
    end
    return class
end
ns.ClassOf = ClassOf

-- class is optional: the history log passes the one it saved with the roll.
local function ColoredName(name, class)
    if not name then return "?" end
    local short = name:match("^([^-]+)") or name
    class = class or ClassOf(name)
    local col = class and RAID_CLASS_COLORS[class]
    if col then
        return format("|cff%02x%02x%02x%s|r", math.floor(col.r * 255 + 0.5), math.floor(col.g * 255 + 0.5), math.floor(col.b * 255 + 0.5), short)
    end
    return short
end
ns.ColoredName = ColoredName

local function QualityColor(q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end
ns.QualityColor = QualityColor

local function CountKeys(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- font and outline default to the ones for the rows
local function SetFontSafe(fs, size, font, outline)
    local flags = OUTLINE_FLAGS[outline or db.outline] or ""
    local path = Media.Fetch("font", font or db.font)
    if not fs:SetFont(path, size, flags) then
        fs:SetFont(STANDARD_TEXT_FONT, size, flags)
    end
end

local function HasBackground()
    return db.bgTexture ~= "None" or db.borderTexture ~= "None"
end

local function Pad()
    return HasBackground() and db.bgPadding or 0
end

--------------------------------------------------------------------------------
-- Drag bar: a slim handle above the top roll that moves the whole stack. It
-- works while the options window is open (the rows themselves never move).
--------------------------------------------------------------------------------
local handle = CreateFrame("Button", "SpoilsDragBar", anchor)
handle:SetHeight(16)
handle:SetFrameLevel(anchor:GetFrameLevel() + 20)
handle:RegisterForDrag("LeftButton")
handle:RegisterForClicks("RightButtonUp")
handle:Hide()

handle.bg = handle:CreateTexture(nil, "BACKGROUND")
handle.bg:SetAllPoints()
handle.bg:SetColorTexture(0.05, 0.05, 0.07, 0.92)

handle.line = handle:CreateTexture(nil, "BORDER")
handle.line:SetPoint("BOTTOMLEFT")
handle.line:SetPoint("BOTTOMRIGHT")
handle.line:SetHeight(2)
handle.line:SetColorTexture(0.25, 0.65, 1, 1)

handle.grips = {}
for i = 1, 3 do
    local g = handle:CreateTexture(nil, "ARTWORK")
    g:SetSize(10, 2)
    g:SetColorTexture(0.7, 0.7, 0.75, 0.8)
    g:SetPoint("TOPLEFT", handle, "TOPLEFT", 6, -4 - (i - 1) * 3)
    handle.grips[i] = g
end

handle.label = handle:CreateFontString(nil, "OVERLAY")
handle.label:SetPoint("CENTER", 0, 1)
handle.label:SetTextColor(0.85, 0.85, 0.9)

handle:SetHighlightTexture(FLAT, "ADD")
local hl = handle:GetHighlightTexture()
if hl then hl:SetVertexColor(1, 1, 1, 0.12) end

handle:SetScript("OnDragStart", function()
    if db and db.lockPosition then return end
    anchor:StartMoving()
end)
handle:SetScript("OnDragStop", function()
    anchor:StopMovingOrSizing()
    SavePosition()
end)
handle:SetScript("OnClick", function()
    if ns.ToggleConfig then ns.ToggleConfig() end
end)
handle:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Spoils")
    if db.lockPosition then
        GameTooltip:AddLine("Position is locked (options > General)", 1, 0.5, 0.4)
    else
        GameTooltip:AddLine("Drag to move the loot rolls", 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine("Right-click: options", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end)
handle:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- The bar is only for repositioning: shown while the options window is open
-- or after /spoils move, never during real loot rolls.
function ns.IsRepositioning()
    local cfg = _G.SpoilsConfig
    return (anchor:IsMouseEnabled() or (cfg and cfg:IsShown())) and true or false
end

-- Called whenever the rows are laid out: sits above the topmost row.
local function UpdateHandle()
    if not db then return end
    local show = ns.IsRepositioning()
    handle:SetShown(show and true or false)
    if not show then return end

    local pad = Pad()
    handle:SetWidth(db.width + 2 * pad)
    handle:ClearAllPoints()
    if db.growUp and #active > 0 then
        handle:SetPoint("BOTTOMLEFT", active[#active], "TOPLEFT", -pad, pad + 3)
    else
        handle:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", -pad, pad + 3)
    end

    SetFontSafe(handle.label, 10)
    handle.label:SetText(db.lockPosition and "Position locked" or "Drag to move")
    for _, g in ipairs(handle.grips) do g:SetShown(not db.lockPosition) end
end

--------------------------------------------------------------------------------
-- Button styling
--------------------------------------------------------------------------------
local function ApplyButtonStyle(b)
    local st = STYLES[db.btnStyle] or STYLES["Classic"]
    local kind = b.kind
    local col = db.kindColors[kind]
    local r, g, bl = col[1], col[2], col[3]

    local h = (kind == "pass") and math.max(14, math.floor(db.btnSize * 0.65)) or db.btnSize
    local w = h
    if st.wide then
        w = math.floor(h * st.wide)
        h = math.floor(h * st.tall)
    end
    b:SetSize(w, h)
    b.styleName = db.btnStyle

    -- artwork
    if st.icon then
        local inset = st.inset or 0
        b.icon:ClearAllPoints()
        b.icon:SetPoint("TOPLEFT", inset, -inset)
        b.icon:SetPoint("BOTTOMRIGHT", -inset, inset)
        b.icon:SetTexture(RollIcon(kind))
        b.icon:Show()
    else
        b.icon:Hide()
    end

    -- box
    if st.bg then
        b.edge:ClearAllPoints()
        b.edge:SetAllPoints()
        b.bg:ClearAllPoints()
        b.bg:SetPoint("TOPLEFT", 1, -1)
        b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
        if st.bg == "kind" then
            b.bg:SetColorTexture(r * 0.6, g * 0.6, bl * 0.6, 0.95)
            b.edge:SetColorTexture(0, 0, 0, 1)
        else
            b.bg:SetColorTexture(0.08, 0.08, 0.09, 0.92)
            b.edge:SetColorTexture(r, g, bl, 1)
        end
        b.bg:Show()
        b.edge:Show()
    else
        b.bg:Hide()
        b.edge:Hide()
    end

    -- text label
    if st.label then
        local size = math.max(9, math.min(14, math.floor(h * 0.55)))
        SetFontSafe(b.label, size)
        b.label:SetText(st.label == "letter" and LETTER[kind] or WORD[kind])
        if st.bg == "kind" then
            b.label:SetTextColor(1, 1, 1)
        else
            b.label:SetTextColor(r, g, bl)
        end
        b.label:Show()
    else
        b.label:Hide()
    end

    -- hover highlight
    if db.btnStyle == "Classic" then
        b:SetHighlightTexture(BTN .. "Dice-Highlight", "ADD")
        local ht = b:GetHighlightTexture()
        if ht then ht:SetVertexColor(1, 1, 1, 1) end
    else
        b:SetHighlightTexture(FLAT, "ADD")
        local ht = b:GetHighlightTexture()
        if ht then ht:SetVertexColor(1, 1, 1, 0.2) end
    end

    -- count badge
    SetFontSafe(b.count, db.smallSize)
    b.count:ClearAllPoints()
    b.count:SetPoint("BOTTOMRIGHT", 3, -2)
    b.count:SetShown(db.showCount)
end

local function SetButtonUsable(b, usable)
    b.usable = usable
    if usable then b:Enable() else b:Disable() end
    b:SetAlpha(usable and 1 or 0.35)
    b.icon:SetDesaturated(not usable)
end

--------------------------------------------------------------------------------
-- Row visuals
--------------------------------------------------------------------------------
local function UpdateRow(row)
    local d = row.data

    for _, kind in ipairs(KINDS) do
        local b = row.buttons[kind]
        local n = CountKeys(d[kind])
        b.count:SetText(n > 0 and tostring(n) or "")
    end

    local bar = row.bar
    local choice = row.myChoice
    if choice then
        bar.check:Show()
        bar.type:SetTexture(RollIcon(choice))
        bar.type:Show()
        bar.roll:SetText(row.myRoll and tostring(row.myRoll) or "")
        for kind, b in pairs(row.buttons) do
            b:Disable()
            b:SetAlpha(kind == choice and 1 or 0.3)
        end
    else
        bar.check:Hide()
        bar.type:Hide()
        bar.roll:SetText("")
    end

    if row.winner then
        bar.status:SetText("Won: " .. ColoredName(row.winner))
    elseif row.allPassed then
        bar.status:SetText("|cff999999Everyone passed|r")
    else
        bar.status:SetText("")
    end
end

-- Puts a background and border on a frame; both nil removes them.
local function ApplyBackdrop(f, bgFile, bgColor, edgeFile, edgeColor, size)
    if not f.SetBackdrop then return end
    if not (bgFile or edgeFile) then f:SetBackdrop(nil) return end
    local edgeSize = edgeFile and size or 0
    local inset = edgeFile and math.max(1, math.floor(edgeSize / 4)) or 0
    f:SetBackdrop({
        bgFile = bgFile, edgeFile = edgeFile,
        tile = true, tileSize = 16, edgeSize = edgeSize,
        insets = { left = inset, right = inset, top = inset, bottom = inset },
    })
    f:SetBackdropColor(unpack(bgColor))
    f:SetBackdropBorderColor(unpack(edgeColor))
end

--------------------------------------------------------------------------------
-- Roll tooltips: who chose what, shown when hovering a row or a roll button.
-- They have a frame of their own, because styling GameTooltip would change
-- every other tooltip in the game too.
--------------------------------------------------------------------------------
local function CreateTip(name)
    local t = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    t:SetFrameStrata("TOOLTIP")
    t:SetClampedToScreen(true)
    t:Hide()
    t.lines, t.used = {}, 0
    return t
end

local tip = CreateTip("SpoilsTooltip")                 -- .row and .kind: what it shows
local previewTip = CreateTip("SpoilsTooltipPreview")   -- next to the options window

local function TipLine(t, text, r, g, b, right, size)
    t.used = t.used + 1
    local line = t.lines[t.used]
    if not line then
        line = {
            left  = t:CreateFontString(nil, "OVERLAY"),
            right = t:CreateFontString(nil, "OVERLAY"),
        }
        t.lines[t.used] = line
    end
    size = size or db.tipSize
    SetFontSafe(line.left, size, db.tipFont, db.tipOutline)
    SetFontSafe(line.right, size, db.tipFont, db.tipOutline)
    line.left:SetText(text)
    line.left:SetTextColor(r, g, b)
    line.right:SetText(right or "")
    line.right:SetTextColor(0.2, 1, 0.2)
end

local function TipTitle(t, text, r, g, b)
    t.used = 0
    TipLine(t, text, r, g, b, nil, db.tipSize + 2)
end

-- Sizes the tooltip to its lines and shows it.
local function TipShow(t)
    local bgFile   = Media.Fetch("background", db.tipBgTexture)
    local edgeFile = Media.Fetch("border", db.tipBorderTexture)
    local pad = math.max(8, edgeFile and db.tipBorderSize or 0)   -- keeps text off the border

    local width, y = 0, pad
    for i, line in ipairs(t.lines) do
        local shown = i <= t.used
        line.left:SetShown(shown)
        line.right:SetShown(shown)
        if shown then
            line.left:ClearAllPoints()
            line.left:SetPoint("TOPLEFT", pad, -y)
            line.right:ClearAllPoints()
            line.right:SetPoint("TOPRIGHT", -pad, -y)
            local rightW = line.right:GetStringWidth()
            width = math.max(width, line.left:GetStringWidth() + (rightW > 0 and rightW + 16 or 0))
            y = y + math.max(line.left:GetStringHeight(), line.right:GetStringHeight()) + 3
        end
    end
    t:SetSize(width + 2 * pad, y - 3 + pad)
    ApplyBackdrop(t, bgFile, db.tipBgColor, edgeFile, db.tipBorderColor, db.tipBorderSize)
    t:Show()
end

-- The name as chosen on the Tooltip tab. Names without a last name stay as they are.
local function TipName(name)
    local short = name:match("^([^-]+)") or name
    local first, last = short:match("^(%S+)%s+(.+)$")
    if not first then return short end
    if db.tipName == "First name" then return first end
    if db.tipName == "Last name" then return last end
    if db.tipName == "First name, last initial" then
        -- one whole UTF-8 character, which can be several bytes
        return first .. " " .. (last:match("^[^\128-\191][\128-\191]*") or last) .. "."
    end
    return short
end

local function TipNameColor(name, class, kind)
    local mode = db.tipNameColor
    if mode == "Custom color" then return unpack(db.tipCustomColor, 1, 3) end
    if mode == "Roll type" then return unpack(db.kindColors[kind], 1, 3) end
    class = class or ClassOf(name)
    local col = class and RAID_CLASS_COLORS[class]
    if col then return col.r, col.g, col.b end
    return 1, 1, 1
end

-- Adds a line for everyone who chose this kind, highest roll first. Returns
-- whether there was anyone to list.
local function AddRollLines(t, data, kind, withIcon)
    local list = {}
    for who, e in pairs(data[kind]) do
        list[#list + 1] = { who = who, roll = e.roll, class = e.class }
    end
    table.sort(list, function(a, c)
        local ra, rc = a.roll or -1, c.roll or -1
        if ra ~= rc then return ra > rc end
        return a.who < c.who
    end)
    for _, e in ipairs(list) do
        local right = e.roll and tostring(e.roll) or ""
        if withIcon then right = right .. " |T" .. RollIcon(kind) .. ":16:16|t" end
        local r, g, b = TipNameColor(e.who, e.class, kind)
        TipLine(t, TipName(e.who), r, g, b, right)
    end
    return #list > 0
end

local function FillRollTip(t, info, data)
    TipTitle(t, info.name or "?", QualityColor(info.quality))
    local any = false
    for _, kind in ipairs(KINDS) do
        if kind ~= "pass" or db.showPassesTooltip then
            if AddRollLines(t, data, kind, true) then any = true end
        end
    end
    if not any then TipLine(t, "No rolls yet", 0.6, 0.6, 0.6) end
    TipShow(t)
end

local function ShowRollTooltip(row)
    tip.row, tip.kind = row, nil
    tip:ClearAllPoints()
    tip:SetPoint("TOPLEFT", row, "TOPRIGHT", 8 + Pad(), 0)
    FillRollTip(tip, row.info, row.data)
end

-- Need / Greed / Pass button: only the players who chose that button
local function ShowButtonTooltip(row, kind)
    tip.row, tip.kind = row, kind
    tip:ClearAllPoints()
    tip:SetPoint("BOTTOM", row.buttons[kind], "TOP", 0, 2)
    TipTitle(tip, ROLL[kind].label, 1, 0.82, 0)
    if not AddRollLines(tip, row.data, kind) then
        TipLine(tip, "No one yet", 0.6, 0.6, 0.6)
    end
    TipShow(tip)
end

local function RefreshTooltipIfHovered(row)
    if not tip:IsShown() or tip.row ~= row then return end
    if tip.kind then ShowButtonTooltip(row, tip.kind) else ShowRollTooltip(row) end
end

local PREVIEW_INFO = { name = "Lightforge Breastplate", quality = 3 }
local PREVIEW_DATA = {
    need  = { ["Thrallfan Stormborn"] = { roll = 97, class = "SHAMAN" },
              ["Mageface Emberlane"]  = { roll = 34, class = "MAGE" } },
    greed = { ["Bobthebuilder Stone"] = { roll = 12, class = "WARRIOR" } },
    pass  = { ["Sneakers Nightfall"]  = { class = "ROGUE" } },
}

-- A sample beside the options window while its Tooltip tab is open.
function ns.ShowTooltipPreview(window)
    previewTip:ClearAllPoints()
    previewTip:SetPoint("TOPLEFT", window, "TOPRIGHT", 8, 0)
    FillRollTip(previewTip, PREVIEW_INFO, PREVIEW_DATA)
end
function ns.HideTooltipPreview() previewTip:Hide() end

--------------------------------------------------------------------------------
-- Row styling (settings -> frames)
--------------------------------------------------------------------------------
local function StyleBackground(row)
    local bg = row.bgFrame
    local bgFile   = Media.Fetch("background", db.bgTexture)
    local edgeFile = Media.Fetch("border", db.borderTexture)
    if not bg.SetBackdrop or not (bgFile or edgeFile) then
        bg:Hide()
        return
    end
    local pad = db.bgPadding
    bg:ClearAllPoints()
    bg:SetPoint("TOPLEFT", row, "TOPLEFT", -pad, pad)
    bg:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", pad, -pad)

    ApplyBackdrop(bg, bgFile, db.bgColor, edgeFile, db.borderColor, db.borderSize)
    bg:Show()
end

local function StyleRow(row)
    local W, H = db.width, db.iconSize
    local barH = db.barHeight
    local topZone = math.max(10, H - barH - 3)

    row:SetSize(W, H)
    row.iconFrame:SetSize(H, H)

    SetFontSafe(row.iconFrame.ilvl, db.smallSize)
    SetFontSafe(row.name, db.nameSize)

    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row.iconFrame, "TOPRIGHT", 8, -topZone / 2)

    -- bar
    row.bar:SetStatusBarTexture(Media.Fetch("statusbar", db.barTexture))
    row.bar:SetHeight(barH)
    row.bar.bg:SetColorTexture(unpack(db.barBgColor))
    row.bar.edge:SetShown(db.barBorder)
    SetFontSafe(row.bar.time, db.smallSize)
    row.bar.time:SetShown(db.showTimer)
    row.bar.check:ClearAllPoints()
    if db.showTimer then
        row.bar.check:SetPoint("LEFT", row.bar.time, "RIGHT", 2, 0)
    else
        row.bar.check:SetPoint("LEFT", 5, 0)
    end
    row.lastSecs = nil
    SetFontSafe(row.bar.roll, db.smallSize + 1)
    SetFontSafe(row.bar.status, db.smallSize)

    -- buttons
    for _, kind in ipairs(KINDS) do
        ApplyButtonStyle(row.buttons[kind])
    end
    row.buttons.pass:ClearAllPoints()
    row.buttons.pass:SetPoint("RIGHT", row, "TOPRIGHT", -2, -topZone / 2)

    StyleBackground(row)
end

local function ApplyRowData(row)
    local info = row.info
    local r, g, b = QualityColor(info.quality)

    -- icon
    row.iconFrame.tex:SetTexture(info.texture)
    if db.qualityBorder then
        row.iconFrame.border:SetColorTexture(r, g, b, 1)
    else
        row.iconFrame.border:SetColorTexture(0, 0, 0, 1)
    end
    row.iconFrame.ilvl:SetText((db.showIlvl and row.ilvl) and tostring(row.ilvl) or "")

    -- name
    local label = info.name or "?"
    if info.count and info.count > 1 then label = label .. " x" .. info.count end
    row.name:SetWidth(0)
    row.name:SetText(label)
    row.name:SetTextColor(r, g, b)

    -- roll buttons: layout chain starting after the name
    local usable = { need = info.canNeed, greed = info.canGreed }
    local used, prev = 0, nil
    for _, kind in ipairs({ "need", "greed" }) do
        local btn = row.buttons[kind]
        btn:ClearAllPoints()
        do
            btn:Show()
            if prev then
                btn:SetPoint("LEFT", prev, "RIGHT", db.btnSpacing, 0)
                used = used + db.btnSpacing + btn:GetWidth()
            else
                btn:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
                used = used + 8 + btn:GetWidth()
            end
            prev = btn
            SetButtonUsable(btn, usable[kind] and true or false)
        end
    end
    local pass = row.buttons.pass
    pass:SetShown(db.showPass)
    SetButtonUsable(pass, true)
    local passW = db.showPass and (pass:GetWidth() + 6) or 0

    local maxName = math.max(60, db.width - db.iconSize - 8 - used - passW - 4)
    row.name:SetWidth(math.min(row.name:GetStringWidth() + 2, maxName))

    -- timer bar color
    local br, bg, bb = r, g, b
    if db.barColorMode == "Custom color" then
        br, bg, bb = db.barColor[1], db.barColor[2], db.barColor[3]
    end
    row.bar:SetStatusBarColor(br, bg, bb)
end

local function Refresh(row)
    StyleRow(row)
    ApplyRowData(row)
    UpdateRow(row)
end

function ns.RefreshHandle() UpdateHandle() end

local function Reflow()
    local step = db.iconSize + db.spacing + 2 * Pad()
    for i, row in ipairs(active) do
        row:ClearAllPoints()
        if db.growUp then
            row:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 0, (i - 1) * step)
        else
            row:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -(i - 1) * step)
        end
    end
    UpdateHandle()
end

--------------------------------------------------------------------------------
-- Row creation
--------------------------------------------------------------------------------
local function ReleaseRow(row)
    if tip.row == row then tip:Hide() end
    row:Hide()
    row.rollID, row.fadeAt = nil, nil
    for i, r in ipairs(active) do
        if r == row then table.remove(active, i) break end
    end
    pool[#pool + 1] = row
    Reflow()
end

local function DoRoll(row, kind)
    if row.test then
        row.myChoice = kind
        row.myRoll = (kind == "need" or kind == "greed") and math.random(1, 100) or nil
        row.data[kind][playerName] = { roll = row.myRoll }
        UpdateRow(row)
        RefreshTooltipIfHovered(row)
        return
    end
    if row.rollID then
        RollOnLoot(row.rollID, ROLL[kind].id)
    end
end

local function CreateRollButton(row, kind)
    local b = CreateFrame("Button", nil, row)
    b.kind = kind

    b.edge = b:CreateTexture(nil, "BACKGROUND", nil, -2)
    b.bg   = b:CreateTexture(nil, "BACKGROUND", nil, -1)
    b.icon = b:CreateTexture(nil, "ARTWORK")

    b.label = b:CreateFontString(nil, "OVERLAY")
    b.label:SetPoint("CENTER", 0, 0)

    b.count = b:CreateFontString(nil, "OVERLAY")
    b.count:SetTextColor(1, 1, 1)

    b:SetScript("OnClick", function() DoRoll(row, kind) end)
    b:SetScript("OnMouseDown", function(self)
        if self.styleName == "Classic" and self:IsEnabled() then
            self.icon:SetTexture(BTN .. ROLL[kind].tex .. "-Down")
        end
    end)
    b:SetScript("OnMouseUp", function(self)
        if self.styleName == "Classic" then
            self.icon:SetTexture(RollIcon(kind))
        end
    end)
    -- buttons are disabled after rolling; the tooltip should still work then
    b:SetMotionScriptsWhileDisabled(true)
    b:SetScript("OnEnter", function() ShowButtonTooltip(row, kind) end)
    b:SetScript("OnLeave", function() tip:Hide() end)
    return b
end

local function CreateRow()
    local row = CreateFrame("Frame", nil, anchor)
    row:EnableMouse(true)

    -- Background (style, border, padding) -----------------------------------
    row.bgFrame = CreateFrame("Frame", nil, row, BackdropTemplateMixin and "BackdropTemplate" or nil)
    row.bgFrame:SetFrameLevel(row:GetFrameLevel())
    row.bgFrame:Hide()

    -- Icon ------------------------------------------------------------------
    local iconFrame = CreateFrame("Button", nil, row)
    iconFrame:SetPoint("TOPLEFT")
    row.iconFrame = iconFrame

    iconFrame.border = iconFrame:CreateTexture(nil, "BACKGROUND")
    iconFrame.border:SetAllPoints()
    iconFrame.border:SetColorTexture(0, 0, 0, 1)

    iconFrame.tex = iconFrame:CreateTexture(nil, "ARTWORK")
    iconFrame.tex:SetPoint("TOPLEFT", 2, -2)
    iconFrame.tex:SetPoint("BOTTOMRIGHT", -2, 2)
    iconFrame.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    iconFrame.ilvl = iconFrame:CreateFontString(nil, "OVERLAY")
    iconFrame.ilvl:SetPoint("BOTTOM", 0, 4)
    iconFrame.ilvl:SetTextColor(1, 1, 1)

    iconFrame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if row.test then
            GameTooltip:SetText(row.info.name or "?", QualityColor(row.info.quality))
        elseif row.rollID then
            GameTooltip:SetLootRollItem(row.rollID)
        end
        GameTooltip:Show()
    end)
    iconFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    iconFrame:SetScript("OnClick", function()
        if row.info and row.info.link and HandleModifiedItemClick then
            HandleModifiedItemClick(row.info.link)
        end
    end)

    -- Name ------------------------------------------------------------------
    row.name = row:CreateFontString(nil, "OVERLAY")
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    -- Buttons ---------------------------------------------------------------
    row.buttons = {}
    for _, kind in ipairs(KINDS) do
        row.buttons[kind] = CreateRollButton(row, kind)
    end

    -- Timer bar -------------------------------------------------------------
    local bar = CreateFrame("StatusBar", nil, row)
    bar:SetPoint("BOTTOMLEFT", iconFrame, "BOTTOMRIGHT", 8, 3)
    bar:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -1, 3)
    bar:SetMinMaxValues(0, 1)
    row.bar = bar

    bar.edge = bar:CreateTexture(nil, "BACKGROUND", nil, -2)
    bar.edge:SetPoint("TOPLEFT", -1, 1)
    bar.edge:SetPoint("BOTTOMRIGHT", 1, -1)
    bar.edge:SetColorTexture(0, 0, 0, 1)

    bar.bg = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
    bar.bg:SetAllPoints()

    bar.time = bar:CreateFontString(nil, "OVERLAY")
    bar.time:SetPoint("LEFT", 6, 0)
    bar.time:SetWidth(34)
    bar.time:SetJustifyH("LEFT")
    bar.time:SetTextColor(1, 1, 1)

    bar.check = bar:CreateTexture(nil, "OVERLAY")
    bar.check:SetSize(14, 14)
    bar.check:SetPoint("LEFT", 5, 0)
    bar.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    bar.check:Hide()

    bar.type = bar:CreateTexture(nil, "OVERLAY")
    bar.type:SetSize(14, 14)
    bar.type:SetPoint("RIGHT", -4, 0)
    bar.type:Hide()

    bar.roll = bar:CreateFontString(nil, "OVERLAY")
    bar.roll:SetPoint("RIGHT", bar.type, "LEFT", -3, 0)
    bar.roll:SetTextColor(0.2, 1, 0.2)

    bar.status = bar:CreateFontString(nil, "OVERLAY")
    bar.status:SetPoint("CENTER")

    -- Hover tooltip with every roll -----------------------------------------
    row:SetScript("OnEnter", ShowRollTooltip)
    row:SetScript("OnLeave", function() tip:Hide() end)

    -- Timer / fade ----------------------------------------------------------
    row:SetScript("OnUpdate", function(self)
        local now = GetTime()

        if self.fadeAt then
            local t = now - self.fadeAt
            if t >= 0 then
                local a = 1 - t / FADE_TIME
                if a <= 0 then ReleaseRow(self) return end
                self:SetAlpha(a)
            end
        end

        local left = self.startTime + self.duration - now
        if left <= 0 then
            if self.test then
                -- preview rows restart so the countdown can be watched
                self.startTime = now
                left = self.duration
            else
                left = 0
                if not self.fadeAt then self.fadeAt = now + db.fadeDelay end
            end
        end
        self.bar:SetValue(left)

        if db.showTimer then
            local secs = math.ceil(left)
            if secs ~= self.lastSecs then
                self.lastSecs = secs
                if secs <= 0 then
                    self.bar.time:SetText("")
                else
                    local txt = secs >= 60 and format("%d:%02d", math.floor(secs / 60), secs % 60) or (secs .. "s")
                    self.bar.time:SetText(txt)
                    if secs <= 5 then
                        self.bar.time:SetTextColor(1, 0.35, 0.3)
                    else
                        self.bar.time:SetTextColor(1, 1, 1)
                    end
                end
            end
        end
    end)

    return row
end

--------------------------------------------------------------------------------
-- Add a roll
--------------------------------------------------------------------------------
-- Item APIs moved into C_Item on newer clients (WoW Forever): use whichever exists.
local function ItemInfo(link)
    local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if type(fn) ~= "function" then return end
    local ok, a, b, c3, d, e, f, g, h, i, j = pcall(fn, link)
    if ok then return a, b, c3, d, e, f, g, h, i, j end
end
ns.ItemInfo = ItemInfo

local function ItemLevel(link)
    local fn = (C_Item and C_Item.GetDetailedItemLevelInfo) or _G.GetDetailedItemLevelInfo
    if type(fn) ~= "function" then return end
    local ok, lvl = pcall(fn, link)
    if ok then return lvl end
end

local function AddRow(rollID, rollTime, info)
    local row = table.remove(pool) or CreateRow()

    row.rollID    = rollID
    row.test      = info.test
    row.info      = info
    row.itemID    = info.link and info.link:match("item:(%d+)") or ("fake" .. tostring(rollID))
    row.startTime = GetTime()
    row.duration  = rollTime / 1000
    row.data      = { need = {}, greed = {}, pass = {} }
    row.myChoice, row.myRoll, row.winner, row.allPassed, row.fadeAt = nil, nil, nil, nil, nil
    row:SetAlpha(1)

    -- item level (equippable items only)
    local ilvl = info.ilvl
    if not ilvl and info.link then
        local _, _, _, lvl, _, _, _, _, equipLoc = ItemInfo(info.link)
        lvl = ItemLevel(info.link) or lvl
        if type(lvl) == "number" and lvl > 1 and equipLoc and equipLoc ~= "" then ilvl = lvl end
    end
    row.ilvl = ilvl

    row.bar:SetMinMaxValues(0, row.duration)
    row.bar:SetValue(row.duration)

    active[#active + 1] = row
    Refresh(row)
    row:Show()
    Reflow()
    return row
end

local function FindRowByRollID(rollID)
    for _, row in ipairs(active) do
        if row.rollID == rollID then return row end
    end
end

local function FindRowByItemID(itemID)
    for _, row in ipairs(active) do
        if row.itemID == itemID then return row end
    end
end

--------------------------------------------------------------------------------
-- Applying settings to everything
--------------------------------------------------------------------------------
function ns.ApplyAll()
    if not db then return end

    local newScale = db.scale
    local oldScale = anchor:GetScale()
    if math.abs(oldScale - newScale) > 0.001 then
        local left, top = anchor:GetLeft(), anchor:GetTop()
        anchor:SetScale(newScale)
        if left and top then
            local x, y = left * oldScale / newScale, top * oldScale / newScale
            anchor:ClearAllPoints()
            anchor:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
            db.pos = { "TOPLEFT", "BOTTOMLEFT", x, y }
        end
    end

    anchor:SetSize(db.width, db.iconSize)
    for _, row in ipairs(active) do
        Refresh(row)
        RefreshTooltipIfHovered(row)
    end
    if previewTip:IsShown() then FillRollTip(previewTip, PREVIEW_INFO, PREVIEW_DATA) end
    Reflow()
end

function ns.ResetDefaults()
    local pos, angle = db.pos, db.minimap and db.minimap.angle
    for k in pairs(db) do db[k] = nil end
    MergeDefaults(db, ns.DEFAULTS)
    db.pos = pos
    if angle then db.minimap.angle = angle end
    ns.ApplyAll()
    if ns.UpdateMinimap then ns.UpdateMinimap() end
end

--------------------------------------------------------------------------------
-- Profiles: SpoilsDB.profiles holds named settings for the whole account,
-- SpoilsCharDB.profile is the one this character uses.
--------------------------------------------------------------------------------
local DEFAULT_PROFILE = "Default"
ns.DEFAULT_PROFILE = DEFAULT_PROFILE

-- Before profiles, SpoilsDB itself was the settings table.
local function LoadDB()
    SpoilsDB = SpoilsDB or {}
    SpoilsCharDB = SpoilsCharDB or {}
    if not SpoilsDB.profiles then
        local old, global = SpoilsDB, {}
        if (old.dbVersion or 0) < 2 then old.hideNative = true end
        old.dbVersion = nil
        for k in pairs(ns.GLOBAL_DEFAULTS) do
            global[k], old[k] = old[k], nil
        end
        SpoilsDB = { profiles = { [DEFAULT_PROFILE] = old }, global = global }
    end
    SpoilsDB.global = SpoilsDB.global or {}
    MergeDefaults(SpoilsDB.global, ns.GLOBAL_DEFAULTS)
    ns.global = SpoilsDB.global
end

local function UseProfile(name)
    local profiles = SpoilsDB.profiles
    if not (name and profiles[name]) then name = DEFAULT_PROFILE end   -- new character, or deleted
    profiles[name] = profiles[name] or {}
    SpoilsCharDB.profile = name

    db = profiles[name]
    ns.db = db
    MergeDefaults(db, ns.DEFAULTS)
    -- a saved choice that is no longer offered goes back to the default
    if not ns.History.MinQuality() then db.historyQuality = ns.DEFAULTS.historyQuality end

    anchor:SetScale(db.scale)
    PlaceAnchor()
    anchor:SetSize(db.width, db.iconSize)
end

function ns.CurrentProfile() return SpoilsCharDB.profile end

-- Default first, then by name.
function ns.ProfileList()
    local list = {}
    for name in pairs(SpoilsDB.profiles) do
        if name ~= DEFAULT_PROFILE then list[#list + 1] = name end
    end
    table.sort(list)
    table.insert(list, 1, DEFAULT_PROFILE)
    return list
end

local function FindProfile(name)
    for _, have in ipairs(ns.ProfileList()) do
        if have:lower() == name:lower() then return have end
    end
end

-- Returns false if there is no such profile (upper / lower case is ignored).
function ns.SwitchProfile(name)
    name = FindProfile(name)
    if not name then return false end
    -- an open color picker would go on editing the profile we are leaving
    if ColorPickerFrame and ColorPickerFrame:IsShown() then ColorPickerFrame:Hide() end
    UseProfile(name)
    ns.ApplyAll()
    if ns.UpdateMinimap then ns.UpdateMinimap() end
    if ns.Native then ns.Native.Refresh() end
    if ns.RefreshConfig then ns.RefreshConfig() end
    return true
end

-- Makes a copy of the current settings and switches to it. Returns false and
-- the reason if the name can't be used.
function ns.CreateProfile(name)
    name = (name or ""):gsub("|", ""):match("^%s*(.-)%s*$")
    if name == "" then return false, "type a name for the new profile first" end
    if FindProfile(name) then return false, "there already is a profile named " .. FindProfile(name) end
    SpoilsDB.profiles[name] = CopyTable(db)
    return ns.SwitchProfile(name)
end

-- Deletes the current profile; whoever used it is back on Default.
function ns.DeleteProfile()
    local name = ns.CurrentProfile()
    if name == DEFAULT_PROFILE then return end
    ns.SwitchProfile(DEFAULT_PROFILE)
    SpoilsDB.profiles[name] = nil
    if ns.RefreshConfig then ns.RefreshConfig() end
end

--------------------------------------------------------------------------------
-- Chat message parsing (who rolled what)
--------------------------------------------------------------------------------
-- The player can show up as "You", by first name only or by full name. Every
-- spelling is turned into playerName so nobody is listed twice.
local function CanonicalName(name, isSelf)
    if isSelf then return playerName, true end
    if not name then return nil, false end
    if name == playerName or name == playerFirst or name:lower() == (YOU or "You"):lower() then
        return playerName, true
    end
    return name, false
end
ns.CanonicalName = CanonicalName

-- Roll messages may start with a clickable "|HlootHistory:id|h[Loot]|h: " tag.
local function StripTag(s)
    return (s:gsub("|HlootHistory:[^|]*|h.-|h:?%s*", ""))
end

local function Compile(gs)
    local s = StripTag(gs):gsub("%%%d*%$?([sd])", function(t)
        return t == "d" and "\001" or "\002"
    end)
    s = s:gsub("[%(%)%.%[%]%*%+%-%?%^%$%%]", "%%%0")
    s = s:gsub("\001", "(%%d+)")
    s = s:gsub("\002", "(.-)")
    return "^" .. s .. "$"
end

-- First match wins, so specific messages come before the general ones that
-- would also match them ("Everyone passed on" / "%s passed on").
local DEFS = {
    { "LOOT_ROLL_ALL_PASSED",              "allpass" },
    { "LOOT_ROLL_PASSED_SELF_AUTO",        "pass",  me = true },
    { "LOOT_ROLL_PASSED_SELF",             "pass",  me = true },
    { "LOOT_ROLL_PASSED_AUTO",             "pass" },
    { "LOOT_ROLL_PASSED_AUTO_FEMALE",      "pass" },
    { "LOOT_ROLL_PASSED",                  "pass" },
    { "LOOT_ROLL_NEED_SELF",               "need",  me = true },
    { "LOOT_ROLL_NEED",                    "need" },
    { "LOOT_ROLL_GREED_SELF",              "greed", me = true },
    { "LOOT_ROLL_GREED",                   "greed" },
    { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS",  "need" },
    { "LOOT_ROLL_ROLLED_NEED",             "need" },
    { "LOOT_ROLL_ROLLED_GREED",            "greed" },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED",    "won",   me = true, with = "need" },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_GREED",   "won",   me = true, with = "greed" },
    { "LOOT_ROLL_WON_NO_SPAM_NEED",        "won",   with = "need" },
    { "LOOT_ROLL_WON_NO_SPAM_GREED",       "won",   with = "greed" },
    { "LOOT_ROLL_YOU_WON",                 "won",   me = true },
    { "LOOT_ROLL_WON",                     "won" },
}

local patterns = {}
for _, d in ipairs(DEFS) do
    local gs = _G[d[1]]
    if type(gs) == "string" then
        patterns[#patterns + 1] = { pat = Compile(gs), kind = d[2], me = d.me, with = d.with }
    end
end

-- Captures are told apart by what they look like, because their order differs
-- between messages, locales and clients.
local function ReadCaptures(caps)
    local link, roll, who
    for _, v in ipairs(caps) do
        if v:find("|Hitem:", 1, true) then
            link = link or v
        elseif v:match("^%d+$") then
            roll = roll or tonumber(v)
        elseif v ~= "" then
            who = who or v:gsub("|Hplayer:[^|]*|h%[?([^%]|]*)%]?|h", "%1")
                          :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        end
    end
    return link, roll, who
end

-- Returns { kind, link, who, isMe, roll, with } or nil.
--   kind: need / greed / pass / won / allpass.  with: what a winner won with.
function ns.ParseLootMessage(msg)
    msg = Plain(msg)
    if type(msg) ~= "string" then return end
    msg = StripTag(msg)
    for _, d in ipairs(patterns) do
        local caps = { msg:match(d.pat) }
        if caps[1] then
            local link, roll, who = ReadCaptures(caps)
            if not link then return end
            local name, isMe = CanonicalName(who, d.me)
            return { kind = d.kind, link = link, who = name, isMe = isMe, roll = roll, with = d.with }
        end
    end
end

local function OnLootMessage(msg)
    local m = ns.ParseLootMessage(msg)
    if not m then return end

    local row = FindRowByItemID(m.link:match("item:(%d+)"))
    if row then
        if m.kind == "won" then
            row.winner = m.who
            if not row.fadeAt or row.fadeAt < GetTime() + db.fadeDelay then
                row.fadeAt = GetTime() + db.fadeDelay + 2
            end
        elseif m.kind == "allpass" then
            row.allPassed = true
        elseif m.who then
            local entry = row.data[m.kind][m.who] or {}
            row.data[m.kind][m.who] = entry
            if m.roll then entry.roll = m.roll end
            if m.isMe then
                row.myChoice = m.kind
                if m.roll then row.myRoll = m.roll end
            end
        end
        UpdateRow(row)
        RefreshTooltipIfHovered(row)
    end

    ns.History.OnMessage(m)
end

--------------------------------------------------------------------------------
-- WoW Forever: who rolled what comes from C_LootHistory
--------------------------------------------------------------------------------
-- Enum.EncounterLootDropRollState: 0 NeedMainSpec, 1 NeedOffSpec, 2 Transmog,
-- 3 Greed, 4 NoRoll, 5 Pass
local STATE_KIND = { [0] = "need", [1] = "need", [3] = "greed", [5] = "pass" }

ns.STATE_KIND = STATE_KIND

local function ApplyDropToRow(row, info)
    row.data = { need = {}, greed = {}, pass = {} }
    for _, r in ipairs(info.rollInfos or {}) do
        local kind, name = STATE_KIND[r.state], Plain(r.playerName)
        if kind and name then
            row.data[kind][CanonicalName(name, r.isSelf)] = { roll = r.roll }
            if r.isSelf then
                row.myChoice = kind
                row.myRoll = r.roll
            end
        end
    end
    local winner = info.winner and Plain(info.winner.playerName)
    if winner then
        row.winner = CanonicalName(winner, info.winner.isSelf)
        if not row.fadeAt then row.fadeAt = GetTime() + db.fadeDelay + 2 end
    elseif info.allPassed then
        row.allPassed = true
    end
    UpdateRow(row)
    RefreshTooltipIfHovered(row)
end

function ns.SyncLootHistory(encounterID, lootListID)
    if not (C_LootHistory and C_LootHistory.GetSortedInfoForDrop) then return end
    if not encounterID or not lootListID then return end
    local ok, info = pcall(C_LootHistory.GetSortedInfoForDrop, encounterID, lootListID)
    if not ok or type(info) ~= "table" then return end

    local link = Plain(info.itemHyperlink)
    local itemID = link and link:match("item:(%d+)")
    if not itemID then return end
    local row = FindRowByItemID(itemID)
    if row then ApplyDropToRow(row, info) end

    ns.History.OnDrop(encounterID, lootListID, info)
end

--------------------------------------------------------------------------------
-- Test mode
--------------------------------------------------------------------------------
function ns.ClearTests()
    local i = 1
    while i <= #active do
        if active[i].test then
            ReleaseRow(active[i])
        else
            i = i + 1
        end
    end
end

function ns.RunTest()
    if not db then return end
    ns.ClearTests()

    local r1 = AddRow(-1, 20000, {
        test = true, name = "Painweaver Band", quality = 3, ilvl = 63,
        texture = "Interface\\Icons\\INV_Jewelry_Ring_21",
        canNeed = true, canGreed = true,
    })
    r1.data.need["Thrallfan Stormborn"] = { class = "SHAMAN" }
    r1.data.need["Mageface Emberlane"]  = { class = "MAGE" }
    r1.data.greed["Bobthebuilder Stone"] = { class = "WARRIOR" }
    UpdateRow(r1)

    local r2 = AddRow(-2, 30000, {
        test = true, name = "Lightforge Breastplate", quality = 3, ilvl = 63,
        texture = "Interface\\Icons\\INV_Chest_Plate03",
        canNeed = true, canGreed = true,
    })
    r2.data.need["Thrallfan Stormborn"] = { roll = 97, class = "SHAMAN" }
    r2.data.need["Mageface Emberlane"]  = { roll = 34, class = "MAGE" }
    r2.data.need[playerName]  = { roll = 91 }
    r2.data.greed["Bobthebuilder Stone"] = { roll = 12, class = "WARRIOR" }
    r2.myChoice, r2.myRoll = "need", 91
    UpdateRow(r2)

    local r3 = AddRow(-3, 45000, {
        test = true, name = "Hand of Edward the Odd", quality = 4, ilvl = 70,
        texture = "Interface\\Icons\\INV_Misc_Orb_05",
        canNeed = true, canGreed = true,
    })
    UpdateRow(r3)
end

function ns.ActiveCount() return #active end

--------------------------------------------------------------------------------
-- Starting a roll (with retries, debug output and a failsafe)
--------------------------------------------------------------------------------
local PREFIX = "|cff33ff99Spoils|r: "

function ns.Debug(msg)
    if db and db.debug then print(PREFIX .. "|cff999999" .. tostring(msg) .. "|r") end
end

-- If we cannot show a roll, give Blizzard's frame back so the player is never
-- left without a way to roll.
local function Failsafe(reason)
    print(PREFIX .. "could not show a loot roll (" .. tostring(reason) ..
        "). Blizzard's roll frames were restored; use /spoils debug and report this.")
    ns.failsafe = true   -- this session only; the saved setting is not touched
    if ns.Native then ns.Native.Refresh() end
end

local function Lenient(v) return v ~= false and v ~= 0 end

function ns.StartRoll(rollID, rollTime, attempt)
    attempt = attempt or 1
    if not rollID or FindRowByRollID(rollID) then return end

    local ok, texture, name, count, quality, bop, canNeed, canGreed
    if type(GetLootRollItemInfo) == "function" then
        ok, texture, name, count, quality, bop, canNeed, canGreed = pcall(GetLootRollItemInfo, rollID)
    end
    local link = type(GetLootRollItemLink) == "function" and GetLootRollItemLink(rollID) or nil
    ns.Debug(format("item info try %d: ok=%s name=%s link=%s quality=%s need=%s greed=%s",
        attempt, tostring(ok), tostring(name), tostring(link), tostring(quality),
        tostring(canNeed), tostring(canGreed)))

    -- fall back to the item link when the roll info is not there
    if (not name) and link then
        local n, _, q, _, _, _, _, _, _, tex = ItemInfo(link)
        if n then name, quality, texture = n, q, tex end
    end

    if not name then
        if attempt < 12 then
            C_Timer.After(0.25, function() ns.StartRoll(rollID, rollTime, attempt + 1) end)
        else
            Failsafe("no item info for roll " .. tostring(rollID))
        end
        return
    end

    local built, err = pcall(AddRow, rollID, tonumber(rollTime) or 60000, {
        texture = texture or "Interface\\Icons\\INV_Misc_QuestionMark",
        name = name, count = count, quality = quality or 1, link = link,
        canNeed = Lenient(canNeed), canGreed = Lenient(canGreed),
    })
    if not built then
        Failsafe(err)
        return
    end
    ns.failsafe = nil
    ns.Debug("roll shown: " .. tostring(name))
    if ns.Native then ns.Native.Refresh() end
    ns.History.OnStart(rollID, link, quality)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")

ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        LoadDB()
        UseProfile(SpoilsCharDB.profile)

    elseif event == "PLAYER_LOGIN" then
        playerName, playerFirst = FullName("player")
        ns.History.Load()
        -- Stop Blizzard from opening its own roll frames. The old-client route
        -- (unregister on UIParent) is harmless on newer clients, which is why the
        -- frames are also hidden directly (Native.lua) - that works everywhere.
        pcall(UIParent.UnregisterEvent, UIParent, "START_LOOT_ROLL")
        pcall(UIParent.UnregisterEvent, UIParent, "CANCEL_LOOT_ROLL")
        ev:RegisterEvent("START_LOOT_ROLL")
        ev:RegisterEvent("CANCEL_LOOT_ROLL")
        ev:RegisterEvent("CHAT_MSG_LOOT")
        pcall(ev.RegisterEvent, ev, "LOOT_HISTORY_UPDATE_DROP")
        if ns.Native then ns.Native.Install() end
        if ns.InitMinimap then ns.InitMinimap() end
        ns.History.Purge()
        local _, build = GetBuildInfo()
        print(PREFIX .. "loaded (client build " .. tostring(build) .. "). /spoils for options.")

    elseif event == "START_LOOT_ROLL" then
        ns.Debug("START_LOOT_ROLL rollID=" .. tostring(arg1) .. " time=" .. tostring(arg2))
        ns.StartRoll(arg1, arg2)

    elseif event == "CANCEL_LOOT_ROLL" then
        local row = FindRowByRollID(arg1)
        if row and not row.fadeAt then
            row.fadeAt = GetTime() + db.fadeDelay
        end

    elseif event == "CHAT_MSG_LOOT" then
        OnLootMessage(arg1)

    elseif event == "LOOT_HISTORY_UPDATE_DROP" then
        ns.Debug("LOOT_HISTORY_UPDATE_DROP " .. tostring(arg1) .. ", " .. tostring(arg2))
        ns.SyncLootHistory(arg1, arg2)
    end
end)

--------------------------------------------------------------------------------
-- Event sniffer (/spoils events): prints every loot / roll related event the
-- client fires, so we can see what WoW Forever actually sends.
--------------------------------------------------------------------------------
local sniffer
local function ToggleSniffer()
    if not sniffer then
        sniffer = CreateFrame("Frame")
        sniffer:SetScript("OnEvent", function(_, event, ...)
            if event:find("LOOT") or event:find("ROLL") then
                local parts = {}
                for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
                print(PREFIX .. "|cff66ccffevent|r " .. event .. " " .. table.concat(parts, ", "))
            end
        end)
    end
    if sniffer.on then
        sniffer:UnregisterAllEvents()
        sniffer.on = false
        print(PREFIX .. "event sniffer off")
    else
        sniffer:RegisterAllEvents()
        sniffer.on = true
        print(PREFIX .. "event sniffer on - loot / roll events will print here")
    end
end

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------
SLASH_SPOILS1 = "/spoils"
SlashCmdList["SPOILS"] = function(msg)
    local rest = (msg or ""):match("^%s*%S+%s+(.-)%s*$") or ""
    msg = (msg or ""):lower():match("^%s*(%S*)")
    if msg == "" or msg == "config" or msg == "options" then
        if ns.ToggleConfig then ns.ToggleConfig() end
    elseif msg == "move" then
        ns.ToggleMove()
    elseif msg == "lock" then
        db.lockPosition = not db.lockPosition
        ns.ApplyAll()
        print("|cff33ff99Spoils|r: position " .. (db.lockPosition and "locked" or "unlocked"))
    elseif msg == "test" then
        ns.RunTest()
    elseif msg == "history" or msg == "log" then
        ns.History.Toggle()
    elseif msg == "profile" or msg == "profiles" then
        if rest == "" then
            print(PREFIX .. "using profile " .. ns.CurrentProfile() .. ". Available: " .. table.concat(ns.ProfileList(), ", "))
        elseif ns.SwitchProfile(rest) then
            print(PREFIX .. "switched to profile " .. ns.CurrentProfile())
        else
            print(PREFIX .. "no profile named " .. rest .. ". Available: " .. table.concat(ns.ProfileList(), ", "))
        end
    elseif msg == "purge" then
        ns.History.PurgeNow()
    elseif msg == "reset" then
        ns.ResetPosition()
    elseif msg == "events" then
        ToggleSniffer()
    elseif msg == "debug" then
        db.debug = not db.debug
        print(PREFIX .. "debug " .. (db.debug and "on - roll something and report the grey lines" or "off"))
    elseif msg == "native" then
        db.hideNative = not db.hideNative
        if ns.Native then ns.Native.Refresh() end
        print("|cff33ff99Spoils|r: Blizzard's roll frames " .. (db.hideNative and "hidden" or "shown"))
    elseif msg == "minimap" then
        db.minimap.hide = not db.minimap.hide
        if ns.UpdateMinimap then ns.UpdateMinimap() end
    else
        print("|cff33ff99Spoils|r: /spoils [config] | history | purge | profile [name] | move | lock | test | native | debug | events | minimap | reset")
    end
end
