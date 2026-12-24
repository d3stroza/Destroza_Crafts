-- Destroza Crafts - Transmutes tab: every cooldown craft (Alchemy
-- transmutes, Tailoring Mooncloth, the Leatherworking Salt Shaker), the ones
-- your characters know and the ones they could still learn, ranked by profit.
--   profit = what the result sells for (AH minus 5% cut, or the vendor if that
--            pays more) - what the reagents cost (same prices as the Vendor tab)
-- Cooldowns are read in game where possible and remembered per character, so
-- the tab shows who can transmute right now.
local _, ns = ...
local W = ns.W

local AH_CUT = 0.05
local ROW_H = 26
local SIDEBAR_W = 236
local TAG = "|cffffd200Destroza Transmutes:|r "

local ALCHEMY, TAILORING, LEATHERWORKING = 171, 197, 165

-- Salt Shaker: an item you use (Leatherworking 250), not a recipe.
local SALT = {
    spell = 19566, tool = 15846, item = 15409, reagent = 8150, made = 1, skill = 250,
    toolSpell = 19567,
}

-- Cooldown groups: crafts in one group share the timer. Lengths are read in
-- game once seen; until then these defaults (WoW Forever: transmutes 1 h).
local GROUPS = {
    transmute = { name = "Transmute", default = 3600 },
    mooncloth = { name = "Mooncloth", default = 4 * 86400 },
    salt      = { name = "Salt Shaker", default = 3 * 86400 },
}

local T = {}
ns.Transmutes = T

local function db() return ns.db.tm end

-------------------------------------------------------------------------------
-- The list of cooldown crafts
-------------------------------------------------------------------------------
local function GroupOf(profID, spell)
    if profID == TAILORING then return "mooncloth" end
    return "transmute"
end

local function IsTransmute(r)
    local nf = ns.Naowh()
    local cds = nf and nf.Professions and nf.Professions.CooldownRecipes or {}
    if cds[r.spell] then return true end
    local name = C_Spell.GetSpellName(r.spell)
    return name and name:find("^Transmute") ~= nil
end

local entries
local function Entries()
    if entries then return entries end
    local nf = ns.Naowh()
    if not (nf and nf.RecipeData) then return {} end
    local cds = nf.Professions and nf.Professions.CooldownRecipes or {}
    entries = {}
    for _, profID in ipairs({ ALCHEMY, TAILORING }) do
        local data = nf.RecipeData[profID]
        for _, r in ipairs(data and data.recipes or {}) do
            if (profID == ALCHEMY and IsTransmute(r)) or (profID == TAILORING and cds[r.spell]) then
                entries[#entries + 1] = { profID = profID, r = r, spell = r.spell, item = r.item,
                    skill = r.skill or 1, group = cds[r.spell] and GroupOf(profID, r.spell) or nil }
            end
        end
    end
    -- The Salt Shaker: made by Leatherworking (trainer recipe), then used.
    local lw = nf.RecipeData[LEATHERWORKING]
    local shakerRecipe
    for _, r in ipairs(lw and lw.recipes or {}) do
        if r.spell == SALT.toolSpell then shakerRecipe = r end
    end
    entries[#entries + 1] = { profID = LEATHERWORKING, r = shakerRecipe, spell = SALT.spell, item = SALT.item,
        skill = SALT.skill, group = "salt", salt = true }
    return entries
end

