-- Destroza Vendor Crafts - Broker tab: your AH investments, account-wide.
--
-- Only items on your list are tracked. Their AH purchases ("Auction won"
-- mails) and sales ("Auction successful" mails) are recorded when you open
-- a mailbox, older stock can be entered by hand. The tab shows what you paid,
-- what the stock is worth now (Naowh market price minus the 5% AH cut), the
-- margin, the realised profit (first in, first out), a price history from
-- Naowh's scans, price alerts and where the items lie across your characters.
local _, ns = ...
local W = ns.W

local AH_CUT = 0.05
local ROW_H = 26
local SIDEBAR_W = 236
local HISTORY_MAX = 60
local SPARK_BARS = 16
local MAIL_DAYS = 30          -- AH mails last 30 days
local SAME_MAIL = 900         -- seconds: the same mail read again
local TAG = "|cffffd200Destroza Broker:|r "
local BROKER_SLOTS = 108      -- bags + bank of a broker character

local B = {}
ns.Broker = B

local function db() return ns.db.broker end
local function Naowh() return ns.Naowh() end

-------------------------------------------------------------------------------
-- Data helpers
-------------------------------------------------------------------------------
function B.Market(id)
    local nf = Naowh()
    local p = nf and nf.AuctionPrice and nf.AuctionPrice(id)
    if p and p > 0 then return p end
end

local function Listed(id)
    local nf = Naowh()
    return nf and nf.AuctionListed and nf.AuctionListed(id)
end

local function ItemName(id)
    local entry = db().items[id]
    return C_Item.GetItemNameByID(id) or (entry and entry.name) or ("item " .. id)
end

local function ItemIcon(id)
    return C_Item.GetItemIconByID(id) or 134400
end

local function Lots(id)
    db().lots[id] = db().lots[id] or {}
    return db().lots[id]
end

local function Sales(id)
    db().sales[id] = db().sales[id] or {}
    return db().sales[id]
end

-- Open stock of an item: quantity, what it cost, average per unit.
function B.Open(id)
    local qty, cost = 0, 0
    for _, lot in ipairs(db().lots[id] or {}) do
        qty = qty + lot.left
        cost = cost + lot.left * lot.unit
    end
    return qty, cost, qty > 0 and cost / qty or nil
end

function B.Realised(id)
    local sum = 0
    for _, s in ipairs(db().sales[id] or {}) do sum = sum + (s.profit or 0) end
    return sum
end

-- How many of an item lie on all your characters (bags, bank, mail).
-- Broker characters: when you tick some, only they count as "Owned", and what
-- they mail to your other characters leaves the stock at cost.
function B.AnyBrokerChar()
    for _, c in pairs(db().chars) do if c.broker then return true end end
    return false
end

local function IsBrokerName(name)
    name = (name or ""):match("^([^%-]+)")
    if not name then return false end
    name = name:lower()
    for _, c in pairs(db().chars) do
        if c.broker and c.name and c.name:lower() == name then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- EllesmereUI's offline inventory (EllesmereUIBagsInventoryDB) already keeps
-- bags and bank of every character, keyed by GUID like ours. Read it so a
-- character doesn't have to log in again. Built at most once a second, only
-- counting the items on your list.
-------------------------------------------------------------------------------
local euiIdx, euiT
local function EUIIndex()
    local inv = _G.EllesmereUIBagsInventoryDB
    if type(inv) ~= "table" or type(inv.chars) ~= "table" then return nil end
    local now = GetTime()
    if euiIdx and euiT and now - euiT < 1 then return euiIdx end
    local tracked = db().items
    local idx = { items = {}, chars = {} }
    for key, c in pairs(inv.chars) do
        -- entries under "Name-Realm" are old copies until that character logs in
        if type(c) == "table" and type(key) == "string" and key:find("^Player%-") then
            local u = { name = c.name, class = c.class, realm = c.realm, bagsT = c.bagsTime, bankT = c.bankTime }
            for _, field in ipairs({ "bags", "bank" }) do
                local list = c[field]
                if type(list) == "table" then
                    local used = 0
                    for _, t in ipairs(list) do
                        if type(t) == "table" and type(t.items) == "table" then
                            for slot, str in pairs(t.items) do
                                used = used + 1
                                local id = type(str) == "string" and tonumber(str:match("item:(%d+)"))
                                if id and tracked[id] then
                                    local row = idx.items[id] or {}
                                    idx.items[id] = row
                                    local e = row[key] or { bags = 0, bank = 0 }
                                    row[key] = e
                                    e[field] = e[field] + ((t.counts and t.counts[slot]) or 1)
                                end
                            end
                        end
                    end
                    u[field] = used
                end
            end
            idx.chars[key] = u
        end
    end
    euiIdx, euiT = idx, now
    return idx
end

-- Characters EllesmereUI knows but this addon hasn't seen yet get an entry,
-- so they show up as broker characters right away.
local function SyncEUIChars()
    local idx = EUIIndex()
    if not idx then return end
    local chars = db().chars
    for key, c in pairs(chars) do
        if type(key) ~= "string" or not key:find("^Player%-") then chars[key] = nil end
    end
    for key, u in pairs(idx.chars) do
        local c = chars[key]
        if not c then
            c = { items = {} }
            chars[key] = c
        end
        c.guid = key
        if not c.name and u.name then c.name = u.name:match("^(%S+)") or u.name end
        if u.name then c.fullName = u.name end
        c.class = c.class or u.class
        c.realm = c.realm or u.realm
    end
end
B.SyncEUIChars = SyncEUIChars

-- Used slots of a character: EllesmereUI's save if it has one, else our own.
local function SlotsOf(c)
    local idx = c.guid and EUIIndex()
    local u = idx and idx.chars[c.guid]
    local bags = (u and u.bags) or c.bagsUsed
    local bank = (u and u.bank) or c.bankUsed
    local bankT = (u and u.bank and u.bankT) or c.bankT
    return bags, bank, bankT
end
B.SlotsOf = SlotsOf

local function CharByName(name)
    name = (name or ""):match("^([^%-]+)")
    if not name then return end
    name = name:lower()
    for _, c in pairs(db().chars) do
        if c.name and c.name:lower() == name then return c end
    end
end

function B.Owned(id)
    local total, per = 0, {}
    local only = B.AnyBrokerChar()
    local idx = EUIIndex()
    local euiRow = idx and idx.items[id]
    for guid, c in pairs(db().chars) do
        if c.broker or not only then
            local it = c.items and c.items[id]
            local bags, bank = it and it.bags or 0, it and it.bank or 0
            if idx and idx.chars[guid] then
                -- EllesmereUI saves bags on every change and the bank at each visit
                local e = euiRow and euiRow[guid]
                bags = e and e.bags or 0
                if idx.chars[guid].bank then bank = e and e.bank or 0 end
            end
            local mail = it and it.mail or 0
            local n = bags + bank + mail
            if n > 0 then
                total = total + n
                per[#per + 1] = { name = c.name, class = c.class, realm = c.realm, bags = bags,
                    bank = bank, mail = mail, n = n }
            end
        end
    end
    table.sort(per, function(a, b) return a.n > b.n end)
    return total, per
end

local function SortLots(id)
    table.sort(Lots(id), function(a, b) return a.t < b.t end)
end

