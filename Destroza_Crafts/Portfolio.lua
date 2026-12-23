-- Destroza Crafts - Portfolio tab (replaces the Broker): what everything you
-- own is worth now, what you paid for it and what you gained or lost.
--
-- Nothing to enter by hand:
--  * Stock: bags and bank of every character from Syndicator (Baganator's
--    data addon), EllesmereUI's offline inventory (EllesmereUIBagsInventoryDB)
--    or Naowh QoL's Alt Item Counts, in that order;
--    without either only this character.
--  * Purchase prices: Naowh Forever's Ledger (AH and vendor purchases and
--    sales of all your characters). Cost basis = moving average: every
--    purchase adds to the pool, every sale takes out at the average.
--  * Value now: Naowh market price minus the 5% AH cut.
--  * Price history: Naowh's daily medians (14 days) and our own snapshot of
--    the total value at every new AH scan.
--  * One server (and faction) at a time: stock, Ledger, prices and history of
--    the server you are on, or of another one picked at the top.
local _, ns = ...
local W = ns.W

local AH_CUT = 0.05
local ROW_H = 26
local SIDEBAR_W = 236
local SNAPS_MAX = 200
local SPARK_DAYS = 14
local DAY = 86400
local TAG = "|cffffd200Destroza Portfolio:|r "
local TOP_N = 5
local CARD_H = 150

local P = {}
ns.Broker = P          -- UI.lua refreshes the tab through ns.Broker
ns.Portfolio = P

local function db() return ns.db.portfolio end
local function Naowh() return ns.Naowh() end

-------------------------------------------------------------------------------
-- Servers. A server is its number in the character GUIDs plus the faction
-- ("6945-Horde"); Forever has no realm names for addons. Naowh keys its data
-- by "<realm>-<faction>" (nk), Syndicator its characters by the ruleset
-- (PvE / PvP) - both are matched to the server here.
-------------------------------------------------------------------------------
local viewSid              -- server picked at the top; nil = the one you are on (every login starts there)
local homeSid
local function Account()
    local nf = Naowh()
    return nf and nf.AccountSettings and nf.AccountSettings() or nil
end
local function HomeSid()
    if not homeSid then
        local id, fac = ns.ServerID(UnitGUID("player")), UnitFactionGroup("player")
        if not (id and fac) then return "?" end
        homeSid = id .. "-" .. fac
    end
    return homeSid
end
local function View() return viewSid or HomeSid() end
local function AtHome() return viewSid == nil or viewSid == HomeSid() end

-- What is kept per server (the shown one unless sid is given).
local function Srv(sid)
    local all = db().servers
    if not all then all = {}; db().servers = all end
    sid = sid or View()
    local s = all[sid]
    if not s then s = {}; all[sid] = s end
    s.snaps, s.lastPrice, s.firstSeen = s.snaps or {}, s.lastPrice or {}, s.firstSeen or {}
    return s
end

local function SidOfGuid(guid)
    local id = ns.ServerID(guid)
    if not id then return nil end
    local c = ns.db.chars[guid]
    local fac = c and c.faction
    if not fac then
        for g, o in pairs(ns.db.chars) do
            if o.faction and ns.ServerID(g) == id then fac = o.faction; break end
        end
    end
    return id .. "-" .. (fac or UnitFactionGroup("player") or "")
end

-- Learn Naowh's key of each server: live for this one, else from its Ledger.
local function LearnKeys()
    local nf, acc = Naowh(), Account()
    local byNK = {}
    for guid, d in pairs(acc and type(acc.marketLedger) == "table" and acc.marketLedger or {}) do
        local sid = type(d) == "table" and type(d.realm) == "string" and d.realm ~= "" and SidOfGuid(guid)
        if sid then
            local s = Srv(sid)
            local nk = d.realm .. "-" .. sid:match("%-(.*)$")
            byNK[nk] = sid
            s.nk = s.nk or nk
        end
    end
    local realm = nf and nf.RealmName and nf.RealmName()
    if realm and realm ~= "" and HomeSid() ~= "?" then
        Srv(HomeSid()).nk = realm .. "-" .. (UnitFactionGroup("player") or "")
    end
    for sid, s in pairs(db().servers or {}) do if s.nk then byNK[s.nk] = sid end end
    return byNK, acc
end

