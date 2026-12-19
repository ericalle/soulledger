"""Offline check of SoulLedger against a small stand-in for the game client. Needs: pip install lupa"""
import os, sys
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(HERE, "..", "SoulLedger")

MOCK = r'''
SECRET = {}                            -- stands for a value the client has made secret
clock, printed, timers, frames, sentChat, shown = 100, {}, {}, {}, {}, {}
bags = { [0] = {}, {}, {}, {}, {} }   -- bags[bag][slot] = { id=, guid=, name= }
units = {}                             -- units[token] = { name, rest, guid, level, player, class, cls, hidden, boss, family, ctype }
instance = nil                         -- { kind, name }
combat, chatLocked, bankOpen, cursor = false, false, false, nil
meter = nil
chatFilters = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[#t+1] = tostring(select(i, ...)) end printed[#printed+1] = table.concat(t, " ") end
function GetTime() return clock end
function time() return 1797000000 end
date = os.date
tinsert = table.insert
function GetRealZoneText() return instance and instance.name or "Westfall" end
function IsInInstance() if instance then return true, instance.kind end return false, "none" end
function GetInstanceInfo() return instance and instance.name end
function InCombatLockdown() return combat end
function IsEncounterInProgress() return chatLocked end
function GetCursorInfo() return cursor end
function issecretvalue(v) return v == SECRET end
function PlaySound() end
NUM_BAG_SLOTS = 4
C_Timer = { After = function(s, fn) timers[#timers+1] = { at = clock + s, fn = fn } end }
function Advance(s)
  local target = clock + s
  while true do
    local idx
    for i, t in ipairs(timers) do if t.at <= target and (not idx or t.at < timers[idx].at) then idx = i end end
    if not idx then break end
    local t = table.remove(timers, idx)
    clock = math.max(clock, t.at)
    t.fn()
  end
  clock = target
end
C_Container = {
  GetContainerNumSlots = function(bag) return 16 end,
  GetContainerItemID = function(bag, slot) local it = bags[bag] and bags[bag][slot]; return it and it.id or nil end,
  GetContainerItemInfo = function(bag, slot) local it = bags[bag][slot]; return it and { itemName = it.name, itemID = it.id } or nil end,
}
ItemLocation = { CreateFromBagAndSlot = function(self, bag, slot) return { bag = bag, slot = slot } end }
C_Item = { GetItemGUID = function(loc) local it = bags[loc.bag] and bags[loc.bag][loc.slot]; return it and it.guid or nil end }
C_PlayerInteractionManager = { IsInteractingWithNpcOfType = function(t) return bankOpen and t == 67 end }
function UnitExists(u) return units[u] ~= nil end
function UnitName(u) local x = units[u]; if not x then return nil end if x.hidden then return SECRET end return x.name, x.rest end
function UnitGUID(u) local x = units[u]; if not x then return nil end if x.hidden then return SECRET end return x.guid end
function UnitLevel(u) return units[u] and units[u].level end
function UnitIsPlayer(u) return units[u] and units[u].player or false end
function UnitClass(u) return units[u] and units[u].class, units[u] and units[u].token end
LOCALIZED_CLASS_NAMES_MALE = { WARLOCK = "Warlock" }
function UnitClassification(u) return units[u] and (units[u].cls or "normal") end
function UnitCreatureType(u) local x = units[u]; if not x then return nil end if x.hidden then return SECRET end return x.ctype or "Humanoid" end
function UnitIsUnit(a, b) return units[a] ~= nil and units[a] == units[b] end
function UnitIsAFK() return false end
function UnitIsDND() return false end
function UnitCreatureFamily(u) return units[u] and units[u].family end
function GetUnitName(u, full) return "Talenel Unbroken" end
C_ChatInfo = { InChatMessagingLockdown = function() return chatLocked end }
function ChatFrame_AddMessageEventFilter(event, fn) chatFilters[event] = fn end
function SendChatMessage(text, kind, lang, to)
  if chatLocked then error("blocked") end
  local t = units.target
  text = text:gsub("%%t", t and (t.name .. (t.rest and (" " .. t.rest) or "")) or "<no target>")
  sentChat[#sentChat+1] = text
  local hide = chatFilters.CHAT_MSG_WHISPER and chatFilters.CHAT_MSG_WHISPER(nil, "CHAT_MSG_WHISPER", text)
  if not hide then shown[#shown+1] = text end
  Fire("CHAT_MSG_WHISPER", text, "Talenel", "", "", "", "", 0, 0, "", 0, #sentChat, "Player-1-ME")
end
C_DamageMeter = { GetCombatSessionFromType = function(st, mt) return meter and { combatSources = meter } or nil end }
Enum = { TooltipDataType = { Item = 0 }, DamageMeterSessionType = { Current = 1 }, DamageMeterType = { EnemyDamageTaken = 10 },
         PlayerInteractionType = { CharacterBanker = 67, Banker = 8 } }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) tipHook = fn end }
SlashCmdList = {}
UISpecialFrames = {}
function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...) local r = orig(...) fn(...) return r end
end
local function Widget(kind)
  local w = { kind = kind, events = {}, scripts = {}, shown = true, made = {} }
  function w:SetScript(k, fn) self.scripts[k] = fn end
  function w:HookScript(k, fn) self.scripts[k] = fn end
  function w:RegisterEvent(e) if e == "COMBAT_LOG_EVENT_UNFILTERED" then error("blocked") end self.events[e] = true end
  function w:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
  function w:Hide() self.shown = false end
  function w:SetShown(v) self.shown = v and true or false end
  function w:IsShown() return self.shown end
  function w:SetText(t) self.text = t end
  function w:GetText() return self.text end
  function w:SetVertexColor(r, g, b) self.color = { r, g, b } end
  function w:GetID() return self.id or 0 end
  function w:GetParent() return self.parent end
  function w:CreateTexture() local t = Widget("Texture"); self.made[#self.made+1] = t; return t end
  function w:CreateFontString() local t = Widget("FontString"); self.made[#self.made+1] = t; return t end
  local absent = { EnumerateValidItems = true, UpdateItems = true, GetBagID = true, GetBag = true, IsCached = true, info = true }
  setmetatable(w, { __index = function(_, k)
    if absent[k] or (type(k) == "string" and k:find("^SoulLedger")) then return nil end
    return function() end
  end })
  return w
end
NewWidget = Widget
UIParent = Widget("Frame")
GameTooltip = Widget("GameTooltip")
UIErrorsFrame = Widget("Frame")
units.player = { name = "Talenel", guid = "Player-1-ME", level = 14, player = true }
function CreateFrame(kind, name, parent)
  local f = Widget(kind)
  f.parent = parent
  if name then _G[name] = f end
  frames[#frames+1] = f
  return f
end
function Fire(event, ...) for _, f in ipairs(frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end end end
function Tip(guid, id)
  local lines = {}
  local title = { text = "Soul Shard" }
  function title:SetText(t) self.text = t end
  function title:SetTextColor(r, g, b) self.color = { r, g, b } end
  local tip = { TextLeft1 = title, AddLine = function(self, text) lines[#lines+1] = text end, Show = function() end }
  tipHook(tip, { id = id or 6265, guid = guid })
  tipTitle, tipTitleColor = title.text, title.color
  return title.text .. " || " .. table.concat(lines, " | ")
end
'''