-- Every recipe of the list, for the account link.
function T.Spells()
    local out = {}
    for _, e in ipairs(Entries()) do if not e.salt then out[#out + 1] = e.spell end end
    return out
end

local function Reagents(e)
    if e.salt then return { SALT.reagent, 1, made = SALT.made } end
    local nf = ns.Naowh()
    return nf and nf.Professions and nf.Professions.RecipeReagents[e.spell]
end

-------------------------------------------------------------------------------
-- Cooldowns per character
-------------------------------------------------------------------------------
local function CharData(guid)
    guid = guid or UnitGUID("player")
    if not guid then return end
    db().chars[guid] = db().chars[guid] or { cd = {} }
    local c = db().chars[guid]
    c.cd = c.cd or {}
    return c
end

-- Remaining seconds and full length of a spell/item cooldown (nil: none running).
local function ReadCooldown(spell, itemID)
    local start, duration
    if itemID then
        local get = C_Container and C_Container.GetItemCooldown or GetItemCooldown
        if get then start, duration = get(itemID) end
    elseif C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(spell)
        if type(info) == "table" then start, duration = info.startTime, info.duration
        else start, duration = C_Spell.GetSpellCooldown(spell) end
    elseif GetSpellCooldown then
        start, duration = GetSpellCooldown(spell)
    end
    -- In combat (and in some other moments) the game hands out cooldowns as
    -- "secret" values that addons may not compare. Then: unknown, keep the old value.
    local secret = _G.issecretvalue
    if secret and ((start ~= nil and secret(start)) or (duration ~= nil and secret(duration))) then
        return nil, nil, true
    end
    local ok, running = pcall(function() return start and duration and start > 0 and duration > 2 end)
    if not ok then return nil, nil, true end
    if running then
        return math.max(0, start + duration - GetTime()), duration
    end
end

function T.ScanCooldowns()
    local c = CharData()
    if not c then return end
    local changed = false
    c.shaker = (C_Item.GetItemCount(SALT.tool, true) or 0) > 0
    local checked = {}
    for _, e in ipairs(Entries()) do
        if e.group and not checked[e.group] then
            local mine = e.salt and c.shaker or (not e.salt and ns.Known(e.spell))
            if mine then
                checked[e.group] = true
                local left, length, unknown = ReadCooldown(e.spell, e.salt and SALT.tool or nil)
                -- several recipes of a group: the one that runs longest counts
                for _, o in ipairs(Entries()) do
                    if o ~= e and o.group == e.group and not o.salt and ns.Known(o.spell) then
                        local l2, len2, u2 = ReadCooldown(o.spell)
                        unknown = unknown or u2
                        if l2 and (not left or l2 > left) then left, length = l2, len2 end
                    end
                end
                if not unknown then
                    local old, new = c.cd[e.group], left and math.floor(GetServerTime() + left + 0.5) or 0
                    if not old or math.abs(old - new) > 5 then changed = true end
                    c.cd[e.group] = new
                    if length and length > 60 then db().cdLength[e.group] = math.floor(length + 0.5) end
                end
            end
        end
    end
    if changed and ns.Link then ns.Link.Changed() end
end

local function CooldownLength(group)
    return db().cdLength[group] or GROUPS[group].default, db().cdLength[group] ~= nil
end

local function ShortTime(sec)
    if sec >= 86400 then return ("%dd %dh"):format(sec / 86400, (sec % 86400) / 3600) end
    if sec >= 3600 then return ("%dh %dm"):format(sec / 3600, (sec % 3600) / 60) end
    return ("%dm"):format(math.max(1, math.ceil(sec / 60)))
end

-------------------------------------------------------------------------------
-- Who can do what
-------------------------------------------------------------------------------
local function Me() return UnitGUID("player") end

-- Per character: "ready", "cooldown" (with seconds), "learn" (skill fits,
-- recipe missing), "low" (skill too low), or nil (profession not learned).
local function CharState(ch, e)
    local skills = ch.self and (ns.skills or {}) or (ch.skills or {})
    local rank = skills[e.profID]
    if not rank then return nil end
    local tdata = ch.tdata or db().chars[ch.guid]
    local knows
    if e.salt then
        knows = tdata and tdata.shaker
        if ch.self then knows = (C_Item.GetItemCount(SALT.tool, true) or 0) > 0 end
    else
        knows = ch.self and ns.Known(e.spell) or (ch.known and ch.known[e.spell])
    end
    if not knows then
        return rank >= e.skill and "learn" or "low", rank
    end
    if not e.group then return "ready", rank end
    local expiry = tdata and tdata.cd and tdata.cd[e.group]
    if expiry and expiry > GetServerTime() then return "cooldown", rank, expiry - GetServerTime() end
    return "ready", rank
end

local function Characters(e)
    local out = {}
    local function Add(ch)
        local state, rank, left = CharState(ch, e)
        if state then out[#out + 1] = { ch = ch, state = state, rank = rank, left = left } end
    end
    for _, ch in ipairs(ns.Roster()) do
        if not ch.naowhOnly then Add(ch) end
    end
    for _, ch in ipairs(ns.Link.Characters()) do Add(ch) end
    local order = { ready = 1, cooldown = 2, learn = 3, low = 4 }
    table.sort(out, function(a, b)
        if order[a.state] ~= order[b.state] then return order[a.state] < order[b.state] end
        if a.left and b.left and a.left ~= b.left then return a.left < b.left end
        return (a.ch.name or "") < (b.ch.name or "")
    end)
    return out
end

-------------------------------------------------------------------------------
-- Prices
-------------------------------------------------------------------------------
local function SellValue(itemID)
    local nf = ns.Naowh()
    local ah = nf and nf.AuctionPrice and nf.AuctionPrice(itemID)
    local listed = nf and nf.AuctionListed and nf.AuctionListed(itemID) or 0
    local vendor = select(11, C_Item.GetItemInfo(itemID))
    if vendor == 0 then vendor = nil end
    local s = db()
    local ahValue = (ah and listed >= s.minListed) and ah * (1 - AH_CUT) or nil
    if ahValue and (not vendor or not s.vendorIfBetter or ahValue >= vendor) then return ahValue, "AH", ah, listed end
    if vendor and s.vendorIfBetter then return vendor, "vendor", ah, listed end
    return ahValue, ahValue and "AH" or nil, ah, listed
end

local function LearnRow(e)
    local name = C_Spell.GetSpellName(e.spell)
    if e.salt then name = "Salt Shaker" end
    return { r = e.r or { source = "unknown" }, prof = ns.PROF_BY_ID[e.profID], known = false, name = name or ("Recipe " .. e.spell),
        icon = (e.item and C_Item.GetItemIconByID(e.item)) or 134400 }
end

local pending = 0
local function Price(e)
    local reagents = Reagents(e)
    if not reagents then return end
    local made = reagents.made or 1
    local cost, parts = 0, {}
    for i = 1, #reagents, 2 do
        local id, need = reagents[i], reagents[i + 1] or 1
        local each, from = ns.BuyPrice(id)
        if not C_Item.GetItemNameByID(id) then
            pending = pending + 1
            C_Item.RequestLoadItemDataByID(id)
        end
        parts[#parts + 1] = { id = id, need = need, each = each, from = from }
        if not each then cost = nil elseif cost then cost = cost + each * need end
    end
    if e.item and not C_Item.GetItemNameByID(e.item) then
        pending = pending + 1
        C_Item.RequestLoadItemDataByID(e.item)
    end
    local value, how, ah, listed = SellValue(e.item)
    local back = value and value * made
    local profit = (cost and back) and back - cost or nil
    return { cost = cost, back = back, how = how, ah = ah, listed = listed, made = made, parts = parts, profit = profit }
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local rowsData = {}

function T.Compute()
    pending = 0
    wipe(rowsData)
    local s = db()
    local readyBest
    for _, e in ipairs(Entries()) do
        if s.profs[e.profID] then
            local p = Price(e)
            local chars = Characters(e)
            local known, anyone = false, #chars > 0
            for _, c in ipairs(chars) do
                if c.state == "ready" or c.state == "cooldown" then known = true end
            end
            local keep = p and (not s.learnedOnly or known) and (not s.hideLoss or not p.profit or p.profit > 0)
                and (s.showAll or anyone or known) and (s.showIgnored or not s.ignore[e.spell])
            if keep then
                local row = { e = e, p = p, chars = chars, known = known }
                if e.group then
                    local len = CooldownLength(e.group)
                    row.perDay = p.profit and p.profit * math.max(1, 86400 / len)
                end
                rowsData[#rowsData + 1] = row
            end
        end
    end
    table.sort(rowsData, function(a, b)
        local pa, pb = a.p.profit or -math.huge, b.p.profit or -math.huge
        if pa ~= pb then return pa > pb end
        return a.e.spell < b.e.spell
    end)
    T.pending = pending
    return rowsData
end

-------------------------------------------------------------------------------
-- Buy the materials: the same clicks as on the Profit Crafts tab
-- (left-click = "Crafts per click", right-click = max; Craft Queue or Shopping
-- List as set there, bag space respected).
-------------------------------------------------------------------------------
local EntryName

local function ShopRow(row)
    local e, p = row.e, row.p
    local parts = {}
    for _, part in ipairs(p.parts) do parts[#parts + 1] = { id = part.id, need = part.need } end
    return { spell = e.spell, item = e.item, name = EntryName(e), link = select(2, C_Item.GetItemInfo(e.item)),
        icon = (e.item and C_Item.GetItemIconByID(e.item)) or 134400, parts = parts, made = p.made, bonus = 0,
        prof = ns.PROF_BY_ID[e.profID] }
end

local function Shop(row, button)
    local e = row.e
    local vrow = ShopRow(row)
    local crafts
    if button == "RightButton" then
        -- A cooldown craft can only be made once per cooldown.
        crafts = e.group and 1 or ns.CraftsThatFit(vrow, ns.MAX_CRAFTS)
    else
        crafts = ns.db.craftsPerClick or 1
    end
    if crafts < 1 then
        print(TAG .. "no room in your bags for even one craft.")
        return
    end
    local queue = ns.db.addToQueue and not e.salt
    if queue and not ns.Known(e.spell) then
        print(TAG .. "this character doesn't know " .. EntryName(e) .. " - it can't go into the Craft Queue. "
            .. "Untick \"Add to Craft Queue\" on the Profit Crafts tab to buy only the materials.")
        return
    end
    if e.salt then
        -- The Salt Shaker is used from the bags: only the salt goes on the Shopping List.
        local nf = ns.Naowh()
        local shop = nf and nf.Professions and nf.Professions.Shopping
        if not (shop and shop.AddItem) then print(TAG .. "Naowh's Shopping List is not available.") return end
        if ns.db.bagSpaceLimit then crafts = math.min(crafts, ns.CraftsThatFit(vrow, crafts)) end
        if crafts < 1 then print(TAG .. "no room in your bags.") return end
        for _, part in ipairs(vrow.parts) do shop.AddItem(part.id, part.need * crafts) end
        print(TAG .. ("added %dx Deeprock Salt to the Shopping List."):format(crafts))
        return
    end
    local saved = ns.db.addToQueue
    ns.db.addToQueue = queue
    ns.AddToShopping(vrow, crafts)
    ns.db.addToQueue = saved
end

-------------------------------------------------------------------------------
-- UI
-------------------------------------------------------------------------------
local page, rows, status, foot, emptyText
local widgets = {}
local offset = 0

local COLS = {
    { key = "name",   head = "Craft",     w = 228, align = "LEFT" },
    { key = "prof",   head = "Prof",      w = 122, align = "LEFT" },
    { key = "cost",   head = "Reagents",  w = 84,  align = "RIGHT" },
    { key = "back",   head = "Sells for", w = 96,  align = "RIGHT" },
    { key = "profit", head = "Profit",    w = 130, align = "LEFT" },
    { key = "cd",     head = "Cooldown",  w = 84,  align = "CENTER" },
    { key = "listed", head = "Listed",    w = 52,  align = "RIGHT" },
    { key = "learn",  head = "Learn",     w = 130, align = "LEFT" },
    { key = "who",    head = "Characters", w = 210, align = "LEFT" },
}
local COL_TIPS = {
    cost = "What the reagents cost (merchant or AH, same prices as the Profit Crafts tab).",
    back = "What the result brings: AH price minus 5% cut, or the vendor if that pays more (option).",
    profit = "Per craft. Red: a loss.",
    cd = "Cooldown of the craft. Crafts in one group share it (all Alchemy transmutes share one).",
    listed = "Listings of the result in the last AH scan - how much the market can take.",
    learn = "Where to learn it - click for vendors and trainers with waypoints.",
    who = "Your characters: green = ready, yellow = on cooldown, grey = could learn it, dark = skill too low. * = on a linked account.",
}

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

function EntryName(e)
    if e.salt then return "Refined Deeprock Salt (Salt Shaker)" end
    return C_Spell.GetSpellName(e.spell) or (e.item and C_Item.GetItemNameByID(e.item)) or ("Recipe " .. e.spell)
end

local function WhoText(chars)
    local parts = {}
    for i, c in ipairs(chars) do
        if i > 4 then parts[#parts + 1] = "|cffbbbbbb+" .. (#chars - 4) .. "|r" break end
        local name = (c.ch.name or "?") .. (c.ch.linked and "*" or "")
        if c.state == "ready" then
            parts[#parts + 1] = "|cff50e050" .. name .. "|r"
        elseif c.state == "cooldown" then
            parts[#parts + 1] = "|cffffd200" .. name .. " " .. ShortTime(c.left) .. "|r"
        elseif c.state == "learn" then
            parts[#parts + 1] = "|cff999999" .. name .. "|r"
        else
            parts[#parts + 1] = "|cff555555" .. name .. "|r"
        end
    end
    return #parts > 0 and table.concat(parts, "  ") or "|cff777777nobody has the profession|r"
end

local function Paint()
    if not page or not page:IsShown() then return end
    local maxOff = math.max(0, #rowsData - #rows)
    offset = math.max(0, math.min(offset, maxOff))
    for i, line in ipairs(rows) do
        local row = rowsData[i + offset]
        line.row = row
        if not row then
            line:Hide()
        else
            line:Show()
            local e, p, c = row.e, row.p, line.cells
            line.icon:SetTexture((e.item and C_Item.GetItemIconByID(e.item)) or C_Spell.GetSpellTexture(e.spell) or 134400)
            local name = EntryName(e)
            if p.made > 1 then name = name .. (" |cffbbbbbb(x%d)|r"):format(p.made) end
            local ignored = db().ignore[e.spell]
            if ignored then name = name .. " |cff888888IGNORED|r" end
            line:SetAlpha(ignored and 0.5 or 1)
            c.name:SetText(name)
            local prof = ns.PROF_BY_ID[e.profID]
            c.prof:SetText((prof and prof.name or "?") .. " |cffbbbbbb" .. e.skill .. "|r")
            c.cost:SetText(p.cost and ns.MoneyTone(p.cost, "cost") or "|cffff5050no price|r")
            c.back:SetText(p.back and (ns.MoneyTone(p.back, "gain") .. (p.how == "vendor" and " |cffbbbbbbV|r" or "")) or "|cffff5050no price|r")
            line.card.value:SetText(Signed(p.profit))
            line.card.sub:SetText(row.perDay and row.perDay ~= p.profit and ("|cffbbbbbb%s/day|r"):format(ns.Money(row.perDay)) or "")
            TintCard(line.card, p.profit)
            if e.group then
                local len, seen = CooldownLength(e.group)
                c.cd:SetText(ShortTime(len) .. (seen and "" or " |cff777777?|r"))
            else
                c.cd:SetText("|cff777777none|r")
            end
            c.listed:SetText(p.listed or "-")
            if row.known then
                c.learn:SetText("|cff40ff40learned|r")
                line.srcBtn:Hide()
            else
                local lrow = LearnRow(e)
                local txt, clickable = ns.SourceText(lrow)
                if e.salt then txt = "Make a Salt Shaker" end
                c.learn:SetText(txt ~= "" and txt or "?")
                line.srcBtn.row = lrow
                line.srcBtn:SetShown(clickable and true or false)
            end
            c.who:SetText(WhoText(row.chars))
            local meReady = false
            for _, ch in ipairs(row.chars) do
                if ch.ch.self and ch.state == "ready" then meReady = true end
            end
            line.mark:SetShown(meReady)
        end
    end
    local parts = {}
    local warn = ns.ScanWarning()
    if warn then parts[#parts + 1] = "|cffff5050" .. warn .. "|r" end
    parts[#parts + 1] = ("|cffffffff%d|r cooldown crafts"):format(#rowsData)
    parts[#parts + 1] = "|cffbbbbbbbar on the left: this character can craft it now|r"
    if (T.pending or 0) > 0 then parts[#parts + 1] = ("|cffbbbbbbloading %d items...|r"):format(T.pending) end
    status:SetText(table.concat(parts, "    "))

    -- Footer: best craft overall, best one ready now on this character
    local best, bestMine = rowsData[1], nil
    for _, row in ipairs(rowsData) do
        for _, ch in ipairs(row.chars) do
            if ch.ch.self and ch.state == "ready" and not bestMine then bestMine = row end
        end
    end
    foot.best:SetValue(best and (EntryName(best.e) .. "  " .. Signed(best.p.profit)) or "|cff777777-|r")
    foot.best:Tint(best and best.p.profit and (best.p.profit > 0 and "gain" or "cost") or nil)
    foot.mine:SetValue(bestMine and (EntryName(bestMine.e) .. "  " .. Signed(bestMine.p.profit)) or "|cff777777nothing ready|r")
    foot.mine:Tint(bestMine and bestMine.p.profit and bestMine.p.profit > 0 and "gain" or nil)
    emptyText:SetShown(#rowsData == 0)
    for _, w in ipairs(widgets) do if w.Update then w:Update() end end
end

function T.Refresh()
    if not page or not page:IsShown() then return end
    if not ns.NaowhReady() then
        wipe(rowsData)
        emptyText:SetText("Naowh Forever: Professions is not loaded.")
        Paint()
        return
    end
    ns.ReadSkills()
    T.ScanCooldowns()
    T.Compute()
    emptyText:SetText("Nothing to show - try other options.")
    Paint()
end

local queued = false
local function QueueRefresh()
    if queued then return end
    queued = true
    C_Timer.After(0.15, function() queued = false; T.Refresh() end)
end

-- For the account link: new data from the other account
function T.QueueRefresh()
    if page and page:IsShown() then QueueRefresh() end
end

local function RowTooltip(line)
    local row = line.row
    if not row then return end
    local e, p = row.e, row.p
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if e.item then GameTooltip:SetItemByID(e.item) else GameTooltip:SetSpellByID(e.spell) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Reagents", 1, 0.82, 0)
    for _, part in ipairs(p.parts) do
        local have = C_Item.GetItemCount(part.id, true) or 0
        -- on other characters or in a mailbox (Syndicator): a hint, you can't craft with them here
        local acct = ns.AccountCount and ns.AccountCount(part.id)
        local away = acct and math.max(0, acct - have) or 0
        local hint = away > 0 and ("  |cff88ccff+%d on twinks / mail|r"):format(away) or ""
        GameTooltip:AddDoubleLine(("%dx %s  |cffbbbbbb%s, you have %d|r%s"):format(part.need,
            C_Item.GetItemNameByID(part.id) or ("item " .. part.id), part.from == "vendor" and "merchant" or "AH", have, hint),
            part.each and ns.Money(part.each * part.need) or "-", 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Result" .. (p.made > 1 and (" x" .. p.made) or "") .. " (" .. (p.how or "?") .. ")",
        p.back and ns.Money(p.back) or "-", 1, 1, 1, 1, 1, 1)
    if p.ah then
        GameTooltip:AddLine(("AH price %s, %d listed"):format(ns.Money(p.ah), p.listed or 0), 0.8, 0.8, 0.8)
    end
    if e.group then
        local len, seen = CooldownLength(e.group)
        GameTooltip:AddLine(("Cooldown %s, shared with all %s crafts%s"):format(ShortTime(len), GROUPS[e.group].name,
            seen and "" or " (not seen in game yet - assumed)"), 0.8, 0.8, 0.8, true)
    end
    if e.salt then
        GameTooltip:AddLine("Use the Salt Shaker (Leatherworking 250) on Deeprock Salt. Amounts not checked in WoW Forever yet.",
            0.8, 0.8, 0.8, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Your characters", 1, 0.82, 0)
    for _, c in ipairs(row.chars) do
        local txt = c.state == "ready" and "|cff50e050ready|r" or c.state == "cooldown" and ("|cffffd200in " .. ShortTime(c.left) .. "|r")
            or c.state == "learn" and "|cff999999could learn it|r" or ("|cff777777skill " .. (c.rank or 0) .. " / " .. e.skill .. "|r")
        GameTooltip:AddDoubleLine(ns.ClassColored(c.ch.name, c.ch.class) .. (c.ch.linked and "  |cff88ccffother account|r" or ""), txt)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: materials for \"Crafts per left-click\" (Craft Queue or Shopping List, as on the Profit Crafts tab)", 0.6, 0.8, 1, true)
    GameTooltip:AddLine("Right-click: menu (one craft / bags full, ignore, link)", 0.6, 0.8, 1, true)
    GameTooltip:Show()
end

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
    local function Check(label, key, tip)
        Place(W.Check(side, label, function() return db()[key] end,
            function(v) db()[key] = v; QueueRefresh() end, tip), W.CHECK_ROW)
    end

    Head("Professions")
    for _, id in ipairs({ ALCHEMY, TAILORING, LEATHERWORKING }) do
        local p = ns.PROF_BY_ID[id]
        Place(W.Check(side, p and p.name or tostring(id), function() return db().profs[id] end,
            function(v) db().profs[id] = v; QueueRefresh() end), W.CHECK_ROW)
    end

    Head("Show")
    Check("Only what my characters know", "learnedOnly", "Hide crafts none of your characters has learned yet.")
    Check("Also without the profession", "showAll",
        "Also crafts of professions none of your characters has - to see what a new profession would earn.")
    Check("Hide losses", "hideLoss", "Hide crafts whose result brings less than the reagents cost.")
    Check("Ignored crafts", "showIgnored", "Also list crafts you ignored (right-click a row > Ignore), greyed out.")

    Head("Selling")
    Check("Vendor if it pays more", "vendorIfBetter", "Count the vendor price when it beats the AH price after the cut.")
    y = y - 2
    Place(W.Slider(side, "AH: min listings of the result", 0, 200, 5, function() return db().minListed end,
        function(v) db().minListed = v; QueueRefresh() end, nil,
        "The AH price only counts when the result has at least this many listings."), 34)

    Head("Other account")
    y = y - 4
    local linkBtn = W.Button(side, "Linked accounts", SIDEBAR_W - 20, 22, function() ns.Link.OpenMenu() end,
        "Shares Transmute, Mooncloth and Salt Shaker cooldowns with your other WoW account. Link once while both are "
        .. "online (same faction). After that they update each other whenever both are online, and the "
        .. "countdown keeps running here while the other one is offline.")
    linkBtn.Update = function(self)
        local n = ns.Link.Count()
        self.text:SetText(n > 0 and ("Linked accounts: |cff50e050" .. n .. "|r") or "Link another account")
    end
    Place(linkBtn, 28)
    local function Alert(label, key, tip)
        local w = W.Check(side, label, function() return db()[key] end,
            function(v) db()[key] = v; ns.Link.CheckAlerts(); W.UpdateAll(widgets) end, tip)
        Place(w, W.CHECK_ROW)
        return w
    end
    Alert("Icon when ready", "alertLinked",
        "Transmute or Mooncloth ready on any character, on every server: its icon with the character's name stays on your "
        .. "screen until you click it away or use the cooldown. Click to dismiss, right-click for a menu, drag to move. Hidden in combat.")
    Alert("Also this account", "alertMine", "The same icons for the characters of this account. Naowh's profession cooldown "
        .. "reminders show these too: turn one of them off if you see them twice.")
        :SetActiveWhen(function() return db().alertLinked end, "Turn on \"Icon when ready\" first.")
    y = y - 2
    Place(W.Button(side, "Test ready icons", SIDEBAR_W - 20, 22, function() ns.Link.Test(not ns.Link.Testing()) end,
        "Shows a Transmute and a Mooncloth icon with this character's name for 20 seconds, so you can see and place them. "
        .. "Click again to end the test."), 28)

    Head("Note")
    local help = W.Text(side, 11, 0.7)
    help:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    help:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    help:SetJustifyH("LEFT")
    help:SetText("Reagent prices follow the Profit Crafts settings (AH reagents, Bartering).\n\n"
        .. "Cooldowns are read on each character when you log in or craft. Until a cooldown is seen "
        .. "in game, its length is a guess (marked ?).")
end

local function BuildList(list)
    status = W.Text(list, 11, 1)
    status:SetPoint("TOPLEFT", 4, -6)
    status:SetPoint("RIGHT", list, "RIGHT", -100, 0)
    local refresh = W.Button(list, "Refresh", 76, 22, function() T.Refresh() end)
    refresh:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -2)

    local headBar = CreateFrame("Frame", nil, list)
    headBar:SetPoint("TOPLEFT", 0, -30)
    headBar:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    headBar:SetHeight(20)
    W.Skin(headBar, 0.25, 0, 0, 0, 0)
    local x = 6
    for _, col in ipairs(COLS) do
        col.x = x
        local h = CreateFrame("Frame", nil, headBar)
        h:SetPoint("LEFT", headBar, "LEFT", x, 0)
        h:SetSize(col.w, 20)
        h.text = W.Text(h, 10, W.DIM_A)
        h.text:SetAllPoints()
        h.text:SetJustifyH(col.align)
        h.text:SetText(col.head)
        if COL_TIPS[col.key] then
            h:EnableMouse(true)
            h:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(col.head, 1, 1, 1)
                GameTooltip:AddLine(COL_TIPS[col.key], 0.85, 0.85, 0.85, true)
                GameTooltip:Show()
            end)
            h:SetScript("OnLeave", GameTooltip_Hide)
        end
        x = x + col.w + 6
    end

    local body = CreateFrame("Frame", nil, list)
    body:SetPoint("TOPLEFT", 0, -52)
    body:SetPoint("BOTTOMRIGHT", 0, 58)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d) offset = offset - d * 3; Paint() end)

    local count = math.floor((list.fixedHeight - 52 - 60) / ROW_H)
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
        line.mark = line:CreateTexture(nil, "ARTWORK")
        line.mark:SetPoint("TOPLEFT")
        line.mark:SetPoint("BOTTOMLEFT")
        line.mark:SetWidth(3)
        line.mark:SetColorTexture(0.3, 1, 0.3, 1)
        line.cells = {}
        for _, col in ipairs(COLS) do
            local fs = W.Text(line, 11, 1)
            fs:SetWordWrap(false)
            if col.key == "profit" then
                local card = CreateFrame("Frame", nil, line)
                card:SetPoint("LEFT", line, "LEFT", col.x, 0)
                card:SetSize(col.w, ROW_H - 4)
                W.Skin(card, 0, 0.1)
                card.tint = card:CreateTexture(nil, "BACKGROUND")
                card.tint:SetAllPoints()
                card.value = W.Text(card, 12, 1)
                card.value:SetPoint("LEFT", 8, 0)
                card.sub = W.Text(card, 9, 1)
                card.sub:SetPoint("RIGHT", -6, 0)
                card.sub:SetJustifyH("RIGHT")
                line.card = card
                fs:Hide()
            elseif col.key == "name" then
                line.icon = line:CreateTexture(nil, "ARTWORK")
                line.icon:SetSize(18, 18)
                line.icon:SetPoint("LEFT", line, "LEFT", col.x, 0)
                line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                fs:SetPoint("LEFT", line, "LEFT", col.x + 24, 0)
                fs:SetWidth(col.w - 24)
            else
                fs:SetPoint("LEFT", line, "LEFT", col.x, 0)
                fs:SetWidth(col.w)
            end
            fs:SetJustifyH(col.align)
            line.cells[col.key] = fs
            if col.key == "learn" then
                local btn = CreateFrame("Button", nil, line)
                btn:SetPoint("LEFT", line, "LEFT", col.x - 2, 0)
                btn:SetSize(col.w + 4, ROW_H)
                btn:SetFrameLevel(line:GetFrameLevel() + 2)
                btn:SetScript("OnClick", function(self)
                    if not self.row then return end
                    if IsShiftKeyDown() then ns.WaypointNearest(self.row) else ns.ShowSources(self.row, self) end
                end)
                btn:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(ns.SourceTooltipLine(self.row) or "Where to learn it", 1, 1, 1, true)
                    GameTooltip:AddLine("Click: every seller/trainer with waypoints", 0.6, 0.8, 1)
                    GameTooltip:AddLine("Shift-click: waypoint to the nearest", 0.6, 0.8, 1)
                    GameTooltip:Show()
                end)
                btn:SetScript("OnLeave", GameTooltip_Hide)
                line.srcBtn = btn
            end
        end
        line:SetScript("OnEnter", RowTooltip)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        line:SetScript("OnClick", function(self, button)
            if W.JustClosed(button) then return end
            local row = self.row
            if not row then return end
            if IsShiftKeyDown() and row.e.item then
                local _, link = C_Item.GetItemInfo(row.e.item)
                if link then ChatEdit_InsertLink(link) end
                return
            end
            if button == "RightButton" then
                local e = row.e
                local ign = db().ignore[e.spell]
                local link = e.item and select(2, C_Item.GetItemInfo(e.item))
                GameTooltip:Hide()
                W.OpenMenu(EntryName(e), {
                    { text = ("Materials for %d craft%s"):format(ns.db.craftsPerClick or 1, (ns.db.craftsPerClick or 1) == 1 and "" or "s"),
                      func = function() Shop(row, "LeftButton") end, tip = "Same as a left-click: \"Crafts per left-click\" from the Profit Crafts tab." },
                    { text = e.group and "Materials for one craft (cooldown)" or "Materials for bags full",
                      func = function() Shop(row, "RightButton") end,
                      tip = e.group and "It has a cooldown: one craft at a time." or "As many crafts as fit in your bags." },
                    { text = ign and "Stop ignoring" or "Ignore", func = function()
                        if ign then db().ignore[e.spell] = nil else db().ignore[e.spell] = true end
                        QueueRefresh()
                    end, tip = "Ignored crafts leave the list. Show > Ignored crafts lists them again." },
                    { text = "Link in chat", disabled = not link, func = function() ChatEdit_InsertLink(link) end },
                })
                return
            end
            Shop(row, button)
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
        card.value = W.Text(card, 15, 1)
        card.value:SetPoint("BOTTOMLEFT", 10, 8)
        card.value:SetPoint("RIGHT", card, "RIGHT", -10, 0)
        card.value:SetWordWrap(false)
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
    end
    Card("best", "BEST COOLDOWN CRAFT", 0, 420)
    Card("mine", "BEST READY ON THIS CHARACTER", 426, 420)
end

function ns.BuildTransmutePage(parent, height)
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
    return page
end

-------------------------------------------------------------------------------
-- Events: cooldowns on login and after crafting, item data arriving
-------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
-- your own casts only: other players' casts (groups, battlegrounds) never reach us
if not pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player") then
    pcall(ev.RegisterEvent, ev, "UNIT_SPELLCAST_SUCCEEDED")
end
for _, e in ipairs({ "BAG_UPDATE_COOLDOWN", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local itemQueued, cdQueued = false, false
ev:SetScript("OnEvent", function(_, event, unit, _, spell)
    if not ns.db then return end
    if event == "PLAYER_LOGIN" then
        C_Timer.After(6, function() if ns.NaowhReady() then T.ScanCooldowns() end end)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if itemQueued or not (page and page:IsShown()) or (T.pending or 0) == 0 then return end
        itemQueued = true
        C_Timer.After(2, function() itemQueued = false; T.Refresh() end)
    else
        if event == "UNIT_SPELLCAST_SUCCEEDED" and unit ~= "player" then return end
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            local hit = spell == SALT.spell
            for _, e in ipairs(entries or {}) do if e.spell == spell then hit = true end end
            if not hit then return end
        end
        if cdQueued then return end
        cdQueued = true
        C_Timer.After(1, function()
            cdQueued = false
            if not ns.NaowhReady() then return end
            T.ScanCooldowns()
            if page and page:IsShown() then T.Refresh() end
        end)
    end
end)
