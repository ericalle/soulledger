local ADDON_NAME, ns = ...
ns.VERSION = "0.1.2"

-- SoulLedger: remembers whose soul is in each Soul Shard.
--
-- Every item in the bags has its own GUID, and Soul Shards do not stack, so a shard can be followed
-- from slot to slot, into the bank and across a relog. This client gives addons no combat log and no
-- deaths to watch, and Drain Soul can hand out a shard on a damage tick while the target still lives.
-- So a shard is tied to the spell that made it: the target is read when Drain Soul or Shadowburn is
-- cast, and a shard that arrives while that cast is live belongs to that target.
--
-- Inside dungeons and raids the game hides every unit's name and GUID from addons. Level and
-- classification stay readable, so the color is still right. The name is asked for with a whisper to
-- yourself containing %t, which the game fills in with the target's name; the whisper is hidden from
-- chat. Where that cannot be done (chat is locked during boss fights) the boss is named from the
-- encounter and anything else from the game's damage meter once the fight is over.

local SHARD_ITEM = 6265
local DRAIN_IDS = { [1120] = true, [8288] = true, [8289] = true, [11675] = true }
local BURN_IDS = { [17877] = true, [18867] = true, [18868] = true, [18869] = true, [18870] = true, [18871] = true }
local AFTER_STOP = 3      -- seconds after a Drain Soul channel ends that its shard may still arrive
local BURN_WINDOW = 8     -- seconds after Shadowburn lands that its shard may arrive
local CAPTURE_MAX = 20    -- no cast stays live longer than this
local YOUNG = 1.5         -- a channel younger than this cannot have produced a shard yet
local MARK = "SLG1:"      -- starts every whisper the addon sends itself
local HISTORY_MAX = 100
local LOW_AT = 3          -- a regular creature this many levels below you (or more) is low level
local HIGH_AT = 1         -- and one this many above you (or more) is above your level
local STONES = { "Healthstone", "Soulstone", "Spellstone", "Firestone" } -- English names only

local db
local debugOn = false

-- ---------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------
local function IsSecret(v)
    return v ~= nil and type(issecretvalue) == "function" and issecretvalue(v) == true
end
local function Str(v)
    if v == nil or IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end
local function Num(v)
    if v == nil or IsSecret(v) then return nil end
    if type(v) == "number" then return v end
    return tonumber(v)
end
local function Tbl(v)
    if type(v) ~= "table" or IsSecret(v) then return nil end
    return v
end
local function Yes(v) return v ~= nil and not IsSecret(v) and v and true or false end
local function Now() return GetTime() end
local function Print(msg) print("|cff9482c9SoulLedger|r: " .. tostring(msg)) end
local function Debug(msg) if debugOn then Print("|cff888888" .. tostring(msg) .. "|r") end end
local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
    return nil
end
local function Zone()
    return Str(Safe(GetRealZoneText)) or Str(Safe(GetZoneText)) or nil
end
-- "party", "raid", or nil anywhere else (the open world, battlegrounds, arenas)
local function Instance()
    local inside, kind = Safe(IsInInstance)
    kind = Str(kind)
    if Yes(inside) and (kind == "party" or kind == "raid") then
        return kind, Str((Safe(GetInstanceInfo)))
    end
    return nil
end
ns.Print, ns.Str, ns.Num, ns.Safe, ns.Tbl, ns.IsSecret = Print, Str, Num, Safe, Tbl, IsSecret

