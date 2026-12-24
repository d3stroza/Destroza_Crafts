-- Destroza Crafts - Writs: the planner behind the Writs tab.
--
-- Two goals on one page:
--   Reputation  (Durotar Supply and Logistics / Azeroth Commerce Authority) from
--               Craftsman's Writs, each writ once (one-time quests).
--   Merchant's Favor from filled Waylaid Crates.
--
-- Everything is read at runtime, nothing is copied from another addon:
--   * the writs per profession and the item each writ asks for: Naowh
--     (nf.Market.WRITS, nf.WritRequests), the crates and their fillings: Naowh
--     (nf.WaylaidCrates), every price: Naowh's AH scan (ns.BuyPrice / nf.AuctionPrice)
--   * the writ's quest, its customer and the customer's spot: Naowh's quest
--     database (NaowhForever_DiscoveryData); QuestieDB, when installed, fills the
--     gaps and adds the count and the reputation
--   * what QuestieDB doesn't know is learned in game and kept: the customer's map
--     pin when you accept a writ, your spot when you hand it in, the reputation
--     and the coin pouch it paid, the Favor a crate paid.
local _, ns = ...

local WR = {}
ns.Writs = WR

local TAG = "|cffffd200Destroza Writs:|r "
local AH_CUT = 0.05

-- Patch of 9 Dec 2026: writs are one-time quests (were daily), more reputation
-- and bigger coin pouches, Expert from level 20, Artisan from level 35.
local PATCH_T = 1796774400            -- 2026-12-09 00:00 UTC: what was learned before is old
local TIER_REP = { J = 175, E = 225, A = 300 }
-- coin pouch (copper) until learned: "up to" 1g / 2g 50s / 6g, scaled like the old averages
local TIER_POUCH = { J = 6600, E = 17500, A = 22500 }
local TIER_LEVEL = { J = 1, E = 20, A = 35 }
-- reputation a writ paid -> its tier (old and new values)
local REP_TIER = { { 75, "J" }, { 125, "E" }, { 175, "J" }, { 200, "A" }, { 225, "E" }, { 300, "A" } }
local TIER_NAME = { J = "Journeyman", E = "Expert", A = "Artisan" }

-- Waylaid Crates: Favor by tier, doubled for an uncommon (green) crate; the
-- hand-in also pays half the Favor in silver.
local CRATE_FAVOR = { Apprentice = 5, Journeyman = 10, Expert = 15, Artisan = 20 }

-- Where filled crates are handed in (approximate until you hand one in: then your spot is kept).
local CRATE_CLERK = {
    Horde = { name = "Durotar Supply and Logistics camp", mapName = "The Barrens", x = 42.0, y = 33.0 },
    Alliance = { name = "Azeroth Commerce Authority camp", mapName = "Redridge Mountains", x = 9.7, y = 70.9 },
}

local function db() return ns.db.writs end
local function Naowh() return ns.Naowh() end

-------------------------------------------------------------------------------
-- Maps by name (so no map IDs need shipping)
-------------------------------------------------------------------------------
local mapByName
local function MapID(name)
    if not name then return end
    if not mapByName then
        mapByName = {}
        local function Walk(id, depth)
            local info = C_Map.GetMapInfo(id)
            if not info or depth > 4 then return end
            if info.name and not mapByName[info.name] and info.mapType and info.mapType >= 3 then
                mapByName[info.name] = id
            end
            for _, child in ipairs(C_Map.GetMapChildrenInfo(id) or {}) do Walk(child.mapID, depth + 1) end
        end
        pcall(Walk, 947, 0)   -- Azeroth
        pcall(Walk, 946, 0)   -- Cosmic
    end
    return mapByName[name]
end
WR.MapID = MapID

function WR.ZoneName(map)
    local info = map and C_Map.GetMapInfo(map)
    return info and info.name or "?"
end

-------------------------------------------------------------------------------
-- QuestieDB (optional)
-------------------------------------------------------------------------------
local function Q()
    local lib = rawget(_G, "LibQuestieDB")
    if lib and lib.Quest and lib.Npc and lib.Item then return lib end
end

local areaToMap
local function AreaToUiMap(area)
    local lib = Q()
    if not lib then return end
    if areaToMap == nil then
        areaToMap = false
        local ok, mod = pcall(function() return lib.Support and lib.Support.Get and lib.Support.Get("ZoneDB") end)
        local t = ok and mod and mod.private and mod.private.areaIdToUiMapId
        if type(t) == "table" then areaToMap = t end
    end
    return areaToMap and areaToMap[area]
end

local function SafeGet(entity, id, key)
    local ok, v = pcall(entity.Get, id, key)
    if ok then return v end
end

-- The quest a writ starts, its customer and spot, the count and the reputation.
local function FromQuestie(writ)
    local lib = Q()
    if not lib then return end
    local quest = SafeGet(lib.Item, writ, "startQuest")
    if not quest then return end
    local out = { quest = quest }
    local fin = SafeGet(lib.Quest, quest, "finishedBy")
    local npc = fin and fin[1] and fin[1][1]
    if npc then
        out.npcID = npc
        out.npc = SafeGet(lib.Npc, npc, "name")
        local spawns = SafeGet(lib.Npc, npc, "spawns")
        if type(spawns) == "table" then
            for area, list in pairs(spawns) do
                local map = AreaToUiMap(area)
                local p = list and list[1]
                if map and p and p[1] and p[1] > 0 then
                    out.map, out.x, out.y = map, p[1], p[2]
                    break
                end
            end
        end
    end
    local obj = SafeGet(lib.Quest, quest, "objectives")
    if type(obj) == "table" and type(obj[3]) == "table" then
        for _, o in ipairs(obj[3]) do
            -- QuestieDB for Forever has 0 as the count of writ objectives: unknown, so 1
            if o[1] ~= writ then out.item, out.count = o[1], math.max(1, tonumber(o[3]) or 1) end
        end
    end
    local rep = SafeGet(lib.Quest, quest, "reputationReward")
    if type(rep) == "table" and rep[1] and tonumber(rep[1][2]) and rep[1][2] > 0 and rep[1][2] < 1000 then
        out.rep = rep[1][2]
    end
    return out
