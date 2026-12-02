-- Destroza Crafts - Materials drawer for the Skill-Up tab:
-- everything the route needs, minus what you have, the recipes to buy, and a
-- button that puts it all on Naowh's Shopping List (in route order, as far as
-- your bags allow).
local _, ns = ...
local W = ns.W

local M = {}
ns.SUMaterials = M

local WIDTH = 360
local ROW_H = 20
local drawer, rows, title, totalText, info
local entries = {}
local offset = 0

local function db() return ns.db.su end

local function StackSize(itemID)
    local stack = select(8, C_Item.GetItemInfo(itemID))
    return (stack and stack > 0) and stack or 1
end

local function Have(itemID)
    if not db().subtractOwned then return 0 end
    return C_Item.GetItemCount(itemID, true) or 0
end

-- Raw materials of one part (made-yourself reagents broken down).
local function AddPart(into, order, p, qty)
    if p.from == "craft" and p.sub then
        local crafts = math.ceil(qty / p.sub.made)
        for _, sp in ipairs(p.sub.parts) do AddPart(into, order, sp, sp.need * crafts) end
        return
    end
    local m = into[p.id]
    if not m then
        m = { id = p.id, need = 0, each = p.each, from = p.from }
        into[p.id] = m
        order[#order + 1] = m
    end
    m.need = m.need + qty
end

local function StepMaterials(step, into, order)
    for _, p in ipairs(step.c.parts) do AddPart(into, order, p, p.need * step.count) end
end

-- All materials and recipes of the current route.
function M.Collect()
    local route = ns.SU.route
    local mats, order, recipes, seen = {}, {}, {}, {}
    if not route then return order, recipes end
    for _, s in ipairs(route.steps) do
        if s.c then
            StepMaterials(s, mats, order)
            if not s.c.known and not seen[s.c] and (s.c.rawLearn or 0) > 0 then
                seen[s.c] = true
                recipes[#recipes + 1] = s.c
            end
        end
    end
    -- tools the route needs in your bags (Blacksmith Hammer, Arclight Spanner ...)
    for _, t in ipairs(route.tools or {}) do AddPart(mats, order, t, 1) end
    for _, m in ipairs(order) do
        m.have = math.min(Have(m.id), m.need)
        m.buy = m.need - m.have
    end
    table.sort(order, function(a, b)
        local ca, cb = (a.each or 0) * a.buy, (b.each or 0) * b.buy
        if ca ~= cb then return ca > cb end
        return a.id < b.id
    end)
    return order, recipes
end

local AH_RECIPE_SLACK = 1000   -- recipes up to 10 silver dearer at the AH go on the list without asking

-- One small dialog per recipe that is clearly dearer at the AH than at the vendor.
local askFrame
function M.AskRecipes(list, shop, tag)
    if not askFrame then
        local f = CreateFrame("Frame", nil, UIParent)
        f:SetSize(380, 132)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:EnableMouse(true)
        W.Skin(f, 0.95)
        f.title = W.Text(f, 13)
        f.title:SetPoint("TOPLEFT", 12, -10)
        f.title:SetPoint("RIGHT", -12, 0)
        f.body = W.Text(f, 11, 0.85)
        f.body:SetPoint("TOPLEFT", 12, -34)
        f.body:SetPoint("RIGHT", -12, 0)
        f.body:SetWordWrap(true)
        f.body:SetJustifyV("TOP")
        f.yes = W.Button(f, "Add to Shopping List", 160, 22)
        f.yes:SetPoint("BOTTOMLEFT", 12, 10)
        f.no = W.Button(f, "Vendor", 90, 22)
        f.no:SetPoint("LEFT", f.yes, "RIGHT", 6, 0)
        f.all = W.Button(f, "Vendor for all", 100, 22)
        f.all:SetPoint("BOTTOMRIGHT", -12, 10)
        tinsert(UISpecialFrames, "DestrozaVCAskRecipe")
        _G.DestrozaVCAskRecipe = f
        askFrame = f
    end
    local f = askFrame
    local i, skipped = 0, {}
    local function Done()
        f:Hide()
        if #skipped > 0 then print(tag .. "buy at the vendor: " .. table.concat(skipped, ", ")) end
    end
    local function Next()
        i = i + 1
        local e = list[i]
        if not e then Done() return end
        f.title:SetText(("Recipe %d of %d: |cffffd200%s|r"):format(i, #list, e.name))
        f.body:SetText(("AH %s  ·  vendor %s\nYou pay |cffff6060%s|r more if you buy it at the AH instead of the vendor.")
            :format(ns.Money(e.ah), ns.Money(e.vendor), ns.Money(e.ah - e.vendor)))
        f.yes:SetScript("OnClick", function()
            shop.AddItem(e.id, 1)
            print(tag .. "added " .. e.name .. " (" .. ns.Money(e.ah) .. ") to the Shopping List.")
            Next()
        end)
        f.no:SetScript("OnClick", function()
            skipped[#skipped + 1] = e.name .. " (" .. ns.Money(e.vendor) .. ")"
            Next()
        end)
        f.all:SetScript("OnClick", function()
            for j = i, #list do
                skipped[#skipped + 1] = list[j].name .. " (" .. ns.Money(list[j].vendor) .. ")"
            end
            Done()
        end)
        f:Show()
    end
    Next()
end

-- Shopping List: only the materials of one step, only what is missing in your bags.
function M.AddStep(step)
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    if not (shop and shop.AddItem) then
        print(tag .. "Naowh's Shopping List is not available.")
        return
    end
    if not (step and step.c) then return end
    local mats, order = {}, {}
    StepMaterials(step, mats, order)
    local added = 0
    for _, m in ipairs(order) do
        local buy = math.max(0, m.need - Have(m.id))
        if buy > 0 then
            shop.AddItem(m.id, buy)
            added = added + 1
        end
    end
    local name = C_Spell.GetSpellName(step.c.spell) or ("Recipe " .. tostring(step.c.spell))
    if added == 0 then
        print(tag .. ("you already have everything for %d x %s."):format(step.count, name))
    else
        print(tag .. ("added %d material(s) for %d x %s (skill %d -> %d) to the Shopping List.")
            :format(added, step.count, name, step.from, step.to))
    end
end

-- Shopping List: add step by step until the bags would be full.
function M.AddAll()
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    if not (shop and shop.AddItem) then
        print(tag .. "Naowh's Shopping List is not available.")
        return
    end
    local route = ns.SU.route
    if not route then return end
    local limit = ns.db.su.bagLimit
    local free = ns.FreeBagSlots()
    local total, order = {}, {}
    for _, t in ipairs(route.tools or {}) do AddPart(total, order, t, 1) end
    local lastStep, stoppedAt
    local included = {}
    for _, s in ipairs(route.steps) do
        if s.c then
            local trial, trialOrder = {}, {}
            for id, m in pairs(total) do trial[id] = { id = id, need = m.need } end
            for _, m in ipairs(order) do trialOrder[#trialOrder + 1] = trial[m.id] end
            StepMaterials(s, trial, trialOrder)
            local slots = 0
            for _, m in ipairs(trialOrder) do
                local buy = math.max(0, m.need - Have(m.id))
                slots = slots + math.ceil(buy / StackSize(m.id))
            end
            -- results of this step need room too until you sell them
            if s.c.item then slots = slots + math.ceil(s.count * s.c.made / StackSize(s.c.item)) end
            if limit and slots > free then
                stoppedAt = s
                break
            end
            total, order, lastStep = trial, trialOrder, s
            included[#included + 1] = s
        end
    end
    local added = 0
    for _, m in ipairs(order) do
        local buy = math.max(0, m.need - Have(m.id))
        if buy > 0 then
            shop.AddItem(m.id, buy)
            added = added + 1
        end
    end
    -- Recipes of the steps that made it onto the list: from the AH when it is
    -- cheaper than the vendor or at most 10 silver dearer; dearer ones are asked.
    local ahRecipes, vendorRecipes, seenRecipe, askRecipes = 0, {}, {}, {}
    for _, s in ipairs(included) do
        local c = s.c
        local r = c and c.r
        if r and not c.known and (c.rawLearn or 0) > 0 and not seenRecipe[c] then
            seenRecipe[c] = true
            local name = (r.recipe and C_Item.GetItemNameByID(r.recipe))
                or C_Spell.GetSpellName(c.spell) or ("Recipe " .. tostring(c.spell))
            local ah = r.recipe and nf.AuctionPrice and nf.AuctionPrice(r.recipe)
            local isTrainer = r.source == "trainer" or r.source == "teacher"
            local vendor = (r.source == "vendor") and c.rawLearn or nil
            if isTrainer then
                vendorRecipes[#vendorRecipes + 1] = name .. " (trainer)"
            elseif Have(r.recipe or 0) > 0 then
                -- already in your bags
            elseif ah and ah > 0 and (not vendor or ah <= vendor + AH_RECIPE_SLACK) then
                shop.AddItem(r.recipe, 1)
                ahRecipes = ahRecipes + 1
            elseif ah and ah > 0 and vendor then
                -- clearly dearer at the AH: ask, one recipe at a time
                askRecipes[#askRecipes + 1] = { id = r.recipe, name = name, ah = ah, vendor = vendor }
            elseif vendor then
                vendorRecipes[#vendorRecipes + 1] = name .. " (vendor " .. ns.Money(vendor) .. ")"
            end
        end
    end
    if ahRecipes > 0 then
        print(tag .. ("added %d recipe(s) from the AH to the Shopping List."):format(ahRecipes))
    end
    if #vendorRecipes > 0 then
        print(tag .. "still to learn elsewhere: " .. table.concat(vendorRecipes, ", "))
    end
    if #askRecipes > 0 then M.AskRecipes(askRecipes, shop, tag) end

    if not lastStep then
        print(tag .. ("not enough bag space for the first step (%d free slots)."):format(free))
    elseif stoppedAt then
        print(tag .. ("added %d materials up to skill %d - the rest doesn't fit in your %d free bag slots.")
            :format(added, lastStep.to, free))
    else
        print(tag .. ("added %d materials for the whole route to the Shopping List."):format(added))
    end
    -- what you buy for is the route you follow: lock it
    if lastStep and ns.SU.LockRoute and not ns.SU.Plan(ns.SU.profID) and ns.SU.LockRoute() then
        print(tag .. "route locked - it stays as it is until you finish it or switch off Lock route.")
        if ns.SU.Replan then ns.SU.Replan() end
    end
end

-------------------------------------------------------------------------------
-- UI
-------------------------------------------------------------------------------
local function Paint()
    if not (drawer and drawer:IsShown()) then return end
    local maxOff = math.max(0, #entries - #rows)
    offset = math.max(0, math.min(offset, maxOff))
    for i, line in ipairs(rows) do
        local e = entries[i + offset]
        line.entry = e
        if not e then
            line:Hide()
        else
            line:Show()
            if e.kind == "head" then
                line.icon:Hide()
                line.name:SetText("|cffbbbbbb" .. e.text .. "|r")
                line.qty:SetText("")
                line.cost:SetText("")
            elseif e.kind == "mat" then
                local m = e.m
                line.icon:Show()
                line.icon:SetTexture(C_Item.GetItemIconByID(m.id) or 134400)
                local name = C_Item.GetItemNameByID(m.id) or ("item " .. m.id)
                local src = m.from == "vendor" and "|cff50e050Vendor|r" or "|cff6fb3ffAH|r"
                local ai = ns.SU.ahInfo and ns.SU.ahInfo[m.id]
                if m.from == "ah" and ai and ai.short then
                    src = src .. (" |cffff5050only %d listed|r"):format(ai.avail or 0)
                elseif m.from == "ah" and ai and ai.need > 0 and not ai.checked then
                    src = src .. " |cff999999?|r"
                end
                line.name:SetText(name .. "  " .. src)
                local qty = m.buy > 0 and ("|cffffffff%d|r"):format(m.buy) or "|cff50e050ok|r"
                if m.have > 0 then qty = qty .. (" |cff999999(have %d)|r"):format(m.have) end
                line.qty:SetText(qty)
                line.cost:SetText(m.buy > 0 and m.each and ns.MoneyTone(m.each * m.buy, "cost") or "")
            else
                local c = e.c
                line.icon:Show()
                line.icon:SetTexture((c.item and C_Item.GetItemIconByID(c.item)) or C_Spell.GetSpellTexture(c.spell) or 134939)
                line.name:SetText("|cffffd200" .. (C_Spell.GetSpellName(c.spell) or "Recipe") .. "|r")
                local txt = ns.SourceText({ r = c.r, prof = ns.PROF_BY_ID[ns.SU.profID], known = false })
                line.qty:SetText(txt)
                line.cost:SetText(ns.MoneyTone(c.rawLearn, "cost"))
            end
        end
    end
end

function M.Update()
    if not (drawer and drawer:IsShown()) then return end
    local mats, recipes = M.Collect()
    wipe(entries)
    local buyCost, buyCount = 0, 0
    if #mats > 0 then entries[#entries + 1] = { kind = "head", text = "REAGENTS" } end
    for _, m in ipairs(mats) do
        entries[#entries + 1] = { kind = "mat", m = m }
        if m.buy > 0 then
            buyCount = buyCount + 1
            buyCost = buyCost + (m.each or 0) * m.buy
        end
    end
    if #recipes > 0 then entries[#entries + 1] = { kind = "head", text = "RECIPES TO LEARN (click for vendors)" } end
    for _, c in ipairs(recipes) do entries[#entries + 1] = { kind = "recipe", c = c } end
    local su = ns.SU
    title:SetText(("Materials  |cffbbbbbbskill %d -> %d|r"):format(su.from or 0, su.to or 0))
    totalText:SetText(("Still to buy: %d items  %s"):format(buyCount, ns.MoneyTone(buyCost, "cost")))
    ns.SUMatsSummary = { count = buyCount, cost = buyCost }
    if ns.SUMatsButton then ns.SUMatsButton:Paint() end
    info:SetText(("%d free bag slots"):format(ns.FreeBagSlots()))
    Paint()
end

function M.Toggle(show)
    if not drawer then return end
    drawer:SetShown(show)
    M.Update()
    if ns.SUMatsButton then ns.SUMatsButton:Paint() end
end

local function RowEnter(line)
    local e = line.entry
    if not e then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if e.kind == "mat" then
        GameTooltip:SetItemByID(e.m.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Route needs", tostring(e.m.need), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("You have", tostring(e.m.have), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("To buy", tostring(e.m.buy), 1, 1, 1, 1, 1, 1)
    elseif e.kind == "recipe" then
        GameTooltip:AddLine(C_Spell.GetSpellName(e.c.spell) or "Recipe", 1, 1, 1)
        GameTooltip:AddLine("Click: every vendor with waypoints. Shift-click: nearest.", 0.6, 0.8, 1)
    else
        return
    end
    GameTooltip:Show()
end

local function RowClick(line, button)
    if ns.W.JustClosed(button) then return end
    local e = line.entry
    if not (e and e.kind == "recipe") then return end
    local row = { r = e.c.r, prof = ns.PROF_BY_ID[ns.SU.profID], known = false,
        name = C_Spell.GetSpellName(e.c.spell), icon = C_Spell.GetSpellTexture(e.c.spell) }
    if IsShiftKeyDown() then ns.WaypointNearest(row) else ns.ShowSources(row, line) end
end

-- page: the Skill-Up tab; main: the window (the drawer opens on its right).
function M.Build(page, main, height)
    drawer = CreateFrame("Frame", "Destroza_VendorCraftsMaterials", page)
    drawer:SetSize(WIDTH, height)
    drawer:SetPoint("TOPLEFT", main, "TOPRIGHT", 4, 0)
    drawer:SetFrameStrata("HIGH")
    drawer:EnableMouse(true)
    W.Skin(drawer, 0.96, 0.08)

    title = W.Text(drawer, 13, 1)
    title:SetPoint("TOPLEFT", 12, -12)
    local close = CreateFrame("Button", nil, drawer)
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -6, -6)
    close.text = W.Text(close, 15, 0.6)
    close.text:SetPoint("CENTER")
    close.text:SetText("x")
    close:SetScript("OnClick", function() db().showMats = false; M.Toggle(false) end)

    local own = W.Check(drawer, "Subtract what I have (bags + bank)",
        function() return db().subtractOwned end,
        function(v) db().subtractOwned = v; M.Update() end)
    own:SetPoint("TOPLEFT", 12, -38)
    own:SetPoint("RIGHT", drawer, "RIGHT", -12, 0)
    local bags = W.Check(drawer, "Respect free bag space",
        function() return ns.db.su.bagLimit end,
        function(v) ns.db.su.bagLimit = v end,
        "Add the route step by step, only as far as reagents and results fit in your free bag slots.")
    bags:SetPoint("TOPLEFT", 12, -61)
    bags:SetPoint("RIGHT", drawer, "RIGHT", -12, 0)
    drawer.checks = { own, bags }

    local body = CreateFrame("Frame", nil, drawer)
    body:SetPoint("TOPLEFT", 8, -84)
    body:SetPoint("BOTTOMRIGHT", -8, 76)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d) offset = offset - d * 3; Paint() end)
    rows = {}
    local count = math.floor((height - 84 - 76) / ROW_H)
    for i = 1, count do
        local line = CreateFrame("Button", nil, body)
        line:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        line:SetPoint("RIGHT", body, "RIGHT", 0, 0)
        line:SetHeight(ROW_H)
        local hl = line:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        local r, g, b = W.Accent()
        hl:SetColorTexture(r, g, b, 0.10)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(16, 16)
        line.icon:SetPoint("LEFT", 4, 0)
        line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        line.name = W.Text(line, 11, 1)
        line.name:SetPoint("LEFT", line.icon, "RIGHT", 6, 0)
        line.name:SetWidth(175)
        line.qty = W.Text(line, 11, 1)
        line.qty:SetPoint("LEFT", line.name, "RIGHT", 4, 0)
        line.qty:SetWidth(80)
        line.cost = W.Text(line, 11, 1)
        line.cost:SetPoint("RIGHT", -4, 0)
        line.cost:SetJustifyH("RIGHT")
        line:SetScript("OnEnter", RowEnter)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:SetScript("OnClick", RowClick)
        rows[i] = line
    end

    totalText = W.Text(drawer, 12, 1)
    totalText:SetPoint("BOTTOMLEFT", 12, 52)
    info = W.Text(drawer, 10, W.DIM_A)
    info:SetPoint("BOTTOMRIGHT", -12, 54)
    local check
    check = W.Button(drawer, "Check AH", 100, 28, function()
        local ok, res = ns.SU.CheckAH(function(n)
            check.text:SetText("Check AH")
            print("|cffffd200" .. ns.NAME .. ":|r " .. ("read the AH listings of %d reagents - the route now prices the amounts it needs."):format(n))
            if ns.SU.Replan then ns.SU.Replan() end
        end)
        if ok then check.text:SetText("Reading ...") else print("|cffffd200" .. ns.NAME .. ":|r " .. res) end
    end, "At the open auction house: reads every listing of the reagents the route buys there. The route then prices what you really need (big amounts climb up the listings) and marks reagents with too few listed. Kept 6 hours. Without it, the cheapest listing counts for every unit (marked with ?).")
    check:SetPoint("BOTTOMRIGHT", -12, 14)
    local add = W.Button(drawer, "Add all to Shopping List", WIDTH - 24 - 106, 28, function()
        M.AddAll()
    end, "Puts what you still have to buy on Naowh's Shopping List, in route order, plus recipes that are cheaper at the AH than at the vendor or at most 10 silver dearer (dearer ones are asked one by one). With Respect free bag space it stops where your bags would be full.")
    add:SetPoint("BOTTOMLEFT", 12, 14)

    drawer:Hide()
    page:HookScript("OnShow", function()
        for _, c in ipairs(drawer.checks) do c:Update() end
        M.Toggle(db().showMats)
    end)
    page:HookScript("OnHide", function() drawer:Hide() end)
end
