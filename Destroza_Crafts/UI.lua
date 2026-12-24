-- Destroza Crafts - the window: settings on the left, the craft list on the right.
local _, ns = ...
local W = ns.W

local INF = math.huge
local ROW_H = 22
local SIDEBAR_W = 236
local WIN_W, WIN_H = 1480, 866
-- settings folded in: just wide enough for the widest tab (Portfolio)
local WIN_W_FOLDED = 1236
local READY_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"

-- key, header, width, align
local COLUMNS = {
    -- Cost, vendor sale, ROI, cast time and the AH supply are in the row tooltip.
    { key = "name",   head = "Item",      w = 290, align = "LEFT" },
    { key = "source", head = "Recipe",    w = 150, align = "LEFT" },
    { key = "prof",   head = "Prof",      w = 56,  align = "LEFT" },
    { key = "skill",  head = "Skill",     w = 50,  align = "RIGHT" },
    { key = "profit", head = "Profit per craft", w = 110, align = "RIGHT" },
    { key = "intime", head = "Profit in 60m", w = 150, align = "RIGHT" },
    { key = "bags",   head = "Bags full", w = 150, align = "RIGHT" },
    { key = "crafter", head = "Crafter",  w = 150, align = "LEFT" },
}
local COL_TIPS = {
    name = "The crafted item. A green tick: this character knows the recipe.",
    skill = "Skill the recipe needs. Red: above your current skill.",
    cost = "Reagents at the cheaper of merchant price and the last auction scan.",
    sale = "What the result sells for (x how many one craft makes): vendor price, or with Sell results on the AH the auction price after the 5% cut when that pays more.",
    profit = "Sale minus reagent cost, per craft. An orange AH in front: the result is counted as sold on the auction house. The Fused Wiring icon: a Target Dummy you place and loot yourself (average).",
    roi = "Profit as a percentage of the reagent cost.",
    cast = "Time per craft: the recipe's cast time only.",
    gph = "Profit per hour if you only cast this recipe (cast time only).",
    times = "How many crafts the auction house supply allows (the scarcest reagent). Infinite: merchant reagents only.",
    total = "Profit x Max: what crafting the whole supply would earn (prices rising as you buy are ignored).",
    bags = "Profit for a bag full of crafts: as many as fit in your free bag space (and the AH supply allows) - what a left-click queues and what Best for you now picks by. Grey: how many crafts. Blue after Check live: only the crafts that still pay off at the real listings.",
    intime = "Profit in your planned crafting time (slider Crafting time): profit x as many crafts as the time allows, or the AH supply if that runs out first.",
    source = "Where to learn a recipe you don't have yet. Click Vendor or Trainer for every seller with waypoints; Shift-click for a waypoint to the nearest.",
    crafter = "Which of your characters can craft it: learned first, then skill high enough to learn. Hover a row for all of them.",
}
local STATUS_TEXT = {
    "|cff40ff40learned|r",
    "|cffffd200can learn|r",
    "|cffbbbbbbhas the profession - log in once to read skill|r",
    "|cffff5050skill too low|r",
}

-- Visible columns, left to right.
local function Visible(col)
    return not col.optional or ns.db[col.optional]
end

-- Rows that pay most as a placed and looted Target Dummy: a badge behind the
-- name with the Fused Wiring chance used - orange ~ = estimate, green = yours.
local function DummyBadge(row)
    if row.saleFrom ~= "dummy" or not row.dummy then return "" end
    local d = row.dummy
    return ("  |cff7fd4a0PLACE & LOOT|r |cff%s%s%.0f%%|r"):format(d.own and "40ff40" or "ff9933", d.own and "" or "~", d.rate * 100)
end
local function WiringIcon()
    local tex = C_Item.GetItemIconByID(ns.DUMMY_WIRING)
    return tex and ("|T%s:14:14:0:0:64:64:5:59:5:59|t "):format(tostring(tex)) or "|cff7fd4a0TD|r "
end

local function CrafterText(row)
    local first = row.crafters[1]
    if not first or first.status > 3 then return "|cff777777-|r" end
    local n = 0
    for _, x in ipairs(row.crafters) do
        if x.status == first.status then n = n + 1 end
    end
    local txt = ns.ClassColored(first.c.name, first.c.class)
    if first.status == 2 then txt = txt .. " |cffffd200*|r" elseif first.status == 3 then txt = txt .. " |cffbbbbbb?|r" end
    if n > 1 then txt = txt .. (" |cffbbbbbb+%d|r"):format(n - 1) end
    return txt
end

local frame, rows, headers, status, scroll, emptyText, loader, best, warnBar, colTint
local warnChips = {}
local searchBox, ahToggle
local searchText = ""          -- lower-case filter typed into the search bar (not saved)
local offset = 0
local widgets = {}

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------
local function ScanLine()
    local age = ns.ScanAge()
    local warn = ns.db.scanWarnHours * 3600
    local scan
    if not age then
        scan = "|cffff5050No auction scan yet - scan the auction house with Naowh.|r"
    else
        local h = age / 3600
        local txt = h < 1 and (math.max(1, math.floor(age / 60)) .. " min") or (math.floor(h) .. " h")
        -- scan age as a coloured badge: green < 1 h, yellow until the warning age, red past it
        local col, rgb
        if age > warn then col, rgb = "ff5050", "255:80:80"
        elseif age >= 3600 then col, rgb = "ffd200", "255:210:0"
        else col, rgb = "40ff40", "64:255:64" end
        scan = ("|TInterface\\Buttons\\WHITE8X8:8:8:0:0:8:8:0:8:0:8:%s|t |cff%sAH scan %s old|r"):format(rgb, col, txt)
        if age > warn then scan = scan .. " |cffff5050- rescan for current prices|r" end
    end
    local st = ns.stats
    local extra = ""
    if searchText ~= "" then
        extra = ("   |cffffd200%d match \"%s\"|r"):format(st.matched or 0, searchBox and searchBox:GetText() or searchText)
    end
    return ("%s   |cffffffff%d|r crafts shown of %d recipes   |cffbbbbbb%d free bag slots|r%s")
        :format(scan, st.shown, st.scanned, ns.FreeBagSlots(), extra)
end

local lastPending, lastProgressAt = 0, 0

-- Best craft for this character: known recipe, most profit for a bag full
-- of crafts (what a right-click queues: as many as fit, or as the AH supply
-- allows), or with "Top pick by planned time" most profit in the planned time.
-- Scan prices with a suspiciously cheap reagent (a few listings far below its
-- median) and no live check yet: shown with an orange "?".
local SUSPECT_MARK = "|cffff9933?|r "
local function Suspect(row) return row and row.suspect and not ns.LiveOf(row) end
-- checked live: a small blue tick before the numbers
local LIVE_MARK = "|T" .. READY_ICON .. ":12:12:0:0:64:64:0:64:0:64:102:204:255|t "

local function FullBags(row)
    local lv = ns.LiveOf(row)
    if lv then return lv.profit, lv.n end
    if not row.profit or row.profit <= 0 then return 0, 0 end
    local n = ns.CraftsThatFit(row, ns.CraftCap(row))
    return row.profit * n, n
end

local function BestRow()
    local byTime = ns.db.topPickTime
    local pick, fallback, pv, fv = nil, nil, 0, 0
    local ign = ns.db.ignoredRecipes
    for _, row in ipairs(ns.results or {}) do
        local v, n
        if ign[row.spell] then v = 0
        elseif byTime then v = row.inTime or row.profit or 0 else v, n = FullBags(row) end
        if v > 0 then
            row.bagCrafts, row.bagProfit = n, v
            if row.known and v > pv then pick, pv = row, v end
            if v > fv then fallback, fv = row, v end
        end
    end
    return pick, fallback
end

local WARN_COLOR = { bad = { 1, 0.35, 0.35 }, warn = { 1, 0.6, 0.2 }, info = { 0.75, 0.75, 0.75 } }

