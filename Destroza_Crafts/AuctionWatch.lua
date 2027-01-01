-- Destroza Crafts - Auction Watch: keeps you the newest auction at the
-- lowest price. While the auction house is open it reads the listings of the
-- items you have up for sale every few seconds and warns (sound, raid warning,
-- taskbar flash) when someone else's auction is the newest at the lowest
-- price. Counter posts one more from your bags at exactly that price (never
-- lower); Cancel old takes back your undercut and older duplicate auctions.
-- Posting and cancelling need a click or key press each - the game allows
-- nothing else. Searching runs on its own.
local _, ns = ...
local W = ns.W

local TAG = "|cffffd200Destroza Crafts:|r "
local ROW_H, MAX_ROWS, WIDTH = 44, 6, 770
local ANTI_DOUBLE = 3          -- seconds a Counter is locked after a post
local SEARCH_TIMEOUT = 5
local ALARM_GAP = 15           -- no second alarm for the same item within this
local MIN_INTERVAL, MAX_INTERVAL = 3, 120
local FOOT_H, SET_H = 32, 118

local AH = C_AuctionHouse
local PRICE_SORT = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }

-------------------------------------------------------------------------------
-- Settings (account-wide)
-------------------------------------------------------------------------------
local DEF = {
    on = true,            -- watcher and its window at the auction house
    interval = 30,        -- seconds between refreshes
    sound = true,
    flash = true,
    showSet = false,      -- the settings are unfolded
    repeatOn = false,     -- sound + flash again while you can counter
    repeatEvery = 15,     -- seconds between the repeats
    coin = true,          -- a sound when one of your auctions sells
    coinSound = "quest", -- which one (SALE_SOUNDS)
    duration = 1,         -- auction duration index for Counter (1 = shortest, cheapest deposit)
    cleanDupes = true,    -- Cancel old: also your older auctions at the lowest price
    floor = {},           -- [itemID] = copper: never counter below
    ignore = {},          -- [itemID] = true: not watched
    dep = {},             -- [auctionID] = { d = deposit, t = time, i = itemID }
    lastDep = {},         -- [itemID] = deposit of the last post
    stats = {},           -- { day, posts, cancels, fees }
    soldLog = {},         -- [itemID] = { { t = time(), p = copper each, q = count, o = seller }, ... }: likely sales (24 h)
    pos = nil,
}

local function DB()
    local db = ns.db
    if not db then return DEF end
    if type(db.ahw) ~= "table" then db.ahw = {} end
    local a = db.ahw
    for k, v in pairs(DEF) do
        if a[k] == nil then a[k] = type(v) == "table" and {} or v end
    end
    if type(a.interval) ~= "number" then a.interval = DEF.interval end
    a.sold = nil   -- old timestamp-only list (before the sold log)
    return a
end

local function Stats()
    local a = DB()
    local today = date("%Y-%m-%d")
    if a.stats.day ~= today then a.stats = { day = today, posts = 0, cancels = 0, fees = 0 } end
    return a.stats
end

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------
local owned = {}      -- [itemID] = { key, link, auctions = { { id, price } } }
local idToItem = {}   -- [auctionID] = itemID
local seen = {}       -- [itemID] = key: items watched this session (stay after a sale)
local state = {}      -- [itemID] = { lowest, top, owner, newestMine, t }
local lastAlarm = {}
local pendingPost     -- { itemID, deposit }
local cancelCost = {} -- [auctionID] = copper the cancel itself cost
local lockUntil = 0
local repeatLeft = 15
local countdown = 0
local frame

local function Paint() if frame and frame:IsShown() and frame.Paint then frame:Paint() end end

local function Ready()
    return not (AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady())
end

local function IsCommodity(key)
    local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
    return info and info.isCommodity
end

local function Watched()
    local out = {}
    for id, key in pairs(seen) do
        if not DB().ignore[id] then out[#out + 1] = { id = id, key = key } end
    end
    table.sort(out, function(x, y) return x.id < y.id end)
    return out
end

-------------------------------------------------------------------------------
-- Your auctions
-------------------------------------------------------------------------------
local ownedWait
local soldSeen, soldPrimed = {}, false   -- sold auctions already known this session
local OnSold                              -- set with the sale sound below

local function ReadOwned()
    wipe(owned)
    -- a sale: an auction that turned "sold" since the last read (the first
    -- read after opening the AH only learns what was sold before)
    local SOLD = Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1
    local fresh = 0
    for i = 1, (AH.GetNumOwnedAuctions and AH.GetNumOwnedAuctions() or 0) do
        local a = AH.GetOwnedAuctionInfo(i)
        if a and a.auctionID and a.status == SOLD and not soldSeen[a.auctionID] then
            soldSeen[a.auctionID] = true
            if soldPrimed then fresh = fresh + 1 end
        end
    end
    if not soldPrimed and OnSold then OnSold(0) end   -- priming: forget earlier notices
    soldPrimed = true
    if fresh > 0 and OnSold then OnSold(fresh) end
    local n = AH.GetNumOwnedAuctions and AH.GetNumOwnedAuctions() or 0
    local active = Enum.AuctionStatus and Enum.AuctionStatus.Active or 0
    for i = 1, n do
        local a = AH.GetOwnedAuctionInfo(i)
        if a and a.itemKey and a.auctionID and (a.status == nil or a.status == active) and a.buyoutAmount then
            local id = a.itemKey.itemID
            if not IsCommodity(a.itemKey) then
                local o = owned[id]
                if not o then
                    o = { key = a.itemKey, link = a.itemLink, auctions = {} }
                    owned[id] = o
                end
                o.auctions[#o.auctions + 1] = { id = a.auctionID, price = a.buyoutAmount / (a.quantity or 1) }
                idToItem[a.auctionID] = id
                local d = DB().dep[a.auctionID]
                if d and not d.i then
                    d.i = id
                    if (d.d or 0) > 0 then DB().lastDep[id] = d.d end
                end
                if not seen[id] then seen[id] = a.itemKey end
            end
        end
    end
end

local function QueryOwned(tries)
    tries = tries or 0
    if not (ns.AHOpen() and DB().on) then return end
    if not Ready() then
        if tries < 20 then C_Timer.After(0.3, function() QueryOwned(tries + 1) end) end
        return
    end
    AH.QueryOwnedAuctions(PRICE_SORT)
end

-------------------------------------------------------------------------------
-- Listings: who has the newest auction at the lowest price
-------------------------------------------------------------------------------
local function Alarm(id, text)
    if id then
        if GetTime() - (lastAlarm[id] or 0) < ALARM_GAP then return end
        lastAlarm[id] = GetTime()
    end
    local a = DB()
    repeatLeft = a.repeatEvery or 15
    print(TAG .. text)
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.3, b = 0.1 })
    end
    if a.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master") end
    if a.flash and FlashClientIcon then FlashClientIcon() end
