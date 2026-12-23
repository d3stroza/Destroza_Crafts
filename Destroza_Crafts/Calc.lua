-- Destroza Crafts - Calc: every recipe, priced.
--   cost   = each reagent at the cheaper of merchant price and Naowh's auction price
--   sale   = the result's vendor sell price x how many one craft makes, or
--            (Sell results on the AH) its auction price after the 5% cut when
--            that pays more
--   profit = sale - cost
-- Time per craft is the recipe's cast time only.
local _, ns = ...

local SELL_PRICE = 11
local INF = math.huge
local AH_CUT = 0.05

ns.results = {}      -- rows that pass the filters, sorted
ns.stats = { scanned = 0, shown = 0, pending = 0, unpriced = 0 }

local pending = {}   -- itemID -> true while waiting for item data
local failed = {}    -- itemID -> GetTime() when the server last had no data (asked again after RETRY)
local answered = {}  -- itemID -> true once the server answered the current request
local RETRY = 30     -- seconds before an item without data is asked for again

-- The game drops item data from its cache after a while, so an item that
-- loaded fine before can come back empty later: then it is simply asked for
-- again. Icon and name come from the instant lookups meanwhile.
local function ItemInfo(itemID)
    local name, link, quality, _, _, _, _, _, _, icon, sell = C_Item.GetItemInfo(itemID)
    if name then
        pending[itemID], failed[itemID], answered[itemID] = nil, nil, nil
        return name, link, quality, icon, sell
    end
    local now = GetTime()
    if answered[itemID] and not pending[itemID] then
        -- the server answered but there is still no data: wait before asking again
        failed[itemID] = failed[itemID] or now
        answered[itemID] = nil
    end
    if not (failed[itemID] and now - failed[itemID] < RETRY) and not pending[itemID] then
        failed[itemID] = nil
        pending[itemID] = true
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    end
    return nil
end

-- Name and icon without waiting for the server (may be nil / generic).
function ns.ItemQuick(itemID)
    local nameQ = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    local iconQ = C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
    if not iconQ and C_Item.GetItemInfoInstant then iconQ = select(5, C_Item.GetItemInfoInstant(itemID)) end
    return nameQ, iconQ
end
ns.ItemInfo = ItemInfo

local castCache = {}
local function CastSeconds(spellID)
    local c = castCache[spellID]
    if c ~= nil then return c or nil end
    local ms
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spellID)
        ms = info and info.castTime
    elseif GetSpellInfo then
        ms = select(4, GetSpellInfo(spellID))
    end
    c = (ms and ms > 0) and (ms / 1000) or false
    castCache[spellID] = c
    return c or nil
end

local function Known(spellID)
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, spellID)
        if ok and known then return true end
    end
    if IsSpellKnown then
        local ok, known = pcall(IsSpellKnown, spellID)
        if ok and known then return true end
    end
    return false
end
ns.Known = Known