-- Other files ask to be told when something about a shard changes
local listeners = {}
function ns.OnChange(fn) listeners[#listeners + 1] = fn end
local function Changed()
    for _, fn in ipairs(listeners) do pcall(fn) end
end

-- ---------------------------------------------------------
-- Categories and their colors. Regular creatures run gray, white, green by level against yours; rares,
-- elites, dungeon and raid elites, bosses and raid bosses climb from there. Players are red, paler when
-- they were below your level, with a skull mark when their level showed as a skull.
-- ---------------------------------------------------------
ns.CATS = {
    raidboss = { label = "Raid boss",                    hex = "e6cc80", order = 1 },
    boss     = { label = "Dungeon boss",                 hex = "ff8000", order = 2 },
    trash    = { label = "Dungeon or raid elite",        hex = "a335ee", order = 3 },
    pvpskull = { label = "Player, skull level",          hex = "ff2a2a", order = 4, pvp = true, skull = true },
    pvp      = { label = "Player, your level or higher", hex = "ff2a2a", order = 5, pvp = true },
    pvplow   = { label = "Player below your level",      hex = "ff9a9a", order = 6, pvp = true },
    elite    = { label = "Elite",                        hex = "0070dd", order = 7 },
    rare     = { label = "Rare",                         hex = "00d1b2", order = 8 },
    high     = { label = "Creature above your level",    hex = "1eff00", order = 9 },
    normal   = { label = "Creature",                     hex = "ffffff", order = 10 },
    low      = { label = "Low level creature",           hex = "9d9d9d", order = 11 },
    unknown  = { label = "Unknown",                      hex = "b0b0b0", order = 12 },
}
for _, c in pairs(ns.CATS) do
    c.r = tonumber(c.hex:sub(1, 2), 16) / 255
    c.g = tonumber(c.hex:sub(3, 4), 16) / 255
    c.b = tonumber(c.hex:sub(5, 6), 16) / 255
end
local function CatKey(rec)
    if not rec or rec.before or not rec.cat then return "unknown" end
    if rec.cat == "pvp" then
        return rec.tier == "skull" and "pvpskull" or rec.tier == "low" and "pvplow" or "pvp"
    end
    return ns.CATS[rec.cat] and rec.cat or "unknown"
end
ns.CatKey = CatKey
function ns.Cat(rec) return ns.CATS[CatKey(rec)] end

-- The first tooltip line: whose soul it is
function ns.Title(rec)
    if not rec then return "Soul not on record" end
    if rec.before then return "Soul captured before the ledger was kept" end
    local probably = rec.guess and " (probably)" or ""
    if rec.n then return "Soul of " .. rec.n .. probably end
    if rec.among then return "Soul of one of: " .. table.concat(rec.among, ", ") end
    if rec.cat == "boss" or rec.cat == "raidboss" then return "Soul of a boss" end
    if rec.cat == "pvp" then return "Soul of a player" end
    if rec.inst and rec.cat ~= "unknown" then
        return rec.raid and "Soul of a raid creature" or "Soul of a dungeon creature"
    end
    return "Soul of something unseen"
end

local RARE = { rare = "Rare", rareelite = "Rare elite" }
-- The second line: what kind of kill, where and when. Level is kept for players only.
function ns.Detail(rec)
    if not rec or rec.before then return "" end
    local parts = {}
    if rec.cat == "pvp" then
        parts[#parts + 1] = (rec.lvl and ("Level " .. (rec.lvl > 0 and rec.lvl or "??") .. " ") or "") .. (rec.class or "player")
        if rec.tier == "low" then parts[#parts + 1] = "below your level" end
    elseif rec.cat == "raidboss" then
        parts[#parts + 1] = rec.world and "World boss" or "Raid boss"
    elseif rec.cat == "boss" then
        parts[#parts + 1] = "Dungeon boss"
    elseif rec.cat == "trash" then
        parts[#parts + 1] = rec.raid and "Raid elite" or "Dungeon elite"
    elseif rec.cat == "elite" then
        parts[#parts + 1] = "Elite"
    elseif rec.cat == "rare" then
        parts[#parts + 1] = RARE[rec.cls or ""] or "Rare"
    elseif rec.cat == "high" then
        parts[#parts + 1] = "Above your level"
    elseif rec.cat == "low" then
        parts[#parts + 1] = "Low level"
    end
    if rec.returned then parts[#parts + 1] = "returned by your demon" end
    local where = rec.inst or rec.zone
    if where then parts[#parts + 1] = where end
    if rec.at then parts[#parts + 1] = date("%b %d", rec.at) end
    return table.concat(parts, ", ")
end

local function Colored(rec, text)
    return "|cff" .. ns.Cat(rec).hex .. text .. "|r"
end
ns.Colored = Colored

-- ---------------------------------------------------------
-- Lifetime counts
-- ---------------------------------------------------------
local function Bump(tbl, key, by)
    if not key then return end
    local v = (tbl[key] or 0) + by
    tbl[key] = v > 0 and v or nil
end
local function CountName(rec, by)
    if not rec.n or rec.guess then return end
    Bump(rec.cat == "pvp" and db.stats.players or db.stats.mobs, rec.n, by)
end
-- Change a record's category or name and keep the counts in step
local function Revise(rec, change)
    Bump(db.stats.cat, CatKey(rec), -1)
    CountName(rec, -1)
    change(rec)
    Bump(db.stats.cat, CatKey(rec), 1)
    CountName(rec, 1)
end

-- ---------------------------------------------------------
-- Reading a unit while it is alive. Names and GUIDs may be hidden; level and classification are not.
-- ---------------------------------------------------------
-- Where a level stands against yours: "skull", "low", "high", or nil for about even or unreadable
local function Band(unit, lowAt, highAt)
    local lvl, me = Num(Safe(UnitLevel, unit)), Num(Safe(UnitLevel, "player"))
    if not lvl then return nil end
    if lvl <= 0 then return "skull" end
    if not me then return nil end
    if me - lvl >= lowAt then return "low" end
    if lvl - me >= highAt then return "high" end
    return nil
end

local function ReadUnit(unit)
    if not Yes(Safe(UnitExists, unit)) then return nil end
    local info = { t = Now() }
    local first, rest = Safe(UnitName, unit)
    info.hidden = IsSecret(first)
    local name = Str(first)
    if name == "Unknown" or name == UNKNOWNOBJECT or name == "" then name = nil end
    if Yes(Safe(UnitIsPlayer, unit)) then
        info.pvp = true
        -- Names here come in two parts: the second value is the rest of the name, not a realm
        rest = Str(rest)
        if name and rest and rest ~= "" then name = name .. " " .. rest end
        local lvl = Num(Safe(UnitLevel, unit))
        if lvl then info.lvl = lvl > 0 and lvl or -1 end -- -1 is the skull
        local band = Band(unit, 1, 1000)
        info.tier = band == "skull" and "skull" or band == "low" and "low" or nil
        -- The class name, by whichever route the client allows: the localized name, the class token
        -- turned into a name, or what the game knows about the player's GUID
        local className, classToken = Safe(UnitClass, unit)
        className, classToken = Str(className), Str(classToken)
        if not className and classToken then
            className = (LOCALIZED_CLASS_NAMES_MALE and Str(LOCALIZED_CLASS_NAMES_MALE[classToken]))
                or (classToken:sub(1, 1) .. classToken:sub(2):lower())
        end
        if not className then
            local guid = Str(Safe(UnitGUID, unit))
            if guid then className = Str((Safe(GetPlayerInfoByGUID, guid))) end
        end
        info.class = className
    else
        info.cls = Str(Safe(UnitClassification, unit))
        local band = Band(unit, LOW_AT, HIGH_AT)
        info.band = band == "skull" and "high" or band
        if info.cls == "worldboss" then info.boss = true end
        for i = 1, 5 do
            if Yes(Safe(UnitIsUnit, unit, "boss" .. i)) then info.boss = true end
        end
    end
    info.n = name
    return info
end

-- ---------------------------------------------------------
-- Captures: one per Drain Soul channel or Shadowburn. A new shard goes to the capture that is live.
-- ---------------------------------------------------------
local captures = {}      -- newest last: { info, kind, start, running, stoppedAt, expires, used, shards, epoch }
local sent = nil         -- what the target was when the spell left: { info, t, drain }
local targetEpoch = 0    -- counts target changes, to tell a recast on the same target from a new one
local unnamed = {}       -- [shard guid] = true: captured in an instance, still waiting for a name
local bossWait = {}      -- [shard guid] = true: a boss shard waiting for the encounter's name
local encounterName = nil
local orphan = nil       -- { guid, t }: the last shard that arrived with no cast to explain it
local petGoneT = -100
local ReadSoon, Ask      -- defined further down

local function Live(cap)
    local now = Now()
    if now - cap.start > CAPTURE_MAX then return false end
    if cap.kind == "burn" then return now <= cap.expires end
    return cap.running or (cap.stoppedAt and now - cap.stoppedAt <= AFTER_STOP)
end

local function Prune()
    for i = #captures, 1, -1 do
        if not Live(captures[i]) then table.remove(captures, i) end
    end
end

local function OpenCapture(kind, info)
    Prune()
    -- One channel at a time: an older one still marked running has ended
    for _, c in ipairs(captures) do
        if c.kind == "drain" and c.running then c.running, c.stoppedAt = false, c.stoppedAt or Now() end
    end
    if kind == "drain" then
        -- The same target cast on again carries on the earlier cast instead of competing with it
        for i, c in ipairs(captures) do
            if c.kind == "drain" and c.epoch == targetEpoch and not c.used then
                c.start, c.running, c.stoppedAt = Now(), true, nil
                table.remove(captures, i)
                captures[#captures + 1] = c
                return c
            end
        end
    end
    local cap = { info = info, kind = kind, start = Now(), running = kind == "drain", shards = {}, epoch = targetEpoch }
    if kind == "burn" then cap.expires = Now() + BURN_WINDOW end
    captures[#captures + 1] = cap
    Debug("cast on " .. tostring(info and (info.n or (info.hidden and "<hidden>"))) .. " (" .. kind .. ")"
        .. (info and info.pvp and (", player, level " .. tostring(info.lvl) .. ", class " .. tostring(info.class)) or "")
        .. (info and info.cls and (", " .. info.cls) or ""))
    return cap
end

-- Which live cast a new shard belongs to
local function PickCapture()
    Prune()
    if #captures == 0 then return nil end
    if #captures == 1 then return captures[1] end
    local newest = captures[#captures]
    local stopped, running, usedOne
    for _, c in ipairs(captures) do
        if not c.used then
            if c.kind == "burn" or not c.running then
                if not stopped or (c.stoppedAt or c.start) > (stopped.stoppedAt or stopped.start) then stopped = c end
            else
                running = c
            end
        else
            usedOne = c
        end
    end
    -- A kill followed at once by the next channel: the shard is the kill's, the new channel is too young
    if stopped and running == newest and Now() - newest.start <= YOUNG then return stopped end
    return stopped or running or usedOne, (stopped and running) and true or false
end

local function Announce(rec, waiting)
    if not db.announce then return end
    if rec.n then
        Print("Captured the soul of " .. Colored(rec, rec.n) .. ".")
    elseif waiting then
        Print("Captured a soul. Its name should follow.")
    else
        Print("Captured a soul, but could not tell whose.")
    end
end

local function Record(shardGuid, rec, waiting)
    db.shards[shardGuid] = rec
    db.captured = (db.captured or 0) + 1
    Bump(db.stats.cat, CatKey(rec), 1)
    CountName(rec, 1)
    Announce(rec, waiting)
    Changed()
end

local function Assign(shardGuid, cap, guess)
    local kind, instName = Instance()
    local rec = { at = time(), zone = Zone(), inst = instName }
    local info = cap and cap.info
    if not info then
        -- No cast explains it. A demon that left a moment ago gives its soul back.
        if db.petSoul and Now() - petGoneT <= 3 then
            local p = db.petSoul
            rec.n, rec.cat, rec.raid, rec.world, rec.cls, rec.lvl, rec.class, rec.tier = p.n, p.cat, p.raid, p.world, p.cls, p.lvl, p.class, p.tier
            rec.inst, rec.zone, rec.returned = p.inst, p.zone, true
            db.petSoul = nil
        else
            rec.cat = "unknown"
            orphan = { guid = shardGuid, t = Now() }
        end
        Record(shardGuid, rec)
        return
    end

    rec.n = info.n
    rec.raid = kind == "raid" or nil
    if info.pvp then
        rec.cat, rec.lvl, rec.class, rec.tier, rec.raid = "pvp", info.lvl, info.class, info.tier, nil
    elseif info.boss then
        rec.cat = (kind == "party") and "boss" or "raidboss"
        rec.world = (not kind) or nil
        rec.n = rec.n or encounterName
    elseif RARE[info.cls or ""] then
        rec.cat, rec.cls = "rare", info.cls -- a rare is teal wherever it lives
    elseif info.cls == "elite" or (kind and info.cls == nil) then
        rec.cat = kind and "trash" or "elite"
    else
        rec.cat = info.band or "normal" -- "low", "high" or about even, the same in a dungeon as outside
    end
    if guess and rec.n then rec.guess = true end
    cap.used = true
    cap.shards[#cap.shards + 1] = shardGuid

    local waiting = false
    if not rec.n then
        if rec.cat == "boss" or rec.cat == "raidboss" then
            bossWait[shardGuid], waiting = true, true
        elseif cap.token or kind then
            waiting = true
        end
        if kind and not bossWait[shardGuid] then
            unnamed[shardGuid] = true
            if not Yes(Safe(InCombatLockdown)) then ReadSoon() end
        end
    end
    Record(shardGuid, rec, waiting)
end

-- A name that arrives after the shard: give it to every shard of that cast still without one
local function NameShards(guids, name, quiet)
    local any
    for _, guid in ipairs(guids) do
        local rec = db.shards[guid]
        if rec and not rec.n and not rec.before then
            Revise(rec, function(r) r.n, r.among = name, nil end)
            unnamed[guid], bossWait[guid] = nil, nil
            any = rec
        end
    end
    if any then
        if db.announce and not quiet then Print("That soul was " .. Colored(any, name) .. ".") end
        Changed()
    end
end

local function NewShard(shardGuid)
    local cap, unsure = PickCapture()
    Assign(shardGuid, cap, unsure)
end

-- ---------------------------------------------------------
-- The name whisper. Where the target's name is hidden, the game still fills in %t in chat. The addon
-- whispers the player a marked line with %t in it and reads the name from the copy that comes back.
-- ---------------------------------------------------------
local asks = {}          -- [token] = { cap, t }
local askTimes = {}      -- when the last few whispers were sent: the game flags a burst of them
local secretLines = {}   -- chat line ids whose text was hidden when it arrived, to read again later
local filterOn, blocked, counter = false, false, 0

local function ChatLocked()
    local a = Safe(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)
    local b = Safe(IsEncounterInProgress)
    return IsSecret(a) or IsSecret(b) or (a and true) or (b and true) or false
end

local function CleanName(text)
    if not text then return nil end
    text = text:gsub("{.-}", ""):match("^%s*(.-)%s*$") -- raid markers come back as {skull}
    if text == "" or #text > 60 or text:find("[|:\n]") or text:find("%t", 1, true) then return nil end
    if text == "<no target>" then return nil end
    return text
end

local function Answer(text)
    local token, name = text:match("^" .. MARK .. "(%x+):(.*)$")
    local ask = token and asks[token]
    if not ask then return token ~= nil end
    asks[token] = nil
    name = CleanName(name)
    if not name then return true end
    ask.cap.info.n = name
    NameShards(ask.cap.shards, name)
    return true
end

Ask = function(cap)
    if not (db.whisper and filterOn and not blocked) then return end
    if not (cap.info and cap.info.hidden) then return end
    if ChatLocked() then return end
    if Yes(Safe(UnitIsAFK, "player")) or Yes(Safe(UnitIsDND, "player")) then return end -- the auto-reply would show
    -- %t names the target. A mouseover cast went somewhere else, so asking would name the wrong thing.
    if Yes(Safe(UnitExists, "mouseover")) and not Yes(Safe(UnitIsUnit, "mouseover", "target")) then return end
    for i = #askTimes, 1, -1 do
        if Now() - askTimes[i] > 10 then table.remove(askTimes, i) end
    end
    if #askTimes >= 2 then return end
    local me = Str(Safe(GetUnitName, "player", true))
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not me or type(send) ~= "function" then return end
    counter = counter + 1
    local token = string.format("%05x%x", math.floor(Now() * 1000) % 1048576, counter)
    -- On record before sending, in case the reply is handled before the send returns
    asks[token] = { cap = cap, t = Now() }
    cap.token = token
    if pcall(send, MARK .. token .. ":%t", "WHISPER", nil, me) then
        askTimes[#askTimes + 1] = Now()
        Debug("asked for a name (" .. token .. ")")
    else
        asks[token], cap.token = nil, nil
    end
end

local function OnWhisper(text, _, _, _, _, _, _, _, _, _, lineID, guid)
    guid = Str(guid)
    if guid and guid ~= Str(Safe(UnitGUID, "player")) then return end
    if IsSecret(text) then
        -- Hidden for now (combat). Keep the line and read it again when the restriction lifts.
        lineID = Num(lineID)
        if lineID and next(asks) and #secretLines < 32 then secretLines[#secretLines + 1] = lineID end
        return
    end
    text = Str(text)
    if text and text:sub(1, #MARK) == MARK then Answer(text) end
end

local function RereadLines()
    if #secretLines == 0 or not (C_ChatInfo and C_ChatInfo.GetChatLineText) then return end
    for i = #secretLines, 1, -1 do
        local text = Str(Safe(C_ChatInfo.GetChatLineText, secretLines[i]))
        if text then
            table.remove(secretLines, i)
            if text:sub(1, #MARK) == MARK then Answer(text) end
        end
    end
    for token, ask in pairs(asks) do
        if Now() - ask.t > 600 then asks[token] = nil end
    end
    if not next(asks) then secretLines = {} end
end

local function HideMarked(_, _, text)
    text = Str(text)
    return text ~= nil and text:sub(1, #MARK) == MARK
end

local function InstallFilter()
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if type(add) ~= "function" then return end
    local a = pcall(add, "CHAT_MSG_WHISPER", HideMarked)
    local b = pcall(add, "CHAT_MSG_WHISPER_INFORM", HideMarked)
    filterOn = a and b
end

-- ---------------------------------------------------------
-- Names from the game's damage meter, for instance shards the whisper could not name. It lists every
-- kind of enemy in the fight just finished, and may only be read once combat has ended.
-- ---------------------------------------------------------
local readTries = 0
local function ReadFoes()
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then return nil, true end
    local ST = Enum and Enum.DamageMeterSessionType or {}
    local MT = Enum and Enum.DamageMeterType or {}
    local view = Tbl(Safe(C_DamageMeter.GetCombatSessionFromType, ST.Current or 1, MT.EnemyDamageTaken or 10))
    local sources = view and Tbl(view.combatSources)
    if not sources then return nil end
    local foes, have = {}, {}
    for _, src in ipairs(sources) do
        src = Tbl(src)
        local name = src and Str(src.name)
        local guid = src and Str(src.sourceGUID)
        if name and name ~= "" and name ~= "Unknown" and name ~= UNKNOWNOBJECT and not (guid and guid:sub(1, 7) == "Player-") then
            if not have[name] then
                have[name] = true
                foes[#foes + 1] = name
            end
        end
    end
    if #foes == 0 then return nil end
    return foes
end

local function NameUnnamed(foes)
    for guid in pairs(unnamed) do
        local rec = db.shards[guid]
        if rec and not rec.n then
            if #foes == 1 then
                NameShards({ guid }, foes[1])
            else
                rec.among = {}
                for i = 1, math.min(#foes, 4) do rec.among[i] = foes[i] end
            end
        end
    end
    unnamed = {}
    Changed()
end

local function TryRead()
    if not next(unnamed) then return end
    if Yes(Safe(InCombatLockdown)) then return end -- a new fight began: the meter has moved on
    local foes, never = ReadFoes()
    if foes then NameUnnamed(foes) return end
    readTries = readTries + 1
    if never or readTries > 6 then unnamed = {} return end
    C_Timer.After(1.5, TryRead)
end
ReadSoon = function()
    readTries = 0
    C_Timer.After(1.2, TryRead) -- after the whisper has had its chance
end

-- ---------------------------------------------------------
-- Bags
-- ---------------------------------------------------------
local inBags = nil      -- [shard guid] = true, as of the last scan; nil until the first scan
local allItems = nil    -- [item guid] = { bag, slot } for everything else in the bags
local bankFlag = false
local lastSpent = nil   -- { rec, t, how }: the shard just used, until we learn what it was used for
local newStones = {}    -- { guid, name, t }: stones that appeared before their shard was seen to go

local function ShardGuidAt(bag, slot)
    if Safe(C_Container.GetContainerItemID, bag, slot) ~= SHARD_ITEM then return nil end
    return Str(Safe(C_Item.GetItemGUID, ItemLocation:CreateFromBagAndSlot(bag, slot)))
end
ns.ShardGuidAt = ShardGuidAt

-- Some close events never arrive on this client, so the game is asked directly where it can be
local function BankOpen()
    local mgr, types = C_PlayerInteractionManager, Enum and Enum.PlayerInteractionType
    if mgr and mgr.IsInteractingWithNpcOfType and types then
        for _, key in ipairs({ "CharacterBanker", "Banker" }) do
            if types[key] and Yes(Safe(mgr.IsInteractingWithNpcOfType, types[key])) then return true end
        end
        return false
    end
    return bankFlag
end

local function ItemNameAt(bag, slot)
    local info = Tbl(Safe(C_Container.GetContainerItemInfo, bag, slot))
    local name = info and Str(info.itemName)
    if not name and info then
        local link = Str(info.hyperlink)
        name = link and link:match("%[(.-)%]") or nil
    end
    return name
end

local function IsStone(name)
    if not name then return false end
    for _, s in ipairs(STONES) do
        if name:find(s, 1, true) then return true end
    end
    return false
end

-- Returns nil when the bags cannot be trusted right now: not loaded, or a shard whose GUID is
-- unreadable this moment (it would look spent, then new, and lose its soul).
local function ScanBags()
    local shards, others, n = {}, {}, 0
    local slotsTotal = 0
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        local slots = Num(Safe(C_Container.GetContainerNumSlots, bag)) or 0
        slotsTotal = slotsTotal + slots
        for slot = 1, slots do
            local id = Safe(C_Container.GetContainerItemID, bag, slot)
            if IsSecret(id) then return nil end
            if id == SHARD_ITEM then
                local guid = ShardGuidAt(bag, slot)
                if not guid then return nil end
                shards[guid] = true
                n = n + 1
            elseif id then
                local guid = Str(Safe(C_Item.GetItemGUID, ItemLocation:CreateFromBagAndSlot(bag, slot)))
                if guid then others[guid] = { bag, slot } end
            end
        end
    end
    if slotsTotal == 0 then return nil end
    return shards, n, others
end
ns.ScanBags = ScanBags

local function Source(rec)
    return rec.n and Colored(rec, rec.n) or "an unnamed soul"
end

local function Inherit(itemGuid, itemName, sp)
    local r = sp.rec
    db.made[itemGuid] = { n = r.n, cat = r.cat, tier = r.tier, among = r.among, raid = r.raid, item = itemName }
    sp.how = "is now your " .. itemName
end

local function Used(shardGuid)
    local rec = db.shards[shardGuid]
    db.shards[shardGuid] = nil
    unnamed[shardGuid], bossWait[shardGuid] = nil, nil
    db.used = (db.used or 0) + 1
    if not rec then return end
    rec.usedAt = time()
    table.insert(db.history, 1, rec)
    while #db.history > HISTORY_MAX do table.remove(db.history) end
    if rec.keep then
        local text = "A keeper was spent: the soul of " .. (rec.n or "an unnamed soul") .. "."
        Print("|cffff4040" .. text .. "|r")
        if UIErrorsFrame and UIErrorsFrame.AddMessage then pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, text, 1, 0.3, 0.3) end
        pcall(PlaySound, 8959)
    end
    if rec.before then return end
    local sp = { rec = rec, t = Now() }
    lastSpent = sp
    -- A stone that showed up a moment before the shard went was made from it
    for i = #newStones, 1, -1 do
        local s = newStones[i]
        if Now() - s.t <= 2.5 and not sp.how then Inherit(s.guid, s.name, sp) end
        table.remove(newStones, i)
    end
    -- Wait a moment for the stone or the pet, then say what the soul was spent on
    C_Timer.After(1.5, function()
        if not db.announce then return end
        Print("The soul of " .. Source(rec) .. " " .. (sp.how or "was spent") .. ".")
    end)
end

local function OnBags()
    if not db then return end
    if Safe(GetCursorInfo) ~= nil then return end -- something is being dragged: wait for it to land
    local found, _, others = ScanBags()
    if not found then return end
    if not inBags then
        -- First look this session: shards already here keep what is on record for them, and any with no
        -- record were captured before the addon was watching.
        local known, unknown = 0, 0
        for guid in pairs(found) do
            if db.shards[guid] == nil then db.shards[guid] = { before = true }; unknown = unknown + 1
            else known = known + 1 end
        end
        inBags, allItems = found, others
        Debug("first scan: " .. known .. " on record, " .. unknown .. " new to the ledger")
        Changed()
        return
    end
    local bank = BankOpen()
    for guid in pairs(inBags) do
        if not found[guid] then
            -- Gone from the bags. With the bank open it was most likely put away, so the record stays.
            if not bank then Used(guid) end
        end
    end
    for guid in pairs(found) do
        if not inBags[guid] then
            if db.shards[guid] == nil then NewShard(guid) end -- one with a record came back from the bank
        end
    end
    -- Stones made from a shard carry its soul on
    for guid, at in pairs(others) do
        if not allItems[guid] and not db.made[guid] then
            local name = ItemNameAt(at[1], at[2])
            if IsStone(name) then
                if lastSpent and not lastSpent.how and Now() - lastSpent.t <= 2.5 then
                    Inherit(guid, name, lastSpent)
                else
                    newStones[#newStones + 1] = { guid = guid, name = name, t = Now() }
                end
            end
        end
    end
    if not bank then
        for guid in pairs(db.made) do
            if allItems[guid] and not others[guid] then db.made[guid] = nil end
        end
    end
    inBags, allItems = found, others
    Changed()
end

-- ---------------------------------------------------------
-- Keepers: shards you mean to hold on to. Nothing can stop the game from spending one, so the
-- addon marks them and tells you loudly when one goes.
-- ---------------------------------------------------------
local lastHover = nil
function ns.ToggleKeep(guid)
    local rec = guid and db.shards[guid]
    if not rec then return false end
    rec.keep = (not rec.keep) or nil
    Print((rec.keep and "Keeping " or "No longer keeping ") .. Colored(rec, ns.Title(rec)) .. ".")
    Changed()
    return true
end

-- ---------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------
local function TooltipGuid(tooltip, data)
    local guid = Str(data.guid)
    if guid then return guid end
    -- Some bag frames do not pass the item's GUID. The slot under the mouse has it.
    local owner = tooltip.GetOwner and tooltip:GetOwner() or nil
    if not owner then return nil end
    local bag = Num(owner.GetBagID and Safe(owner.GetBagID, owner)) or Num(owner.GetBag and Safe(owner.GetBag, owner))
    local slot = Num(owner.GetID and Safe(owner.GetID, owner))
    if bag and slot then
        return Str(Safe(C_Item.GetItemGUID, ItemLocation:CreateFromBagAndSlot(bag, slot)))
    end
    return nil
end

local function AddToTooltip(tooltip, data)
    if not db or not Tbl(data) then return end
    local id = Num(data.id)
    if id == SHARD_ITEM then
        local guid = TooltipGuid(tooltip, data)
        if not guid then return end
        lastHover = guid
        local rec = db.shards[guid]
        local c = ns.Cat(rec)
        -- A shard with a name on record is renamed in its own tooltip: "Soul Shard" becomes "Soul of X"
        -- in the category color. Only the tooltip changes; the item is still a Soul Shard everywhere else.
        -- A shard with no name yet (a dungeon creature still unnamed, or "one of" several) keeps the
        -- name "Soul Shard" but takes its category color, since the kind of soul is known.
        local titled = false
        if db.title and rec and not rec.before and (rec.n or ns.CatKey(rec) ~= "unknown") then
            local name = tooltip.GetName and tooltip:GetName()
            local line = tooltip.TextLeft1 or (name and _G[name .. "TextLeft1"])
            if line and line.SetText and line.SetTextColor then
                line:SetTextColor(c.r, c.g, c.b)
                if rec.n then
                    line:SetText(ns.Title(rec))
                    titled = true
                end
            end
        end
        tooltip:AddLine(" ")
        if not rec or rec.before then
            tooltip:AddLine(ns.Title(rec), 0.6, 0.6, 0.6)
        else
            if not titled then tooltip:AddLine(ns.Title(rec), c.r, c.g, c.b) end
            local detail = ns.Detail(rec)
            if detail ~= "" then tooltip:AddLine(detail, 0.8, 0.8, 0.8) end
        end
        if rec and rec.keep then tooltip:AddLine("Keeper", 1, 0.82, 0) end
    elseif next(db.made) then
        local guid = TooltipGuid(tooltip, data)
        local m = guid and db.made[guid]
        if not m then return end
        local c = ns.Cat(m)
        tooltip:AddLine(" ")
        tooltip:AddLine("Made from the soul of " .. (m.n or "an unnamed creature"), c.r, c.g, c.b)
    else
        return
    end
    if tooltip.Show then tooltip:Show() end
end

-- ---------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------
local function Line(rec)
    local detail = ns.Detail(rec)
    return (rec and rec.keep and "|cffffd100*|r " or "") .. Colored(rec, ns.Title(rec)) .. (detail ~= "" and (" |cff888888" .. detail .. "|r") or "")
end
ns.Line = Line

-- Shards in the bags, best first
function ns.BagList()
    local found = ScanBags()
    local list = {}
    for guid in pairs(found or {}) do list[#list + 1] = { guid = guid, rec = db.shards[guid] } end
    table.sort(list, function(a, b)
        local oa, ob = ns.Cat(a.rec).order, ns.Cat(b.rec).order
        if oa ~= ob then return oa < ob end
        local ta, tb = a.rec and a.rec.at or 0, b.rec and b.rec.at or 0
        if ta ~= tb then return ta > tb end
        return a.guid < b.guid
    end)
    return list
end

local function ListBags()
    local list = ns.BagList()
    if #list == 0 then Print("No Soul Shards in your bags.") return end
    Print(#list .. " Soul Shard" .. (#list == 1 and "" or "s") .. " in your bags:")
    for i, e in ipairs(list) do print("  " .. i .. ". " .. Line(e.rec)) end
end

local function ListUsed(count)
    count = math.min(count or 10, #db.history)
    if count == 0 then Print("No souls spent yet.") return end
    Print("Last " .. count .. " souls spent:")
    for i = 1, count do print("  " .. i .. ". " .. Line(db.history[i])) end
end

local function Keep(arg)
    local guid
    local n = tonumber(arg)
    if n then
        local e = ns.BagList()[n]
        guid = e and e.guid
    else
        guid = lastHover
    end
    if not (guid and ns.ToggleKeep(guid)) then
        Print("Hover a Soul Shard and type /shards keep, or use its number from /shards list.")
    end
end

local SWITCHES = {
    announce = "Chat lines for captured and spent souls are ",
    icons = "Colored borders on shard icons are ",
    whisper = "Asking for hidden names by a whisper to yourself is ",
    title = "Renaming and coloring a shard's name in its tooltip is ",
}

local function Slash(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    if cmd == "" then
        if ns.ToggleWindow then ns.ToggleWindow() else ListBags() end
    elseif cmd == "list" then
        ListBags()
    elseif cmd == "used" then
        ListUsed(tonumber(arg))
    elseif cmd == "keep" then
        Keep(arg)
    elseif SWITCHES[cmd] then
        if arg == "on" then db[cmd] = true elseif arg == "off" then db[cmd] = false else db[cmd] = not db[cmd] end
        Print(SWITCHES[cmd] .. (db[cmd] and "on" or "off") .. ".")
        Changed()
    elseif cmd == "stats" then
        local onRecord = 0
        for _ in pairs(db.shards) do onRecord = onRecord + 1 end
        Print((db.captured or 0) .. " souls captured, " .. (db.used or 0) .. " spent, " .. onRecord .. " shards on record.")
    elseif cmd == "status" then
        Prune()
        local pending = 0
        for _ in pairs(asks) do pending = pending + 1 end
        Print("version " .. ns.VERSION .. ", whisper " .. (db.whisper and "on" or "off") .. ", chat filter " .. (filterOn and "installed" or "missing")
            .. (blocked and ", whispers blocked this session" or "") .. ", " .. #captures .. " live casts, " .. pending .. " names asked for.")
    elseif cmd == "debug" then
        debugOn = not debugOn
        Print("Debug lines are " .. (debugOn and "on" or "off") .. ".")
    else
        Print("/shards (the ledger window), /shards list, /shards used [n], /shards keep [n], /shards icons [on|off], "
            .. "/shards title [on|off], /shards announce [on|off], /shards whisper [on|off], /shards stats, "
            .. "/shards status, /shards debug")
    end
end
ns.Slash = Slash

-- ---------------------------------------------------------
-- Events
-- ---------------------------------------------------------
local handlers = {}
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok and debugOn then Print(event .. ": " .. tostring(err)) end
    end
end)
local function On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        pcall(frame.RegisterEvent, frame, event) -- an event this client does not have is skipped
    end
    table.insert(handlers[event], fn)
end
ns.On = On

-- Records written by earlier versions
local function Upgrade()
    local was = db.version or 1
    local function each(fn)
        for _, list in ipairs({ db.shards, db.history, db.made }) do
            for _, rec in pairs(list) do fn(rec) end
        end
    end
    each(function(rec)
        if not rec.cat and not rec.before and not rec.item then -- 0.1.0 had no categories
            if rec.pvp then rec.cat = "pvp"
            elseif rec.n then rec.cat = "normal"
            else rec.cat = "unknown" end
            if rec.cat ~= "pvp" then rec.lvl = nil end
            rec.pvp = nil
        end
        rec.honor, rec.npc = nil, nil
    end)
    if was < 2 then
        for _, rec in pairs(db.shards) do
            if not rec.before then
                Bump(db.stats.cat, CatKey(rec), 1)
                CountName(rec, 1)
            end
        end
    end
    if was < 3 and db.stats.cat.pvplow then -- 0.2.0 kept kills without honor apart; they give no shard
        Bump(db.stats.cat, "pvp", db.stats.cat.pvplow)
        db.stats.cat.pvplow = nil
    end
    if was < 4 then
        -- 0.4.0 colors: rares are their own tier, "lesser" became "low level", critters are gone
        each(function(rec)
            if rec.cat == "lesser" then rec.cat = "low" end
            if rec.cat == "elite" and (rec.cls == "rare" or rec.cls == "rareelite") then rec.cat = "rare" end
            rec.low = nil
        end)
        if db.stats.cat.lesser then
            Bump(db.stats.cat, "low", db.stats.cat.lesser)
            db.stats.cat.lesser = nil
        end
    end
    db.npcNames = nil
    db.version = 4
end

On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    SoulLedgerDB = SoulLedgerDB or {}
    db = SoulLedgerDB
    ns.db = db
    db.shards = db.shards or {}
    db.history = db.history or {}
    db.made = db.made or {}
    db.stats = db.stats or {}
    db.stats.cat = db.stats.cat or {}
    db.stats.mobs = db.stats.mobs or {}
    db.stats.players = db.stats.players or {}
    if db.announce == nil then db.announce = true end
    if db.icons == nil then db.icons = true end
    if db.whisper == nil then db.whisper = true end
    if db.title == nil then db.title = true end
    Upgrade()

    SLASH_SOULLEDGER1, SLASH_SOULLEDGER2 = "/shards", "/soulledger"
    SlashCmdList["SOULLEDGER"] = Slash

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            pcall(AddToTooltip, tooltip, data)
        end)
    end
    InstallFilter()
end)

On("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, OnBags) end)
On("BAG_UPDATE_DELAYED", OnBags)
On("BANKFRAME_OPENED", function() bankFlag = true end)
On("BANKFRAME_CLOSED", function() bankFlag = false end)
On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function() bankFlag = false end)

On("PLAYER_TARGET_CHANGED", function() targetEpoch = targetEpoch + 1 end)

-- The spell leaves: read the target while it is certainly the one being cast on
On("UNIT_SPELLCAST_SENT", function(unit, targetName, _, spellID)
    if unit ~= "player" then return end
    spellID = Num(spellID)
    local drain = spellID and DRAIN_IDS[spellID]
    if not (drain or (spellID and BURN_IDS[spellID])) then return end
    local info = ReadUnit("target")
    -- A cast that names someone other than the target went to a mouseover or a unit frame
    targetName = Str(targetName)
    if info and info.n and targetName and targetName ~= "" and not info.n:find(targetName, 1, true) then
        local other = ReadUnit("mouseover")
        info = (other and other.n and other.n:find(targetName, 1, true)) and other or { t = Now(), n = targetName, elsewhere = true }
    elseif not info and targetName and targetName ~= "" then
        info = { t = Now(), n = targetName, elsewhere = true }
    end
    sent = { info = info, t = Now(), drain = drain and true or false }
end)

local function CastInfo(wantDrain)
    if sent and sent.drain == wantDrain and Now() - sent.t <= 1 then
        local info = sent.info
        sent = nil
        return info
    end
    return ReadUnit("target")
end

On("UNIT_SPELLCAST_CHANNEL_START", function(unit, _, spellID)
    if unit ~= "player" then return end
    if IsSecret(spellID) then
        captures = {} -- cannot tell what is being channelled, so nothing that is live can be trusted
        return
    end
    spellID = Num(spellID)
    if not (spellID and DRAIN_IDS[spellID]) then return end
    local info = CastInfo(true)
    if not info then return end
    local cap = OpenCapture("drain", info)
    if cap.info.hidden and not cap.info.elsewhere and not cap.token then Ask(cap) end
end)
On("UNIT_SPELLCAST_CHANNEL_STOP", function(unit)
    if unit ~= "player" then return end
    for _, c in ipairs(captures) do
        if c.kind == "drain" and c.running then c.running, c.stoppedAt = false, Now() end
    end
    C_Timer.After(0.3, OnBags)
end)
On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit ~= "player" then return end
    spellID = Num(spellID)
    if not (spellID and BURN_IDS[spellID]) then return end
    local info = CastInfo(false)
    if not info then return end
    local cap = OpenCapture("burn", info)
    if info.hidden and not info.elsewhere then Ask(cap) end
end)

On("CHAT_MSG_WHISPER", OnWhisper)
On("ADDON_ACTION_BLOCKED", function(who)
    if Str(who) ~= ADDON_NAME or blocked then return end
    blocked = true
    asks = {}
    Print("The game refused a whisper, so hidden names will not be asked for again this session.")
end)
On("ADDON_ACTION_FORBIDDEN", function(who)
    if Str(who) == ADDON_NAME then blocked = true end
end)

-- Boss fights are announced by name, also inside instances where the target is hidden
On("ENCOUNTER_START", function(_, name) encounterName = Str(name) end)
On("ENCOUNTER_END", function(_, name)
    name = Str(name) or encounterName
    encounterName = nil
    if name then
        local guids = {}
        for guid in pairs(bossWait) do guids[#guids + 1] = guid end
        NameShards(guids, name)
    end
    bossWait = {}
    C_Timer.After(1, RereadLines)
    if next(unnamed) then ReadSoon() end
end)

-- A new fight: the meter moves on, so shards still unnamed from the last one keep what they have
On("PLAYER_REGEN_DISABLED", function() unnamed = {} end)
On("PLAYER_REGEN_ENABLED", function()
    RereadLines()
    if next(unnamed) then ReadSoon() end
    C_Timer.After(0.3, OnBags)
end)
On("ADDON_RESTRICTION_STATE_CHANGED", function() C_Timer.After(0.5, RereadLines) end)

-- A demon summoned right after a shard went was summoned with it; one that leaves may give it back
On("UNIT_PET", function(unit)
    if unit ~= "player" then return end
    if Yes(Safe(UnitExists, "pet")) then
        local sp = lastSpent
        if not sp or sp.how or Now() - sp.t > 3 then return end
        local what = Str(Safe(UnitCreatureFamily, "pet")) or Str(Safe(UnitName, "pet")) or "demon"
        sp.how = "summoned your " .. what
        local r = sp.rec
        db.petSoul = { n = r.n, cat = r.cat, raid = r.raid, world = r.world, cls = r.cls, lvl = r.lvl, class = r.class, tier = r.tier, inst = r.inst, zone = r.zone }
    else
        petGoneT = Now()
        -- The shard may have come back a moment before the demon was seen to go
        local o = orphan
        local rec = o and db.shards[o.guid]
        if rec and db.petSoul and Now() - o.t <= 3 and rec.cat == "unknown" then
            local p = db.petSoul
            Revise(rec, function(r)
                r.n, r.cat, r.raid, r.world, r.cls, r.lvl, r.class, r.tier = p.n, p.cat, p.raid, p.world, p.cls, p.lvl, p.class, p.tier
                r.inst, r.zone, r.returned = p.inst, p.zone, true
            end)
            db.petSoul, orphan = nil, nil
            Changed()
        end
    end
end)
