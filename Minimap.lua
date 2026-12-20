--------------------------------------------------------------------------------
-- Minimap button (draggable around the minimap, works with square minimaps)
--   Left click: options    Right click: lock/unlock frame    Shift+click: preview
--   Middle click: roll history
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

local button

local function UpdatePosition()
    if not button then return end
    local angle = math.rad(ns.db.minimap.angle or 215)
    local r = (Minimap:GetWidth() / 2) + 5
    local x, y = math.cos(angle), math.sin(angle)

    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape == "SQUARE" then
        local d = r * 1.4142
        x = math.max(-r, math.min(x * d, r))
        y = math.max(-r, math.min(y * d, r))
    else
        x, y = x * r, y * r
    end

    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    ns.db.minimap.angle = math.deg(math.atan2(py - my, px - mx))
    UpdatePosition()
end

function ns.UpdateMinimap()
    if not button then return end
    if ns.db.minimap.hide then button:Hide() else button:Show() end
    UpdatePosition()
end

function ns.InitMinimap()
    if button then return end

    button = CreateFrame("Button", "SpoilsMinimapButton", Minimap)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetSize(31, 31)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local overlay = button:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    overlay:SetPoint("TOPLEFT")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(19, 19)
    icon:SetTexture("Interface\\AddOns\\Spoils\\Art\\minimap.tga")
    icon:SetPoint("TOPLEFT", 6, -5)
    button.icon = icon

    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            ns.ToggleMove()
        elseif mouse == "MiddleButton" then
            ns.History.Toggle()
        elseif IsShiftKeyDown() then
            ns.RunTest()
        else
            ns.ToggleConfig()
        end
    end)

    button:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        self:SetScript("OnUpdate", OnDragUpdate)
        GameTooltip:Hide()
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        self:UnlockHighlight()
    end)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Spoils")
        GameTooltip:AddLine("|cffffffffLeft-click|r  options", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("|cffffffffRight-click|r  unlock / lock position", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("|cffffffffMiddle-click|r  roll history", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("|cffffffffShift-click|r  preview rolls", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("|cffffffffDrag|r  move this button", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    ns.UpdateMinimap()
end
