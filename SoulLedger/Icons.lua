local ADDON_NAME, ns = ...

-- Colored borders on Soul Shard icons, in the default bags and in Bagnon. Each shard's border takes
-- the color of its category; a keeper also gets a small star, and a skull-level player a skull. Everything here is cosmetic and kept
-- apart from the tracking, so a change in a bag addon can at worst cost the borders.

local Safe, Num = ns.Safe, ns.Num
local buttons = setmetatable({}, { __mode = "k" }) -- [item button] = function that returns its bag and slot

local function Edges(button)
    if button.SoulLedgerEdges then return button.SoulLedgerEdges end
    local e = {}
    for i = 1, 4 do
        local t = button:CreateTexture(nil, "OVERLAY")
        t:SetTexture("Interface\\Buttons\\WHITE8x8")
        e[i] = t
    end
    e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT"); e[1]:SetHeight(2)
    e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetHeight(2)
    e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT"); e[3]:SetWidth(2)
    e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetWidth(2)
    local star = button:CreateTexture(nil, "OVERLAY", nil, 2)
    star:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    star:SetSize(12, 12)
    star:SetPoint("TOPLEFT", 1, -1)
    e.star = star
    local skull = button:CreateTexture(nil, "OVERLAY", nil, 2)
    skull:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
    skull:SetSize(13, 13)
    skull:SetPoint("BOTTOMLEFT", 1, 1)
    e.skull = skull
    button.SoulLedgerEdges = e
    return e
end

local function Paint(button, bag, slot)
    local guid = (ns.db and ns.db.icons and bag and slot) and ns.ShardGuidAt(bag, slot) or nil
    local rec = guid and ns.db.shards[guid] or nil
    local key = rec and ns.CatKey(rec) or "unknown"
    if key == "unknown" and not (rec and rec.keep) then
        local e = button.SoulLedgerEdges
        if e then
            for i = 1, 4 do e[i]:Hide() end
            e.star:Hide()
            e.skull:Hide()
        end
        return
    end
    local e, c = Edges(button), ns.CATS[key]
    -- Player souls get a heavier border so the red reads at a glance
    local thick = c.pvp and 3 or 2
    e[1]:SetHeight(thick); e[2]:SetHeight(thick); e[3]:SetWidth(thick); e[4]:SetWidth(thick)
    for i = 1, 4 do
        e[i]:SetVertexColor(c.r, c.g, c.b, 1)
        e[i]:SetShown(key ~= "unknown")
    end
    e.star:SetShown(rec.keep and true or false)
    e.skull:SetShown(c.skull and true or false)
end

local function PaintButton(button)
    local where = buttons[button]
    if not where then return end
    local bag, slot = where(button)
    Paint(button, Num(bag), Num(slot))
end

-- Default bags ------------------------------------------------
local function BlizzWhere(button)
    local bag = button.GetBagID and Safe(button.GetBagID, button)
    if bag == nil then
        local parent = button:GetParent()
        bag = parent and parent.GetID and parent:GetID()
    end
    return bag, button:GetID()
end

local function WalkFrame(frame)
    if frame.EnumerateValidItems then
        for _, button in frame:EnumerateValidItems() do
            buttons[button] = BlizzWhere
            PaintButton(button)
        end
    elseif frame.GetName and frame:GetName() then
        for i = 1, 40 do
            local button = _G[frame:GetName() .. "Item" .. i]
            if button and button:IsShown() then
                buttons[button] = BlizzWhere
                PaintButton(button)
            end
        end
    end
end

local hooked = {}
local function HookFrame(frame)
    if not frame or hooked[frame] then return end
    hooked[frame] = true
    local walk = function() pcall(WalkFrame, frame) end
    if frame.UpdateItems then pcall(hooksecurefunc, frame, "UpdateItems", walk) end
    if frame.HookScript then pcall(frame.HookScript, frame, "OnShow", function() C_Timer.After(0, walk) end) end
end

local function HookBlizzard()
    HookFrame(_G.ContainerFrameCombinedBags)
    for i = 1, 13 do HookFrame(_G["ContainerFrame" .. i]) end
end

-- Bagnon ------------------------------------------------------
local function BagnonWhere(button)
    if button.IsCached and Safe(button.IsCached, button) then return nil end -- another character's bags
    local info = button.info
    if type(info) ~= "table" or info.itemID ~= 6265 then return nil end
    return Safe(button.GetBag, button), button:GetID()
end

local bagnonHooked = false
local function HookBagnon()
    if bagnonHooked then return end
    local addon = _G.Bagnon or _G.BagBrother or _G.Bagnonium
    local class = type(addon) == "table" and addon.Item
    if type(class) ~= "table" or type(class.Update) ~= "function" then return end
    bagnonHooked = pcall(hooksecurefunc, class, "Update", function(button)
        buttons[button] = BagnonWhere
        pcall(PaintButton, button)
    end)
end

-- --------------------------------------------------------------
function ns.RefreshIcons()
    for frame in pairs(hooked) do
        if frame.IsShown and frame:IsShown() then pcall(WalkFrame, frame) end
    end
    for button, where in pairs(buttons) do
        if where == BagnonWhere then pcall(PaintButton, button) end
    end
end

ns.On("PLAYER_LOGIN", function()
    HookBlizzard()
    HookBagnon()
end)
ns.On("ADDON_LOADED", function() HookBagnon() end)
ns.OnChange(ns.RefreshIcons)