end

-------------------------------------------------------------------------------
-- Naowh's quest database (NaowhForever_DiscoveryData, load-on-demand)
--   D.Items[itemID]  = { questID, objective, ... }  quests that ask for the item
--   D.HandIns[quest] = { npc, uiMapID, x, y }
-------------------------------------------------------------------------------
local naowhQuests
local function NaowhQuests()
    if naowhQuests ~= nil then return naowhQuests or nil end
    naowhQuests = false
    local nf = Naowh()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("NaowhForever_DiscoveryData")
    if not loaded and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "NaowhForever_DiscoveryData") end
    local D = nf and rawget(nf, "CompletoQuestData") or (nf and nf.CompletoQuestData)
    local ok, items, hand = pcall(function() return D.Items, D.HandIns end)
    if ok and type(items) == "table" and type(hand) == "table" then
        naowhQuests = { items = items, hand = hand }
    end
    return naowhQuests or nil
end

local function FromNaowh(writ)
    local D = NaowhQuests()
    local entry = D and D.items[writ]
    local quest = entry and entry[1]
    if not quest then return end
    local out = { quest = quest }
    local h = D.hand[quest]
    if h then out.npc, out.map, out.x, out.y = h[1], h[2], h[3], h[4] end
    return out
end

-------------------------------------------------------------------------------
-- The writs
-------------------------------------------------------------------------------
local writs        -- [writID] = info
local writByQuest = {}

local function Tier(info)
    local name = C_Item.GetItemNameByID(info.id)
    -- Not in the writ's name: by the reputation it paid or QuestieDB's,
    -- else guessed from the requested item's level.
    local rep = info.repLearned and info.repLearned / (info.learnedBonus or 1) or info.repQuestie
    if rep then
        local best, bestD
        for _, e in ipairs(REP_TIER) do
            local d = math.abs(rep - e[1])
            if not bestD or d < bestD then best, bestD = e[2], d end
        end
        return best
    end
    local lvl = info.item and select(4, C_Item.GetItemInfo(info.item))
    if lvl then
        if lvl >= 50 then return "A" elseif lvl >= 35 then return "E" end
        return "J"
    end
    return "J", name
end