end

local function ItemName(id)
    local o = owned[id]
    return (o and o.link) or C_Item.GetItemNameByID(id) or ("item " .. id)
end

-------------------------------------------------------------------------------
-- Likely sales of others: an auction of someone else that was among the
-- cheapest at the last refresh and is gone now - while it was not about to
-- run out (time left not "short") - was most likely bought. A cancel looks
-- the same; that is why it says "likely". Only compared between two reads at
-- most a few refreshes apart, so reopening the AH later counts nothing.
-------------------------------------------------------------------------------
local SOLD_KEEP = 24 * 3600       -- the log keeps the last 24 hours
local SOLD_MAX = 40               -- and at most this many entries per item
local SHORT = Enum.AuctionHouseTimeLeftBand and Enum.AuctionHouseTimeLeftBand.Short or 0

local function SoldList(id)
    local all = DB().soldLog
    local list = all[id]
    if not list then return nil end
    local now, kept = time(), {}
    for _, e in ipairs(list) do if now - e.t < SOLD_KEEP then kept[#kept + 1] = e end end
    while #kept > SOLD_MAX do table.remove(kept, 1) end
    all[id] = #kept > 0 and kept or nil
    return all[id]
end

-- items likely sold (counting stack sizes) in the last `secs` seconds
local function SoldCount(id, secs)
    local list = SoldList(id)
    if not list then return 0 end
    local now, n = time(), 0
    for _, e in ipairs(list) do if now - e.t < (secs or SOLD_KEEP) then n = n + (e.q or 1) end end
    return n
end

local function CheckSold(id, old, s, complete)
    if not (old and old.list and complete) then return end
    if GetTime() - old.t > math.max(90, (DB().interval or 30) * 3) then return end
    local cheapest = old.lowest
    if not cheapest then return end
    -- an auction of the same seller at the same price that is new now: he
    -- took his old one back and posted it again (to be newest) - not a sale
    local function Reposted(a)
        for bid, b in pairs(s.list) do
            if not old.list[bid] and b.owner and b.owner == a.owner and math.abs(b.p - a.p) <= 0.5 then return true end
        end
        return false
    end
    for aid, a in pairs(old.list) do
        if not s.list[aid] and not a.mine and a.p <= cheapest + 0.5 and a.left ~= SHORT and not Reposted(a) then
            local all = DB().soldLog
            all[id] = all[id] or {}
            table.insert(all[id], { t = time(), p = a.p, q = a.q or 1, o = a.owner })
        end
    end
end

local function ReadListings(key)
    local id = key.itemID
    local n = AH.GetNumItemSearchResults(key) or 0
    local lowest, best
    local list = {}
    for i = 1, n do
        local r = AH.GetItemSearchResultInfo(key, i)
        if r and r.auctionID and r.buyoutAmount and r.buyoutAmount > 0 then
            local mine = r.containsOwnerItem
            if not mine and r.owners then
                for _, o in ipairs(r.owners) do if o == "player" or o == UnitName("player") then mine = true end end
            end
            list[r.auctionID] = { p = r.buyoutAmount / (r.quantity or 1), q = r.quantity or 1,
                left = r.timeLeft, mine = mine and true or false, owner = r.owners and r.owners[1] }
        end
        if r and r.buyoutAmount and r.buyoutAmount > 0 then
            local p = r.buyoutAmount / (r.quantity or 1)
            if not lowest or p < lowest - 0.5 then
                lowest, best = p, r
            elseif math.abs(p - lowest) <= 0.5 and r.auctionID and best.auctionID and r.auctionID > best.auctionID then
                best = r      -- same price, newer auction (higher ID) is on top
            end
        end
    end
    local old = state[id]
    local s = { t = GetTime(), lowest = lowest, count = n, list = list }
    -- only a full answer can tell what is gone (an empty or cut-off one can't)
    local complete = n > 0 and (not AH.HasFullItemSearchResults or AH.HasFullItemSearchResults(key))
    if not complete then s.list = nil end
    CheckSold(id, old, s, complete)
    if best then
        local mine = best.containsOwnerItem
        if not mine and best.owners then
            for _, o in ipairs(best.owners) do if o == "player" or o == UnitName("player") then mine = true end end
        end
        s.top = mine and true or false
        s.owner = (not mine) and best.owners and best.owners[1] or nil
    else
        s.top = false
    end
    state[id] = s

    -- alarm: someone else took the top
    local hadTop = not old or old.top
    if not s.top and hadTop and lowest and owned[id] and #owned[id].auctions > 0 then
        local floor = DB().floor[id]
        local txt
        if floor and lowest < floor then
            txt = ("%s: lowest is %s - below your minimum %s. No counter."):format(ItemName(id), ns.Money(lowest), ns.Money(floor))
        else
            txt = ("%s: %s is newer at %s - Counter to be on top again."):format(ItemName(id), s.owner or "someone", ns.Money(lowest))
        end
        Alarm(id, txt)
    end
    Paint()
end

-- one search after the other (the AH answers one query at a time)
local queue, current = {}, nil
local NextSearch
NextSearch = function()
    if current or #queue == 0 then return end
    if not (ns.AHOpen() and DB().on) then wipe(queue); return end
    if (ns.AHBusy and ns.AHBusy()) or not Ready() then
        C_Timer.After(0.5, NextSearch)
        return
    end
    local it = table.remove(queue, 1)
    current = it
    it.timer = C_Timer.NewTimer(SEARCH_TIMEOUT, function()
        if current == it then current = nil; NextSearch() end
    end)
    AH.SendSearchQuery(it.key, PRICE_SORT, true)
end

local function SearchAll()
    wipe(queue)
    for _, w in ipairs(Watched()) do queue[#queue + 1] = { id = w.id, key = w.key } end
    NextSearch()
end

-- Switched off it asks the auction house nothing: every query keeps the
-- Post button (Naowh's, Blizzard's) grey until it is answered.
local function RefreshNow()
    if not (ns.AHOpen() and DB().on) then return end
    countdown = DB().interval
    if ownedWait then ownedWait:Cancel() end
    ownedWait = C_Timer.NewTimer(3, function() ownedWait = nil; SearchAll() end)   -- in case the owned list doesn't answer
    QueryOwned()
end
ns.AHWRefresh = RefreshNow

-------------------------------------------------------------------------------
-- Counter: one more from your bags at the lowest price (hardware event!)
-------------------------------------------------------------------------------
local function NumSlots(bag)
    if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
    return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function SlotItem(bag, slot)
    if C_Container and C_Container.GetContainerItemID then return C_Container.GetContainerItemID(bag, slot) end
    return GetContainerItemID and GetContainerItemID(bag, slot)
end

local function FindInBags(id)
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, NumSlots(bag) do
            if SlotItem(bag, slot) == id then
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                local ok, valid = true, true
                if AH.IsSellItemValid then ok, valid = pcall(AH.IsSellItemValid, loc, false) end
                if not ok or valid then return loc end
            end
        end
    end
end

local function BagCount(id)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
    return GetItemCount and GetItemCount(id) or 0
end

-- why Counter can't run for this item now (nil = it can)
local function CounterBlock(id)
    local s = state[id]
    if not ns.AHOpen() then return "AH closed" end
    if not (s and s.lowest) then return "no listings read yet" end
    if s.top then return "you are on top" end
    local floor = DB().floor[id]
    if floor and s.lowest < floor then return "below your minimum" end
    if BagCount(id) < 1 then return "none in your bags" end
    if GetTime() < lockUntil then return "just posted" end
end

local function Counter(id)
    local why = CounterBlock(id)
    if why then print(TAG .. ItemName(id) .. ": no counter - " .. why .. "."); return end
    local price = math.floor(state[id].lowest + 0.5)       -- matched, never lower
    local loc = FindInBags(id)
    if not loc then print(TAG .. ItemName(id) .. ": none in your bags that can be sold."); return end
    local dur = DB().duration
    local dep = AH.CalculateItemDeposit and AH.CalculateItemDeposit(loc, dur, 1) or 0
    local ok, err = pcall(AH.PostItem, loc, dur, 1, nil, price)
    if not ok then print(TAG .. "posting failed: " .. tostring(err)); return end
    pendingPost = { id = id, deposit = dep or 0 }
    lockUntil = GetTime() + ANTI_DOUBLE
    Paint()
end
ns.AHWCounter = Counter

-- the first watched item that needs a counter (for the key binding)
function DestrozaCrafts_AHCounter()
    for _, w in ipairs(Watched()) do
        local s = state[w.id]
        if s and not s.top and not CounterBlock(w.id) then return Counter(w.id) end
    end
    print(TAG .. "nothing to counter - you are on top everywhere (or below your minimum / none in bags).")
end

-------------------------------------------------------------------------------
-- Cancel old: undercut auctions, and older ones at the lowest price
-------------------------------------------------------------------------------
local function CancelList()
    local out = {}
    local clean = DB().cleanDupes
    for id, o in pairs(owned) do
        local s = state[id]
        if s and s.lowest and not DB().ignore[id] then
            local newest
            for _, a in ipairs(o.auctions) do
                if math.abs(a.price - s.lowest) <= 0.5 and (not newest or a.id > newest.id) then newest = a end
            end
            for _, a in ipairs(o.auctions) do
                if a.price > s.lowest + 0.5 then
                    out[#out + 1] = { id = a.id, item = id, why = "undercut" }
                elseif clean and newest and a ~= newest then
                    out[#out + 1] = { id = a.id, item = id, why = "older" }
                end
            end
        end
    end
    table.sort(out, function(x, y) return x.id < y.id end)    -- oldest first
    return out
end

local function CancelNext()
    if not ns.AHOpen() then print(TAG .. "open the auction house first."); return end
    for _, c in ipairs(CancelList()) do
        if not AH.CanCancelAuction or AH.CanCancelAuction(c.id) then
            cancelCost[c.id] = AH.GetCancelCost and AH.GetCancelCost(c.id) or 0
            local ok, err = pcall(AH.CancelAuction, c.id)
            if not ok then print(TAG .. "cancel failed: " .. tostring(err)) end
            return
        end
    end
    print(TAG .. "nothing to cancel.")
end
DestrozaCrafts_AHCancel = CancelNext

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
-- money that left your purse, to read the real deposit of a post (and a
-- cancel fee, if any): { t, amt, used }
local prevMoney = GetMoney and GetMoney() or nil
local drops = {}
-- A deposit is a small share of the price; bigger money changes (an AH
-- purchase, a repair, mats bought at the same moment) are never a deposit.
local function DepositCap()
    local top = 0
    for _, s in pairs(state) do if s.lowest and s.lowest > top then top = s.lowest end end
    for _, o in pairs(owned) do
        for _, a in ipairs(o.auctions) do if a.price > top then top = a.price end end
    end
    return top > 0 and top * 0.05 or 200000     -- 5% of the price, else 20g
end

local function TakeDrop(window, cap)
    for k = #drops, 1, -1 do
        local x = drops[k]
        if not x.used and GetTime() - x.t <= window and x.amt <= cap then
            x.used = true
            return x.amt
        end
    end
end

local PlaySale   -- set with the window code below

-- "A buyer has been found for your auction of %s." in the client's language
local SOLD_PATTERN
if type(ERR_AUCTION_SOLD_S) == "string" then
    SOLD_PATTERN = "^" .. ERR_AUCTION_SOLD_S:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", ".+") 
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "OWNED_AUCTIONS_UPDATED",
    "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_CANCELED", "BAG_UPDATE_DELAYED",
    "PLAYER_MONEY", "PLAYER_ENTERING_WORLD", "CHAT_MSG_SYSTEM",
    "AUCTION_HOUSE_SHOW_NOTIFICATION", "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" }) do
    pcall(ev.RegisterEvent, ev, e)
end

local ticker
local function StartTicker()
    if ticker then return end
    ticker = C_Timer.NewTicker(1, function()
        if not (ns.AHOpen() and DB().on) then return end
        countdown = countdown - 1
        if countdown <= 0 then RefreshNow() end
        -- repeat sound and flash while an item can be countered
        local a = DB()
        local due = false
        if a.repeatOn then
            for _, w in ipairs(Watched()) do
                local s = state[w.id]
                if s and s.lowest and not s.top and not CounterBlock(w.id) then due = true; break end
            end
        end
        if due then
            repeatLeft = repeatLeft - 1
            if repeatLeft <= 0 then
                repeatLeft = a.repeatEvery or 15
                if a.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master") end
                if a.flash and FlashClientIcon then FlashClientIcon() end
            end
        else
            repeatLeft = a.repeatEvery or 15
        end
        Paint()
    end)
end

local BuildFrame, ShowFrame

ev:SetScript("OnEvent", function(_, event, arg)
    if event == "AUCTION_HOUSE_SHOW" then
        wipe(state); wipe(seen); wipe(lastAlarm)
        soldPrimed = false
        if DB().on then
            C_Timer.After(0.5, function()
                ShowFrame()
                RefreshNow()
            end)
        end
        StartTicker()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        wipe(queue); current = nil
        if frame then frame:Hide() end
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        ReadOwned()
        if ownedWait then ownedWait:Cancel(); ownedWait = nil; SearchAll() end
        Paint()
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        local key = arg
        if type(key) ~= "table" or not key.itemID then return end
        if seen[key.itemID] and not DB().ignore[key.itemID] then ReadListings(key) end
        if current and current.id == key.itemID then
            if current.timer then current.timer:Cancel() end
            current = nil
            NextSearch()
        end
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        local post, id = pendingPost, arg
        pendingPost = nil
        C_Timer.After(0.5, function()
            -- the deposit as it left your purse (any post, also Naowh's); the
            -- game's own estimate only when no money change is seen
            local d = TakeDrop(3, DepositCap()) or (post and post.deposit) or 0
            if id then
                local item = (post and post.id) or idToItem[id]
                DB().dep[id] = { d = d, t = time(), i = item }
                if item and d > 0 then DB().lastDep[item] = d end
                if post then idToItem[id] = post.id end
            end
            if post then
                local st = Stats()
                st.posts = st.posts + 1
                print(TAG .. ("%s posted at %s (deposit %s)."):format(ItemName(post.id),
                    ns.Money(state[post.id] and state[post.id].lowest or 0), ns.Money(d)))
            end
            Paint()
        end)
        C_Timer.After(1, RefreshNow)
    elseif event == "AUCTION_CANCELED" then
        local id = arg
        C_Timer.After(0.5, function()
            local st = Stats()
            local item = id and idToItem[id]
            local d = id and DB().dep[id]
            local lost = (d and d.d and d.d > 0 and d.d) or (item and DB().lastDep[item]) or 0
            local fee = id and cancelCost[id] or 0                         -- a cancel fee, if the game names one
            if fee > 0 and fee <= DepositCap() then lost = lost + fee end
            st.cancels = st.cancels + 1
            st.fees = st.fees + lost
            if id then DB().dep[id] = nil; cancelCost[id] = nil end
            Paint()
        end)
        C_Timer.After(1, RefreshNow)
    elseif event == "PLAYER_MONEY" then
        local m = GetMoney()
        if prevMoney and m < prevMoney then drops[#drops + 1] = { t = GetTime(), amt = prevMoney - m } end
        prevMoney = m
        while #drops > 10 do table.remove(drops, 1) end
    elseif event == "CHAT_MSG_SYSTEM" then
        if SOLD_PATTERN and type(arg) == "string" and arg:match(SOLD_PATTERN) and OnSold then OnSold() end
    elseif event == "AUCTION_HOUSE_SHOW_NOTIFICATION" or event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
        local N = Enum.AuctionHouseNotification
        if N and arg == N.AuctionSold and OnSold then OnSold() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        prevMoney = GetMoney()
    elseif event == "BAG_UPDATE_DELAYED" then
        Paint()
    end
end)

-- old deposit entries go after 3 days (auctions last at most 2)
C_Timer.After(5, function()
    -- 1.57.1: before, AH purchases right next to a post or cancel were
    -- counted as deposits. Clear what was learned and today's fee sum once.
    local a = DB()
    if not a.feeFix1 then
        a.feeFix1 = true
        wipe(a.dep); wipe(a.lastDep)
        Stats().fees = 0
    end
    local dep = DB().dep
    for k, v in pairs(dep) do if type(v) ~= "table" or time() - (v.t or 0) > 3 * 86400 then dep[k] = nil end end
end)

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local function ParseMoney(text)
    text = (text or ""):lower():gsub(",", ".")
    if text:match("^%s*$") then return nil end
    local g, s, c = text:match("([%d%.]+)%s*g"), text:match("(%d+)%s*s"), text:match("(%d+)%s*c")
    if not (g or s or c) then g = text:match("([%d%.]+)") end
    local v = (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)
    return v > 0 and math.floor(v + 0.5) or nil
end

local function PlainMoney(copper)
    if not copper then return "" end
    local g, s = math.floor(copper / 10000), math.floor(copper / 100) % 100
    return s > 0 and ("%dg %ds"):format(g, s) or ("%dg"):format(g)
end

local DUR_TEXT = {
    _G.AUCTION_DURATION_ONE or "Short", _G.AUCTION_DURATION_TWO or "Medium", _G.AUCTION_DURATION_THREE or "Long",
}

-- the item's auction page: the AH's own list of every auction of it (as when
-- you pick it in the search results). When Naowh's window covers the AH, its
-- own listing of the item instead. Shift/Ctrl-click links it.
local function OpenItemPage(id)
    local o = owned[id]
    local link = o and o.link or select(2, C_Item.GetItemInfo(id))
    if IsModifiedClick() and link then HandleModifiedItemClick(link); return end
    local nf = _G.NaowhForever
    local win = nf and nf.Market and nf.Market.Window
    local covered = win and win.Covering and win.Covering()
    local ah = _G.AuctionHouseFrame
    local key = (o and o.key) or seen[id] or AH.MakeItemKey(id)
    if not covered and ah and ah:IsShown() and ah.SelectBrowseResult then
        if pcall(ah.SelectBrowseResult, ah, { itemKey = key }) then return end
    end
    if nf and nf.MarketSearchItem and pcall(nf.MarketSearchItem, id) then return end
    print(TAG .. "couldn't open the item's page.")
end

-- sounds for a sale, picked with a right-click on "Sale coin"
local function Play(kit, fallback)
    pcall(PlaySound, kit or fallback, "Master")
end
local SALE_SOUNDS = {
    { key = "quest", text = "Quest complete", play = function() Play(SOUNDKIT.IG_QUEST_LIST_COMPLETE, 878) end },
    { key = "ready", text = "Ready check", play = function() Play(SOUNDKIT.READY_CHECK, 8960) end },
    { key = "levelup", text = "Level up", play = function() Play(SOUNDKIT.LEVEL_UP, 888) end },
    { key = "coin", text = "Coin (single)", play = function() Play(SOUNDKIT.LOOT_WINDOW_COIN_SOUND, 120) end },
}
local function SaleSound()
    local want = DB().coinSound
    for _, s in ipairs(SALE_SOUNDS) do if s.key == want then return s end end
    return SALE_SOUNDS[1]
end
PlaySale = function() SaleSound().play() end
-- one sound per sale, however many signs of it arrive: the chat line and the
-- AH notification come together (one sale within 3 s); the auction turning
-- "sold" in your list comes with a later refresh and only sounds for sales
-- no notice was heard for. OnSold() = a notice, OnSold(n) = n sold in the list,
-- OnSold(0) = the list was read fresh (notices before it are forgotten).
local lastSale, noticed, noticedAt = 0, 0, 0
OnSold = function(listed)
    if listed then
        if listed == 0 or GetTime() - noticedAt > 300 then noticed = 0 end
        local new = listed - noticed
        noticed = math.max(0, noticed - listed)
        if new <= 0 then return end
        lastSale = GetTime()
        if DB().coin then PlaySale() end
        return
    end
    if GetTime() - lastSale < 3 then return end
    lastSale = GetTime()
    noticed, noticedAt = noticed + 1, GetTime()
    if DB().coin then PlaySale() end
end

local function SaleSoundMenu()
    local items = {}
    for _, snd in ipairs(SALE_SOUNDS) do
        items[#items + 1] = {
            text = (snd.key == SaleSound().key and "|cff50e050>|r " or "   ") .. snd.text,
            func = function() DB().coinSound = snd.key; snd.play() end,
            tip = "Click: use this sound and hear it. Right-click Sale coin again to try the next.",
        }
    end
    W.OpenMenu("Sound when something sells", items)
end

-- a switch with a test on right-click (left-click still switches)
local function TestOnRightClick(check, test)
    check:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local onClick = check:GetScript("OnClick")
    check:SetScript("OnClick", function(self, button, ...)
        if button == "RightButton" then return test() end
        if onClick then return onClick(self, button, ...) end
    end)
end

local function MakeRow(parent, i)
    local l = CreateFrame("Button", nil, parent)
    l:SetHeight(ROW_H)
    l:SetPoint("TOPLEFT", 8, -34 - (i - 1) * ROW_H)
    l:SetPoint("RIGHT", -8, 0)
    l:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    l.bg = l:CreateTexture(nil, "BACKGROUND")
    l.bg:SetAllPoints()
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(30, 30)
    l.icon:SetPoint("LEFT", 4, 0)
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.name = W.Text(l, 12, 1)
    l.name:SetPoint("TOPLEFT", l.icon, "TOPRIGHT", 8, -1)
    l.name:SetWidth(340)
    l.sub = W.Text(l, 10, 0.9)
    l.sub:SetPoint("BOTTOMLEFT", l.icon, "BOTTOMRIGHT", 8, 1)
    l.sub:SetWidth(380)

    l.counter = W.Button(l, "Counter", 74, 26, function(self) Counter(self:GetParent().id) end,
        "Posts one more from your bags at exactly the lowest price (matched, never lower) - with the same price, the newest auction is on top. One click = one post. Key binding: Esc > Key Bindings > AddOns > Destroza Crafts.")
    l.counter:SetPoint("RIGHT", -4, 0)
    l.counter:SetMotionScriptsWhileDisabled(true)

    l.floor = CreateFrame("EditBox", nil, l)
    l.floor:SetSize(70, 22)
    l.floor:SetPoint("RIGHT", l.counter, "LEFT", -8, 0)
    W.Skin(l.floor, 0.6, 0.15, 0.03, 0.025, 0.02)
    W.SetFont(l.floor, 11)
    l.floor:SetTextInsets(5, 5, 0, 0)
    l.floor:SetAutoFocus(false)
    l.floor:SetScript("OnEscapePressed", function(self) self:ClearFocus(); Paint() end)
    l.floor:SetScript("OnEnterPressed", function(self)
        DB().floor[l.id] = ParseMoney(self:GetText())
        self:ClearFocus()
        Paint()
    end)
    l.floor:SetScript("OnEditFocusLost", function(self)
        DB().floor[l.id] = ParseMoney(self:GetText())
        Paint()
    end)
    l.floor:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Minimum price", 1, 1, 1)
        GameTooltip:AddLine("Below this, Counter stays off and the alarm says so - so a price war doesn't run down to nothing. Type e.g. 350 or 350g 50s, Enter. Empty = no minimum.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    l.floor:SetScript("OnLeave", GameTooltip_Hide)
    -- likely sales of others: count of the last 24 h; hover = when, how many,
    -- what price, who; right-click clears the list of this item
    l.sold = W.Button(l, "", 64, 22, function(self, mouse)
        if mouse == "RightButton" then DB().soldLog[self:GetParent().id] = nil; Paint() end
    end)
    l.sold:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    l.sold:SetPoint("RIGHT", l.floor, "LEFT", -8, 0)
    l.sold:HookScript("OnEnter", function(self)
        local id = self:GetParent().id
        local list = id and SoldList(id)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Likely sold - " .. ItemName(id), 1, 1, 1)
        GameTooltip:AddLine("Others' cheapest auctions that disappeared before running out. A cancel looks the same, so: likely.", 0.75, 0.75, 0.75, true)
        GameTooltip:AddLine(" ")
        if list then
            local today = date("%d.%m.")
            for i = #list, 1, -1 do
                local e = list[i]
                local day = date("%d.%m.", e.t)
                GameTooltip:AddDoubleLine(
                    (day ~= today and (day .. " ") or "") .. date("%H:%M", e.t) .. "   " .. (e.q or 1) .. "x  " .. (e.o or "someone"),
                    ns.Money(e.p) .. " each", 0.9, 0.9, 0.9, 1, 1, 1)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Last hour", tostring(SoldCount(id, 3600)), 0.7, 0.85, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Last 24 hours", tostring(SoldCount(id)), 0.7, 0.85, 1, 1, 1, 1)
        end
        GameTooltip:AddLine("Right-click: clear this list", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    l.sold:HookScript("OnLeave", GameTooltip_Hide)
    l.soldLabel = W.Text(l, 9, W.SECTION_A)
    l.soldLabel:SetPoint("BOTTOM", l.sold, "TOP", 0, 1)
    l.soldLabel:SetText("SOLD 24H")

    l.minLabel = W.Text(l, 9, W.SECTION_A)
    l.minLabel:SetPoint("BOTTOM", l.floor, "TOP", 0, 1)
    l.minLabel:SetText("MIN")

    l:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            DB().ignore[self.id] = not DB().ignore[self.id] or nil
            Paint()
            return
        end
        OpenItemPage(self.id)
    end)
    l:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local o = owned[self.id]
        if o and o.link then GameTooltip:SetHyperlink(o.link) else GameTooltip:AddLine(ItemName(self.id), 1, 1, 1) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: open its auction page", 0.6, 0.8, 1)
        GameTooltip:AddLine(DB().ignore[self.id] and "Right-click: watch again" or "Right-click: stop watching this item", 0.6, 0.8, 1)
        GameTooltip:Show()
    end)
    l:SetScript("OnLeave", GameTooltip_Hide)
    return l
end

BuildFrame = function()
    if frame then return end
    local f = CreateFrame("Frame", "DestrozaCraftsAuctionWatch", UIParent)
    frame = f
    f:SetSize(WIDTH, 200)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        DB().pos = { p, rp, x, y }
    end)
    W.Skin(f, 0.95, 0.15)
    local pos = DB().pos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -40, 160) end

    f.title = W.Text(f, 11, 1)
    f.title:SetPoint("TOPLEFT", 10, -10)
    f.title:SetText("|cffffd200AUCTION WATCH|r")
    f.timer = W.Text(f, 10, W.DIM_A)
    f.timer:SetPoint("LEFT", f.title, "RIGHT", 10, 0)

    local close = W.Button(f, "x", 20, 20, function() f:Hide() end, "Hide the window. The watcher keeps running while the auction house is open; /dcah or the switch under Naowh's Scan Prices shows it again.")
    close:SetPoint("TOPRIGHT", -6, -6)
    local refresh = W.Button(f, "Refresh now", 96, 20, function() RefreshNow() end, "Reads your auctions and their listings right away.")
    refresh:SetPoint("RIGHT", close, "LEFT", -6, 0)
    f.setBtn = W.Button(f, "Settings", 76, 20, function()
        DB().showSet = not DB().showSet
        f:Paint()
    end, "Shows or hides the settings: refresh time, Counter duration, Cancel old, alarm sound, flash, repeat and the sale sound.")
    f.setBtn:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
    f.setBtn:HookScript("OnLeave", function(self)
        if DB().showSet then local r, g, b = W.Accent(); W.SetBorder(self, r, g, b, 0.8) end
    end)

    f.lines = {}
    for i = 1, MAX_ROWS do f.lines[i] = MakeRow(f, i) end
    f.empty = W.Text(f, 11, W.DIM_A)
    f.empty:SetPoint("TOPLEFT", 14, -44)
    f.empty:SetWidth(WIDTH - 28)
    f.empty:SetWordWrap(true)

    -- action bar: Cancel old + fees
    f.foot = CreateFrame("Frame", nil, f)
    f.foot:SetHeight(FOOT_H)
    f.cancel = W.Button(f.foot, "Cancel old", 120, 24, function() CancelNext() end,
        "Each click cancels one of your old auctions, the oldest first: those that are undercut and (if \"Cancel older at same price\" is on in the settings) your older ones at the lowest price - your newest at the lowest price stays. The deposit of a cancelled auction is lost. Key binding: Esc > Key Bindings > AddOns > Destroza Crafts.")
    f.cancel:SetPoint("LEFT", 0, 0)
    f.cancel:HookScript("OnLeave", function(self)   -- keep the red look after hover
        if self.red then
            W.SetBorder(self, 1, 0.25, 0.25, 0.8)
            self.text:SetTextColor(1, 0.35, 0.35, 1)
        end
    end)
    f.stats = W.Text(f.foot, 10, 0.85)
    f.stats:SetPoint("LEFT", f.cancel, "RIGHT", 12, 0)
    f.stats:SetPoint("RIGHT", 0, 0)
    f.stats:SetJustifyH("RIGHT")

    -- settings, folded away behind the Settings button: Refresh | Posting | Alarm
    local set = CreateFrame("Frame", nil, f)
    f.set = set
    set:SetHeight(SET_H)
    set.line = set:CreateTexture(nil, "BORDER")
    set.line:SetColorTexture(1, 1, 1, 0.08)
    set.line:SetHeight(1)
    set.line:SetPoint("TOPLEFT", 0, 0)
    set.line:SetPoint("TOPRIGHT", 0, 0)
    local COL = { 0, 250, 500 }
    local function Head(x, text)
        local h = W.Section(set, text)
        h:SetPoint("TOPLEFT", x, -10)
        return h
    end
    Head(COL[1], "Refresh")
    Head(COL[2], "Posting")
    Head(COL[3], "Alarm")

    -- Refresh
    f.interval = W.Slider(set, "Refresh every", MIN_INTERVAL, MAX_INTERVAL, 1,
        function() return DB().interval end,
        function(v)
            v = math.max(MIN_INTERVAL, math.min(MAX_INTERVAL, math.floor(v + 0.5)))
            DB().interval = v
            countdown = math.min(countdown, v)
            Paint()
        end,
        function(v) return v .. " s" end,
        ("How often your auctions and their listings are read (%d-%d s). Click the number to type one. Very short times with many items: the searches simply queue up, the AH answers one at a time."):format(MIN_INTERVAL, MAX_INTERVAL))
    f.interval:SetPoint("TOPLEFT", COL[1], -28)
    f.interval:SetWidth(210)

    -- Posting
    local durLabel = W.Text(set, 11, 0.9)
    durLabel:SetPoint("TOPLEFT", COL[2], -28)
    durLabel:SetText("Counter posts for")
    local durItems = {}
    for d = 1, 3 do
        durItems[d] = { text = DUR_TEXT[d], get = function() return DB().duration == d end, set = function() DB().duration = d end,
            tip = "Duration for Counter posts. The shortest has the smallest deposit - what a cancel costs you." }
    end
    f.duration = W.Segment(set, durItems, 22)
    f.duration:SetPoint("TOPLEFT", COL[2], -44)
    f.duration:SetWidth(215)
    f.dupes = W.Check(set, "Cancel older at same price", function() return DB().cleanDupes end,
        function(v) DB().cleanDupes = v; Paint() end,
        "On: Cancel old also takes back your older auctions at the lowest price and keeps only the newest. Off: only undercut ones.")
    f.dupes:SetPoint("TOPLEFT", COL[2], -76)
    f.dupes:SetWidth(215)

    -- Alarm
    f.sound = W.Check(set, "Sound", function() return DB().sound end, function(v) DB().sound = v end, "Raid warning sound with the alarm (Master channel: plays even with sound effects muted).\n\n|cff99ccffRight-click: test - shows the warning text and plays the sound.|r")
    TestOnRightClick(f.sound, function()
        RaidNotice_AddMessage(RaidWarningFrame, "Auction Watch: test alarm - this is how a warning looks.", ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.3, b = 0.1 })
        PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master")
    end)
    f.sound:SetPoint("TOPLEFT", COL[3], -26)
    f.sound:SetWidth(110)
    f.flash = W.Check(set, "Flash", function() return DB().flash end, function(v) DB().flash = v end, "Flash WoW in the taskbar with the alarm (when it's in the background).\n\n|cff99ccffRight-click: test - flashes the taskbar. Windows only shows it while WoW is in the background.|r")
    TestOnRightClick(f.flash, function()
        if FlashClientIcon then FlashClientIcon() end
        print(TAG .. "taskbar flash sent - it only shows while WoW is in the background.")
    end)
    f.flash:SetPoint("LEFT", f.sound, "RIGHT", 24, 0)
    f.flash:SetWidth(110)
    f.coin = W.Check(set, "Sale sound", function() return DB().coin end, function(v)
        DB().coin = v
    end, "A sound when one of your auctions sells (any item, also with the auction house closed).\n\n|cff99ccffRight-click: pick the sound - a click in the list plays it.|r")
    TestOnRightClick(f.coin, SaleSoundMenu)
    f.coin:SetPoint("TOPLEFT", COL[3], -50)
    f.coin:SetWidth(110)
    -- repeat: sound and flash again while you could counter
    f.rep = W.Check(set, "Repeat", function() return DB().repeatOn end, function(v)
        DB().repeatOn = v
        repeatLeft = DB().repeatEvery
        if f.repEvery then f.repEvery:Update() end
    end, "While you are not on top and Counter is possible (not below your minimum, one in your bags), Sound and Flash come again every few seconds - so you don't miss reposting. Stops once you are on top again.")
    f.rep:SetPoint("LEFT", f.coin, "RIGHT", 24, 0)
    f.rep:SetWidth(110)
    f.repEvery = W.Slider(set, "Repeat every", 5, 120, 1,
        function() return DB().repeatEvery end,
        function(v)
            v = math.max(5, math.min(120, math.floor(v + 0.5)))
            DB().repeatEvery = v
            repeatLeft = math.min(repeatLeft, v)
        end,
        function(v) return v .. " s" end,
        "How often the alarm sound and flash repeat (5-120 s). Click the number to type one.")
    f.repEvery:SetPoint("TOPLEFT", COL[3], -78)
    f.repEvery:SetWidth(244)
    f.repEvery:SetActiveWhen(function() return DB().repeatOn end, "Turn on Repeat first.")

    function f:PaintTimer()
        self.timer:SetText(("next refresh in %ds"):format(math.max(0, countdown)))
    end

    function f:Paint()
        local r, g, b = W.Accent()
        local list = {}
        for id in pairs(seen) do list[#list + 1] = id end
        table.sort(list, function(x, y)
            local ix, iy = DB().ignore[x] and 1 or 0, DB().ignore[y] and 1 or 0
            if ix ~= iy then return ix < iy end
            return x < y
        end)
        local shown = math.min(#list, MAX_ROWS)
        for i, l in ipairs(self.lines) do
            local id = list[i]
            l.id = id
            l:SetShown(id ~= nil)
            if id then
                local s, o, ign = state[id], owned[id], DB().ignore[id]
                local mine = o and #o.auctions or 0
                l.icon:SetTexture(C_Item.GetItemIconByID(id) or 134400)
                l.icon:SetDesaturated(ign and true or false)
                local sold = SoldCount(id)
                l.name:SetText(ItemName(id) .. ("  |cff999999%d listed · %d in bags|r"):format(mine, BagCount(id)))
                l.sold.text:SetText(sold > 0 and ("|cff8cd9ff~%d|r"):format(sold) or "|cff6060600|r")
                local sub, tint
                local floor = DB().floor[id]
                if ign then
                    sub, tint = "|cff888888not watched (right-click to watch)|r", nil
                elseif not (s and s.lowest) then
                    sub = "|cff999999reading listings...|r"
                elseif s.top then
                    sub, tint = ("|cff50e050On top|r - newest at %s"):format(ns.Money(s.lowest)), { 0.2, 0.9, 0.3 }
                elseif floor and s.lowest < floor then
                    sub, tint = ("|cffff9933Below your minimum|r - lowest %s"):format(ns.Money(s.lowest)), { 1, 0.6, 0.2 }
                else
                    sub, tint = ("|cffff5050%s is newer|r at %s"):format(s.owner or "Someone", ns.Money(s.lowest)), { 1, 0.25, 0.25 }
                    local myLow
                    for _, a in ipairs(o and o.auctions or {}) do myLow = math.min(myLow or a.price, a.price) end
                    if myLow and myLow > s.lowest + 0.5 then sub = sub .. ("  |cff999999(yours %s)|r"):format(ns.Money(myLow)) end
                end
                if s and s.t and not ign then sub = sub .. ("  |cff777777%ds ago|r"):format(GetTime() - s.t) end
                l.sub:SetText(sub)
                l.bg:SetColorTexture(tint and tint[1] or 1, tint and tint[2] or 1, tint and tint[3] or 1, tint and 0.07 or (i % 2 == 0 and 0.025 or 0))
                if not l.floor:HasFocus() then l.floor:SetText(PlainMoney(floor)) end
                local why = CounterBlock(id)
                l.counter:SetEnabled(not why and not ign)
                l.counter:SetAlpha((not why and not ign) and 1 or 0.35)
                if not why and not ign then W.SetBorder(l.counter, r, g, b, 0.8) else W.SetBorder(l.counter, 1, 1, 1, 0.15) end
                l.counter.text:SetText(why == "just posted" and "Posted" or "Counter")
            end
        end
        self.empty:SetShown(shown == 0)
        self.empty:SetText("No auctions of yours yet. Post one (e.g. with Naowh) - it is watched from the next refresh on.\n|cff999999Commodities (stacking goods) have no order by time and are not watched.|r")
        local n = #CancelList()
        self.cancel.text:SetText(("Cancel old (%d)"):format(n))
        self.cancel:SetAlpha(n > 0 and 1 or 0.45)
        self.cancel.red = n > 0
        if n > 0 then
            self.cancel.text:SetTextColor(1, 0.35, 0.35, 1)
            if not self.cancel:IsMouseOver() then W.SetBorder(self.cancel, 1, 0.25, 0.25, 0.8) end
            if self.cancel._bg then self.cancel._bg:SetColorTexture(0.35, 0.04, 0.04, 0.6) end
        else
            self.cancel.text:SetTextColor(1, 1, 1, 0.9)
            W.SetBorder(self.cancel, 1, 1, 1, 0.15)
            if self.cancel._bg then self.cancel._bg:SetColorTexture(0.03, 0.025, 0.02, 0.6) end
        end
        local st = Stats()
        self.stats:SetText(("Today: %d counters · %d cancelled · |cffff6060%s|r fees lost"):format(st.posts, st.cancels, ns.Money(st.fees)))
        local rows = math.max(1, shown)
        self.foot:ClearAllPoints()
        self.foot:SetPoint("TOPLEFT", 8, -34 - rows * ROW_H - 4)
        self.foot:SetPoint("RIGHT", -8, 0)
        local open = DB().showSet
        self.set:SetShown(open)
        self.set:ClearAllPoints()
        self.set:SetPoint("TOPLEFT", self.foot, "BOTTOMLEFT", 0, -4)
        self.set:SetPoint("RIGHT", -8, 0)
        local rr, rg, rb = W.Accent()
        if open then W.SetBorder(self.setBtn, rr, rg, rb, 0.8) elseif not self.setBtn:IsMouseOver() then W.SetBorder(self.setBtn, 1, 1, 1, 0.15) end
        self:SetHeight(34 + rows * ROW_H + 4 + FOOT_H + (open and (SET_H + 4) or 0) + 6)
        self:PaintTimer()
    end
    f:SetScript("OnShow", function(self) self:Paint() end)
end

ShowFrame = function()
    BuildFrame()
    frame:Show()
    frame:Paint()
end

local function SetOn(v)
    DB().on = v and true or false
    if ns.ahwCheck then ns.ahwCheck:Update() end
    if v and ns.AHOpen() then ShowFrame(); RefreshNow()
    elseif not v then
        wipe(queue)
        if ownedWait then ownedWait:Cancel(); ownedWait = nil end
        if frame then frame:Hide() end
    end
end

SLASH_DESTROZAAHW1 = "/dcah"
SlashCmdList.DESTROZAAHW = function()
    if not ns.AHOpen() then print(TAG .. "Auction Watch runs at the open auction house."); return end
    if not DB().on then SetOn(true) elseif frame and frame:IsShown() then frame:Hide() else ShowFrame() end
end

-- a switch next to "Top 3 crafts" under Naowh's Scan Prices
local orig = ns.OnAHToggle
ns.OnAHToggle = function(...)
    if orig then orig(...) end
    local sw = ns.ahSwitch
    if sw and not ns.ahwCheck then
        sw:SetWidth(440)
        if sw.check then
            sw.check:ClearAllPoints()
            sw.check:SetPoint("LEFT", 8, 0)
            sw.check:SetWidth(200)
        end
        local c = W.Check(sw, "Auction Watch", function() return DB().on end, function(v) SetOn(v) end,
            "Watches your auctions while the AH is open: warns when someone else's auction is the newest at the lowest price, Counter matches the price, Cancel old takes back old ones.")
        c:SetPoint("LEFT", sw.check or sw, sw.check and "RIGHT" or "LEFT", 16, 0)
        c:SetWidth(200)
        ns.ahwCheck = c
    end
    if ns.ahwCheck then ns.ahwCheck:Update() end
end

BINDING_NAME_DESTROZACRAFTS_AHCOUNTER = "Auction Watch: Counter (match the lowest price)"
BINDING_NAME_DESTROZACRAFTS_AHCANCEL = "Auction Watch: Cancel next old auction"