class Client:
    def __init__(self, saved=None):
        self.lua = lua51.LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(MOCK)
        if saved: self.lua.execute(saved)
        self.ns = self.lua.table()
        load = self.lua.eval("function(src, name) local f, err = loadstring(src, name); assert(f, err); return f end")
        for name in ("Core.lua", "Icons.lua", "Window.lua"):
            load(open(os.path.join(ADDON, name)).read(), name)("SoulLedger", self.ns)
        self.G = self.lua.globals()
        self.fire, self.advance, self.tip = self.G.Fire, self.G.Advance, self.G.Tip
    def put(self, bag, slot, guid, item=6265, name="Soul Shard"):
        self.lua.execute("bags[%d][%d] = { id = %d, guid = '%s', name = '%s' }" % (bag, slot, item, guid, name))
        self.fire("BAG_UPDATE_DELAYED")
    def take(self, bag, slot):
        self.lua.execute("bags[%d][%d] = nil" % (bag, slot)); self.fire("BAG_UPDATE_DELAYED")
    def target(self, name=None, **kw):
        if name is None:
            self.lua.execute("units.target = nil")
        else:
            f = ["name='%s'" % name]
            for k, v in kw.items():
                f.append("%s=%s" % (k, ("'%s'" % v) if isinstance(v, str) else str(v).lower()))
            self.lua.execute("units.target = { %s }" % ", ".join(f))
        self.fire("PLAYER_TARGET_CHANGED")
    def drain(self, spell=1120):
        self.fire("UNIT_SPELLCAST_SENT", "player", "", "c1", spell)
        self.fire("UNIT_SPELLCAST_CHANNEL_START", "player", "c1", spell)
    def stop(self): self.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "c1", 1120)
    def said(self, text): return any(text in p for p in self.G.printed.values())
    def rec(self, guid): return self.G.SoulLedgerDB.shards[guid]