-- Syndicator's characters -> server: by their name in Naowh's list of alts,
-- else by ruleset and faction of a server already known that way.
local function SyndicatorServers(syn, keys)
    local byNK, acc = LearnKeys()
    local alts = acc and type(acc.alts) == "table" and acc.alts or {}
    local cur = syn.GetCurrentCharacter and syn.GetCurrentCharacter()
    local out, open, byRule = {}, {}, {}
    local function Take(key, d, sid)
        out[key] = sid
        if d.realm and d.realm ~= "" then
            Srv(sid).rule = d.realm
            byRule[d.realm .. "-" .. (d.faction or "")] = sid
        end
    end
    for _, key in ipairs(keys) do
        local c = syn.GetByCharacterFullName(key)
        local d = type(c) == "table" and c.details
        if d then
            local hit, n = nil, 0
            if key == cur then hit, n = HomeSid(), 1
            else
                for nk, names in pairs(alts) do
                    if byNK[nk] and type(names) == "table" and d.character and names[d.character]
                        and (not d.faction or nk:sub(-#d.faction) == d.faction) then
                        hit, n = byNK[nk], n + 1
                    end
                end
            end
            if n == 1 then Take(key, d, hit) else open[key] = d end
        end
    end
    for sid, s in pairs(db().servers or {}) do
        local rf = s.rule and (s.rule .. "-" .. sid:match("%-(.*)$"))
        -- a real server ("6945-Horde") before a ruleset placeholder ("PvE-Horde")
        if rf and (not byRule[rf] or not byRule[rf]:find("^%d")) then byRule[rf] = sid end
    end
    for key, d in pairs(open) do
        local rf = (d.realm or "") .. "-" .. (d.faction or "")
        out[key] = byRule[rf] or rf      -- never seen in game with this version: a server of its own
        if not byRule[rf] then Srv(rf).rule = d.realm end
    end
    return out
end

local function ServerLabel(sid)
    local s = (db().servers or {})[sid]
    local id, fac = sid:match("^(.-)%-([^%-]*)$")
    return (s and s.rule or s and s.nk and s.nk:match("^(.*)%-") or id or sid) .. " " .. (fac or "")
end

-- Another server's saved data in Naowh: its last scan, and the daily medians.
local function House(store)
    local acc, nk = Account(), Srv().nk
    local all = acc and nk and acc[store]
    return type(all) == "table" and all[nk] or nil
end
local function HistDay(h, d, id)
    local day = h.days and h.days[d]
    if type(day) == "table" then
        local l = h.listed and h.listed[d]
        return day[id], l and l[id]
    end
    if type(day) ~= "string" then return end
    local price, listed = day:match("," .. id .. ":(%d+):?(%d*)")
    return tonumber(price), tonumber(listed)
end
-- price, listed, from the last scan there; without one the newest daily median
local function AwayPrice(id)
    local h = House("ahPrices")
    local p = h and h.prices and h.prices[id]
    if p then return p, h.listed and h.listed[id] end
    h = House("marketHistory")
    if h and h.at then return HistDay(h, math.floor(h.at / DAY), id) end
end

-- When the prices shown were read (server time), nil without any.
local function ScanTime()
    if AtHome() then
        local nf = Naowh()
        return nf and nf.AuctionScanTime and nf.AuctionScanTime()
    end
    local h = House("ahPrices")
    if h and h.time then return h.time end
    h = House("marketHistory")
    return h and h.at
end

-------------------------------------------------------------------------------
-- Prices
-------------------------------------------------------------------------------
local function Market(id)
    if not AtHome() then
        local p = AwayPrice(id)
        return p and p > 0 and p or nil
    end
    local nf = Naowh()
    local p = nf and nf.AuctionPrice and nf.AuctionPrice(id)
    if p and p > 0 then return p end
end
local function AfterCut(p) return p and math.floor(p * (1 - AH_CUT)) end
local function Listed(id)
    if not AtHome() then return (select(2, AwayPrice(id))) end
    local nf = Naowh()
    return nf and nf.AuctionListed and nf.AuctionListed(id)
end
-- Naowh keeps HISTORY_DAYS days of medians (today included), so a change can
-- look back at most HISTORY_DAYS - 1 days.
local function MaxChangeDays()
    local nf = Naowh()
    local c = nf and nf.Market and nf.Market.C
    return math.max(1, ((c and c.HISTORY_DAYS) or 14) - 1)
end

local function ChangeDays()
    local d = tonumber(db().changeDays) or 7
    return math.max(1, math.min(d, MaxChangeDays()))
end

local function History()
    local nf = Naowh()
    return nf and nf.Market and nf.Market.History
end

-------------------------------------------------------------------------------
-- Categories (item class/subclass, names as fallback - Classic data often
-- files elixirs or herbs under the generic "Consumable" / "Trade Goods")
-------------------------------------------------------------------------------
local CATS = {
    { key = "all",       name = "All items" },
    { key = "fav",       name = "Favorites" },
    { key = "elixir",    name = "Elixirs" },
    { key = "potion",    name = "Potions" },
    { key = "flask",     name = "Flasks" },
    { key = "food",      name = "Food & Drink" },
    { key = "scroll",    name = "Scrolls" },
    { key = "consum",    name = "Other consumables" },
    { key = "herb",      name = "Herbs" },
    { key = "ore",       name = "Ores" },
    { key = "bar",       name = "Bars" },
    { key = "stone",     name = "Stone & Gems" },
    { key = "cloth",     name = "Cloth" },
    { key = "leather",   name = "Leather" },
    { key = "elemental", name = "Elemental" },
    { key = "enchant",   name = "Enchanting" },
    { key = "cooking",   name = "Meat & Fish" },
    { key = "parts",     name = "Engineering parts" },
    { key = "trade",     name = "Other trade goods" },
    { key = "recipe",    name = "Recipes" },
    { key = "gear",      name = "Gear" },
    { key = "other",     name = "Other" },
}
P.CATS = CATS

local HERBS = {}
for _, n in ipairs({ "Peacebloom", "Silverleaf", "Earthroot", "Mageroyal", "Briarthorn", "Swiftthistle",
    "Stranglekelp", "Bruiseweed", "Wild Steelbloom", "Grave Moss", "Kingsblood", "Liferoot", "Fadeleaf",
    "Goldthorn", "Khadgar's Whisker", "Wintersbite", "Firebloom", "Purple Lotus", "Arthas' Tears", "Sungrass",
    "Blindweed", "Ghost Mushroom", "Gromsblood", "Golden Sansam", "Dreamfoil", "Mountain Silversage",
    "Plaguebloom", "Icecap", "Black Lotus", "Wildvine", "Bloodthistle" }) do HERBS[n] = true end

local catCache = {}
local function Categorize(id)
    local c = catCache[id]
    if c then return c end
    local _, itemType, subType, _, _, classID = C_Item.GetItemInfoInstant(id)
    local name = C_Item.GetItemNameByID(id)
    if not classID then return "other" end
    if not name then return "other", true end     -- not cached yet: don't remember
    subType = subType or ""
    if classID == 0 then
        if subType == "Elixir" or name:find("Elixir") then c = "elixir"
        elseif subType == "Potion" or name:find("Potion") then c = "potion"
        elseif subType == "Flask" or name:find("^Flask") then c = "flask"
        elseif subType == "Food & Drink" then c = "food"
        elseif subType == "Scroll" or name:find("^Scroll of") then c = "scroll"
        else c = "consum" end
    elseif classID == 7 then
        if subType == "Herb" or HERBS[name] then c = "herb"
        elseif name:find(" Ore$") then c = "ore"
        elseif name:find(" Bar$") then c = "bar"
        elseif subType == "Metal & Stone" or name:find("Stone$") then c = "stone"
        elseif subType == "Cloth" or name:find("Cloth$") or name:find("^Bolt of") then c = "cloth"
        elseif subType == "Leather" or name:find("Leather$") or name:find("Hide$") or name:find("Scale$") then c = "leather"
        elseif subType == "Elemental" or name:find("^Essence of") or name:find("^Elemental") or name:find("^Heart of")
            or name:find("^Core of") or name:find("^Globe of") or name:find("^Breath of") or name:find("^Living Essence") then c = "elemental"
        elseif subType == "Enchanting" or name:find("Dust$") or name:find("Essence$") or name:find("Shard$") then c = "enchant"
        elseif subType == "Meat" or subType == "Cooking" or name:find("Meat$") or name:find("Fish") or name:find("Flank$") then c = "cooking"
        elseif subType == "Parts" or subType == "Explosives" or subType == "Devices" then c = "parts"
        else c = "trade" end
    elseif classID == 3 then c = "stone"
    elseif classID == 9 then c = "recipe"
    elseif classID == 2 or classID == 4 then c = "gear"
    else c = "other" end
    catCache[id] = c
    return c
end

-------------------------------------------------------------------------------
-- Stock: every character's bags and bank (Syndicator or EllesmereUI), at most once a second
-------------------------------------------------------------------------------
local inv, invT, invFull
local function AddCount(t, id, guid, field, n)
    local e = t[id]
    if not e then e = { n = 0, per = {} }; t[id] = e end
    e.n = e.n + n
    local pc = e.per[guid]
    if not pc then pc = { bags = 0, bank = 0, mail = 0 }; e.per[guid] = pc end
    pc[field] = pc[field] + n
end

-- Naowh QoL's Alt Item Counts, only when it has counted bags (the option is on).
local function NaowhAlts()
    local nf = ns.Naowh()
    local acc = nf and nf.AccountSettings and nf.AccountSettings()
    local alts = acc and acc.alts
    if type(alts) ~= "table" then return nil end
    for _, list in pairs(alts) do
        if type(list) == "table" then
            for _, c in pairs(list) do
                if type(c) == "table" and type(c.bags) == "table" then return alts end
            end
        end
    end
end

-- sid: only this server's characters (nil = all). The third result counts the
-- characters of every server.
local function BuildInventory(excluded, withMail, sid)
    local invFull
    local perServer, away = {}, {}
    local function Mine(at, key)
        perServer[at] = (perServer[at] or 0) + 1
        if not sid or at == sid then return true end
        away[key] = true          -- a character of another server
        return false
    end
    local items, chars = {}, {}
    local euiDB = _G.EllesmereUIBagsInventoryDB
    local syn = _G.Syndicator and _G.Syndicator.API
    local synChars = syn and syn.GetAllCharacters and syn.IsReady and syn.IsReady() and syn.GetAllCharacters()
    if synChars and #synChars > 0 then
        -- Syndicator (comes with Baganator): Characters["Name-Realm"].bags/bank
        -- = { [bag] = { [slot] = { itemID, itemCount, ... } } }
        local at = SyndicatorServers(syn, synChars)
        for _, key in ipairs(synChars) do
            local c = syn.GetByCharacterFullName(key)
            local d = type(c) == "table" and c.details
            if d and Mine(at[key], key) then
                chars[key] = { name = d.character or key:match("^[^-]+"), full = key, class = d.className,
                    money = tonumber(c.money) }
                if not excluded[key] then
                    for _, field in ipairs({ "bags", "bank" }) do
                        local list = c[field]
                        if type(list) == "table" then
                            for _, bag in pairs(list) do
                                if type(bag) == "table" then
                                    for _, it in pairs(bag) do
                                        if type(it) == "table" and it.itemID then
                                            AddCount(items, it.itemID, key, field, it.itemCount or 1)
                                        end
                                    end
                                end
                            end
                        end
                    end
                    -- the mailbox (Syndicator: mail = items, flat or nested)
                    if withMail and type(c.mail) == "table" then
                        local function Walk(t, depth)
                            for _, it in pairs(t) do
                                if type(it) == "table" then
                                    if it.itemID then
                                        AddCount(items, it.itemID, key, "mail", it.itemCount or 1)
                                    elseif depth < 3 then
                                        Walk(it, depth + 1)
                                    end
                                end
                            end
                        end
                        Walk(c.mail, 0)
                    end
                    -- WoW Forever keeps the character bank in tabs: bankTabs[tab].slots
                    -- (the old "bank" bags stay empty there)
                    if type(c.bankTabs) == "table" then
                        for _, tab in pairs(c.bankTabs) do
                            if type(tab) == "table" and type(tab.slots) == "table" then
                                for _, it in pairs(tab.slots) do
                                    if type(it) == "table" and it.itemID then
                                        AddCount(items, it.itemID, key, "bank", it.itemCount or 1)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        invFull = true
    elseif type(euiDB) == "table" and type(euiDB.chars) == "table" then
        for guid, c in pairs(euiDB.chars) do
            if type(c) == "table" and type(guid) == "string" and guid:find("^Player%-") and Mine(SidOfGuid(guid), guid) then
                chars[guid] = { name = c.name and (c.name:match("^(%S+)") or c.name), full = c.name, class = c.class,
                    bankT = c.bankTime, money = tonumber(c.money) }
                if not excluded[guid] then
                    for _, field in ipairs({ "bags", "bank" }) do
                        local list = c[field]
                        if type(list) == "table" then
                            for _, t in pairs(list) do
                                if type(t) == "table" and type(t.items) == "table" then
                                    for slot, str in pairs(t.items) do
                                        local id = type(str) == "string" and tonumber(str:match("item:(%d+)"))
                                        if id then
                                            AddCount(items, id, guid, field, (type(t.counts) == "table" and t.counts[slot]) or 1)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        invFull = true
    elseif NaowhAlts() then
        -- Naowh QoL's Alt Item Counts: alts[realm-faction][name] = { class, money,
        -- bags = { [id] = n }, bank = { ... }, mail = { ... } } - bank and mail as
        -- last seen there
        local nf = ns.Naowh()
        local mine = nf.AltName and nf.AltName()
        local here = nf.AltRealm and nf.AltRealm()
        local byNK = LearnKeys()
        for realm, list in pairs(NaowhAlts()) do
            if type(list) == "table" then
                local at = byNK[realm]
                if not at then at = realm; Srv(at).nk = realm end
                for name, c in pairs(list) do
                    if type(c) == "table" and Mine(at, "naowh:" .. realm .. ":" .. name) then
                        local key = "naowh:" .. realm .. ":" .. name
                        chars[key] = { name = name, full = name, class = c.class, money = tonumber(c.money),
                            me = (list == here and name == mine) or nil }
                        if not excluded[key] then
                            for _, field in ipairs(withMail and { "bags", "bank", "mail" } or { "bags", "bank" }) do
                                if type(c[field]) == "table" then
                                    for id, n in pairs(c[field]) do
                                        if type(id) == "number" and type(n) == "number" then AddCount(items, id, key, field, n) end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        invFull = true
    else
        -- no Syndicator, EllesmereUI Bags or Naowh Alt Item Counts: only what this character carries
        invFull = false
        local guid = UnitGUID("player") or "me"
        Mine(HomeSid(), guid)
        chars[guid] = { name = UnitName("player"), class = select(2, UnitClass("player")) }
        local GetSlots, GetInfo = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo
        for bag = 0, NUM_BAG_SLOTS or 4 do
            for slot = 1, GetSlots(bag) do
                local info = GetInfo(bag, slot)
                if info then AddCount(items, info.itemID, guid, "bags", info.stackCount or 1) end
            end
        end
    end
    return { items = items, chars = chars, servers = perServer, away = away }, invFull
end

local function Inventory()
    local now = GetTime()
    if inv and invT and now - invT < 1 then return inv, invFull end
    inv, invFull = BuildInventory(db().exclude, db().countMail, View())
    invT = now
    return inv, invFull
end

-- "Nilah Destroza" (first name and surname, no realm)
local function CharDisplay(c)
    local full = c.full and c.full:match("^[^-]+") or nil
    local name = c.name or full or "?"
    return (full and full:find(name, 1, true)) and full or name
end
local function ClassColored(c, text)
    local col = c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[tostring(c.class):upper()]
    return col and ("|c" .. (col.colorStr or "ffffffff") .. text .. "|r") or text
end

-- For other tabs (Raid Prep): how many of an item all your characters on
-- this server and faction hold (bags, bank and mailbox). nil = no Syndicator / EllesmereUI / Naowh data.
local accInv, accFull, accT
function ns.AccountCount(id)
    local now = GetTime()
    if not (accInv and accT and now - accT < 2) then
        accInv, accFull = BuildInventory({}, true, HomeSid() ~= "?" and HomeSid() or nil)
        accT = now
    end
    if not accFull then return nil end
    local e = accInv.items[id]
    return e and e.n or 0
end

-- A character of another server (nothing can be mailed to or fetched from it)?
function ns.AccountAway(key)
    ns.AccountCount(6948)
    return accInv.away[key] or false
end

-- Who holds it: { { name = coloured name, n, bags, bank, mail }, ... } most first.
-- nil = no Syndicator / EllesmereUI / Naowh data.
function ns.AccountPer(id)
    if ns.AccountCount(id) == nil then return nil end
    local e, out = accInv.items[id], {}
    if not e then return out end
    for key, pc in pairs(e.per) do
        local n = pc.bags + pc.bank + pc.mail
        if n > 0 then
            local c = accInv.chars[key] or {}
            out[#out + 1] = { key = key, name = ClassColored(c, CharDisplay(c)), n = n, bags = pc.bags, bank = pc.bank, mail = pc.mail }
        end
    end
    table.sort(out, function(a, b) return a.n > b.n end)
    return out
end

-- Naowh's Alt Item Counts lists the characters in every item tooltip.
local function NaowhCountsOn()
    local nf = ns.Naowh()
    local S = nf and nf.QoLSettings
    if not (S and S.Get) then return false end
    local ok, on = pcall(function() return S.Get("enabled") and S.Get("altCounts") end)
    return ok and on and true or false
end

-- Another addon already lists the item on your characters in this tooltip
-- (Baganator/Syndicator, EllesmereUI's tooltip counts, Naowh's Alt Item
-- Counts)? Then we add nothing. Checked by its setting where we know it, and
-- by looking for one of your character names in the lines already there.
local function OthersShowCounts(tt, per)
    if NaowhCountsOn() then return true end
    local edb = _G.EllesmereUIDB
    if edb and edb.bagTooltipCounts == true and _G.EllesmereUIBagsInventoryDB then return true end
    local names = {}
    for _, c in pairs(accInv.chars or {}) do
        local first = c.name and tostring(c.name):match("^[^%s%-]+")
        if first and #first > 2 then names[#names + 1] = first end
    end
    if #names == 0 then return false end
    local tname = tt.GetName and tt:GetName()
    for i = 2, (tt.NumLines and tt:NumLines() or 0) do
        local left = tname and _G[tname .. "TextLeft" .. i]
        local text = left and left:GetText()
        if text then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            for _, n in ipairs(names) do
                if text:find(n, 1, true) then return true end
            end
        end
    end
    return false
end

-- Tooltip lines: the account total, then one line per character (at most 8).
function ns.AccountTooltip(tt, id, spacer)
    local per = ns.AccountPer(id)
    if not per then return end
    if OthersShowCounts(tt, per) then return end
    if spacer then tt:AddLine(" ") end
    local total = 0
    for _, p in ipairs(per) do total = total + p.n end
    tt:AddDoubleLine("On your characters here", total .. "  |cff888888(bags, banks, mail)|r", 1, 0.82, 0, 1, 1, 1)
    for i = 1, math.min(8, #per) do
        local p = per[i]
        local parts = {}
        if p.bags > 0 then parts[#parts + 1] = "bags " .. p.bags end
        if p.bank > 0 then parts[#parts + 1] = "bank " .. p.bank end
        if p.mail > 0 then parts[#parts + 1] = "mail " .. p.mail end
        tt:AddDoubleLine("  " .. p.name, p.n .. "  |cff888888(" .. table.concat(parts, ", ") .. ")|r", 1, 1, 1, 1, 1, 1)
    end
    if #per > 8 then tt:AddLine(("  +%d more characters"):format(#per - 8), 0.6, 0.6, 0.6) end
end
P.Inventory = Inventory

-------------------------------------------------------------------------------
-- Purchases and sales from Naowh's Ledger. Rebuilt only when the Ledger grew.
-------------------------------------------------------------------------------
local models = {}          -- [server] = { model, sig }
local function LedgerChars()
    local nf = Naowh()
    local acc = nf and nf.AccountSettings and nf.AccountSettings()
    local store = acc and acc.marketLedger
    local out = {}
    if type(store) ~= "table" then return out end
    local sid = View()
    for guid, data in pairs(store) do
        if type(data) == "table" and type(data.at) == "table" and SidOfGuid(guid) == sid then out[#out + 1] = data end
    end
    return out
end

local function BuildModel()
    local chars = LedgerChars()
    local sig = #chars
    for _, d in ipairs(chars) do sig = sig * 31 + #d.at + (d.at[#d.at] or 0) % 100000 end
    local cached = models[View()]
    if cached and cached.sig == sig then return cached.model end
    local ev = {}
    for _, d in ipairs(chars) do
        local at, kind, item, qty, amount = d.at, d.kind, d.item, d.qty, d.amount
        for i = 1, #at do
            local k = kind[i]
            if (k == "auction" or k == "vendor") and type(item[i]) == "number" and item[i] > 0
                and (qty[i] or 0) > 0 and amount[i] and amount[i] ~= 0 then
                ev[#ev + 1] = { at[i], item[i], qty[i], amount[i], k }
            end
        end
    end
    table.sort(ev, function(a, b) return a[1] < b[1] end)
    local items, sales = {}, {}
    for _, e in ipairs(ev) do
        local t, id, q, amount = e[1], e[2], e[3], e[4]
        local m = items[id]
        if not m then
            m = { pool = 0, cost = 0, buyQty = 0, buyCost = 0, buys = 0 }
            items[id] = m
        end
        if amount < 0 then
            if m.pool <= 0 then m.pool, m.cost, m.since = 0, 0, t end
            m.pool, m.cost = m.pool + q, m.cost - amount
            m.buyQty, m.buyCost, m.buys = m.buyQty + q, m.buyCost - amount, m.buys + 1
            m.lastBuy, m.lastBuyUnit = t, -amount / q
            m.firstBuy = m.firstBuy or t
        else
            local covered = math.min(q, math.max(0, m.pool))
            local costOut = covered > 0 and m.cost / m.pool * covered or 0
            local proceedsCov = amount * covered / q
            if covered > 0 then
                m.pool, m.cost = m.pool - covered, m.cost - costOut
                if m.pool <= 0 then m.pool, m.cost = 0, 0 end
            end
            sales[#sales + 1] = { t = t, id = id, qty = q, proceeds = amount, covered = covered,
                profit = covered > 0 and (proceedsCov - costOut) or nil, kind = e[5] }
        end
    end
    local model = { items = items, sales = sales, any = #chars > 0 }
    models[View()] = { model = model, sig = sig }
    return model
end
P.BuildModel = BuildModel

-------------------------------------------------------------------------------
-- Rows: one per item you own (plus, for the Rebuy view, items you bought
-- before and don't own any more)
-------------------------------------------------------------------------------
local all = {}          -- every row, unfiltered (for cards and counts)
local byID = {}

local function Sellable(id)
    local _, _, quality, _, _, _, _, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(id)
    -- soulbound on pickup, quest, account- and warband-bound: never sellable on the AH
    if bindType == 1 or bindType == 4 or (bindType and bindType >= 7) then return false end
    return true, quality
end

-- Consider selling: the AH price is well over the item's own 14-day average
-- (Naowh's daily medians, 5+ days of them), enough are listed for the price
-- to be real, and an item you bought would sell over what it cost you.
-- r.extra = gold over the average for your whole stack, after the 5% cut.
-- Naowh keeps each day as one long string and searches it on every lookup, so
-- an item's 14 days are read once per AH scan (one Series call) and kept here:
-- the series, its average and the day count. Emptied when the scan changes.
local histCache, histStamp, histTmp = {}, nil, {}
local function Hist(id)
    local stamp = View() .. ":" .. tostring(ScanTime())
    if stamp ~= histStamp then wipe(histCache); histStamp = stamp end
    local c = histCache[id]
    if c ~= nil then return c or nil end
    local series
    if AtHome() then
        local h = History()
        series = h and h.Series and h.Series(id, histTmp)
    else
        local h = House("marketHistory")
        if h and h.at then
            series = wipe(histTmp)
            local today = math.floor(h.at / DAY)
            for i = 1, SPARK_DAYS do series[i] = HistDay(h, today - SPARK_DAYS + i, id) or false end
        end
    end
    if series then
        c = {}
        local sum, n = 0, 0
        for i = 1, #series do
            local v = series[i]
            c[i] = v
            if v then sum, n = sum + v, n + 1 end
        end
        c.days = n
        c.avg = n > 0 and sum / n or nil
    end
    histCache[id] = c or false
    return c
end

-- % change over `days`, as Naowh's History.Change: today's price against the
-- first day found from `days` back towards today.
local function HistChange(id, days)
    local c = Hist(id)
    local last = c and #c
    local now = last and last > 0 and c[last]
    if not now then return end
    for back = days, 1, -1 do
        local past = c[last - back]
        if past and past > 0 then return (now - past) / past * 100 end
    end
end

local SELL_MIN_DAYS, SELL_MIN_LISTED = 5, 3
local function SellSignal(r, o)
    local c = Hist(r.id)
    local avg = c and c.avg
    if not (avg and avg > 0 and c.days >= SELL_MIN_DAYS) then return end
    if r.listed and r.listed < SELL_MIN_LISTED then return end
    local above = (r.price - avg) / avg * 100
    if above < (o.sellPct or 15) then return end
    if r.avg and not (r.net and r.net > r.avg) then return end
    r.sell, r.above, r.avg14 = true, above, avg
    r.extra = (r.price - avg) * r.held * 0.95
    local last, prev
    for i = #c, 1, -1 do
        if c[i] then
            if not last then last = c[i] else prev = c[i]; break end
        end
    end
    if last and prev then r.trend = last > prev and "rising" or last < prev and "turning" or nil end
end

local function DaysHeld(r)
    if not r.since then return 0 end
    return (time() - r.since) / DAY
end

local function Compute()
    local stock, full = Inventory()
    local m = BuildModel()
    local o = db()
    wipe(all)
    wipe(byID)
    local now = time()
    local seen = Srv().firstSeen
    local function Row(id, e)
        local ok, quality = Sellable(id)
        if not ok then return end
        local cat = Categorize(id)
        if cat == "gear" and not o.showGear then return end
        local ignored = o.ignore[id] and true or nil
        if ignored and not o.showIgnored then return end
        if quality == 0 and not o.showJunk then return end
        local price = Market(id)
        local net = AfterCut(price)
        local mi = m.items[id]
        local held = e and e.n or 0
        local r = { id = id, held = held, per = e and e.per, price = price, net = net, quality = quality,
            listed = Listed(id), m = mi, ignored = ignored }
        r.value = net and net * held or nil
        if mi and mi.pool > 0 and held > 0 then
            r.costed = math.min(mi.pool, held)
            r.avg = mi.cost / mi.pool
            r.basis = r.avg * r.costed
            if net then
                r.gain = net * r.costed - r.basis
                r.pct = r.basis > 0 and r.gain / r.basis * 100 or nil
            end
        end
        if mi and mi.buyQty > 0 then
            r.lifeAvg = mi.buyCost / mi.buyQty
            if price and (r.listed == nil or r.listed > 0) then
                r.rebuy = price <= r.lifeAvg * (1 - (o.rebuyPct or 0) / 100)
            end
        end
        -- holding since: first seen in stock, or the purchase that started the current pool
        if held > 0 then
            local since = seen[id]
            if mi and mi.since and mi.pool > 0 and (not since or mi.since < since) then since = mi.since end
            if not since then since = now end
            if full then seen[id] = since end
            r.since = since
        end
        if net == nil and held > 0 and not o.showNoPrice then return end
        if held > 0 and not r.basis and not o.showNoBasis then r.hiddenNoBasis = true end
        r.cat = cat
        r.d7 = HistChange(id, ChangeDays())
        if held > 0 and price then SellSignal(r, o) end
        all[#all + 1] = r
        byID[id] = r
        return r
    end
    for id, e in pairs(stock.items) do Row(id, e) end
    for id, mi in pairs(m.items) do
        if not byID[id] and mi.buyQty > 0 and not (stock.items[id]) then
            local r = Row(id, nil)
            if r then r.gone = true end
        end
    end
    -- forget "holding since" for items no longer in stock (only with the full picture)
    if full then
        for id in pairs(seen) do if not stock.items[id] then seen[id] = nil end end
    end
    return all
end

-- Gold on the counted characters (liquid gold): the saved amount of each
-- (Syndicator / EllesmereUI Bags), the live amount of the one you are on.
-- WoW Forever: characters have a surname and Syndicator keys them by the
-- ruleset ("Name Surname-Ruleset"), not by "Name-Realm" - ask Syndicator first.
local function IsMe(key, c)
    if key == UnitGUID("player") or c.me then return true end
    local syn = _G.Syndicator and _G.Syndicator.API
    local cur = syn and syn.GetCurrentCharacter and syn.GetCurrentCharacter()
    if cur then return key == cur end
    local name, realm = UnitName("player"), GetNormalizedRealmName and GetNormalizedRealmName()
    return key == (name .. "-" .. (realm or "")) or (c.full and c.full == name .. "-" .. (realm or ""))
end

-- For Raid Prep's mini view: your characters, sorted by name.
-- { { key, label = "First Last", colored, first = first name, me = true/nil }, ... }
-- nil = no account data. Also which source it comes from (syndicator / other).
function ns.AccountChars()
    if ns.AccountCount(6948) == nil then return nil end
    local out = {}
    for key, c in pairs(accInv.chars or {}) do
        if c.name then
            local label = CharDisplay(c)
            out[#out + 1] = { key = key, label = label, colored = ClassColored(c, label),
                first = tostring(c.name):match("^[^%s%-]+"), me = IsMe(key, c) or nil }
        end
    end
    table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
    return out
end
function ns.AccountFromSyndicator()
    local syn = _G.Syndicator and _G.Syndicator.API
    local list = syn and syn.GetAllCharacters and syn.IsReady and syn.IsReady() and syn.GetAllCharacters()
    return list and #list > 0 and true or false
end
function P.Gold()
    if not db().liquidGold then return 0 end
    local stock = Inventory()
    local excluded, total, me = db().exclude, 0, false
    for key, c in pairs(stock.chars or {}) do
        if not excluded[key] then
            if IsMe(key, c) then me = true; total = total + (GetMoney() or 0)
            else total = total + (c.money or 0) end
        end
    end
    if not me and AtHome() then total = total + (GetMoney() or 0) end
    return total
end

local function Totals()
    local value, basis, gain = P.Gold(), 0, 0
    for _, r in ipairs(all) do
        if r.held > 0 and not r.ignored then
            value = value + (r.value or 0)
            if r.basis and r.gain then basis = basis + r.basis; gain = gain + r.gain end
        end
    end
    return value, basis, gain
end
P.Totals = Totals

-- The session's start value is taken the first time the stock is worked out
-- this session (opening the tab or a new AH scan) - not at login, where going
-- through every character's stock and the whole Ledger caused a lag spike.
-- Only the server you are on has a session.
local function Session() return AtHome() and Srv().session or nil end
local function FillSession()
    local sess = Session()
    if not (sess and sess.pending) then return end
    sess.pending = nil
    sess.v = Totals()
    sess.g = P.Gold()
end

-------------------------------------------------------------------------------
-- Snapshot (each new AH scan): total value for the history, favorite alarm
-------------------------------------------------------------------------------
local function Alert(text)
    print(TAG .. text)
    if db().alarmSound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master") end
end

local function ItemName(id) return C_Item.GetItemNameByID(id) or ("item " .. id) end
local function ItemLink(id)
    local _, link = C_Item.GetItemInfo(id)
    return link or ItemName(id)
end

function P.Snapshot(force)
    local nf = Naowh()
    local scan = nf and nf.AuctionScanTime and nf.AuctionScanTime()
    if HomeSid() == "?" then return end
    local o, srv = db(), Srv(HomeSid())
    if not scan or (scan == srv.lastScan and not force) then return end
    local fresh = scan ~= srv.lastScan
    srv.lastScan = scan
    -- always the server you are on, also while another one is shown
    local shown = viewSid
    if shown then viewSid, invT = nil, nil end
    Compute()
    FillSession()
    local value, basis = Totals()
    if fresh then
        local s = srv.snaps
        if not (s[#s] and s[#s].t == scan) then s[#s + 1] = { t = scan, v = value, c = basis, g = P.Gold() } end
        while #s > SNAPS_MAX do table.remove(s, 1) end
        -- favorite alarm
        for id in pairs(o.fav) do
            local p = Market(id)
            local last = srv.lastPrice[id]
            if p and last and last > 0 and o.chatAlarm then
                local ch = (p - last) / last * 100
                if math.abs(ch) >= (o.alarmPct or 10) then
                    Alert(("%s %s %.0f%% since the last scan: %s -> %s."):format(ItemLink(id),
                        ch > 0 and "|cff50e050rose|r" or "|cffff6060fell|r", math.abs(ch), ns.Money(last), ns.Money(p)))
                end
            end
            srv.lastPrice[id] = p or srv.lastPrice[id]
        end
    end
    if shown then viewSid, invT = shown, nil end
    if P.Refresh then P.Refresh() end
end

-------------------------------------------------------------------------------
-- UI
-------------------------------------------------------------------------------
local page, list, rows, status, emptyText, heads, cards, search, viewSeg
local widgets = {}
local display = {}
local offset = 0
local searchText = ""
local searchWords = {}
local searchHay = {}       -- [itemID] = prepared "name category" text for the smart search
local CAT_NAME
local function SearchHay(r)
    local h = searchHay[r.id]
    if h then return h end
    local n = C_Item.GetItemNameByID(r.id)
    if not n then return nil end
    if not CAT_NAME then
        CAT_NAME = {}
        for _, c in ipairs(P.CATS or {}) do CAT_NAME[c.key] = c.name end
    end
    h = W.SearchPrep(n .. " " .. (CAT_NAME[r.cat] or ""))
    searchHay[r.id] = h
    return h
end

local COLS = {
    { key = "fav",   head = "",            w = 18,  align = "CENTER" },
    { key = "item",  head = "Item",        w = 250, align = "LEFT",  sort = "item" },
    { key = "held",  head = "Qty",         w = 50,  align = "RIGHT", sort = "held" },
    { key = "avg",   head = "Avg cost",    w = 90,  align = "RIGHT", sort = "avg" },
    { key = "net",   head = "Now",         w = 90,  align = "RIGHT", sort = "net" },
    { key = "value", head = "Value",       w = 100, align = "RIGHT", sort = "value" },
    { key = "gain",  head = "Gain",        w = 110, align = "LEFT",  sort = "gain" },
    { key = "pct",   head = "%",           w = 60,  align = "RIGHT", sort = "pct" },
    { key = "trend", head = "14 days",     w = 92,  align = "LEFT" },
    { key = "d7",    head = "7d",          w = 56,  align = "RIGHT", sort = "d7" },
    { key = "since", head = "Held",        w = 60,  align = "RIGHT", sort = "since" },
}
local COL_TIPS = {
    item = "Click: sort by name.",
    held = "How many you own on all counted characters (bags and bank, as Baganator/Syndicator, EllesmereUI Bags or Naowh's Alt Item Counts last saw them).",
    avg = "What you paid per item on average (Naowh Ledger: AH and vendor purchases). Moving average: sales take out at the average.",
    net = "Naowh market price minus the 5% AH cut - what one sells for now.",
    value = "Qty x Now.",
    gain = "Gain or loss on the items you bought: (Now - Avg cost) x bought items you still own.",
    pct = "Gain in percent of what you paid.",
    trend = "Naowh's daily median price, last 14 days.",
    d7 = "Price change over the last 7 days (Naowh). Set the days under Signals > Price change over.",
    since = "How long the item has been in your stock.",
}

local function Pct(v)
    if not v then return "|cff777777-|r" end
    local col = v > 0.5 and ns.GREEN or v < -0.5 and ns.RED or "bbbbbb"
    return ("|cff%s%s%.0f%%|r"):format(col, v > 0 and "+" or "", v)
end
local function Gain(v)
    if not v then return "|cff777777-|r" end
    if v >= 0 then return ns.MoneyTone(v, "gain") end
    return ns.MoneyTone(-v, "cost")
end
local function Days(d)
    if d < 1 then return "<1d" end
    return math.floor(d) .. "d"
end

-- ^ still rising (today over the day before), v turning (back down from a high)
local function TrendMark(r)
    if r.trend == "rising" then return "|cff40ff40^|r " end
    if r.trend == "turning" then return "|cffff9933v|r " end
    return ""
end

local function InView(r, noSearch)
    local o = db()
    local v = o.view
    if v == "rebuy" then
        if not r.rebuy then return false end
    else
        if r.gone then return false end
        if r.hiddenNoBasis and v ~= "sell" then return false end
        if v == "gainers" and not (r.gain and r.gain > 0) then return false end
        if v == "losers" and not (r.gain and r.gain < 0) then return false end
        if v == "sell" and not (r.sell and not r.ignored) then return false end
    end
    if o.cat == "fav" then
        if not o.fav[r.id] then return false end
    elseif o.cat ~= "all" and r.cat ~= o.cat then
        return false
    end
    if searchText ~= "" and not noSearch then
        local hay = SearchHay(r)
        if not (hay and W.SearchMatch(searchWords, hay)) then return false end
    end
    return true
end

-- Search by character: a search that matches a character's name (or its start)
-- also lists everything on that character, with that character's amount and value.
local charLabel            -- names of the matching characters, for the status line
local pickChar             -- character picked in the dropdown left of the search (key), nil = all
local pickBtn

local function CharMatches()
    charLabel = nil
    if searchText == "" then return nil end
    local stock = Inventory()
    local set, names = {}, {}
    for guid, c in pairs(stock.chars or {}) do
        -- Forever has first names and surnames ("Nilah Destroza"): both count, in
        -- any order and by their start - "destroza" finds every Destroza,
        -- "nil des" just Nilah. The realm after "-" is left out.
        local full = c.full and c.full:match("^[^-]+") or nil
        local name = c.name or full
        if name then
            local hay = W.SearchPrep((name .. " " .. (full or "")):gsub("[-_]", " "))
            if W.SearchMatch(searchWords, hay) then
                set[guid] = true
                names[#names + 1] = CharDisplay(c)
            end
        end
    end
    if #names == 0 then return nil end
    table.sort(names)
    charLabel = table.concat(names, ", ")
    return set
end

local function CharView(r, set)
    if not r.per then return nil end
    local n = 0
    for guid, pc in pairs(r.per) do
        if set[guid] then n = n + (pc.bags or 0) + (pc.bank or 0) + (pc.mail or 0) end
    end
    if n <= 0 then return nil end
    if n == r.held then return r end
    local share = (r.held and r.held > 0) and (n / r.held) or 0
    return setmetatable({
        held = n,
        value = r.value and r.value * share,
        gain = r.gain and r.gain * share,
        charOnly = true,
    }, { __index = r })
end

local SORTERS = {
    item = function(r) return C_Item.GetItemNameByID(r.id) or "" end,
    held = function(r) return r.held end,
    avg = function(r) return r.avg or r.lifeAvg end,
    net = function(r) return r.net end,
    value = function(r) return r.value end,
    gain = function(r) return r.gain end,
    pct = function(r) return r.pct end,
    d7 = function(r) return r.d7 end,
    since = function(r) return r.since and -r.since end,
    extra = function(r) return r.extra end,
}

local function Rows()
    local o0 = db()
    if o0.view == "slow" then o0.view = "sell" end   -- Slow movers became Consider selling (v1.38.0)
    o0.slowDays = nil
    wipe(display)
    if pickChar then
        -- one character picked: everything on it, the search filters by item name
        local c = (Inventory().chars or {})[pickChar]
        if not c then pickChar = nil end
    end
    if pickChar then
        charLabel = nil
        local set = { [pickChar] = true }
        for _, r in ipairs(all) do
            if InView(r) then
                local v = CharView(r, set)
                if v then display[#display + 1] = v end
            end
        end
    end
    local chars = not pickChar and CharMatches() or nil
    for _, r in ipairs(pickChar and {} or all) do
        if InView(r) then
            display[#display + 1] = r
        elseif chars and InView(r, true) then
            local v = CharView(r, chars)
            if v then display[#display + 1] = v end
        end
    end
    local o = db()
    local key = SORTERS[o.sortKey] and o.sortKey or "gain"
    local get, desc = SORTERS[key], o.sortDesc
    table.sort(display, function(a, b)
        local fa, fb = o.fav[a.id] and 1 or 0, o.fav[b.id] and 1 or 0
        if o.favFirst and fa ~= fb then return fa > fb end
        local x, y = get(a), get(b)
        if x == nil and y == nil then return a.id < b.id end
        if x == nil then return false end
        if y == nil then return true end
        if x == y then return a.id < b.id end
        if desc then return x > y end
        return x < y
    end)
    return display
end

-- 14-day bars: the same per-scan series as the price signals (Hist).
local function SparkSeries(id)
    return Hist(id)
end

local PaintSparkSeries
local function PaintSpark(sp, id)
    return PaintSparkSeries(sp, SparkSeries(id))
end
function PaintSparkSeries(sp, series)
    local lo, hi
    if series then
        for i = 1, SPARK_DAYS do
            local v = series[i]
            if v then lo = math.min(lo or v, v); hi = math.max(hi or v, v) end
        end
    end
    local r, g, b = W.Accent()
    for i, bar in ipairs(sp.bars) do
        local v = series and series[i]
        if v and hi then
            local hgt = hi > lo and (2 + 16 * (v - lo) / (hi - lo)) or 9
            bar:SetHeight(hgt)
            bar:SetColorTexture(r, g, b, i == SPARK_DAYS and 1 or 0.55)
            bar:Show()
        else
            bar:Hide()
        end
    end
end

local function ScanBadge(away)
    local age
    if away then age = ScanTime(); age = age and GetServerTime() - age else age = ns.ScanAge() end
    if not age and away then return "|cffff5050No prices saved for this server yet - scan its auction house with Naowh.|r" end
    if not age then return "|cffff5050No AH scan yet - scan the auction house with Naowh.|r" end
    local warn = (ns.db.scanWarnHours or 24) * 3600
    local h = age / 3600
    local txt = h < 1 and (math.max(1, math.floor(age / 60)) .. " min") or (math.floor(h) .. " h")
    local col, rgb
    if age > warn then col, rgb = "ff5050", "255:80:80"
    elseif age >= 3600 then col, rgb = "ffd200", "255:210:0"
    else col, rgb = "40ff40", "64:255:64" end
    return ("|TInterface\\Buttons\\WHITE8X8:8:8:0:0:8:8:0:8:0:8:%s|t |cff%sAH scan %s old|r"):format(rgb, col, txt)
end
ns.ScanBadge = ScanBadge

-- "Top" lists for the cards
local function Top(filter, key, desc, n)
    local out = {}
    for _, r in ipairs(all) do if filter(r) then out[#out + 1] = r end end
    table.sort(out, function(a, b)
        local x, y = a[key] or 0, b[key] or 0
        if desc then return x > y end
        return x < y
    end)
    for i = n + 1, #out do out[i] = nil end
    return out
end

local function SnapAt(when)
    local s = Srv().snaps
    local best
    for i = #s, 1, -1 do
        if s[i].t <= when then best = s[i]; break end
    end
    return best
end

-- The gold row: one line on top of "All items" with the gold of the counted
-- characters - value, change since the session started, change over the
-- "Price change over" days and the last 14 days from the value history.
local goldRow = { isGold = true }
local function GoldInView()
    local o = db()
    if not o.liquidGold or o.cat ~= "all" or o.view ~= "all" then return false end
    return searchText == "" or W.SearchMatch(searchWords, " gold on your characters money") ~= nil
end
local function UpdateGoldRow()
    local o, g = db(), P.Gold()
    goldRow.value = g
    local sess = Session()
    if sess and sess.g == nil then sess.g = g end          -- session from before gold was tracked
    local base = sess and sess.g
    goldRow.gain = base and (g - base) or nil
    goldRow.pct = base and base > 0 and (g - base) / base * 100 or nil
    local back = SnapAt(time() - (tonumber(o.changeDays) or 7) * DAY)
    goldRow.d7 = back and back.g and back.g > 0 and (g - back.g) / back.g * 100 or nil
    local series = {}
    for i = 1, SPARK_DAYS do
        local snap = SnapAt(time() - (SPARK_DAYS - i) * DAY)
        series[i] = (i == SPARK_DAYS) and g or (snap and snap.g)
    end
    goldRow.series = series
end

local function PaintCards()
    local o = db()
    local value, basis, gain = Totals()
    -- 1: Portfolio value
    local c = cards.value
    c.big:SetText(ns.Money(value))
    if o.liquidGold then
        c.l1:SetText(("Gold: %s   Paid for items: %s"):format(ns.Money(P.Gold()), ns.Money(basis)))
    else
        c.l1:SetText(("Paid for bought items: %s"):format(ns.Money(basis)))
    end
    c.l2:SetText(("Open gain: %s  %s"):format(Gain(gain), Pct(basis > 0 and gain / basis * 100 or nil)))
    local function Since(label, snap)
        if not snap then return label .. " |cff777777-|r" end
        return label .. " " .. Gain(value - snap.v)
    end
    c.l3:SetText(Since("Session:", Session() and Session().v and { v = Session().v }) .. "   " ..
        Since("7d:", SnapAt(time() - 7 * DAY)) .. "   " .. Since("30d:", SnapAt(time() - 30 * DAY)))
    -- value history bars
    local s = Srv().snaps
    local n = #c.bars
    local first = math.max(1, #s - n + 1)
    local lo, hi
    for i = first, #s do lo = math.min(lo or s[i].v, s[i].v); hi = math.max(hi or s[i].v, s[i].v) end
    local r, g, b = W.Accent()
    for i = 1, n do
        local snap = s[first + i - 1]
        local bar = c.bars[i]
        if snap and hi then
            bar:SetHeight(hi > lo and (2 + 24 * (snap.v - lo) / (hi - lo)) or 13)
            bar:SetColorTexture(r, g, b, 0.6)
            bar:Show()
            bar.snap = snap
        else
            bar:Hide()
        end
    end

    -- 2 + 3: winners / losers
    local key = o.topBy == "gold" and "gain" or "pct"
    local min = o.topMin or 0
    local function Ok(r) return r.held > 0 and not r.ignored and r.gain and r.basis and r.basis >= min end
    local function Fill(card, list, empty)
        for i, line in ipairs(card.lines) do
            local r = list[i]
            if r then
                line.id = r.id
                line.icon:SetTexture(C_Item.GetItemIconByID(r.id) or 134400)
                line.icon:Show()
                line.name:SetText(C_Item.GetItemNameByID(r.id) or "...")
                line.val:SetText(o.topBy == "gold" and Gain(r.gain) or Pct(r.pct))
                line:Show()
            else
                line.id = nil
                line:Hide()
            end
        end
        card.empty:SetText(#list == 0 and empty or "")
    end
    cards.win.sub:SetText(o.topBy == "gold" and "by gold" or "by %")
    cards.lose.sub:SetText(o.topBy == "gold" and "by gold" or "by %")
    Fill(cards.win, Top(function(r) return Ok(r) and r.gain > 0 end, key, true, TOP_N), "Nothing in plus yet.")
    Fill(cards.lose, Top(function(r) return Ok(r) and r.gain < 0 end, key, false, TOP_N), "Nothing in minus.")

    -- 4: realised profit
    local m = BuildModel()
    local range = o.realRange or "30d"
    local from = range == "7d" and time() - 7 * DAY or range == "30d" and time() - 30 * DAY or 0
    local profit, sales, sold, best, bestV = 0, 0, 0, nil, nil
    local per = {}
    for i = #m.sales, 1, -1 do
        local e = m.sales[i]
        if e.t < from then break end
        sales = sales + e.proceeds
        sold = sold + e.qty
        if e.profit then
            profit = profit + e.profit
            per[e.id] = (per[e.id] or 0) + e.profit
        end
    end
    for id, v in pairs(per) do if not bestV or v > bestV then best, bestV = id, v end end
    local rc = cards.real
    rc.big:SetText(Gain(math.floor(profit + 0.5)))
    rc.l1:SetText(("All sales (AH + vendor): %s"):format(ns.Money(sales)))
    rc.l2:SetText(("%d items sold"):format(sold))
    rc.l3:SetText(best and ("Best: %s %s"):format(C_Item.GetItemNameByID(best) or "?", Gain(math.floor(bestV + 0.5))) or "")
    rc.seg:Update()
    rc:Tint(profit > 0 and "gain" or profit < 0 and "cost" or nil)
    cards.value:Tint(gain > 0 and "gain" or gain < 0 and "cost" or nil)

    -- 5: consider selling
    local function Sell(r) return r.sell and r.held > 0 and not r.ignored end
    local top = Top(Sell, "extra", true, 4)
    local count = 0
    for _, r in ipairs(all) do if Sell(r) then count = count + 1 end end
    local sc = cards.sell
    sc.sub:SetText(("%d items, +%d%%"):format(count, o.sellPct or 15))
    for i, line in ipairs(sc.lines) do
        local r = top[i]
        if r then
            line.id = r.id
            line.icon:SetTexture(C_Item.GetItemIconByID(r.id) or 134400)
            line.name:SetText(C_Item.GetItemNameByID(r.id) or "...")
            line.val:SetText(TrendMark(r) .. Pct(r.above))
            line:Show()
        else
            line.id = nil
            line:Hide()
        end
    end
    sc.empty:SetText(count == 0 and "Nothing is over its usual price." or "")
end

local colTint
local function PaintHeads()
    local o = db()
    local r, g, b = W.Accent()
    local any = false
    for _, h in ipairs(heads) do
        local col = h.col
        local active = col.sort and o.sortKey == col.sort
        if col.key == "d7" then
            local n = ChangeDays()
            col.head = n .. "d"
            COL_TIPS.d7 = ("Price change over the last %d %s (Naowh). Set the days under Signals > Price change over."):format(
                n, n == 1 and "day" or "days")
        end
        h.text:SetText(col.head)
        if active then h.text:SetTextColor(r, g, b, 1) else h.text:SetTextColor(1, 1, 1, W.DIM_A) end
        h.arrow:SetShown(active and true or false)
        if active then
            any = true
            -- arrow beside the text, on the side the text grows from
            local w = h.text:GetStringWidth() + 4
            h.arrow:ClearAllPoints()
            if col.align == "RIGHT" then h.arrow:SetPoint("RIGHT", h, "RIGHT", -w, 0)
            else h.arrow:SetPoint("LEFT", h, "LEFT", w, 0) end
            if o.sortDesc then h.arrow:SetTexCoord(0, 0.5625, 0, 1) else h.arrow:SetTexCoord(0, 0.5625, 1, 0) end
            h.arrow:SetVertexColor(r, g, b, 1)
            -- the whole column lightly tinted
            colTint:ClearAllPoints()
            colTint:SetPoint("TOPLEFT", h, "TOPLEFT", -3, 0)
            colTint:SetPoint("RIGHT", h, "RIGHT", 3, 0)
            colTint:SetPoint("BOTTOM", list, "BOTTOM", 0, 0)
            colTint.tex:SetColorTexture(r, g, b, 0.07)
        end
    end
    colTint:SetShown(any)
end

local catCounts = {}
local PaintRows, PaintStatus
local function Paint()
    if not page or not page:IsShown() then return end
    local o = db()
    Rows()
    wipe(catCounts)
    for _, r in ipairs(all) do
        if not r.gone and not r.hiddenNoBasis and not r.ignored then
            catCounts[r.cat] = (catCounts[r.cat] or 0) + 1
            catCounts.all = (catCounts.all or 0) + 1
            if o.fav[r.id] then catCounts.fav = (catCounts.fav or 0) + 1 end
        end
    end
    if P.PaintCats then P.PaintCats() end
    if GoldInView() then
        UpdateGoldRow()
        table.insert(display, 1, goldRow)
    end
    PaintRows()
    PaintStatus()
end

-- Only the visible rows: what a scroll step needs (no filtering, sorting,
-- inventory or card work).
function PaintRows()
    local o = db()
    local max = math.max(0, #display - #rows)
    offset = math.max(0, math.min(offset, max))
    for i, line in ipairs(rows) do
        local r = display[i + offset]
        line.r = r
        if r and r.isGold then
            line.id = nil
            line.icon:SetTexture(133784)              -- a gold coin
            line.icon:Show()
            line.cells.item:SetText("|cffffd200Gold|r |cff999999on your characters|r")
            line.star:SetText("")
            line.cells.held:SetText("")
            line.cells.avg:SetText("")
            line.cells.net:SetText("")
            line.cells.value:SetText(ns.Money(r.value or 0))
            line.cells.pct:SetText(Pct(r.pct))
            line.cells.d7:SetText(Pct(r.d7))
            line.cells.since:SetText("")
            local card = line.card
            card.value:SetText(Gain(r.gain and math.floor(r.gain + 0.5)))
            if r.gain and r.gain > 0 then
                card.tint:SetColorTexture(0.3, 1, 0.3, 0.13); W.SetBorder(card, 0.4, 1, 0.4, 0.45)
            elseif r.gain and r.gain < 0 then
                card.tint:SetColorTexture(1, 0.25, 0.25, 0.13); W.SetBorder(card, 1, 0.4, 0.4, 0.45)
            else
                card.tint:SetColorTexture(0, 0, 0, 0); W.SetBorder(card, 1, 1, 1, 0.08)
            end
            PaintSparkSeries(line.spark, r.series)
            line.spark:Show()
            line.mark:Hide()
            line:SetAlpha(1)
            line:Show()
        elseif r then
            local id = r.id
            line.id = id
            line.icon:SetTexture(C_Item.GetItemIconByID(id) or 134400)
            line.icon:Show()
            local name = C_Item.GetItemNameByID(id)
            local col = r.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[r.quality]
            local tags = ""
            if r.rebuy then tags = tags .. "  |cff40c0ffREBUY|r" end
            if r.sell and not r.ignored then tags = tags .. "  |cffffd200SELL|r" end
            if r.ignored then tags = tags .. "  |cff888888IGNORED|r" end
            line.cells.item:SetText((col and col.hex or "|cffffffff") .. (name or "...") .. "|r" .. tags)
            line.star:SetText(o.fav[id] and "|cffffd200*|r" or "|cff444444*|r")
            line.cells.held:SetText(r.gone and "|cff7777770|r" or tostring(r.held))
            line.cells.avg:SetText(r.avg and ns.Money(r.avg) or (r.lifeAvg and ("|cff888888" .. ns.Money(r.lifeAvg) .. "|r") or "|cff777777-|r"))
            line.cells.net:SetText(r.net and ns.Money(r.net) or "|cff777777no price|r")
            line.cells.value:SetText(r.value and ns.Money(r.value) or "|cff777777-|r")
            line.cells.pct:SetText(Pct(r.pct))
            line.cells.d7:SetText(Pct(r.d7))
            line.cells.since:SetText(r.since and Days(DaysHeld(r)) or "|cff777777-|r")
            -- gain card: the biggest, highlighted value
            local card = line.card
            card.value:SetText(Gain(r.gain and math.floor(r.gain + 0.5)))
            if r.gain and r.gain > 0 then
                card.tint:SetColorTexture(0.3, 1, 0.3, 0.13); W.SetBorder(card, 0.4, 1, 0.4, 0.45)
            elseif r.gain and r.gain < 0 then
                card.tint:SetColorTexture(1, 0.25, 0.25, 0.13); W.SetBorder(card, 1, 0.4, 0.4, 0.45)
            else
                card.tint:SetColorTexture(0, 0, 0, 0); W.SetBorder(card, 1, 1, 1, 0.08)
            end
            PaintSpark(line.spark, id)
            line.spark:Show()
            line.mark:SetShown(r.rebuy and true or false)
            line:SetAlpha(r.ignored and 0.5 or 1)
            line:Show()
        else
            line.id = nil
            line:Hide()
        end
    end
end

function PaintStatus()
    local o = db()
    -- status
    local m = BuildModel()
    local _, full = Inventory()
    local shown = #display
    local extra = ""
    if not full then extra = "   |cffff9933only this character - no Baganator (Syndicator), EllesmereUI Bags or Naowh Alt Item Counts found|r" end
    if not m.any then extra = extra .. "   |cffff9933Naowh Ledger is off: no purchase prices|r" end
    if searchText ~= "" then extra = extra .. ("   |cffffd200%d match|r"):format(shown) end
    if charLabel then extra = extra .. "   |cff88ccffCharacter: " .. charLabel .. " (their amount)|r" end
    if pickChar then
        local c = (Inventory().chars or {})[pickChar]
        if c then extra = extra .. "   |cff88ccffOnly " .. CharDisplay(c) .. " (their amount)|r" end
    end
    status:SetText((AtHome() and "" or ("|cffffd200Showing %s|r   "):format(ServerLabel(View()))) .. ScanBadge(not AtHome()) .. ("   |cffffffff%d|r items shown"):format(shown) .. extra)
    -- hint instead of an empty list
    local hint = ""
    if shown == 0 then
        if o.cat == "fav" and not next(o.fav) then
            hint = "No favorites yet.\nClick an item's star (or right-click > Add to favorites)."
        elseif o.view == "rebuy" then
            hint = "Nothing is below what you paid on average right now."
        elseif o.view == "sell" then
            hint = ("Nothing to sell: no item you hold is %d%%+ over its 14-day average (and over what you paid)."):format(o.sellPct or 15)
        elseif not ScanTime() then
            hint = "No AH scan yet - scan the auction house with Naowh."
        elseif searchText ~= "" then
            hint = "Nothing matches your search."
        else
            hint = "Nothing in this category."
        end
    end
    emptyText:SetText(hint)
    PaintCards()
    PaintHeads()
end

function P.Refresh()
    if not page or not page:IsShown() then return end
    Compute()
    if P.PaintServer then P.PaintServer() end
    FillSession()
    Paint()
end

-------------------------------------------------------------------------------
-- Building blocks
-------------------------------------------------------------------------------
local function Card(parent, title)
    local card = CreateFrame("Frame", nil, parent)
    card:SetHeight(CARD_H)
    W.Skin(card, 0.35, 0.1, 0, 0, 0)
    card.tint = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    card.tint:SetAllPoints()
    card.tint:Hide()
    card.label = W.Text(card, 10, W.SECTION_A)
    card.label:SetPoint("TOPLEFT", 10, -8)
    card.label:SetText(title)
    card.sub = W.Text(card, 10, 0.6)
    card.sub:SetPoint("TOPRIGHT", -10, -8)
    card.sub:SetJustifyH("RIGHT")
    card.empty = W.Text(card, 11, 0.5)
    card.empty:SetPoint("CENTER", 0, -8)
    function card:Tint(kind)
        if kind == "cost" then
            self.tint:SetColorTexture(1, 0.25, 0.25, 0.10); self.tint:Show()
            W.SetBorder(self, 1, 0.4, 0.4, 0.45)
        elseif kind == "gain" then
            self.tint:SetColorTexture(0.3, 1, 0.3, 0.10); self.tint:Show()
            W.SetBorder(self, 0.4, 1, 0.4, 0.45)
        else
            self.tint:Hide(); W.SetBorder(self, 1, 1, 1, 0.1)
        end
    end
    return card
end

local function JumpTo(id)
    local n = C_Item.GetItemNameByID(id)
    if not n or not search then return end
    db().view = "all"
    db().cat = "all"
    search:SetText(n)       -- OnTextChanged repaints
    if viewSeg then viewSeg:Update() end
end

local function ItemLines(card, n, y0)
    card.lines = {}
    for i = 1, n do
        local line = CreateFrame("Button", nil, card)
        line:SetHeight(20)
        line:SetPoint("TOPLEFT", 8, y0 - (i - 1) * 22)
        line:SetPoint("RIGHT", card, "RIGHT", -8, 0)
        local hl = line:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(16, 16)
        line.icon:SetPoint("LEFT", 2, 0)
        line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        line.val = W.Text(line, 11, 1)
        line.val:SetPoint("RIGHT", -2, 0)
        line.val:SetJustifyH("RIGHT")
        line.name = W.Text(line, 11, 0.9)
        line.name:SetPoint("LEFT", line.icon, "RIGHT", 6, 0)
        line.name:SetPoint("RIGHT", line.val, "LEFT", -6, 0)
        line:SetScript("OnEnter", function(self)
            if not self.id then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click: show it in the list   Right-click: menu", 0.6, 0.8, 1)
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        line:SetScript("OnClick", function(self, button)
            if W.JustClosed(button) then return end
            if not self.id then return end
            if button == "RightButton" then return P.OpenMenu(self.id) end
            JumpTo(self.id)
        end)
        card.lines[i] = line
    end
end

local function ToggleFav(id)
    local o = db()
    if o.fav[id] then
        o.fav[id] = nil
        for _, s in pairs(o.servers or {}) do if s.lastPrice then s.lastPrice[id] = nil end end
    else
        o.fav[id] = true
        Srv().lastPrice[id] = Market(id)
    end
    Paint()
end

-------------------------------------------------------------------------------
-- Right-click menu
-------------------------------------------------------------------------------
local function SearchAH(id)
    local name = C_Item.GetItemNameByID(id)
    local ah = _G.AuctionHouseFrame
    if not (name and ah and ah:IsShown()) then return end
    pcall(function()
        if ah.SetDisplayMode and AuctionHouseFrameDisplayMode then ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy) end
        local bar = ah.SearchBar
        bar.SearchBox:SetText(name)
        bar:StartSearch()
    end)
end

local function MenuItems(id)
    local o = db()
    local r = byID[id]
    local ahOpen = _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()
    return {
        { text = o.fav[id] and "Remove from favorites" or "Add to favorites", func = function() ToggleFav(id) end },
        { text = o.ignore[id] and "Stop ignoring" or "Ignore", func = function()
            if o.ignore[id] then o.ignore[id] = nil else o.ignore[id] = true end
            P.Refresh()
        end, tip = "Ignored items leave the list, the value, the cards and the alarms. Show them again under Show > Ignored items." },
        { text = "Show only this category", disabled = not r, func = function()
            o.cat = r.cat; o.view = "all"; offset = 0
            if viewSeg then viewSeg:Update() end
            Paint()
        end },
        { text = "Search on the auction house", disabled = not ahOpen or not AtHome(), func = function() SearchAH(id) end,
          tip = not AtHome() and "Only for the server you are on." or not ahOpen and "Open the auction house first." or nil },
        { text = "Link in chat", func = function()
            local _, link = C_Item.GetItemInfo(id)
            if link then ChatEdit_InsertLink(link) end
        end },
        { text = "Reset held time", disabled = not (r and r.held > 0), func = function()
            Srv().firstSeen[id] = time(); P.Refresh()
        end, tip = "Counts the item as new in your stock from now on (the Held column starts again)." },
    }
end

local function OpenMenu(id)
    local col = byID[id] and byID[id].quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[byID[id].quality]
    W.OpenMenu((col and col.hex or "|cffffffff") .. (C_Item.GetItemNameByID(id) or "?") .. "|r", MenuItems(id))
end
P.OpenMenu = OpenMenu

local function GoldTooltip(line)
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Gold on your characters", 1, 0.82, 0)
    local stock = Inventory()
    local excluded, list = db().exclude, {}
    local found = false
    for key, c in pairs(stock.chars or {}) do
        if not excluded[key] then
            local me = IsMe(key, c)
            if me then found = true end
            local m = me and GetMoney() or c.money or 0
            if m > 0 then list[#list + 1] = { c = c, m = m, me = me } end
        end
    end
    if not found and AtHome() and (GetMoney() or 0) > 0 then
        list[#list + 1] = { c = { name = UnitName("player"), class = select(2, UnitClass("player")) }, m = GetMoney(), me = true }
    end
    table.sort(list, function(a, b) return a.m > b.m end)
    for i = 1, math.min(10, #list) do
        local e = list[i]
        GameTooltip:AddDoubleLine(ns.ClassColored(e.c.name or "?", e.c.class) .. (e.me and " |cff888888(live)|r" or ""),
            ns.Money(e.m), 1, 1, 1, 1, 1, 1)
    end
    if #list > 10 then GameTooltip:AddLine(("+%d more characters"):format(#list - 10), 0.6, 0.6, 0.6) end
    local r = line.r
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Total", ns.Money(r.value or 0), 0.8, 0.8, 0.8, 1, 1, 1)
    if r.gain then GameTooltip:AddDoubleLine("Since this session started", Gain(r.gain), 0.8, 0.8, 0.8, 1, 1, 1) end
    GameTooltip:AddLine("Other characters: the amount saved when you last logged them out (Syndicator).", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function RowTooltip(line)
    local r = line.r
    if not r then return end
    if r.isGold then return GoldTooltip(line) end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(r.id)
    GameTooltip:AddLine(" ")
    local stock = Inventory()
    if r.per then
        local per = {}
        for guid, pc in pairs(r.per) do per[#per + 1] = { guid = guid, n = pc.bags + pc.bank + pc.mail, bags = pc.bags, bank = pc.bank, mail = pc.mail } end
        table.sort(per, function(a, b) return a.n > b.n end)
        for i = 1, math.min(6, #per) do
            local e, c = per[i], stock.chars[per[i].guid] or {}
            GameTooltip:AddDoubleLine(ns.ClassColored(c.name or "?", c.class),
                ("%d  |cff888888(bags %d, bank %d%s)|r"):format(e.n, e.bags, e.bank,
                    e.mail > 0 and (", mail " .. e.mail) or ""), 1, 1, 1, 1, 1, 1)
        end
        if #per > 6 then GameTooltip:AddLine(("+%d more characters"):format(#per - 6), 0.6, 0.6, 0.6) end
    end
    local mi = r.m
    if mi and mi.buyQty > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Bought (Ledger)", ("%d in %d purchases"):format(mi.buyQty, mi.buys), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Average paid, all purchases", ns.Money(r.lifeAvg), 0.8, 0.8, 0.8, 1, 1, 1)
        if mi.lastBuy then
            GameTooltip:AddDoubleLine("Last bought", date("%d.%m. %H:%M", mi.lastBuy) .. "  " .. ns.Money(mi.lastBuyUnit),
                0.8, 0.8, 0.8, 1, 1, 1)
        end
        if r.costed then
            GameTooltip:AddDoubleLine("Cost basis", ("%d x %s = %s"):format(r.costed, ns.Money(r.avg), ns.Money(r.basis)),
                0.8, 0.8, 0.8, 1, 1, 1)
            if r.costed < r.held then
                GameTooltip:AddLine(("%d of your %d have no purchase price (looted, crafted or bought before the Ledger)."):format(
                    r.held - r.costed, r.held), 0.6, 0.6, 0.6, true)
            end
        end
    elseif not r.gone then
        GameTooltip:AddLine("No purchase in Naowh's Ledger: looted, crafted or bought before it recorded.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("AH price now", r.price and ns.Money(r.price) or "-", 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("After 5% cut", r.net and ns.Money(r.net) or "-", 0.8, 0.8, 0.8, 1, 1, 1)
    if r.listed then GameTooltip:AddDoubleLine("Listed", r.listed, 0.8, 0.8, 0.8, 1, 1, 1) end
    if r.gain then
        GameTooltip:AddDoubleLine("Gain", Gain(r.gain) .. "  " .. Pct(r.pct), 1, 1, 1, 1, 1, 1)
    end
    if r.rebuy then
        GameTooltip:AddLine(("REBUY: the AH price is below what you paid on average (%s)."):format(ns.Money(r.lifeAvg)),
            0.25, 0.75, 1, true)
    end
    if r.sell then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("CONSIDER SELLING", 1, 0.82, 0)
        GameTooltip:AddDoubleLine("14-day average", ns.Money(r.avg14), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Now over it", Pct(r.above), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Your stack over the average", Gain(math.floor(r.extra + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1)
        if r.trend == "rising" then
            GameTooltip:AddLine("Still rising since yesterday - waiting can pay, but spikes fall back.", 0.25, 1, 0.25, true)
        elseif r.trend == "turning" then
            GameTooltip:AddLine("Falling again after a high - a good moment to sell.", 1, 0.6, 0.2, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: menu (favorite, ignore, ...)   Star: favorite   Shift-click: link", 0.6, 0.8, 1)
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Sidebar
-------------------------------------------------------------------------------
local sidebarHeight
local function BuildSidebar(side)
    local y = -4
    local function Place(w, h)
        w:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
        w:SetPoint("RIGHT", side, "RIGHT", -10, 0)
        y = y - h
        widgets[#widgets + 1] = w
    end
    local function Head(text)
        y = y - 6
        local s = W.Section(side, text)
        s:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
        y = y - 16
    end

    Head("Categories")
    local catRows = {}
    for _, c in ipairs(CATS) do
        local b = CreateFrame("Button", nil, side)
        b:SetHeight(17)
        b:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
        b:SetPoint("RIGHT", side, "RIGHT", -10, 0)
        b.fill = b:CreateTexture(nil, "BACKGROUND")
        b.fill:SetAllPoints()
        b.text = W.Text(b, 11, 0.9)
        b.text:SetPoint("LEFT", 6, 0)
        b.text:SetText(c.name)
        b.count = W.Text(b, 10, 0.5)
        b.count:SetPoint("RIGHT", -4, 0)
        b.count:SetJustifyH("RIGHT")
        b:SetScript("OnClick", function()
            db().cat = c.key
            offset = 0
            Paint()
        end)
        b:SetScript("OnEnter", function(self) self.hover = true; P.PaintCats() end)
        b:SetScript("OnLeave", function(self) self.hover = nil; P.PaintCats() end)
        b.key = c.key
        catRows[#catRows + 1] = b
        y = y - 17
    end
    function P.PaintCats()
        local r, g, bl = W.Accent()
        for _, b in ipairs(catRows) do
            local on = db().cat == b.key
            b.fill:SetColorTexture(r, g, bl, on and 0.45 or (b.hover and 0.08 or 0))
            local n = catCounts[b.key] or 0
            b.count:SetText(n > 0 and n or "")
            b.text:SetTextColor(1, 1, 1, (on or n > 0) and 1 or 0.4)
        end
    end

    Head("Show")
    Place(W.Check(side, "Gold on your characters", function() return db().liquidGold end,
        function(v) db().liquidGold = v; P.Refresh() end,
        "Counts the gold your counted characters carry (liquid gold) into the portfolio value - the live amount "
        .. "of the character you are on, the last saved amount of the others (Syndicator / EllesmereUI Bags)."),
        W.CHECK_ROW)
    Place(W.Check(side, "Count the mailbox", function() return db().countMail end,
        function(v) db().countMail = v; invT = nil; P.Refresh() end,
        "Items waiting in your characters' mailboxes count as yours: AH purchases, returned auctions, "
        .. "things you mailed to a twink (as Syndicator saw them when you last opened the mailbox)."),
        W.CHECK_ROW)
    Place(W.Check(side, "Items without purchase price", function() return db().showNoBasis end,
        function(v) db().showNoBasis = v; P.Refresh() end,
        "Also list what you own but never bought (looted, crafted, or bought before Naowh's Ledger recorded). They show their value, but no gain."),
        W.CHECK_ROW)
    Place(W.Check(side, "Items without AH price", function() return db().showNoPrice end,
        function(v) db().showNoPrice = v; P.Refresh() end,
        "Also list items Naowh's scan has no price for."), W.CHECK_ROW)
    Place(W.Check(side, "Grey items", function() return db().showJunk end,
        function(v) db().showJunk = v; P.Refresh() end, "Poor-quality items (junk)."), W.CHECK_ROW)
    Place(W.Check(side, "Gear (weapons, armor)", function() return db().showGear end,
        function(v) db().showGear = v; P.Refresh() end,
        "Off (default): weapons and armor are left out everywhere. Bind-on-pickup items never count. Note: a bind-on-equip piece you already wore is soulbound, but the saved inventory of other characters can't tell - so it would count if you turn this on."),
        W.CHECK_ROW)
    Place(W.Check(side, "Ignored items", function() return db().showIgnored end,
        function(v) db().showIgnored = v; P.Refresh() end,
        "Also list items you ignored (greyed out, marked IGNORED). Ignored items never count in the value, the cards or the alarms. Right-click an item to ignore it or stop ignoring it."),
        W.CHECK_ROW)
    Place(W.Check(side, "Favorites first", function() return db().favFirst end,
        function(v) db().favFirst = v; Paint() end, "Favorites stay on top of the list, whatever you sort by."), W.CHECK_ROW)

    Head("Signals")
    Place(W.Slider(side, "Consider selling at", 5, 50, 5, function() return db().sellPct or 15 end,
        function(v) db().sellPct = v; P.Refresh() end, function(v) return "+" .. v .. "%" end,
        "An item you hold goes on Consider selling when its AH price is this far over its own 14-day average "
            .. "(5+ days of Naowh's prices, 3+ listed). An item you bought must also sell over what it cost you."),
        36)
    do
        -- dropdown: how many days the price change column looks back
        local row = CreateFrame("Frame", nil, side)
        row:SetHeight(22)
        row.label = W.Text(row, 11, 0.9)
        row.label:SetPoint("LEFT", 0, 0)
        row.label:SetText("Price change over")
        local function DaysText(n) return n .. (n == 1 and " day" or " days") .. "  |cff999999v|r" end
        local btn = W.Button(row, DaysText(ChangeDays()), 90, 22, function()
            local items = {}
            local cur = ChangeDays()
            for n = 1, MaxChangeDays() do
                items[#items + 1] = {
                    text = (n == cur and "|cff00ff98> |r" or "   ") .. n .. (n == 1 and " day" or " days")
                        .. (n == 7 and "  |cff888888(default)|r" or ""),
                    func = function() db().changeDays = n; row.Update(); P.Refresh() end,
                }
            end
            W.OpenMenu("Price change over", items)
        end, "How many days the price change column looks back. "
            .. "Naowh keeps two weeks of daily prices, so up to " .. MaxChangeDays() .. " days. "
            .. "If Naowh has no price on that exact day, the nearest later day counts.")
        btn:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        row.Update = function() btn.text:SetText(DaysText(ChangeDays())) end
        Place(row, 28)
    end
    Place(W.Slider(side, "Rebuy: AH below avg paid by", 0, 30, 1, function() return db().rebuyPct end,
        function(v) db().rebuyPct = v; P.Refresh() end, function(v) return v .. "%" end,
        "Marks items (blue REBUY) whose AH price is at least this much below what you paid on average. 0% = any price below your average."),
        36)
    Place(W.Slider(side, "Top lists: min. paid", 0, 500, 10, function() return (db().topMin or 0) / 100 end,
        function(v) db().topMin = v * 100; Paint() end, function(v) return ns.Money(v * 100) end,
        "Gainers and losers only count items you paid at least this much for in total, so a few copper don't top the list.",
        nil, { toText = function(v) return W.EditMoney.toText(v * 100) end,
            parse = function(t) local c = W.EditMoney.parse(t); return c and c / 100 end, hint = W.EditMoney.hint }),
        36)

    Head("Favorite alarm")
    Place(W.Check(side, "Chat message after each AH scan", function() return db().chatAlarm end,
        function(v) db().chatAlarm = v; W.UpdateAll(widgets) end,
        "Off (default): no messages. On: after a new Naowh scan, a chat message when a favorite's price moved by the set percent since the scan before."),
        W.CHECK_ROW)
    Place(W.Slider(side, "Price moved by", 5, 50, 1, function() return db().alarmPct end,
        function(v) db().alarmPct = v end, function(v) return v .. "%" end,
        "Up or down, against the price at the scan before.")
        :SetActiveWhen(function() return db().chatAlarm end, "Turn on the chat message first."), 36)
    Place(W.Check(side, "Play a sound", function() return db().alarmSound end,
        function(v) db().alarmSound = v end, "Off by default. Raid warning sound with each of these chat messages.")
        :SetActiveWhen(function() return db().chatAlarm end, "Turn on the chat message first."), W.CHECK_ROW)

    Head("Characters")
    -- one button; the list opens as a popup (with many characters it no
    -- longer fits into the sidebar)
    local charBtn = W.Button(side, "", SIDEBAR_W - 20, 22, function(self) P.ToggleChars(self) end,
        "Choose which characters' bags and bank count as your stock.")
    charBtn:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    y = y - 28
    sidebarHeight = -y + 8
    local pop = CreateFrame("Frame", nil, page or side)
    pop:SetFrameStrata("DIALOG")
    pop:SetWidth(SIDEBAR_W)
    W.Skin(pop, 0.97, 0.15)
    pop:EnableMouse(true)
    pop:Hide()
    W.CloseOnOutsideClick(pop)
    pop.checks = {}
    pop.title = W.Section(pop, "Count these characters")
    pop.title:SetPoint("TOPLEFT", 10, -8)
    local allBtn = W.Button(pop, "All", 50, 18, function()
        wipe(db().exclude); invT = nil; P.RefreshChars(); P.Refresh()
    end, "Count every character.")
    allBtn:SetPoint("TOPRIGHT", -8, -5)
    function P.RefreshChars()
        local stock = Inventory()
        local lst = {}
        for guid, c in pairs(stock.chars) do if c.name then lst[#lst + 1] = { guid = guid, c = c } end end
        table.sort(lst, function(a, b) return a.c.name < b.c.name end)
        for _, chk in pairs(pop.checks) do chk:Hide() end
        local cy, counted = 28, 0
        for _, e in ipairs(lst) do
            local chk = pop.checks[e.guid]
            if not chk then
                local guid = e.guid
                chk = W.Check(pop, ns.ClassColored(e.c.full or e.c.name, e.c.class),
                    function() return not db().exclude[guid] end,
                    function(v) db().exclude[guid] = (not v) or nil; invT = nil; P.RefreshChars(); P.Refresh() end,
                    "Count this character's bags and bank in your stock.")
                pop.checks[guid] = chk
            end
            chk:ClearAllPoints()
            chk:SetPoint("TOPLEFT", pop, "TOPLEFT", 10, -cy)
            chk:SetPoint("RIGHT", pop, "RIGHT", -10, 0)
            chk:Update()
            chk:Show()
            cy = cy + W.CHECK_ROW
            if not db().exclude[e.guid] then counted = counted + 1 end
        end
        pop:SetHeight(cy + 8)
        charBtn.text:SetText(("Characters: %d of %d counted"):format(counted, #lst))
    end
    pop:HookScript("OnHide", function() pop.hiddenAt = GetTime() end)
    function P.ToggleChars(anchor)
        if pop:IsShown() then return pop:Hide() end
        -- the click that closed it (outside click) must not open it again
        if pop.hiddenAt and GetTime() - pop.hiddenAt < 0.3 then return end
        P.RefreshChars()
        pop:ClearAllPoints()
        pop:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", -10, 4)
        pop:Show()
    end
    side:HookScript("OnHide", function() pop:Hide() end)
end

-------------------------------------------------------------------------------
-- List area: cards, toolbar, table
-------------------------------------------------------------------------------
local function BuildList()
    status = W.Text(list, 11, 1)
    status:SetPoint("TOPLEFT", 4, -6)
    status:SetPoint("RIGHT", list, "RIGHT", -290, 0)
    local refresh = W.Button(list, "Refresh", 76, 22, function()
        invT = nil
        wipe(models)
        wipe(catCache)
        P.Snapshot(true)
        P.Refresh()
    end, "Read stock, Ledger and prices again.")
    refresh:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -2)

    -- server dropdown: the server you are on, or another one until you log
    -- in again or switch back
    local serverBtn = W.Button(list, "", 190, 22, function()
        local home, items = HomeSid(), {}
        local counts, lst = Inventory().servers or {}, {}
        for sid in pairs(counts) do if sid ~= home then lst[#lst + 1] = sid end end
        table.sort(lst, function(a, b) return ServerLabel(a) < ServerLabel(b) end)
        table.insert(lst, 1, home)
        for _, sid in ipairs(lst) do
            local n = counts[sid] or 0
            items[#items + 1] = { text = (sid == View() and "|cff50e050>|r " or "   ") .. ServerLabel(sid)
                    .. (sid == home and "  |cff40ff40(current)|r" or "") .. ("  |cff888888%d %s|r"):format(n, n == 1 and "character" or "characters"),
                func = function() P.ShowServer(sid) end }
        end
        W.OpenMenu("Server", items)
    end, "Characters, prices, purchases and value history of one server. Always starts with the server you are on; "
        .. "another one stays shown until you switch back or log in on another character. Its prices are from your last scan there.")
    serverBtn:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
    function P.PaintServer()
        local others = 0
        for sid in pairs(Inventory().servers or {}) do if sid ~= HomeSid() then others = others + 1 end end
        serverBtn:SetShown(others > 0 or not AtHome())
        serverBtn.text:SetText((AtHome() and "" or "|cffffd200") .. ServerLabel(View()) .. (AtHome() and "" or "|r") .. "  |cff888888v|r")
    end

    -- cards
    cards = {}
    local cardRow = CreateFrame("Frame", nil, list)
    cardRow:SetPoint("TOPLEFT", 0, -30)
    cardRow:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    cardRow:SetHeight(CARD_H)

    local v = Card(cardRow, "PORTFOLIO VALUE")
    v.big = W.Text(v, 20, 1)
    v.big:SetPoint("TOPLEFT", 10, -24)
    v.l1 = W.Text(v, 10, 0.75); v.l1:SetPoint("TOPLEFT", v.big, "BOTTOMLEFT", 0, -6)
    v.l2 = W.Text(v, 11, 1);    v.l2:SetPoint("TOPLEFT", v.l1, "BOTTOMLEFT", 0, -4)
    v.l3 = W.Text(v, 10, 0.85); v.l3:SetPoint("TOPLEFT", v.l2, "BOTTOMLEFT", 0, -5)
    v.sub:SetText("after the AH cut")
    v.bars = {}
    local chart = CreateFrame("Frame", nil, v)
    chart:SetPoint("BOTTOMLEFT", 10, 8)
    chart:SetPoint("BOTTOMRIGHT", -10, 8)
    chart:SetHeight(28)
    chart:EnableMouse(true)
    for i = 1, 40 do
        local bar = chart:CreateTexture(nil, "ARTWORK")
        bar:SetWidth(4)
        bar:SetPoint("BOTTOMLEFT", (i - 1) * 6, 0)
        v.bars[i] = bar
    end
    chart:SetScript("OnSizeChanged", function(self)
        local w = (self:GetWidth() or 240) / #v.bars
        for i, bar in ipairs(v.bars) do
            bar:SetWidth(math.max(1, w - 1))
            bar:ClearAllPoints()
            bar:SetPoint("BOTTOMLEFT", (i - 1) * w, 0)
        end
    end)
    chart:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Portfolio value per AH scan", 1, 1, 1)
        local s = Srv().snaps
        for i = #s, math.max(1, #s - 7), -1 do
            GameTooltip:AddDoubleLine(date("%d.%m. %H:%M", s[i].t), ns.Money(s[i].v), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        if #s == 0 then GameTooltip:AddLine("Saved with every new Naowh scan.", 0.7, 0.7, 0.7) end
        GameTooltip:Show()
    end)
    chart:SetScript("OnLeave", GameTooltip_Hide)
    cards.value = v

    local function Toggle(card)
        local b = CreateFrame("Button", nil, card)
        b:SetAllPoints(card.sub)
        b:SetScript("OnClick", function()
            db().topBy = db().topBy == "gold" and "pct" or "gold"
            Paint()
        end)
        b:SetScript("OnEnter", function(self)
            card.sub:SetTextColor(W.Accent())
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Click: rank by percent or by gold", 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() card.sub:SetTextColor(1, 1, 1, 0.6); GameTooltip:Hide() end)
    end
    local win = Card(cardRow, "TOP GAINERS")
    ItemLines(win, TOP_N, -26)
    Toggle(win)
    cards.win = win
    local lose = Card(cardRow, "TOP LOSERS")
    ItemLines(lose, TOP_N, -26)
    Toggle(lose)
    cards.lose = lose

    local real = Card(cardRow, "REALISED PROFIT")
    real.big = W.Text(real, 20, 1)
    real.big:SetPoint("TOPLEFT", 10, -48)
    real.l1 = W.Text(real, 10, 0.75); real.l1:SetPoint("TOPLEFT", real.big, "BOTTOMLEFT", 0, -6)
    real.l2 = W.Text(real, 10, 0.75); real.l2:SetPoint("TOPLEFT", real.l1, "BOTTOMLEFT", 0, -4)
    real.l3 = W.Text(real, 10, 0.9);  real.l3:SetPoint("TOPLEFT", real.l2, "BOTTOMLEFT", 0, -4)
    real.l3:SetPoint("RIGHT", real, "RIGHT", -10, 0)
    real.seg = W.Segment(real, {
        { text = "7 days", get = function() return db().realRange == "7d" end, set = function() db().realRange = "7d"; Paint() end },
        { text = "30 days", get = function() return db().realRange == "30d" end, set = function() db().realRange = "30d"; Paint() end },
        { text = "All", get = function() return db().realRange == "all" end, set = function() db().realRange = "all"; Paint() end,
          tip = "Everything Naowh's Ledger recorded." },
    }, 18)
    real.seg:SetPoint("TOPLEFT", 10, -22)
    real.seg:SetPoint("RIGHT", real, "RIGHT", -10, 0)
    real:EnableMouse(true)
    real:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Realised profit", 1, 1, 1)
        GameTooltip:AddLine("What your AH and vendor sales brought in (after the cut) minus what those items cost you on average. "
            .. "Only sales of items you bought count here; looted or crafted items are in 'All sales'.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    real:SetScript("OnLeave", GameTooltip_Hide)
    cards.real = real

    local sell = Card(cardRow, "CONSIDER SELLING")
    ItemLines(sell, 4, -26)
    cards.sell = sell
    local sellAll = W.Button(sell, "Show all", 70, 18, function()
        local o = db()
        o.view, o.sortKey, o.sortDesc = "sell", "extra", true
        offset = 0; viewSeg:Update(); Paint()
    end, "List everything to consider selling, most gold over the usual price first.")
    sellAll:SetPoint("BOTTOMRIGHT", -8, 8)
    sell:EnableMouse(true)
    sell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Consider selling", 1, 1, 1)
        GameTooltip:AddLine("Items you hold whose AH price is well over their own 14-day average - and, if you bought them, "
            .. "over what you paid. Sorted by how much gold your stack is worth over the average. "
            .. "|cff40ff40^|r still rising, |cffff9933v|r falling again after a high.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    sell:SetScript("OnLeave", GameTooltip_Hide)

    local order = { v, win, lose, real, sell }
    cardRow:SetScript("OnSizeChanged", function(self)
        local w = self:GetWidth() or 1000
        local gap = 6
        local cw = (w - gap * (#order - 1)) / #order
        for i, c in ipairs(order) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", self, "TOPLEFT", (i - 1) * (cw + gap), 0)
            c:SetWidth(cw)
        end
    end)

    -- toolbar: view + search
    local toolY = -30 - CARD_H - 8
    viewSeg = W.Segment(list, {
        { text = "All", get = function() return db().view == "all" end, set = function() db().view = "all"; offset = 0; Paint() end },
        { text = "Gainers", get = function() return db().view == "gainers" end, set = function() db().view = "gainers"; offset = 0; Paint() end },
        { text = "Losers", get = function() return db().view == "losers" end, set = function() db().view = "losers"; offset = 0; Paint() end },
        { text = "Rebuy", get = function() return db().view == "rebuy" end, set = function() db().view = "rebuy"; offset = 0; Paint() end,
          tip = "Items you bought before whose AH price is now below what you paid on average - also ones you don't own any more." },
        { text = "Consider selling", get = function() return db().view == "sell" end, set = function() db().view = "sell"; offset = 0; Paint() end,
          tip = "Items you hold that sit well over their usual price - see the card above." },
    }, 22)
    viewSeg:SetPoint("TOPLEFT", 0, toolY)
    viewSeg:SetWidth(480)

    search = CreateFrame("EditBox", nil, list)
    search:SetSize(220, 22)
    search:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, toolY)
    search:SetAutoFocus(false)
    search:SetFont(W.FontPath(), 11, "")
    search:SetTextColor(1, 1, 1, 1)
    search:SetTextInsets(8, 22, 0, 0)
    W.Skin(search, 0.6, 0.15, 0.03, 0.025, 0.02)
    local hintText = W.Text(search, 11, 0.4)
    hintText:SetPoint("LEFT", 8, 0)
    hintText:SetText("Search items or characters...")
    local clear = CreateFrame("Button", nil, search)
    clear:SetSize(18, 18)
    clear:SetPoint("RIGHT", -2, 0)
    clear.t = W.Text(clear, 12, 0.6)
    clear.t:SetPoint("CENTER")
    clear.t:SetText("x")
    clear:SetScript("OnClick", function() search:SetText(""); search:ClearFocus() end)
    -- character dropdown left of the search
    local function CharText()
        local c = pickChar and (Inventory().chars or {})[pickChar]
        return (c and ClassColored(c, CharDisplay(c)) or "All characters") .. "  |cff888888v|r"
    end
    pickBtn = W.Button(list, "All characters", 170, 22, function(self)
        local items = { { text = (pickChar and "   " or "|cff50e050>|r ") .. "All characters",
            func = function() pickChar = nil; pickBtn.text:SetText(CharText()); offset = 0; Paint() end } }
        local lst, meKey = {}, nil
        for key, c in pairs(Inventory().chars or {}) do
            if c.name then lst[#lst + 1] = { key = key, c = c, label = CharDisplay(c) } end
            if not meKey and IsMe(key, c) then meKey = key end
        end
        -- the character you are on, right under "All characters" (white)
        if meKey then
            items[#items + 1] = { text = (pickChar == meKey and "|cff50e050>|r " or "   ") .. "|cffffffffThis character|r",
                tip = CharDisplay(Inventory().chars[meKey]),
                func = function() pickChar = meKey; pickBtn.text:SetText(CharText()); offset = 0; Paint() end }
        end
        items[#items + 1] = { text = "|cff777777----------------|r", disabled = true, func = function() end }
        table.sort(lst, function(a, b) return a.label:lower() < b.label:lower() end)
        for _, e in ipairs(lst) do
            items[#items + 1] = { text = (pickChar == e.key and "|cff50e050>|r " or "   ") .. ClassColored(e.c, e.label),
                func = function() pickChar = e.key; pickBtn.text:SetText(CharText()); offset = 0; Paint() end }
        end
        W.OpenMenu("Character", items)
    end, "Show only what one character holds (bags, bank, mail), with its amount and value. "
        .. "The search then filters by item name. You can also type a character's name into the search.")
    pickBtn:SetPoint("RIGHT", search, "LEFT", -6, 0)
    function P.ShowServer(sid)
        viewSid = sid ~= HomeSid() and sid or nil
        invT, pickChar, offset = nil, nil, 0
        pickBtn.text:SetText(CharText())
        P.RefreshChars()
        P.Refresh()
    end
    pickBtn.text:SetText(CharText())

    search:SetScript("OnTextChanged", function(self)
        local t = self:GetText() or ""
        hintText:SetShown(t == "" and not self:HasFocus())
        clear:SetShown(t ~= "")
        searchText = t:lower()
        searchWords = W.SearchWords(t)
        offset = 0
        Paint()
    end)
    search:SetScript("OnEditFocusGained", function() hintText:Hide() end)
    search:SetScript("OnEditFocusLost", function(self) hintText:SetShown((self:GetText() or "") == "") end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    clear:Hide()

    -- header
    local headY = toolY - 28
    local headBar = CreateFrame("Frame", nil, list)
    headBar:SetPoint("TOPLEFT", 0, headY)
    headBar:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    headBar:SetHeight(20)
    W.Skin(headBar, 0.25, 0, 0, 0, 0)
    local x = 6
    for _, col in ipairs(COLS) do col.x = x; x = x + col.w + 6 end
    heads = {}
    for _, col in ipairs(COLS) do
        local h = CreateFrame("Button", nil, headBar)
        h:SetHeight(20)
        h:SetPoint("LEFT", headBar, "LEFT", col.x + (col.key == "item" and 24 or 0), 0)
        h:SetWidth(col.w - (col.key == "item" and 24 or 0))
        h.text = W.Text(h, 10, W.DIM_A)
        h.text:SetAllPoints()
        h.text:SetJustifyH(col.align)
        h.arrow = h:CreateTexture(nil, "OVERLAY")
        h.arrow:SetSize(9, 8)
        h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        h.arrow:Hide()
        h.col = col
        h:SetScript("OnClick", function()
            if not col.sort then return end
            local o = db()
            if o.sortKey == col.sort then o.sortDesc = not o.sortDesc
            else o.sortKey, o.sortDesc = col.sort, col.sort ~= "item" end
            Paint()
        end)
        h:SetScript("OnEnter", function(self)
            local tip = COL_TIPS[col.key]
            if not tip then return end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(col.head, 1, 1, 1)
            GameTooltip:AddLine(tip, 0.85, 0.85, 0.85, true)
            if col.sort then GameTooltip:AddLine("Click to sort.", 0.6, 0.8, 1) end
            GameTooltip:Show()
        end)
        h:SetScript("OnLeave", GameTooltip_Hide)
        heads[#heads + 1] = h
    end
    -- the sorted column, lightly tinted over the rows (no mouse)
    colTint = CreateFrame("Frame", nil, list)
    colTint:SetFrameLevel(list:GetFrameLevel() + 20)
    colTint:EnableMouse(false)
    colTint.tex = colTint:CreateTexture(nil, "OVERLAY")
    colTint.tex:SetAllPoints()
    colTint:Hide()

    -- rows
    local bodyY = headY - 22
    local body = CreateFrame("Frame", nil, list)
    body:SetPoint("TOPLEFT", 0, bodyY)
    body:SetPoint("BOTTOMRIGHT", 0, 0)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d)
        local before = offset
        offset = offset - d * 3
        if PaintRows then PaintRows() end
        if offset ~= before and GameTooltip:IsShown() then GameTooltip:Hide() end
    end)
    local count = math.floor((list.fixedHeight + bodyY) / ROW_H)
    rows = {}
    for i = 1, count do
        local line = CreateFrame("Button", nil, body)
        line:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        line:SetPoint("RIGHT", body, "RIGHT", 0, 0)
        line:SetHeight(ROW_H)
        line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local stripe = line:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(0, 0, 0, (i % 2 == 0) and 0.2 or 0.1)
        local hl = line:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        local r, g, b = W.Accent()
        hl:SetColorTexture(r, g, b, 0.12)
        line.mark = line:CreateTexture(nil, "ARTWORK")
        line.mark:SetPoint("TOPLEFT")
        line.mark:SetPoint("BOTTOMLEFT")
        line.mark:SetWidth(3)
        line.mark:SetColorTexture(0.25, 0.75, 1, 1)
        -- star
        local star = CreateFrame("Button", nil, line)
        star:SetSize(COLS[1].w, ROW_H)
        star:SetPoint("LEFT", line, "LEFT", COLS[1].x, 0)
        line.star = W.Text(star, 16, 1)
        line.star:SetPoint("CENTER", 0, -3)
        star:SetScript("OnClick", function() if line.id then ToggleFav(line.id) end end)
        star:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine("Favorite", 1, 1, 1)
            GameTooltip:AddLine("Favorites have their own category, can stay on top and can get a price alarm (off by default).", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end)
        star:SetScript("OnLeave", GameTooltip_Hide)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(18, 18)
        line.icon:SetPoint("LEFT", line, "LEFT", COLS[2].x, 0)
        line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        line.cells = {}
        for _, col in ipairs(COLS) do
            if col.key ~= "fav" and col.key ~= "gain" and col.key ~= "trend" then
                local fs = W.Text(line, 11, 1)
                local x0 = col.x + (col.key == "item" and 24 or 0)
                fs:SetPoint("LEFT", line, "LEFT", x0, 0)
                fs:SetWidth(col.w - (col.key == "item" and 24 or 0))
                fs:SetJustifyH(col.align)
                line.cells[col.key] = fs
            end
        end
        -- gain card
        local gc
        for _, col in ipairs(COLS) do if col.key == "gain" then gc = col end end
        local card = CreateFrame("Frame", nil, line)
        card:SetSize(gc.w, ROW_H - 4)
        card:SetPoint("LEFT", line, "LEFT", gc.x, 0)
        W.Skin(card, 0, 0.1)
        card.tint = card:CreateTexture(nil, "BACKGROUND")
        card.tint:SetAllPoints()
        card.value = W.Text(card, 13, 1)
        card.value:SetPoint("LEFT", 6, 0)
        line.card = card
        -- sparkline
        local tc
        for _, col in ipairs(COLS) do if col.key == "trend" then tc = col end end
        local sp = CreateFrame("Frame", nil, line)
        sp:SetSize(tc.w, 18)
        sp:SetPoint("LEFT", line, "LEFT", tc.x, 0)
        sp.bars = {}
        local bw = math.floor(tc.w / SPARK_DAYS) - 1
        for k = 1, SPARK_DAYS do
            local bar = sp:CreateTexture(nil, "ARTWORK")
            bar:SetWidth(bw)
            bar:SetPoint("BOTTOMLEFT", (k - 1) * (bw + 1), 0)
            sp.bars[k] = bar
        end
        line.spark = sp

        line:SetScript("OnEnter", RowTooltip)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:SetScript("OnClick", function(self, button)
            if W.JustClosed(button) then return end
            if not self.id then return end
            if button == "RightButton" then return OpenMenu(self.id) end
            if IsShiftKeyDown() then
                local _, link = C_Item.GetItemInfo(self.id)
                if link then ChatEdit_InsertLink(link) end
            end
        end)
        rows[i] = line
    end
    emptyText = W.Text(body, 13, W.DIM_A)
    emptyText:SetPoint("CENTER")
    emptyText:SetJustifyH("CENTER")
    emptyText:SetWordWrap(true)
end

function ns.BuildBrokerPage(parent, height)
    page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    local side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPLEFT", 8, -8)
    side:SetPoint("BOTTOMLEFT", 8, 8)
    side:SetWidth(SIDEBAR_W)
    W.Skin(side, 0.25, 0.06, 0, 0, 0)
    -- the sidebar scrolls when it is taller than the window
    local area = W.ScrollArea(side)
    area.content:SetWidth(SIDEBAR_W)
    BuildSidebar(area.content)
    area:SetContentHeight(sidebarHeight or 0)
    list = CreateFrame("Frame", nil, page)
    list:SetPoint("TOPLEFT", side, "TOPRIGHT", 8, 0)
    list:SetPoint("BOTTOMRIGHT", -8, 8)
    list.fixedHeight = height - 16
    BuildList()
    ns.SideStrip(page, side, list)
    page:SetScript("OnShow", function()
        invT = nil
        if P.RefreshChars then P.RefreshChars() end
        W.UpdateAll(widgets)
        P.Snapshot()
        P.Refresh()
    end)
    return page
end

-------------------------------------------------------------------------------
-- Events: cheap - only the scan time is compared once a minute; stock and
-- names are re-read only while the tab is open.
-------------------------------------------------------------------------------
-- Before 1.64.0 history, favorite prices and held times were one pot for all
-- servers: they go to the server with most of your characters. Points taken on
-- another server (its scan time, or older than the point before) are left out.
local function MigrateServers()
    local o = db()
    if not (o.snaps or o.lastPrice or o.firstSeen) then return end
    if HomeSid() == "?" then return end
    LearnKeys()
    local count, main = {}, HomeSid()
    for guid in pairs(ns.db.chars) do
        local sid = SidOfGuid(guid)
        if sid then count[sid] = (count[sid] or 0) + 1 end
    end
    for sid, n in pairs(count) do if n > (count[main] or 0) then main = sid end end
    local acc, foreign = Account() or {}, {}
    for sid, s in pairs(o.servers or {}) do
        if sid ~= main and s.nk then
            for _, store in ipairs({ "ahPrices", "marketHistory" }) do
                local h = type(acc[store]) == "table" and acc[store][s.nk]
                if h then
                    if h.time then foreign[h.time] = true end
                    if h.at then foreign[h.at] = true end
                end
            end
        end
    end
    local s, last = Srv(main), 0
    for _, snap in ipairs(o.snaps or {}) do
        if snap.t > last and not foreign[snap.t] then s.snaps[#s.snaps + 1] = snap; last = snap.t end
    end
    for id, p in pairs(o.lastPrice or {}) do s.lastPrice[id] = p end
    for id, t in pairs(o.firstSeen or {}) do s.firstSeen[id] = t end
    if last > 0 then s.lastScan = last end
    o.snaps, o.lastPrice, o.firstSeen, o.session, o.lastScan = nil, nil, nil, nil, nil
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
pcall(ev.RegisterEvent, ev, "BAG_UPDATE_DELAYED")
pcall(ev.RegisterEvent, ev, "AUCTION_HOUSE_CLOSED")
pcall(ev.RegisterEvent, ev, "GET_ITEM_INFO_RECEIVED")
-- Bags changed: stock is read again. Item names arriving only need a repaint,
-- not a new Compute (they come in bursts while the list loads).
local queued, namesQueued = false, false
local function Later(delay)
    if queued then return end
    queued = true
    C_Timer.After(delay, function()
        queued = false
        invT = nil
        P.Refresh()
    end)
end
local function NamesLater()
    if queued or namesQueued then return end
    namesQueued = true
    C_Timer.After(0.5, function()
        namesQueued = false
        if page and page:IsShown() and not queued then Paint() end
    end)
end
ev:SetScript("OnEvent", function(_, event)
    if not ns.db or not ns.db.portfolio then return end
    if event == "PLAYER_LOGIN" then
        -- "Session:" starts now; its value is filled in when the stock is first
        -- worked out (FillSession) - nothing heavy at login
        MigrateServers()
        LearnKeys()
        if HomeSid() ~= "?" then Srv(HomeSid()).session = { t = time(), pending = true } end
        C_Timer.NewTicker(60, function() P.Snapshot() end)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        C_Timer.After(1, P.Snapshot)
    elseif page and page:IsShown() then
        if event == "GET_ITEM_INFO_RECEIVED" then NamesLater() else Later(1) end
    end
end)