local function BuildWrits()
    local nf = Naowh()
    local list = nf and nf.Market and nf.Market.WRITS
    local requests = nf and nf.WritRequests
    if not list then return nil end
    writs = {}
    wipe(writByQuest)
    for profID, ids in pairs(list) do
        for _, id in ipairs(ids) do
            local info = writs[id]
            if not info then
                info = { id = id, profs = {} }
                writs[id] = info
                info.item = requests and requests[id]
                -- Naowh first (quest, customer and spot), QuestieDB fills what's missing
                -- (and is the only one with counts and reputation).
                local nd = FromNaowh(id)
                if nd then
                    info.quest = nd.quest
                    info.npc, info.map, info.x, info.y = nd.npc, nd.map, nd.x, nd.y
                    info.source = nd.map and "naowh" or nil
                end
                local qd = FromQuestie(id)
                if qd then
                    info.quest = info.quest or qd.quest
                    if not info.map and qd.map then
                        info.npc, info.map, info.x, info.y = qd.npc, qd.map, qd.x, qd.y
                        info.source = "questie"
                    end
                    info.npc = info.npc or qd.npc
                    info.item = info.item or qd.item
                    info.count = qd.count
                    info.repQuestie = qd.rep
                end
                if info.quest then writByQuest[info.quest] = id end
            end
            info.profs[#info.profs + 1] = profID
        end
    end
    -- What you learned in game wins.
    for id, l in pairs(db().learned) do
        local info = writs[id]
        if info then
            if l.npc then info.npc = l.npc end
            if l.map and l.x and (l.handedIn or not info.map) then
                info.map, info.x, info.y, info.source = l.map, l.x, l.y, "learned"
            end
            if l.count then info.count = l.count end
            if l.rep then
                info.repLearned = l.rep
                info.learnedBonus = l.learnedBonus
                info.repNew = (l.repT or 0) >= PATCH_T   -- paid after the patch: the real new value
            end
            if l.quest then info.quest = l.quest; writByQuest[l.quest] = id end
        end
    end
    return writs
end

function WR.All()
    return writs or BuildWrits() or {}
end

function WR.Invalidate() writs = nil end

local function Diplomat() return 1 + ns.Legacy.Get("diplomat") * 0.02 end

function WR.Rep(info)
    -- only a hand-in after the patch tells the new value; older ones (and
    -- QuestieDB) only tell the tier
    local base = info.repNew and info.repLearned / (info.learnedBonus or 1) or nil
    local tier = Tier(info)
    return math.floor((base or TIER_REP[tier]) * Diplomat() + 0.5), base == nil
end

-- Expert writs need level 20, Artisan level 35 (patch of 9 Dec 2026).
function WR.LevelOK(info)
    return (UnitLevel("player") or 1) >= (TIER_LEVEL[(Tier(info))] or 1)
end

local function PouchesAfterPatch()
    -- coin pouches learned before the patch were smaller: forget them once
    local s = db()
    if (s.pouchPatch or 0) < PATCH_T then s.pouch = {}; s.pouchPatch = PATCH_T end
end

function WR.Pouch(info)
    PouchesAfterPatch()
    local tier = Tier(info)
    local p = db().pouch[tier]
    return p and p.n > 0 and math.floor(p.sum / p.n) or TIER_POUCH[tier], tier
end

function WR.TierName(info) return TIER_NAME[(Tier(info))] end

-------------------------------------------------------------------------------
-- Done: since the patch of 9 Dec 2026 each writ is a one-time quest (per character)
-------------------------------------------------------------------------------
local function LastReset()
    local left = GetQuestResetTime and GetQuestResetTime()
    if not left and C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset then
        left = C_DateAndTime.GetSecondsUntilDailyReset()
    end
    return GetServerTime() + (left or 0) - 86400
end

local function Char()
    local guid = UnitGUID("player")
    db().chars[guid] = db().chars[guid] or { done = {} }
    return db().chars[guid]
end

local function QuestDone(quest)
    if not quest then return false end
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(quest) and true or false end
    if IsQuestFlaggedCompleted then return IsQuestFlaggedCompleted(quest) and true or false end
    return false
end

-- Handed in for good: the game marks the quest done, or you handed it in since the patch.
function WR.Done(id)
    local t = Char().done[id]
    if t and t >= PATCH_T then return true end
    local info = (writs or WR.All())[id]
    return QuestDone(info and info.quest)
end
WR.DoneToday = WR.Done   -- old name, still used in places

-------------------------------------------------------------------------------
-- What you have: writs in the bags, accepted writs, requested items
-------------------------------------------------------------------------------
-- Items with a random suffix ("Green Lens of Arcane Wrath") are asked for by
-- their base name ("Green Lens"). GetItemCount(id) may miss them when the
-- variant has its own item ID, so the bags are also read by name: every item
-- called "<base name> of ..." with another ID counts too.
local bagNames -- [full name] = { [itemID] = count }, rebuilt after bag changes
local function BagNames()
    if bagNames then return bagNames end
    bagNames = {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return bagNames end
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, last do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local name = info and info.hyperlink and info.hyperlink:match("|h%[(.-)%]|h")
            if name and info.itemID then
                local t = bagNames[name] or {}
                bagNames[name] = t
                t[info.itemID] = (t[info.itemID] or 0) + (info.stackCount or 1)
            end
        end
    end
    return bagNames
end

local function SuffixCount(id)
    local base = C_Item.GetItemNameByID(id)
    if not base then return 0 end
    local prefix, n = base .. " of ", 0
    for name, ids in pairs(BagNames()) do
        if name:sub(1, #prefix) == prefix then
            for itemID, c in pairs(ids) do
                if itemID ~= id then n = n + c end
            end
        end
    end
    return n
end

local function Count(id)
    if not id then return 0 end
    return (C_Item.GetItemCount(id, false) or 0) + SuffixCount(id)
end

local function InLog()
    local out = {}
    local n = C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID then
            local id = writByQuest[info.questID]
            if not id and info.title and info.title:find("^Craftsman's Writ") then
                for wid, w in pairs(WR.All()) do
                    if C_Item.GetItemNameByID(wid) == info.title then id = wid; w.quest = info.questID; writByQuest[info.questID] = wid end
                end
            end
            if id then out[id] = info.questID end
        end
    end
    return out
end
WR.InLog = InLog

-------------------------------------------------------------------------------
-- Prices
-------------------------------------------------------------------------------
local function AH(id)
    local nf = Naowh()
    local p = nf and nf.AuctionPrice and nf.AuctionPrice(id)
    local n = nf and nf.AuctionListed and nf.AuctionListed(id)
    return p, n
end

-- What getting the requested item costs: from the bags (free), the AH/merchant,
-- or crafting it from reagents if this character knows the recipe and it is cheaper.
local craftMemo = {}
local function CraftCost(item)
    if craftMemo[item] ~= nil then return craftMemo[item] or nil end
    craftMemo[item] = false
    local nf = Naowh()
    for profID in pairs(ns.skills or {}) do
        local data = nf.RecipeData and nf.RecipeData[profID]
        for _, r in ipairs(data and data.recipes or {}) do
            if r.item == item and ns.Known(r.spell) then
                local reag = nf.Professions.RecipeReagents[r.spell]
                if reag then
                    local cost = 0
                    for i = 1, #reag, 2 do
                        local each = ns.BuyPrice(reag[i])
                        if not each then cost = nil break end
                        cost = cost + each * (reag[i + 1] or 1)
                    end
                    if cost then
                        cost = cost / (reag.made or 1)
                        if not craftMemo[item] or cost < craftMemo[item] then craftMemo[item] = cost end
                    end
                end
            end
        end
    end
    return craftMemo[item] or nil
end

function WR.ItemCost(item, need, useBags)
    if not item then return nil end
    need = math.max(1, tonumber(need) or 1)
    local have = useBags and Count(item) or 0
    local buy = math.max(0, need - have)
    if buy == 0 then return 0, 0, "bags" end
    local each, from = ns.BuyPrice(item)
    local how = from
    if db().craftOwn then
        local c = CraftCost(item)
        if c and (not each or c < each) then each, how = c, "craft" end
    end
    if not each then return nil, buy end
    return each * buy, buy, how
end

-------------------------------------------------------------------------------
-- Candidates for a reputation plan
-------------------------------------------------------------------------------
-- One entry per writ you could still hand in (one-time quests).
function WR.Candidates()
    wipe(craftMemo)
    local s = db()
    local logged = InLog()
    local out, why = {}, { done = 0, level = 0, noPrice = 0, noCustomer = 0 }
    for id, info in pairs(WR.All()) do
        if WR.Done(id) then
            why.done = why.done + 1
        elseif not WR.LevelOK(info) then
            why.level = why.level + 1
        else
            local own = Count(id) > 0 or logged[id]
            local need = math.max(1, info.count or 1)
            local itemCost, buyItems, how = WR.ItemCost(info.item, need, s.useBags)
            local writCost, listed = 0, nil
            if not own then
                writCost, listed = AH(id)
                if not writCost or (listed and listed < 1) then writCost = nil end
            end
            if writCost and itemCost then
                local rep, guessed = WR.Rep(info)
                local pouch = WR.Pouch(info)
                local cost = writCost + itemCost
                local net = cost - (s.countPouch and pouch or 0)
                out[#out + 1] = { id = id, info = info, own = own and true or false, logged = logged[id],
                    writCost = writCost, itemCost = itemCost, buyItems = buyItems, how = how, cost = cost,
                    net = net, rep = rep, repGuess = guessed, pouch = pouch,
                    stop = info.npc or (info.map and ("zone:" .. info.map)) or ("?" .. id) }
                if not info.map then why.noCustomer = why.noCustomer + 1 end
            else
                why.noPrice = why.noPrice + 1
            end
        end
    end
    return out, why
end

-------------------------------------------------------------------------------
-- Travel estimate (no route data: straight lines on the continent, flights assumed)
-------------------------------------------------------------------------------
local function WorldPos(map, x, y)
    if not (map and x and y and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))
    if ok and cont and pos then
        local px, py = pos:GetXY()
        return cont, px, py
    end
end
WR.WorldPos = WorldPos

local function PlayerWorld()
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return end
    local x, y = pos:GetXY()
    return WorldPos(map, x * 100, y * 100)
end

-- Frequent Flier (Legacy talent): flights 20% faster and half price.
function WR.FrequentFlier() return ns.Legacy.Get("frequentFlier") > 0 end
local function FlightSpeed() return WR.FrequentFlier() and 1.2 or 1 end

-- What the flights to one stop cost (your estimate; Frequent Flier halves it).
function WR.FlightCost()
    if not db().countFlights then return 0 end
    return (db().flightCost or 0) * (WR.FrequentFlier() and 0.5 or 1)
end

-- Minutes for a stop: the flight (faster with Frequent Flier) plus ~2 minutes
-- on the ground; another continent adds a boat or zeppelin.
local RIDE = 2
local function LegMinutes(fromCont, fx, fy, toCont, tx, ty)
    local flight = math.max(1, db().stopMinutes - RIDE) / FlightSpeed()
    if not (fromCont and toCont) then return flight + RIDE end
    if fromCont ~= toCont then return flight + RIDE + 8 end
    local yards = math.sqrt((fx - tx) ^ 2 + (fy - ty) ^ 2)
    -- ~1 minute of flight per 600 yards, at most a bit over a normal stop.
    local f = math.min(flight * 1.6, yards / 600 / FlightSpeed())
    return math.max(RIDE, f + RIDE)
end

-- Order stops: this continent first, nearest next each time.
function WR.OrderStops(stops)
    local cont, px, py = PlayerWorld()
    local left = {}
    for _, st in ipairs(stops) do
        st.cont, st.wx, st.wy = WorldPos(st.map, st.x, st.y)
        left[#left + 1] = st
    end
    local ordered, minutes = {}, 0
    while #left > 0 do
        local best, bestD, bestI
        for i, st in ipairs(left) do
            local d
            if st.cont and cont and st.cont == cont and px then
                d = (st.wx - px) ^ 2 + (st.wy - py) ^ 2
            elseif st.cont and cont then
                d = 1e12 + (st.wx or 0) ^ 2   -- other continent: after this one
            else
                d = 1e13                      -- unknown spot: last
            end
            if not bestD or d < bestD then best, bestD, bestI = st, d, i end
        end
        minutes = minutes + LegMinutes(cont, px, py, best.cont, best.wx, best.wy)
        if best.cont then cont, px, py = best.cont, best.wx, best.wy end
        ordered[#ordered + 1] = best
        table.remove(left, bestI)
    end
    return ordered, minutes
end

-------------------------------------------------------------------------------
-- One-time quests at the supply camp (patch of 9 Dec 2026), Dokimi / Marcy Baker:
--   "You're Hired!" (after "Shipping Label"): 3 stocked Waylaid Crates ->
--       3000 rep, 25 Merchant's Favor, a Sealed Journeyman Writ
--   "Special Deliveries" (after "You're Hired!"): fulfil 3 Craftsman's Writs
--       (counted since the patch, also before you have the quest) ->
--       4000 rep, 30 Merchant's Favor, a Sealed Writ of your choice
-- Their quest IDs are not known yet: they are learned by name when you accept
-- or hand them in. Until then a quest counts as open.
-------------------------------------------------------------------------------
local QUESTS = {
    { key = "hired",   title = "You're Hired!",      rep = 3000, favor = 25, crates = 3, after = "label",
      reward = "Sealed Journeyman Writ" },
    { key = "special", title = "Special Deliveries", rep = 4000, favor = 30, writs = 3,  after = "hired",
      reward = "Sealed Writ of your choice" },
}
WR.QUESTS = QUESTS
local function Plain(t) return (t or ""):gsub("[\226\128\153'`]", ""):lower() end

local function QuestKey(questID)
    local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
    if not title then return end
    local p = Plain(title)
    for _, q in ipairs(QUESTS) do
        if p == Plain(q.title) then return q.key end
    end
end

-- "done", "log" (accepted) or "open"
function WR.QuestState(key)
    local c = Char()
    c.quests = c.quests or {}
    if c.quests[key] then return "done" end
    local id = db().questIDs and db().questIDs[key]
    if id then
        if QuestDone(id) then c.quests[key] = GetServerTime(); return "done" end
        if C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id) then return "log" end
    end
    return "open"
end

-- Writs fulfilled since the patch (they count for Special Deliveries).
function WR.WritsSincePatch()
    local n = 0
    for _, t in pairs(Char().done) do if t >= PATCH_T then n = n + 1 end end
    return n
end

-- "Shipping Label" gave the first Merchant's Favor: Favor known = done.
local function LabelDone()
    local f = WR.Favor()
    return (f and f > 0) or WR.QuestState("hired") ~= "open"
end

-- The quests a plan can still use, with what they need.
function WR.QuestBonuses()
    local out = {}
    local hiredOpen = WR.QuestState("hired") ~= "done"
    for _, q in ipairs(QUESTS) do
        if WR.QuestState(q.key) ~= "done" then
            local ok = true
            if q.after == "label" then ok = LabelDone() end
            if q.after == "hired" and hiredOpen and not LabelDone() then ok = false end
            if ok then
                local b = { q = q, key = q.key, rep = math.floor(q.rep * Diplomat() + 0.5), cost = 0 }
                if q.crates then
                    -- the cheapest crate to stock, three times
                    local rows = WR.CrateOverview()
                    local row = rows and rows[1]
                    if not (row and row.cost) then b = nil else
                        local useBags = db().useBags
                        local crateBuy = math.max(0, q.crates - (useBags and Count(row.crate) or 0))
                        local itemBuy = row.item and math.max(0, q.crates * row.need - (useBags and Count(row.item) or 0)) or 0
                        local each = row.fill and row.fill.each or 0
                        b.crate, b.item, b.need = row.crate, row.item, row.need
                        b.crateBuy, b.itemBuy = crateBuy, itemBuy
                        b.cost = crateBuy * (row.crateEach or 0) + itemBuy * each
                    end
                end
                if b and q.writs then
                    b.writsLeft = math.max(0, q.writs - WR.WritsSincePatch())
                end
                if b then out[#out + 1] = b end
            end
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- Reputation plans: Cheapest, Optimized, Fastest
-------------------------------------------------------------------------------
local function Stops(picks)
    local byKey, list = {}, {}
    for _, c in ipairs(picks) do
        local st = byKey[c.stop]
        if not st then
            st = { key = c.stop, npc = c.info.npc, map = c.info.map, x = c.info.x, y = c.info.y, writs = {}, rep = 0, cost = 0 }
            byKey[c.stop] = st
            list[#list + 1] = st
        end
        st.writs[#st.writs + 1] = c
        st.rep = st.rep + c.rep
        st.cost = st.cost + c.cost
    end
    return list
end

local function Summ(name, picks, quests)
    local stops = Stops(picks)
    local ordered, minutes = WR.OrderStops(stops)
    local rep, cost, pouch, buy = 0, 0, 0, 0
    for _, c in ipairs(picks) do
        rep, cost, pouch = rep + c.rep, cost + c.cost, pouch + c.pouch
        if not c.own then buy = buy + 1 end
        if c.buyItems and c.buyItems > 0 then buy = buy + 1 end
    end
    local flights = #ordered * WR.FlightCost()
    cost = cost + flights
    -- one-time quests at the supply camp: their rep, the crates they need, one more stop
    for _, b in ipairs(quests or {}) do
        rep, cost = rep + b.rep, cost + b.cost
        if (b.crateBuy or 0) + (b.itemBuy or 0) > 0 then buy = buy + 1 end
    end
    if quests and #quests > 0 then
        minutes = minutes + (db().stopMinutes or 5)
        cost = cost + WR.FlightCost()
        flights = flights + WR.FlightCost()
    end
    return { name = name, picks = picks, stops = ordered, rep = rep, cost = cost, pouch = pouch, flights = flights,
        net = pouch - cost, minutes = minutes + (buy > 0 and 3 or 0), writs = #picks, quests = quests or {} }
end

-- Writs you hold with the item already in the bags are always in.
local function Free(c) return c.own and c.itemCost == 0 end

local function Cheapest(cands, target)
    table.sort(cands, function(a, b)
        local fa, fb = Free(a), Free(b)
        if fa ~= fb then return fa end
        local ra, rb = a.net / a.rep, b.net / b.rep
        if ra ~= rb then return ra < rb end
        return a.id < b.id
    end)
    local picks, rep = {}, 0
    for _, c in ipairs(cands) do
        if not target or rep < target or Free(c) then
            picks[#picks + 1] = c
            rep = rep + c.rep
        end
    end
    return picks
end

-- Fewest stops: whole customers, the most reputation per stop first.
local function Fastest(cands, target)
    local stops = Stops(cands)
    for _, st in ipairs(stops) do
        table.sort(st.writs, function(a, b) return a.net / a.rep < b.net / b.rep end)
    end
    local cont = PlayerWorld()
    table.sort(stops, function(a, b)
        local ca, cb = WorldPos(a.map, a.x, a.y), WorldPos(b.map, b.x, b.y)
        local ha, hb = ca == cont, cb == cont
        if ha ~= hb then return ha end
        if a.rep ~= b.rep then return a.rep > b.rep end
        return a.cost < b.cost
    end)
    local picks, rep = {}, 0
    for _, st in ipairs(stops) do
        if target and rep >= target then break end
        for _, c in ipairs(st.writs) do
            if target and rep >= target then break end
            picks[#picks + 1] = c
            rep = rep + c.rep
        end
    end
    -- Free writs ride along wherever they are.
    for _, c in ipairs(cands) do
        local inPlan = false
        for _, p in ipairs(picks) do if p == c then inPlan = true break end end
        if not inPlan and Free(c) then picks[#picks + 1] = c end
    end
    return picks
end

-- Cheapest, but a stop is worth `stopValue` copper: a customer is only visited
-- when what its writs save over the alternatives pays for the trip.
local function Optimized(cands, target)
    local value = db().stopValue + WR.FlightCost()
    local stops = Stops(cands)
    for _, st in ipairs(stops) do
        table.sort(st.writs, function(a, b) return a.net / a.rep < b.net / b.rep end)
    end
    local picks, rep, visited = {}, 0, {}
    local guard = 0
    while (not target or rep < target) and guard < 400 do
        guard = guard + 1
        local bestScore, bestStop
        for _, st in ipairs(stops) do
            local nextWrit
            for _, c in ipairs(st.writs) do if not c.picked then nextWrit = c break end end
            if nextWrit then
                local extra = visited[st.key] and 0 or value
                local score = (nextWrit.net + extra) / nextWrit.rep
                if not bestScore or score < bestScore then bestScore, bestStop = score, st end
            end
        end
        if not bestStop then break end
        -- Once at a customer, take every writ there that beats a new stop's price.
        visited[bestStop.key] = true
        for _, c in ipairs(bestStop.writs) do
            if not c.picked and (c.net / c.rep <= bestScore or Free(c)) and (not target or rep < target) then
                c.picked = true
                picks[#picks + 1] = c
                rep = rep + c.rep
            end
        end
        if not target then
            -- no target: only what you have
            break
        end
    end
    for _, c in ipairs(cands) do
        if Free(c) and not c.picked then c.picked = true; picks[#picks + 1] = c end
        c.picked = nil
    end
    return picks
end

-- Special Deliveries needs N fulfilled writs: top a plan up with the cheapest
-- writs it does not have yet.
local function TopUp(picks, cands, n)
    if #picks >= n then return picks end
    local inPlan = {}
    for _, p in ipairs(picks) do inPlan[p] = true end
    local rest = {}
    for _, c in ipairs(cands) do if not inPlan[c] then rest[#rest + 1] = c end end
    table.sort(rest, function(a, b) return a.net < b.net end)
    for _, c in ipairs(rest) do
        if #picks >= n then break end
        picks[#picks + 1] = c
    end
    return picks
end

function WR.PlanRep(target)
    local cands, why = WR.Candidates()
    if not target or target <= 0 then
        -- Only what you have: every writ you hold.
        local mine = {}
        for _, c in ipairs(cands) do if c.own then mine[#mine + 1] = c end end
        local p = Summ("Your writs", mine)
        return { p }, why
    end
    -- the one-time quests come first: far more rep for far less gold than writs
    local quests = WR.QuestBonuses()
    local questRep, needWrits = 0, 0
    for _, b in ipairs(quests) do
        questRep = questRep + b.rep
        if b.writsLeft then needWrits = b.writsLeft end
    end
    local rest = math.max(0, target - questRep)
    local copy = function() local t = {} for i, c in ipairs(cands) do t[i] = c end return t end
    local function Make(name, algo)
        local picks = algo(copy(), rest > 0 and rest or 0)
        if needWrits > 0 then picks = TopUp(picks, cands, needWrits) end
        -- Special Deliveries only counts when the plan fulfils enough writs
        local use = {}
        for _, b in ipairs(quests) do
            if not b.writsLeft or #picks >= b.writsLeft then use[#use + 1] = b end
        end
        return Summ(name, picks, use)
    end
    local plans = {
        Make("Cheapest", Cheapest),
        Make("Optimized", Optimized),
        Make("Fastest", Fastest),
    }
    local reach = questRep
    for _, c in ipairs(cands) do reach = reach + c.rep end
    why.reach = reach
    return plans, why
end

-------------------------------------------------------------------------------
-- Merchant's Favor: the cheapest crates
-------------------------------------------------------------------------------
local function CrateFavor(id)
    local name = C_Item.GetItemNameByID(id)
    if not name then
        -- not loaded yet: plan again once it is
        WR.Name(id)
        WR.needReplan = true
        return
    end
    -- the tier word can follow another word ("Waylaid Crate: Earthly Expert Herbs")
    local tier, base
    for word in name:gmatch("%a+") do
        if CRATE_FAVOR[word] then tier, base = word, CRATE_FAVOR[word]; break end
    end
    if not base then return end
    local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id) or 1
    local learned = db().crateFavor[id]
    local favor = learned or (quality and quality >= 2 and base * 2 or base)
    return favor, favor * 50, tier, learned == nil
end
WR.CrateFavor = CrateFavor

-- Every crate: its cheapest filling, what it costs (crate + filling, from the
-- bags when that option is on, else the AH or a vendor) and the Favor it pays.
function WR.CrateOverview()
    WR.needReplan = false
    local nf = Naowh()
    local crates = nf and nf.WaylaidCrates
    if not crates then return nil, "Naowh's Waylaid Crate data is not loaded." end
    local useBags = db().useBags
    local function Have(id) return useBags and Count(id) or 0 end
    local out = {}
    for crate, bundles in pairs(crates) do
        local favor, silver, tier, guess = CrateFavor(crate)
        if favor then
            local row = { crate = crate, favor = favor, silver = silver, tier = tier, guess = guess, fills = {} }
            local crateCost, crateBuy = 0, 0
            if Have(crate) == 0 then
                local each, _, n = ns.BuyPrice(crate)
                crateCost, crateBuy, row.listed = each, 1, n
                row.crateEach = each
            else
                row.inBags = true
            end
            for _, b in ipairs(bundles) do
                local item, need = b[1], b[2]
                local buy = math.max(0, need - Have(item))
                local each = ns.BuyPrice(item)
                local fill = { item = item, need = need, buy = buy, each = each,
                    cost = buy == 0 and 0 or each and each * buy }
                row.fills[#row.fills + 1] = fill
                if fill.cost and (not row.fill or fill.cost < row.fill.cost) then row.fill = fill end
            end
            local f = row.fill or row.fills[1]
            row.item, row.need = f and f.item, f and f.need
            row.crateBuy, row.itemBuy = crateBuy, f and f.buy or 0
            if crateCost and row.fill then
                row.cost = crateCost + row.fill.cost
                row.per = (row.cost - silver) / favor
            end
            out[#out + 1] = row
        end
    end
    table.sort(out, function(a, b)
        if (a.per ~= nil) ~= (b.per ~= nil) then return a.per ~= nil end
        if a.per and a.per ~= b.per then return a.per < b.per end
        return a.crate < b.crate
    end)
    return out
end

-- How many of a crate (with its cheapest filling) reach a Favor total:
-- counted from the Favor you have when it is known, the bags used first (option).
function WR.CratesFor(row, want)
    local have = WR.Favor()
    local gain = math.max(0, (want or 0) - (have or 0))
    local n = math.ceil(gain / row.favor)
    local useBags = db().useBags
    local crateBuy = math.max(0, n - (useBags and Count(row.crate) or 0))
    local itemBuy = row.item and math.max(0, n * row.need - (useBags and Count(row.item) or 0)) or 0
    local each = row.fill and row.fill.each
    local cost = (row.crateEach and each) and (crateBuy * row.crateEach + itemBuy * each) or nil
    return { crate = row.crate, item = row.item, n = n, crateBuy = crateBuy, itemBuy = itemBuy,
        cost = cost, back = n * row.silver, have = have }
end

-------------------------------------------------------------------------------
-- Standing and currency
-------------------------------------------------------------------------------
local FACTION_NAMES = { "Durotar Supply and Logistics", "Azeroth Commerce Authority" }

local function IsSupplyFaction(name)
    for _, want in ipairs(FACTION_NAMES) do if name == want then return true end end
end

-- The faction only gets into the reputation list with the first reputation you
-- earn. Not in there: you are at the start, Neutral 0. A collapsed header can
-- hide it as well, so that case is flagged for the UI (maybeHidden).
local function StartStanding(maybeHidden)
    return { name = FACTION_NAMES[UnitFactionGroup("player") == "Alliance" and 2 or 1], standing = 4,
        label = _G["FACTION_STANDING_LABEL4"] or "Neutral", value = 0, low = 0, high = 3000, toNext = 3000,
        assumed = true, maybeHidden = maybeHidden }
end

local function FromFactionData(d)
    local low, high, value = d.currentReactionThreshold or 0, d.nextReactionThreshold or 0, d.currentStanding or 0
    return { name = d.name, standing = d.reaction, label = _G["FACTION_STANDING_LABEL" .. (d.reaction or 4)],
        value = value, low = low, high = high, toNext = high > value and (high - value) or nil }
end

function WR.Standing()
    local collapsed = false
    -- Forever has the modern reputation API (C_Reputation); the old one as a fallback.
    local R = C_Reputation
    if R and R.GetNumFactions and R.GetFactionDataByIndex then
        for i = 1, R.GetNumFactions() or 0 do
            local d = R.GetFactionDataByIndex(i)
            if d and IsSupplyFaction(d.name) then
                -- remembered, so it is still found under a collapsed header
                if d.factionID then
                    db().supplyFactionIDs = db().supplyFactionIDs or {}
                    db().supplyFactionIDs[d.name] = d.factionID
                end
                return FromFactionData(d)
            end
            if d and d.isHeader and d.isCollapsed then collapsed = true end
        end
        local id = (db().supplyFactionIDs or {})[StartStanding().name]
        local d = id and R.GetFactionDataByID and R.GetFactionDataByID(id)
        if d and IsSupplyFaction(d.name) and (d.reaction or 0) >= 1 then return FromFactionData(d) end
        return StartStanding(collapsed and not id)
    end
    if not (GetNumFactions and GetFactionInfo) then return StartStanding() end
    for i = 1, GetNumFactions() do
        local name, _, standing, low, high, value, _, _, isHeader, isCollapsed = GetFactionInfo(i)
        if IsSupplyFaction(name) then
            return { name = name, standing = standing, label = _G["FACTION_STANDING_LABEL" .. (standing or 4)],
                value = value, low = low, high = high, toNext = high and value and (high - value) }
        end
        if isHeader and isCollapsed then collapsed = true end
    end
    return StartStanding(collapsed)
end

-- Reputation still missing to reach a standing (5 Friendly .. 8 Exalted).
-- From the start of your current standing, so it works whether the game gives
-- the values absolute or per standing.
local STANDING_START = { [1] = -42000, [2] = -6000, [3] = -3000, [4] = 0, [5] = 3000, [6] = 9000, [7] = 21000, [8] = 42000 }
function WR.RepTo(target, st)
    st = st or WR.Standing()
    if not (st and st.standing and STANDING_START[target] and STANDING_START[st.standing]) then return nil end
    if target <= st.standing then return 0 end
    local into = (st.value or 0) - (st.low or 0)
    return math.max(0, STANDING_START[target] - STANDING_START[st.standing] - into)
end

-- The planning target: a standing picked in the dropdown (worked out anew each
-- time from your current reputation), else the number typed in.
function WR.TargetRep()
    local s = db()
    if s.targetStanding then
        local n = WR.RepTo(s.targetStanding)
        if n then return n end
    end
    return tonumber(s.target) or 0
end

-- Merchant's Favor is currency 3402 on Forever. Asked by ID: the currency
-- list only names what is under an open header. The list stays a fallback.
local FAVOR_CURRENCY = 3402
function WR.Favor()
    if not C_CurrencyInfo then return end
    for _, id in ipairs({ db().favorCurrency or FAVOR_CURRENCY, FAVOR_CURRENCY }) do
        local info = C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(id)
        if info and info.name and info.name ~= "" then return info.quantity or 0 end
    end
    local size = C_CurrencyInfo.GetCurrencyListSize and C_CurrencyInfo.GetCurrencyListSize() or 0
    for i = 1, size do
        local info = C_CurrencyInfo.GetCurrencyListInfo(i)
        if info and info.name == "Merchant's Favor" then
            db().favorCurrency = info.currencyID or info.currencyTypesID or db().favorCurrency
            return info.quantity
        end
    end
end

function WR.Clerk()
    local faction = UnitFactionGroup("player")
    local base = CRATE_CLERK[faction] or CRATE_CLERK.Horde
    local learned = db().clerk[faction]
    if learned then return learned end
    return { name = base.name, map = MapID(base.mapName), x = base.x, y = base.y, approx = true }
end

-------------------------------------------------------------------------------
-- Learning as you play
-------------------------------------------------------------------------------
local function Learned(id)
    db().learned[id] = db().learned[id] or {}
    return db().learned[id]
end

local function PlayerSpot()
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return end
    local x, y = pos:GetXY()
    return map, math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10
end

-- On accepting a writ: its quest, the count it asks for, the map pin of the customer.
local function LearnAccepted(questID)
    local id = writByQuest[questID]
    if not id then
        local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
        if not (title and title:find("^Craftsman's Writ")) then return end
        for wid in pairs(WR.All()) do
            if C_Item.GetItemNameByID(wid) == title then id = wid break end
        end
        if not id then return end
        writByQuest[questID] = id
    end
    local l = Learned(id)
    l.quest = questID
    -- Count from the objective "Item: 0/N"
    local objs = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID)
    for _, o in ipairs(objs or {}) do
        if o.type == "item" and o.numRequired and o.numRequired > 1 then l.count = o.numRequired end
    end
    -- The pin: the next waypoint of the quest, if the game gives it.
    if C_QuestLog.GetNextWaypoint then
        local map, x, y = C_QuestLog.GetNextWaypoint(questID)
        if map and x and not l.handedIn then l.map, l.x, l.y = map, x * 100, y * 100 end
    end
    WR.Invalidate()
end

-- The supply camp quests: their ID by name; handed in = done on this character.
local function LearnCampQuest(questID, turnedIn)
    local key = QuestKey(questID)
    if not key then return false end
    db().questIDs = db().questIDs or {}
    db().questIDs[key] = questID
    if turnedIn then
        local c = Char()
        c.quests = c.quests or {}
        c.quests[key] = GetServerTime()
    end
    WR.Invalidate()
    return true
end

local pendingTurnIn
local function LearnTurnIn(questID, xp, money)
    if LearnCampQuest(questID, true) then return end
    local id = writByQuest[questID]
    if not id then return end
    local l = Learned(id)
    local map, x, y = PlayerSpot()
    if map then l.map, l.x, l.y, l.handedIn = map, x, y, true end
    l.npc = UnitName("npc") or UnitName("target") or l.npc
    l.quest = questID
    Char().done[id] = GetServerTime()
    local info = WR.All()[id]
    local tier = info and Tier(info) or "J"
    PouchesAfterPatch()
    if money and money > 0 then
        local p = db().pouch[tier] or { sum = 0, n = 0 }
        db().pouch[tier] = p
        p.sum, p.n = p.sum + money, p.n + 1
    end
    pendingTurnIn = { id = id, t = GetTime() }
    WR.Invalidate()
    if WR.OnTurnIn then WR.OnTurnIn(id, questID) end
end

-- Reputation the hand-in paid (the chat line right after it).
local function LearnRep(msg)
    if not (pendingTurnIn and GetTime() - pendingTurnIn.t < 3) then return end
    local amount
    for _, want in ipairs(FACTION_NAMES) do
        if msg:find(want, 1, true) then amount = tonumber(msg:match("(%d+)")) end
    end
    if amount then
        local l = Learned(pendingTurnIn.id)
        l.rep = amount
        l.learnedBonus = Diplomat()
        l.repT = GetServerTime()
        WR.Invalidate()
    end
    pendingTurnIn = nil
end

-- A filled crate handed in: the Favor it paid, and where the clerk stands.
local lastFavor
local function LearnFavor()
    local now = WR.Favor()
    if lastFavor and now and now > lastFavor and WR.recentCrate then
        local gained = now - lastFavor
        db().crateFavor[WR.recentCrate] = gained
        local map, x, y = PlayerSpot()
        if map then
            db().clerk[UnitFactionGroup("player")] = { name = UnitName("npc") or UnitName("target") or "Crate clerk",
                map = map, x = x, y = y }
        end
        WR.recentCrate = nil
        if WR.OnCrate then WR.OnCrate() end
    end
    lastFavor = now
end

-- The sealed crate you hand in: remembered from the bags when the quest/gossip window shows.
local function NoteCrate()
    local nf = Naowh()
    for crate in pairs(nf and nf.WaylaidCrates or {}) do
        if Count(crate) > 0 then WR.recentCrate = crate return end
    end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_FACTION_CHANGE",
    "CURRENCY_DISPLAY_UPDATE", "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_COMPLETE", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a, b, c)
    if event == "BAG_UPDATE_DELAYED" then bagNames = nil end
    if not ns.db then return end
    if event == "PLAYER_LOGIN" then
        C_Timer.After(6, function() lastFavor = WR.Favor() end)
    elseif event == "QUEST_ACCEPTED" then
        local questID = b or a
        if type(questID) == "number" then C_Timer.After(0.5, function()
            if not LearnCampQuest(questID, false) then LearnAccepted(questID) end
        end) end
    elseif event == "QUEST_TURNED_IN" then
        LearnTurnIn(a, b, c)
    elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
        LearnRep(a or "")
    elseif event == "CURRENCY_DISPLAY_UPDATE" then
        LearnFavor()
    elseif event == "GOSSIP_SHOW" or event == "QUEST_DETAIL" or event == "QUEST_COMPLETE" then
        NoteCrate()
    end
    if WR.OnChange then WR.OnChange(event) end
end)

-------------------------------------------------------------------------------
-- Shopping: Naowh's Shopping List
-------------------------------------------------------------------------------
function WR.ShopRep(plan)
    local nf = Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    if not (shop and shop.AddItem) then print(TAG .. "Naowh's Shopping List is not available.") return end
    local n = 0
    for _, c in ipairs(plan.picks) do
        if not c.own then shop.AddItem(c.id, 1); n = n + 1 end
        if c.buyItems and c.buyItems > 0 and c.how ~= "craft" then shop.AddItem(c.info.item, c.buyItems); n = n + 1 end
    end
    for _, b in ipairs(plan.quests or {}) do
        if b.crate and (b.crateBuy or 0) > 0 then shop.AddItem(b.crate, b.crateBuy); n = n + 1 end
        if b.item and (b.itemBuy or 0) > 0 then shop.AddItem(b.item, b.itemBuy); n = n + 1 end
    end
    print(TAG .. (n > 0 and ("%d lines added to Naowh's Shopping List."):format(n) or "nothing to buy - you have it all."))
end

-- An item's name; asks the game for it when it isn't loaded yet (the tab repaints when it comes).
local nameWait = {}
function WR.Name(id)
    local n = id and C_Item.GetItemNameByID(id)
    if n then return n end
    if id and not nameWait[id] then
        nameWait[id] = true
        C_Item.RequestLoadItemDataByID(id)
    end
    return "|cff888888loading...|r"
end

local nameEv = CreateFrame("Frame")
nameEv:RegisterEvent("GET_ITEM_INFO_RECEIVED")
local nameQueued = false
nameEv:SetScript("OnEvent", function(_, _, id)
    if not nameWait[id] then return end
    nameWait[id] = nil
    if nameQueued then return end
    nameQueued = true
    C_Timer.After(0.3, function()
        nameQueued = false
        if WR.needReplan and WR.Plan and WR.IsShown and WR.IsShown() then
            WR.Plan()
        elseif WR.Refresh then
            WR.Refresh()
        end
    end)
end)

WR.TAG = TAG
WR.AH_CUT = AH_CUT
WR.Count = Count