checks = 0
def ok(c, cond, what):
    global checks
    checks += 1
    if not cond:
        print("FAIL:", what); print("\n".join(c.G.printed.values())); sys.exit(1)

c = Client()
c.lua.execute("bags[0][1] = { id = 6265, guid = 'Item-1-0-OLD', name = 'Soul Shard' }")
c.fire("ADDON_LOADED", "SoulLedger"); c.fire("PLAYER_LOGIN"); c.fire("PLAYER_ENTERING_WORLD"); c.advance(3)
ok(c, "before the ledger" in c.tip("Item-1-0-OLD"), "a shard already held is marked as from before")

# normal mob, shard at the kill: green, no level shown
c.target("Defias Pillager", level=14); c.drain(); c.advance(4); c.stop(); c.advance(0.2); c.put(0, 2, "Item-1-0-A")
t = c.tip("Item-1-0-A")
ok(c, c.rec("Item-1-0-A").cat == "normal" and "Soul of Defias Pillager" in t and "Level" not in t and "Westfall" in t, "normal mob: " + t)
ok(c, c.said("|cffffffffDefias Pillager|r"), "capture line uses the category color (white for a regular mob)")
ok(c, t.startswith("Soul of Defias Pillager || ") and t.count("Soul of Defias Pillager") == 1 and c.G.tipTitleColor[1] == 1.0,
   "the tooltip title becomes the soul's name, once: " + t)
c.ns.Slash("title off"); t = c.tip("Item-1-0-A")
ok(c, t.startswith("Soul Shard || ") and "Soul of Defias Pillager" in t, "title off keeps the stock name and our line: " + t)
c.ns.Slash("title on")

# a shard on a damage tick while the target lives, then a second at the kill: both the same soul
c.advance(20); c.target("Riverpaw Gnoll", level=15); c.drain(); c.advance(3.2); c.put(0, 3, "Item-1-0-T1")
c.advance(2); c.stop(); c.advance(0.3); c.put(0, 4, "Item-1-0-T2")
ok(c, c.rec("Item-1-0-T1").n == "Riverpaw Gnoll" and c.rec("Item-1-0-T2").n == "Riverpaw Gnoll", "tick shard and kill shard share the soul")
ok(c, c.rec("Item-1-0-T1").cat == "high" and "Above your level, Westfall" in c.tip("Item-1-0-T1"), "a mob one level above is green: " + c.tip("Item-1-0-T1"))

# chain casting: the kill's shard lands just after the next channel began
c.advance(20); c.target("Murloc Scout", level=12); c.drain(); c.advance(4); c.stop()
c.target("Murloc Hunter", level=13); c.drain(); c.advance(0.4); c.put(0, 5, "Item-1-0-C1")
ok(c, c.rec("Item-1-0-C1").n == "Murloc Scout" and not c.rec("Item-1-0-C1").guess, "shard goes to the kill, not the young channel")
c.advance(4); c.stop(); c.advance(0.2); c.put(0, 6, "Item-1-0-C2")
ok(c, c.rec("Item-1-0-C2").n == "Murloc Hunter", "the next kill is named too")