function B.AddLot(id, qty, unit, t, who, src)
    local list = Lots(id)
    list[#list + 1] = { t = t or GetServerTime(), qty = qty, left = qty, unit = unit, who = who, src = src }
    SortLots(id)
end

-- A sale takes the oldest stock first.
local function AddSale(id, qty, netUnit, t, who)
    local left, basis, covered = qty, 0, 0
    for _, lot in ipairs(Lots(id)) do
        if left <= 0 then break end
        local take = math.min(lot.left, left)
        if take > 0 then
            lot.left = lot.left - take
            left = left - take
            basis = basis + take * lot.unit
            covered = covered + take
        end
    end
    -- Sold more than you recorded buying: only the recorded part counts towards profit.
    local profit = covered > 0 and math.floor(netUnit * covered - basis + 0.5) or 0
    local list = Sales(id)
    list[#list + 1] = { t = t or GetServerTime(), qty = qty, unit = netUnit, basis = basis, covered = covered,
        profit = profit, who = who }
    return profit, covered
end

-- Taken out of stock (mailed from a broker character to another character):
-- the oldest stock leaves at what it cost, so no profit and no loss.
function B.TakeOut(id, qty, who, to)
    local left, basis, covered = qty, 0, 0
    for _, lot in ipairs(Lots(id)) do
        if left <= 0 then break end
        local take = math.min(lot.left, left)
        if take > 0 then
            lot.left = lot.left - take
            left = left - take
            basis = basis + take * lot.unit
            covered = covered + take
        end
    end
    if covered == 0 then return 0 end
    local list = Sales(id)
    list[#list + 1] = { t = GetServerTime(), qty = covered, unit = basis / covered, basis = basis,
        covered = covered, profit = 0, who = who, out = to or "?" }
    return covered
end

local function RealSales(id)
    local n = 0
    for _, s in ipairs(db().sales[id] or {}) do if not s.out then n = n + 1 end end
    return n
end

-------------------------------------------------------------------------------
-- Your list
-------------------------------------------------------------------------------
local function ParseItem(text)
    text = strtrim(text or "")
    if text == "" then return end
    local id = tonumber(text:match("item:(%d+)")) or tonumber(text)
    if not id then
        id = C_Item.GetItemInfoInstant(text)
    end
    return id
end

function B.Track(id, kind)
    euiIdx = nil   -- the EllesmereUI counts only hold tracked items
    local items = db().items
    local entry = items[id]
    if entry then
        entry.kind = kind
    else
        items[id] = { kind = kind, added = GetServerTime(), name = C_Item.GetItemNameByID(id) }
    end
    if not items[id].name then
        local item = Item and Item.CreateFromItemID and Item:CreateFromItemID(id)
        if item and item.ContinueOnItemLoad then
            item:ContinueOnItemLoad(function() items[id].name = C_Item.GetItemNameByID(id); B.Refresh() end)
        end
    end
    B.ScanInventory()
    B.ScanMail()   -- older purchases still in the mailbox
    B.Refresh()
end

function B.Untrack(id)
    local b = db()
    b.items[id], b.lots[id], b.sales[id], b.history[id] = nil, nil, nil, nil
    B.Refresh()
end

-------------------------------------------------------------------------------
-- Mail: AH purchases and sales of your items
-------------------------------------------------------------------------------
local function IdByName(name)
    if not name then return end
    for id, entry in pairs(db().items) do
        if entry.name == name or C_Item.GetItemNameByID(id) == name then return id end
    end
end

local function SeenEntry(key, t)
    local list = db().seen[key]
    if not list then return end
    for _, e in ipairs(list) do
        if math.abs(e.t - t) < SAME_MAIL then return e end
    end
end

local function AddSeen(key, t, n)
    local list = db().seen[key] or {}
    db().seen[key] = list
    list[#list + 1] = { t = t, n = n }
end

local function PruneSeen()
    local cut = GetServerTime() - (MAIL_DAYS + 2) * 86400
    for key, list in pairs(db().seen) do
        for i = #list, 1, -1 do if list[i].t < cut then table.remove(list, i) end end
        if #list == 0 then db().seen[key] = nil end
    end
end

local mailCounts = {}

function B.ScanMail()
    if not (GetInboxNumItems and GetInboxInvoiceInfo) then return end
    local n = GetInboxNumItems() or 0
    if n == 0 and not (MailFrame and MailFrame:IsShown()) then return end
    local now = GetServerTime()
    local me = UnitName("player")
    wipe(mailCounts)
    -- The same purchase twice (e.g. two stacks from one seller) is two mails
    -- with the same key: count them per key and time, record only new ones.
    local clusters, order = {}, {}
    for i = 1, n do
        local _, _, _, subject, _, _, daysLeft = GetInboxHeaderInfo(i)
        local attach = {}
        for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
            local name, itemID, _, count = GetInboxItem(i, j)
            if name then
                attach[#attach + 1] = { name = name, id = type(itemID) == "number" and itemID or nil, count = count }
                if type(itemID) == "number" and db().items[itemID] then
                    mailCounts[itemID] = (mailCounts[itemID] or 0) + (count or 1)
                end
            end
        end
        local kind, itemName, player, bid, _, _, consignment, _, _, _, count = GetInboxInvoiceInfo(i)
        if (kind == "buyer" or kind == "seller") and itemName and bid and daysLeft then
            local id
            for _, a in ipairs(attach) do
                if a.name == itemName then
                    id = id or a.id
                    count = count or a.count
                end
            end
            id = (id and db().items[id]) and id or IdByName(itemName)
            if id and db().items[id] then
                if not count and subject then count = tonumber(subject:match("%((%d+)%)")) end
                count = math.max(1, count or 1)
                local sent = now - (MAIL_DAYS - daysLeft) * 86400
                local key = table.concat({ kind, id, bid, count, player or "" }, ":")
                local found
                for _, c in ipairs(clusters[key] or {}) do
                    if math.abs(c.t - sent) < SAME_MAIL then found = c break end
                end
                if not found then
                    found = { t = sent, n = 0, kind = kind, id = id, bid = bid, count = count,
                        cut = consignment or 0, player = player, key = key }
                    clusters[key] = clusters[key] or {}
                    table.insert(clusters[key], found)
                    order[#order + 1] = found
                end
                found.n = found.n + 1
            end
        end
    end
    local changed = false
    for _, c in ipairs(order) do
        local seen = SeenEntry(c.key, c.t)
        local fresh = c.n - (seen and seen.n or 0)
        if fresh > 0 then
            if seen then seen.n = c.n else AddSeen(c.key, c.t, c.n) end
            for _ = 1, fresh do
                if c.kind == "buyer" then
                    local entry = db().items[c.id]
                    if entry.kind == "watch" then
                        entry.kind = "invest"
                        print(TAG .. ItemName(c.id) .. " moved from your watchlist to your investments.")
                    end
                    B.AddLot(c.id, c.count, c.bid / c.count, c.t, me, "mail")
                    print(TAG .. ("bought %dx %s for %s."):format(c.count, ItemName(c.id), ns.Money(c.bid)))
                else
                    local profit, covered = AddSale(c.id, c.count, (c.bid - c.cut) / c.count, c.t, me)
                    print(TAG .. ("sold %dx %s for %s%s."):format(c.count, ItemName(c.id), ns.Money(c.bid - c.cut),
                        covered > 0 and (", profit " .. (profit >= 0 and ns.MoneyTone(profit, "gain") or ns.MoneyTone(-profit, "cost"))) or ""))
                end
                changed = true
            end
        end
    end
    PruneSeen()
    B.ScanInventory(true)
    if changed then B.Refresh() end
end

-------------------------------------------------------------------------------
-- Stock on this character
-------------------------------------------------------------------------------
local function MyChar()
    local guid = UnitGUID("player")
    if not guid then return end
    local c = db().chars[guid]
    if not c then
        c = { items = {} }
        db().chars[guid] = c
    end
    c.name, c.class, c.realm = UnitName("player"), select(2, UnitClass("player")), GetRealmName()
    c.guid = guid
    c.items = c.items or {}
    return c
end

-- Used slots in bags (always) and bank (while it is open), for free-slot display.
local bankOpen = false
local GetSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
local GetFree = C_Container and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
local function UsedIn(bag)
    local n = GetSlots and GetSlots(bag) or 0
    if n == 0 then return 0 end
    local free = GetFree and GetFree(bag) or 0
    return math.max(0, n - free)
end

local function ScanSlots(c)
    if not GetSlots then return end
    local used = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do used = used + UsedIn(bag) end
    c.bagsUsed = used
    if bankOpen then
        local bank = UsedIn(BANK_CONTAINER or -1)
        for bag = (NUM_BAG_SLOTS or 4) + 1, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 6) do
            bank = bank + UsedIn(bag)
        end
        c.bankUsed = bank
        c.bankT = GetServerTime()
    end
end

-- Free slots of a character: 108 minus what lies in bags, bank and its mailbox
-- (mail it got, plus mail your characters sent it since it last opened the box).
function B.FreeSlots(c)
    local bags, bank = B.SlotsOf(c)
    return BROKER_SLOTS - (bags or 0) - (bank or 0) - (c.inMail or 0) - (c.incoming or 0)
end

function B.ScanInventory(mailToo)
    local c = MyChar()
    if not c then return end
    c.t = GetServerTime()
    ScanSlots(c)
    for id in pairs(db().items) do
        local bags = C_Item.GetItemCount(id, false) or 0
        local all = C_Item.GetItemCount(id, true) or bags
        local it = c.items[id] or {}
        it.bags, it.bank = bags, math.max(0, all - bags)
        if mailToo then it.mail = mailCounts[id] or 0 end
        c.items[id] = it
    end
    for id in pairs(c.items) do
        if not db().items[id] then c.items[id] = nil end
    end
end

-------------------------------------------------------------------------------
-- Price history and alerts (on each new Naowh scan)
-------------------------------------------------------------------------------
local function Alert(text)
    if db().chatAlerts then print(TAG .. text) end
    if db().sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master") end
end

function B.Snapshot()
    local nf = Naowh()
    local scan = nf and nf.AuctionScanTime and nf.AuctionScanTime()
    if not scan or scan == db().lastScan then return end
    db().lastScan = scan
    for id, entry in pairs(db().items) do
        local p = B.Market(id)
        if p then
            local h = db().history[id] or {}
            db().history[id] = h
            h[#h + 1] = { t = scan, p = p }
            while #h > HISTORY_MAX do table.remove(h, 1) end
            if entry.kind == "invest" and entry.target and p * (1 - AH_CUT) >= entry.target then
                Alert(("%s reached your target: %s each after the cut (target %s)."):format(
                    ItemName(id), ns.Money(p * (1 - AH_CUT)), ns.Money(entry.target)))
            elseif entry.kind == "watch" and entry.buyBelow and p <= entry.buyBelow then
                Alert(("%s is below your buy price: %s (buy below %s)."):format(
                    ItemName(id), ns.Money(p), ns.Money(entry.buyBelow)))
            end
        end
    end
    B.Refresh()
end

-- A target or buy price that is met right now (for the row highlight).
local function Hit(id)
    local entry = db().items[id]
    local p = B.Market(id)
    if not (entry and p) then return false end
    if entry.kind == "invest" then return entry.target and p * (1 - AH_CUT) >= entry.target or false end
    return entry.buyBelow and p <= entry.buyBelow or false
end

-------------------------------------------------------------------------------
-- UI
-------------------------------------------------------------------------------
local page, rows, status, foot, emptyText, detail, addBox
local widgets = {}
local display = {}
local offset = 0

local INVEST_COLS = {
    { key = "item",     head = "Item",      w = 236, align = "LEFT" },
    { key = "qty",      head = "Qty",       w = 50,  align = "RIGHT" },
    { key = "owned",    head = "Owned",     w = 55,  align = "RIGHT" },
    { key = "avg",      head = "Avg buy",   w = 92,  align = "RIGHT" },
    { key = "invested", head = "Invested",  w = 100, align = "RIGHT" },
    { key = "market",   head = "Market",    w = 92,  align = "RIGHT" },
    { key = "value",    head = "Sell now",  w = 100, align = "RIGHT" },
    { key = "margin",   head = "Margin",    w = 150, align = "LEFT" },
    { key = "realised", head = "Realised",  w = 96,  align = "RIGHT" },
    { key = "trend",    head = "Trend",     w = 92,  align = "LEFT" },
    { key = "target",   head = "Target",    w = 84,  align = "RIGHT" },
}
local WATCH_COLS = {
    { key = "item",     head = "Item",      w = 236, align = "LEFT" },
    { key = "owned",    head = "Owned",     w = 55,  align = "RIGHT" },
    { key = "market",   head = "Market",    w = 100, align = "RIGHT" },
    { key = "listed",   head = "Listed",    w = 60,  align = "RIGHT" },
    { key = "target",   head = "Buy below", w = 100, align = "RIGHT" },
    { key = "margin",   head = "Difference", w = 150, align = "LEFT" },
    { key = "trend",    head = "Trend",     w = 92,  align = "LEFT" },
    { key = "added",    head = "Watching since", w = 110, align = "RIGHT" },
}
local COL_TIPS = {
    qty = "Recorded stock you have not sold yet.",
    owned = "What lies on all your characters (bags, bank, mail) - as of their last login.",
    avg = "Average price you paid per item (open stock).",
    invested = "What the open stock cost you.",
    market = "Naowh's market price from the last AH scan.",
    value = "What the open stock brings if you sell it now: market price minus the 5% AH cut.",
    margin = "Sell now minus Invested, and in percent.",
    realised = "Profit of what you already sold (oldest stock first).",
    trend = "Market price over Naowh's last scans.",
    target = "Investments: sell price per item (after the cut) that triggers an alert. Watchlist: buy price that triggers an alert.",
    listed = "Listings in the last AH scan.",
}

local function Cols() return db().view == "watch" and WATCH_COLS or INVEST_COLS end

local function TintCard(card, v)
    if v and v > 0 then
        card.tint:SetColorTexture(0.3, 1, 0.3, 0.14)
        W.SetBorder(card, 0.4, 1, 0.4, 0.45)
    elseif v and v < 0 then
        card.tint:SetColorTexture(1, 0.25, 0.25, 0.14)
        W.SetBorder(card, 1, 0.4, 0.4, 0.45)
    else
        card.tint:SetColorTexture(0, 0, 0, 0)
        W.SetBorder(card, 1, 1, 1, 0.1)
    end
end

local function Signed(v)
    if not v then return "|cff777777-|r" end
    if v > 0 then return ns.MoneyTone(v, "gain") end
    if v < 0 then return ns.MoneyTone(-v, "cost") end
    return "|cffbbbbbb0|r"
end

local function Pct(v)
    if not v then return "" end
    local hex = v > 0 and ns.GREEN or v < 0 and ns.RED or "bbbbbb"
    return ("|cff%s%s%d%%|r"):format(hex, v > 0 and "+" or "", math.floor(v * 100 + (v >= 0 and 0.5 or -0.5)))
end

local function PaintSpark(spark, id)
    local h = db().history[id] or {}
    local first = math.max(1, #h - SPARK_BARS + 1)
    local lo, hi = math.huge, 0
    for i = first, #h do lo = math.min(lo, h[i].p); hi = math.max(hi, h[i].p) end
    local r, g, b = W.Accent()
    for i = 1, SPARK_BARS do
        local e = h[first + i - 1]
        local bar = spark.bars[i]
        if e then
            local f = hi > lo and (e.p - lo) / (hi - lo) or 0.5
            bar:SetHeight(2 + f * 14)
            bar:SetColorTexture(r, g, b, (first + i - 1 == #h) and 1 or 0.55)
            bar:Show()
        else
            bar:Hide()
        end
    end
end

local function Rows()
    wipe(display)
    local view = db().view == "watch" and "watch" or "invest"
    for id, entry in pairs(db().items) do
        if entry.kind == view then display[#display + 1] = id end
    end
    table.sort(display, function(a, b)
        local ha, hb = Hit(a), Hit(b)
        if ha ~= hb then return ha end
        return ItemName(a) < ItemName(b)
    end)
end

local function Paint()
    if not page or not page:IsShown() then return end
    Rows()
    local cols = Cols()
    local maxOff = math.max(0, #display - #rows)
    offset = math.max(0, math.min(offset, maxOff))
    for i, h in ipairs(page.heads) do
        local col = cols[i]
        h:SetShown(col and true or false)
        if col then
            h:ClearAllPoints()
            h:SetPoint("LEFT", page.headBar, "LEFT", col.x, 0)
            h:SetWidth(col.w)
            h.text:SetText(col.head)
            h.text:SetJustifyH(col.align)
            h.key = col.key
        end
    end
    local tInvested, tValue, tRealised, tMargin = 0, 0, 0, 0
    for id, entry in pairs(db().items) do
        if entry.kind == "invest" then
            local qty, cost = B.Open(id)
            local p = B.Market(id)
            tInvested = tInvested + cost
            tRealised = tRealised + B.Realised(id)
            if p and qty > 0 then
                local v = p * (1 - AH_CUT) * qty
                tValue = tValue + v
                tMargin = tMargin + (v - cost)
            end
        end
    end
    for i, line in ipairs(rows) do
        local id = display[i + offset]
        line.id = id
        for _, fs in pairs(line.cells) do fs:SetText("") end
        line.card:Hide()
        line.spark:Hide()
        if not id then
            line:Hide()
        else
            line:Show()
            local entry = db().items[id]
            local c = line.cells
            line.icon:SetTexture(ItemIcon(id))
            local hit = Hit(id)
            line.mark:SetShown(hit)
            c.item:SetText(ItemName(id) .. (hit and "  |cff50e050(target hit)|r" or ""))
            local p = B.Market(id)
            local owned = B.Owned(id)
            c.owned:SetText(owned > 0 and owned or "|cff777777-|r")
            c.market:SetText(p and ns.Money(p) or "|cffff5050no price|r")
            local cols2 = {}
            for _, col in ipairs(cols) do cols2[col.key] = col end
            local function Place(key, widget, pad)
                local col = cols2[key]
                if not col then return false end
                widget:ClearAllPoints()
                widget:SetPoint("LEFT", line, "LEFT", col.x + (pad or 0), 0)
                return col
            end
            for key, fs in pairs(c) do
                local col = cols2[key]
                if col then
                    fs:ClearAllPoints()
                    fs:SetPoint("LEFT", line, "LEFT", col.x + (key == "item" and 24 or 0), 0)
                    fs:SetWidth(col.w - (key == "item" and 24 or 0))
                    fs:SetJustifyH(col.align)
                    fs:Show()
                else
                    fs:Hide()
                end
            end
            local spCol = Place("trend", line.spark)
            if spCol then PaintSpark(line.spark, id); line.spark:Show() end
            local card = Place("margin", line.card)
            if entry.kind == "invest" then
                local qty, cost, avg = B.Open(id)
                c.qty:SetText(qty > 0 and qty or "|cff777777-|r")
                c.avg:SetText(avg and ns.Money(avg) or "|cff777777-|r")
                c.invested:SetText(qty > 0 and ns.Money(cost) or "|cff777777-|r")
                local value = (p and qty > 0) and p * (1 - AH_CUT) * qty
                c.value:SetText(value and ns.Money(value) or "|cff777777-|r")
                local realised = B.Realised(id)
                c.realised:SetText(RealSales(id) > 0 and Signed(realised) or "|cff777777-|r")
                c.target:SetText(entry.target and ns.Money(entry.target) or "|cff777777set|r")
                if value then
                    local margin = value - cost
                    line.card.value:SetText(Signed(margin))
                    line.card.pct:SetText(cost > 0 and Pct(margin / cost) or "")
                    TintCard(line.card, margin)
                    line.card:Show()
                end
            else
                c.listed:SetText(Listed(id) or "|cff777777-|r")
                c.target:SetText(entry.buyBelow and ns.Money(entry.buyBelow) or "|cff777777set|r")
                c.added:SetText(entry.added and date("%d.%m.%y", entry.added) or "")
                if p and entry.buyBelow then
                    local diff = entry.buyBelow - p   -- positive: cheaper than your buy price
                    line.card.value:SetText(Signed(diff))
                    line.card.pct:SetText(Pct(diff / entry.buyBelow))
                    TintCard(line.card, diff)
                    line.card:Show()
                end
            end
        end
    end
    -- Status line
    local parts = {}
    local warn = ns.ScanWarning()
    if warn then parts[#parts + 1] = "|cffff5050" .. warn .. "|r" end
    local nInv, nWatch = 0, 0
    for _, e in pairs(db().items) do if e.kind == "invest" then nInv = nInv + 1 else nWatch = nWatch + 1 end end
    parts[#parts + 1] = ("|cffffffff%d|r investments   |cffffffff%d|r on the watchlist"):format(nInv, nWatch)
    parts[#parts + 1] = "|cffbbbbbbpurchases and sales are read from your mailbox|r"
    status:SetText(table.concat(parts, "    "))
    foot.invested:SetValue(ns.MoneyTone(tInvested, "cost"))
    foot.value:SetValue(ns.Money(tValue))
    foot.margin:SetValue(Signed(tMargin))
    foot.margin:Tint(tMargin > 0 and "gain" or tMargin < 0 and "cost" or nil)
    foot.realised:SetValue(Signed(tRealised))
    foot.realised:Tint(tRealised > 0 and "gain" or tRealised < 0 and "cost" or nil)
    emptyText:SetShown(#display == 0)
    emptyText:SetText(db().view == "watch"
        and "Nothing on your watchlist yet.\nDrag an item onto the slot on the left."
        or "No investments yet.\nDrag an item onto the slot on the left.\nPurchases still in your mailbox are picked up.")
    for _, w in ipairs(widgets) do if w.Update then w:Update() end end
    if detail and detail:IsShown() and detail.id then B.ShowDetail(detail.id) end
end

function B.Refresh()
    if page and page:IsShown() then Paint() end
end

-------------------------------------------------------------------------------
-- Edit box
-------------------------------------------------------------------------------
local function Edit(parent, w, h, hint)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(w, h or 20)
    box:SetAutoFocus(false)
    box:SetFont(W.FontPath(), 11, "")
    box:SetTextInsets(6, 6, 0, 0)
    box:SetTextColor(1, 1, 1, 1)
    W.Skin(box, 0.6, 0.2, 0, 0, 0)
    box.hint = W.Text(box, 11, 0.35)
    box.hint:SetPoint("LEFT", 6, 0)
    box.hint:SetText(hint or "")
    box:SetScript("OnTextChanged", function(self) self.hint:SetShown(self:GetText() == "") end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEditFocusGained", function(self)
        local r, g, b = W.Accent()
        W.SetBorder(self, r, g, b, 0.9)
    end)
    box:SetScript("OnEditFocusLost", function(self) W.SetBorder(self, 1, 1, 1, 0.2) end)
    return box
end

-- Money input like Blizzard's: gold, silver and copper fields with coin icons.
-- Tab moves on, silver/copper cap at 99. :GetValue() is copper (nil when empty).
local COINS = {
    { key = "g", w = 46, max = 7, icon = "Interface\\MoneyFrame\\UI-GoldIcon", mul = 10000 },
    { key = "s", w = 28, max = 2, icon = "Interface\\MoneyFrame\\UI-SilverIcon", mul = 100 },
    { key = "c", w = 28, max = 2, icon = "Interface\\MoneyFrame\\UI-CopperIcon", mul = 1 },
}
local function MoneyBox(parent)
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(152, 20)
    m.boxes = {}
    local prev
    for i, c in ipairs(COINS) do
        local box = Edit(m, c.w, 20, "")
        box:SetNumeric(true)
        box:SetMaxLetters(c.max)
        box:SetJustifyH("RIGHT")
        box:SetTextInsets(3, 3, 0, 0)
        if prev then box:SetPoint("LEFT", prev, "RIGHT", 4, 0) else box:SetPoint("LEFT", 0, 0) end
        local coin = m:CreateTexture(nil, "ARTWORK")
        coin:SetSize(12, 12)
        coin:SetTexture(c.icon)
        coin:SetPoint("LEFT", box, "RIGHT", 2, 0)
        prev = coin
        box.coin = c
        box:HookScript("OnTextChanged", function(self, user)
            local v = tonumber(self:GetText() or "")
            if c.max == 2 and v and v > 99 then self:SetText("99") return end
            if m.onChange then m.onChange(m, user) end
        end)
        box:SetScript("OnTabPressed", function()
            local nextBox = m.boxes[i + 1]
            if nextBox then nextBox:SetFocus()
            elseif m.onTabOut then m.onTabOut()
            else box:ClearFocus() end
        end)
        box:SetScript("OnEnterPressed", function() if m.onEnter then m.onEnter() end end)
        -- Clicking into a field selects its content, so typing replaces it.
        box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
        box:HookScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
        m.boxes[i] = box
    end
    function m:GetValue()
        local total, any = 0, false
        for _, box in ipairs(self.boxes) do
            local v = tonumber(box:GetText() or "")
            if v then any = true; total = total + v * box.coin.mul end
        end
        return any and total or nil
    end
    function m:SetValue(v)
        if not v then for _, box in ipairs(self.boxes) do box:SetText("") end return end
        v = math.floor(v + 0.5)
        local g, si, c = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
        self.boxes[1]:SetText(g > 0 and tostring(g) or "")
        self.boxes[2]:SetText((g > 0 or si > 0) and tostring(si) or "")
        self.boxes[3]:SetText(tostring(c))
    end
    function m:SetFocus() self.boxes[1]:SetFocus() end
    function m:ClearFocus() for _, box in ipairs(self.boxes) do box:ClearFocus() end end
    function m:HasFocus()
        for _, box in ipairs(self.boxes) do if box:HasFocus() then return true end end
    end
    return m
end

-- Dates: dd.mm.yyyy, stepped a day at a time, never past today.
local function Today() return date("%d.%m.%Y") end

local function ParseDate(text)
    local d, m, y = (text or ""):match("(%d+)%.(%d+)%.?(%d*)")
    if not d then return end
    y = tonumber(y) or tonumber(date("%Y"))
    if y < 100 then y = y + 2000 end
    return time({ year = y, month = tonumber(m), day = tonumber(d), hour = 12 })
end

local function ShiftDate(box, days)
    local t = ParseDate(box:GetText()) or time()
    t = math.min(t + days * 86400, time())
    box:SetText(date("%d.%m.%Y", t))
end

-- "<" and ">" around a date field.
local function DateSteps(parent, box)
    local prev = W.Button(parent, "<", 18, 20, function() ShiftDate(box, -1) end, "One day earlier")
    local nxt = W.Button(parent, ">", 18, 20, function() ShiftDate(box, 1) end, "One day later (not past today)")
    box:SetScript("OnMouseWheel", function(_, d) ShiftDate(box, d > 0 and 1 or -1) end)
    box:EnableMouseWheel(true)
    return prev, nxt
end

-- Small clickable text in a label row ("today", "fill 12").
local function TextLink(parent, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b.text = W.Text(b, 10, 1)
    b.text:SetPoint("LEFT", 0, 0)
    local function Color(hover)
        local r, g, bl = W.Accent()
        b.text:SetTextColor(r, g, bl, hover and 1 or 0.8)
    end
    Color(false)
    function b:SetLabel(t)
        self.text:SetText(t)
        self:SetSize(math.max(10, self.text:GetStringWidth() + 2), 12)
    end
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        Color(true)
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(tip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function() Color(false) GameTooltip_Hide() end)
    return b
end

local function SmallLabel(parent, text)
    local fs = W.Text(parent, 10, 0.7)
    fs:SetText(text)
    return fs
end

-- Shift-click an item while one of our fields has focus: its link goes in.
local linkBoxes = {}
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", function(link)
    for box in pairs(linkBoxes) do
        if box:IsVisible() and box:HasFocus() and link then
            box:SetText(link)
            return
        end
    end
end) end

-------------------------------------------------------------------------------
-- Detail popup: lots, manual entry, target, sales, where the items lie
-------------------------------------------------------------------------------
local MAX_LINES = 50

local function DetailLine(i)
    local l = detail.lines[i]
    if l then return l end
    l = CreateFrame("Frame", nil, detail)
    l:SetHeight(16)
    l.left = W.Text(l, 11, 1)
    l.left:SetPoint("LEFT", 0, 0)
    l.left:SetPoint("RIGHT", l, "RIGHT", -110, 0)
    l.left:SetWordWrap(false)
    l.right = W.Text(l, 11, 1)
    l.right:SetPoint("RIGHT", l, "RIGHT", -22, 0)
    l.right:SetJustifyH("RIGHT")
    l.del = CreateFrame("Button", nil, l)
    l.del:SetSize(16, 16)
    l.del:SetPoint("RIGHT", 0, 0)
    l.del.text = W.Text(l.del, 12, 0.5)
    l.del.text:SetPoint("CENTER")
    l.del.text:SetText("x")
    l.del:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1, 0.4, 0.4, 1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.sure and "Click again to delete" or "Delete this entry", 1, 1, 1)
        GameTooltip:Show()
    end)
    l.del:SetScript("OnLeave", function(self)
        self.text:SetTextColor(1, 1, 1, 0.5)
        self.text:SetText("x")
        self.sure = false
        GameTooltip_Hide()
    end)
    l.del:SetScript("OnClick", function(self)
        if not self.sure then
            self.sure = true
            self.text:SetText("?")
            return
        end
        if self.onDelete then self.onDelete() end
    end)
    detail.lines[i] = l
    return l
end

local function BuildDetail()
    detail = CreateFrame("Frame", "Destroza_VendorCraftsBrokerDetail", UIParent)
    detail:SetWidth(520)
    detail:SetFrameStrata("DIALOG")
    detail:SetClampedToScreen(true)
    detail:EnableMouse(true)
    W.Skin(detail, 0.97, 0.12)
    tinsert(UISpecialFrames, detail:GetName())
    W.CloseOnOutsideClick(detail)
    detail.lines = {}

    detail.icon = detail:CreateTexture(nil, "ARTWORK")
    detail.icon:SetSize(28, 28)
    detail.icon:SetPoint("TOPLEFT", 10, -10)
    detail.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    detail.title = W.Text(detail, 14, 1)
    detail.title:SetPoint("TOPLEFT", detail.icon, "TOPRIGHT", 8, -1)
    detail.title:SetPoint("RIGHT", detail, "RIGHT", -30, 0)
    detail.sub = W.Text(detail, 11, 0.75)
    detail.sub:SetPoint("TOPLEFT", detail.title, "BOTTOMLEFT", 0, -3)
    local close = CreateFrame("Button", nil, detail)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -4)
    close.text = W.Text(close, 14, 0.6)
    close.text:SetPoint("CENTER")
    close.text:SetText("x")
    close:SetScript("OnClick", function() detail:Hide() end)

    -- Target / buy below
    detail.targetLabel = W.Text(detail, 11, 0.9)
    detail.targetBox = MoneyBox(detail)
    detail.targetSet = W.Button(detail, "Set", 50, 20, function()
        local v = detail.targetBox:GetValue()
        local entry = db().items[detail.id]
        if not entry then return end
        if entry.kind == "invest" then entry.target = v and v > 0 and v or nil
        else entry.buyBelow = v and v > 0 and v or nil end
        detail.targetBox:SetValue(nil)
        detail.targetBox:ClearFocus()
        B.Refresh()
        B.ShowDetail(detail.id)
    end)
    detail.targetBox.onEnter = function() detail.targetSet:Click() end

    -- Manual lot: quantity, price each, date
    detail.manualHead = W.Section(detail, "Enter older stock by hand")
    detail.qtyBox = Edit(detail, 60, 20, "Qty")
    detail.qtyBox:SetNumeric(true)
    detail.priceBox = MoneyBox(detail)
    detail.dateBox = Edit(detail, 84, 20, "dd.mm.yyyy")
    detail.dateBox:SetJustifyH("CENTER")
    detail.datePrev, detail.dateNext = DateSteps(detail, detail.dateBox)
    detail.qtyLabel = SmallLabel(detail, "Qty")
    detail.priceLabel = SmallLabel(detail, "Price each")
    detail.dateLabel = SmallLabel(detail, "Bought on")
    detail.todayLink = TextLink(detail, function() detail.dateBox:SetText(Today()) end, "Set the date to today")
    detail.todayLink:SetLabel("today")
    detail.fillLink = TextLink(detail, function(self)
        if self.n and self.n > 0 then detail.qtyBox:SetText(tostring(self.n)) end
    end, "Fills in how many you hold that aren't recorded as bought yet.")
    detail.addLot = W.Button(detail, "Add", 60, 20, function()
        local qty = tonumber(detail.qtyBox:GetText() or "")
        local unit = detail.priceBox:GetValue()
        if not (qty and qty > 0 and unit and unit >= 0) then
            print(TAG .. "enter a quantity and a price per item.")
            return
        end
        local t = ParseDate(detail.dateBox:GetText())
        B.AddLot(detail.id, qty, unit, t, UnitName("player"), "manual")
        detail.qtyBox:SetText(""); detail.priceBox:SetValue(nil); detail.dateBox:SetText("")
        detail.qtyBox:ClearFocus(); detail.priceBox:ClearFocus(); detail.dateBox:ClearFocus()
        B.Refresh()
        B.ShowDetail(detail.id)
    end, "Only for stock whose purchase mail is gone. New AH purchases are recorded from your mailbox.")
    detail.priceBox.onEnter = function() detail.addLot:Click() end
    detail.marketBtn = W.Button(detail, "Market", 56, 20, function()
        local p = B.Market(detail.id)
        if p then detail.priceBox:SetValue(p) end
    end, "Fills in Naowh's current AH market price.")
    detail.manualWidgets = { detail.qtyBox, detail.priceBox, detail.marketBtn, detail.datePrev, detail.dateBox,
        detail.dateNext, detail.addLot, detail.qtyLabel, detail.priceLabel, detail.dateLabel, detail.todayLink,
        detail.fillLink }
    detail.qtyBox:SetScript("OnEnterPressed", function() detail.addLot:Click() end)
    detail.qtyBox:SetScript("OnTabPressed", function() detail.priceBox:SetFocus() end)
    detail.priceBox.onTabOut = function() detail.dateBox:SetFocus() end
    detail.dateBox:SetScript("OnEnterPressed", function() detail.addLot:Click() end)

    detail.move = W.Button(detail, "Move to watchlist", 130, 20, function()
        local entry = db().items[detail.id]
        if not entry then return end
        entry.kind = entry.kind == "invest" and "watch" or "invest"
        B.Refresh()
        B.ShowDetail(detail.id)
    end)
    detail.untrack = W.Button(detail, "Stop tracking", 110, 20, function(self)
        if not self.sure then
            self.sure = true
            self.text:SetText("|cffff6060Sure? Click again|r")
            return
        end
        local id = detail.id
        detail:Hide()
        B.Untrack(id)
    end, "Removes the item with all its recorded purchases, sales and prices.")
    detail.untrack:HookScript("OnLeave", function(self) self.sure = false; self.text:SetText("Stop tracking") end)
    detail:HookScript("OnHide", function()
        detail.untrack.sure = false
        detail.untrack.text:SetText("Stop tracking")
    end)
end

function B.ShowDetail(id, atCursor)
    if not detail then BuildDetail() end
    local entry = db().items[id]
    if not entry then detail:Hide() return end
    detail.id = id
    local invest = entry.kind == "invest"
    detail.icon:SetTexture(ItemIcon(id))
    detail.title:SetText(ItemName(id))
    local p = B.Market(id)
    detail.sub:SetText(("Market %s   after the cut %s   %s listed"):format(p and ns.Money(p) or "-",
        p and ns.Money(p * (1 - AH_CUT)) or "-", Listed(id) or "-"))

    local y = -50
    local n = 0
    local function Line(left, right, onDelete, r, g, b)
        n = n + 1
        if n > MAX_LINES then return end
        local l = DetailLine(n)
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", detail, "TOPLEFT", 12, y)
        l:SetPoint("RIGHT", detail, "RIGHT", -10, 0)
        l.left:SetText(left or "")
        l.left:SetTextColor(r or 1, g or 1, b or 1, 1)
        l.right:SetText(right or "")
        l.del:SetShown(onDelete and true or false)
        l.del.onDelete = onDelete
        l.del.sure = false
        l.del.text:SetText("x")
        l:Show()
        y = y - 16
    end
    local function Head(text)
        y = y - 6
        Line(text:upper(), nil, nil, 1, 1, 1)
        if n > MAX_LINES then return end
        detail.lines[n].left:SetTextColor(1, 1, 1, W.SECTION_A)
        W.SetFont(detail.lines[n].left, 10)
    end
    local function Body() if n <= MAX_LINES and detail.lines[n] then W.SetFont(detail.lines[n].left, 11) end end

    -- Target
    y = y - 6
    detail.targetLabel:ClearAllPoints()
    detail.targetLabel:SetPoint("TOPLEFT", detail, "TOPLEFT", 12, y - 3)
    detail.targetLabel:SetText(invest and ("Alert when it sells for (each, after cut): |cffffffff%s|r"):format(entry.target and ns.Money(entry.target) or "-")
        or ("Alert when it costs less than: |cffffffff%s|r"):format(entry.buyBelow and ns.Money(entry.buyBelow) or "-"))
    detail.targetSet:ClearAllPoints()
    detail.targetSet:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -10, y)
    detail.targetBox:ClearAllPoints()
    detail.targetBox:SetPoint("RIGHT", detail.targetSet, "LEFT", -4, 0)
    detail.targetLabel:SetPoint("RIGHT", detail.targetBox, "LEFT", -6, 0)
    y = y - 26

    if invest then
        local qty, cost, avg = B.Open(id)
        Head(("Open stock: %d   paid %s   avg %s"):format(qty, ns.Money(cost), avg and ns.Money(avg) or "-"))
        local lots = db().lots[id] or {}
        local shown = 0
        for i = #lots, 1, -1 do
            local lot = lots[i]
            if lot.left > 0 and shown < 10 then
                shown = shown + 1
                Line(("%s   %d%s x %s   |cffbbbbbb%s%s|r"):format(date("%d.%m.%y", lot.t), lot.left,
                    lot.left ~= lot.qty and ("/" .. lot.qty) or "", ns.Money(lot.unit), lot.who or "?",
                    lot.src == "manual" and ", by hand" or ""),
                    p and Signed((p * (1 - AH_CUT) - lot.unit) * lot.left) or "",
                    function()
                        for k, l2 in ipairs(db().lots[id] or {}) do
                            if l2 == lot then table.remove(db().lots[id], k) break end
                        end
                        B.Refresh(); B.ShowDetail(id)
                    end)
                Body()
            end
        end
        if shown == 0 then Line("|cff777777No open stock recorded.|r") Body() end

        -- Manual entry row
        y = y - 8
        detail.manualHead:ClearAllPoints()
        detail.manualHead:SetPoint("TOPLEFT", detail, "TOPLEFT", 12, y)
        detail.manualHead:Show()
        y = y - 30
        detail.qtyBox:ClearAllPoints();    detail.qtyBox:SetPoint("TOPLEFT", detail, "TOPLEFT", 12, y)
        detail.priceBox:ClearAllPoints();  detail.priceBox:SetPoint("LEFT", detail.qtyBox, "RIGHT", 8, 0)
        detail.marketBtn:ClearAllPoints(); detail.marketBtn:SetPoint("LEFT", detail.priceBox, "RIGHT", 4, 0)
        detail.datePrev:ClearAllPoints();  detail.datePrev:SetPoint("LEFT", detail.marketBtn, "RIGHT", 10, 0)
        detail.dateBox:ClearAllPoints();   detail.dateBox:SetPoint("LEFT", detail.datePrev, "RIGHT", 2, 0)
        detail.dateNext:ClearAllPoints();  detail.dateNext:SetPoint("LEFT", detail.dateBox, "RIGHT", 2, 0)
        detail.addLot:ClearAllPoints();    detail.addLot:SetPoint("LEFT", detail.dateNext, "RIGHT", 8, 0)
        detail.qtyLabel:ClearAllPoints();  detail.qtyLabel:SetPoint("BOTTOMLEFT", detail.qtyBox, "TOPLEFT", 0, 3)
        detail.priceLabel:ClearAllPoints(); detail.priceLabel:SetPoint("BOTTOMLEFT", detail.priceBox, "TOPLEFT", 0, 3)
        detail.dateLabel:ClearAllPoints(); detail.dateLabel:SetPoint("BOTTOMLEFT", detail.datePrev, "TOPLEFT", 0, 3)
        detail.todayLink:ClearAllPoints(); detail.todayLink:SetPoint("LEFT", detail.dateLabel, "RIGHT", 8, 0)
        detail.fillLink:ClearAllPoints();  detail.fillLink:SetPoint("LEFT", detail.qtyLabel, "RIGHT", 6, 0)
        if (detail.dateBox:GetText() or "") == "" then detail.dateBox:SetText(Today()) end
        local missing = B.Owned(id) - qty
        detail.fillLink.n = missing
        detail.fillLink:SetLabel("fill " .. math.max(0, missing))
        for _, w in ipairs(detail.manualWidgets) do w:Show() end
        detail.fillLink:SetShown(missing > 0)
        y = y - 26

        local sales = db().sales[id] or {}
        if #sales > 0 then
            Head(("Sold / taken out: realised %s"):format(Signed(B.Realised(id))))
            for i = #sales, math.max(1, #sales - 7), -1 do
                local s = sales[i]
                Line(s.out and ("%s   %d x %s   |cffbbbbbb%s > %s|r"):format(date("%d.%m.%y", s.t), s.qty,
                        ns.Money(s.unit), s.who or "?", s.out)
                    or ("%s   %d x %s   |cffbbbbbb%s|r"):format(date("%d.%m.%y", s.t), s.qty, ns.Money(s.unit), s.who or "?"),
                    s.out and "|cff999999taken out at cost|r"
                    or (s.covered > 0 and Signed(s.profit) or "|cff777777not recorded as bought|r"),
                    function()
                        for k, s2 in ipairs(db().sales[id] or {}) do
                            if s2 == s then table.remove(db().sales[id], k) break end
                        end
                        B.Refresh(); B.ShowDetail(id)
                    end)
                Body()
            end
        end
    else
        detail.manualHead:Hide()
        for _, w in ipairs(detail.manualWidgets) do w:Hide() end
    end

    -- Price history
    local h = db().history[id] or {}
    if #h > 0 then
        local lo, hi = math.huge, 0
        for _, e in ipairs(h) do lo = math.min(lo, e.p); hi = math.max(hi, e.p) end
        Head(("Price history: %d scans since %s"):format(#h, date("%d.%m.%y", h[1].t)))
        Line(("low %s   high %s"):format(ns.Money(lo), ns.Money(hi)),
            #h > 1 and Pct((h[#h].p - h[1].p) / h[1].p) or "")
        Body()
        for i = #h, math.max(1, #h - 4), -1 do
            Line(date("%d.%m.%y %H:%M", h[i].t), ns.Money(h[i].p), nil, 0.85, 0.85, 0.85)
            Body()
        end
    end

    -- Where it lies
    local total, per = B.Owned(id)
    Head(("On your characters: %d"):format(total))
    if #per == 0 then Line("|cff777777None (as of each character's last save).|r") Body() end
    for i = 1, math.min(8, #per) do
        local c = per[i]
        local where = {}
        if c.bags > 0 then where[#where + 1] = c.bags .. " bags" end
        if c.bank > 0 then where[#where + 1] = c.bank .. " bank" end
        if c.mail > 0 then where[#where + 1] = c.mail .. " mail" end
        Line(ns.ClassColored(c.name, c.class) .. "  |cffbbbbbb" .. (c.realm or "") .. "|r",
            "|cffbbbbbb" .. table.concat(where, ", ") .. "|r")
        Body()
    end

    for i = n + 1, #detail.lines do detail.lines[i]:Hide() end

    y = y - 10
    detail.move.text:SetText(invest and "Move to watchlist" or "Make investment")
    detail.move:ClearAllPoints()
    detail.move:SetPoint("TOPLEFT", detail, "TOPLEFT", 12, y)
    detail.untrack:ClearAllPoints()
    detail.untrack:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -10, y)
    detail:SetHeight(-y + 32)
    if atCursor then W.AtCursor(detail) end
    detail:Show()
end

-------------------------------------------------------------------------------
-- Add panel: drop an item on the slot, then fill in stock, price, date, target
-------------------------------------------------------------------------------
local addPanel

-- The item on the mouse cursor (picked up from your bags), if any.
local function CursorItem()
    local kind, id, link = GetCursorInfo()
    if kind == "item" and id then
        ClearCursor()
        return id, link
    end
end

local function SlotButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    W.Skin(b, 0.5, 0.25, 0, 0, 0)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.plus = W.Text(b, size > 36 and 20 or 16, 0.35)
    b.plus:SetPoint("CENTER")
    b.plus:SetText("+")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:HookScript("OnEnter", function(self)
        local r, g, bl = W.Accent()
        W.SetBorder(self, r, g, bl, 0.9)
    end)
    b:HookScript("OnLeave", function(self) W.SetBorder(self, 1, 1, 1, 0.25) GameTooltip_Hide() end)
    function b:SetItem(id)
        self.icon:SetTexture(id and ItemIcon(id) or nil)
        self.plus:SetShown(not id)
    end
    return b
end

local function PaintAdd()
    local a = addPanel
    local id = a.id
    local invest = a.kind == "invest"
    a.slot:SetItem(id)
    a.title:SetText(ItemName(id))
    local p = B.Market(id)
    local own = C_Item.GetItemCount(id, true) or 0
    a.sub:SetText(("Market %s   after cut %s   you hold %d"):format(p and ns.Money(p) or "-",
        p and ns.Money(p * (1 - AH_CUT)) or "-", own))
    local entry = db().items[id]
    a.already:SetText(entry and ("|cffffd200Already on your %s - this adds to it.|r"):format(
        entry.kind == "invest" and "investments" or "watchlist") or "")
    a.kindSeg:Update()

    for _, w in ipairs(a.investOnly) do w:SetShown(invest) end
    a.targetLabel:SetText(invest and "Alert when it sells for (each, after cut)" or "Alert when it costs less than (each)")
    a.go.text:SetText(invest and "Add investment" or "Add to watchlist")

    -- Layout below the kind switch
    local y = -104
    if invest then
        a.stockHead:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y)
        y = y - 16
        a.qtyLabel:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y)
        a.qtyBox:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y - 14)
        a.datePrev:SetPoint("TOPLEFT", a.qtyBox, "TOPRIGHT", 8, 0)
        a.dateBox:SetPoint("LEFT", a.datePrev, "RIGHT", 2, 0)
        a.dateNext:SetPoint("LEFT", a.dateBox, "RIGHT", 2, 0)
        a.dateLabel:SetPoint("BOTTOMLEFT", a.datePrev, "TOPLEFT", 0, 2)
        a.todayLink:SetPoint("LEFT", a.dateLabel, "RIGHT", 8, 0)
        a.useHeld:SetPoint("LEFT", a.dateNext, "RIGHT", 8, 0)
        y = y - 40
        a.priceLabel:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y)
        a.priceBox:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y - 14)
        a.totalBox:SetPoint("TOPLEFT", a.priceBox, "TOPRIGHT", 14, 0)
        a.totalLabel:SetPoint("BOTTOMLEFT", a.totalBox, "TOPLEFT", 0, 2)
        a.marketBtn:SetPoint("TOPLEFT", a.priceBox, "BOTTOMLEFT", 0, -4)
        y = y - 62
        a.calc:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y)
        y = y - 20
    end
    a.targetLabel:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y)
    a.targetBox:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y - 14)
    a.targetMarket:SetPoint("LEFT", a.targetBox, "RIGHT", 10, 0)
    y = y - 44
    a.already:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y)
    if entry then y = y - 18 end
    a.go:SetPoint("TOPLEFT", a, "TOPLEFT", 12, y)
    a.cancel:SetPoint("TOPRIGHT", a, "TOPRIGHT", -12, y)
    a:SetHeight(-y + 34)
end

-- What the qty / price / total fields work out to.
local function UpdateCalc()
    local a = addPanel
    local qty = tonumber(a.qtyBox:GetText() or "")
    local unit = a.priceBox:GetValue()
    local total = a.totalBox:GetValue()
    if (not unit) and total and qty and qty > 0 then unit = math.floor(total / qty + 0.5) end
    if not (qty and qty > 0 and unit) then
        a.calc:SetText("|cff777777Fill in quantity and price each or total paid.|r")
        return
    end
    local text = ("%d x %s = |cffffffff%s|r"):format(qty, ns.Money(unit), ns.Money(unit * qty))
    local p = B.Market(a.id)
    if p then
        local diff = (p * (1 - AH_CUT) - unit) * qty
        text = text .. "   sell now " .. Signed(diff)
    end
    a.calc:SetText(text)
end

local function SubmitAdd()
    local a = addPanel
    local id, kind = a.id, a.kind
    local qty, unit, t
    if kind == "invest" then
        qty = tonumber(a.qtyBox:GetText() or "")
        unit = a.priceBox:GetValue()
        local total = a.totalBox:GetValue()
        if (not unit) and total and qty and qty > 0 then unit = math.floor(total / qty + 0.5) end
        if qty and qty > 0 and not unit then
            print(TAG .. "enter a price each or the total you paid, or leave the quantity empty.")
            return
        end
        t = ParseDate(a.dateBox:GetText())
    end
    local target = a.targetBox:GetValue()

    B.Track(id, kind)
    local entry = db().items[id]
    if entry and target and target > 0 then
        if kind == "invest" then entry.target = target else entry.buyBelow = target end
    end
    if kind == "invest" and qty and qty > 0 and unit then
        B.AddLot(id, qty, unit, t, UnitName("player"), "manual")
        print(TAG .. ("added %dx %s at %s each."):format(qty, ItemName(id), ns.Money(unit)))
    end
    db().view = kind
    a:Hide()
    B.Refresh()
end

local function BuildAddPanel()
    local a = CreateFrame("Frame", "Destroza_VendorCraftsBrokerAdd", UIParent)
    addPanel = a
    a:SetWidth(360)
    a:SetFrameStrata("DIALOG")
    a:SetClampedToScreen(true)
    a:EnableMouse(true)
    W.Skin(a, 0.97, 0.12)
    tinsert(UISpecialFrames, a:GetName())
    a.kind = "invest"
    a.investOnly = {}

    -- Item slot: drop another item here to switch
    a.slot = SlotButton(a, 36)
    a.slot:SetPoint("TOPLEFT", 10, -10)
    local function Take()
        local id = CursorItem()
        if id then a.id = id; PaintAdd(); UpdateCalc() end
    end
    a.slot:SetScript("OnReceiveDrag", Take)
    a.slot:SetScript("OnClick", Take)
    a.slot:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if a.id then GameTooltip:SetItemByID(a.id) end
        GameTooltip:AddLine("Drop another item here to switch.", 0.6, 0.8, 1, true)
        GameTooltip:Show()
    end)
    a.title = W.Text(a, 14, 1)
    a.title:SetPoint("TOPLEFT", a.slot, "TOPRIGHT", 8, -1)
    a.title:SetPoint("RIGHT", a, "RIGHT", -30, 0)
    a.sub = W.Text(a, 11, 0.75)
    a.sub:SetPoint("TOPLEFT", a.title, "BOTTOMLEFT", 0, -4)
    a.sub:SetPoint("RIGHT", a, "RIGHT", -10, 0)
    local close = CreateFrame("Button", nil, a)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -4)
    close.text = W.Text(close, 14, 0.6)
    close.text:SetPoint("CENTER")
    close.text:SetText("x")
    close:SetScript("OnClick", function() a:Hide() end)

    -- Investment or watchlist
    local kindHead = W.Section(a, "Add as")
    kindHead:SetPoint("TOPLEFT", 12, -58)
    a.kindSeg = W.Segment(a, {
        { text = "Investment", get = function() return a.kind == "invest" end,
          set = function() a.kind = "invest"; PaintAdd() end, tip = "Stock you hold to sell later." },
        { text = "Watchlist", get = function() return a.kind == "watch" end,
          set = function() a.kind = "watch"; PaintAdd() end,
          tip = "An item you want to buy. Once you buy it on the AH it becomes an investment." },
    }, 20)
    a.kindSeg:SetPoint("TOPLEFT", 12, -74)
    a.kindSeg:SetWidth(230)

    local function Label(text)
        local fs = W.Text(a, 10, 0.7)
        fs:SetText(text)
        return fs
    end
    local function Mine(w) a.investOnly[#a.investOnly + 1] = w; return w end

    -- Stock you already have
    a.stockHead = Mine(W.Section(a, "Stock you already have (optional)"))
    a.qtyLabel = Mine(Label("Quantity"))
    a.qtyBox = Mine(Edit(a, 70, 20, "Qty"))
    a.qtyBox:SetNumeric(true)
    a.dateLabel = Mine(Label("Bought on"))
    a.dateBox = Mine(Edit(a, 84, 20, "dd.mm.yyyy"))
    a.dateBox:SetJustifyH("CENTER")
    local prev, nxt = DateSteps(a, a.dateBox)
    a.datePrev, a.dateNext = Mine(prev), Mine(nxt)
    a.todayLink = Mine(TextLink(a, function() a.dateBox:SetText(Today()) end, "Set the date to today"))
    a.todayLink:SetLabel("today")
    a.useHeld = Mine(W.Button(a, "All I hold", 100, 20, function()
        local own = C_Item.GetItemCount(a.id, true) or 0
        a.qtyBox:SetText(own > 0 and tostring(own) or "")
        UpdateCalc()
    end, "Fills in how many this character has in bags and bank."))
    a.priceLabel = Mine(Label("Price each"))
    a.priceBox = Mine(MoneyBox(a))
    a.marketBtn = Mine(W.Button(a, "Use market price", 120, 18, function()
        local p = B.Market(a.id)
        if p then a.priceBox:SetValue(p); a.totalBox:SetValue(nil); UpdateCalc() end
    end, "Fills in Naowh's current AH market price."))
    a.totalLabel = Mine(Label("or total paid"))
    a.totalBox = Mine(MoneyBox(a))
    a.calc = Mine(W.Text(a, 11, 1))
    a.calc:SetPoint("RIGHT", a, "RIGHT", -12, 0)

    -- Price alert
    a.targetLabel = Label("")
    a.targetBox = MoneyBox(a)
    a.targetMarket = W.Button(a, "Market", 60, 18, function()
        local p = B.Market(a.id)
        if p then a.targetBox:SetValue(a.kind == "invest" and p * (1 - AH_CUT) or p) end
    end, "Fills in the current market price (after the cut for investments) as a starting point.")

    a.already = W.Text(a, 11, 1)
    a.already:SetPoint("RIGHT", a, "RIGHT", -12, 0)

    a.go = W.Button(a, "Add investment", 140, 22, SubmitAdd)
    a.cancel = W.Button(a, "Cancel", 80, 22, function() a:Hide() end)

    -- Typing in one price field clears the other; Enter adds; Tab moves on.
    a.qtyBox:SetScript("OnEnterPressed", SubmitAdd)
    a.dateBox:SetScript("OnEnterPressed", SubmitAdd)
    a.qtyBox:SetScript("OnTabPressed", function() a.dateBox:SetFocus() end)
    a.dateBox:SetScript("OnTabPressed", function() a.priceBox:SetFocus() end)
    a.qtyBox:HookScript("OnTextChanged", function() UpdateCalc() end)
    for _, m in ipairs({ a.priceBox, a.totalBox, a.targetBox }) do m.onEnter = SubmitAdd end
    a.priceBox.onTabOut = function() a.totalBox:SetFocus() end
    a.totalBox.onTabOut = function() a.targetBox:SetFocus() end
    a.targetBox.onTabOut = function() if a.kind == "invest" then a.qtyBox:SetFocus() else a.targetBox:SetFocus() end end
    a.priceBox.onChange = function(self, user)
        if user and self:GetValue() then a.totalBox:SetValue(nil) end
        UpdateCalc()
    end
    a.totalBox.onChange = function(self, user)
        if user and self:GetValue() then a.priceBox:SetValue(nil) end
        UpdateCalc()
    end
    a:HookScript("OnHide", function()
        a.qtyBox:ClearFocus(); a.dateBox:ClearFocus()
        a.priceBox:ClearFocus(); a.totalBox:ClearFocus(); a.targetBox:ClearFocus()
    end)
end

function B.OpenAdd(id, kind, anchor)
    if not id then return end
    if not addPanel then BuildAddPanel() end
    local a = addPanel
    if detail then detail:Hide() end
    a.id = id
    local entry = db().items[id]
    a.kind = kind or (entry and entry.kind) or (db().view == "watch" and "watch" or "invest")
    a.qtyBox:SetText(""); a.priceBox:SetValue(nil); a.totalBox:SetValue(nil); a.targetBox:SetValue(nil)
    a.dateBox:SetText(Today())
    a:ClearAllPoints()
    if anchor then a:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 10, 0) else W.AtCursor(a) end
    PaintAdd()
    UpdateCalc()
    a:Show()
end

-------------------------------------------------------------------------------
-- Suggestions while typing in the name field
-- Sources: your list, your bags (and bank while it is loaded) and every item in
-- Naowh's AH scan. The name list is built when you first type and dropped when
-- the tab closes, so nothing stays loaded.
-------------------------------------------------------------------------------
local SUGGEST_MAX = 8
local suggest = { rows = {}, results = {}, sel = 0 }

local function BuildIndex()
    local idx, seen = {}, {}
    local function Add(id)
        id = tonumber(id)
        if not id or seen[id] then return end
        seen[id] = true
        local name = C_Item.GetItemNameByID(id)
        if name then idx[#idx + 1] = { id = id, name = name, low = name:lower() } end
    end
    for id in pairs(db().items) do Add(id) end
    local GetSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
    local GetID = C_Container and C_Container.GetContainerItemID or GetContainerItemID
    if GetSlots and GetID then
        local bags = { -1 }
        for b = 0, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 6) do bags[#bags + 1] = b end
        for _, b in ipairs(bags) do
            for slot = 1, GetSlots(b) or 0 do Add(GetID(b, slot)) end
        end
    end
    local nf = Naowh()
    local prices = nf and nf.AuctionPriceList and nf.AuctionPriceList()
    if type(prices) == "table" then
        for id in pairs(prices) do Add(id) end
    end
    suggest.index = idx
end

local function HideSuggest()
    if suggest.list then suggest.list:Hide() end
    suggest.sel = 0
end

local function PaintSelection()
    for i, row in ipairs(suggest.rows) do
        row.hl:SetShown(i == suggest.sel)
    end
end

local function Choose(id)
    if not id then return end
    HideSuggest()
    addBox:SetText("")
    addBox:ClearFocus()
    B.OpenAdd(id, nil, suggest.anchor)
end

local function SuggestRow(i)
    local row = suggest.rows[i]
    if row then return row end
    local list = suggest.list
    row = CreateFrame("Button", nil, list)
    row:SetHeight(22)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 3, -3 - (i - 1) * 22)
    row:SetPoint("RIGHT", list, "RIGHT", -3, 0)
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.08)
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 3, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.price = W.Text(row, 11, 0.8)
    row.price:SetPoint("RIGHT", -4, 0)
    row.price:SetJustifyH("RIGHT")
    row.name = W.Text(row, 11, 1)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
    row:SetScript("OnEnter", function(self)
        if not self.id then return end
        suggest.sel = i
        PaintSelection()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.id)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self) Choose(self.id) end)
    suggest.rows[i] = row
    return row
end

local function RunSuggest()
    local q = strtrim(addBox:GetText() or ""):lower()
    if #q < 2 or q:find("|H", 1, true) then HideSuggest() return end
    if not suggest.index then BuildIndex() end
    local hits = {}
    local items = db().items
    for _, e in ipairs(suggest.index) do
        local at = e.low:find(q, 1, true)
        if at then
            hits[#hits + 1] = { e = e, score = (at == 1 and 0 or 2) - (items[e.id] and 1 or 0) }
        end
    end
    table.sort(hits, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        if #a.e.name ~= #b.e.name then return #a.e.name < #b.e.name end
        return a.e.name < b.e.name
    end)
    wipe(suggest.results)
    for i = 1, math.min(SUGGEST_MAX, #hits) do suggest.results[i] = hits[i].e.id end

    if not suggest.list then
        local list = CreateFrame("Frame", nil, UIParent)
        list:SetFrameStrata("DIALOG")
        list:SetWidth(300)
        list:SetClampedToScreen(true)
        list:EnableMouse(true)
        W.Skin(list, 0.97, 0.15)
        suggest.list = list
    end
    local list = suggest.list
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", addBox, "BOTTOMLEFT", 0, -2)
    local n = #suggest.results
    for i = 1, n do
        local id = suggest.results[i]
        local row = SuggestRow(i)
        row.id = id
        row.icon:SetTexture(ItemIcon(id))
        local name = ItemName(id)
        local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
        local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        row.name:SetText(color and (color.hex .. name .. "|r") or name)
        local p = B.Market(id)
        row.price:SetText(p and ns.Money(p) or "")
        row:Show()
    end
    for i = n + 1, #suggest.rows do suggest.rows[i]:Hide() end
    if n == 0 then
        local row = SuggestRow(1)
        row.id = nil
        row.icon:SetTexture(nil)
        row.name:SetText("|cff777777No match - try dragging the item onto the slot.|r")
        row.price:SetText("")
        row:Show()
        n = 1
    end
    list:SetHeight(n * 22 + 6)
    suggest.sel = #suggest.results > 0 and 1 or 0
    PaintSelection()
    list:Show()
end

local function HookSuggest(box, anchor)
    suggest.anchor = anchor
    box:HookScript("OnTextChanged", function(_, user)
        if not user then return end
        if suggest.timer then suggest.timer:Cancel() end
        suggest.timer = C_Timer.NewTimer(0.15, RunSuggest)
    end)
    box:SetScript("OnArrowPressed", function(_, key)
        if not (suggest.list and suggest.list:IsShown()) then return end
        local n = #suggest.results
        if n == 0 then return end
        if key == "DOWN" then suggest.sel = suggest.sel % n + 1
        elseif key == "UP" then suggest.sel = (suggest.sel - 2) % n + 1 end
        PaintSelection()
    end)
    box:SetScript("OnTabPressed", function()
        if suggest.list and suggest.list:IsShown() and #suggest.results > 0 then
            local n = #suggest.results
            suggest.sel = IsShiftKeyDown() and (suggest.sel - 2) % n + 1 or suggest.sel % n + 1
            PaintSelection()
        end
    end)
    -- A click on a suggestion takes the focus first: hide a moment later.
    box:HookScript("OnEditFocusLost", function()
        C_Timer.After(0.2, function() if not box:HasFocus() then HideSuggest() end end)
    end)
end

-------------------------------------------------------------------------------
-- Build the tab
-------------------------------------------------------------------------------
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

    Head("Add an item")
    -- Drop slot, like the sell slot at the auction house
    local slot = SlotButton(side, 40)
    slot:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    local slotText = W.Text(side, 11, 0.9)
    slotText:SetPoint("TOPLEFT", slot, "TOPRIGHT", 8, -5)
    slotText:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    slotText:SetText("Drag an item here")
    local slotSub = W.Text(side, 10, 0.5)
    slotSub:SetPoint("TOPLEFT", slotText, "BOTTOMLEFT", 0, -3)
    slotSub:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    slotSub:SetText("then set quantity, price and date")
    local function Drop()
        local id = CursorItem()
        if id then B.OpenAdd(id, nil, slot) end
    end
    slot:SetScript("OnReceiveDrag", Drop)
    slot:SetScript("OnClick", Drop)
    slot:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Add an item", 1, 1, 1)
        GameTooltip:AddLine("Pick up an item from your bags and drop it here.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    y = y - 48

    addBox = Edit(side, SIDEBAR_W - 20, 22, "...or type a name")
    addBox:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    linkBoxes[addBox] = true
    addBox:SetScript("OnReceiveDrag", Drop)
    addBox:HookScript("OnMouseDown", function()
        if GetCursorInfo() == "item" then Drop() end
    end)
    y = y - 28
    local function Add(kind)
        local id = ParseItem(addBox:GetText()) or (suggest.list and suggest.list:IsShown() and suggest.results[1])
        if not id then
            print(TAG .. "item not found - drag it onto the slot above, or check the spelling.")
            return
        end
        HideSuggest()
        addBox:SetText("")
        addBox:ClearFocus()
        B.OpenAdd(id, kind, slot)
    end
    local inv = W.Button(side, "Add investment", 104, 20, function() Add("invest") end,
        "Tracks the item: its AH purchases and sales are recorded from your mailbox (also those still in it).")
    inv:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    local watch = W.Button(side, "Add to watchlist", 108, 20, function() Add("watch") end,
        "Watch an item you want to buy. Once you buy it on the AH it becomes an investment.")
    watch:SetPoint("LEFT", inv, "RIGHT", 4, 0)
    addBox:SetScript("OnEnterPressed", function()
        if suggest.list and suggest.list:IsShown() and suggest.results[suggest.sel] then
            Choose(suggest.results[suggest.sel])
        else
            Add(nil)
        end
    end)
    HookSuggest(addBox, slot)
    y = y - 28

    Head("Show")
    y = y - 2
    Place(W.Segment(side, {
        { text = "Investments", get = function() return db().view ~= "watch" end,
          set = function() db().view = "invest"; offset = 0; Paint() end },
        { text = "Watchlist", get = function() return db().view == "watch" end,
          set = function() db().view = "watch"; offset = 0; Paint() end },
    }, 22), 26)

    Head("Alerts")
    Place(W.Check(side, "Message in chat", function() return db().chatAlerts end,
        function(v) db().chatAlerts = v end, "When a new AH scan reaches a target or buy price."), W.CHECK_ROW)
    Place(W.Check(side, "Play a sound", function() return db().sound end,
        function(v) db().sound = v end), W.CHECK_ROW)

    Head("Broker characters")
    local chars = CreateFrame("Frame", nil, side)
    chars:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    chars:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    chars:SetHeight(19)
    chars.checks = {}
    chars.none = W.Text(chars, 10, 0.5)
    chars.none:SetPoint("TOPLEFT", 0, -3)
    chars.none:SetText("None ticked: every character counts.")
    function B.RefreshChars()
        SyncEUIChars()
        local list = {}
        for guid, c in pairs(db().chars) do if c.name then list[#list + 1] = { guid = guid, c = c } end end
        table.sort(list, function(a, b) return a.c.name < b.c.name end)
        for _, chk in pairs(chars.checks) do chk:Hide() end
        local cy = 0
        for _, e in ipairs(list) do
            local chk = chars.checks[e.guid]
            if not chk then
                local c = e.c
                chk = W.Check(chars, ns.ClassColored(c.fullName or c.name, c.class),
                    function() return c.broker end,
                    function(v) c.broker = v or nil; B.RefreshChars(); B.Refresh() end,
                    "Only broker characters count as Owned. What a broker character mails to one of your other "
                    .. "characters (or anyone else) leaves the stock at what it cost - no profit, no loss.")
                chars.checks[e.guid] = chk
            end
            if not chk.free then
                local c = e.c
                chk.free = W.Text(chk, 11, 1)
                chk.free:SetPoint("RIGHT", chk.switch or chk, chk.switch and "LEFT" or "RIGHT", chk.switch and -6 or 0, 0)
                chk.free:SetJustifyH("RIGHT")
                chk:HookScript("OnEnter", function()
                    if not c.broker then return end
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddDoubleLine("Free slots (of " .. BROKER_SLOTS .. ")", B.FreeSlots(c), 1, 1, 1, 1, 1, 1)
                    local bagsUsed, bankUsed, bankT = B.SlotsOf(c)
                    GameTooltip:AddDoubleLine("Bags used", bagsUsed or "?", 0.8, 0.8, 0.8, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Bank used", bankUsed and (bankUsed .. (bankT
                        and ("  |cff888888(" .. date("%d.%m. %H:%M", bankT) .. ")|r") or "")) or "not seen yet",
                        0.8, 0.8, 0.8, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Waiting in mail", (c.inMail or 0) + (c.incoming or 0), 0.8, 0.8, 0.8, 1, 1, 1)
                    GameTooltip:AddLine("Bank and mailbox count as of this character's last visit.", 0.6, 0.6, 0.6, true)
                    GameTooltip:Show()
                end)
            end
            if e.c.broker then
                local f = B.FreeSlots(e.c)
                local col = f < 5 and "|cffff5050" or f < 20 and "|cffffd200" or "|cff50ff50"
                chk.free:SetText(col .. f .. " free|r" .. (select(2, B.SlotsOf(e.c)) and "" or " |cff888888?|r"))
                chk.free:Show()
            else
                chk.free:Hide()
            end
            chk:ClearAllPoints()
            chk:SetPoint("TOPLEFT", chars, "TOPLEFT", 0, -cy)
            chk:SetPoint("RIGHT", chars, "RIGHT", 0, 0)
            chk:Update()
            chk:Show()
            cy = cy + W.CHECK_ROW
        end
        local any = B.AnyBrokerChar()
        chars.none:ClearAllPoints()
        chars.none:SetPoint("TOPLEFT", chars, "TOPLEFT", 0, -cy - 2)
        chars.none:SetShown(not any)
        chars:SetHeight(cy + (any and 0 or 16))
    end
    B.RefreshChars()

    local helpHead = W.Section(side, "How it works")
    helpHead:SetPoint("TOPLEFT", chars, "BOTTOMLEFT", 0, -10)
    local help = W.Text(side, 11, 0.7)
    help:SetPoint("TOPLEFT", helpHead, "BOTTOMLEFT", 0, -6)
    help:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    help:SetJustifyH("LEFT")
    help:SetWordWrap(true)
    help:SetText("Only items on your list are tracked - consumables you buy for yourself stay out.\n\n"
        .. "AH purchases (Auction won) and sales (Auction successful) are recorded when you open a mailbox, "
        .. "on every character.\n\n"
        .. "Older stock whose mail is gone: drag the item onto the slot and enter quantity, price and date.\n\n"
        .. "Sales take the oldest stock first.\n\n"
        .. "Mail from a broker character to another character takes the items out of stock at cost.\n\n"
        .. "Prices and alerts update with every Naowh AH scan.")
end

local function BuildList(list)
    status = W.Text(list, 11, 1)
    status:SetPoint("TOPLEFT", 4, -6)
    status:SetPoint("RIGHT", list, "RIGHT", -100, 0)
    local refresh = W.Button(list, "Refresh", 76, 20, function()
        B.ScanInventory()
        B.Snapshot()
        Paint()
    end)
    refresh:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -2)

    local headBar = CreateFrame("Frame", nil, list)
    headBar:SetPoint("TOPLEFT", 0, -30)
    headBar:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    headBar:SetHeight(20)
    W.Skin(headBar, 0.25, 0, 0, 0, 0)
    page.headBar = headBar
    for _, cols in ipairs({ INVEST_COLS, WATCH_COLS }) do
        local x = 6
        for _, col in ipairs(cols) do col.x = x; x = x + col.w + 6 end
    end
    page.heads = {}
    for i = 1, math.max(#INVEST_COLS, #WATCH_COLS) do
        local h = CreateFrame("Frame", nil, headBar)
        h:SetHeight(20)
        h.text = W.Text(h, 10, W.DIM_A)
        h.text:SetAllPoints()
        h:EnableMouse(true)
        h:SetScript("OnEnter", function(self)
            local tip = COL_TIPS[self.key]
            if not tip then return end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(self.text:GetText(), 1, 1, 1)
            GameTooltip:AddLine(tip, 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end)
        h:SetScript("OnLeave", GameTooltip_Hide)
        page.heads[i] = h
    end

    local body = CreateFrame("Frame", nil, list)
    body:SetPoint("TOPLEFT", 0, -52)
    body:SetPoint("BOTTOMRIGHT", 0, 58)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d) offset = offset - d * 3; Paint() end)

    local count = math.floor((list.fixedHeight - 52 - 60) / ROW_H)
    rows = {}
    local keys = {}
    for _, cols in ipairs({ INVEST_COLS, WATCH_COLS }) do
        for _, col in ipairs(cols) do keys[col.key] = true end
    end
    keys.trend, keys.margin = nil, nil
    for i = 1, count do
        local line = CreateFrame("Button", nil, body)
        line:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        line:SetPoint("RIGHT", body, "RIGHT", 0, 0)
        line:SetHeight(ROW_H)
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
        line.mark:SetColorTexture(0.3, 1, 0.3, 1)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(18, 18)
        line.icon:SetPoint("LEFT", line, "LEFT", 6, 0)
        line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        line.cells = {}
        for key in pairs(keys) do
            local fs = W.Text(line, 11, 1)
            fs:SetWordWrap(false)
            line.cells[key] = fs
        end
        -- Margin card
        local card = CreateFrame("Frame", nil, line)
        card:SetSize(150, ROW_H - 4)
        W.Skin(card, 0, 0.1)
        card.tint = card:CreateTexture(nil, "BACKGROUND")
        card.tint:SetAllPoints()
        card.value = W.Text(card, 12, 1)
        card.value:SetPoint("LEFT", 8, 0)
        card.pct = W.Text(card, 10, 1)
        card.pct:SetPoint("RIGHT", -6, 0)
        card.pct:SetJustifyH("RIGHT")
        line.card = card
        -- Trend sparkline
        local spark = CreateFrame("Frame", nil, line)
        spark:SetSize(92, 18)
        spark.bars = {}
        local bw = math.floor(92 / SPARK_BARS) - 1
        for k = 1, SPARK_BARS do
            local bar = spark:CreateTexture(nil, "ARTWORK")
            bar:SetWidth(bw)
            bar:SetPoint("BOTTOMLEFT", (k - 1) * (bw + 1), 0)
            spark.bars[k] = bar
        end
        line.spark = spark

        line:SetScript("OnEnter", function(self)
            if not self.id then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.id)
            -- where the items lie is already in the tooltip (Naowh / EllesmereUI)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click: purchases, target, sales and history", 0.6, 0.8, 1)
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:SetScript("OnClick", function(self)
            if not self.id then return end
            if IsShiftKeyDown() then
                local _, link = C_Item.GetItemInfo(self.id)
                if link then ChatEdit_InsertLink(link) end
                return
            end
            B.ShowDetail(self.id, true)
        end)
        rows[i] = line
    end

    emptyText = W.Text(body, 13, W.DIM_A)
    emptyText:SetPoint("CENTER")
    emptyText:SetJustifyH("CENTER")

    local footBar = CreateFrame("Frame", nil, list)
    footBar:SetPoint("BOTTOMLEFT", 0, 0)
    footBar:SetPoint("BOTTOMRIGHT", 0, 0)
    footBar:SetHeight(52)
    foot = {}
    local function Card(key, label, x, w)
        local card = CreateFrame("Frame", nil, footBar)
        card:SetPoint("TOPLEFT", x, 0)
        card:SetSize(w, 52)
        W.Skin(card, 0.35, 0.1, 0, 0, 0)
        card.tint = card:CreateTexture(nil, "BACKGROUND", nil, 1)
        card.tint:SetAllPoints()
        card.tint:Hide()
        card.label = W.Text(card, 10, W.SECTION_A)
        card.label:SetPoint("TOPLEFT", 10, -7)
        card.label:SetText(label)
        card.value = W.Text(card, 17, 1)
        card.value:SetPoint("BOTTOMLEFT", 10, 7)
        function card:SetValue(t) self.value:SetText(t) end
        function card:Tint(kind)
            if kind == "cost" then
                self.tint:SetColorTexture(1, 0.25, 0.25, 0.12); self.tint:Show()
                W.SetBorder(self, 1, 0.4, 0.4, 0.5)
            elseif kind == "gain" then
                self.tint:SetColorTexture(0.3, 1, 0.3, 0.12); self.tint:Show()
                W.SetBorder(self, 0.4, 1, 0.4, 0.5)
            else
                self.tint:Hide()
                W.SetBorder(self, 1, 1, 1, 0.1)
            end
        end
        foot[key] = card
        return card
    end
    Card("invested", "INVESTED (OPEN STOCK)", 0, 220)
    Card("value", "SELL NOW (AFTER CUT)", 226, 220)
    Card("margin", "OPEN MARGIN", 452, 220)
    Card("realised", "REALISED PROFIT", 678, 220)
end

function ns.BuildBrokerPage(parent, height)
    page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    local side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPLEFT", 8, -8)
    side:SetPoint("BOTTOMLEFT", 8, 8)
    side:SetWidth(SIDEBAR_W)
    W.Skin(side, 0.25, 0.06, 0, 0, 0)
    BuildSidebar(side)
    local list = CreateFrame("Frame", nil, page)
    list:SetPoint("TOPLEFT", side, "TOPRIGHT", 8, 0)
    list:SetPoint("BOTTOMRIGHT", -8, 8)
    list.fixedHeight = height - 16
    BuildList(list)
    ns.SideStrip(page, side, list)
    page:SetScript("OnShow", function()
        B.ScanInventory()
        if B.RefreshChars then B.RefreshChars() end
        B.Snapshot()
        Paint()
    end)
    page:SetScript("OnHide", function()
        if detail then detail:Hide() end
        if addPanel then addPanel:Hide() end
        HideSuggest()
        suggest.index = nil   -- rebuilt on the next search (new scans, new bags)
    end)
    return page
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
-- Mail sent from a broker character: tracked investments in it leave the stock
-- once the mail has gone out.
local pendingSend
if SendMail then hooksecurefunc("SendMail", function(recipient)
    pendingSend = nil
    if not ns.db then return end
    local me = MyChar()
    if not me then return end
    -- Stacks going to one of your broker characters: they will need slots there.
    local target = IsBrokerName(recipient) and CharByName(recipient)
    if target and target ~= me then
        local stacks = 0
        for i = 1, ATTACHMENTS_MAX_SEND or 12 do
            if GetSendMailItemLink and GetSendMailItemLink(i) then stacks = stacks + 1 end
        end
        if stacks > 0 then pendingSend = { stacksTo = target, stacks = stacks, items = {} } end
        return
    end
    if not me.broker then return end
    local out, any = {}, false
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do
        local link = GetSendMailItemLink and GetSendMailItemLink(i)
        local id = link and tonumber(link:match("item:(%d+)"))
        local entry = id and db().items[id]
        if entry and entry.kind == "invest" then
            local count = select(4, GetSendMailItem(i)) or 1
            out[id] = (out[id] or 0) + count
            any = true
        end
    end
    if any then pendingSend = { to = (recipient or "?"):match("^([^%-]+)") or recipient, items = out } end
end) end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
pcall(ev.RegisterEvent, ev, "MAIL_SEND_SUCCESS")
pcall(ev.RegisterEvent, ev, "MAIL_FAILED")
for _, e in ipairs({ "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "MAIL_INBOX_UPDATE", "MAIL_SHOW", "BAG_UPDATE_DELAYED", "BANKFRAME_CLOSED",
    "AUCTION_HOUSE_CLOSED" }) do pcall(ev.RegisterEvent, ev, e) end
local mailQueued, bagQueued = false, false
ev:SetScript("OnEvent", function(_, event)
    if not ns.db then return end
    if event == "BANKFRAME_OPENED" then
        bankOpen = true
        C_Timer.After(0.3, function() local c = MyChar() if c then ScanSlots(c) end end)
        return
    elseif event == "BANKFRAME_CLOSED" and bankOpen then
        local c = MyChar()
        if c then ScanSlots(c) end
        bankOpen = false
        C_Timer.After(1, function() B.ScanInventory(); B.Refresh() end)
        return
    elseif event == "PLAYERBANKSLOTS_CHANGED" then
        if bankOpen then local c = MyChar() if c then ScanSlots(c) end end
        return
    elseif event == "MAIL_SEND_SUCCESS" then
        local send = pendingSend
        pendingSend = nil
        if send and send.stacksTo then
            send.stacksTo.incoming = (send.stacksTo.incoming or 0) + send.stacks
            if B.RefreshChars then B.RefreshChars() end
        elseif send then
            for id, n in pairs(send.items) do
                local done = B.TakeOut(id, n, UnitName("player"), send.to)
                if done > 0 then
                    print(TAG .. ("%dx %s taken out of stock at cost (sent to %s)."):format(done, ItemName(id), send.to))
                end
            end
            B.Refresh()
        end
        return
    elseif event == "MAIL_FAILED" then
        pendingSend = nil
        return
    elseif event == "PLAYER_LOGIN" then
        C_Timer.After(5, function()
            B.ScanInventory()
            B.Snapshot()
        end)
        -- Only compares Naowh's scan time: cheap.
        C_Timer.NewTicker(60, function() B.Snapshot() end)
    elseif event == "MAIL_INBOX_UPDATE" or event == "MAIL_SHOW" then
        -- What waits in this character's mailbox (item stacks).
        local c = MyChar()
        if c and GetInboxNumItems and GetInboxHeaderInfo then
            local stacks = 0
            for i = 1, GetInboxNumItems() or 0 do
                stacks = stacks + (select(8, GetInboxHeaderInfo(i)) or 0)
            end
            c.inMail, c.incoming = stacks, 0
        end
        if mailQueued then return end
        mailQueued = true
        C_Timer.After(0.5, function() mailQueued = false; B.ScanMail() end)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        C_Timer.After(1, B.Snapshot)
    else
        if bagQueued then return end
        bagQueued = true
        C_Timer.After(1, function()
            bagQueued = false
            B.ScanInventory()
            B.Refresh()
            if B.RefreshChars and page and page:IsShown() then B.RefreshChars() end
        end)
    end
end)
