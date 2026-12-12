local ADDON_NAME, ns = ...

-- The ledger window: the shards in your bags grouped by color, then the lifetime counts.
-- Clicking a shard's row marks it as a keeper or lets it go again.

local frame, child, rows = nil, nil, {}
local ROW_H, WIDTH = 16, 400

local function Row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, child)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT", child, "RIGHT", 0, 0)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", 4, 0)
    r.text:SetPoint("RIGHT", -4, 0)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    r:SetScript("OnClick", function(self) if self.guid then ns.ToggleKeep(self.guid) end end)
    r:SetScript("OnEnter", function(self)
        if not self.guid then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.keep and "Click to stop keeping this shard" or "Click to mark this shard as a keeper", 1, 1, 1)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
    return r
end

local function Top(tbl, count)
    local list = {}
    for name, n in pairs(tbl) do list[#list + 1] = { name, n } end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    while #list > count do table.remove(list) end
    return list
end

local function Header(text) return "|cffffd100" .. text .. "|r" end

local function Fill()
    if not (frame and frame:IsShown() and ns.db) then return end
    local db = ns.db
    local lines = {} -- { text, guid, keep }
    local function add(text, guid, keep) lines[#lines + 1] = { text, guid, keep } end

    local list = ns.BagList()
    add(Header("In your bags (" .. #list .. ")"))
    if #list == 0 then add("  No Soul Shards.") end
    for _, e in ipairs(list) do add("  " .. ns.Line(e.rec), e.rec and e.guid or nil, e.rec and e.rec.keep) end

    add(" ")
    add(Header("Lifetime") .. "  |cff888888" .. (db.captured or 0) .. " captured, " .. (db.used or 0) .. " spent|r")
    local cats = {}
    for key, c in pairs(ns.CATS) do cats[#cats + 1] = { key, c } end
    table.sort(cats, function(a, b) return a[2].order < b[2].order end)
    for _, kc in ipairs(cats) do
        local n = db.stats.cat[kc[1]]
        if n then add("  |cff" .. kc[2].hex .. kc[2].label .. "|r  " .. n) end
    end

    local mobs = Top(db.stats.mobs, 8)
    if #mobs > 0 then
        add(" ")
        add(Header("Most harvested"))
        for _, m in ipairs(mobs) do add("  " .. m[1] .. "  |cff888888x" .. m[2] .. "|r") end
    end
    local players = Top(db.stats.players, 8)
    if #players > 0 then
        add(" ")
        add(Header("Players"))
        for _, p in ipairs(players) do add("  |cff" .. ns.CATS.pvp.hex .. p[1] .. "|r  |cff888888x" .. p[2] .. "|r") end
    end
    if #db.history > 0 then
        add(" ")
        add(Header("Recently spent"))
        for i = 1, math.min(10, #db.history) do add("  " .. ns.Line(db.history[i])) end
    end

    for i, l in ipairs(lines) do
        local r = Row(i)
        r.text:SetText(l[1])
        r.guid, r.keep = l[2], l[3]
        r:Show()
    end
    for i = #lines + 1, #rows do rows[i]:Hide() end
    child:SetHeight(math.max(1, #lines * ROW_H))
end

local function Build()
    frame = CreateFrame("Frame", "SoulLedgerFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, 460)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetClampedToScreen(true)
    if frame.SetBackdrop then
        frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14, tile = true, tileSize = 16,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        frame:SetBackdropColor(0, 0, 0, 0.92)
    end
    tinsert(UISpecialFrames, "SoulLedgerFrame") -- Escape closes it

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("SoulLedger")
    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("LEFT", title, "RIGHT", 8, 0)
    hint:SetText("|cff888888click a shard to keep it|r")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)

    local scroll = CreateFrame("ScrollFrame", "SoulLedgerScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -32)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    child = CreateFrame("Frame", nil, scroll)
    child:SetSize(WIDTH - 40, 1)
    scroll:SetScrollChild(child)

    frame:SetScript("OnShow", Fill)
    frame:Hide()
end

function ns.ToggleWindow()
    if not frame then
        local ok, err = pcall(Build)
        if not ok then
            frame = nil
            ns.Print("The window could not be built (" .. tostring(err) .. "). /shards list still works.")
            return
        end
    end
    if frame:IsShown() then frame:Hide() else frame:Show(); Fill() end
end

ns.OnChange(function() pcall(Fill) end)