# rare elite in the world: teal. Shadowburn kill.
c.advance(20); c.target("Foe Reaper 4000", level=20, cls="rareelite")
c.fire("UNIT_SPELLCAST_SENT", "player", "", "c2", 17877); c.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c2", 17877)
c.advance(3); c.put(0, 7, "Item-1-0-R")
ok(c, c.rec("Item-1-0-R").cat == "rare" and "Rare elite, Westfall" in c.tip("Item-1-0-R"), "world rare elite by Shadowburn: " + c.tip("Item-1-0-R"))

# player: two-part name, class and level, red
c.advance(20); c.target("Forgot", rest="Shards", level=60, player=True)
c.lua.execute("units.target.class = 'Mage'"); c.drain(); c.advance(3); c.stop(); c.put(0, 8, "Item-1-0-P")
t = c.tip("Item-1-0-P")
ok(c, c.ns.CatKey(c.rec("Item-1-0-P")) == "pvp" and "Soul of Forgot Shards" in t and "Level 60 Mage" in t and "below" not in t, "player kill: " + t)
c.advance(20); c.target("Tim", level=10, player=True); c.drain(); c.advance(3); c.stop(); c.put(2, 7, "Item-1-0-PL")
ok(c, c.ns.CatKey(c.rec("Item-1-0-PL")) == "pvplow" and "below your level" in c.tip("Item-1-0-PL"), "player below your level: " + c.tip("Item-1-0-PL"))
ok(c, "Level 10 player" in c.tip("Item-1-0-PL"), "no class readable at all falls back to 'player'")
c.advance(20); c.target("Vex", level=14, player=True, token="WARLOCK"); c.drain(); c.advance(3); c.stop(); c.put(2, 10, "Item-1-0-PT")
ok(c, "Level 14 Warlock" in c.tip("Item-1-0-PT"), "class taken from the class token when the name is missing: " + c.tip("Item-1-0-PT"))
c.advance(20); c.target("Rin", level=14, player=True, token="DEATHKNIGHT"); c.drain(); c.advance(3); c.stop(); c.put(2, 11, "Item-1-0-PU")
ok(c, "Level 14 Deathknight" in c.tip("Item-1-0-PU"), "unknown token is still shown: " + c.tip("Item-1-0-PU"))
c.advance(20); c.target("Skullface", level=-1, player=True); c.drain(); c.advance(3); c.stop(); c.put(2, 8, "Item-1-0-PS")
ok(c, c.ns.CatKey(c.rec("Item-1-0-PS")) == "pvpskull" and "Level ??" in c.tip("Item-1-0-PS"), "skull-level player: " + c.tip("Item-1-0-PS"))

# a regular creature three or more levels below you: gray. An elite that low stays blue.
c.advance(20); c.target("Harvest Watcher", level=11); c.drain(); c.advance(3); c.stop(); c.put(2, 5, "Item-1-0-LOW")
t = c.tip("Item-1-0-LOW")
ok(c, c.rec("Item-1-0-LOW").cat == "low" and "Soul of Harvest Watcher" in t and "Low level, Westfall" in t, "low level mob is gray: " + t)
c.advance(20); c.target("Hogger", level=11, cls="elite"); c.drain(); c.advance(3); c.stop(); c.put(2, 6, "Item-1-0-HOG")
ok(c, c.rec("Item-1-0-HOG").cat == "elite", "a low level elite stays blue")

# no cast at all: unknown, never guessed
c.advance(30); c.put(0, 9, "Item-1-0-U")
ok(c, c.rec("Item-1-0-U").cat == "unknown" and "something unseen" in c.tip("Item-1-0-U"), "shard with no cast stays unknown")
ok(c, c.G.tipTitle == "Soul Shard" and c.G.tipTitleColor is None, "an unknown shard's title is left alone")

# dungeon elite: name hidden, the whisper names it and is hidden from chat
c.advance(20); c.lua.execute("instance = { kind = 'party', name = 'The Deadmines' }; combat = true")
c.fire("PLAYER_REGEN_DISABLED")
c.target("Defias Taskmaster", level=18, cls="elite", hidden=True); c.drain()
ok(c, c.G.sentChat[1] is not None and "Defias Taskmaster" in c.G.sentChat[1] and c.G.shown[1] is None, "name whisper sent and hidden")
c.advance(4); c.stop(); c.put(1, 1, "Item-1-0-D1")
t = c.tip("Item-1-0-D1")
ok(c, c.rec("Item-1-0-D1").cat == "trash" and "Soul of Defias Taskmaster" in t and "Dungeon elite, The Deadmines" in t, "dungeon elite named by whisper: " + t)

