--------------------------------------------------------------------------------
-- Hides Blizzard's own loot roll frames (GroupLootFrame1..N / GroupLootContainer).
--
-- GroupLootContainer is a managed frame, so we never move, resize, reparent or
-- hide it - that can taint the UI's layout pass. We only use alpha and mouse
-- state. Roll frames are positioned against the container (not children of it),
-- so each one gets its own alpha, and every frame in their trees stops accepting
-- the mouse (an invisible frame would otherwise still eat clicks).
-- The original mouse state is remembered and restored if the option is turned off.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

local Native = {}
ns.Native = Native

local MAX_DEPTH = 5

-- true when Blizzard's frames should be hidden. ns.failsafe is a temporary,
-- per-session override set when our own frame could not be shown.
function Native.Wanted()
    return (ns.db and ns.db.hideNative and not ns.failsafe) and true or false
end
local hiddenByUs, pending, installed = false, false, false
local savedMouse = setmetatable({}, { __mode = "k" })

local function GetMouse(frame)
    local click, motion = true, true
    if frame.IsMouseClickEnabled then click = frame:IsMouseClickEnabled() end
    if frame.IsMouseMotionEnabled then motion = frame:IsMouseMotionEnabled() end
    return click, motion
end

local function SetMouse(frame, click, motion)
    if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(click) end
    if frame.SetMouseMotionEnabled then frame:SetMouseMotionEnabled(motion) end
end

local function Mouse(frame, enabled)
    if type(frame) ~= "table" then return end
    if enabled then
        local saved = savedMouse[frame]
        if saved then
            SetMouse(frame, saved.click, saved.motion)
            savedMouse[frame] = nil
        end
    else
        if not savedMouse[frame] then
            local click, motion = GetMouse(frame)
            savedMouse[frame] = { click = click, motion = motion }
        end
        SetMouse(frame, false, false)
    end
end

local function MouseTree(frame, enabled, depth)
    if type(frame) ~= "table" then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    Mouse(frame, enabled)
    if depth <= 0 or not frame.GetChildren then return end
    for _, child in ipairs({ frame:GetChildren() }) do
        MouseTree(child, enabled, depth - 1)
    end
end

local function EachRollFrame(container, fn)
    local seen = {}
    local function visit(f)
        if type(f) == "table" and not seen[f] then
            seen[f] = true
            if not (f.IsForbidden and f:IsForbidden()) then fn(f) end
        end
    end
    local maxIndex = tonumber(container and container.maxIndex) or 4
    for i = 1, math.max(maxIndex, 4) + 2 do visit(_G["GroupLootFrame" .. i]) end
    if container and type(container.rollFrames) == "table" then
        for _, f in pairs(container.rollFrames) do visit(f) end
    end
end

local function Apply()
    local hide = Native.Wanted()
    -- never touch Blizzard's frames unless we hid them (another addon may own them)
    if not hide and not hiddenByUs then return end

    local container = _G.GroupLootContainer
    if type(container) ~= "table" then return end
    if container.IsForbidden and container:IsForbidden() then return end

    container:SetAlpha(hide and 0 or 1)
    Mouse(container, not hide)

    EachRollFrame(container, function(f)
        f:SetAlpha(hide and 0 or 1)
        MouseTree(f, not hide, MAX_DEPTH)
    end)
    hiddenByUs = hide and true or false
end

-- Re-apply on the next frame, once per burst of Blizzard updates.
function Native.Refresh()
    if pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        local ok, err = pcall(Apply)
        if not ok and ns.Debug then ns.Debug("hiding native frames failed: " .. tostring(err)) end
    end)
end

-- Blizzard puts a roll frame on screen: that is a reliable "a roll started"
-- signal even when START_LOOT_ROLL does not reach addons. The frame carries
-- its rollID, so our own frame is started from it (deduplicated by rollID).
local function StartFromBlizzardFrame(frame, attempt)
    attempt = attempt or 1
    if type(frame) ~= "table" then return end
    local rollID = frame.rollID
    if not rollID then
        if attempt < 8 then
            C_Timer.After(0.1, function() StartFromBlizzardFrame(frame, attempt + 1) end)
        elseif ns.Debug then
            ns.Debug("Blizzard roll frame appeared but has no rollID")
        end
        return
    end
    local ms = 60000
    local timer = frame.Timer
    if type(timer) == "table" and timer.GetMinMaxValues then
        local _, hi = timer:GetMinMaxValues()
        if type(hi) == "number" and hi > 0 then ms = hi < 1000 and hi * 1000 or hi end
    end
    if ns.Debug then ns.Debug("Blizzard frame detected, rollID=" .. tostring(rollID) .. " ms=" .. tostring(ms)) end
    if ns.StartRoll then ns.StartRoll(rollID, ms) end
end

local function OnAddFrame(_, frame)
    if Native.Wanted() and type(frame) == "table" and frame.SetAlpha then
        pcall(frame.SetAlpha, frame, 0)   -- no flash for even one frame
    end
    Native.Refresh()
    StartFromBlizzardFrame(frame)
end

-- Blizzard's animations can put alpha / mouse state back without calling
-- anything we hook, so a cheap check keeps them hidden.
local function Enforce(withMouse)
    local container = _G.GroupLootContainer
    if type(container) ~= "table" then return end
    EachRollFrame(container, function(f)
        if f:GetAlpha() > 0 then pcall(f.SetAlpha, f, 0) end
        if withMouse then MouseTree(f, false, MAX_DEPTH) end
    end)
end

function Native.Install()
    if installed then return end
    installed = true

    local ticker = CreateFrame("Frame")
    local acc, passes = 0, 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.25 then return end
        acc = 0
        passes = passes + 1
        if Native.Wanted() then Enforce(passes % 4 == 0) end
    end)

    if _G.GroupLootContainer_AddFrame then hooksecurefunc("GroupLootContainer_AddFrame", OnAddFrame) end
    if _G.GroupLootContainer_Update then hooksecurefunc("GroupLootContainer_Update", Native.Refresh) end
    Native.Refresh()
end
