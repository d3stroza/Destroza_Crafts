-- Destroza Crafts - the Writs tab (reputation and Merchant's Favor on one
-- page) and the Writ Route window: the steps of a plan, with a map marker set on
-- the next step whenever one is done.
local _, ns = ...
local W = ns.W

local WR = ns.Writs
local TAG = WR.TAG
local ROW_H = 24
local SIDEBAR_W = 236

local function db() return ns.db.writs end

local page, rows, status, emptyText, cardsBar, foot
local cards = {}
local widgets = {}
local offset = 0
local plans, why, crateRows
local display = {}

local function Signed(v)
    if not v then return "|cff777777-|r" end
    if v > 0 then return ns.MoneyTone(v, "gain") end
    if v < 0 then return ns.MoneyTone(-v, "cost") end
    return "|cffbbbbbb0|r"
end

local function Minutes(m) return m and ("~%d min"):format(math.floor(m + 0.5)) or "-" end

-------------------------------------------------------------------------------
-- Route: steps, the current one, the marker
-------------------------------------------------------------------------------
local route = {}
ns.WritRoute = route

local function R() return db().route end

local function Marker(step)
    if not (step and step.map and step.x) then return false end
    ns.Waypoint({ 0, step.npc or step.text, nil, step.map, step.x, step.y })
    return true
end
route.Marker = Marker

local function StepDone(step)
    if step.kind == "buy" then
        for _, b in ipairs(step.buy or {}) do
            if WR.Count(b.id) < b.n and not (b.writ and WR.InLog()[b.id]) then return false end
        end
        return true
    elseif step.kind == "handin" then
        for _, id in ipairs(step.writs or {}) do
            if not WR.Done(id) then return false end
        end
        return true
    elseif step.kind == "quest" then
        return WR.QuestState(step.quest) == "done"
    elseif step.kind == "crates" then
        for _, c in ipairs(step.crates or {}) do
            if WR.Count(c) > 0 then return false end
        end
        return true
    end
    return false
end

-- Move past finished steps; set the marker on the new current step.
function route.Advance(force)
    local r = R()
    if not r then return end
    local before = r.cur
    while r.cur <= #r.steps and (r.steps[r.cur].skipped or StepDone(r.steps[r.cur])) do
        r.steps[r.cur].done = true
        r.cur = r.cur + 1
    end
    if r.cur > #r.steps then
        if before <= #r.steps then print(TAG .. "route finished.") end
    elseif (r.cur ~= before or force) and db().autoMark then
        Marker(r.steps[r.cur])
    end
    if route.Paint then route.Paint() end
end

function route.Skip(n)
    local r = R()
    if not r then return end
    local step = r.steps[r.cur]
    if n and n < 0 then
        r.cur = math.max(1, r.cur - 1)
        r.steps[r.cur].skipped, r.steps[r.cur].done = nil, nil
        if db().autoMark then Marker(r.steps[r.cur]) end
    elseif step then
        step.skipped = true
        route.Advance()
    end
    if route.Paint then route.Paint() end
end

function route.Clear()
    db().route = nil
    if route.Paint then route.Paint() end
end