-- Status per character, best first: 1 learned, 2 skill enough to learn,
-- 3 has the profession but skill unknown (Naowh only), 4 skill too low.
local function Crafters(row, roster)
    local out = {}
    for _, c in ipairs(roster) do
        local status, rank
        if c.self then
            rank = ns.Skill(row.prof.id)
            if row.known then status = 1
            elseif rank then status = rank >= row.skill and 2 or 4 end
        elseif c.naowhOnly then
            if c.profs[row.prof.id] then status = 3 end
        else
            rank = c.skills[row.prof.id]
            if c.known[row.spell] then status = 1
            elseif rank then status = rank >= row.skill and 2 or 4 end
        end
        if status then out[#out + 1] = { c = c, status = status, rank = rank } end
    end
    table.sort(out, function(a, b)
        if a.status ~= b.status then return a.status < b.status end
        if a.c.self ~= b.c.self then return a.c.self and true or false end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return out
end

-- One reagent's price: cheapest source, and whether supply is unlimited.
-- Reagent prices, looked up once per recalculation (a reagent like Linen
-- Cloth sits in dozens of recipes).
local priceMemo = {}
local deMemo = {}   -- disenchant value per single result, per list build
-- Naowh's median auction price per item (its scan), read once per recalculation:
-- a cheapest price far below it is a few cheap listings, not the real price.
local medians
local SUSPECT = 0.6   -- cheapest below 60% of the median: suspicious

-- Naowh's built-in merchant base prices (only some items)
local function P_VendorPrices(nf)
    return nf and nf.Professions and nf.Professions.VendorPrices
end

local function LookupPrice(itemID, db)
    local nf = ns.Naowh()
    local V = nf.Professions and nf.Professions.Vendors
    local vendor = V and V.Price and V.Price(itemID)
    -- Merchant price = base price minus your discounts. A price Naowh saw at a
    -- merchant may already carry the discounts of whichever character saw it
    -- (Bartering, Honored), so start from the base price: a merchant sells
    -- for four times what it buys an item for; a seen price above that wins.
    if vendor then
        local base = (P_VendorPrices(nf) or {})[itemID]
        local sell = select(11, C_Item.GetItemInfo(itemID))
        if not base and sell and sell > 0 then base = sell * 4 end
        base = math.max(base or 0, vendor)
        local factor = (1 - (db.vendorDiscount or 0) / 100) * (1 - (db.factionDiscount or 0) / 100)
        vendor = math.floor(base * factor + 0.5)
    end
    local unlimited = V and V.IsVendorItem and V.IsVendorItem(itemID) and true or false
    local ah, listed
    if db.useAH and nf.AuctionPrice then
        local at
        ah, at = nf.AuctionPrice(itemID)
        listed = nf.AuctionListed and nf.AuctionListed(itemID)
        -- Only what is on the AH now: Naowh fills the gaps of your own scan
        -- with the release's prices (a day old, or other houses' middle). An
        -- item missing from your newest data, or listed 0 times, isn't there.
        local newest = nf.AuctionScanTime and nf.AuctionScanTime()
        if listed == 0 or (type(at) == "number" and type(newest) == "number" and at < newest - 60) then
            ah, listed = nil, nil
        end
    end
    if vendor and (not ah or vendor <= ah) then
        return vendor, "vendor", unlimited and INF or nil
    end
    if ah then return ah, "ah", listed end
end

-- For the Skill-Up tab: cheapest buy price, the same way the list prices it.
function ns.BuyPrice(itemID)
    return LookupPrice(itemID, ns.db)
end

-- Expected disenchant value of a crafted item after the AH cut (Naowh's tables),
-- assuming an enchanter with enough skill.
function ns.DisenchantValue(itemID, made)
    local nf = ns.Naowh()
    local values = nf and nf.Professions and nf.Professions.DisenchantValues
    local prices = nf and nf.AuctionPriceList and nf.AuctionPriceList()
    if not (values and prices) then return nil end
    local _, _, quality, baseLevel, _, _, _, _, equip, _, _, classID = C_Item.GetItemInfo(itemID)
    if not (quality and values.ItemTakes(itemID, classID, quality, equip)) then return nil end
    local level = C_Item.GetDetailedItemLevelInfo(itemID) or baseLevel
    local ok, gross = pcall(values.Expected, classID, quality, level, prices)
    if not (ok and gross) then return nil end
    return values.AfterCut(gross) * (made or 1)
end

-- The result's auction price (cheapest listing in your newest scan), or nil
-- when it isn't on the AH now or has fewer listings than the setting asks for.
local function AHNow(itemID, db)
    local nf = ns.Naowh()
    if not (nf and nf.AuctionPrice) then return nil end
    local ah, at = nf.AuctionPrice(itemID)
    if not ah or ah <= 0 then return nil end
    local listed = nf.AuctionListed and nf.AuctionListed(itemID)
    local newest = nf.AuctionScanTime and nf.AuctionScanTime()
    if listed == 0 or (type(at) == "number" and type(newest) == "number" and at < newest - 60) then return nil end
    if type(listed) == "number" and listed < (db.sellMinListed or 0) then return nil, listed end
    return ah, listed
end
local function AHSellPrice(itemID, db)
    if not db.sellAH then return nil end
    return AHNow(itemID, db)
end

-- What one looted piece brings: its auction price after the cut or its vendor
-- price, whichever is more; nil when it has neither.
local function LootWorth(itemID)
    local ah = AHNow(itemID, ns.db)
    local sell = select(11, C_Item.GetItemInfo(itemID))
    local best = math.max(ah and ah * (1 - AH_CUT) or 0, sell or 0)
    return best > 0 and best or nil
end

local function ReagentPrice(itemID, db)
    local m = priceMemo[itemID]
    if not m then
        local each, from, supply = LookupPrice(itemID, db)
        m = { each, from, supply }
        priceMemo[itemID] = m
    end
    return m[1], m[2], m[3]
end

local function Build(prof, r, reagents, db)
    local made = reagents.made or 1
    local row = {
        prof = prof, spell = r.spell, item = r.item, skill = r.skill or 0, r = r,
        made = made, parts = {}, cost = 0, vendorOnly = true, times = INF,
        liquid = true, missing = false,
    }
    for i = 1, #reagents, 2 do
        local id, need = reagents[i], reagents[i + 1] or 1
        local each, from, supply = ReagentPrice(id, db)
        row.parts[#row.parts + 1] = { id = id, need = need, each = each, from = from, supply = supply }
        if not each then
            row.missing = true
        else
            row.cost = row.cost + each * need
            if from ~= "vendor" then row.vendorOnly = false end
            if from == "ah" then
                if supply == nil then
                    row.times = nil -- listings unknown (price from TSM/Auctionator)
                else
                    if row.times then row.times = math.min(row.times, math.floor(supply / need)) end
                end
            elseif from == "vendor" and supply ~= INF and row.times then
                row.times = nil -- merchant item with limited stock
            end
        end
    end
    -- A reagent whose cheapest auction is far below its median: probably a few
    -- cheap listings. Kept as a warning with the cost at the median price.
    local medCost
    if medians then
        for _, p in ipairs(row.parts) do
            local m = p.from == "ah" and p.each and medians[p.id]
            if type(m) == "number" and m > 0 and p.each < m * SUSPECT then
                row.suspect = row.suspect or {}
                row.suspect[#row.suspect + 1] = { id = p.id, each = p.each, median = m }
                medCost = (medCost or row.cost) + (m - p.each) * p.need
            end
        end
    end
    local name, link, quality, icon, sell = ItemInfo(r.item)
    if not name then
        local nameQ, iconQ = ns.ItemQuick(r.item)
        name, icon = nameQ, icon or iconQ
    end
    row.name, row.link, row.quality, row.icon = name, link, quality, icon
    -- Master Chef: each cooking craft has a chance at one extra result, so on
    -- average a craft yields made + chance (the expected value).
    row.bonus = (prof.id == 185 and db.cookExtra > 0) and (db.cookExtra / 100) or 0
    row.yield = made + row.bonus
    -- The ways to sell that are ticked: vendor, disenchant, AH - the best counts.
    row.vendorSale = (db.sellVendor ~= false) and sell and math.floor(sell * row.yield + 0.5) or nil
    row.sale, row.saleFrom = row.vendorSale, row.vendorSale and "vendor" or nil
    if db.sellDE and r.item then
        local each = deMemo[r.item]
        if each == nil then each = ns.DisenchantValue(r.item, 1) or false; deMemo[r.item] = each end
        if each and each > 0 then
            row.deSale = math.floor(each * row.yield + 0.5)
            if not row.sale or row.deSale > row.sale then row.sale, row.saleFrom = row.deSale, "disenchant" end
        end
    end
    -- Sell results on the AH: the auction price after the 5% cut, when it
    -- pays more than the vendor.
    local ahEach, ahListed = AHSellPrice(r.item, db)
    row.ahEach, row.ahListed = ahEach, ahListed
    if ahEach then
        row.ahSale = math.floor(ahEach * (1 - AH_CUT) * row.yield + 0.5)
        if not row.sale or row.ahSale > row.sale then
            row.sale, row.saleFrom = row.ahSale, "ah"
        end
    end
    -- Target Dummies: place them and loot what is left (average loot).
    local dummy = db.sellDummy and ns.DummyLoot(r.item, LootWorth)
    if dummy then
        row.dummy = dummy
        row.dummySale = math.floor(dummy.value * row.yield + 0.5)
        if not row.sale or row.dummySale > row.sale then
            row.sale, row.saleFrom = row.dummySale, "dummy"
        end
    end
    if row.sale and not row.missing then
        row.profit = row.sale - row.cost
        row.roi = row.cost > 0 and (row.profit / row.cost * 100) or nil
        if medCost then row.medianProfit = row.sale - medCost end
    end
    row.cast = CastSeconds(r.spell)
    -- Cookie's Stirring Rod: cooking 25% faster (wand classes only)
    row.rod = nil
    if row.cast and prof.id == 185 and db.stirringRod and ns.HasWandUser() then
        row.cast = row.cast / ns.ROD_SPEED
        row.rod = true
    end
    -- Placing dummies: one per cooldown, crafting fits in between.
    if row.saleFrom == "dummy" then row.cast = math.max(row.cast or 0, ns.DUMMY_CD * row.made) end
    if row.profit and row.cast then row.gph = row.profit * 3600 / row.cast end
    if row.profit and row.times and row.times ~= INF then row.total = row.profit * row.times end
    -- In the planned time: as many crafts as the time allows, or the AH supply,
    -- whichever runs out first (unknown supply: the time decides).
    if row.profit and row.cast then
        local byTime = math.floor(db.planMinutes * 60 / row.cast)
        local n = (row.times and row.times ~= INF) and math.min(byTime, row.times) or byTime
        row.planCrafts = n
        row.inTime = row.profit * n
        row.planMins = n * row.cast / 60
    end
    -- A fresh "Check live": the list shows (and sorts, filters, picks by) the
    -- live numbers - profit per craft averaged over the crafts that pay off.
    local lv = ns.LiveOf and ns.LiveOf(row)
    if lv and row.cast and row.profit then
        local per = lv.n > 0 and lv.profit / lv.n or 0
        row.scanProfit = row.profit
        row.profit = per
        row.gph = per * 3600 / row.cast
        local n = math.min(math.floor(db.planMinutes * 60 / row.cast), lv.n)
        row.planCrafts, row.inTime, row.planMins = n, per * n, n * row.cast / 60
        row.isLive = true
    end
    row.known = Known(r.spell)
    return row
end

local function AnyStatus(row, maxStatus)
    for _, x in ipairs(row.crafters) do
        if x.status <= maxStatus and x.status ~= 3 then return true end
    end
    return false
end

local function Passes(row, db)
    if db.countAlts then
        if db.learnedOnly and not AnyStatus(row, 1) then return false end
        if db.skillOnly and not AnyStatus(row, 2) then return false end
    else
        if db.learnedOnly and not row.known then return false end
        if db.skillOnly then
            local have = ns.Skill(row.prof.id)
            if not have or have < row.skill then return false end
        end
    end
    if row.missing or not row.sale then return not db.hideUnpriced end
    if db.vendorOnly and not row.vendorOnly then return false end
    if not row.liquid then return false end
    if db.hideLoss and row.profit <= 0 then return false end
    if db.minProfit > 0 and row.profit < db.minProfit then return false end
    if db.minROI > 0 and (row.roi or 0) < db.minROI then return false end
    return true
end

-- The learned / skill filters checked before a recipe is built, so recipes
-- they would hide never load their item data.
-- Recipes with a cooldown (transmutes, Mooncloth, Refined Deeprock Salt ...)
-- live on the Transmutes page: never in the vendor list.
local SALT_SPELL = 19566
local function OnCooldownList(spell)
    if spell == SALT_SPELL then return true end
    local nf = _G.NaowhForever
    local cds = nf and nf.Professions and nf.Professions.CooldownRecipes
    return cds and cds[spell] and true or false
end

-- Naowh's favorite recipes (the star in its profession window), kept per
-- character by spell ID.
function ns.IsFavorite(spell)
    local nf = _G.NaowhForever
    local F = nf and nf.ProfFavorites
    if not (F and F.Store) then return false end
    local ok, store = pcall(F.Store)
    return ok and type(store) == "table" and store[spell] == true or false
end
-- Star / un-star a recipe in Naowh's favorites (the same star as in its
-- profession window, per character).
function ns.ToggleFavorite(spell)
    local nf = _G.NaowhForever
    local F = nf and nf.ProfFavorites
    if not (F and F.Toggle and spell) then return end
    pcall(F.Toggle, { spell = spell })
    if ns.QueueRefresh then ns.QueueRefresh("favorite changed") end
end

function ns.HasFavorites()
    local nf = _G.NaowhForever
    return nf and nf.ProfFavorites and nf.ProfFavorites.Store and true or false
end

-- Starring or un-starring a recipe redraws the list (only while the option is on).
local favHook = CreateFrame("Frame")
favHook:RegisterEvent("PLAYER_LOGIN")
favHook:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    local nf = _G.NaowhForever
    local F = nf and nf.ProfFavorites
    if F and F.Toggle then
        hooksecurefunc(F, "Toggle", function()
            if ns.db and (ns.db.favoritesOnly or ns.db.favoritesFirst) and ns.QueueRefresh then ns.QueueRefresh("favorite changed") end
        end)
    end
end)

local function PreFilter(prof, r, db, roster)
    if OnCooldownList(r.spell) then return false end
    if db.ignoredRecipes and db.ignoredRecipes[r.spell] and not db.showIgnoredRecipes then return false end
    if db.favoritesOnly and not ns.IsFavorite(r.spell) then return false end
    if not (db.learnedOnly or db.skillOnly) then return true end
    local need = r.skill or 0
    if not db.countAlts then
        if db.learnedOnly and not Known(r.spell) then return false end
        if db.skillOnly then
            local have = ns.Skill(prof.id)
            if not have or have < need then return false end
        end
        return true
    end
    local learned, skilled = false, false
    for _, c in ipairs(roster) do
        if not c.naowhOnly then
            local rank = c.skills[prof.id]
            local knows = c.self and Known(r.spell) or c.known[r.spell]
            if knows then learned, skilled = true, true end
            if rank and rank >= need then skilled = true end
        end
    end
    if db.learnedOnly and not learned then return false end
    if db.skillOnly and not skilled then return false end
    return true
end

local SORT = {
    name = function(r) return r.name or "" end,
    prof = function(r) return r.prof.name end,
    skill = function(r) return r.skill end,
    cost = function(r) return r.cost end,
    sale = function(r) return r.sale or -INF end,
    profit = function(r) return r.profit or -INF end,
    roi = function(r) return r.roi or -INF end,
    cast = function(r) return r.cast or INF end,
    gph = function(r) return r.gph or -INF end,
    times = function(r) return r.times or -1 end,
    total = function(r) return r.total or (r.times == INF and INF) or -INF end,
    intime = function(r) return r.inTime or -INF end,
    bags = function(r) return r.bagProfit or -INF end,
    crafter = function(r)
        local x = r.crafters[1]
        return x and (x.status * 1000 + (x.c.self and 0 or 1)) or 9999
    end,
}

function ns.Sort()
    local db = ns.db
    if db.sortKey == "gph" then db.sortKey, db.sortDesc = "bags", true end   -- the Gold/h column is gone
    local key = SORT[db.sortKey] or SORT.profit
    local desc = db.sortDesc
    local favFirst = db.favoritesFirst and ns.HasFavorites()
    local fav = {}
    if favFirst then for _, r in ipairs(ns.results) do fav[r] = ns.IsFavorite(r.spell) end end
    table.sort(ns.results, function(a, b)
        if favFirst and fav[a] ~= fav[b] then return fav[a] end
        local x, y = key(a), key(b)
        if x == y then
            local an, bn = a.name or "", b.name or ""
            if an ~= bn then return an < bn end
            return a.spell < b.spell -- fixed order for ties: rows don't swap places between refreshes
        end
        if desc then return x > y end
        return x < y
    end)
end

-- A bag full of crafts: as many as fit in the free bag space (and the AH
-- supply allows), or the fresh live result - the same number Best for you now
-- and a left-click use.
local function BagValue(row)
    local lv = ns.LiveOf and ns.LiveOf(row)
    if lv then row.bagProfit, row.bagCrafts = lv.profit, lv.n return end
    if not row.profit then row.bagProfit, row.bagCrafts = nil, nil return end
    local n = ns.CraftsThatFit(row, ns.CraftCap(row))
    row.bagCrafts, row.bagProfit = n, row.profit * n
end

function ns.Recalc()
    local db, nf = ns.db, ns.Naowh()
    wipe(ns.results)
    wipe(priceMemo)
    wipe(deMemo)
    medians = nf and nf.AuctionMedianList and nf.AuctionMedianList() or nil
    local st = ns.stats
    st.scanned, st.unpriced = 0, 0
    if not ns.NaowhReady() then
        st.pending = 0
        return false
    end
    local reagentsBy = nf.Professions.RecipeReagents
    local roster = ns.Roster()
    local outputs, total = {}, 0
    for _, prof in ipairs(ns.PROFESSIONS) do
        local data = (db.showAllProfs or ns.cdb.profs[prof.id]) and nf.RecipeData[prof.id]
        if data and data.recipes then
            for _, r in ipairs(data.recipes) do
                local reagents = r.item and r.spell and reagentsBy[r.spell]
                if reagents and not PreFilter(prof, r, db, roster) then reagents = nil end
                if reagents then
                    st.scanned = st.scanned + 1
                    if not outputs[r.item] then outputs[r.item] = true; total = total + 1 end
                    local row = Build(prof, r, reagents, db)
                    row.crafters = Crafters(row, roster)
                    if row.missing or not row.sale then st.unpriced = st.unpriced + 1 end
                    if Passes(row, db) then ns.results[#ns.results + 1] = row end
                end
            end
        end
    end
    st.total = total
    st.pending = ns.PendingCount()
    st.shown = #ns.results
    for _, row in ipairs(ns.results) do BagValue(row) end
    ns.Sort()
    return true
end

-- Auction scan age in seconds, or nil without a scan.
function ns.ScanAge()
    local nf = ns.Naowh()
    local t = nf and nf.AuctionScanTime and nf.AuctionScanTime()
    if t then return GetServerTime() - t end
end

-- A warning when the AH prices can't be trusted (no scan, or older than the
-- "Warn if AH scan is older" setting); nil when the scan is fresh.
function ns.ScanWarning()
    local age = ns.ScanAge()
    if not age then return "No AH scan yet - scan the auction house with Naowh." end
    if age > (ns.db.scanWarnHours or 24) * 3600 then
        local h = age / 3600
        local txt = h >= 48 and (math.floor(h / 24) .. " days") or (math.floor(h) .. " h")
        return "AH scan " .. txt .. " old - rescan for current prices."
    end
end

-------------------------------------------------------------------------------
-- Bag space
-------------------------------------------------------------------------------
local NUM_BAGS = NUM_BAG_SLOTS or 4

-- Free slots in normal bags (special bags like soul or herb bags don't count).
function ns.FreeBagSlots()
    local free = 0
    for bag = 0, NUM_BAGS do
        local n, bagType = C_Container.GetContainerNumFreeSlots(bag)
        if n and (bagType == nil or bagType == 0) then free = free + n end
    end
    return free
end

local function StackSize(itemID)
    local stack = select(8, C_Item.GetItemInfo(itemID))
    return (stack and stack > 0) and stack or 1 -- unknown: count every item as a slot
end

-- Bag space for N crafts, as it really goes: you buy what's missing, then
-- every craft uses up its reagents and adds its result. The fullest moment
-- is checked step by step (before the first craft, after each one) - not
-- "all reagents plus all results at once", which needed far too much room.
--  * reagents and results you already carry sit in slots that are already
--    taken; only new stacks need free slots (partial stacks are filled first)
--  * reagents may also go into special bags that take them (herb, enchanting,
--    reagent bags ...); results only into normal bags
local band = bit and bit.band

local function Owned(itemID)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(itemID) or 0 end
    return GetItemCount and GetItemCount(itemID) or 0
end

-- Free slots in special bags, by bag type: { [bagType] = free }
local function SpecialFree()
    local t = {}
    for bag = 1, NUM_BAGS do
        local n, bagType = C_Container.GetContainerNumFreeSlots(bag)
        if n and n > 0 and bagType and bagType ~= 0 then t[bagType] = (t[bagType] or 0) + n end
    end
    -- the separate reagent bag slot, if this client has one (crafting reagents only)
    local rb = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if rb then
        local n = C_Container.GetContainerNumFreeSlots(rb)
        if n and n > 0 then t.reagent = n end
    end
    return t
end

local function Family(itemID)
    local f = C_Item and C_Item.GetItemFamily and C_Item.GetItemFamily(itemID)
        or (GetItemFamily and GetItemFamily(itemID))
    return f or 0
end

-- What SlotsFor needs to know about a row's reagents, read once per row
-- (item counts, stack sizes, bag families) instead of once per step.
local function PartsOf(row)
    local parts = {}
    for _, p in ipairs(row.parts) do
        parts[#parts + 1] = {
            need = p.need, stack = StackSize(p.id), have = Owned(p.id),
            family = Family(p.id),
            reagent = select(17, C_Item.GetItemInfo(p.id)) and true or false,
        }
    end
    return parts
end

-- Normal-bag slots taken beyond today's at the fullest moment of N crafts.
-- limit (optional): stop as soon as the peak goes above it (enough to know
-- that N crafts don't fit). No tables are created per step.
local pool = {}
local function SlotsFor(row, crafts, special, parts, limit)
    special = special or SpecialFree()
    parts = parts or PartsOf(row)
    local hasSpecial = next(special) ~= nil
    -- Master Chef procs: not "every craft procs" (far too many slots), but
    -- the expected number plus three standard deviations - more than that
    -- happens less than once in a thousand runs.
    local made, chance = row.made, row.bonus or 0
    local rStack, rHave = StackSize(row.item), Owned(row.item)
    local rUsed = math.ceil(rHave / rStack)
    local ceil, max, min, sqrt = math.ceil, math.max, math.min, math.sqrt

    local peak = 0
    for k = 0, crafts do
        -- extra stacks of each reagent still in the bags after k crafts
        if hasSpecial then
            for t, n in pairs(special) do pool[t] = n end
        end
        local slots = 0
        for _, q in ipairs(parts) do
            local count = max(q.have, q.need * crafts) - q.need * k   -- after buying what is missing
            local extra = max(0, ceil(count / q.stack) - ceil(q.have / q.stack))
            if extra > 0 and hasSpecial then
                for t, n in pairs(pool) do
                    if extra == 0 then break end
                    local fits
                    if t == "reagent" then fits = q.reagent
                    else fits = band and q.family ~= 0 and band(q.family, t) ~= 0 end
                    if n > 0 and fits then
                        local use = min(n, extra)
                        pool[t], extra = n - use, extra - use
                    end
                end
            end
            slots = slots + extra
        end
        local procs = 0
        if chance > 0 and k > 0 then procs = min(k, ceil(chance * k + 3 * sqrt(k * chance * (1 - chance)))) end
        slots = slots + max(0, ceil((rHave + made * k + procs) / rStack) - rUsed)
        if slots > peak then
            peak = slots
            if limit and peak > limit then break end
        end
    end
    if hasSpecial then wipe(pool) end
    return peak
end
ns.SlotsFor = SlotsFor

ns.MAX_CRAFTS = 999 -- Naowh's Craft Queue takes at most this many of one craft

-- How many of `wanted` crafts fit in the free bag slots (binary search).
ns.KEEP_FREE = 1 -- always leave this many bag slots empty, as a buffer

-- Results are remembered until your bags change (the Profit Crafts list, its
-- top pick, the auction house panel and the profession window all ask for
-- the same rows - each is worked out only once).
local fitCache, fitGen, cacheGen = {}, 0, -1
local bagWatch = CreateFrame("Frame")
bagWatch:RegisterEvent("BAG_UPDATE_DELAYED")
pcall(bagWatch.RegisterEvent, bagWatch, "BAG_CONTAINER_UPDATE")
bagWatch:SetScript("OnEvent", function() fitGen = fitGen + 1 end)
function ns.ForgetBagFits() fitGen = fitGen + 1 end
function ns.BagGen() return fitGen end

-- The most crafts "bags full" may mean: the AH supply, Naowh's limit, and for
-- dummies you place yourself only what their cooldown allows in the planned
-- time (a bag full of them would take many hours).
function ns.CraftCap(row)
    local cap = ns.MAX_CRAFTS
    if row.times and row.times ~= INF then cap = math.min(cap, row.times) end
    if row.saleFrom == "dummy" and row.cast then
        cap = math.min(cap, math.floor((ns.db.planMinutes or 60) * 60 / row.cast))
    end
    return cap
end

function ns.CraftsThatFit(row, wanted)
    local free = math.max(0, ns.FreeBagSlots() - ns.KEEP_FREE)
    if cacheGen ~= fitGen then wipe(fitCache); cacheGen = fitGen end
    local key = (row.spell or row.item or 0) .. ":" .. wanted .. ":" .. (row.made or 1) .. ":" .. (row.bonus or 0) .. ":" .. free
    local hit = fitCache[key]
    if hit then return hit, free end
    local special = SpecialFree()
    local parts = PartsOf(row)
    local result
    if SlotsFor(row, wanted, special, parts, free) <= free then
        result = wanted
    else
        local lo, hi = 0, wanted
        while lo < hi do
            local mid = math.floor((lo + hi + 1) / 2)
            if SlotsFor(row, mid, special, parts, free) <= free then lo = mid else hi = mid - 1 end
        end
        result = lo
    end
    fitCache[key] = result
    return result, free
end

-------------------------------------------------------------------------------
--  Live AH check: the scan only knows each reagent's cheapest price, but a
--  big buy climbs up the listings. At the open auction house the real price
--  ladder is read and only as many crafts are kept as still make a profit.
-------------------------------------------------------------------------------
local ahOpen = false
local LIVE_FRESH = 300        -- seconds a "Check live" result is used by Queue
local liveBySpell = {}        -- recipe spell -> { n, wanted, spend, profit, t }: survives a recalculation

-- The live result of a recipe, while it is fresh.
function ns.LiveOf(row)
    local lv = row and liveBySpell[row.spell]
    if lv and GetTime() - lv.t < LIVE_FRESH then return lv end
end
local live = { item = nil, done = nil, timer = nil }
local liveFrame = CreateFrame("Frame")
liveFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
liveFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")

local PRICE_SORT = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }

-- Listings of one item, cheapest first: { { price = per unit, qty = n }, ... }
local function ReadLadder(itemID)
    local out = {}
    local n = C_AuctionHouse.GetNumCommoditySearchResults and C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0
    if n > 0 then
        for i = 1, n do
            local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
            if r and r.unitPrice and r.quantity and not r.containsOwnerItem then
                out[#out + 1] = { price = r.unitPrice, qty = r.quantity }
            end
        end
    else
        local key = C_AuctionHouse.MakeItemKey(itemID)
        local m = C_AuctionHouse.GetNumItemSearchResults(key) or 0
        for i = 1, m do
            local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
            if r and r.buyoutAmount and not r.containsOwnerItem then
                local q = r.quantity or 1
                out[#out + 1] = { price = r.buyoutAmount / q, qty = q }
            end
        end
    end
    table.sort(out, function(x, y) return x.price < y.price end)
    return out
end

local function Finish(ladder)
    local done = live.done
    live.item, live.done = nil, nil
    if live.timer then live.timer:Cancel(); live.timer = nil end
    if done then done(ladder) end
end

liveFrame:SetScript("OnEvent", function(_, event, arg)
    if event == "AUCTION_HOUSE_SHOW" then
        ahOpen = true
        if ns.OnAHToggle then ns.OnAHToggle() end
        return
    end
    if event == "AUCTION_HOUSE_CLOSED" then
        ahOpen = false
        if live.item then Finish(nil) end
        if ns.OnAHToggle then ns.OnAHToggle() end
        return
    end
    local id = type(arg) == "table" and arg.itemID or arg
    if live.item and id == live.item then
        liveFrame:UnregisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
        liveFrame:UnregisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
        Finish(ReadLadder(id))
    end
end)

-- Ask the auction house for one item's listings; done(ladder | nil).
local function FetchLadder(itemID, done, tries)
    tries = tries or 0
    if not ahOpen then return done(nil) end
    if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
        if tries > 20 then return done(nil) end
        return C_Timer.After(0.25, function() FetchLadder(itemID, done, tries + 1) end)
    end
    live.item, live.done = itemID, done
    liveFrame:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
    liveFrame:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
    live.timer = C_Timer.NewTimer(6, function()
        live.timer = nil
        liveFrame:UnregisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
        liveFrame:UnregisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
        if live.item == itemID then Finish(nil) end
    end)
    C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(itemID), PRICE_SORT, true)
end

ns.FetchLadder = FetchLadder
function ns.AHOpen() return ahOpen end
function ns.AHBusy() return live.busy or live.item ~= nil end

-- Walks the crafts one by one with the real listings: each craft takes its
-- AH reagents from what you already carry first, then from the cheapest
-- listing left. Stops at the first craft that would lose money (or fall under
-- Min profit per craft). Returns crafts, total AH spend, profit.
-- Only this share of what is listed is counted: someone may buy a little away
-- before you get there.
local LIVE_BUFFER = 0.9

local function LiveCrafts(row, wanted, ladders)
    local fixed = 0               -- merchant reagents per craft
    local ah = {}
    for _, p in ipairs(row.parts) do
        if p.from == "ah" and ladders[p.id] then
            local total = 0
            for _, l in ipairs(ladders[p.id]) do total = total + (l.qty or 0) end
            ah[#ah + 1] = { need = p.need, owned = Owned(p.id), ladder = ladders[p.id], i = 1, left = nil, scan = p.each,
                cap = math.floor(total * LIVE_BUFFER), taken = 0 }
        else
            fixed = fixed + (p.each or 0) * p.need
        end
    end
    local sale = row.sale or 0
    local minProfit = math.max(1, ns.db.minProfit or 0)
    local crafts, spend, profit = 0, 0, 0
    for _ = 1, wanted do
        local cost, ok = fixed, true
        local undo = {}
        for k, q in ipairs(ah) do
            undo[k] = { q.owned, q.i, q.left, q.taken }
            local need = q.need
            local fromBag = math.min(q.owned, need)
            q.owned, need = q.owned - fromBag, need - fromBag
            cost = cost + fromBag * (q.scan or 0)  -- what you carry counts at its scan price
            while need > 0 do
                local l = q.ladder[q.i]
                if not l or q.taken >= q.cap then ok = false; break end
                q.left = q.left or l.qty
                local take = math.min(q.left, need, q.cap - q.taken)
                cost, need, q.left = cost + take * l.price, need - take, q.left - take
                q.taken = q.taken + take
                if q.left == 0 then q.i, q.left = q.i + 1, nil end
            end
            if not ok then break end
        end
        if not ok or sale - cost < minProfit then
            for k, q in ipairs(ah) do
                if undo[k] then q.owned, q.i, q.left, q.taken = undo[k][1], undo[k][2], undo[k][3], undo[k][4] end
            end
            break
        end
        crafts, spend, profit = crafts + 1, spend + cost - fixed, profit + sale - cost
    end
    return crafts, spend, profit
end

-- Naowh's Shopping List takes every missing reagent, also those a merchant
-- sells for less than the auction house: name them, so they get bought there.
local function VendorHint(row, crafts, tag)
    local parts = {}
    for _, p in ipairs(row.parts) do
        if p.from == "vendor" then
            local name = C_Item.GetItemNameByID(p.id) or ("item " .. p.id)
            local have = C_Item.GetItemCount(p.id, true) or 0
            local buy = math.max(0, p.need * crafts - have)
            if buy > 0 then
                parts[#parts + 1] = ("%dx %s (%s each)"):format(buy, name, ns.Money(p.each or 0))
            end
        end
    end
    if #parts > 0 then
        print(tag .. "cheaper at a merchant than on the AH - buy there: " .. table.concat(parts, ", ")
            .. ". You can remove them from Naowh's Shopping List.")
    end
end

-- Round down so every reagent is bought in full stacks (e.g. 480, not 481).
-- Stays as it is when no such number fits or a stack size isn't known yet.
local function gcd(a, b) while b > 0 do a, b = b, a % b end return a end
function ns.RoundToStacks(row, n)
    local step = 1
    for _, p in ipairs(row.parts or {}) do
        local stack = select(8, C_Item.GetItemInfo(p.id))
        if not stack or stack < 1 then return n end
        local need = math.max(1, p.need or 1)
        local s = stack / gcd(stack, need)        -- crafts that use whole stacks of this reagent
        step = step / gcd(step, s) * s            -- for all reagents together
        if step > n then return n end
    end
    local r = math.floor(n / step) * step
    return r > 0 and r or n
end

-- Empty Naowh's Craft Queue and Shopping List. Naowh has no documented
-- call for it, so the usual names are tried; when none exists, the functions
-- it does offer are printed once (send them to fix this).
local CLEAR_NAMES = { "Clear", "ClearAll", "ClearQueue", "ClearList", "Wipe", "WipeAll", "RemoveAll" }
local clearReported = {}
local function ClearNaowh(t, what, tag)
    if type(t) ~= "table" then return false end
    for _, n in ipairs(CLEAR_NAMES) do
        local fn = t[n]
        if type(fn) == "function" and (pcall(fn) or pcall(fn, t)) then return true end
    end
    if not clearReported[what] then
        clearReported[what] = true
        local names = {}
        for k, v in pairs(t) do if type(v) == "function" then names[#names + 1] = tostring(k) end end
        table.sort(names)
        print(tag .. ("could not empty Naowh's %s (no clear function found). It offers: %s"):format(what,
            #names > 0 and table.concat(names, ", ") or "-"))
    end
    return false
end

-- fresh: empty the queue first; fresh == "full" (bags full at the auction
-- house) also rounds down to full reagent stacks.
local function Queue(row, crafts, label, tag, fresh)
    if fresh == "full" then
        local r = ns.RoundToStacks(row, crafts)
        if r < crafts then
            print(tag .. ("%d crafts, rounded down to full reagent stacks (%d would fit)."):format(r, crafts))
            crafts = r
        end
    end
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    if fresh then
        local P = nf and nf.Professions
        local q = ns.db.addToQueue and ClearNaowh(P and P.CraftQueue, "Craft Queue", tag)
        local s = ClearNaowh(shop, "Shopping List", tag)
        if q or s then
            print(tag .. ("emptied %s first."):format(q and s and "the Craft Queue and the Shopping List"
                or q and "the Craft Queue" or "the Shopping List"))
        end
    end
    if ns.db.addToQueue then
        local P = nf.Professions
        local queue = P.CraftQueue
        local S = P.Settings
        if not (queue and queue.AddWithShopping) then
            print(tag .. "Naowh's Craft Queue is not available.")
            return
        end
        if S and S.Get and not (S.Get("shoppingList") and S.Get("craftQueue")) then
            print(tag .. "turn on Shopping List and Crafting Queue in Naowh's Professions settings first.")
            return
        end
        local need = {}
        for _, p in ipairs(row.parts) do need[p.id] = p.need end
        queue.AddWithShopping({ recipeID = row.spell, name = row.name, icon = row.icon, need = need,
            output = row.item, made = row.made, prof = row.prof.id }, crafts)
        print(tag .. ("queued %d x %s (Naowh adds the missing materials to the Shopping List)."):format(crafts, label))
        VendorHint(row, crafts, tag)
        return
    end
    for _, p in ipairs(row.parts) do shop.AddItem(p.id, p.need * crafts) end
    print(tag .. ("added the materials for %d x %s to the Shopping List."):format(crafts, label))
    VendorHint(row, crafts, tag)
end

-- A row for any recipe (the Queue bags full button in Naowh's window).
function ns.BuildRow(prof, r)
    local nf = ns.Naowh()
    local reagents = nf and nf.Professions and nf.Professions.RecipeReagents and nf.Professions.RecipeReagents[r.spell]
    if not reagents then return nil end
    return Build(prof, r, reagents, ns.db)
end

-- Empty Naowh's Craft Queue and Shopping List, then queue exactly `crafts`.
function ns.QueueOnly(row, crafts)
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    return Queue(row, crafts, row.link or row.name or ("item " .. (row.item or "?")), tag, true)
end

-- Put one row's reagents on Naowh's Shopping List.
function ns.AddToShopping(row, crafts, fresh)
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    if not (shop and shop.AddItem) then
        print(tag .. "Naowh's Shopping List is not available.")
        return
    end
    local label = row.link or row.name or ("item " .. row.item)
    if ns.db.bagSpaceLimit then
        local fit, free = ns.CraftsThatFit(row, crafts)
        if fit == 0 then
            print(tag .. ("not enough bag space for even one %s (%d usable slots, 1 kept free)."):format(label, free))
            return
        end
        if fit < crafts then
            print(tag .. ("only %d of %d crafts fit in your bags (%d usable slots, 1 kept free)."):format(fit, crafts, free))
            crafts = fit
        end
    end
    -- AH reagents and the auction house open: check the real listings first
    local hasAH = false
    for _, p in ipairs(row.parts) do if p.from == "ah" then hasAH = true end end
    if not hasAH or not ahOpen or not row.sale then
        if hasAH and not ahOpen then
            print(tag .. "AH reagents priced from the scan (cheapest listing). At the auction house the real listings are checked.")
        end
        return Queue(row, crafts, label, tag, fresh)
    end
    -- a fresh "Check live" for at least this many crafts: use it as it is
    local lv = ns.LiveOf(row)
    if lv and lv.wanted >= crafts then
        local n = math.min(crafts, lv.n)
        if n == 0 then
            print(tag .. ("with the live prices not even one %s is worth it - nothing queued."):format(label))
            return
        end
        print(tag .. ("live prices (checked %ds ago): %d of %d crafts pay off."):format(math.floor(GetTime() - lv.t), n, crafts))
        return Queue(row, n, label, tag, fresh)
    end
    if live.busy then
        print(tag .. "still checking the last craft's listings - click again in a moment.")
        return
    end
    print(tag .. "checking the live auction listings ...")
    ns.LiveCheck(row, crafts, function(n, spend, profit)
        if n == nil then
            print(tag .. "the auction house did not answer in time - queued with the scan prices.")
            return Queue(row, crafts, label, tag, fresh)
        end
        if n == 0 then
            print(tag .. ("with the live prices not even one %s is worth it any more - nothing queued."):format(label))
            return
        end
        local scanCost = 0
        for _, p in ipairs(row.parts) do if p.from == "ah" then scanCost = scanCost + (p.each or 0) * p.need end end
        print(tag .. ("live prices: %d of %d crafts still pay off. AH reagents %s per craft (scan said %s), profit about %s in total.")
            :format(n, crafts, ns.Money(math.floor(spend / n + 0.5)), ns.Money(scanCost), ns.Money(math.floor(profit + 0.5))))
        return Queue(row, n, label, tag, fresh)
    end)
end

-- Reads the real listings of a row's AH reagents and walks the crafts with
-- them. done(crafts, AH spend, profit) or done(nil) when the auction house
-- is closed, busy or doesn't answer. The result is kept per recipe
-- (ns.LiveOf) for LIVE_FRESH seconds, so Queue uses it without asking again.
function ns.LiveCheck(row, crafts, done)
    local ahIDs = {}
    for _, p in ipairs(row.parts) do if p.from == "ah" then ahIDs[#ahIDs + 1] = p.id end end
    if #ahIDs == 0 or not ahOpen or live.busy or not row.sale then return done(nil) end
    live.busy = true
    local ladders, i = {}, 0
    local function Next()
        i = i + 1
        local id = ahIDs[i]
        if not id then
            live.busy = false
            local n, spend, profit = LiveCrafts(row, crafts, ladders)
            liveBySpell[row.spell] = { n = n, wanted = crafts, spend = spend, profit = profit, t = GetTime() }
            return done(n, spend, profit)
        end
        FetchLadder(id, function(ladder)
            if not ladder then
                live.busy = false
                return done(nil)
            end
            ladders[id] = ladder
            Next()
        end)
    end
    Next()
end

-- Every row at once, quick pass first: the scan's cheapest price is the best
-- a reagent can ever cost, so a recipe that doesn't pay off with it (or is
-- below Min profit) can't pay off live either and is skipped. The rest go by
-- what a bag full would earn at scan prices, best first, at most LIVE_TOP of
-- them. Each AH reagent is read once (and reused for LADDER_FRESH seconds),
-- then every row is walked with those listings.
-- wantedOf(row) = crafts to check; progress(i, total, skipped);
-- done(checked, skipped) or done(nil) when the auction house closed / busy.
local LIVE_TOP = 10
local LADDER_FRESH = 120
local ladderCache = {}        -- itemID -> { ladder, t }

function ns.LiveCheckAll(rows, wantedOf, progress, done)
    if not ahOpen or live.busy then return done(nil) end
    local minProfit = math.max(1, ns.db.minProfit or 0)
    local cands, skipped = {}, 0
    for _, row in ipairs(rows) do
        if row.sale and ns.RowHasAH(row) then
            local per = row.scanProfit or row.profit or 0
            local wanted = wantedOf(row) or 0
            if per >= minProfit and wanted > 0 then
                cands[#cands + 1] = { row = row, wanted = wanted, potential = per * wanted }
            else
                skipped = skipped + 1
            end
        end
    end
    table.sort(cands, function(a, b) return a.potential > b.potential end)
    while #cands > LIVE_TOP do table.remove(cands); skipped = skipped + 1 end
    if #cands == 0 then return done(0, skipped) end
    local ids, seen = {}, {}
    local now = GetTime()
    for _, c in ipairs(cands) do
        for _, p in ipairs(c.row.parts) do
            local cached = ladderCache[p.id]
            if p.from == "ah" and not seen[p.id] and not (cached and now - cached.t < LADDER_FRESH) then
                seen[p.id] = true
                ids[#ids + 1] = p.id
            end
        end
    end
    live.busy = true
    local i = 0
    local function Next()
        i = i + 1
        if progress then progress(i - 1, #ids, skipped) end
        local id = ids[i]
        if not id then
            live.busy = false
            local ladders, t = {}, GetTime()
            for itemID, e in pairs(ladderCache) do ladders[itemID] = e.ladder end
            for _, c in ipairs(cands) do
                local n, spend, profit = LiveCrafts(c.row, c.wanted, ladders)
                liveBySpell[c.row.spell] = { n = n, wanted = c.wanted, spend = spend, profit = profit, t = t }
            end
            return done(#cands, skipped)
        end
        if not ahOpen then live.busy = false; return done(nil) end
        FetchLadder(id, function(ladder)
            ladderCache[id] = { ladder = ladder or {}, t = GetTime() }   -- no answer: nothing listed counts
            Next()
        end)
    end
    Next()
end

function ns.RowHasAH(row)
    for _, p in ipairs(row and row.parts or {}) do if p.from == "ah" then return true end end
    return false
end

function ns.PendingCount()
    local n = 0
    for _ in pairs(pending) do n = n + 1 end
    return n
end

-- Items that never answered: give up on them so the list can show.
function ns.GiveUpPending()
    local now = GetTime()
    for id in pairs(pending) do failed[id] = now end
    wipe(pending)
end

-- Item data arriving: while loading, only the progress moves; the list is
-- calculated once, when the last item is in.
local waitFrame = CreateFrame("Frame")
waitFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
local queued = false
waitFrame:SetScript("OnEvent", function(_, _, itemID, success)
    if not pending[itemID] then return end
    pending[itemID] = nil
    answered[itemID] = true
    -- No data for this item: never ask again (asking again would answer with
    -- this event again, over and over).
    if success == false then failed[itemID] = GetTime() end
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        if ns.LoadProgress then ns.LoadProgress() end
    end)
end)
