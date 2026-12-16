--------------------------------------------------------------------------------
-- Media: built-in fonts / textures plus anything registered in LibSharedMedia
-- (ElvUI and many other addons register their media there automatically).
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

local Media = {}
ns.Media = Media

local FLAT = "Interface\\Buttons\\WHITE8X8"

local BUILTIN = {
    font = {
        ["Friz Quadrata"] = "Fonts\\FRIZQT__.TTF",
        ["Arial Narrow"]  = "Fonts\\ARIALN.TTF",
        ["Skurri"]        = "Fonts\\skurri.ttf",
        ["Morpheus"]      = "Fonts\\MORPHEUS.ttf",
    },
    statusbar = {
        ["Flat"]     = FLAT,
        ["Blizzard"] = "Interface\\TargetingFrame\\UI-StatusBar",
        ["Raid"]     = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill",
        ["Skills"]   = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar",
    },
    background = {
        ["Solid"]             = FLAT,
        ["Blizzard Tooltip"]  = "Interface\\Tooltips\\UI-Tooltip-Background",
        ["Blizzard Dialog"]   = "Interface\\DialogFrame\\UI-DialogBox-Background",
        ["Blizzard Dialog Gold"] = "Interface\\DialogFrame\\UI-DialogBox-Gold-Background",
        ["Chat"]              = "Interface\\ChatFrame\\ChatFrameBackground",
    },
    border = {
        ["Thin Line"]            = FLAT,
        ["Blizzard Tooltip"]     = "Interface\\Tooltips\\UI-Tooltip-Border",
        ["Blizzard Dialog"]      = "Interface\\DialogFrame\\UI-DialogBox-Border",
        ["Blizzard Dialog Gold"] = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
    },
}

local DEFAULT = {
    font = "Friz Quadrata", statusbar = "Flat",
    background = "Solid", border = "Thin Line",
}

local function GetLSM()
    return LibStub and LibStub("LibSharedMedia-3.0", true)
end

-- Sorted list of names (built-ins + LibSharedMedia). Backgrounds and borders
-- get a "None" entry at the top.
function Media.List(mediaType)
    local seen, list = {}, {}
    for name in pairs(BUILTIN[mediaType]) do
        seen[name] = true
        list[#list + 1] = name
    end
    local lib = GetLSM()
    if lib then
        for _, name in ipairs(lib:List(mediaType) or {}) do
            if not seen[name] then
                seen[name] = true
                list[#list + 1] = name
            end
        end
    end
    table.sort(list)
    if mediaType == "background" or mediaType == "border" then
        table.insert(list, 1, "None")
    end
    return list
end

-- Returns a file path, or nil for "None". Falls back to a built-in if the
-- chosen media is no longer installed.
function Media.Fetch(mediaType, name)
    if name == "None" then return nil end
    local lib = GetLSM()
    local path = lib and lib:Fetch(mediaType, name, true)
    path = path or BUILTIN[mediaType][name]
    if not path then
        path = BUILTIN[mediaType][DEFAULT[mediaType]]
    end
    return path
end