# dungeon non-elite: colored by level like a mob outside. A rare in a dungeon is teal.
c.advance(20); c.target("Defias Miner", level=15, cls="normal", hidden=True); c.drain(); c.advance(3); c.stop(); c.put(1, 2, "Item-1-0-D2")
t = c.tip("Item-1-0-D2")
ok(c, c.rec("Item-1-0-D2").cat == "high" and "Soul of Defias Miner" in t and "Above your level, The Deadmines" in t, "dungeon non-elite follows the level rule: " + t)
c.advance(20); c.target("Miner Johnson", level=19, cls="rareelite", hidden=True); c.drain(); c.advance(3); c.stop(); c.put(2, 9, "Item-1-0-DR")
ok(c, c.rec("Item-1-0-DR").cat == "rare" and "Rare elite, The Deadmines" in c.tip("Item-1-0-DR"), "dungeon rare is teal: " + c.tip("Item-1-0-DR"))

# whisper turned off: the meter names a pull with one kind of enemy, lists the kinds otherwise
c.ns.Slash("whisper off"); c.advance(20)
c.target("Goblin Woodcarver", level=18, cls="elite", hidden=True); c.drain(); c.advance(3); c.stop(); c.put(1, 3, "Item-1-0-D3")
t = c.tip("Item-1-0-D3")
ok(c, c.rec("Item-1-0-D3").n is None and t.startswith("Soul Shard || ") and "Soul of a dungeon creature" in t, "unnamed keeps the stock title: " + t)
ok(c, c.G.tipTitleColor is not None and abs(c.G.tipTitleColor[1] - 0xa3 / 255) < 0.01, "unnamed dungeon elite title is colored purple")
c.lua.execute("combat = false; meter = { { name = 'Goblin Woodcarver' } }"); c.fire("PLAYER_REGEN_ENABLED"); c.advance(2)
ok(c, "Soul of Goblin Woodcarver" in c.tip("Item-1-0-D3"), "meter names a single kind: " + c.tip("Item-1-0-D3"))
c.lua.execute("combat = true"); c.fire("PLAYER_REGEN_DISABLED")
c.target("Defias Wizard", level=18, cls="elite", hidden=True); c.drain(); c.advance(3); c.stop(); c.put(1, 4, "Item-1-0-D4")
c.lua.execute("combat = false; meter = { { name = 'Defias Wizard' }, { name = 'Defias Evoker' } }"); c.fire("PLAYER_REGEN_ENABLED"); c.advance(2)
t = c.tip("Item-1-0-D4")
ok(c, "one of: Defias Wizard, Defias Evoker" in t, "ambiguous pull: " + t)
ok(c, t.startswith("Soul Shard || ") and abs(c.G.tipTitleColor[1] - 0xa3 / 255) < 0.01, "a 'one of' shard stays Soul Shard, in its category color")
c.ns.Slash("whisper on")