local function BuildRepRoute(plan)
    local steps = {}
    local buy = {}
    for _, c in ipairs(plan.picks) do
        if not c.own then buy[#buy + 1] = { id = c.id, n = 1, writ = true } end
        if c.buyItems and c.buyItems > 0 then
            buy[#buy + 1] = { id = c.info.item, n = math.max(1, c.info.count or 1) }
        end
    end
    for _, b in ipairs(plan.quests or {}) do
        if b.crate and (b.crateBuy or 0) > 0 then buy[#buy + 1] = { id = b.crate, n = b.q.crates } end
        if b.item and (b.itemBuy or 0) > 0 then buy[#buy + 1] = { id = b.item, n = b.q.crates * (b.need or 1) } end
    end
    if #buy > 0 then
        steps[#steps + 1] = { kind = "buy", text = ("Buy %d things at the Auction House (Naowh's Shopping List)"):format(#buy), buy = buy }
    end
    -- You're Hired! first (it unlocks Special Deliveries), then the writs
    local clerk = WR.Clerk()
    local function QuestStep(b)
        local q = b.q
        local what = q.crates and ("%d stocked %s"):format(q.crates, (WR.Name(b.crate) or "Waylaid Crates"):gsub("^Waylaid Crate: ", "Waylaid Crates: "))
            or ("%d writs fulfilled"):format(q.writs)
        steps[#steps + 1] = { kind = "quest", quest = q.key, npc = clerk.name, map = clerk.map, x = clerk.x, y = clerk.y,
            text = ("Quest \"%s\" at %s (%s): %s - |cff40ff40+%d rep|r, %s"):format(q.title, clerk.name,
                WR.ZoneName(clerk.map), what, b.rep, q.reward) }
    end
    local special
    for _, b in ipairs(plan.quests or {}) do
        if b.key == "special" then special = b else QuestStep(b) end
    end
    for _, st in ipairs(plan.stops) do
        local ids, names = {}, {}
        for _, c in ipairs(st.writs) do
            ids[#ids + 1] = c.id
            names[#names + 1] = (C_Item.GetItemNameByID(c.id) or "writ"):gsub("^Craftsman's Writ: ", "")
        end
        steps[#steps + 1] = { kind = "handin", npc = st.npc or "Customer", map = st.map, x = st.x, y = st.y,
            text = ("Hand in at %s (%s): %s"):format(st.npc or "the customer", WR.ZoneName(st.map), table.concat(names, ", ")),
            writs = ids }
    end
    if special then QuestStep(special) end
    return steps
end

function route.Start(kind, plan)
    local steps = BuildRepRoute(plan)
    db().route = { kind = kind, steps = steps, cur = 1, started = GetServerTime(), name = plan.name }
    WR.ShopRep(plan)
    if route.Show then route.Show() end
    route.Advance(true)
end

-------------------------------------------------------------------------------
-- The Writ Route window
-------------------------------------------------------------------------------
local win
local function BuildWindow()
    win = CreateFrame("Frame", "Destroza_VendorCraftsWritRoute", UIParent)
    win:SetSize(340, 200)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint(1)
        db().win = { point = point, rel = rel, x = x, y = y }
    end)
    W.Skin(win, 0.92, 0.12)
    local p = db().win
    if p and p.point then win:SetPoint(p.point, UIParent, p.rel or p.point, p.x or 0, p.y or 0)
    else win:SetPoint("RIGHT", UIParent, "RIGHT", -260, -140) end
    local r, g, b = W.Accent()
    win.title = W.Text(win, 12, 1)
    win.title:SetPoint("TOPLEFT", 10, -8)
    win.title:SetText(("|cff%02x%02x%02xWrit|r Route"):format(r * 255, g * 255, b * 255))
    local close = CreateFrame("Button", nil, win)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -4)
    close.text = W.Text(close, 14, 0.6)
    close.text:SetPoint("CENTER")
    close.text:SetText("x")
    close:SetScript("OnClick", function() route.Toggle(false) end)
    win.sub = W.Text(win, 10, 0.7)
    win.sub:SetPoint("TOPLEFT", 10, -26)
    win.sub:SetPoint("RIGHT", win, "RIGHT", -10, 0)
    win.cur = W.Text(win, 12, 1)
    win.cur:SetPoint("TOPLEFT", 10, -44)
    win.cur:SetPoint("RIGHT", win, "RIGHT", -10, 0)
    win.cur:SetJustifyH("LEFT")
    win.cur:SetWordWrap(true)
    win.next = W.Text(win, 11, 0.6)
    win.next:SetPoint("RIGHT", win, "RIGHT", -10, 0)
    win.next:SetJustifyH("LEFT")
    win.next:SetWordWrap(true)
    win.mark = W.Button(win, "Marker", 70, 22, function()
        local rr = R()
        if not (rr and rr.steps[rr.cur] and Marker(rr.steps[rr.cur])) then
            print(TAG .. "this step has no spot (accept the writ: its map pin gives the customer's spot).")
        end
    end, "Set the map marker on this step.")
    win.back = W.Button(win, "Back", 50, 22, function() route.Skip(-1) end)
    win.skip = W.Button(win, "Skip", 50, 22, function() route.Skip(1) end, "Skip this step.")
    win.clear = W.Button(win, "Clear", 56, 22, function(self)
        if not self.sure then self.sure = true; self.text:SetText("|cffff6060Sure?|r") return end
        self.sure = false; self.text:SetText("Clear")
        route.Clear()
    end, "Stop this route.")
    win.clear:HookScript("OnLeave", function(self) self.sure = false; self.text:SetText("Clear") end)
    win:Hide()
end

function route.Paint()
    if not (win and win:IsShown()) then return end
    local r = R()
    if not r then
        win.sub:SetText("")
        win.cur:SetText("|cffbbbbbbNo route. Plan in the Writs tab and press Start route.|r")
        win.next:SetText("")
    else
        local done = 0
        for _, st in ipairs(r.steps) do if st.done then done = done + 1 end end
        win.sub:SetText(("%s   step %d of %d"):format(r.name or "", math.min(r.cur, #r.steps), #r.steps))
        local step = r.steps[r.cur]
        if step then
            win.cur:SetText(step.text .. (step.map and "" or "  |cffbbbbbb(spot not known yet)|r"))
        else
            win.cur:SetText("|cff40ff40Route finished.|r")
        end
        local lines = {}
        for i = r.cur + 1, math.min(#r.steps, r.cur + 3) do lines[#lines + 1] = "- " .. r.steps[i].text end
        win.next:SetText(#lines > 0 and ("|cffbbbbbbThen:|r\n" .. table.concat(lines, "\n")) or "")
    end
    win.next:ClearAllPoints()
    win.next:SetPoint("TOPLEFT", win.cur, "BOTTOMLEFT", 0, -8)
    win.next:SetPoint("RIGHT", win, "RIGHT", -10, 0)
    local h = 44 + win.cur:GetStringHeight() + 8 + win.next:GetStringHeight() + 12
    win.mark:ClearAllPoints()
    win.mark:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -h)
    win.back:ClearAllPoints()
    win.back:SetPoint("LEFT", win.mark, "RIGHT", 6, 0)
    win.skip:ClearAllPoints()
    win.skip:SetPoint("LEFT", win.back, "RIGHT", 6, 0)
    win.clear:ClearAllPoints()
    win.clear:SetPoint("TOPRIGHT", win, "TOPRIGHT", -10, -h)
    win:SetHeight(h + 30)
end

function route.Toggle(show)
    if not win then BuildWindow() end
    if show == nil then show = not win:IsShown() end
    db().winShown = show and true or false
    win:SetShown(show)
    route.Paint()
end
function route.Show() route.Toggle(true) end

-- Hand-ins, bags and accepted writs move the route on.
WR.OnTurnIn = function() C_Timer.After(0.5, function() route.Advance() end) end
WR.OnCrate = function() C_Timer.After(0.5, function() route.Advance() end) end
local bagWait = false
WR.OnChange = function(event)
    if event == "BAG_UPDATE_DELAYED" or event == "QUEST_ACCEPTED" then
        if bagWait then return end
        bagWait = true
        C_Timer.After(1, function()
            bagWait = false
            if R() then route.Advance() end
        end)
    end
end

-------------------------------------------------------------------------------
-- Tab: plans and their writs
-------------------------------------------------------------------------------
local REP_COLS = {
    { key = "name",   head = "Writ",       w = 210, align = "LEFT" },
    { key = "prof",   head = "Prof",       w = 80,  align = "LEFT" },
    { key = "npc",    head = "Customer",   w = 140, align = "LEFT" },
    { key = "zone",   head = "Zone",       w = 120, align = "LEFT" },
    { key = "rep",    head = "Rep",        w = 50,  align = "RIGHT" },
    { key = "writ",   head = "Writ",       w = 92,  align = "RIGHT" },
    { key = "item",   head = "Item",       w = 110, align = "RIGHT" },
    { key = "pouch",  head = "Pouch",      w = 70,  align = "RIGHT" },
    { key = "net",    head = "Net",        w = 120, align = "LEFT" },
    { key = "per",    head = "Per rep",    w = 66,  align = "RIGHT" },
    { key = "state",  head = "",           w = 90,  align = "LEFT" },
}
local FAVOR_COLS = {
    { key = "name",   head = "Crate",      w = 260, align = "LEFT" },
    { key = "fill",   head = "Cheapest filling", w = 230, align = "LEFT" },
    { key = "buy",    head = "Crate from", w = 120, align = "LEFT" },
    { key = "favor",  head = "Favor",      w = 60,  align = "RIGHT" },
    { key = "cost",   head = "Cost",       w = 100, align = "RIGHT" },
    { key = "silver", head = "Back",       w = 80,  align = "RIGHT" },
    { key = "net",    head = "Net",        w = 130, align = "LEFT" },
    { key = "per",    head = "Per Favor",  w = 90,  align = "RIGHT" },
}
local COL_TIPS = {
    rep = "Reputation the writ pays (with your Diplomat ranks). Grey ~: guessed from its tier until you hand one in.",
    writ = "\"yours\": in your bags or quest log. A price: it has to be bought on the AH.",
    item = "What the requested item costs: bags (free), AH/merchant, or crafted by this character if cheaper (option).",
    pouch = "The coin pouch it pays - learned from your hand-ins, else an average.",
    per = "Net cost per reputation (cost minus the pouch when counted).",
    favor = "Merchant's Favor. Grey ~: from the tier and quality until you hand such a crate in.",
    silver = "The silver the hand-in pays back.",
    per2 = "Net cost per Favor: crate and filling minus the silver back, divided by the Favor.",
    buy = "Where the crate comes from: your bags (option), else the AH with how many are listed.",
    net = "What it costs you in the end: back (coin pouch or crate silver, when counted) minus the cost.",
}

local function Cols() return db().goal == "favor" and FAVOR_COLS or REP_COLS end

local function SelectedPlan()
    if db().goal == "favor" then return nil end
    return plans and plans[math.min(db().pick or 1, #plans)]
end

local function PaintCards()
    for _, c in ipairs(cards) do c:Hide() end
    if db().goal == "favor" then
        local best = crateRows and crateRows[1]
        local c = cards[1]
        if best and best.per then
            c.title:SetText("Cheapest per Favor")
            c.line1:SetText(ns.Money(math.max(0, best.per)))
            c.line2:SetText(("%s   |cffffffff%s|r Favor each"):format(WR.Name(best.crate):gsub("^Waylaid Crate: ", ""), best.favor))
            c.Tint(-best.per)
            c.selected = true
            c:Show()
        end
    else
        for i, p in ipairs(plans or {}) do
            local c = cards[i]
            c.title:SetText(p.name)
            c.line1:SetText(Signed(p.net))
            c.line2:SetText(("|cffffffff%d|r rep   %s   %d writs, %d stops   cost %s"):format(p.rep, Minutes(p.minutes),
                p.writs, #p.stops, ns.MoneyTone(p.cost, "cost")))
            c.Tint(p.net)
            c.selected = (db().pick or 1) == i
            c:Show()
        end
    end
    for _, c in ipairs(cards) do
        local r, g, b = W.Accent()
        if c.selected then W.SetBorder(c, r, g, b, 0.9) else W.SetBorder(c, 1, 1, 1, 0.1) end
    end
end

local function Paint()
    if not page or not page:IsShown() then return end
    local cols = Cols()
    for i, h in ipairs(page.heads) do
        local col = cols[i]
        h:SetShown(col and true or false)
        if col then
            h:ClearAllPoints()
            h:SetPoint("LEFT", page.headBar, "LEFT", col.x, 0)
            h:SetWidth(col.w)
            h.text:SetText(col.head)
            h.text:SetJustifyH(col.align)
            h.key = (db().goal == "favor" and col.key == "per") and "per2" or col.key
        end
    end
    wipe(display)
    local plan = SelectedPlan()
    if db().goal == "favor" then
        for _, row in ipairs(crateRows or {}) do display[#display + 1] = row end
    else
        for _, st in ipairs(plan and plan.stops or {}) do
            for _, c in ipairs(st.writs) do display[#display + 1] = c end
        end
    end
    local maxOff = math.max(0, #display - #rows)
    offset = math.max(0, math.min(offset, maxOff))
    for i, line in ipairs(rows) do
        local d = display[i + offset]
        line.data = d
        for _, fs in pairs(line.cells) do fs:SetText(""); fs:Hide() end
        line.card:Hide()
        if not d then line:Hide() else
            line:Show()
            local cc = {}
            for _, col in ipairs(cols) do
                if col.key == "net" then
                    line.card:ClearAllPoints()
                    line.card:SetPoint("LEFT", line, "LEFT", col.x, 0)
                    line.card:SetWidth(col.w)
                end
            end
            local function Net(v)
                line.card.value:SetText(Signed(v))
                if v and v > 0 then
                    line.card.tint:SetColorTexture(0.3, 1, 0.3, 0.14); W.SetBorder(line.card, 0.4, 1, 0.4, 0.45)
                elseif v and v < 0 then
                    line.card.tint:SetColorTexture(1, 0.25, 0.25, 0.14); W.SetBorder(line.card, 1, 0.4, 0.4, 0.45)
                else
                    line.card.tint:SetColorTexture(0, 0, 0, 0); W.SetBorder(line.card, 1, 1, 1, 0.1)
                end
                line.card:Show()
            end
            for _, col in ipairs(cols) do
                local fs = line.cells[col.key]
                if fs then
                    fs:ClearAllPoints()
                    local pad = col.key == "name" and 24 or 0
                    fs:SetPoint("LEFT", line, "LEFT", col.x + pad, 0)
                    fs:SetWidth(col.w - pad)
                    fs:SetJustifyH(col.align)
                    fs:Show()
                    cc[col.key] = fs
                end
            end
            if db().goal == "favor" then
                line.icon:SetTexture(C_Item.GetItemIconByID(d.crate) or 134400)
                cc.name:SetText(WR.Name(d.crate))
                cc.fill:SetText(d.item and (("%dx %s"):format(d.need, WR.Name(d.item))
                    .. (d.fill and d.fill.buy == 0 and " |cff40ff40(bags)|r" or "")) or "?")
                cc.buy:SetText(d.inBags and "|cff40ff40bags|r" or d.listed and d.listed > 0 and ("AH, %d listed"):format(d.listed)
                    or d.cost and "AH / vendor" or "|cff777777no AH price|r")
                cc.favor:SetText((d.guess and "|cffbbbbbb~|r" or "") .. d.favor)
                cc.silver:SetText(ns.Money(d.silver))
                if d.cost then
                    cc.cost:SetText(ns.MoneyTone(d.cost, "cost"))
                    cc.per:SetText(ns.Money(math.max(0, d.per)))
                    Net(d.silver - d.cost)
                else
                    cc.cost:SetText("|cff777777-|r")
                    cc.per:SetText("|cff777777-|r")
                end
            else
                local info = d.info
                line.icon:SetTexture(C_Item.GetItemIconByID(d.id) or 134400)
                cc.name:SetText((WR.Name(d.id):gsub("^Craftsman's Writ: ", "")))
                local profs = {}
                for _, pid in ipairs(info.profs) do
                    local p = ns.PROF_BY_ID[pid]
                    profs[#profs + 1] = p and p.name or tostring(pid)
                end
                cc.prof:SetText(table.concat(profs, "/"))
                cc.npc:SetText(info.npc or "|cff777777unknown|r")
                cc.zone:SetText(info.map and WR.ZoneName(info.map) or "|cff777777-|r")
                cc.rep:SetText((d.repGuess and "|cffbbbbbb~|r" or "") .. d.rep)
                cc.writ:SetText(d.own and "|cff40ff40yours|r" or ns.MoneyTone(d.writCost, "cost"))
                local need = math.max(1, info.count or 1)
                local itemName = info.item and WR.Name(info.item) or "?"
                if d.itemCost == 0 then cc.item:SetText("|cff40ff40bags|r")
                else cc.item:SetText(ns.MoneyTone(d.itemCost, "cost") .. (d.how == "craft" and " |cffbbbbbbC|r" or "")) end
                cc.pouch:SetText(ns.Money(d.pouch))
                cc.per:SetText(ns.Money(math.max(0, d.net / d.rep)))
                Net(-d.net)
                local state = WR.Done(d.id) and "|cff40ff40done|r"
                    or d.logged and "|cffffd200accepted|r" or d.own and "|cffbbbbbbin bags|r" or ""
                cc.state:SetText(state)
                line.itemText = ("%dx %s"):format(need, itemName)
            end
        end
    end
    PaintCards()
    -- status line
    local parts = {}
    local warn = ns.ScanWarning()
    if warn then parts[#parts + 1] = "|cffff5050" .. warn .. "|r" end
    if db().goal == "favor" then
        local f = WR.Favor()
        parts[#parts + 1] = ("Merchant's Favor: |cffffffff%s|r"):format(f or "?")
    else
        local st = WR.Standing()
        if st then parts[#parts + 1] = ("%s: |cffffffff%s|r %d / %d"):format(st.name, st.label or "?", st.value - st.low, st.high - st.low) end
        if st and st.maybeHidden then
            parts[#parts + 1] = "|cffff8040no reputation found, counted from 0 - already have some? Open the collapsed headers in your reputation list|r"
        end
        if why then
            local w = {}
            if why.done > 0 then w[#w + 1] = why.done .. " done" end
            if (why.level or 0) > 0 then w[#w + 1] = why.level .. " need a higher level (Expert 20, Artisan 35)" end
            if why.noPrice > 0 then w[#w + 1] = why.noPrice .. " not on the AH" end
            if why.noCustomer > 0 then w[#w + 1] = why.noCustomer .. " with unknown customer spot" end
            if #w > 0 then parts[#parts + 1] = "|cffbbbbbb" .. table.concat(w, ", ") .. "|r" end
            local p = SelectedPlan()
            for _, b in ipairs(p and p.quests or {}) do
                parts[#parts + 1] = ("|cff40ff40+%d|r %s"):format(b.rep, b.q.title)
            end
            local target = WR.TargetRep()
            if p and target > 0 and p.rep < target then
                parts[#parts + 1] = ("|cffff8040only %d of %d rep reachable with the writs left|r"):format(p.rep, target)
            end
        end
    end
    status:SetText(table.concat(parts, "    "))
    emptyText:SetShown(#display == 0)
    for _, w in ipairs(widgets) do if w.Update then w:Update() end end
    if foot then
        local rep = db().goal ~= "favor"
        foot.start:SetShown(rep); foot.shop:SetShown(rep)
        foot.start:SetEnabled(SelectedPlan() ~= nil and #display > 0)
        foot.hint:ClearAllPoints()
        if rep then
            foot.hint:SetPoint("LEFT", foot.shop, "RIGHT", 12, 0)
            foot.hint:SetText("Click a writ: marker on its customer   Shift-click: link")
        else
            foot.hint:SetPoint("BOTTOMLEFT", foot.start, "BOTTOMLEFT", 0, 9)
            foot.hint:SetText("Click a crate: Shopping List options   Shift-click: link")
        end
    end
end

function WR.Plan()
    if not ns.NaowhReady() then
        emptyText:SetText("Naowh Forever is not loaded.")
        Paint()
        return
    end
    ns.ReadSkills()
    local target = WR.TargetRep()
    if db().goal == "favor" then
        local rows, err = WR.CrateOverview()
        crateRows = rows
        emptyText:SetText(err or "No Waylaid Crates known yet.")
    else
        plans, why = WR.PlanRep(target)
        emptyText:SetText(target > 0 and "No writs left you could hand in - scan the AH with Naowh."
            or "No writs in your bags.\nType a rep target and press Plan to buy some.")
    end
    offset = 0
    Paint()
end

function WR.Refresh() if page and page:IsShown() then Paint() end end
function WR.IsShown() return page and page:IsShown() and true or false end

local function RowTooltip(line)
    local d = line.data
    if not d then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if db().goal == "favor" then
        GameTooltip:SetItemByID(d.crate)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Fillings", 1, 0.82, 0)
        for _, f in ipairs(d.fills) do
            local name = ("%dx %s"):format(f.need, C_Item.GetItemNameByID(f.item) or "?")
            local cost = f.buy == 0 and "|cff40ff40bags|r" or f.cost and ns.Money(f.cost) or "|cff777777no price|r"
            local c = f == d.fill and 1 or 0.75
            GameTooltip:AddDoubleLine(name, cost, c, c, c, 1, 1, 1)
        end
        GameTooltip:AddLine("Click: put it on Naowh's Shopping List - one, or enough for your Favor", 0.6, 0.8, 1)
        if d.guess then GameTooltip:AddLine("Favor from the crate's tier and quality - learned when you hand one in.", 0.8, 0.8, 0.8, true) end
    else
        GameTooltip:SetItemByID(d.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Asks for: " .. (line.itemText or "?"), 1, 1, 1)
        if d.how == "craft" then GameTooltip:AddLine("Crafting it is cheaper than buying it.", 0.8, 0.8, 0.8) end
        local info = d.info
        if info.map then
            local src = { naowh = "Naowh", questie = "QuestieDB", learned = "your hand-in" }
            GameTooltip:AddLine(("%s, %s %.1f, %.1f  |cff888888(%s)|r"):format(info.npc or "?", WR.ZoneName(info.map),
                info.x or 0, info.y or 0, src[info.source] or "?"), 0.8, 0.8, 0.8)
        else
            GameTooltip:AddLine("Customer's spot unknown: accept the writ, its map pin is saved.", 1, 0.5, 0.25, true)
        end
        GameTooltip:AddLine("Click: map marker on the customer", 0.6, 0.8, 1)
    end
    GameTooltip:Show()
end

local function BuildSidebar(side)
    local y = -4
    local host = side   -- the parent new widgets go into (rep-only ones: repBox)
    local function Place(w, h)
        w:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
        w:SetPoint("RIGHT", side, "RIGHT", -10, 0)
        y = y - h
        widgets[#widgets + 1] = w
    end
    local function Head(text)
        y = y - 6
        local s = W.Section(host, text)
        s:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
        y = y - 16
    end
    local function Check(label, key, tip)
        Place(W.Check(host, label, function() return db()[key] end, function(v) db()[key] = v end, tip), W.CHECK_ROW)
    end

    Head("Goal")
    y = y - 2
    Place(W.Segment(side, {
        { text = "Reputation", get = function() return db().goal ~= "favor" end,
          set = function() db().goal = "rep"; WR.Plan() end, tip = "Plan for reputation: turn in Writs." },
        { text = "Merchant's Favor", get = function() return db().goal == "favor" end,
          set = function() db().goal = "favor"; WR.Plan() end, tip = "Every Waylaid Crate by what its Merchant's Favor costs." },
    }, 22), 26)

    -- Merchant's Favor: only the crate overview, so only the bags option
    local afterGoal = y
    local favBox = CreateFrame("Frame", nil, side)
    favBox:SetAllPoints()
    host = favBox
    Head("Options")
    Check("Use what's in my bags", "useBags", "Crates and fillings you already have count as free.")
    local favHelp = W.Text(favBox, 10, 0.65)
    favHelp:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y - 6)
    favHelp:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    favHelp:SetJustifyH("LEFT")
    favHelp:SetWordWrap(true)
    favHelp:SetText("Prices from Naowh's last AH scan. The Favor a crate pays is learned when you hand one in (grey ~ until then).")

    -- Reputation: everything else
    y = afterGoal
    local repBox = CreateFrame("Frame", nil, side)
    repBox:SetAllPoints()
    host = repBox
    local boxes = CreateFrame("Frame", nil, side)
    boxes.Update = function()
        local fav = db().goal == "favor"
        favBox:SetShown(fav); repBox:SetShown(not fav)
    end
    widgets[#widgets + 1] = boxes

    Head("Target")
    local box = CreateFrame("EditBox", nil, host)
    box:SetSize(110, 22)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetFont(W.FontPath(), 12, "")
    box:SetTextInsets(6, 6, 0, 0)
    W.Skin(box, 0.6, 0.2, 0, 0, 0)
    box:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local standBtn
    local function StandingName(r) return _G["FACTION_STANDING_LABEL" .. r] or ("Standing " .. r) end
    local function StandText()
        local t = db().targetStanding
        if t then
            local n = WR.RepTo(t)
            return "Up to: |cffffffff" .. StandingName(t) .. "|r" .. (n and (" |cff888888(" .. (BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)) .. ")|r") or "") .. "  |cff888888v|r"
        end
        return "Up to a standing  |cff888888v|r"
    end
    box:SetScript("OnTextChanged", function(self, user)
        if user then
            -- typing a number replaces a picked standing
            db().target = tonumber(self:GetText())
            db().targetStanding = nil
            if standBtn then standBtn.text:SetText(StandText()) end
        end
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus(); WR.Plan() end)
    box.Update = function(self)
        if self:HasFocus() then return end
        local s = db()
        if s.targetStanding then
            local n = WR.RepTo(s.targetStanding)
            self:SetText(n and tostring(n) or "")
        else
            self:SetText(s.target and tostring(s.target) or "")
        end
    end
    widgets[#widgets + 1] = box
    y = y - 28
    standBtn = W.Button(host, "Up to a standing", SIDEBAR_W - 20, 22, function()
        local st = WR.Standing()
        if not (st and st.standing) then return end
        local items = {}
        for r = st.standing + 1, 8 do
            local n = WR.RepTo(r, st) or 0
            items[#items + 1] = { text = (db().targetStanding == r and "|cff50e050>|r " or "   ") .. StandingName(r)
                .. "  |cff888888(" .. (BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)) .. " rep)|r",
                func = function()
                    db().targetStanding = r
                    db().target = n
                    box:SetText(tostring(n))
                    standBtn.text:SetText(StandText())
                    WR.Plan()
                end }
        end
        if #items == 0 then items[1] = { text = "|cff888888Exalted already|r", disabled = true, func = function() end } end
        items[#items + 1] = { text = "   Own number (type it above)", func = function()
            db().targetStanding = nil; standBtn.text:SetText(StandText()); box:SetFocus() end }
        W.OpenMenu(st.name .. ": " .. (st.label or "?"), items)
    end, "Plan up to a reputation standing. The reputation still missing is worked out from your current standing "
        .. "each time you plan. Or type your own number into the field above. Empty target: just the writs you have.")
    standBtn:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    standBtn.text:SetText(StandText())
    standBtn.Update = function(self) self.text:SetText(StandText()) end
    widgets[#widgets + 1] = standBtn
    y = y - 28
    local plan = W.Button(host, "Plan", SIDEBAR_W - 20, 22, function() box:ClearFocus(); WR.Plan() end,
        "Work out the plans with the prices of Naowh's last AH scan.")
    plan:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    y = y - 28

    Head("Options")
    Check("Use what's in my bags", "useBags", "Writs and requested items you already have count as free.")
    Check("Craft requested items myself", "craftOwn", "Count a requested item at its reagent cost when this character knows the recipe and that is cheaper.")
    Check("Count coin pouches as income", "countPouch", "Writs pay a coin pouch: the plans count it against the cost.")
    Check("Set the marker automatically", "autoMark", "When a step is done, the map marker moves to the next one.")
    Check("Count flight costs", "countFlights", "Add what flying to each customer costs to the plans (estimate below).")
    y = y - 2
    Place(W.Slider(host, "Flight cost per stop", 0, 300, 10, function() return db().flightCost / 100 end,
        function(v) db().flightCost = v * 100 end, function(v)
            local eff = v * (WR.FrequentFlier() and 0.5 or 1)
            return WR.FrequentFlier() and ("%ds  |cff50e050-> %ds|r"):format(v, eff) or (v .. "s")
        end, "Your guess for the flights to one customer and back on the way. Frequent Flier halves it. Type the value in silver."), 34)
    Place(W.Slider(host, "Minutes per stop", 2, 15, 1, function() return db().stopMinutes end,
        function(v) db().stopMinutes = v end, function(v) return v .. " min" end,
        "A rough guess for flying to a customer and handing in - the route times use it."), 34)
    Place(W.Slider(host, "Optimized: a stop is worth", 0, 200, 5, function() return db().stopValue / 100 end,
        function(v) db().stopValue = v * 100 end, function(v) return v .. "s" end,
        "Optimized pays this much more gold to save a trip to one customer."), 34)

    Head("Legacy talents")
    local function SpellIcon(id, fallback)
        return C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) or fallback
    end
    Place(ns.Legacy.Button(host, SIDEBAR_W - 20), 30)
    Place(ns.Legacy.Bind(W.Slider(host, "Diplomat", 0, 5, 1, function() return ns.Legacy.Get("diplomat") end,
        function(v) ns.Legacy.Set("diplomat", v) end, function(v) return ("Rank %d/5  (+%d%%)"):format(v, v * 2) end,
        "Legacy talent: +2% reputation per rank - raises the rep of every writ.",
        SpellIcon(1225485, "Interface\\Icons\\INV_Misc_Note_02"), W.EditRank(1)), "diplomat"), 34)
    Place(ns.Legacy.Bind(W.Slider(host, "Frequent Flier", 0, 1, 1, function() return ns.Legacy.Get("frequentFlier") end,
        function(v) ns.Legacy.Set("frequentFlier", v) end, function(v) return ("Rank %d/1"):format(v) end,
        "Legacy talent: flights 20% faster and 50% cheaper. Shortens the route times and halves the flight costs.",
        SpellIcon(1225490, "Interface\\Icons\\Ability_Mount_Wyvern_01"), W.EditRank(1)), "frequentFlier"), 34)

    Head("Route")
    local rb = W.Button(host, "Route window", SIDEBAR_W - 20, 22, function() route.Toggle() end,
        "The steps of the running route (also Alt + left-click on the minimap button).")
    rb:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    y = y - 28
    local help = W.Text(host, 10, 0.65)
    help:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    help:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    help:SetJustifyH("LEFT")
    help:SetWordWrap(true)
    help:SetText("Customers and spots come from Naowh's quest data, then QuestieDB, and your own hand-ins win. Each writ can be handed in once.")
end

local function Card(parent, i, x, w)
    local c = CreateFrame("Button", nil, parent)
    c:SetPoint("TOPLEFT", x, 0)
    c:SetSize(w, 58)
    W.Skin(c, 0.35, 0.1, 0, 0, 0)
    c.title = W.Text(c, 12, 1)
    c.title:SetPoint("TOPLEFT", 10, -7)
    c.title:SetPoint("TOPLEFT", 10, -6)
    c.line1 = W.Text(c, 17, 1)
    c.line1:SetPoint("TOPRIGHT", -10, -6)
    c.line1:SetJustifyH("RIGHT")
    c.line2 = W.Text(c, 10, 0.75)
    c.line2:SetPoint("BOTTOMLEFT", 10, 8)
    c.line2:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.line2:SetWordWrap(false)
    c.tint = c:CreateTexture(nil, "BACKGROUND", nil, 1)
    c.tint:SetAllPoints()
    function c.Tint(v)
        if v and v > 0 then c.tint:SetColorTexture(0.3, 1, 0.3, 0.10)
        elseif v and v < 0 then c.tint:SetColorTexture(1, 0.25, 0.25, 0.10)
        else c.tint:SetColorTexture(0, 0, 0, 0) end
    end
    c:SetScript("OnClick", function()
        if db().goal ~= "favor" then db().pick = i; offset = 0; Paint() end
    end)
    c:SetScript("OnEnter", function(self)
        local p = plans and plans[i]
        if db().goal == "favor" or not p then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(p.name, 1, 1, 1)
        local tips = {
            Cheapest = "The least gold that reaches the target.",
            Optimized = "Pays a little more where it saves a trip (see \"a stop is worth\").",
            Fastest = "The fewest customers to visit, this continent first.",
        }
        if tips[p.name] then GameTooltip:AddLine(tips[p.name], 0.85, 0.85, 0.85, true) end
        GameTooltip:AddDoubleLine("Cost", ns.Money(p.cost), 1, 1, 1, 1, 1, 1)
        if p.flights and p.flights > 0 then
            GameTooltip:AddDoubleLine("of it flights" .. (WR.FrequentFlier() and " (Frequent Flier)" or ""), ns.Money(p.flights), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
        end
        GameTooltip:AddDoubleLine("Coin pouches", ns.Money(p.pouch), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Reputation", p.rep, 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Time (rough)", Minutes(p.minutes), 1, 1, 1, 1, 1, 1)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", GameTooltip_Hide)
    cards[i] = c
end

-------------------------------------------------------------------------------
-- Crate popup (Merchant's Favor): one crate, or as many as a Favor total needs
-------------------------------------------------------------------------------
local cratePop
local function Shop(t)
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    if not (shop and shop.AddItem) then print(TAG .. "Naowh's Shopping List is not available.") return end
    local n = 0
    if t.crateBuy > 0 then shop.AddItem(t.crate, t.crateBuy); n = n + 1 end
    if t.item and t.itemBuy > 0 then shop.AddItem(t.item, t.itemBuy); n = n + 1 end
    print(TAG .. (n > 0 and ("%d lines added to Naowh's Shopping List."):format(n) or "nothing to buy - you have it all."))
end

local function OpenCrate(row)
    if W.JustClosed() then return end
    local f = cratePop
    if not f then
        f = CreateFrame("Frame", "DestrozaCraftsCratePop", UIParent)
        f:SetFrameStrata("TOOLTIP")
        f:SetSize(260, 150)
        W.Skin(f, 0.97, 0.15)
        f:EnableMouse(true)
        f:Hide()
        W.CloseOnOutsideClick(f)
        tinsert(UISpecialFrames, "DestrozaCraftsCratePop")
        f.title = W.Text(f, 11, 1)
        f.title:SetPoint("TOPLEFT", 10, -8)
        f.title:SetPoint("RIGHT", f, "RIGHT", -10, 0)
        f.title:SetWordWrap(false)
        f.one = W.Button(f, "One crate on the Shopping List", 240, 22, function()
            Shop(WR.CratesFor(f.row, (WR.Favor() or 0) + f.row.favor))
            f:Hide()
        end, "The crate and its cheapest filling (what is not in your bags, with that option on).")
        f.one:SetPoint("TOPLEFT", 10, -28)
        local label = W.Text(f, 11, 0.85)
        label:SetPoint("TOPLEFT", 10, -62)
        label:SetText("Favor I want in total")
        f.box = CreateFrame("EditBox", nil, f)
        f.box:SetSize(70, 22)
        f.box:SetAutoFocus(false)
        f.box:SetNumeric(true)
        f.box:SetFont(W.FontPath(), 12, "")
        f.box:SetTextInsets(6, 6, 0, 0)
        W.Skin(f.box, 0.6, 0.2, 0, 0, 0)
        f.box:SetPoint("TOPRIGHT", -10, -57)
        f.info = W.Text(f, 10, 0.75)
        f.info:SetPoint("TOPLEFT", 10, -84)
        f.info:SetPoint("RIGHT", f, "RIGHT", -10, 0)
        f.info:SetJustifyH("LEFT")
        f.add = W.Button(f, "Add", 240, 22, function()
            local want = tonumber(f.box:GetText())
            if not want then return end
            db().favorWant = want
            Shop(WR.CratesFor(f.row, want))
            f:Hide()
        end)
        f.add:SetPoint("BOTTOMLEFT", 10, 10)
        function f.Update()
            local want = tonumber(f.box:GetText())
            local have = WR.Favor()
            local lines = { have and ("You have |cffffffff%d|r Favor."):format(have)
                or "|cffff8040Your Favor is unknown: counted from 0.|r" }
            if want then
                local t = WR.CratesFor(f.row, want)
                lines[#lines + 1] = ("%d crates (%d to buy, %d fillings to buy)  cost %s"):format(t.n, t.crateBuy, t.itemBuy,
                    t.cost and ns.Money(t.cost) or "?")
                if f.row.listed and t.crateBuy > f.row.listed then
                    lines[#lines + 1] = ("|cffff8040Only %d listed on the AH.|r"):format(f.row.listed)
                end
                f.add.text:SetText(t.n > 0 and ("Add %d crates"):format(t.n) or "You have enough")
                f.add:SetEnabled(t.n > 0)
            else
                f.add.text:SetText("Type a Favor total")
                f.add:SetEnabled(false)
            end
            f.add:SetAlpha(f.add:IsEnabled() and 1 or 0.45)
            f.info:SetText(table.concat(lines, "\n"))
        end
        f.box:SetScript("OnTextChanged", function() f.Update() end)
        f.box:SetScript("OnEnterPressed", function() f.add:Click() end)
        f.box:SetScript("OnEscapePressed", function() f:Hide() end)
        cratePop = f
    end
    f.row = row
    f.title:SetText(WR.Name(row.crate))
    f.box:SetText(db().favorWant and tostring(db().favorWant) or "")
    f.Update()
    W.AtCursor(f)
    f:Show()
    f.box:SetFocus()
end

local function BuildList(list)
    status = W.Text(list, 11, 1)
    status:SetPoint("TOPLEFT", 4, -6)
    status:SetPoint("RIGHT", list, "RIGHT", -10, 0)

    cardsBar = CreateFrame("Frame", nil, list)
    cardsBar:SetPoint("TOPLEFT", 0, -26)
    cardsBar:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    cardsBar:SetHeight(58)
    for i = 1, 3 do Card(cardsBar, i, (i - 1) * 300, 294) end

    local headBar = CreateFrame("Frame", nil, list)
    headBar:SetPoint("TOPLEFT", 0, -92)
    headBar:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    headBar:SetHeight(20)
    W.Skin(headBar, 0.25, 0, 0, 0, 0)
    page.headBar = headBar
    local keys = {}
    for _, cols in ipairs({ REP_COLS, FAVOR_COLS }) do
        local x = 6
        for _, col in ipairs(cols) do col.x = x; x = x + col.w + 6; keys[col.key] = true end
    end
    page.heads = {}
    for i = 1, math.max(#REP_COLS, #FAVOR_COLS) do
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
    body:SetPoint("TOPLEFT", 0, -114)
    body:SetPoint("BOTTOMRIGHT", 0, 40)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d) offset = offset - d * 3; Paint() end)
    local count = math.floor((list.fixedHeight - 114 - 42) / ROW_H)
    rows = {}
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
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(18, 18)
        line.icon:SetPoint("LEFT", line, "LEFT", 6, 0)
        line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        line.cells = {}
        for key in pairs(keys) do
            if key ~= "net" then
                local fs = W.Text(line, 11, 1)
                fs:SetWordWrap(false)
                line.cells[key] = fs
            end
        end
        local card = CreateFrame("Frame", nil, line)
        card:SetHeight(ROW_H - 4)
        W.Skin(card, 0, 0.1)
        card.tint = card:CreateTexture(nil, "BACKGROUND")
        card.tint:SetAllPoints()
        card.value = W.Text(card, 12, 1)
        card.value:SetPoint("LEFT", 8, 0)
        line.card = card
        line:SetScript("OnEnter", RowTooltip)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:SetScript("OnClick", function(self)
            local d = self.data
            if not d then return end
            local id = db().goal == "favor" and d.crate or d.id
            if IsShiftKeyDown() then
                local _, link = C_Item.GetItemInfo(id)
                if link then ChatEdit_InsertLink(link) end
                return
            end
            if db().goal == "favor" then
                OpenCrate(d)
            elseif d.info then
                if not Marker({ npc = d.info.npc, map = d.info.map, x = d.info.x, y = d.info.y, text = d.info.npc }) then
                    print(TAG .. "the customer's spot isn't known yet - accept the writ, its map pin is saved.")
                end
            end
        end)
        rows[i] = line
    end
    emptyText = W.Text(body, 13, W.DIM_A)
    emptyText:SetPoint("CENTER")
    emptyText:SetJustifyH("CENTER")
    emptyText:SetText("Pick a goal, type a target and press Plan.")

    foot = {}
    foot.start = W.PrimaryButton(list, "Start route", 150, 30, function()
        local p = SelectedPlan()
        if not p then return end
        route.Start("rep", p)
    end, "Puts what the plan needs to buy on Naowh's Shopping List and opens the Writ Route window with a marker on the first step.")
    foot.start:SetPoint("BOTTOMLEFT", list, "BOTTOMLEFT", 0, 6)
    foot.shop = W.Button(list, "Only shopping list", 140, 30, function()
        local p = SelectedPlan()
        if p then WR.ShopRep(p) end
    end)
    foot.shop:SetPoint("LEFT", foot.start, "RIGHT", 6, 0)
    foot.hint = W.Text(list, 10, W.DIM_A)
end

function ns.BuildWritsPage(parent, height)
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
        -- names that were still loading when the list was built: build it again
        if (not plans and not crateRows) or WR.needReplan
            or (db().goal == "favor" and crateRows and #crateRows == 0) then WR.Plan() else Paint() end
    end)
    return page
end

-- Restore the route window after a login.
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    C_Timer.After(4, function()
        if ns.db and db().winShown then route.Toggle(true) end
    end)
end)