local function TopWarnings()
    local out = {}
    local scan = ns.ScanWarning and ns.ScanWarning()
    if scan then out[#out + 1] = { level = "bad", text = "AH scan old", title = "Naowh AH scan", lines = { scan } } end
    local free = ns.FreeBagSlots()
    if free < 5 then
        out[#out + 1] = { level = "warn", text = ("Bags: %d free"):format(free), title = "Bags almost full",
            lines = { "Crafts and their reagents need room. With Respect free bag space (Advanced) clicks add fewer crafts." } }
    end
    local thin = 0
    for _, row in ipairs(ns.results or {}) do
        if row.times and row.times ~= INF and row.times < 5 then thin = thin + 1 end
    end
    if thin > 0 then
        out[#out + 1] = { level = "info", text = ("%d with little AH supply"):format(thin), title = "Little on the AH",
            lines = { ("%d crafts can be made fewer than 5 times with what is listed. Hover a row: AH supply."):format(thin) } }
    end
    return out
end

local function PaintTop()
    if not best then return end
    local mine, any = BestRow()
    local row = mine or any
    best.row = row
    local r, g, b = W.Accent()
    best.tint:SetColorTexture(r, g, b, 0.08)
    W.SetBorder(best, r, g, b, 0.45)
    if row then
        best.icon:SetTexture(row.icon or 134400)
        best.icon:Show()
        best.name:SetText((row.name or "?") .. (mine and "" or "  |cffffd200(learn the recipe first)|r") .. DummyBadge(row))
        local lv = ns.LiveOf(row)
        if lv then
            best.value:SetText(("|cff66ccfflive:|r |cffbbbbbb%d of %d crafts pay off|r   %s"):format(lv.n, lv.wanted,
                ns.Money(math.floor(lv.profit + 0.5))))
        elseif ns.db.topPickTime then
            best.value:SetText(("%s/h   |cffbbbbbb%dm:|r %s"):format(ns.Money(math.floor((row.gph or 0) / 100) * 100),
                ns.db.planMinutes, ns.Money(row.inTime or 0)))
        else
            best.value:SetText(("|cffbbbbbbbags full: %d crafts|r   %s"):format(row.bagCrafts or 0,
                ns.Money(row.bagProfit or 0)))
        end
        best.btn:Show()
        local hasAH = ns.RowHasAH(row)
        best.label:SetText("BEST FOR YOU NOW  |cff888888·|r  " .. (lv and "|cff66ccffLIVE PRICES|r"
            or (hasAH and "SCAN PRICES" or "MERCHANT PRICES"))
            .. (Suspect(row) and "  |cff888888·|r  |cffff9933CHECK LIVE FIRST|r" or ""))
    else
        best.icon:Hide()
        best.name:SetText("|cff999999No profitable craft with these filters.|r")
        best.value:SetText("")
        best.btn:Hide()
        best.label:SetText("BEST FOR YOU NOW")
    end
    if ns.PaintLiveBtn then ns.PaintLiveBtn() end
    local list = TopWarnings()
    local x = 0
    -- the bar is narrow: chips that don't fit with their text shrink - one chip
    -- gets "..." at the end, several show only their "!" (hover for the text)
    local avail = warnBar:GetWidth() or 0
    local need = 0
    for _, w in ipairs(list) do
        warnBar.measure:SetText(w.text)
        need = need + warnBar.measure:GetStringWidth() + 26 + 6
    end
    local compact = avail > 0 and need - 6 > avail
    for i, w in ipairs(list) do
        local chip = warnChips[i]
        if not chip then
            chip = CreateFrame("Button", nil, warnBar)
            chip:SetHeight(20)
            W.Skin(chip, 0.35, 0.4, 0, 0, 0)
            chip.tint = chip:CreateTexture(nil, "BACKGROUND", nil, 1)
            chip.tint:SetAllPoints()
            chip.mark = W.Text(chip, 12, 1)
            chip.mark:SetPoint("LEFT", 7, 0)
            chip.text = W.Text(chip, 11, 1)
            chip.text:SetPoint("LEFT", chip.mark, "RIGHT", 5, 0)
            chip:SetScript("OnEnter", function(self)
                local d = self.data
                if not d then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(d.title, 1, 1, 1)
                for _, l in ipairs(d.lines or {}) do GameTooltip:AddLine(l, 0.85, 0.85, 0.85, true) end
                GameTooltip:Show()
            end)
            chip:SetScript("OnLeave", GameTooltip_Hide)
            warnChips[i] = chip
        end
        chip.data = w
        local c = WARN_COLOR[w.level] or WARN_COLOR.info
        chip.mark:SetText(w.level == "info" and "i" or "!")
        chip.mark:SetTextColor(c[1], c[2], c[3], 1)
        chip.text:SetText(w.text)
        chip.text:SetTextColor(c[1], c[2], c[3], 1)
        chip.tint:SetColorTexture(c[1], c[2], c[3], 0.08)
        W.SetBorder(chip, c[1], c[2], c[3], 0.45)
        chip.text:SetWidth(0)
        if compact and #list == 1 then
            chip.text:SetShown(true)
            chip.text:SetWidth(math.max(10, avail - 26))
            chip:SetWidth(avail)
        elseif compact then
            chip.text:SetShown(false)
            chip:SetWidth(22)
        else
            chip.text:SetShown(true)
            chip:SetWidth(chip.text:GetStringWidth() + 26)
        end
        chip:ClearAllPoints()
        chip:SetPoint("LEFT", warnBar, "LEFT", x, 0)
        x = x + chip:GetWidth() + 6
        chip:Show()
    end
    for i = #list + 1, #warnChips do warnChips[i]:Hide() end
    warnBar.none:SetShown(#list == 0)
    if ns.PaintAHToggle then ns.PaintAHToggle() end
end

-- While item data is still loading: a progress bar instead of a half-built list.
local function ShowLoader(pendingNow)
    local st = ns.stats
    local total = math.max(st.total or 0, 1)
    local done = math.max(0, total - pendingNow)
    local pct = math.floor(done / total * 100)
    loader.text:SetText(("Loading item data  %d%%"):format(pct))
    loader.sub:SetText(("%d / %d items - the list appears when everything is in"):format(done, total))
    local r, g, b = W.Accent()
    loader.fill:SetColorTexture(r, g, b, 0.85)
    loader.fill:SetWidth(math.max(1, loader.track:GetWidth() * done / total))
    loader:Show()
    if ns.StartWatchdog then ns.StartWatchdog() end
    if pendingNow ~= lastPending then lastPending, lastProgressAt = pendingNow, GetTime() end
end

-- The rows the list shows: ns.results, narrowed by the search bar. Every word
-- typed must appear in the item name (or the profession). The top pick,
-- warnings and Check live keep using the full ns.results.
local searchWords = {}
local function VisibleList()
    local all = ns.results or {}
    if searchText == "" then return all end
    local out = {}
    for _, row in ipairs(all) do
        -- smart search (W.SearchMatch): name and profession, any word order, word starts
        local hay = row.searchHay
        if not hay then
            hay = W.SearchPrep((row.name or "") .. " " .. (row.prof and (row.prof.name or row.prof.short) or ""))
            if row.name then row.searchHay = hay end
        end
        if W.SearchMatch(searchWords, hay) then out[#out + 1] = row end
    end
    return out
end

local function Paint()
    if not frame then return end
    if ns.stats.pending > 0 then
        for _, line in ipairs(rows) do line:Hide() end
        scroll:Hide()
        emptyText:Hide()
        ShowLoader(ns.stats.pending)
        status:SetText(ScanLine())
        return
    end
    loader:Hide()
    lastPending, lastProgressAt = 0, 0
    local list = VisibleList()
    ns.stats.matched = #list
    local maxOff = math.max(0, #list - #rows)
    offset = math.max(0, math.min(offset, maxOff))
    scroll.busy = true
    scroll:SetMinMaxValues(0, math.max(maxOff, 0.001))
    scroll:SetValue(offset)
    scroll.busy = false
    scroll:SetShown(maxOff > 0)

    for i, line in ipairs(rows) do
        local row = list[i + offset]
        line.data = row
        if not row then
            line:Hide()
        else
            line:Show()
            local c = line.cells
            line.icon:SetTexture(row.icon or 134400)
            line.known:SetShown(row.known)
            local name = row.name or ("item " .. row.item)
            if row.made > 1 then name = name .. " |cffbbbbbbx" .. row.made .. "|r" end
            line.star.text:SetText(ns.IsFavorite(row.spell) and "|cffffd200*|r" or "|cff444444*|r")
            line.star:SetShown(ns.HasFavorites())
            local ignored = ns.db.ignoredRecipes[row.spell]
            if ignored then name = name .. " |cff888888IGNORED|r" end
            line:SetAlpha(ignored and 0.5 or 1)
            name = name .. DummyBadge(row)
            line.dummyTint:SetShown(row.saleFrom == "dummy")
            line.dummyEdge:SetShown(row.saleFrom == "dummy")
            c.name:SetText(name)
            local qc = row.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[row.quality]
            if qc then c.name:SetTextColor(qc.r, qc.g, qc.b) else c.name:SetTextColor(1, 1, 1) end
            local srcText, clickable = ns.SourceText(row)
            c.source:SetText(srcText)
            line.srcBtn.row = row
            line.srcBtn:SetShown(clickable)
            c.prof:SetText(row.prof.short)
            local have = ns.Skill(row.prof.id)
            c.skill:SetText(row.skill)
            if not have or have < row.skill then c.skill:SetTextColor(1, 0.35, 0.35) else c.skill:SetTextColor(1, 1, 1) end
            local tint = row.isLive and "66ccff" or nil   -- live numbers in blue
            local mark = Suspect(row) and SUSPECT_MARK or (row.isLive and LIVE_MARK or "")
            local ahTag = row.saleFrom == "ah" and "|cffff9933AH|r " or (row.saleFrom == "disenchant" and "|cffb57edcDE|r ")
                or (row.saleFrom == "dummy" and WiringIcon()) or ""
            c.profit:SetText(row.missing and "|cffff5050?|r" or row.profit and (mark .. ahTag .. ns.Money(row.profit, true, tint)) or "|cff777777-|r")
            if row.bagProfit then
                c.bags:SetText(mark .. ("|cffbbbbbb%dx|r "):format(row.bagCrafts or 0) .. ns.Money(math.floor(row.bagProfit + 0.5), nil, tint))
            else
                c.bags:SetText("|cff777777-|r")
            end
            if row.inTime then
                local txt = ns.Money(row.inTime, nil, tint)
                if row.planMins and row.planMins < ns.db.planMinutes - 0.5 then
                    txt = ("|cffbbbbbb%dm|r "):format(math.max(1, math.floor(row.planMins + 0.5))) .. txt
                end
                c.intime:SetText(txt)
            else
                c.intime:SetText("|cff777777-|r")
            end
            c.crafter:SetText(CrafterText(row))
        end
    end
    local r, g, b = W.Accent()
    for _, h in ipairs(headers) do
        if h.key == "intime" then h.head = ("Profit in %dm"):format(ns.db.planMinutes) end
        h:SetShown(Visible(h.col))
        local active = h.key == ns.db.sortKey
        h.text:SetText(h.head)
        if active then h.text:SetTextColor(r, g, b, 1) else h.text:SetTextColor(1, 1, 1, W.DIM_A) end
        h.arrow:SetShown(active)
        if active then
            -- the arrow beside the text, on the side the column's text grows from
            local w = h.text:GetStringWidth() + 4
            h.arrow:ClearAllPoints()
            if h.col.align == "RIGHT" then
                h.arrow:SetPoint("RIGHT", h, "RIGHT", -w, 0)
            else
                h.arrow:SetPoint("LEFT", h, "LEFT", w, 0)
            end
            if ns.db.sortDesc then h.arrow:SetTexCoord(0, 0.5625, 0, 1) else h.arrow:SetTexCoord(0, 0.5625, 1, 0) end
            h.arrow:SetVertexColor(r, g, b, 1)
            -- and the whole column lightly tinted
            colTint:ClearAllPoints()
            colTint:SetPoint("TOPLEFT", h, "TOPLEFT", -3, 0)
            colTint:SetPoint("RIGHT", h, "RIGHT", 3, 0)
            colTint:SetPoint("BOTTOM", colTint:GetParent(), "BOTTOM", 0, 22)
            colTint.tex:SetColorTexture(r, g, b, 0.07)
            colTint:Show()
        end
    end
    status:SetText(ScanLine())
    PaintTop()
    local resetShown = false
    if not ns.NaowhReady() then
        emptyText:SetText("Naowh Forever: Professions is not loaded.\n|cffbbbbbbEnable it in the AddOns list and /reload.|r")
        emptyText:Show()
    elseif #list == 0 and not ns.calcDone and ns.ScanAge() then
        emptyText:SetText("Press |cffffd200Refresh|r (top right) to work out the profitable crafts.\n|cffbbbbbbThe list is only calculated when you ask for it - the button glows when there is new data.|r")
        emptyText:Show()
    elseif #list == 0 and not ns.ScanAge() then
        emptyText:SetText("No AH scan yet.\n|cffbbbbbbOpen the Auction House and run Naowh's scan - the list fills in by itself.|r")
        emptyText:Show()
    elseif #list == 0 and searchText ~= "" then
        emptyText:SetText("No craft matches your search.\n|cffbbbbbbClear the search bar to see all crafts again.|r")
        emptyText:Show()
    elseif #list == 0 then
        emptyText:SetText("No craft passes the filters.")
        emptyText:Show()
        resetShown = true
    else
        emptyText:Hide()
    end
    if emptyText.reset then emptyText.reset:SetShown(resetShown) end
end

-- Called while items load (Calc.lua). Done: build the list once.
function ns.LoadProgress()
    if not (frame and frame:IsShown()) or ns.stats.pending == 0 then return end
    local now = ns.PendingCount()
    ns.stats.pending = now
    if now == 0 then
        ns.Refresh("loading done")
    else
        ShowLoader(now)
    end
end

-- Some items never answer: after 8 seconds without progress, show what we have.
-- Runs only while the loading bar is up.
local watchdog
function ns.StartWatchdog()
    if watchdog then return end
    watchdog = C_Timer.NewTicker(1, function()
        if not (frame and frame:IsShown() and ns.stats.pending > 0) then
            watchdog:Cancel()
            watchdog = nil
            return
        end
        if lastProgressAt > 0 and GetTime() - lastProgressAt > 8 then
            ns.GiveUpPending()
            ns.Refresh("loading timed out")
        end
    end)
end

-- Debug log: why the list recalculated, and which crafts came or went.
local lastShown = {}
local function Describe(row)
    return ("%s  profit %s  cost %s  sale %s  times %s  liquid %s  missing %s"):format(
        row.link or row.name or ("item " .. row.item), ns.Money(row.profit), ns.Money(row.cost),
        ns.Money(row.sale), tostring(row.times), tostring(row.liquid), tostring(row.missing))
end

local function LogChanges(reason)
    local now = {}
    for _, row in ipairs(ns.results) do now[row.spell] = row end
    if not ns.db.debug then lastShown = now; return end
    local came, went = {}, {}
    for spell, row in pairs(now) do if not lastShown[spell] then came[#came + 1] = row end end
    for spell, row in pairs(lastShown) do if not now[spell] then went[#went + 1] = row end end
    local tag = "|cffffd200VendorCrafts debug:|r "
    print(tag .. ("recalc (%s) at %.1f  shown %d  +%d -%d  pending %d"):format(
        reason or "?", GetTime(), #ns.results, #came, #went, ns.stats.pending))
    for i = 1, math.min(3, #came) do print(tag .. "|cff40ff40+|r " .. Describe(came[i])) end
    for i = 1, math.min(3, #went) do print(tag .. "|cffff5050-|r " .. Describe(went[i])) end
    lastShown = now
end

-- What the list depends on: the AH scan, your bags, your skills and the
-- profession choice. Opening the window again with all of it unchanged (and
-- the last calculation under a minute old) only repaints - no recalculation.
local lastSig, lastCalcAt = nil, 0
local function InputSig()
    local nf = ns.Naowh()
    local scan = nf and nf.AuctionScanTime and nf.AuctionScanTime() or 0
    local parts = { scan, ns.Legacy.Sig(), ns.BagGen and ns.BagGen() or 0, ns.FreeBagSlots() }
    local skills = ns.ReadSkills()
    for id, rank in pairs(skills) do parts[#parts + 1] = id .. "=" .. rank end
    for id, on in pairs(ns.cdb.profs or {}) do if on then parts[#parts + 1] = "p" .. id end end
    table.sort(parts, function(a, b) return tostring(a) < tostring(b) end)
    return table.concat(parts, ",")
end
local origRecalc = ns.Recalc
ns.Recalc = function(...)
    local r = origRecalc(...)
    lastSig, lastCalcAt = InputSig(), GetTime()
    ns.calcDone = true
    return r
end

-- The list is worked out only when you ask: Refresh, Check live, the AH
-- button, a changed setting. New data on its own (an AH scan, bags, a skill
-- point, opening the window) only lights up the Refresh button.
local refreshBtn
local AUTO = { ["window opened"] = true, ["profession skill or recipe changed"] = true, ["auto"] = true }
local function PaintRefreshHint()
    if not refreshBtn then return end
    local stale = ns.NaowhReady() and ns.ScanAge() and (not lastSig or InputSig() ~= lastSig)
    refreshBtn.stale = stale and true or false
    if refreshBtn:IsMouseOver() then return end
    if stale then
        local r, g, b = W.Accent()
        W.SetBorder(refreshBtn, r, g, b, 0.9)
        refreshBtn.text:SetTextColor(r, g, b, 1)
    else
        W.SetBorder(refreshBtn, 1, 1, 1, 0.15)
        refreshBtn.text:SetTextColor(1, 1, 1, 0.9)
    end
end
ns.PaintRefreshHint = PaintRefreshHint

function ns.Refresh(reason)
    if not frame or not frame.vendorPage:IsShown() then return end
    if AUTO[reason] then
        Paint()       -- keep the list as it is; the button says when new data is in
        PaintRefreshHint()
        return
    end
    ns.ReadSkills()
    ns.Recalc()
    LogChanges(reason or "button")
    Paint()
    PaintRefreshHint()
end

local refreshQueued = false
function ns.QueueRefresh(reason)
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.15, function()
        refreshQueued = false
        ns.Refresh(reason or "settings")
    end)
end

-- Recalcs nobody clicked for (items loading, skill changes): at most one every
-- 3 seconds, so the list can't keep jumping.
function ns.AutoRefresh(reason)
    -- no recalculation by itself any more: only the Refresh button lights up
    if frame and frame:IsShown() then PaintRefreshHint() end
end

-- While the list is open, look every 2 seconds whether new data came in
-- (a finished AH scan, bags, skills) - cheap, only the inputs are compared.
local hintTicker
local function WatchInputs(on)
    if on and not hintTicker then
        hintTicker = C_Timer.NewTicker(2, function()
            if frame and frame:IsShown() and frame.vendorPage:IsShown() then PaintRefreshHint() end
        end)
    elseif not on and hintTicker then
        hintTicker:Cancel()
        hintTicker = nil
    end
end
ns.WatchInputs = WatchInputs

-------------------------------------------------------------------------------
-- Row tooltip
-------------------------------------------------------------------------------
-- Target Dummies: the average loot, the Fused Wiring chance it is worked out
-- with, and the chance a dummy needs to pay for its reagents.
local function DummyTooltip(row, mult)
    local d, used = row.dummy, row.saleFrom == "dummy"
    local v = used and 1 or 0.6
    if used then
        GameTooltip:AddLine("Place & loot: don't sell this dummy. Put it on the ground, wait until it breaks (about 15 sec) and loot it - the chance for Fused Wiring is what pays.", 0.5, 0.83, 0.63, true)
    end
    GameTooltip:AddDoubleLine("Placed and looted" .. (row.vendorSale and "" or mult) .. " |cffbbbbbb(average, AH prices after cut)|r",
        ns.Money(row.dummySale), v, v, v, v, v, v)
    GameTooltip:AddDoubleLine("   Fused Wiring chance", ("%.0f%% %s"):format(d.rate * 100,
        d.own and ("|cff40ff40(your %d dummies)|r"):format(d.n) or "|cffff9933(estimate)|r"), 0.8, 0.8, 0.8, 1, 1, 1)
    if d.own then
        GameTooltip:AddDoubleLine("   Other loot per dummy", ns.Money(math.floor(d.other + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1)
    else
        GameTooltip:AddDoubleLine("   Your own dummies", ("%d of %d until your loot counts"):format(d.n, ns.DUMMY_NEED),
            0.8, 0.8, 0.8, 1, 1, 1)
        if d.n > 0 then
            local got = ns.DummyStats(row.item).items[ns.DUMMY_WIRING] or 0
            GameTooltip:AddDoubleLine("   Your Fused Wiring so far", ("%d (%.0f%%)"):format(got, got / d.n * 100), 0.8, 0.8, 0.8, 1, 1, 1)
        end
    end
    if not row.missing then
        local need = math.max(0, (row.cost / row.made - d.other) / d.wiring * 100)
        GameTooltip:AddDoubleLine("   Chance needed to break even", ("%.0f%%"):format(need), 0.8, 0.8, 0.8, 1, 1, 1)
    end
end

local function RowTooltip(line)
    local row = line.data
    if not row then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if row.link then GameTooltip:SetHyperlink(row.link) else GameTooltip:AddLine(row.name or "?") end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Reagents per craft", 1, 0.82, 0)
    for _, p in ipairs(row.parts) do
        local pname = C_Item.GetItemInfo(p.id) or ("item " .. p.id)
        local src
        if not p.each then
            src = "|cffff5050no price|r"
        elseif p.from == "vendor" then
            src = "|cffbbbbbbmerchant|r"
        else
            src = p.supply and ("|cffbbbbbbAH, %d listed|r"):format(p.supply) or "|cffbbbbbbAH|r"
        end
        GameTooltip:AddDoubleLine(("%dx %s  %s"):format(p.need, pname, src),
            p.each and ns.Money(p.each * p.need) or "-", 1, 1, 1, 1, 1, 1)
    end
    if Suspect(row) then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffff9933? Suspiciously cheap on the AH|r")
        for _, s in ipairs(row.suspect) do
            local sname = C_Item.GetItemInfo(s.id) or ("item " .. s.id)
            GameTooltip:AddDoubleLine(("%s: cheapest %s"):format(sname, ns.Money(s.each)),
                "median " .. ns.Money(s.median), 1, 0.8, 0.6, 1, 0.8, 0.6)
        end
        GameTooltip:AddLine("Probably only a few cheap listings - the rest costs more. Check live reads the real listings.", 0.85, 0.85, 0.85, true)
        if row.medianProfit then
            GameTooltip:AddDoubleLine("Profit per craft at median prices", ns.Money(row.medianProfit, true), 1, 1, 1, 1, 1, 1)
        end
    end
    local lv = ns.LiveOf(row)
    if lv then
        GameTooltip:AddLine(" ")
        if row.scanProfit then
            GameTooltip:AddDoubleLine("Profit per craft (scan)", ns.Money(row.scanProfit, true), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine("|cff66ccffLive:|r " .. ("%d of %d crafts pay off"):format(lv.n, lv.wanted),
            ns.Money(math.floor(lv.profit + 0.5)), 1, 1, 1, 1, 1, 1)
        if lv.n > 0 then
            GameTooltip:AddDoubleLine("AH reagents per craft (live)", ns.Money(math.floor(lv.spend / lv.n + 0.5)),
                0.8, 0.8, 0.8, 1, 1, 1)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Reagent cost", ns.Money(row.cost), 1, 1, 1, 1, 1, 1)
    local mult = (row.made > 1 and (" (x" .. row.made .. ")") or "")
    if row.bonus > 0 then mult = mult .. (" |cffbbbbbb+%d%% Master Chef|r"):format(ns.Legacy.Get("cookExtra")) end
    local isAH = row.saleFrom == "ah"
    if row.vendorSale then
        local v = row.saleFrom == "vendor" and 1 or 0.6
        GameTooltip:AddDoubleLine("Vendor sale" .. mult, ns.Money(row.vendorSale), v, v, v, v, v, v)
    end
    if row.deSale then
        local v = row.saleFrom == "disenchant" and 1 or 0.6
        GameTooltip:AddDoubleLine("Disenchanted" .. (row.vendorSale and "" or mult) .. " |cffbbbbbb(expected dust/essences, AH prices after cut)|r",
            ns.Money(row.deSale), v, v, v, v, v, v)
    end
    if row.ahSale then
        local v = isAH and 1 or 0.6
        GameTooltip:AddDoubleLine("AH sale after 5% cut" .. (row.vendorSale and "" or mult)
            .. (" |cffbbbbbb(%s each, %s listed)|r"):format(ns.Money(row.ahEach), tostring(row.ahListed or "?")),
            ns.Money(row.ahSale), v, v, v, v, v, v)
    elseif ns.db.sellAH and row.ahListed then
        GameTooltip:AddDoubleLine("AH sale", ("only %d listed - not counted"):format(row.ahListed), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
    end
    if row.dummy then DummyTooltip(row, mult) end
    if isAH then
        GameTooltip:AddLine("Counted as sold on the AH - selling takes time, and many at once push the price down.", 1, 0.6, 0.2, true)
    end
    GameTooltip:AddDoubleLine("Profit per craft", row.profit and ns.Money(row.profit, true) or "-", 1, 1, 1, 1, 1, 1)
    if row.cast and row.saleFrom == "dummy" then
        GameTooltip:AddDoubleLine("Time per dummy", "2 min (cooldown, at most 30 per hour)", 1, 1, 1, 1, 1, 1)
    elseif row.cast then
        GameTooltip:AddDoubleLine("Time per craft", ("%.1f sec (cast time%s)"):format(row.cast,
            row.rod and ", |cffbbbbbbStirring Rod|r" or ""), 1, 1, 1, 1, 1, 1)
    end
    if row.roi then GameTooltip:AddDoubleLine("Return on cost (ROI)", ("%d%%"):format(math.floor(row.roi + 0.5)), 1, 1, 1, 1, 1, 1) end
    if row.gph then GameTooltip:AddDoubleLine("Gold per hour", ns.Money(row.gph), 1, 1, 1, 1, 1, 1) end
    if row.times == INF then
        GameTooltip:AddDoubleLine("AH supply", "merchant reagents only - no limit", 1, 1, 1, 1, 1, 1)
    elseif row.times then
        GameTooltip:AddDoubleLine("AH supply", ("%d crafts, %s profit"):format(row.times, ns.Money(row.total or 0)), 1, 1, 1, 1, 1, 1)
    end
    if row.inTime then
        GameTooltip:AddDoubleLine(("In %d min"):format(ns.db.planMinutes),
            ("%d crafts, %d min: %s"):format(row.planCrafts, math.floor(row.planMins + 0.5), ns.Money(row.inTime)),
            1, 1, 1, 1, 1, 1)
    end
    local srcLine = ns.SourceTooltipLine(row)
    if srcLine then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(srcLine, 0.9, 0.9, 0.9, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Your characters (" .. row.prof.name .. " " .. row.skill .. ")", 1, 0.82, 0)
    if #row.crafters == 0 then
        GameTooltip:AddLine("None of your characters has " .. row.prof.name .. ".", 0.7, 0.7, 0.7)
    end
    for _, x in ipairs(row.crafters) do
        local right = STATUS_TEXT[x.status]
        if x.rank and x.status ~= 1 then right = right .. (" |cffbbbbbb(%d)|r"):format(x.rank) end
        GameTooltip:AddDoubleLine(ns.ClassColored(x.c.name, x.c.class) .. (x.c.self and " |cffbbbbbb(you)|r" or ""),
            right, 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    local where = ns.db.addToQueue and "queue" or "materials for"
    GameTooltip:AddLine("Click: menu - " .. where .. " 30 min (15 min at an oven or station) / bags full / an amount, ignore, link", 0.6, 0.8, 1, true)
    GameTooltip:AddLine("Shift-click: link the item", 0.6, 0.8, 1)
    GameTooltip:Show()
end

-- Cooking: minus the Iron Oven safety net (Profit Crafts > Advanced), so
-- there is time to place the oven and start - as Queue Iron Oven 15 min does.
local function Safety(row)
    if row.prof and row.prof.id == 185 then return ns.db.ovenBuffer or 10 end
    return 0
end
local function InTime(row)
    if not row.profit or row.profit <= 0 or not row.planCrafts then return 0, 0 end
    local n = math.max(0, row.planCrafts - Safety(row))
    if n > 0 then n = ns.CraftsThatFit(row, n) end
    return row.profit * n, n
end
-- How many crafts "bags full" is: as many as fit (merchant reagents, no
-- supply limit) or as the AH supply allows (AddToShopping then keeps it to
-- what fits, with Respect free bag space on).
local function FullCount(row)
    if row.times == INF or not row.times then return ns.CraftsThatFit(row, ns.CraftCap(row)) end
    return ns.CraftCap(row)
end

-- Crafts in a fixed time (30 min: the AFK limit; 15 min: an Iron Oven or a
-- camp station stands that long), minus `safety` crafts, at most the AH
-- supply and what fits in your bags.
local function CraftsIn(row, minutes, safety)
    if not row.cast or row.cast <= 0 then return 0 end
    local n = math.floor(minutes * 60 / row.cast)
    if row.times and row.times ~= INF then n = math.min(n, row.times) end
    n = math.max(0, n - (safety or 0))
    if n > 0 then n = ns.CraftsThatFit(row, n) end
    return n
end
-- The 15-minute station a recipe needs: Iron Oven for cooking, else a camp
-- station (Tanning Rack, Spinning Wheel, Sewing Machine, Loom).
local function StationOf(row)
    if row.prof and row.prof.id == 185 then return "Iron Oven" end
    return ns.SU and ns.SU.StationOf and row.spell and ns.SU.StationOf(row.spell, row.item) or nil
end

local Add
-- Menu lines for the time options: always 30 min; with a station also
-- 15 min and 15 min minus the safety net.
local function TimeItems(row, fresh)
    local out = {}
    local n30 = CraftsIn(row, 30, 0)
    out[#out + 1] = { text = ("30 min crafting (%d crafts)"):format(n30), disabled = n30 < 1,
        func = function() Add(row, n30, fresh) end,
        tip = "As many crafts as you can make in 30 minutes - the time you can craft without being logged out as AFK. At most what fits in your bags." }
    local st = StationOf(row)
    if st then
        local buf = ns.db.ovenBuffer or 10
        local n15, n15s = CraftsIn(row, 15, 0), CraftsIn(row, 15, buf)
        out[#out + 1] = { text = ("15 min %s (%d crafts)"):format(st, n15), disabled = n15 < 1,
            func = function() Add(row, n15, fresh) end,
            tip = ("As many crafts as fit in the 15 minutes a %s stands."):format(st) }
        out[#out + 1] = { text = ("15 min with safety net (%d crafts)"):format(n15s), disabled = n15s < 1,
            func = function() Add(row, n15s, fresh) end,
            tip = ("15 minutes at the %s minus %d crafts, so you have time to place it and start. The safety net is under Profit Crafts > Advanced."):format(st, buf) }
    end
    return out
end

function Add(row, n, fresh)
    n = math.min(math.floor(n or 0), ns.MAX_CRAFTS)
    if n < 1 then
        print(("|cffffd200%s:|r no room in your bags for even one craft."):format(ns.NAME))
        return
    end
    ns.AddToShopping(row, n, fresh)
    if status then status:SetText(ScanLine()) end
end

-- Right-click menu: 1 stack, half the bags, the planned time, or a number.
local amountMenu
local menuClosedAt = 0
local function AmountMenu(row, fresh)
    local m = amountMenu
    if not m then
        m = CreateFrame("Frame", "Destroza_VendorCraftsAmountMenu", UIParent)
        m:SetFrameStrata("DIALOG")
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        W.Skin(m, 0.97, 0.15)
        tinsert(UISpecialFrames, m:GetName())
        W.CloseOnOutsideClick(m)
        m:SetWidth(220)
        m.title = W.Text(m, 12, 1)
        m.title:SetPoint("TOPLEFT", 8, -7)
        m.title:SetPoint("RIGHT", m, "RIGHT", -8, 0)
        m.items = {}
        for i = 1, 3 do
            local b = CreateFrame("Button", nil, m)
            b:SetHeight(20)
            b:SetPoint("TOPLEFT", 4, -24 - (i - 1) * 21)
            b:SetPoint("RIGHT", m, "RIGHT", -4, 0)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.08)
            b.left = W.Text(b, 11, 1)
            b.left:SetPoint("LEFT", 6, 0)
            b.right = W.Text(b, 11, 0.7)
            b.right:SetPoint("RIGHT", -6, 0)
            b.right:SetJustifyH("RIGHT")
            b:SetScript("OnClick", function(self)
                m:Hide()
                if self.n and m.row then Add(m.row, self.n, m.fresh) end
            end)
            m.items[i] = b
        end
        m.customLabel = W.Text(m, 11, 1)
        m.customLabel:SetPoint("TOPLEFT", 10, -24 - 3 * 21 - 4)
        m.customLabel:SetText("Number of crafts")
        m.edit = CreateFrame("EditBox", nil, m)
        m.edit:SetSize(60, 20)
        m.edit:SetAutoFocus(false)
        m.edit:SetNumeric(true)
        m.edit:SetMaxLetters(3)
        m.edit:SetFont(W.FontPath(), 11, "")
        m.edit:SetTextInsets(6, 6, 0, 0)
        m.edit:SetJustifyH("RIGHT")
        W.Skin(m.edit, 0.6, 0.2, 0, 0, 0)
        m.edit:SetPoint("RIGHT", m, "TOPRIGHT", -52, -24 - 3 * 21 - 10)
        local function Go()
            local n = tonumber(m.edit:GetText() or "")
            m:Hide()
            if n and n > 0 and m.row then Add(m.row, n, m.fresh) end
        end
        m.go = W.Button(m, "OK", 40, 22, Go)
        m.go:SetPoint("LEFT", m.edit, "RIGHT", 4, 0)
        m.edit:SetScript("OnEnterPressed", Go)
        m.edit:SetScript("OnEscapePressed", function() m:Hide() end)
        m:SetHeight(24 + 3 * 21 + 34)
        m:HookScript("OnHide", function() m.edit:ClearFocus(); menuClosedAt = GetTime() end)
        amountMenu = m
    end
    m.row, m.fresh = row, fresh
    m.title:SetText(row.name or "?")
    local full = FullCount(row)
    local stack = select(8, C_Item.GetItemInfo(row.item)) or 20
    local perStack = math.max(1, math.ceil(stack / (row.made or 1)))
    if row.times and row.times ~= INF then perStack = math.min(perStack, row.times) end
    local _, plan = InTime(row)
    local opts = {
        { "1 stack", perStack, ("%d crafts"):format(perStack) },
        { "Half the bags", math.max(1, math.floor(full / 2)), ("%d crafts"):format(math.max(1, math.floor(full / 2))) },
        { ("Planned time (%dm)"):format(ns.db.planMinutes or 60), plan, ("%d crafts"):format(plan) },
    }
    for i, o in ipairs(opts) do
        local b = m.items[i]
        b.left:SetText(o[1])
        b.right:SetText(o[3])
        b.n = o[2]
        b:SetEnabled(o[2] > 0)
        b:SetAlpha(o[2] > 0 and 1 or 0.4)
    end
    m.edit:SetText("")
    W.AtCursor(m)
    m:Show()
end

-- fresh: empty Naowh's Craft Queue and Shopping List before adding (the
-- Queue button at the auction house: only this craft is bought).
local function RowClick(line, button, fresh)
    local row = line.data
    if not row then return end
    -- the click that closes the amount menu must not queue the row below it
    if (amountMenu and amountMenu:IsShown()) or GetTime() - menuClosedAt < 0.6 or W.JustClosed(button) then return end
    if IsModifiedClick("CHATLINK") and row.link then
        ChatEdit_InsertLink(row.link)
        return
    end
    do
        local ign = ns.db.ignoredRecipes[row.spell]
        local full = FullCount(row)
        if full > 0 then full = ns.CraftsThatFit(row, full) end   -- what really fits
        GameTooltip:Hide()
        local items = TimeItems(row, fresh)
        for _, it in ipairs({
            { text = ("Bags full (%d crafts)"):format(full), disabled = full < 1,
              func = function() Add(row, full, fresh and "full" or nil) end,
              tip = "As many as fit in your bags (and the AH supply allows)." },
            { text = "Choose the amount...", func = function() AmountMenu(row, fresh) end,
              tip = "1 stack, half the bags, the planned time or your own number." },
            { text = ns.IsFavorite(row.spell) and "Remove from favorites" or "Add to favorites", disabled = not ns.HasFavorites(),
              func = function() ns.ToggleFavorite(row.spell) end,
              tip = "The same star as in Naowh's profession window (per character)." },
            { text = ign and "Stop ignoring this recipe" or "Ignore this recipe", func = function()
                if ign then ns.db.ignoredRecipes[row.spell] = nil else ns.db.ignoredRecipes[row.spell] = true end
                ns.QueueRefresh("ignore")
            end, tip = "Ignored recipes leave the list, the top pick and the auction house top 3. Recipes > Show ignored recipes lists them again." },
            { text = "Link in chat", disabled = not row.link, func = function() ChatEdit_InsertLink(row.link) end },
        }) do items[#items + 1] = it end
        if ns.IsDummy(row.item) then
            local st = ns.DummyStats(row.item)
            items[#items + 1] = { text = ("Reset my dummy loot count (%d)"):format(st and st.n or 0), disabled = not st,
                func = function() ns.ResetDummyStats(row.item); ns.QueueRefresh("dummy count reset") end,
                tip = "Forgets the loot counted for this kind of dummy, on all your characters. The estimate is used again until enough new ones are counted." }
        end
        W.OpenMenu(row.name or "?", items)
    end
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
-- Settings change: store, recalc, and repaint the sidebar (greyed-out options).
local function Setting(key)
    return function() return ns.db[key] end, function(v)
        ns.db[key] = v
        ns.QueueRefresh()
        W.UpdateAll(widgets)
    end
end

-- Profession icons for the sidebar switches
local PROF_ICONS = {
    [171] = "Interface\\Icons\\Trade_Alchemy",
    [164] = "Interface\\Icons\\Trade_BlackSmithing",
    [185] = "Interface\\Icons\\INV_Misc_Food_15",
    [333] = "Interface\\Icons\\Trade_Engraving",
    [202] = "Interface\\Icons\\Trade_Engineering",
    [129] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    [165] = "Interface\\Icons\\INV_Misc_ArmorKit_17",
    [186] = "Interface\\Icons\\Trade_Mining",
    [197] = "Interface\\Icons\\Trade_Tailoring",
}
ns.PROF_ICONS = PROF_ICONS

local function BuildSidebar(side, area)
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
    local function Check(label, key, tip)
        local get, set = Setting(key)
        local w = W.Check(side, label, get, set, tip)
        Place(w, W.CHECK_ROW)
        return w
    end
    local function Slider(label, key, minV, maxV, step, fmt, tip, icon, edit)
        local get, set = Setting(key)
        y = y - 2
        local w = W.Slider(side, label, minV, maxV, step, get, set, fmt, tip, icon, edit)
        Place(w, 34)
        return w
    end
    local function Legacy(label, key, minV, maxV, step, fmt, tip, icon, edit)
        y = y - 2
        Place(ns.Legacy.Bind(W.Slider(side, label, minV, maxV, step, function() return ns.Legacy.Get(key) end,
            function(v) ns.Legacy.Set(key, v); ns.QueueRefresh() end, fmt, tip, icon, edit), key), 34)
    end
    -- Legacy talent icons, read from their spells (fallbacks if the client has none)
    local function SpellIcon(spellID, fallback)
        local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
        return tex or fallback
    end

    Head("Professions")
    Check("Show all professions", "showAllProfs", "On: every profession is shown. Click a single profession below to show only that one.")
    for _, p in ipairs(ns.PROFESSIONS) do
        Place(W.Check(side, p.name,
            -- with Show all professions on, every profession counts as on
            function() return ns.db.showAllProfs or (ns.cdb.profs[p.id] and true or false) end,
            function(v)
                if ns.db.showAllProfs then
                    -- leaving "all": keep only the one that was clicked
                    ns.db.showAllProfs = false
                    wipe(ns.cdb.profs)
                    ns.cdb.profs[p.id] = true
                else
                    ns.cdb.profs[p.id] = v or nil
                end
                ns.QueueRefresh()
                W.UpdateAll(widgets)
            end,
            "Show crafts of this profession. With Show all professions on: a click shows only this one.",
            PROF_ICONS[p.id]), W.CHECK_ROW)
    end

    Head("Characters")
    Check("Count all my characters", "countAlts",
        "Learned recipes only / Only what my skill allows: any of your characters counts, not just this one. A character is known after it logged in once with this addon.")
        :SetActiveWhen(function() return ns.db.learnedOnly or ns.db.skillOnly end,
            "Inactive: only matters with Learned recipes only or Only what my skill allows.")

    Head("Recipes")
    Check("Learned recipes only", "learnedOnly", "Off: every recipe in Naowh's database, learned or not. With Count all my characters: learned by any of them.")
    Check("Favorites first", "favoritesFirst",
        "Starred recipes stay on top of the list, whatever you sort by. The star is the same as in Naowh's profession window (per character).")
        :SetActiveWhen(ns.HasFavorites, "Inactive: Naowh's Professions module (NaowhForever_Professions) is not loaded.")
    Check("Favorites only", "favoritesOnly",
        "Only starred recipes: click the star in front of a row, or the star in Naowh's profession window - it is the same list (per character). All other filters still apply.")
        :SetActiveWhen(ns.HasFavorites, "Inactive: Naowh's Professions module (NaowhForever_Professions) is not loaded.")
    Check("Show ignored recipes", "showIgnoredRecipes", "Also list recipes you ignored (right-click a row > Ignore this recipe). They stay out of the top pick.")
    Check("Only what my skill allows", "skillOnly", "Hide recipes that need more skill than you have.")
    Check("Merchant reagents only", "vendorOnly", "Only crafts whose reagents all come from a merchant: no risk, any amount.")
    Check("Buy reagents on the AH", "useAH", "Off: only merchant prices count; reagents without one show as unpriced.")
        :SetActiveWhen(function() return not ns.db.vendorOnly end,
            "Inactive: Merchant reagents only is on, so no reagent comes from the AH.")
    Check("Sell results to a vendor", "sellVendor", "Count the result's vendor price.")
    Check("Disenchant results", "sellDE", "Count what disenchanting the result gives (expected dust/essences at AH prices after the 5% cut, from Naowh's tables; needs an enchanter). Rows that pay most disenchanted show a purple DE before the profit.")
    Check("Loot Target Dummies", "sellDummy", "Count what a Target Dummy gives on average when you place it and loot it: Fused Wiring at its auction price after the 5% cut. The drop chance starts as an estimate (15% / 25% / 35%); your own dummies are counted, and after 50 of a kind your real loot is used, other parts included. A dummy you place and don't loot within 10 minutes counts as empty. One dummy per 2 min cooldown. Rows that pay most this way are green and say PLACE & LOOT with the chance used (orange: estimate, green: your own).")
    Check("Sell results on the AH", "sellAH", "Count the result's auction price (after the 5% cut). Of all ticked ways the one that pays most counts. Rows sold on the AH show an orange AH before the profit.")
    ns.sellAHCheck = widgets[#widgets]
    Check("Hide unprofitable crafts", "hideLoss", "Hide crafts whose sale pays less than the reagents cost.")
    Check("Hide crafts without a price", "hideUnpriced", "A reagent with no merchant price and no auction price, or a result whose vendor price has not loaded.")

    Slider("Crafting time", "planMinutes", 15, 180, 15, function(v) return v .. " min" end,
        "How long you plan to craft. The Profit in X min column shows what each recipe earns in that time.")

    ---------------------------------------------------------------------------
    -- Advanced: set once, folded away by default
    ---------------------------------------------------------------------------
    y = y - 8
    local advBtn = CreateFrame("Button", nil, side)
    advBtn:SetPoint("TOPLEFT", side, "TOPLEFT", 6, y)
    advBtn:SetPoint("RIGHT", side, "RIGHT", -6, 0)
    advBtn:SetHeight(20)
    W.Skin(advBtn, 0.35, 0.12, 0, 0, 0)
    advBtn.text = W.Text(advBtn, 10, 0.8)
    advBtn.text:SetPoint("LEFT", 6, 0)
    advBtn.arrow = W.Text(advBtn, 12, 1)
    advBtn.arrow:SetPoint("RIGHT", -6, 0)
    y = y - 26
    local adv = {}
    local advStart = #widgets + 1
    local yFold = y
    local function AdvHead(text)
        y = y - 4
        local h = W.Section(side, text)
        h:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
        adv[#adv + 1] = h
        y = y - 16
    end
    AdvHead("Thresholds")
    Slider("Min profit per craft", "minProfit", 0, 100000, 500, function(v) return ns.Money(v) end,
        "Hide crafts that earn less than this per craft. 0 = no limit.", nil, W.EditMoney)
    Slider("Min ROI", "minROI", 0, 300, 5, function(v) return v .. "%" end,
        "Hide crafts whose profit is less than this percentage of the reagent cost. 0% = no limit.")
    do
        local get, set = Setting("stirringRod")
        local _, rodIcon = ns.ItemQuick(ns.STIRRING_ROD)
        local w = W.Check(side, "Cookie's Stirring Rod", get, set,
            "You craft cooking recipes with Cookie's Stirring Rod equipped (Equip: Increases your Cooking speed by 25%). Cooking crafts count as 25% faster, which raises their gold per hour and the crafts that fit in the planned time. A wand, so only Mages, Priests and Warlocks can use it.",
            rodIcon or "Interface\\Icons\\INV_Wand_07")
        Place(w, W.CHECK_ROW)
        w:SetActiveWhen(ns.HasWandUser,
            "Inactive: none of your characters can use wands (Mage, Priest, Warlock). A character counts after it logged in once with this addon.")
    end
    Slider("Faction discount", "factionDiscount", 0, 10, 10, function(v) return v > 0 and "Honored  (10%)" or "none" end,
        "Reputation discount at the merchant you buy reagents from: Honored with that merchant's faction = 10%.",
        "Interface\\Icons\\INV_Misc_Note_02")
    Slider("AH sale: min listings", "sellMinListed", 0, 50, 1, function(v) return v .. " listed" end,
        "Sell results on the AH: the result's auction price only counts when your newest scan saw at least this many listings of it. Also for what you loot from Target Dummies.")
        :SetActiveWhen(function() return ns.db.sellAH or ns.db.sellDummy end,
            "Inactive: only matters with Sell results on the AH or Loot Target Dummies.")
    AdvHead("Legacy talents")
    Place(ns.Legacy.Button(side, SIDEBAR_W - 20), 30)
    Legacy("Master Chef", "cookExtra", 0, 50, 10, function(v) return ("Rank %d/5  (%d%%)"):format(v / 10, v) end,
        "Your chance for an extra result on cooking recipes from the Legacy talent Master Chef (10% per rank, 50% at rank 5). Cooking crafts count with the average extra: 10% = 1.1 results per craft.",
        SpellIcon(1225457, "Interface\\Icons\\INV_Misc_Food_15"), W.EditRank(10))
    Legacy("Bartering", "vendorDiscount", 0, 10, 5, function(v) return ("Rank %d/2  (%d%%)"):format(v / 5, v) end,
        "Legacy talent Bartering: less gold for merchant items (rank 2 = 10%). Merchant items are priced from their base price, then this and Faction discount come off.",
        SpellIcon(1225459, "Interface\\Icons\\INV_Misc_Coin_02"), W.EditRank(5))
    AdvHead("Other")
    Slider("Warn if AH scan is older", "scanWarnHours", 1, 72, 1, function(v) return v .. " h" end,
        "The scan age at the bottom turns yellow when the scan is older than 1 h and red past this age.")

    AdvHead("On click")
    Check("Add to Craft Queue", "addToQueue",
        "On: a click queues the craft in Naowh's Craft Queue, which puts the missing materials on the Shopping List itself. Off: only the materials go on the Shopping List. The queue belongs to the character you are logged in on.")
    Check("Respect free bag space", "bagSpaceLimit",
        "Never add more crafts than fit in your free bag slots (all reagents plus the results).")
    Slider("Iron Oven safety net", "ovenBuffer", 0, 20, 1, function(v) return v .. (v == 1 and " craft" or " crafts") end,
        "Queue Iron Oven 15 min (in the profession window, under Queue bags full): this many crafts fewer than fit in 15 minutes, so you have time to place the oven and start cooking. Default 10 crafts = about 30 sec at a 3 sec cast.",
        "Interface\\Icons\\INV_Misc_Food_15")
    AdvHead("Best for you now")
    Check("Top pick by planned time", "topPickTime",
        "Off (default): the top pick is the craft with the most profit for a bag full of crafts - what a right-click on Queue adds. On: the most profit in the planned crafting time.")
    Place(W.Check(side, "Top 3 at the auction house", function() return ns.Top3On() end,
        function(v) ns.SetTop3(v) end,
        "The panel with the 3 best crafts under Naowh's Scan Prices button, for all characters (also switchable right at the auction house). Building it recalculates every vendor craft when the auction house opens, which can cause a short stutter. Off (default): no panel and no calculation when you open the AH."),
        W.CHECK_ROW)
    ns.top3Check = widgets[#widgets]
    for i = advStart, #widgets do adv[#adv + 1] = widgets[i] end
    local yFull = y

    local DEF = { minProfit = 0, minROI = 0, scanWarnHours = 24, addToQueue = true,
        bagSpaceLimit = true }
    local function PaintAdv()
        local open = ns.db.vcAdvanced and true or false
        for _, w in ipairs(adv) do w:SetShown(open) end
        local n = 0
        for k, v in pairs(DEF) do if ns.db[k] ~= nil and ns.db[k] ~= v then n = n + 1 end end
        local r, g, b = W.Accent()
        advBtn.text:SetText("ADVANCED" .. (n > 0 and ("  |cff%02x%02x%02x%d changed|r"):format(r * 255, g * 255, b * 255, n) or ""))
        advBtn.arrow:SetText(open and "-" or "+")
        advBtn.arrow:SetTextColor(r, g, b, 1)
        -- the sidebar scrolls (mouse wheel) when it doesn't fit the window
        if area then area:SetContentHeight((open and -yFull or -yFold) + 8) end
    end
    ns.advLast = adv[#adv]
    advBtn:SetScript("OnClick", function() ns.db.vcAdvanced = not ns.db.vcAdvanced; PaintAdv() end)
    advBtn:SetScript("OnEnter", function(self)
        local r, g, b = W.Accent(); W.SetBorder(self, r, g, b, 0.8)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Advanced settings", 1, 1, 1)
        GameTooltip:AddLine("Thresholds, Legacy talents, faction discount, scan warning and what a click does. Usually set once.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    advBtn:SetScript("OnLeave", function(self) W.SetBorder(self, 1, 1, 1, 0.12); GameTooltip:Hide() end)
    widgets[#widgets + 1] = { Update = PaintAdv }
    PaintAdv()
end

-------------------------------------------------------------------------------
-- Check live: the real listings for the most promising recipes (each AH
-- reagent read once), for a bag full of crafts each. Queues nothing; the list,
-- the top pick and Queue use the result for 5 minutes. The window's button and
-- the one at the auction house (under Naowh's Scan Prices) share all of this.
-------------------------------------------------------------------------------
local SCAN_STALE = 1800   -- older Naowh scan: run it first
local scanWait            -- ticker while Naowh's scan runs
local liveButtons = {}
function ns.AddLiveButton(b) liveButtons[#liveButtons + 1] = b end

-- Naowh shows its scan progress ("Scanning 45%") only on its own button at
-- the auction house; find that button to mirror the percentage here.
local naowhBtn
local function NaowhScanButton()
    if naowhBtn and naowhBtn.label then return naowhBtn end
    local ah = _G.AuctionHouseFrame
    if not ah then return end
    for _, child in ipairs({ ah:GetChildren() }) do
        local l = child.label
        local t = l and l.GetText and l:GetText()
        if t and (t:find("Scan Prices", 1, true) or t:find("Scanning", 1, true)) then
            naowhBtn = child
            return child
        end
    end
end

-- Busy look while Naowh scans or the live check runs: three dots that light
-- up one after another, and a pulsing accent border.
local function Busy(self, base)
    self.base = base
    if self.busyTick then return end
    local step, t = 0, 0
    local function Draw()
        local lit = step % 4
        local dots = ""
        for i = 1, 3 do dots = dots .. (i <= lit and "|cffffffff.|r" or "|cff505050.|r") end
        self.text:SetText(self.base .. " " .. dots)
    end
    Draw()
    self.busyTick = C_Timer.NewTicker(0.1, function()
        t = t + 0.1
        if t >= 0.4 then t = 0; step = step + 1 end
        Draw()
        local r, g, b = W.Accent()
        W.SetBorder(self, r, g, b, 0.45 + 0.45 * math.abs(math.sin(GetTime() * 3)))
    end)
end
local function Idle(self)
    if self.busyTick then self.busyTick:Cancel(); self.busyTick = nil end
    self.text:SetText(self.idleText or "Check live")
    W.SetBorder(self, 1, 1, 1, 0.15)
end
local function AllBusy(base) for _, b in ipairs(liveButtons) do Busy(b, base) end end
local function AllIdle() for _, b in ipairs(liveButtons) do Idle(b) end end

-- The list as it is now, also when the window is closed (the auction house
-- button works without it).
local function Recompute()
    if frame and frame.vendorPage and frame.vendorPage:IsShown() and frame:IsShown() then
        ns.Refresh("live")
    else
        if ns.ReadSkills then ns.ReadSkills() end
        ns.Recalc()
    end
end

local function RunCheck()
    Recompute()
    local rows = ns.results or {}
    AllBusy("Checking")
    ns.LiveCheckAll(rows, function(row)
        local n = FullCount(row)
        if ns.db.bagSpaceLimit then n = ns.CraftsThatFit(row, n) end
        return n
    end, function(i, total)
        AllBusy(("%d / %d"):format(i, total))
    end, function(count, skipped)
        AllIdle()
        local tag = "|cffffd200" .. ns.NAME .. ":|r "
        if count == nil then
            print(tag .. "the auction house is closed or still busy - try again in a moment.")
        elseif count == 0 then
            print(tag .. "no recipe in the list uses AH reagents - merchant prices never change.")
        else
            print(tag .. ("live prices read for the %d most promising recipes%s. The list (blue numbers) and Queue use them for 5 minutes.")
                :format(count, (skipped or 0) > 0 and (" (%d skipped: no profit even at scan prices, or further down)"):format(skipped) or ""))
            C_Timer.After(301, function()   -- back to scan numbers when they expire
                ns.QueueRefresh()
                if ns.PaintAHPick then ns.PaintAHPick() end
            end)
        end
        ns.QueueRefresh()
        if ns.PaintAHPick then ns.PaintAHPick() end
    end)
end

function ns.LiveClick()
    if scanWait then return end
    if not ns.AHOpen() then
        print(("|cffffd200%s:|r open the auction house first."):format(ns.NAME))
        return
    end
    for _, b in ipairs(liveButtons) do if b.busyTick then return end end
    local nf = ns.Naowh()
    local at = nf and nf.AuctionScanTime and nf.AuctionScanTime()
    if nf and nf.AuctionScan and (not at or GetServerTime() - at > SCAN_STALE) then
        -- Naowh's scan first; the live check follows once it has new prices
        local cool = nf.AuctionScanWait and nf.AuctionScanWait()
        print(("|cffffd200%s:|r AH scan %s - running Naowh's scan first, then the live check.%s"):format(ns.NAME,
            at and ("%d min old"):format(math.floor((GetServerTime() - at) / 60)) or "missing",
            (cool and cool > 0) and (" The fast scan is free again in %d min, so Naowh reads page by page - that takes longer.")
                :format(math.ceil(cool / 60)) or ""))
        AllBusy("Scanning")
        local before, waited = at or 0, 0
        nf.AuctionScan()
        scanWait = C_Timer.NewTicker(0.25, function()
            waited = waited + 0.25
            local b = NaowhScanButton()
            local t = b and b.label:GetText()
            local pct = t and t:match("(%d+)%%")
            AllBusy(pct and ("Scan " .. pct .. "%") or "Scanning")
            local now = nf.AuctionScanTime and nf.AuctionScanTime()
            local finished = now and now > before
            if finished or waited > 300 or not ns.AHOpen() then
                scanWait:Cancel()
                scanWait = nil
                if not finished then
                    AllIdle()
                    print(("|cffffd200%s:|r Naowh's scan didn't finish - click Check live again when it's done."):format(ns.NAME))
                    return
                end
                ns.QueueRefresh()                       -- new prices into the list first
                C_Timer.After(2, RunCheck)
            end
        end)
        return
    end
    RunCheck()
end

-------------------------------------------------------------------------------
-- At the auction house: a "Profit Crafts live" button under Naowh's Scan
-- Prices and the current best deal under it, with Queue (left: bags full,
-- right: choose the amount) - the window is not needed for it.
-------------------------------------------------------------------------------
local ahPanel

-- Top 3 panel on or off, account-wide (default off).
function ns.Top3On() return ns.db and ns.db.ahTop3On and true or false end
function ns.SetTop3(v)
    ns.db.ahTop3On = v and true or false
    if ns.ahSwitch then ns.ahSwitch.check:Update() end
    if ns.top3Check then ns.top3Check:Update() end
    if ns.OnAHToggle then ns.OnAHToggle() end
end

-- Small switch under Naowh's Scan Prices button, always there at the AH:
-- cheap to build, the panel itself only when it is on.
local function BuildAHSwitch()
    if ns.ahSwitch then return end
    local ah = _G.AuctionHouseFrame
    if not ah then return end
    local f = CreateFrame("Frame", nil, ah)
    f:SetSize(230, 26)
    f:SetFrameStrata("HIGH")
    W.Skin(f, 0.92, 0.12)
    local nb = NaowhScanButton()
    if nb then
        f:SetPoint("TOPLEFT", nb, "BOTTOMLEFT", 0, -4)
    else
        f:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 0, -36)
    end
    local c = W.Check(f, "Destroza: Top 3 crafts", function() return ns.Top3On() end,
        function(v) ns.SetTop3(v) end,
        "Shows the 3 best vendor crafts here (for all characters).\n\nOff (default): no panel and no calculation when you open the auction house.")
    c:SetPoint("LEFT", 8, 0)
    c:SetPoint("RIGHT", -6, 0)
    f.check = c
    ns.ahSwitch = f
end

-- Crafts and profit in the planned crafting time ("15 min"), never more
-- than fit in your bags. Live-checked rows already carry live numbers.
local function AHValue(row)
    if ns.db.ahMode == "full" then return FullBags(row) end
    return InTime(row)
end

local function BuildAH()
    if ahPanel then return end
    local ah = _G.AuctionHouseFrame
    if not ah then return end
    local p = CreateFrame("Frame", nil, ah)
    p:SetSize(560, 160)
    p:SetFrameStrata("HIGH")
    W.Skin(p, 0.92, 0.12)
    p:SetPoint("TOPLEFT", ns.ahSwitch or ah, "BOTTOMLEFT", 0, ns.ahSwitch and -2 or -36)
    local btn = W.Button(p, "Profit Crafts live", 160, 22, function() ns.LiveClick() end)
    btn.idleText = "Profit Crafts live"
    btn:SetPoint("TOPLEFT", 6, -6)
    ns.AddLiveButton(btn)
    btn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Profit Crafts live", 1, 1, 1)
        GameTooltip:AddLine("Same as Check live on the Profit Crafts tab, with its filters: reads the real listings for the 10 most promising recipes and shows the best deal below.", 0.85, 0.85, 0.85, true)
        GameTooltip:AddLine("Is Naowh's AH scan older than 30 minutes, it runs that scan first.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", GameTooltip_Hide)
    btn:SetWidth(140)
    -- what the numbers mean: crafts in the planned time or a bag full
    p.mode = W.Segment(p, {
        { text = ("%d min"):format(ns.db.planMinutes or 15), get = function() return ns.db.ahMode ~= "full" end,
          set = function() ns.db.ahMode = "time"; ns.PaintAHPick() end,
          tip = "Rank and show the crafts by what they make in your planned crafting time (Profit Crafts > Crafting time), as many as fit in your bags." },
        { text = "Bags full", get = function() return ns.db.ahMode == "full" end,
          set = function() ns.db.ahMode = "full"; ns.PaintAHPick() end,
          tip = "Rank and show the crafts by what a bag full of crafts makes (full reagent stacks, or what the AH supply allows)." },
    }, 24)
    p.mode:SetPoint("LEFT", btn, "RIGHT", 8, 0)
    p.mode:SetWidth(150)
    -- AH sale on/off (the same setting as "Sell results on the AH")
    p.sell = W.Check(p, "Sell results on AH", function() return ns.db.sellAH end, function(v)
        ns.db.sellAH = v
        if ns.sellAHCheck then ns.sellAHCheck:Update() end
        if ns.PaintAHToggle then ns.PaintAHToggle() end
        Recompute()
        ns.PaintAHPick()
    end, "Also sell the results on the AH (after the 5% cut) when that pays more than the vendor. Off: vendor only. Same setting as in the window.")
    p.sell:SetPoint("LEFT", p.mode, "RIGHT", 12, 0)
    p.sell:SetWidth(170)
    p.title = W.Text(p, 9, W.SECTION_A)
    p.title:SetPoint("TOPLEFT", 10, -40)
    p.ver = W.Text(p, 9, 0.4)
    p.ver:SetPoint("TOPRIGHT", -6, -4)
    p.ver:SetJustifyH("RIGHT")
    p.ver:SetText("v" .. (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("Destroza_Crafts", "Version") or ""))
    -- Top 3: one line each - icon, name and crafts, spend, sell for, net
    -- profit, Queue. Column heads above.
    local ROW_H, TOP = 34, -56
    local COLS = { { "SPEND", 82, "Reagents for all crafts (what you carry counts at its price)." },
        { "SELL FOR", 82, "What the results bring back (AH after the 5% cut, or the vendor)." },
        { "NET PROFIT", 82, "Sell for minus spend." } }
    local Q_W = 58
    local function ColRight(i)   -- right edge of a figure column, from the panel's right
        local x = -(6 + Q_W + 8)
        for k = #COLS, i + 1, -1 do x = x - COLS[k][2] - 4 end
        return x
    end
    p.head = {}
    for i, c in ipairs(COLS) do
        local h = W.Text(p, 9, W.SECTION_A)
        h:SetPoint("TOPRIGHT", p, "TOPRIGHT", ColRight(i) - 4, -40)
        h:SetJustifyH("RIGHT")
        h:SetText(c[1])
        local hit = CreateFrame("Frame", nil, p)
        hit:SetAllPoints(h)
        hit:EnableMouse(true)
        W.Tip(hit, c[1]:sub(1, 1) .. c[1]:sub(2):lower(), c[3])
        p.head[i] = h
    end
    p.title:SetPoint("RIGHT", p, "RIGHT", ColRight(1) - COLS[1][2] - 8, 0)
    p.lines = {}
    for i = 1, 3 do
        local l = CreateFrame("Frame", nil, p)
        l:SetHeight(ROW_H - 2)
        l:SetPoint("TOPLEFT", p, "TOPLEFT", 4, TOP - (i - 1) * ROW_H)
        l:SetPoint("RIGHT", p, "RIGHT", -4, 0)
        l.bg = l:CreateTexture(nil, "BACKGROUND", nil, 1)
        l.bg:SetAllPoints()
        l.rank = W.Text(l, 10, 0.45)
        l.rank:SetPoint("LEFT", 2, 0)
        l.rank:SetText(i)
        l.icon = l:CreateTexture(nil, "ARTWORK")
        l.icon:SetSize(26, 26)
        l.icon:SetPoint("LEFT", 14, 0)
        l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        l.queue = W.Button(l, "Queue", Q_W, 22, function(self)
            local row = l.row
            if not row then return end
            GameTooltip:Hide()
            local nFull = FullCount(row)
            if nFull > 0 then nFull = ns.CraftsThatFit(row, nFull) end   -- what really fits
            local items = TimeItems(row, true)
            for _, it in ipairs({
                { text = ("Bags full (%d crafts)"):format(nFull), disabled = nFull < 1,
                  func = function() Add(row, nFull, "full") end,
                  tip = "As many as fit in your bags, rounded down to full reagent stacks." },
                { text = "Choose the amount...", func = function() AmountMenu(row, true) end,
                  tip = "1 stack, half the bags, the planned time or your own number." },
            }) do items[#items + 1] = it end
            W.OpenMenu(row.name or "Queue", items)
        end)
        l.queue:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        l.queue:SetPoint("RIGHT", -2, 0)
        l.queue:HookScript("OnEnter", function(self)
            if not l.row then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(l.row.name or "Queue", 1, 1, 1)
            GameTooltip:AddLine("Click: choose - 30 min (15 min at an oven or station), bags full or your own amount", 0.6, 0.8, 1)
            GameTooltip:AddLine("Empties Naowh's Craft Queue and Shopping List first, so only this craft is on them.", 1, 0.82, 0, true)
            GameTooltip:AddLine("The reagents go on Naowh's Shopping List - Check Prices there finds and buys them.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end)
        l.queue:HookScript("OnLeave", GameTooltip_Hide)
        l.fig = {}
        for k, c in ipairs(COLS) do
            local f = W.Text(l, k == 3 and 12 or 11, 1)
            f:SetPoint("RIGHT", l, "RIGHT", ColRight(k), 0)
            f:SetJustifyH("RIGHT")
            f:SetWidth(c[2])
            l.fig[k] = f
        end
        l.profitBg = l:CreateTexture(nil, "BACKGROUND", nil, 2)
        l.profitBg:SetPoint("RIGHT", l, "RIGHT", ColRight(3) + 4, 0)
        l.profitBg:SetSize(COLS[3][2] + 8, ROW_H - 8)
        l.name = W.Text(l, 12, 1)
        l.name:SetPoint("TOPLEFT", l.icon, "TOPRIGHT", 7, 1)
        l.name:SetPoint("RIGHT", l, "RIGHT", ColRight(1) - COLS[1][2] - 8, 0)
        l.name:SetWordWrap(false)
        l.sub = W.Text(l, 10, 0.7)
        l.sub:SetPoint("BOTTOMLEFT", l.icon, "BOTTOMRIGHT", 7, -1)
        l.sub:SetPoint("RIGHT", l.name, "RIGHT", 0, 0)
        l.sub:SetWordWrap(false)
        local hit = CreateFrame("Frame", nil, l)
        hit:SetPoint("TOPLEFT", l.icon, "TOPLEFT")
        hit:SetPoint("BOTTOMRIGHT", l.queue, "BOTTOMLEFT", -4, 0)
        hit:EnableMouse(true)
        hit:SetScript("OnEnter", function(self) self.data = l.row; if l.row then RowTooltip(self) end end)
        hit:SetScript("OnLeave", GameTooltip_Hide)
        p.lines[i] = l
    end
    p.empty = W.Text(p, 11, 0.6)
    p.empty:SetPoint("TOPLEFT", 10, TOP - 8)
    p.TOP, p.ROW_H = TOP, ROW_H
    ahPanel = p
end

-- The best crafts by net profit in the panel's mode: the planned time
-- ("15 min", default) or a bag full (live result when checked).
-- Up to `k` you know; none known: the single best one you'd have to learn.
local function TopRows(k)
    local known, any, anyV = {}, nil, 0
    for _, row in ipairs(ns.results or {}) do
        local v, n = AHValue(row)
        row.ahCrafts, row.ahProfit = n, v
        if ns.db.ignoredRecipes[row.spell] then v = 0 end
        if v > 0 then
            if row.known then known[#known + 1] = { row = row, v = v } end
            if v > anyV then any, anyV = row, v end
        end
    end
    table.sort(known, function(a, b)
        if a.v ~= b.v then return a.v > b.v end
        return (a.row.spell or 0) < (b.row.spell or 0)
    end)
    local out = {}
    for i = 1, math.min(k, #known) do out[i] = known[i].row end
    if #out == 0 and any then out[1] = any end
    return out, #known > 0
end

function ns.PaintAHPick()
    if not ahPanel then return end
    local open = ns.AHOpen() and ns.Top3On()
    ahPanel:SetShown(open)
    if not open then return end
    local r, g, b = W.Accent()
    W.SetBorder(ahPanel, r, g, b, 0.45)
    local rows, mine = TopRows(3)
    local anyLive, anySuspect = false, false
    for _, row in ipairs(rows) do
        if ns.LiveOf(row) then anyLive = true end
        if Suspect(row) then anySuspect = true end
    end
    ahPanel.title:SetText("BEST FOR YOU NOW  |cff888888·|r  " .. (anyLive and "|cff66ccffLIVE PRICES|r" or "SCAN PRICES")
        .. (anySuspect and "  |cffff9933CHECK LIVE FIRST|r" or ""))
    for _, h in ipairs(ahPanel.head) do h:SetShown(#rows > 0) end
    ahPanel.empty:SetShown(#rows == 0)
    ahPanel.empty:SetText("No profitable craft with your filters.")
    for i, l in ipairs(ahPanel.lines) do
        local row = rows[i]
        l.row = row
        l:SetShown(row ~= nil)
        if row then
            local lv = ns.LiveOf(row)
            local n, profit, sub = row.ahCrafts or 0, row.ahProfit or 0, nil
            local full = ns.db.ahMode == "full"
            if full then
                sub = lv and ("|cff66ccff%d of %d crafts pay off|r"):format(lv.n, lv.wanted) or ("bags full: %d crafts"):format(n)
            else
                sub = ("%d min: %d crafts"):format(ns.db.planMinutes or 15, n)
                    .. (Safety(row) > 0 and (" |cffbbbbbb(-%d safety)|r"):format(Safety(row)) or "")
                    .. (lv and "  |cff66ccfflive|r" or "")
            end
            if Suspect(row) then sub = SUSPECT_MARK .. sub end
            -- bags full: what Queue really adds is full reagent stacks
            local nr = full and ns.RoundToStacks(row, n) or n
            if nr < n and n > 0 then
                profit = profit * nr / n
                sub = sub .. ("  |cffbbbbbb-> %d (full stacks)|r"):format(nr)
                n = nr
            end
            profit = math.floor(profit + 0.5)
            local sell = math.floor((row.sale or 0) * n + 0.5)
            l.icon:SetTexture(row.icon or 134400)
            l.name:SetText((row.name or "?") .. (mine and "" or "  |cffffd200(learn first)|r"))
            l.sub:SetText(row.saleFrom == "dummy" and strtrim(DummyBadge(row)) .. "  " .. (sub or "") or sub)
            l.fig[1]:SetText(ns.MoneyTone(sell - profit, "cost"))
            l.fig[2]:SetText(ns.MoneyTone(sell, "gain"))
            l.fig[3]:SetText(ns.MoneyTone(profit, profit >= 0 and "gain" or "cost"))
            l.profitBg:SetColorTexture(r, g, b, i == 1 and 0.18 or 0.08)
            l.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.025 or 0)
            l.rank:SetTextColor(1, 1, 1, i == 1 and 0.9 or 0.45)
        end
    end
    local shown = math.max(1, #rows)
    ahPanel:SetHeight(-ahPanel.TOP + shown * ahPanel.ROW_H + 4)
end

ns.OnAHToggle = function()
    PaintTop()
    if ns.AHOpen() then
        BuildAHSwitch()
        if ns.ahSwitch then ns.ahSwitch.check:Update() end
    end
    if not ns.Top3On() then
        -- panel off: nothing is built or calculated when the AH opens
        if ahPanel then ahPanel:Hide() end
        return
    end
    if ns.AHOpen() then
        BuildAH()
        if ahPanel and not (frame and frame:IsShown()) then Recompute() end   -- scan prices for the pick
    end
    ns.PaintAHPick()
end

local function BuildList(list)
    status = W.Text(list, 11, 1)
    status:SetPoint("TOPLEFT", 4, -6)

    -- Refresh and Check live: big, on the line of the top pick
    local function Big(b)
        local f, _, fl = b.text:GetFont()
        if f then b.text:SetFont(f, 13, fl) end
    end
    local refresh = W.Button(list, "Refresh", 104, 28, function() ns.Refresh() end,
        "Works out the list with the latest scan, bag space and skills. It is only calculated when you ask for it; the button glows in your accent colour when there is new data (a new AH scan, bags or skills changed).")
    refreshBtn = refresh
    refresh:HookScript("OnLeave", function() PaintRefreshHint() end)
    refresh:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -28)
    Big(refresh)

    local liveBtn = W.Button(list, "Check live", 130, 28, function() ns.LiveClick() end)
    liveBtn.idleText = "Check live"
    ns.AddLiveButton(liveBtn)
    liveBtn:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
    Big(liveBtn)
    liveBtn:SetMotionScriptsWhileDisabled(true)
    liveBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Check live", 1, 1, 1)
        GameTooltip:AddLine("Reads the real auction listings for the 10 most promising recipes in the list (with your filters), for a bag full of crafts each, and works out how many still pay off. Nothing is queued.", 0.85, 0.85, 0.85, true)
        GameTooltip:AddLine("Recipes that don't pay off even at the scan's cheapest prices are skipped - live can only be more expensive.", 0.85, 0.85, 0.85, true)
        GameTooltip:AddLine("Is Naowh's AH scan older than 30 minutes, it runs that scan first and then the live check.", 0.85, 0.85, 0.85, true)
        GameTooltip:AddLine("For 5 minutes the top pick, the row tooltips and Queue use these live numbers.", 0.85, 0.85, 0.85, true)
        if not ns.AHOpen() then GameTooltip:AddLine("Open the auction house first.", 1, 0.5, 0.3, true) end
        GameTooltip:Show()
    end)
    liveBtn:HookScript("OnLeave", GameTooltip_Hide)
    ns.PaintLiveBtn = function()
        local on = ns.AHOpen()
        liveBtn:SetEnabled(on)
        liveBtn:SetAlpha(on and 1 or 0.4)
    end
    -- the status line is as wide as its text; the warning chips follow it
    -------------------------------------------------------------------------
    -- Top strip: the best craft right now (left), warnings (right)
    -------------------------------------------------------------------------
    best = CreateFrame("Frame", nil, list)
    best:SetPoint("TOPLEFT", 0, -28)
    best:SetSize(560, 34)
    W.Skin(best, 0.35, 0.3, 0, 0, 0)
    best.tint = best:CreateTexture(nil, "BACKGROUND", nil, 1)
    best.tint:SetAllPoints()
    best.label = W.Text(best, 9, W.SECTION_A)
    best.label:SetPoint("TOPLEFT", 8, -4)
    best.label:SetText("BEST FOR YOU NOW")
    best.icon = best:CreateTexture(nil, "ARTWORK")
    best.icon:SetSize(18, 18)
    best.icon:SetPoint("BOTTOMLEFT", 8, 3)
    best.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    best.name = W.Text(best, 12, 1)
    best.name:SetPoint("LEFT", best.icon, "RIGHT", 6, 0)
    best.name:SetPoint("RIGHT", best, "RIGHT", -270, 0)
    best.value = W.Text(best, 12, 1)
    best.value:SetPoint("RIGHT", best, "RIGHT", -96, -6)
    best.value:SetJustifyH("RIGHT")
    best.btn = W.Button(best, "Queue", 80, 22, function(_, button)
        if best.row then RowClick({ data = best.row }, button) end
    end)
    best.btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- the same click hints as on a row
    best.btn:HookScript("OnEnter", function(self)
        local row = best.row
        if not row then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(row.name or "Queue", 1, 1, 1)
        GameTooltip:AddLine("Click: menu - 15 min / bags full / an amount, ignore, link", 0.6, 0.8, 1, true)
        GameTooltip:AddLine("Shift-click: link the item", 0.6, 0.8, 1)
        GameTooltip:Show()
    end)
    best.btn:HookScript("OnLeave", GameTooltip_Hide)
    best.btn:SetPoint("RIGHT", -6, 0)
    best:EnableMouse(true)
    best:SetScript("OnEnter", function(self) self.data = self.row; if self.row then RowTooltip(self) end end)
    best:SetScript("OnLeave", GameTooltip_Hide)

    -------------------------------------------------------------------------
    -- Sell toggles: Vendor / Disenchant / AH (same settings as the sidebar)
    -------------------------------------------------------------------------
    ahToggle = W.SellToggles(list, 28, function() return ns.db end, function()
        W.UpdateAll(widgets)
        ns.QueueRefresh("sell ways")
    end, {
        sellVendor = "Count the result's vendor price.",
        sellDE = "Count what disenchanting the result gives (dust/essences at AH prices after the 5% cut; needs an enchanter). Rows that pay most disenchanted show a purple DE before the profit.",
        sellAH = "Count the result's auction price (after the 5% cut). Of all ways that are on, the one that pays most counts. Rows sold on the AH show an orange AH before the profit.",
    })
    ahToggle:SetPoint("RIGHT", liveBtn, "LEFT", -10, 0)
    widgets[#widgets + 1] = ahToggle
    ns.PaintAHToggle = function() ahToggle:Update() end

    -------------------------------------------------------------------------
    -- Search bar: filters the rows by item name (or profession)
    -------------------------------------------------------------------------
    local sb = CreateFrame("Frame", nil, list)
    sb:SetHeight(28)
    sb:SetPoint("RIGHT", ahToggle, "LEFT", -8, 0)
    sb:SetPoint("LEFT", best, "RIGHT", 10, 0)
    W.Skin(sb, 0.6, 0.15, 0.03, 0.025, 0.02)
    local glass = sb:CreateTexture(nil, "ARTWORK")
    glass:SetSize(14, 14)
    glass:SetPoint("LEFT", 8, 0)
    glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    glass:SetVertexColor(1, 1, 1, 0.6)
    searchBox = CreateFrame("EditBox", nil, sb)
    searchBox:SetPoint("TOPLEFT", glass, "TOPRIGHT", 4, 7)
    searchBox:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", -22, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetFont(W.FontPath(), 12, "")
    searchBox:SetTextColor(1, 1, 1, 1)
    searchBox:SetMaxLetters(40)
    local hint = W.Text(sb, 12, 0.35)
    hint:SetPoint("LEFT", searchBox, "LEFT", 0, 0)
    hint:SetText("Search crafts...")
    local clear = CreateFrame("Button", nil, sb)
    clear:SetSize(18, 18)
    clear:SetPoint("RIGHT", -4, 0)
    clear.text = W.Text(clear, 13, 0.6)
    clear.text:SetPoint("CENTER")
    clear.text:SetText("x")
    clear:Hide()
    local function Apply()
        local t = (searchBox:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        hint:SetShown(searchBox:GetText() == "" and not searchBox:HasFocus())
        clear:SetShown(searchBox:GetText() ~= "")
        if t == searchText then return end
        searchText = t
        searchWords = W.SearchWords(t)
        offset = 0
        Paint()
    end
    searchBox:SetScript("OnTextChanged", Apply)
    searchBox:SetScript("OnEditFocusGained", function()
        hint:Hide()
        local r, g, b = W.Accent(); W.SetBorder(sb, r, g, b, 0.9)
    end)
    searchBox:SetScript("OnEditFocusLost", function()
        W.SetBorder(sb, 1, 1, 1, 0.15)
        hint:SetShown(searchBox:GetText() == "")
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        if self:GetText() ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    clear:SetScript("OnClick", function() searchBox:SetText(""); searchBox:ClearFocus() end)
    clear:SetScript("OnEnter", function() clear.text:SetTextColor(1, 1, 1, 1) end)
    clear:SetScript("OnLeave", function() clear.text:SetTextColor(1, 1, 1, 0.6) end)
    sb:EnableMouse(true)
    sb:SetScript("OnMouseDown", function() searchBox:SetFocus() end)

    warnBar = CreateFrame("Frame", nil, list)
    -- warnings on the status line, right of the scan age and counts
    warnBar:SetPoint("LEFT", status, "RIGHT", 16, 0)
    warnBar:SetPoint("RIGHT", list, "RIGHT", -4, 0)
    warnBar:SetHeight(22)
    warnBar:SetClipsChildren(true)
    warnBar.none = W.Text(warnBar, 11, 0.45)
    warnBar.none:SetPoint("LEFT", 4, 0)
    warnBar.none:SetText("|cff50e050OK|r  No warnings.")
    warnBar.measure = W.Text(warnBar, 11, 0)
    warnBar.measure:Hide()
    warnBar:SetScript("OnSizeChanged", function() if frame and frame:IsShown() then PaintTop() end end)

    -- Column headers (click to sort)
    headers = {}
    local x = 6
    local headY = -68
    local headBar = CreateFrame("Frame", nil, list)
    headBar:SetPoint("TOPLEFT", 0, headY)
    headBar:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    headBar:SetHeight(20)
    W.Skin(headBar, 0.25, 0, 0, 0, 0)
    for _, col in ipairs(COLUMNS) do
        local h = CreateFrame("Button", nil, headBar)
        h:SetPoint("TOPLEFT", x, 0)
        h:SetSize(col.w, 20)
        h.key, h.head, h.col = col.key, col.head, col
        h.text = W.Text(h, 10, W.DIM_A)
        h.text:SetAllPoints()
        h.text:SetJustifyH(col.align)
        h.arrow = h:CreateTexture(nil, "OVERLAY")
        h.arrow:SetSize(9, 8)
        h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        h.arrow:Hide()
        h:SetScript("OnClick", function()
            if ns.db.sortKey == col.key then
                ns.db.sortDesc = not ns.db.sortDesc
            else
                ns.db.sortKey = col.key
                ns.db.sortDesc = col.key ~= "name" and col.key ~= "prof" and col.key ~= "cast"
                    and col.key ~= "crafter"
            end
            ns.Sort()
            Paint()
        end)
        if COL_TIPS[col.key] then
            h:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(col.head, 1, 1, 1)
                GameTooltip:AddLine(COL_TIPS[col.key], 0.85, 0.85, 0.85, true)
                GameTooltip:Show()
            end)
            h:SetScript("OnLeave", GameTooltip_Hide)
        end
        headers[#headers + 1] = h
        x = x + col.w + 4
    end

    -- The sorted column, lightly tinted over the rows (no mouse)
    colTint = CreateFrame("Frame", nil, list)
    colTint:SetFrameLevel(list:GetFrameLevel() + 20)
    colTint:EnableMouse(false)
    colTint.tex = colTint:CreateTexture(nil, "OVERLAY")
    colTint.tex:SetAllPoints()
    colTint:Hide()

    -- Rows
    local body = CreateFrame("Frame", nil, list)
    body:SetPoint("TOPLEFT", 0, headY - 22)
    body:SetPoint("BOTTOMRIGHT", -12, 22)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d)
        offset = offset - d * 3
        Paint()
    end)

    local count = math.floor((WIN_H - 40 - 68 - 22 - 22 - 16) / ROW_H)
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
        -- Target Dummy rows: tinted green with a bar at the left edge
        line.dummyTint = line:CreateTexture(nil, "BACKGROUND", nil, 1)
        line.dummyTint:SetAllPoints()
        line.dummyTint:SetColorTexture(0.5, 0.83, 0.63, 0.12)
        line.dummyTint:Hide()
        line.dummyEdge = line:CreateTexture(nil, "ARTWORK")
        line.dummyEdge:SetPoint("TOPLEFT")
        line.dummyEdge:SetPoint("BOTTOMLEFT")
        line.dummyEdge:SetWidth(2)
        line.dummyEdge:SetColorTexture(0.5, 0.83, 0.63, 1)
        line.dummyEdge:Hide()

        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(16, 16)
        line.icon:SetPoint("LEFT", 22, 0)
        -- favorite star (Naowh's favorites), as on the Portfolio tab
        local star = CreateFrame("Button", nil, line)
        star:SetSize(16, ROW_H)
        star:SetPoint("LEFT", 3, 0)
        star:SetFrameLevel(line:GetFrameLevel() + 2)
        star.text = W.Text(star, 16, 1)
        star.text:SetPoint("CENTER", 0, -3)
        star:SetScript("OnClick", function() if line.data then ns.ToggleFavorite(line.data.spell) end end)
        star:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine("Favorite", 1, 1, 1)
            GameTooltip:AddLine("The same star as in Naowh's profession window (per character). Recipes > Favorites first / Favorites only.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end)
        star:SetScript("OnLeave", GameTooltip_Hide)
        line.star = star
        line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        line.known = line:CreateTexture(nil, "OVERLAY")
        line.known:SetSize(11, 11)
        line.known:SetPoint("BOTTOMRIGHT", line.icon, "BOTTOMRIGHT", 4, -3)
        line.known:SetTexture(READY_ICON)

        line.cells = {}
        local cx = 6
        for ci, col in ipairs(COLUMNS) do
            local fs = W.Text(line, 11, 1)
            if ci == 1 then
                fs:SetPoint("LEFT", line, "LEFT", cx + 38, 0)
                fs:SetWidth(col.w - 40)
                fs:SetWordWrap(false)
            else
                fs:SetPoint("LEFT", line, "LEFT", cx, 0)
                fs:SetWidth(col.w)
            end
            fs:SetJustifyH(col.align)
            line.cells[col.key] = fs
            if col.key == "source" then
                -- Clickable area over the Recipe cell: sellers popup / nearest waypoint
                local btn = CreateFrame("Button", nil, line)
                btn:SetPoint("LEFT", line, "LEFT", cx - 2, 0)
                btn:SetSize(col.w + 4, ROW_H)
                btn:SetFrameLevel(line:GetFrameLevel() + 2)
                btn:SetScript("OnClick", function(self)
                    if not self.row then return end
                    if IsShiftKeyDown() then ns.WaypointNearest(self.row) else ns.ShowSources(self.row, self) end
                end)
                btn:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(ns.SourceTooltipLine(self.row) or "Recipe", 1, 1, 1, true)
                    GameTooltip:AddLine("Click: every seller with waypoints", 0.6, 0.8, 1)
                    GameTooltip:AddLine("Shift-click: waypoint to the nearest", 0.6, 0.8, 1)
                    GameTooltip:Show()
                end)
                btn:SetScript("OnLeave", GameTooltip_Hide)
                line.srcBtn = btn
            end
            cx = cx + col.w + 4
        end
        line:SetScript("OnEnter", RowTooltip)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:SetScript("OnClick", RowClick)
        rows[i] = line
    end

    -- Slim scrollbar
    scroll = CreateFrame("Slider", nil, list)
    scroll:SetPoint("TOPRIGHT", list, "TOPRIGHT", -2, headY - 22)
    scroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -2, 22)
    scroll:SetWidth(6)
    scroll:SetOrientation("VERTICAL")
    scroll:SetValueStep(1)
    scroll:SetObeyStepOnDrag(true)
    local track = scroll:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.06)
    local thumb = scroll:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 1, 1, 0.35)
    thumb:SetSize(6, 40)
    scroll:SetThumbTexture(thumb)
    scroll:SetScript("OnValueChanged", function(self, v)
        if self.busy then return end
        offset = math.floor(v + 0.5)
        Paint()
    end)

    emptyText = W.Text(body, 13, W.DIM_A)
    emptyText:SetPoint("CENTER")
    emptyText:SetJustifyH("CENTER")
    emptyText:SetWordWrap(true)
    -- "No craft passes the filters": one click back to the default filters
    emptyText.reset = W.Button(body, "Reset filters", 130, 22, function()
        local D = ns.DEFAULTS or {}
        for _, k in ipairs({ "learnedOnly", "favoritesOnly", "skillOnly", "vendorOnly", "hideLoss", "hideUnpriced",
            "useAH", "minProfit", "minROI" }) do
            if D[k] ~= nil then ns.db[k] = D[k] end
        end
        ns.db.showAllProfs = true
        W.UpdateAll(widgets)
        ns.QueueRefresh("reset filters")
    end, "Back to the default filters, with every profession shown. Thresholds and Legacy talents stay as they are, except Min profit and Min ROI.")
    emptyText.reset:SetPoint("TOP", emptyText, "BOTTOM", 0, -12)
    emptyText.reset:Hide()

    loader = CreateFrame("Frame", nil, body)
    loader:SetSize(360, 60)
    loader:SetPoint("CENTER")
    loader.text = W.Text(loader, 14, 1)
    loader.text:SetPoint("TOP", 0, 0)
    loader.text:SetJustifyH("CENTER")
    loader.track = loader:CreateTexture(nil, "BACKGROUND")
    loader.track:SetColorTexture(1, 1, 1, 0.16)
    loader.track:SetPoint("TOPLEFT", 0, -24)
    loader.track:SetPoint("TOPRIGHT", 0, -24)
    loader.track:SetHeight(6)
    loader.fill = loader:CreateTexture(nil, "ARTWORK")
    loader.fill:SetPoint("LEFT", loader.track, "LEFT")
    loader.fill:SetHeight(6)
    loader.sub = W.Text(loader, 11, W.DIM_A)
    loader.sub:SetPoint("TOP", loader.track, "BOTTOM", 0, -8)
    loader.sub:SetJustifyH("CENTER")
    loader:Hide()

    local foot = W.Text(list, 10, W.DIM_A)
    foot:SetPoint("BOTTOMLEFT", 4, 5)
    foot:SetText("Click: menu - 15 min, bags full or an amount (Craft Queue or Shopping List, see On click), ignore, link   "
        .. "Shift-click: link   Hover a row: cost, vendor price, ROI, AH supply")
end

-- Settings sidebar of every tab: folded in by default (one setting for all
-- tabs). The arrow + gear in the title bar folds it out to the LEFT: the
-- window grows leftwards and everything else stays where it is.
local sidePainters = {}
local sideToggle
function ns.PaintSides()
    for _, f in ipairs(sidePainters) do f() end
    if sideToggle then sideToggle:Paint() end
    ns.FitWindow()
end
function ns.SideStrip(page, side, list)
    side:ClearAllPoints()
    side:SetPoint("TOPLEFT", 8, -8)
    side:SetPoint("BOTTOMLEFT", 8, 8)
    sidePainters[#sidePainters + 1] = function()
        local open = ns.db.vcSideOpen and true or false
        side:SetShown(open)
        list:ClearAllPoints()
        if open then
            list:SetPoint("TOPLEFT", side, "TOPRIGHT", 8, 0)
        else
            list:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -8)
        end
        list:SetPoint("BOTTOMRIGHT", -8, 8)
    end
    sidePainters[#sidePainters]()
end

local function BuildSideToggle(parent)
    local t = CreateFrame("Button", nil, parent)
    t:SetSize(40, 24)
    t:SetPoint("TOPLEFT", 8, -7)
    W.Skin(t, 0.35, 0.12, 0, 0, 0)
    t.arrow = W.Text(t, 13, 1)
    t.arrow:SetPoint("LEFT", 7, 0)
    t.gear = t:CreateTexture(nil, "ARTWORK")
    t.gear:SetSize(16, 16)
    t.gear:SetPoint("RIGHT", -5, 0)
    t.gear:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    function t:Paint()
        local r, g, b = W.Accent()
        -- folded in: "<" (opens to the left); open: ">" (folds back)
        self.arrow:SetText(ns.db.vcSideOpen and ">" or "<")
        self.arrow:SetTextColor(r, g, b, 1)
    end
    t:SetScript("OnClick", function() ns.db.vcSideOpen = not ns.db.vcSideOpen; ns.PaintSides() end)
    t:SetScript("OnEnter", function(self)
        local r, g, b = W.Accent(); W.SetBorder(self, r, g, b, 0.8)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine(ns.db.vcSideOpen and "Hide settings" or "Show settings", 1, 1, 1)
        GameTooltip:AddLine("Filters and options of the current tab. Opens to the left; open or closed for all tabs at once.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function(self) W.SetBorder(self, 1, 1, 1, 0.12); GameTooltip:Hide() end)
    t:Paint()
    sideToggle = t
    return t
end

local function Build()
    frame = CreateFrame("Frame", "Destroza_VendorCraftsFrame", UIParent)
    ns.frame = frame
    frame:SetSize(WIN_W, WIN_H)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    W.Skin(frame, 0.96, 0.08)
    tinsert(UISpecialFrames, frame:GetName())

    -- Title bar
    local r, g, b = W.Accent()
    local title = W.Text(frame, 14, 1)
    local toggle = BuildSideToggle(frame)
    title:SetPoint("LEFT", toggle, "RIGHT", 10, 0)
    title:SetText(("|cff%02x%02x%02xDestroza|r Crafts"):format(r * 255, g * 255, b * 255))

    -- Tabs: Profit Crafts | Skill-Up Crafts
    local tabs = {}
    local restore, ver, closeBtn
    -- tabs with a mini view: the restore button (two squares) opens it
    local MINI = {
        skill = function() if ns.SUTracker then ns.SUTracker.Toggle(true) end end,
        raid = function() if ns.Raid and ns.Raid.Mini then ns.Raid.Mini.Toggle(true) end end,
    }
    local function PaintRestore()
        if not restore then return end
        local has = MINI[ns.db.page] ~= nil
        restore:SetShown(has)
        ver:ClearAllPoints()
        ver:SetPoint("RIGHT", has and restore or closeBtn, "LEFT", -8, 0)
    end
    local function PaintTabs()
        PaintRestore()
        local ar, ag, ab = W.Accent()
        for key, t in pairs(tabs) do
            local on = ns.db.page == key
            t.text:SetTextColor(1, 1, 1, on and 1 or 0.6)
            t.under:SetColorTexture(ar, ag, ab, 1)
            t.under:SetShown(on)
        end
    end
    local function Tab(key, label, x)
        local t = CreateFrame("Button", nil, frame)
        t:SetSize(120, 30)
        t:SetPoint("TOPLEFT", x, -5)
        t.text = W.Text(t, 13, 1)
        t.text:SetPoint("CENTER")
        t.text:SetJustifyH("CENTER")
        t.text:SetText(label)
        t.under = t:CreateTexture(nil, "OVERLAY")
        t.under:SetPoint("BOTTOMLEFT", 10, 0)
        t.under:SetPoint("BOTTOMRIGHT", -10, 0)
        t.under:SetHeight(2)
        t:SetScript("OnClick", function()
            ns.db.page = key
            PaintTabs()
            ns.ShowPage()
        end)
        tabs[key] = t
    end
    Tab("vendor", "Profit Crafts", 250)
    Tab("skill", "Skill-Up Crafts", 370)
    Tab("transmute", "Transmutes", 490)
    Tab("broker", "Portfolio", 610)
    Tab("writs", "Writs", 730)
    Tab("raid", "Raid Prep", 850)
    Tab("profiles", "Profiles", 970)
    frame.PaintTabs = PaintTabs

    local close = W.WinButton(frame, "close", 24, nil, nil, function() frame:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)
    closeBtn = close
    -- restore down (two squares): this tab's mini view instead of the big window
    restore = W.WinButton(frame, "restore", 24, "Restore Down",
        "Opens this tab's mini view and closes the big window.", function()
            local open = MINI[ns.db.page]
            if open then open() end
        end)
    restore:SetPoint("RIGHT", close, "LEFT", -2, 0)

    -- Version, small and dim, left of the buttons
    ver = W.Text(frame, 10, W.DIM_A)
    ver:SetPoint("RIGHT", close, "LEFT", -8, 0)
    ver:SetJustifyH("RIGHT")
    ver:SetText("v" .. (((C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata)("Destroza_Crafts", "Version") or "?"))


    local line = frame:CreateTexture(nil, "BORDER")
    line:SetColorTexture(1, 1, 1, 0.08)
    line:SetPoint("TOPLEFT", 1, -38)
    line:SetPoint("TOPRIGHT", -1, -38)
    line:SetHeight(1)

    local vendorPage = CreateFrame("Frame", nil, frame)
    vendorPage:SetPoint("TOPLEFT", 0, -38)
    vendorPage:SetPoint("BOTTOMRIGHT", 0, 0)
    frame.vendorPage = vendorPage
    frame.skillPage = ns.BuildSkillPage(CreateFrame("Frame", nil, frame), WIN_H - 38)
    frame.skillPage:GetParent():SetPoint("TOPLEFT", 0, -38)
    frame.skillPage:GetParent():SetPoint("BOTTOMRIGHT", 0, 0)
    frame.tmPage = ns.BuildTransmutePage(CreateFrame("Frame", nil, frame), WIN_H - 38)
    frame.tmPage:GetParent():SetPoint("TOPLEFT", 0, -38)
    frame.tmPage:GetParent():SetPoint("BOTTOMRIGHT", 0, 0)
    frame.writsPage = ns.BuildWritsPage(CreateFrame("Frame", nil, frame), WIN_H - 38)
    frame.writsPage:GetParent():SetPoint("TOPLEFT", 0, -38)
    frame.writsPage:GetParent():SetPoint("BOTTOMRIGHT", 0, 0)
    frame.brokerPage = ns.BuildBrokerPage(CreateFrame("Frame", nil, frame), WIN_H - 38)
    frame.brokerPage:GetParent():SetPoint("TOPLEFT", 0, -38)
    frame.brokerPage:GetParent():SetPoint("BOTTOMRIGHT", 0, 0)
    frame.raidPage = ns.BuildRaidPage(CreateFrame("Frame", nil, frame), WIN_H - 38)
    frame.raidPage:GetParent():SetPoint("TOPLEFT", 0, -38)
    frame.raidPage:GetParent():SetPoint("BOTTOMRIGHT", 0, 0)
    -- Profiles tab: the account-wide settings profiles (recipes, Portfolio
    -- favorites and Writs data are not part of them)
    frame.profilesPage = CreateFrame("Frame", nil, frame)
    frame.profilesPage:SetPoint("TOPLEFT", 0, -38)
    frame.profilesPage:SetPoint("BOTTOMRIGHT", 0, 0)
    frame.profilesPage:Hide()
    if _G.DestrozaProfiles and DestrozaProfiles.Embed then DestrozaProfiles.Embed(frame.profilesPage, "vendorcrafts") end

    local side = CreateFrame("Frame", nil, vendorPage)
    side:SetWidth(SIDEBAR_W)
    W.Skin(side, 0.25, 0.06, 0, 0, 0)
    local area = W.ScrollArea(side)
    area.content:SetWidth(SIDEBAR_W)
    BuildSidebar(area.content, area)

    local list = CreateFrame("Frame", nil, vendorPage)
    BuildList(list)
    ns.SideStrip(vendorPage, side, list)

    frame:HookScript("OnHide", function() ns.HideSources(); WatchInputs(false) end)
    frame:SetScript("OnShow", function()
        frame.PaintTabs()
        ns.ShowPage()
        WatchInputs(true)
    end)
    frame:Hide()
end

-- Show the tab ns.db.page names.
-- With Advanced open on the Profit Crafts page the sidebar runs past the
-- window: the window grows downwards (its top stays put) until it fits, and
-- goes back to its normal height otherwise.
-- The right edge and the top stay put: the settings open to the left, Advanced
-- makes the window longer downwards.
local function Pin(apply)
    local right, top = frame:GetRight(), frame:GetTop()
    apply()
    if right and top then
        frame:ClearAllPoints()
        frame:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right, top)
    end
end

function ns.FitWindow()
    if not frame then return end
    local wantW = ns.db.vcSideOpen and WIN_W or WIN_W_FOLDED
    if math.abs(frame:GetWidth() - wantW) >= 1 then
        Pin(function() frame:SetWidth(wantW) end)
    end
    C_Timer.After(0, function()
        local want = WIN_H      -- the sidebars scroll instead of the window growing
        if math.abs(frame:GetHeight() - want) < 1 then return end
        Pin(function() frame:SetHeight(want) end)
    end)
end

function ns.ShowPage()
    if not frame then return end
    local skill = ns.db.page == "skill"
    local broker = ns.db.page == "broker"
    local tm = ns.db.page == "transmute"
    local wr = ns.db.page == "writs"
    local prof = ns.db.page == "profiles"
    local raid = ns.db.page == "raid"
    ns.HideSources()
    frame.vendorPage:SetShown(not skill and not broker and not tm and not wr and not prof and not raid)
    frame.raidPage:GetParent():SetShown(raid)
    frame.profilesPage:SetShown(prof)
    frame.writsPage:GetParent():SetShown(wr)
    frame.tmPage:GetParent():SetShown(tm)
    frame.skillPage:GetParent():SetShown(skill)
    frame.brokerPage:GetParent():SetShown(broker)
    if prof then
        -- nothing to calculate
    elseif raid then
        if ns.Raid then ns.Raid.Refresh() end
    elseif wr then
        if ns.Writs then ns.Writs.Refresh() end
    elseif tm then
        if ns.Transmutes then ns.Transmutes.Refresh() end
    elseif broker then
        if ns.Broker then ns.Broker.Refresh() end
    elseif skill then
        if ns.SU and ns.SU.Refresh then ns.SU.Refresh() end
    else
        for _, w in ipairs(widgets) do if w.Update then w:Update() end end
        ns.Refresh("window opened")
    end
    ns.FitWindow()
end

function ns.Toggle()
    if not frame then Build() end
    frame:SetShown(not frame:IsShown())
end

-- Key bindings (Settings > Key Bindings > AddOns > Destroza Crafts): one key
-- per tab. The key opens the window on that tab; pressed again while that tab
-- shows, it closes the window. Without a tab: open / close like the minimap button.
BINDING_HEADER_DESTROZACRAFTS = "Destroza Crafts"
BINDING_NAME_DESTROZACRAFTS_TOGGLE = "Open / close the window"
BINDING_NAME_DESTROZACRAFTS_VENDOR = "Profit Crafts"
BINDING_NAME_DESTROZACRAFTS_SKILL = "Skill-Up Crafts"
BINDING_NAME_DESTROZACRAFTS_TRANSMUTE = "Transmutes"
BINDING_NAME_DESTROZACRAFTS_BROKER = "Portfolio"
BINDING_NAME_DESTROZACRAFTS_WRITS = "Writs"
BINDING_NAME_DESTROZACRAFTS_RAID = "Raid Prep"
BINDING_NAME_DESTROZACRAFTS_TRACKER = "Skill-Up Mini-Tracker"
BINDING_NAME_DESTROZACRAFTS_RAIDMINI = "Raid Prep mini view"

function ns.OpenPage(key)
    if not key then return ns.Toggle() end
    if not frame then Build() end
    if frame:IsShown() and ns.db.page == key then frame:Hide() return end
    ns.db.page = key
    if frame.PaintTabs then frame.PaintTabs() end
    if frame:IsShown() then ns.ShowPage() else frame:Show() end
end

function DestrozaCrafts_Open(key) ns.OpenPage(key) end
function DestrozaCrafts_Tracker() if ns.SUTracker then ns.SUTracker.Toggle() end end