# boss: chat is locked so nothing is whispered; the encounter gives the name; orange
c.advance(20); c.lua.execute("chatLocked = true; combat = true"); c.fire("PLAYER_REGEN_DISABLED")
c.fire("ENCOUNTER_START", 1144, "Edwin VanCleef", 1, 5)
n = len(list(c.G.sentChat.values()))
c.target("Edwin VanCleef", level=21, cls="elite", hidden=True); c.lua.execute("units.boss1 = units.target"); c.drain()
ok(c, len(list(c.G.sentChat.values())) == n, "no whisper while chat is locked")
c.advance(5); c.stop(); c.put(1, 5, "Item-1-0-BOSS")
t = c.tip("Item-1-0-BOSS")
ok(c, c.rec("Item-1-0-BOSS").cat == "boss" and "Soul of Edwin VanCleef" in t and "Dungeon boss" in t, "dungeon boss: " + t)
c.lua.execute("chatLocked = false; combat = false; units.boss1 = nil"); c.fire("ENCOUNTER_END", 1144, "Edwin VanCleef", 1, 5, 1); c.fire("PLAYER_REGEN_ENABLED")
# raid boss whose encounter name only arrives at the end: gold
c.advance(20); c.lua.execute("instance = { kind = 'raid', name = 'Hyjal Summit' }; chatLocked = true")
c.target("Rage Winterchill", level=-1, cls="worldboss", hidden=True); c.drain(); c.advance(5); c.stop(); c.put(1, 6, "Item-1-0-RB")
ok(c, c.rec("Item-1-0-RB").cat == "raidboss" and "Soul of a boss" in c.tip("Item-1-0-RB"), "raid boss waits for its name")
c.lua.execute("chatLocked = false"); c.fire("ENCOUNTER_END", 2468, "Rage Winterchill", 1, 40, 1)
ok(c, "Soul of Rage Winterchill" in c.tip("Item-1-0-RB") and "Raid boss, Hyjal Summit" in c.tip("Item-1-0-RB"), "raid boss: " + c.tip("Item-1-0-RB"))
c.lua.execute("instance = nil; meter = nil"); c.target()

# a shard whose GUID is unreadable for a moment is neither spent nor new
c.advance(20); c.lua.execute("bags[0][2].guid = nil"); c.fire("BAG_UPDATE_DELAYED")
c.lua.execute("bags[0][2].guid = 'Item-1-0-A'"); c.fire("BAG_UPDATE_DELAYED")
ok(c, "Defias Pillager" in c.tip("Item-1-0-A") and c.G.SoulLedgerDB.used is None, "unreadable shard keeps its soul")
# dragging an item pauses the scan
c.lua.execute("cursor = 'item'"); c.lua.execute("bags[0][2] = nil"); c.fire("BAG_UPDATE_DELAYED")
c.lua.execute("cursor = nil"); c.put(3, 9, "Item-1-0-A")
ok(c, "Defias Pillager" in c.tip("Item-1-0-A") and c.G.SoulLedgerDB.used is None, "soul follows the shard between slots")
# banking keeps the record, with no close event at all
c.lua.execute("bankOpen = true"); c.take(3, 9); c.lua.execute("bankOpen = false"); c.put(3, 9, "Item-1-0-A")
ok(c, "Defias Pillager" in c.tip("Item-1-0-A") and c.G.SoulLedgerDB.used is None, "banked shard keeps its record")

# keeper: marked from the hovered shard, shown in the tooltip, loud when spent
c.tip("Item-1-0-P"); c.ns.Slash("keep")
ok(c, c.rec("Item-1-0-P").keep == True and "Keeper" in c.tip("Item-1-0-P"), "keeper marked")
c.advance(20); c.take(0, 8); c.advance(2)
ok(c, c.said("A keeper was spent: the soul of Forgot Shards"), "spending a keeper warns")
ok(c, c.said("The soul of |cffff2a2aForgot Shards|r was spent."), "plain spend line")

# healthstone made from a shard carries the soul on
c.advance(20); c.lua.execute("bags[0][7] = nil"); c.put(2, 1, "Item-1-0-HS", 5512, "Minor Healthstone"); c.advance(2)
ok(c, c.said("Foe Reaper 4000|r is now your Minor Healthstone."), "stone inherits the soul")
ok(c, "Made from the soul of Foe Reaper 4000" in c.tip("Item-1-0-HS", 5512), "stone tooltip: " + c.tip("Item-1-0-HS", 5512))
c.take(2, 1)
ok(c, c.G.SoulLedgerDB.made["Item-1-0-HS"] is None, "used stone is forgotten")

# a demon summoned with a shard, and the shard it gives back when it leaves
c.advance(20); c.take(3, 9); c.advance(0.5)
c.lua.execute("units.pet = { name = 'Zhar', family = 'Voidwalker' }"); c.fire("UNIT_PET", "player"); c.advance(2)
ok(c, c.said("Defias Pillager|r summoned your Voidwalker."), "summon line")
c.advance(60); c.lua.execute("units.pet = nil"); c.fire("UNIT_PET", "player"); c.advance(0.5); c.put(3, 10, "Item-1-0-BACK")
t = c.tip("Item-1-0-BACK")
ok(c, "Soul of Defias Pillager" in t and "returned by your demon" in t, "returned shard keeps the demon's soul: " + t)

