--------------------------------------------------------------------------------
-- Options window: tabs for General / Text / Bars / Background / Buttons.
-- Changes apply live to a preview of the roll frames shown while it is open.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local Media = ns.Media

local FLAT   = "Interface\\Buttons\\WHITE8X8"
local FONT   = STANDARD_TEXT_FONT
local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil
local ACCENT = { 0.25, 0.65, 1.0 }

local PANEL_W, PANEL_H = 560, 570
local ROW_H   = 28
local LABEL_W = 200
local CTRL_X  = LABEL_W + 10

local config            -- the main window
local picker            -- shared dropdown list

--------------------------------------------------------------------------------
-- Settings access ("minimap.hide" style paths supported)
--------------------------------------------------------------------------------
local function Resolve(path)
    local t = ns.db
    local last = path
    for part in path:gmatch("([^.]+)%.") do
        t = t[part]
    end
    last = path:match("([^.]+)$")
    return t, last
end
local function Get(path) local t, k = Resolve(path) return t[k] end
local function Set(path, v) local t, k = Resolve(path) t[k] = v end

--------------------------------------------------------------------------------
-- Small UI helpers
--------------------------------------------------------------------------------
local function FlatBackdrop(f, bg, edge)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    f:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1)
end

local function NewText(parent, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size or 12, "")
    fs:SetTextColor(r or 0.9, g or 0.9, b or 0.9)
    return fs
end

local function MakeButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, BACKDROP_TPL)
    b:SetSize(w, h or 22)
    FlatBackdrop(b, { 0.14, 0.14, 0.16, 1 }, { 0, 0, 0, 1 })
    b.text = NewText(b, 12)
    b.text:SetPoint("CENTER")
    b.text:SetText(text)
    b:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then self:SetBackdropColor(0.22, 0.22, 0.26, 1) end
    end)
    b:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then self:SetBackdropColor(0.14, 0.14, 0.16, 1) end
    end)
    return b
end

--------------------------------------------------------------------------------
-- Dropdown list popup (scrollable, with font / texture previews)
--------------------------------------------------------------------------------
local ITEM_H = 20