# counts
st = c.G.SoulLedgerDB.stats
ok(c, st.cat.normal == 4 and st.cat.high == 3 and st.cat.low == 1 and st.cat.elite == 1 and st.cat.rare == 2 and st.cat.trash == 3
   and st.cat.pvp == 3 and st.cat.pvplow == 1 and st.cat.pvpskull == 1 and st.cat.boss == 1 and st.cat.raidboss == 1
   and st.cat.unknown == 1, "category counts: " + str(dict(st.cat)))
ok(c, st.players["Forgot Shards"] == 1 and st.mobs["Riverpaw Gnoll"] == 2 and st.mobs["Edwin VanCleef"] == 1, "name counts")

# window and commands
for cmd in ("", "list", "used", "stats", "status", "icons off", "icons on", "announce off", "help", ""): c.ns.Slash(cmd)
ok(c, c.G.SoulLedgerFrame is not None, "window builds")
ok(c, c.said("Soul Shards in your bags"), "/shards list prints")
ok(c, c.said("chat filter installed"), "/shards status reports the filter")

# older saved data, and icon borders, on a fresh client with the bag frames present before login
c2 = Client('''
ContainerFrameCombinedBags = NewWidget("Frame")
cfbtn = NewWidget("ItemButton"); cfbtn.id = 2
function cfbtn:GetBagID() return 0 end
function ContainerFrameCombinedBags:UpdateItems() end
function ContainerFrameCombinedBags:EnumerateValidItems() return ipairs({ cfbtn }) end
Bagnon = { Item = { Update = function(self) end } }
SoulLedgerDB = { shards = { ["Item-1-0-A"] = { n = "Defias Pillager", zone = "Westfall", at = 1797000000 },
                            ["Item-1-0-P"] = { n = "Bob", cat = "pvp", honor = false, lvl = 60, class = "Mage", at = 1797000000 } },
                 history = {}, announce = true, captured = 2, version = 2,
                 stats = { cat = { normal = 1, pvplow = 1, lesser = 2 }, mobs = { ["Defias Pillager"] = 1 }, players = { Bob = 1 } }, npcNames = { [589] = "Defias Pillager" } }
bags[0][2] = { id = 6265, guid = "Item-1-0-A", name = "Soul Shard" }
bags[1][6] = { id = 6265, guid = "Item-1-0-P", name = "Soul Shard" }
''')
c2.fire("ADDON_LOADED", "SoulLedger"); c2.fire("PLAYER_LOGIN"); c2.fire("PLAYER_ENTERING_WORLD"); c2.advance(3)
d = c2.G.SoulLedgerDB
ok(c2, c2.rec("Item-1-0-A").cat == "normal" and d.version == 4 and d.stats.cat.pvp == 1 and d.stats.cat.pvplow is None
   and d.stats.cat.low == 2 and d.stats.cat.lesser is None and d.npcNames is None, "older records are upgraded")
c2.lua.execute("ContainerFrameCombinedBags:UpdateItems()")
edges = c2.G.cfbtn.SoulLedgerEdges
ok(c2, edges is not None and abs(edges[1].color[2] - 1.0) < 0.01 and edges[1].shown, "default bag border is white for a regular mob")
c2.lua.execute('''
bn = NewWidget("ItemButton"); bn.id = 6; bn.info = { itemID = 6265 }
function bn:GetBag() return 1 end
function bn:IsCached() return false end
Bagnon.Item.Update(bn)
''')
e = c2.G.bn.SoulLedgerEdges
ok(c2, e is not None and e[1].color[1] > 0.9 and e[1].color[2] < 0.3 and not e.skull.shown, "Bagnon border is red for a player kill")
c2.tip("Item-1-0-P"); c2.ns.Slash("keep")
ok(c2, c2.G.bn.SoulLedgerEdges.star.shown == True, "keeper star shows after marking")
c2.ns.Slash("icons off")
ok(c2, c2.G.bn.SoulLedgerEdges[1].shown == False and c2.G.cfbtn.SoulLedgerEdges[1].shown == False, "borders can be turned off")
print("all %d checks passed" % checks)