local function GetPicker()
    if picker then return picker end

    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    catcher:Hide()

    picker = CreateFrame("Frame", "SpoilsPicker", UIParent, BACKDROP_TPL)
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    picker:SetFrameLevel(10)
    picker:SetWidth(260)
    picker:SetClampedToScreen(true)
    FlatBackdrop(picker, { 0.06, 0.06, 0.07, 0.98 }, { 0, 0, 0, 1 })
    picker:Hide()

    catcher:SetScript("OnClick", function() picker:Hide() end)
    picker:SetScript("OnShow", function() catcher:Show() end)
    picker:SetScript("OnHide", function() catcher:Hide() end)

    local scroll = CreateFrame("ScrollFrame", "SpoilsPickerScroll", picker, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(228, 10)
    scroll:SetScrollChild(content)

    picker.scroll, picker.content, picker.items = scroll, content, {}
    return picker
end

local function OpenPicker(owner, list, current, mediaType, onSelect)
    local p = GetPicker()
    p.onSelect = onSelect

    for i, name in ipairs(list) do
        local it = p.items[i]
        if not it then
            it = CreateFrame("Button", nil, p.content)
            it:SetHeight(ITEM_H)
            it:SetPoint("TOPLEFT", 0, -(i - 1) * ITEM_H)
            it:SetPoint("RIGHT", p.content, "RIGHT")

            it.bar = it:CreateTexture(nil, "BACKGROUND")
            it.bar:SetPoint("TOPLEFT", 1, -1)
            it.bar:SetPoint("BOTTOMRIGHT", -1, 1)

            it.text = it:CreateFontString(nil, "OVERLAY")
            it.text:SetPoint("LEFT", 8, 0)
            it.text:SetPoint("RIGHT", -4, 0)
            it.text:SetJustifyH("LEFT")
            it.text:SetWordWrap(false)

            it:SetHighlightTexture(FLAT, "ADD")
            local ht = it:GetHighlightTexture()
            if ht then ht:SetVertexColor(1, 1, 1, 0.12) end

            it:SetScript("OnClick", function(self)
                p:Hide()
                if p.onSelect then p.onSelect(self.value) end
            end)
            p.items[i] = it
        end

        it.value = name
        it:Show()

        -- text (drawn in its own font for font lists)
        local fontPath = FONT
        if mediaType == "font" then fontPath = Media.Fetch("font", name) or FONT end
        if not it.text:SetFont(fontPath, 12, "") then it.text:SetFont(FONT, 12, "") end
        it.text:SetText(name)
        if name == current then
            it.text:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
        else
            it.text:SetTextColor(0.92, 0.92, 0.92)
        end

        -- preview strip behind the text
        if mediaType == "statusbar" then
            it.bar:SetTexture(Media.Fetch("statusbar", name))
            it.bar:SetVertexColor(0.25, 0.5, 0.8, 0.8)
            it.bar:Show()
        elseif mediaType == "background" and name ~= "None" then
            it.bar:SetTexture(Media.Fetch("background", name))
            it.bar:SetVertexColor(1, 1, 1, 0.6)
            it.bar:Show()
        else
            it.bar:Hide()
        end
    end
    for i = #list + 1, #p.items do p.items[i]:Hide() end

    p.content:SetHeight(#list * ITEM_H)
    p.scroll:SetVerticalScroll(0)
    p:SetHeight(math.min(#list * ITEM_H + 8, 340))
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    p:Show()
end

--------------------------------------------------------------------------------
-- Color picker (works with both the old and the new Blizzard API)
--------------------------------------------------------------------------------
local function PickColor(c, hasAlpha, onChange)
    local prev = { c[1], c[2], c[3], c[4] }

    local function Apply()
        local r, g, b = ColorPickerFrame:GetColorRGB()
        local a = c[4] or 1
        if hasAlpha then
            if ColorPickerFrame.GetColorAlpha then
                a = ColorPickerFrame:GetColorAlpha()
            elseif OpacitySliderFrame then
                a = 1 - OpacitySliderFrame:GetValue()
            end
        end
        c[1], c[2], c[3], c[4] = r, g, b, a
        onChange()
    end
    local function Cancel()
        c[1], c[2], c[3], c[4] = prev[1], prev[2], prev[3], prev[4]
        onChange()
    end

    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = c[1], g = c[2], b = c[3], opacity = c[4] or 1, hasOpacity = hasAlpha,
            swatchFunc = Apply, opacityFunc = Apply, cancelFunc = Cancel,
        })
    else
        ColorPickerFrame.hasOpacity = hasAlpha
        ColorPickerFrame.opacity = 1 - (c[4] or 1)
        ColorPickerFrame.previousValues = { c[1], c[2], c[3], 1 - (c[4] or 1) }
        ColorPickerFrame.func = Apply
        ColorPickerFrame.opacityFunc = Apply
        ColorPickerFrame.cancelFunc = Cancel
        ColorPickerFrame:SetColorRGB(c[1], c[2], c[3])
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

--------------------------------------------------------------------------------
-- Control builders. Every page has .y (layout cursor) and .refreshers.
--------------------------------------------------------------------------------
local function NextRow(page, label)
    local y = page.y
    page.y = y + ROW_H
    if label then
        local fs = NewText(page, 12, 0.85, 0.85, 0.85)
        fs:SetPoint("TOPLEFT", 0, -y - 6)
        fs:SetText(label)
    end
    return -y
end

local function Header(page, text)
    local y = NextRow(page)
    local fs = NewText(page, 12, ACCENT[1], ACCENT[2], ACCENT[3])
    fs:SetPoint("TOPLEFT", 0, y - 6)
    fs:SetText(text)
end

local function AddRefresher(page, fn)
    page.refreshers[#page.refreshers + 1] = fn
end

local function Check(page, label, key, after)
    local y = NextRow(page, label)
    local cb = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", CTRL_X, y - 2)
    cb:SetScript("OnClick", function(self)
        Set(key, self:GetChecked() and true or false)
        ns.ApplyAll()
        if after then after() end
    end)
    AddRefresher(page, function() cb:SetChecked(Get(key)) end)
end

local sliderCount = 0
local function Slider(page, label, key, minV, maxV, step, fmt)
    local y = NextRow(page, label)
    sliderCount = sliderCount + 1
    local name = "SpoilsSlider" .. sliderCount
    local s = CreateFrame("Slider", name, page, "OptionsSliderTemplate")
    s:SetPoint("TOPLEFT", CTRL_X, y - 8)
    s:SetSize(200, 16)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    for _, suffix in ipairs({ "Low", "High", "Text" }) do
        local fs = _G[name .. suffix]
        if fs then fs:SetText("") fs:Hide() end
    end

    local val = NewText(page, 12)
    val:SetPoint("LEFT", s, "RIGHT", 10, 0)
    fmt = fmt or "%d"

    s:SetScript("OnValueChanged", function(self, v)
        if self.refreshing then return end
        v = tonumber(format("%.3f", math.floor(v / step + 0.5) * step))
        val:SetText(format(fmt, v))
        if Get(key) ~= v then
            Set(key, v)
            ns.ApplyAll()
        end
    end)
    AddRefresher(page, function()
        s.refreshing = true
        s:SetValue(Get(key))
        val:SetText(format(fmt, Get(key)))
        s.refreshing = false
    end)
end

local function Dropdown(page, label, key, listFn, mediaType)
    local y = NextRow(page, label)
    local b = CreateFrame("Button", nil, page, BACKDROP_TPL)
    b:SetSize(230, 22)
    b:SetPoint("TOPLEFT", CTRL_X, y - 3)
    FlatBackdrop(b, { 0.12, 0.12, 0.14, 1 }, { 0, 0, 0, 1 })

    b.text = NewText(b, 12)
    b.text:SetPoint("LEFT", 8, 0)
    b.text:SetPoint("RIGHT", -22, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)

    b.arrow = b:CreateTexture(nil, "OVERLAY")
    b.arrow:SetSize(14, 14)
    b.arrow:SetPoint("RIGHT", -5, 0)
    b.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")

    b:SetScript("OnEnter", function(self)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1) end
    end)
    b:SetScript("OnLeave", function(self)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0, 0, 0, 1) end
    end)
    b:SetScript("OnClick", function(self)
        OpenPicker(self, listFn(), Get(key), mediaType, function(v)
            Set(key, v)
            self.text:SetText(v)
            ns.ApplyAll()
        end)
    end)
    AddRefresher(page, function() b.text:SetText(Get(key)) end)
end

local function ColorRow(page, label, key, hasAlpha)
    local y = NextRow(page, label)
    local sw = CreateFrame("Button", nil, page, BACKDROP_TPL)
    sw:SetSize(46, 20)
    sw:SetPoint("TOPLEFT", CTRL_X, y - 4)
    FlatBackdrop(sw, { 0.02, 0.02, 0.02, 1 }, { 0.4, 0.4, 0.4, 1 })
    sw.tex = sw:CreateTexture(nil, "ARTWORK")
    sw.tex:SetPoint("TOPLEFT", 2, -2)
    sw.tex:SetPoint("BOTTOMRIGHT", -2, 2)

    local function Paint()
        local c = Get(key)
        sw.tex:SetColorTexture(c[1], c[2], c[3], 1)
    end
    sw:SetScript("OnClick", function()
        PickColor(Get(key), hasAlpha, function()
            Paint()
            ns.ApplyAll()
        end)
    end)
    AddRefresher(page, Paint)
    if hasAlpha then
        local hint = NewText(page, 10, 0.55, 0.55, 0.55)
        hint:SetPoint("LEFT", sw, "RIGHT", 8, 0)
        hint:SetText("(supports transparency)")
    end
end

local function Action(page, label, text, onClick)
    local y = NextRow(page, label)
    local b = MakeButton(page, text, 160, 22)
    b:SetPoint("TOPLEFT", CTRL_X, y - 3)
    b:SetScript("OnClick", onClick)
end

--------------------------------------------------------------------------------
-- Pages
--------------------------------------------------------------------------------
local function BuildGeneral(page)
    Slider(page, "Scale",                "scale",     0.6, 1.8, 0.05, "%.2f")
    Slider(page, "Row width",            "width",     260, 520, 5)
    Slider(page, "Icon size (row height)", "iconSize", 36, 72, 2)
    Slider(page, "Row spacing",          "spacing",   0, 30, 1)
    Slider(page, "Linger after roll ends (sec)", "fadeDelay", 1, 15, 1)
    Check(page,  "Stack rows upward",    "growUp")
    Check(page,  "Show item level",      "showIlvl")
    Check(page,  "Show roll counts on buttons", "showCount")
    Check(page,  "Show pass button",     "showPass")
    Check(page,  "List passes in tooltip", "showPassesTooltip")
    Check(page,  "Lock position (disables the drag bar)", "lockPosition")
    Check(page,  "Hide Blizzard's loot roll frames", "hideNative", function() if ns.Native then ns.Native.Refresh() end end)
    Check(page,  "Hide minimap button",  "minimap.hide", function() ns.UpdateMinimap() end)
end

local function BuildText(page)
    Dropdown(page, "Font",         "font",    function() return Media.List("font") end, "font")
    Dropdown(page, "Outline",      "outline", function() return ns.LISTS.outline end)
    Slider(page,   "Item name size", "nameSize",  8, 24, 1)
    Slider(page,   "Small text size (ilvl, counts, bar)", "smallSize", 8, 18, 1)
end

local function BuildBars(page)
    Check(page,    "Show countdown seconds on the bar", "showTimer")
    Dropdown(page, "Bar texture",      "barTexture", function() return Media.List("statusbar") end, "statusbar")
    Slider(page,   "Bar height",       "barHeight", 6, 30, 1)
    Dropdown(page, "Bar color",        "barColorMode", function() return ns.LISTS.barColor end)
    ColorRow(page, "Custom bar color", "barColor", false)
    ColorRow(page, "Bar background",   "barBgColor", true)
    Check(page,    "Bar border",       "barBorder")
end

local function BuildBackground(page)
    Dropdown(page, "Row background",   "bgTexture", function() return Media.List("background") end, "background")
    ColorRow(page, "Background color", "bgColor", true)
    Dropdown(page, "Row border",       "borderTexture", function() return Media.List("border") end, "border")
    ColorRow(page, "Border color",     "borderColor", true)
    Slider(page,   "Border size",      "borderSize", 1, 16, 1)
    Slider(page,   "Padding around row", "bgPadding", 0, 16, 1)
    Check(page,    "Tint icon border by item quality", "qualityBorder")
end

local function BuildButtons(page)
    Dropdown(page, "Button style",   "btnStyle", function() return ns.LISTS.buttonStyle end)
    Slider(page,   "Button size",    "btnSize", 18, 44, 1)
    Slider(page,   "Button spacing", "btnSpacing", 0, 12, 1)
    Header(page,   "Roll colors (used by Flat Icons, Letters, Pills, Minimal)")
    ColorRow(page, "Need",           "kindColors.need", false)
    ColorRow(page, "Greed",          "kindColors.greed", false)
    ColorRow(page, "Pass",           "kindColors.pass", false)
end

local TABS = {
    { "General",    BuildGeneral },
    { "Text",       BuildText },
    { "Bars",       BuildBars },
    { "Background", BuildBackground },
    { "Buttons",    BuildButtons },
}

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local function RefreshAll()
    for _, page in ipairs(config.pages) do
        for _, fn in ipairs(page.refreshers) do fn() end
    end
end

local function SelectTab(index)
    for i, page in ipairs(config.pages) do
        page:SetShown(i == index)
        local tab = config.tabs[i]
        if i == index then
            tab.text:SetTextColor(1, 1, 1)
            tab.underline:Show()
        else
            tab.text:SetTextColor(0.6, 0.6, 0.6)
            tab.underline:Hide()
        end
    end
    if picker then picker:Hide() end
end

local function BuildConfig()
    local f = CreateFrame("Frame", "SpoilsConfig", UIParent, BACKDROP_TPL)
    config = f
    f:SetSize(PANEL_W, PANEL_H)
    f:SetPoint("CENTER", 150, 0)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    FlatBackdrop(f, { 0.07, 0.07, 0.08, 0.97 }, { 0, 0, 0, 1 })
    tinsert(UISpecialFrames, "SpoilsConfig")

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(22, 22)
    logo:SetPoint("TOPLEFT", 14, -9)
    logo:SetTexture("Interface\\AddOns\\Spoils\\Art\\icon.tga")

    local title = NewText(f, 15, 1, 1, 1)
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText("Spoils")

    local sub = NewText(f, 11, 0.5, 0.5, 0.5)
    sub:SetPoint("LEFT", title, "RIGHT", 10, -1)
    sub:SetText("options")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    -- tabs
    f.tabs, f.pages = {}, {}
    local x = 16
    for i, def in ipairs(TABS) do
        local tab = CreateFrame("Button", nil, f)
        tab:SetSize(96, 24)
        tab:SetPoint("TOPLEFT", x, -40)
        tab.text = NewText(tab, 13)
        tab.text:SetPoint("CENTER")
        tab.text:SetText(def[1])
        tab.underline = tab:CreateTexture(nil, "OVERLAY")
        tab.underline:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        tab.underline:SetPoint("BOTTOMLEFT", 8, 0)
        tab.underline:SetPoint("BOTTOMRIGHT", -8, 0)
        tab.underline:SetHeight(2)
        tab:SetScript("OnClick", function() SelectTab(i) end)
        f.tabs[i] = tab
        x = x + 100

        local page = CreateFrame("Frame", nil, f)
        page:SetPoint("TOPLEFT", 20, -82)
        page:SetPoint("BOTTOMRIGHT", -20, 52)
        page.y = 0
        page.refreshers = {}
        def[2](page)
        page:Hide()
        f.pages[i] = page
    end

    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.2, 0.2, 0.22, 1)
    line:SetPoint("TOPLEFT", 12, -66)
    line:SetPoint("TOPRIGHT", -12, -66)
    line:SetHeight(1)

    -- footer
    local preview = MakeButton(f, "Refresh preview", 130, 24)
    preview:SetPoint("BOTTOMLEFT", 16, 14)
    preview:SetScript("OnClick", function() ns.RunTest() end)

    local reset = MakeButton(f, "Reset to defaults", 130, 24)
    reset:SetPoint("BOTTOMRIGHT", -16, 14)
    reset:SetScript("OnClick", function()
        ns.ResetDefaults()
        RefreshAll()
    end)

    local tip = NewText(f, 10, 0.5, 0.5, 0.5)
    tip:SetPoint("BOTTOM", 0, 20)
    tip:SetText("Drag the bar above the preview rows to move the loot rolls")

    f:SetScript("OnShow", function()
        RefreshAll()
        if ns.ActiveCount() == 0 then ns.RunTest() end
        if ns.RefreshHandle then ns.RefreshHandle() end
    end)
    f:SetScript("OnHide", function()
        if picker then picker:Hide() end
        ns.ClearTests()
        if ns.RefreshHandle then ns.RefreshHandle() end
    end)

    SelectTab(1)
    return f
end

function ns.ToggleConfig()
    if not ns.db then return end
    if not config then BuildConfig() end
    if config:IsShown() then config:Hide() else config:Show() end
end
