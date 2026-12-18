-- Destroza Crafts - Raid Prep: a packing list for raid consumables and what a
-- raid night costs.
--
-- * Presets (account-wide): "Tank Full", "Tank Budget", ... each character
--   picks one, new characters use the default preset.
-- * Every buff category is a coloured block; "+ Add" picks items for it (more
--   than one per category is fine: a cheaper fallback, for example).
-- * In bags = what this character carries now (bags only, no bank).
-- * Prices: Naowh's AH market price per item. Items without an AH price of
--   their own (Blasted Lands buffs) are priced by the mats you hand in.
local _, ns = ...
local W = ns.W
local D = ns.RaidData

local R = {}
ns.Raid = R

local TAG = "|cffffd200Destroza Raid Prep:|r "
local ROW_H, HEAD_H, GAP = 22, 24, 8
local COL_GAP = 12
local FOOT_H = 58
local MAX_QTY = 999

local page, content, area, footer, topBar
local presetBtn, status
local widgets = {}

-------------------------------------------------------------------------------
-- Saved data: ns.db.raid = { presets = { [name] = { cats = { [cat] = { {id, n}, ... } } } },
--                           default = name, char = { ["Name - Realm"] = name }, ... }
-------------------------------------------------------------------------------
local DEFAULT_NAME = "Raid Night"

local function db()
    local r = ns.db.raid
    if type(r.presets) ~= "table" then r.presets = {} end
    if type(r.char) ~= "table" then r.char = {} end
    if not next(r.presets) then r.presets[DEFAULT_NAME] = { cats = {} } end
    if not (r.default and r.presets[r.default]) then
        r.default = r.presets[DEFAULT_NAME] and DEFAULT_NAME or next(r.presets)
    end
    return r
end

local function CharKey()
    if _G.DestrozaProfiles and DestrozaProfiles.CharKey then return DestrozaProfiles.CharKey() end
    return (UnitName("player") or "?") .. " - " .. (GetRealmName() or "?")
end

local function ActiveName()
    local r = db()
    local own = r.char[CharKey()]
    if own and r.presets[own] then return own end
    return r.default
end

-- Older presets: entries of items the tab moved to another category follow
-- them, and an item that sits in two categories (Phalanx in Health and Armor)
-- keeps only its first entry - it is counted once and shown as covered elsewhere.
local tidied = {}
local function Tidy(p)
    if tidied[p] then return end
    tidied[p] = true
    for id, to in pairs(D.MOVED or {}) do
        for key, list in pairs(p.cats) do
            if key ~= to and D.BY_KEY[to] then
                for i = #list, 1, -1 do
                    if list[i].id == id then
                        local e = table.remove(list, i)
                        p.cats[to] = p.cats[to] or {}
                        table.insert(p.cats[to], e)
                    end
                end
            end
        end
    end
    local seen = {}
    for _, c in ipairs(D.CATS) do
        local list = p.cats[c.key]
        if list then
            for i = #list, 1, -1 do
                local id = list[i].id
                if seen[id] then table.remove(list, i) end
            end
            for _, e in ipairs(list) do seen[e.id] = true end
        end
    end
end

-- Cache of Mau'ari goes along by itself as soon as any Juju is on the list
-- (marked auto, so it leaves again with the last Juju; one added by hand stays).
local function AutoCharm(p)
    local charm, list = D.JUJU_CHARM, nil
    if not (charm and D.BY_KEY.keys) then return end
    local juju, at, atList = false, nil, nil
    for key, l in pairs(p.cats) do
        for i, e in ipairs(l) do
            if D.JUJU[e.id] then juju = true end
            if e.id == charm then at, atList = i, l end
        end
    end
    if juju and not at then
        p.cats.keys = p.cats.keys or {}
        list = p.cats.keys
        list[#list + 1] = { id = charm, n = 1, auto = true }
    elseif not juju and at and atList[at].auto then
        table.remove(atList, at)
    end
end

local function Preset()
    local p = db().presets[ActiveName()]
    if type(p.cats) ~= "table" then p.cats = {} end
    Tidy(p)
    AutoCharm(p)
    return p
end

local function CatList(key)
    local cats = Preset().cats
    cats[key] = cats[key] or {}
    return cats[key]
end

local function SortedNames()
    local t = {}
    for name in pairs(db().presets) do t[#t + 1] = name end
    table.sort(t, function(a, b) return a:lower() < b:lower() end)
    return t
end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

-------------------------------------------------------------------------------
-- Items: which belong to which category (curated list + Naowh's tags)
-------------------------------------------------------------------------------
local members      -- [catKey] = { id, ... }
local function Members(key)
    if members then return members[key] or {} end
    members = {}
    local seen = {}       -- [cat][id]
    local fixed = {}      -- ids a category lists by hand: Naowh's tags don't move them
    local function Put(cat, id)
        if not (cat and id and D.BY_KEY[cat]) then return end
        seen[cat] = seen[cat] or {}
        if seen[cat][id] then return end
        seen[cat][id] = true
        members[cat] = members[cat] or {}
        local m = members[cat]
        m[#m + 1] = id
    end
    for _, c in ipairs(D.CATS) do
        for _, id in ipairs(c.items or {}) do Put(c.key, id); fixed[id] = true end
    end
    local tagCat, kindCat = {}, {}
    for _, c in ipairs(D.CATS) do
        for t in pairs(c.tags or {}) do tagCat[t] = c.key end
        for k in pairs(c.kinds or {}) do kindCat[k] = c.key end
    end
    local nf = ns.Naowh()
    local CI = nf and nf.Professions and nf.Professions.ConsumableItems
    if CI then
        for kind, list in pairs(CI.ITEMS or {}) do
            for _, e in ipairs(list) do
                local id = e[1]
                if id and not fixed[id] then
                    if kindCat[kind] then
                        Put(kindCat[kind], id)
                    else
                        local any = false
                        for i = 2, #e do
                            if tagCat[e[i]] then Put(tagCat[e[i]], id); any = true end
                        end
                        if not any then Put(D.TAG_KINDS[kind] or "special", id) end
                    end
                end
            end
        end
        for _, e in ipairs(CI.POTIONS or {}) do
            if e[1] and not fixed[e[1]] then Put("potion", e[1]) end
        end
        for _, id in ipairs(CI.WEAPON_ITEMS or {}) do if not fixed[id] then Put("weapon", id) end end
        for _, id in ipairs(CI.BANDAGES or {}) do if not fixed[id] then Put("bandage", id) end end
    end
    for id, cats in pairs(D.COVERS) do
        for _, k in ipairs(cats) do Put(k, id) end
    end
    return members[key] or {}
end

-- Elixirs whose effect names +2% crit (Elixir of Sages, of the Whale, ...)
-- join Critical Strike as well. Read from the item's spell text, once per item;
-- a spell not loaded yet is asked for and the page repaints when it arrives.
local critChecked = {}
local CRIT_FROM = { "str", "agi", "int", "spi", "special", "heal", "spell", "mana" }
local function SpellText(spellID)
    if C_Spell and C_Spell.GetSpellDescription then return C_Spell.GetSpellDescription(spellID) end
    if GetSpellDescription then return GetSpellDescription(spellID) end
end
local function CheckCrit(id, home)
    if critChecked[id] or D.COVERS[id] then return end
    local spellID
    if C_Item.GetItemSpell then spellID = select(2, C_Item.GetItemSpell(id)) end
    if not spellID then return end
    local txt = SpellText(spellID)
    if not txt or txt == "" then
        if Spell and Spell.CreateFromSpellID then
            critChecked[id] = "wait"
            pcall(function()
                Spell:CreateFromSpellID(spellID):ContinueOnSpellLoad(function()
                    critChecked[id] = nil
                    CheckCrit(id, home)
                    if R.QueuePaint then R.QueuePaint() end
                end)
            end)
        end
        return
    end
    critChecked[id] = true
    local t = txt:lower()
    if t:find("critical") or t:find("critically") then
        D.COVERS[id] = { home, "crit" }
        local m = members and members.crit
        if m then
            local dup = false
            for _, x in ipairs(m) do if x == id then dup = true end end
            if not dup then m[#m + 1] = id end
        end
    end
end
local function DetectCrit()
    for _, key in ipairs(CRIT_FROM) do
        for _, id in ipairs(Members(key)) do pcall(CheckCrit, id, key) end
    end
end

-- Categories an item fills (its own first)
local function Covers(id, home)
    return D.COVERS[id] or { home }
end
local function CoversCat(id, home, key)
    for _, k in ipairs(Covers(id, home)) do if k == key then return true end end
    return false
end
-- Where the preset holds an item: category key, entry
local function Owner(id)
    for _, c in ipairs(D.CATS) do
        for _, e in ipairs(Preset().cats[c.key] or {}) do
            if e.id == id then return c.key, e end
        end
    end
end
-- Entries of other categories that also fill `key` (shown there as covered)
local function CoveredIn(key)
    local out = {}
    for _, c in ipairs(D.CATS) do
        if c.key ~= key then
            for _, e in ipairs(Preset().cats[c.key] or {}) do
                if CoversCat(e.id, c.key, key) then out[#out + 1] = { e = e, from = c } end
            end
        end
    end
    return out
end
-- Planned crit sources (amount > 0): more than one wastes the extra 2%
local function CritSources()
    local out = {}
    for _, c in ipairs(D.CATS) do
        for _, e in ipairs(Preset().cats[c.key] or {}) do
            if (e.n or 0) > 0 and CoversCat(e.id, c.key, "crit") then out[#out + 1] = e.id end
        end
    end
    return out
end

local function Info(id)
    local name, link, quality, _, minLevel, _, _, _, _, icon = C_Item.GetItemInfo(id)
    if not name then
        local qn, qi = ns.ItemQuick(id)
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        return qn, nil, nil, nil, qi
    end
    return name, link, quality, minLevel, icon
end

local function ColoredName(id)
    local name, _, quality = Info(id)
    if not name then return "|cff888888Item " .. id .. "|r" end
    local hex = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] and ITEM_QUALITY_COLORS[quality].hex
    return (hex or "|cffffffff") .. name .. "|r"
end

-------------------------------------------------------------------------------
-- Prices and counts
-------------------------------------------------------------------------------
local function Market(id)
    local nf = ns.Naowh()
    local p = nf and nf.AuctionPrice and nf.AuctionPrice(id)
    if type(p) == "number" and p > 0 then return p end
end

-- Price of one: copper, how ("ah", "mats", "free") - nil when unknown.
-- For "mats" the third value says how many of the mats have no price.
local function Price(id)
    if D.FREE[id] then return 0, "free" end
    local recipe = D.MADE_FROM[id]
    if recipe then
        local sum, missing = 0, 0
        for _, m in ipairs(recipe) do
            local p = Market(m[1])
            if p then sum = sum + p * m[2] else missing = missing + 1 end
        end
        if missing == #recipe then return nil, "mats", missing end
        -- one turn-in can give several (Winterspring: 3 E'ko -> 3 Juju)
        return math.floor(sum / (recipe.yield or 1) + 0.5), "mats", missing
    end
    local p = Market(id)
    if p then return p, "ah" end
end

local function Have(id)
    return C_Item.GetItemCount(id, false, false) or 0
end

-- How many more you could get with the mats in your bags (turn-ins x what each gives).
local function TurnIns(id)
    local recipe = D.MADE_FROM[id]
    if not recipe then return 0 end
    local best
    for _, m in ipairs(recipe) do
        local n = math.floor(Have(m[1]) / m[2])
        best = best and math.min(best, n) or n
    end
    return (best or 0) * (recipe.yield or 1)
end

-- What to buy for an item priced by one hand-in mat: "Frostmaul E'ko".
-- Several mats (Blasted Lands) show nothing here - the tooltip lists them.
local function MatsHint(id)
    local recipe = D.MADE_FROM[id]
    if not recipe then return nil end
    if #recipe == 1 then
        local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(recipe[1][1])
        return name or ("item " .. recipe[1][1])
    end
    return nil   -- several mats (Blasted Lands): the tooltip lists them
end

-- A small grey note right behind a name (own, smaller font string).
local function PlaceHint(nameFS, hintFS, text)
    if not text then hintFS:SetText(""); hintFS:Hide() return end
    hintFS:SetText("(" .. text .. ")")
    local w = math.min(nameFS:GetStringWidth() or 0, nameFS:GetWidth() or 0)
    hintFS:ClearAllPoints()
    hintFS:SetPoint("LEFT", nameFS, "LEFT", w + 5, -1)
    hintFS:Show()
end

-------------------------------------------------------------------------------
-- Totals
-------------------------------------------------------------------------------
local totals = {}
local function Recalc()
    local t = { cost = 0, buy = 0, lines = 0, packed = 0, unpriced = 0, partial = 0, cat = {} }
    for _, c in ipairs(D.CATS) do
        local sub = 0
        for _, e in ipairs(CatList(c.key)) do
            local n = e.n or 0
            if n > 0 then
                t.lines = t.lines + 1
                local each, how, missing = Price(e.id)
                local have = Have(e.id)
                local mats = (db().countMats and TurnIns(e.id)) or 0
                local short = math.max(0, n - have - mats)
                if short == 0 then t.packed = t.packed + 1 end
                if each then
                    sub = sub + each * n
                    t.buy = t.buy + each * short
                    if how == "mats" and (missing or 0) > 0 then t.partial = t.partial + 1 end
                else
                    t.unpriced = t.unpriced + 1
                end
            end
        end
        t.cat[c.key] = sub
        t.cost = t.cost + sub
    end
    totals = t
    return t
end

-- For the mini view: every planned line of the active preset, in category order.
-- { cat, id, n, have, mats, short, each, how } - covered items are not repeated.
-- target (optional): another of your characters - { key, first, label }.
-- Then its own preset is used, and "have" is its bags + mailbox + what you
-- mailed it since it last opened its mailbox (R.TargetHave).
function R.PresetFor(first)
    local r = db()
    if not first then return ActiveName() end
    local want, realm = first:lower(), GetRealmName and GetRealmName() or ""
    local hit
    for key, name in pairs(r.char) do
        local kf, kr = key:match("^(.-) %- (.*)$")
        if kf and kf:lower() == want and r.presets[name] then
            if kr == realm then return name end
            hit = hit or name
        end
    end
    return hit or r.default
end

function R.TargetHave(target, id)
    local n = 0
    local per = ns.AccountPer and ns.AccountPer(id)
    for _, p in ipairs(per or {}) do
        if p.key == target.key then n = p.bags + p.mail; break end
    end
    if R.SentTo then n = n + R.SentTo(target.first, id) end
    return n
end

function R.Lines(target)
    local out = {}
    local preset = target and db().presets[R.PresetFor(target.first)] or Preset()
    if type(preset.cats) ~= "table" then preset.cats = {} end
    Tidy(preset)
    AutoCharm(preset)
    local function HaveOf(id) if target then return R.TargetHave(target, id) end return Have(id) end
    local function Mats(id)
        local recipe = D.MADE_FROM[id]
        if not recipe then return 0 end
        local best
        for _, m in ipairs(recipe) do
            local k = math.floor(HaveOf(m[1]) / m[2])
            best = best and math.min(best, k) or k
        end
        return (best or 0) * (recipe.yield or 1)
    end
    for _, c in ipairs(D.CATS) do
        for _, e in ipairs(preset.cats[c.key] or {}) do
            local n = e.n or 0
            if n > 0 then
                local have = HaveOf(e.id)
                local mats = (db().countMats and Mats(e.id)) or 0
                local each, how = Price(e.id)
                out[#out + 1] = { cat = c, id = e.id, n = n, have = have, mats = mats,
                    short = math.max(0, n - have - mats), each = each, how = how }
            end
        end
    end
    return out
end
R.ActiveName = ActiveName
R.Totals = function() return Recalc() end
R.ColoredName = ColoredName
R.Info = Info
R.Have = Have
R.DB = db

-- Missing lines onto Naowh's Shopping List. What your other characters hold
-- (bags, banks, mail) is not bought again - fetch it. Hand-in buffs (Blasted
-- Lands, Jujus) put their mats on the list instead.
function R.Shop(target)
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    if not (shop and shop.AddItem) then print(TAG .. "Naowh's Shopping List is not available.") return end
    local want, fetch = {}, 0
    for _, l in ipairs(R.Lines(target)) do
        if l.short > 0 and l.how ~= "free" then
            local acct = ns.AccountCount and ns.AccountCount(l.id)
            local elsewhere = acct and math.max(0, acct - l.have) or 0
            local buy = math.max(0, l.short - elsewhere)
            fetch = fetch + (l.short - buy)
            local recipe = D.MADE_FROM[l.id]
            if recipe and buy > 0 then
                local turns = math.ceil(buy / (recipe.yield or 1))
                for _, m in ipairs(recipe) do want[m[1]] = (want[m[1]] or 0) + turns * m[2] end
            elseif buy > 0 then
                want[l.id] = (want[l.id] or 0) + buy
            end
        end
    end
    -- hand-in mats in your bags: already counted when "Count hand-in mats as packed" is on
    local isMat = {}
    if not db().countMats then
        for _, r in pairs(D.MADE_FROM) do for _, m in ipairs(r) do isMat[m[1]] = true end end
    end
    local lines = 0
    for id, n in pairs(want) do
        if isMat[id] then n = math.max(0, n - (target and R.TargetHave(target, id) or Have(id))) end
        if n > 0 then shop.AddItem(id, n); lines = lines + 1 end
    end
    if lines > 0 then
        print(TAG .. ("%d lines added to Naowh's Shopping List."):format(lines))
    elseif fetch == 0 then
        print(TAG .. "nothing to buy - you have it all.")
    end
    if fetch > 0 then
        print(TAG .. ("%d more are on your other characters, banks or mail - fetch them instead of buying."):format(fetch))
    end
end

-- One item onto Naowh's Shopping List (mini view, right-click). Hand-in buffs
-- (Blasted Lands, Jujus) put their mats on the list instead.
function R.ShopItem(id, n)
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    if not (shop and shop.AddItem) then print(TAG .. "Naowh's Shopping List is not available.") return end
    if not n or n <= 0 then return end
    local recipe = D.MADE_FROM[id]
    local name = ColoredName(id)
    if recipe then
        local turns = math.ceil(n / (recipe.yield or 1))
        for _, m in ipairs(recipe) do shop.AddItem(m[1], turns * m[2]) end
        print(TAG .. ("mats for %dx %s added to Naowh's Shopping List."):format(n, name))
    else
        shop.AddItem(id, n)
        print(TAG .. ("%dx %s added to Naowh's Shopping List."):format(n, name))
    end
end

-------------------------------------------------------------------------------
-- Name prompt (new / copy / rename preset)
-------------------------------------------------------------------------------
local ask
local function Ask(title, text, value, onOk)
    if not ask then
        ask = CreateFrame("Frame", "DestrozaRaidPrepAsk", UIParent)
        ask:SetSize(320, 118)
        ask:SetPoint("CENTER", 0, 120)
        ask:SetFrameStrata("DIALOG")
        ask:SetToplevel(true)
        ask:EnableMouse(true)
        W.Skin(ask, 0.97, 0.15)
        tinsert(UISpecialFrames, "DestrozaRaidPrepAsk")
        ask.title = W.Text(ask, 13, 1)
        ask.title:SetPoint("TOPLEFT", 12, -10)
        ask.info = W.Text(ask, 11, 0.75)
        ask.info:SetPoint("TOPLEFT", 12, -30)
        ask.info:SetPoint("RIGHT", -12, 0)
        local box = CreateFrame("EditBox", nil, ask)
        box:SetSize(296, 22)
        box:SetPoint("TOPLEFT", 12, -50)
        box:SetAutoFocus(false)
        box:SetMaxLetters(40)
        box:SetFont(W.FontPath(), 12, "")
        box:SetTextColor(1, 1, 1, 1)
        box:SetTextInsets(8, 8, 0, 0)
        W.Skin(box, 0.6, 0.15, 0.03, 0.025, 0.02)
        ask.box = box
        local function Ok()
            local v = strtrim(box:GetText() or "")
            if v == "" then return end
            local f = ask.onOk
            ask:Hide()
            if f then f(v) end
        end
        box:SetScript("OnEnterPressed", Ok)
        box:SetScript("OnEscapePressed", function() ask:Hide() end)
        local ok = W.Button(ask, "OK", 90, 22, Ok)
        ok:SetPoint("BOTTOMRIGHT", -12, 10)
        ask.ok = ok
        local cancel = W.Button(ask, "Cancel", 90, 22, function() ask:Hide() end)
        cancel:SetPoint("RIGHT", ok, "LEFT", -6, 0)
    end
    ask.title:SetText(title)
    ask.info:SetText(text or "")
    ask.box:SetText(value or "")
    ask.onOk = onOk
    ask:Show()
    ask.box:SetFocus()
    ask.box:HighlightText()
end

-------------------------------------------------------------------------------
-- Item picker: search + list of a category's items, drop slot for any item
-------------------------------------------------------------------------------
local picker
local PICK_LINES, PICK_H = 24, 22

local function AddItem(catKey, id, n)
    if not (catKey and id) then return end
    local list = CatList(catKey)
    local where = Owner(id)
    if where then
        if where ~= catKey then
            print(TAG .. ColoredName(id) .. " is in " .. D.BY_KEY[where].name .. " already - it counts there once and covers " .. D.BY_KEY[catKey].name .. " too.")
        end
        return false
    end
    list[#list + 1] = { id = id, n = n or 1 }
    return true
end

local PaintPicker
local function PickerRows()
    local cat = picker.cat
    local words = W.SearchWords(picker.search:GetText() or "")
    local added = {}
    for _, c in ipairs(D.CATS) do
        for _, e in ipairs(Preset().cats[c.key] or {}) do added[e.id] = c.key end
    end
    local out = {}
    for i, id in ipairs(Members(cat.key)) do
        local name, _, _, minLevel = Info(id)
        local score = W.SearchMatch(words, W.SearchPrep(name or ""))
        if score then
            out[#out + 1] = { id = id, name = name or "", lvl = minLevel or 0, order = i, added = added[id], score = score }
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.lvl ~= b.lvl then return a.lvl > b.lvl end
        return a.order < b.order
    end)
    return out
end

local function BuildPicker()
    picker = CreateFrame("Frame", "DestrozaRaidPrepPicker", UIParent)
    picker:SetSize(400, 60 + PICK_LINES * PICK_H + 52)
    picker:SetFrameStrata("DIALOG")
    picker:SetToplevel(true)
    picker:EnableMouse(true)
    picker:SetClampedToScreen(true)
    W.Skin(picker, 0.97, 0.15)
    tinsert(UISpecialFrames, "DestrozaRaidPrepPicker")
    W.CloseOnOutsideClick(picker)

    picker.bar = picker:CreateTexture(nil, "ARTWORK")
    picker.bar:SetPoint("TOPLEFT", 1, -1)
    picker.bar:SetPoint("TOPRIGHT", -1, -1)
    picker.bar:SetHeight(3)
    picker.title = W.Text(picker, 13, 1)
    picker.title:SetPoint("TOPLEFT", 12, -12)
    local close = CreateFrame("Button", nil, picker)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -6, -8)
    close.t = W.Text(close, 14, 0.6)
    close.t:SetPoint("CENTER")
    close.t:SetText("x")
    close:SetScript("OnClick", function() picker:Hide() end)

    local search = CreateFrame("EditBox", nil, picker)
    search:SetSize(376, 22)
    search:SetPoint("TOPLEFT", 12, -32)
    search:SetAutoFocus(false)
    search:SetFont(W.FontPath(), 11, "")
    search:SetTextColor(1, 1, 1, 1)
    search:SetTextInsets(8, 8, 0, 0)
    W.Skin(search, 0.6, 0.15, 0.03, 0.025, 0.02)
    local hint = W.Text(search, 11, 0.4)
    hint:SetPoint("LEFT", 8, 0)
    hint:SetText("Search items...")
    search:SetScript("OnTextChanged", function(self)
        hint:SetShown((self:GetText() or "") == "" and not self:HasFocus())
        picker.offset = 0
        PaintPicker()
    end)
    search:SetScript("OnEditFocusGained", function() hint:Hide() end)
    search:SetScript("OnEditFocusLost", function(self) hint:SetShown((self:GetText() or "") == "") end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    picker.search, picker.hint = search, hint

    picker.lines = {}
    for i = 1, PICK_LINES do
        local l = CreateFrame("Button", nil, picker)
        l:SetHeight(PICK_H)
        l:SetPoint("TOPLEFT", 8, -60 - (i - 1) * PICK_H)
        l:SetPoint("RIGHT", picker, "RIGHT", -8, 0)
        l.hl = l:CreateTexture(nil, "BACKGROUND")
        l.hl:SetAllPoints()
        l.icon = l:CreateTexture(nil, "ARTWORK")
        l.icon:SetSize(18, 18)
        l.icon:SetPoint("LEFT", 4, 0)
        l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        l.price = W.Text(l, 11, 1)
        l.price:SetPoint("RIGHT", -4, 0)
        l.price:SetJustifyH("RIGHT")
        l.price:SetWidth(78)
        l.have = W.Text(l, 10, 0.6)
        l.have:SetPoint("RIGHT", l.price, "LEFT", -6, 0)
        l.have:SetJustifyH("RIGHT")
        l.have:SetWidth(54)
        l.name = W.Text(l, 11, 1)
        l.name:SetPoint("LEFT", l.icon, "RIGHT", 6, 0)
        l.name:SetPoint("RIGHT", l.have, "LEFT", -6, 0)
        l.hint = W.Text(l, 9, 0.5)
        l:SetScript("OnEnter", function(self)
            if not self.id then return end
            local r, g, b = W.Accent()
            self.hl:SetColorTexture(r, g, b, 0.2)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.id)
            if self.added then
                GameTooltip:AddLine("Already in this preset (" .. D.BY_KEY[self.added].name .. ")", 0.6, 0.9, 1)
            else
                GameTooltip:AddLine("Click: add to the list", 0.6, 0.9, 1)
            end
            local cov = D.COVERS[self.id]
            if cov then
                local names = {}
                for _, k in ipairs(cov) do names[#names + 1] = D.BY_KEY[k] and D.BY_KEY[k].name or k end
                GameTooltip:AddLine("Fills: " .. table.concat(names, " + ") .. " (counted once)", 0.85, 0.85, 0.85, true)
            end
            GameTooltip:Show()
        end)
        l:SetScript("OnLeave", function(self) self.hl:SetColorTexture(0, 0, 0, 0); GameTooltip:Hide() end)
        l:SetScript("OnClick", function(self)
            if not self.id then return end
            if IsModifiedClick("CHATLINK") then
                local link = select(2, C_Item.GetItemInfo(self.id))
                if link then ChatEdit_InsertLink(link) end
                return
            end
            AddItem(picker.cat.key, self.id, 1)
            R.Refresh()
            PaintPicker()
        end)
        picker.lines[i] = l
    end
    picker:EnableMouseWheel(true)
    picker:SetScript("OnMouseWheel", function(_, d)
        local max = math.max(0, #(picker.rows or {}) - PICK_LINES)
        picker.offset = math.max(0, math.min(max, (picker.offset or 0) - d * 3))
        PaintPicker()
    end)

    picker.empty = W.Text(picker, 11, 0.55)
    picker.empty:SetPoint("TOPLEFT", 16, -68)
    picker.empty:SetPoint("RIGHT", -16, 0)
    picker.empty:SetWordWrap(true)

    -- Drop slot: any item from your bags joins this category
    local drop = CreateFrame("Button", nil, picker)
    drop:SetHeight(36)
    drop:SetPoint("BOTTOMLEFT", 8, 8)
    drop:SetPoint("BOTTOMRIGHT", -8, 8)
    W.Skin(drop, 0.5, 0.2, 0.03, 0.025, 0.02)
    drop.t = W.Text(drop, 11, 0.7)
    drop.t:SetPoint("CENTER")
    drop.t:SetJustifyH("CENTER")
    drop.t:SetText("Drag any item from your bags here to add it")
    local function Take()
        local kind, id = GetCursorInfo()
        if kind ~= "item" or not id then return end
        ClearCursor()
        if AddItem(picker.cat.key, id, 1) then
            print(TAG .. ColoredName(id) .. " added to " .. picker.cat.name .. ".")
        end
        R.Refresh()
        PaintPicker()
    end
    drop:SetScript("OnReceiveDrag", Take)
    drop:SetScript("OnClick", Take)
    drop:SetScript("OnEnter", function(self)
        local r, g, b = W.Accent(); W.SetBorder(self, r, g, b, 0.9)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Add any item", 1, 1, 1)
        GameTooltip:AddLine("For something this category doesn't list: pick it up in your bags and drop it here.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    drop:SetScript("OnLeave", function(self) W.SetBorder(self, 1, 1, 1, 0.2); GameTooltip:Hide() end)
    picker:Hide()
end

PaintPicker = function()
    if not (picker and picker:IsShown() and picker.cat) then return end
    local rows = PickerRows()
    picker.rows = rows
    local off = picker.offset or 0
    for i, l in ipairs(picker.lines) do
        local r = rows[i + off]
        l.id = r and r.id
        l.added = r and r.added
        if r then
            local _, _, _, _, icon = Info(r.id)
            l.icon:SetTexture(icon or 134400)
            local nm = ColoredName(r.id)
            if r.lvl and r.lvl > 1 then nm = nm .. " |cff777777" .. r.lvl .. "|r" end
            l.name:SetText(nm)
            PlaceHint(l.name, l.hint, MatsHint(r.id))
            l:SetAlpha(r.added and 0.45 or 1)
            local have = Have(r.id)
            if r.added and r.added ~= picker.cat.key then
                l.have:SetText("|cff888888in " .. D.BY_KEY[r.added].name .. "|r")
            else
                l.have:SetText(have > 0 and ("|cff50e050" .. have .. "|r in bags") or "")
            end
            local each, how = Price(r.id)
            if how == "free" then
                l.price:SetText("|cff9d9d9dfree|r")
            else
                l.price:SetText(each and ns.Money(each) or "|cff777777no price|r")
            end
            l:Show()
        else
            l:Hide()
        end
    end
    if #rows == 0 then
        picker.empty:SetText((picker.search:GetText() or "") ~= ""
            and "Nothing matches your search."
            or "No items known for this category yet. Drag an item from your bags into the slot below.")
        picker.empty:Show()
    else
        picker.empty:Hide()
    end
end

local function OpenPicker(cat, anchor)
    if not picker then BuildPicker() end
    DetectCrit()
    picker.cat = cat
    picker.offset = 0
    picker.title:SetText("Add to " .. cat.name)
    picker.bar:SetColorTexture(cat.color[1], cat.color[2], cat.color[3], 0.9)
    picker.search:SetText("")
    picker.hint:Show()
    picker:ClearAllPoints()
    picker:SetPoint("TOPLEFT", anchor, "BOTTOMRIGHT", 4, 0)
    picker:Show()
    PaintPicker()
end

-------------------------------------------------------------------------------
-- Preset menu
-------------------------------------------------------------------------------
local function SetActive(name)
    db().char[CharKey()] = name
    R.Refresh()
end


-------------------------------------------------------------------------------
-- Import / export: "DRP1:" + presets joined by "|"
--   preset = name;cat=id*n,id*n;cat=...   (name with %XX for % ; | = , * : and spaces)
-------------------------------------------------------------------------------
local CODE_PREFIX = "DRP1:"
local function Esc(t) return (t:gsub("[%%;|=,%*:%s]", function(c) return ("%%%02X"):format(c:byte()) end)) end
local function Unesc(t) return (t:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function EncodePreset(name, p)
    local parts = { Esc(name) }
    for _, c in ipairs(D.CATS) do
        local list = p.cats and p.cats[c.key]
        if list and #list > 0 then
            local es = {}
            for _, e in ipairs(list) do es[#es + 1] = e.id .. "*" .. (e.n or 0) end
            parts[#parts + 1] = c.key .. "=" .. table.concat(es, ",")
        end
    end
    return table.concat(parts, ";")
end

function R.Export(names)
    local out = {}
    for _, name in ipairs(names) do
        local p = db().presets[name]
        if p then out[#out + 1] = EncodePreset(name, p) end
    end
    return CODE_PREFIX .. table.concat(out, "|")
end

-- -> { { name = , cats = {} }, ... } or nil, error
function R.Decode(text)
    text = strtrim(text or ""):gsub("%s+", "")
    if text:sub(1, #CODE_PREFIX) ~= CODE_PREFIX then return nil, "This is not a Raid Prep code (it starts with " .. CODE_PREFIX .. ")." end
    local list = {}
    for chunk in text:sub(#CODE_PREFIX + 1):gmatch("[^|]+") do
        local fields = {}
        for f in chunk:gmatch("[^;]+") do fields[#fields + 1] = f end
        local name = fields[1] and Unesc(fields[1])
        if name and name ~= "" then
            local p = { name = name, cats = {} }
            for i = 2, #fields do
                local key, rest = fields[i]:match("^(%w+)=(.*)$")
                if key then
                    if not D.BY_KEY[key] then key = "special" end
                    p.cats[key] = p.cats[key] or {}
                    for id, n in rest:gmatch("(%d+)%*(%d+)") do
                        table.insert(p.cats[key], { id = tonumber(id), n = math.min(MAX_QTY, tonumber(n)) })
                    end
                end
            end
            list[#list + 1] = p
        end
    end
    if #list == 0 then return nil, "The code holds no preset." end
    return list
end

local function FreeName(name)
    local presets = db().presets
    if not presets[name] then return name end
    local i = 2
    while presets[name .. " (" .. i .. ")"] do i = i + 1 end
    return name .. " (" .. i .. ")"
end

-- Imports one after the other; a name that exists asks for a new one.
local function ImportList(list, i, done)
    i, done = i or 1, done or {}
    local p = list[i]
    if not p then
        if #done > 0 then
            SetActive(done[#done])
            print(TAG .. ("Imported %d preset%s: %s"):format(#done, #done == 1 and "" or "s", table.concat(done, ", ")))
        end
        return
    end
    local function Store(name)
        if db().presets[name] then
            print(TAG .. "A preset named " .. name .. " exists already.")
            return ImportList(list, i, done)
        end
        db().presets[name] = { cats = p.cats }
        tidied[db().presets[name]] = nil
        done[#done + 1] = name
        ImportList(list, i + 1, done)
    end
    if db().presets[p.name] then
        Ask("Import preset", p.name .. " exists already. Name for the imported preset:", FreeName(p.name), Store)
    else
        Store(p.name)
    end
end

-- Text window for codes (export: read and copy; import: paste)
local codeWin
local function CodeWindow(title, info, text, onOk)
    if not codeWin then
        local f = CreateFrame("Frame", "DestrozaRaidPrepCode", UIParent)
        f:SetSize(460, 240)
        f:SetPoint("CENTER", 0, 80)
        f:SetFrameStrata("DIALOG")
        f:SetToplevel(true)
        f:EnableMouse(true)
        W.Skin(f, 0.97, 0.15)
        tinsert(UISpecialFrames, "DestrozaRaidPrepCode")
        f.title = W.Text(f, 13, 1)
        f.title:SetPoint("TOPLEFT", 12, -10)
        f.info = W.Text(f, 11, 0.75)
        f.info:SetPoint("TOPLEFT", 12, -30)
        f.info:SetPoint("RIGHT", -12, 0)
        f.info:SetWordWrap(true)
        local holder = CreateFrame("Frame", nil, f)
        holder:SetPoint("TOPLEFT", 12, -52)
        holder:SetPoint("BOTTOMRIGHT", -12, 42)
        W.Skin(holder, 0.6, 0.15, 0.03, 0.025, 0.02)
        local sf = CreateFrame("ScrollFrame", nil, holder)
        sf:SetPoint("TOPLEFT", 6, -6)
        sf:SetPoint("BOTTOMRIGHT", -6, 6)
        local box = CreateFrame("EditBox", nil, sf)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFont(W.FontPath(), 11, "")
        box:SetTextColor(1, 1, 1, 1)
        box:SetWidth(420)
        box:SetScript("OnEscapePressed", function() f:Hide() end)
        sf:SetScrollChild(box)
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(self, d)
            local max = math.max(0, box:GetHeight() - self:GetHeight())
            self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * 30)))
        end)
        holder:EnableMouse(true)
        holder:SetScript("OnMouseDown", function() box:SetFocus() end)
        f.box = box
        f.ok = W.Button(f, "Import", 90, 22, function()
            local cb = f.onOk
            local t = box:GetText()
            f:Hide()
            if cb then cb(t) end
        end)
        f.ok:SetPoint("BOTTOMRIGHT", -12, 10)
        f.close = W.Button(f, "Close", 90, 22, function() f:Hide() end)
        f.close:SetPoint("RIGHT", f.ok, "LEFT", -6, 0)
        codeWin = f
    end
    local f = codeWin
    f.title:SetText(title)
    f.info:SetText(info or "")
    f.onOk = onOk
    f.ok:SetShown(onOk and true or false)
    f.close.text:SetText(onOk and "Cancel" or "Close")
    f.close:ClearAllPoints()
    if onOk then f.close:SetPoint("RIGHT", f.ok, "LEFT", -6, 0) else f.close:SetPoint("BOTTOMRIGHT", -12, 10) end
    f.box:SetText(text or "")
    f:Show()
    f.box:SetFocus()
    f.box:HighlightText()
end

local function ExportDialog(names, label)
    CodeWindow("Export " .. label, "Ctrl+A, Ctrl+C to copy. Import it in Raid Prep (Presets > Import...) on any account.",
        R.Export(names))
end

local function ImportDialog()
    CodeWindow("Import presets", "Paste a Raid Prep code (Ctrl+V). It can hold one preset or several.", "", function(text)
        local list, err = R.Decode(text)
        if not list then print(TAG .. err) return end
        ImportList(list)
    end)
end

local function PresetMenu()
    local r = db()
    local active = ActiveName()
    local items = {}
    for _, name in ipairs(SortedNames()) do
        local mark = name == active and "|cff50e050>|r " or "   "
        local tag = name == r.default and " |cff777777(default)|r" or ""
        items[#items + 1] = { text = mark .. name .. tag, func = function() SetActive(name) end,
            tip = name == active and "This character uses this preset." or "Use this preset on this character." }
    end
    items[#items + 1] = { text = "|cff777777----------------|r", disabled = true, func = function() end }
    items[#items + 1] = { text = "New preset...", tip = "An empty preset.", func = function()
        Ask("New preset", "Name of the new preset:", "", function(v)
            if r.presets[v] then print(TAG .. "A preset named " .. v .. " exists already.") return end
            r.presets[v] = { cats = {} }
            SetActive(v)
        end)
    end }
    items[#items + 1] = { text = "Copy " .. active .. "...", tip = "A copy with the same items and amounts - e.g. for a budget version.", func = function()
        Ask("Copy preset", "Name for the copy of " .. active .. ":", active .. " (copy)", function(v)
            if r.presets[v] then print(TAG .. "A preset named " .. v .. " exists already.") return end
            r.presets[v] = Copy(r.presets[active])
            SetActive(v)
        end)
    end }
    items[#items + 1] = { text = "Rename " .. active .. "...", func = function()
        Ask("Rename preset", "New name for " .. active .. ":", active, function(v)
            if v == active then return end
            if r.presets[v] then print(TAG .. "A preset named " .. v .. " exists already.") return end
            r.presets[v] = r.presets[active]
            r.presets[active] = nil
            if r.default == active then r.default = v end
            for k, name in pairs(r.char) do if name == active then r.char[k] = v end end
            R.Refresh()
        end)
    end }
    items[#items + 1] = { text = "Use " .. active .. " as default", disabled = r.default == active,
        tip = "Characters without an own choice (and new ones) use the default preset.",
        func = function() r.default = active; R.Refresh() end }
    local count = 0
    for _ in pairs(r.presets) do count = count + 1 end
    items[#items + 1] = { text = "|cffff6060Delete " .. active .. "|r", disabled = count <= 1,
        tip = count <= 1 and "The last preset can't be deleted." or "Characters using it go back to the default preset.",
        func = function()
            r.presets[active] = nil
            for k, name in pairs(r.char) do if name == active then r.char[k] = nil end end
            if r.default == active then r.default = SortedNames()[1] end
            R.Refresh()
        end }
    items[#items + 1] = { text = "|cff777777----------------|r", disabled = true, func = function() end }
    items[#items + 1] = { text = "Export " .. active .. "...", tip = "A code to copy - share it or keep it as a backup.",
        func = function() ExportDialog({ active }, active) end }
    items[#items + 1] = { text = "Export all presets...", tip = "One code with every preset (" .. count .. ").",
        func = function() ExportDialog(SortedNames(), "all presets") end }
    items[#items + 1] = { text = "Import...", tip = "Paste a Raid Prep code. A name that exists already asks for a new one.",
        func = ImportDialog }
    W.OpenMenu("Presets (account-wide)", items)
end

-------------------------------------------------------------------------------
-- The list: two columns of coloured category blocks
-------------------------------------------------------------------------------
local heads, rows = {}, {}
local colHeads = {}

-- column layout inside one column of width w
local COLS = {
    { key = "qty",   w = 76,  title = "Qty" },
    { key = "bags",  w = 64,  title = "In bags" },
    { key = "acct",  w = 56,  title = "Account" },
    { key = "each",  w = 78,  title = "Each" },
    { key = "total", w = 84,  title = "Total" },
}

local function RowTooltip(row)
    local e = row.e
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(e.id)
    GameTooltip:AddLine(" ")
    local c = row.cat.color
    GameTooltip:AddDoubleLine("Raid Prep", row.cat.name, 1, 0.82, 0, c[1], c[2], c[3])
    if row.from then
        GameTooltip:AddLine("Counted once, in " .. row.from.name .. " - change the amount there.", 0.85, 0.85, 0.85, true)
    end
    local cov = D.COVERS[e.id]
    if cov then
        local names = {}
        for _, k in ipairs(cov) do names[#names + 1] = D.BY_KEY[k] and D.BY_KEY[k].name or k end
        GameTooltip:AddLine("Fills: " .. table.concat(names, " + "), 0.85, 0.85, 0.85, true)
    end
    if ns.AccountTooltip then ns.AccountTooltip(GameTooltip, e.id) end
    local each, how, missing = Price(e.id)
    local n = e.n or 0
    if how == "free" then
        GameTooltip:AddDoubleLine("Price", "free - " .. D.FREE[e.id], 1, 1, 1, 0.7, 0.7, 0.7)
    elseif how == "mats" then
        local recipe = D.MADE_FROM[e.id]
        local yield = recipe.yield or 1
        GameTooltip:AddLine(yield > 1
            and ("No AH price of its own - priced by the hand-in mats (one turn-in gives %d):"):format(yield)
            or "No AH price of its own - priced by the hand-in mats:", 0.85, 0.85, 0.85, true)
        for _, m in ipairs(recipe) do
            local p = Market(m[1])
            GameTooltip:AddDoubleLine(("  %dx %s  |cff888888(%d in bags)|r"):format(m[2], ColoredName(m[1]), Have(m[1])),
                p and ns.Money(p * m[2]) or "|cff777777no price|r", 1, 1, 1, 1, 1, 1)
        end
        if (missing or 0) > 0 then GameTooltip:AddLine("Some mats have no AH price - the price is too low.", 1, 0.6, 0.2, true) end
        local ti = TurnIns(e.id)
        if ti > 0 then GameTooltip:AddLine(("Your mats in the bags are good for %d more."):format(ti), 0.4, 1, 0.4) end
    elseif each then
        GameTooltip:AddDoubleLine("Naowh market price", ns.Money(each), 1, 1, 1, 1, 1, 1)
    else
        GameTooltip:AddLine("No AH price in Naowh's scan - not counted in the total.", 1, 0.6, 0.2, true)
    end
    if each and n > 0 then
        GameTooltip:AddDoubleLine(("%d per raid night"):format(n), ns.Money(each * n), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Shift-click: link   Right-click: options", 0.55, 0.55, 0.55)
    GameTooltip:Show()
end

local function SetQty(e, n)
    n = math.max(0, math.min(MAX_QTY, math.floor(tonumber(n) or 0)))
    e.n = n
    R.Refresh()
end

local function RowMenu(row)
    local e, list = row.e, CatList((row.from or row.cat).key)
    local idx
    for i, x in ipairs(list) do if x == e then idx = i end end
    if not idx then return end
    local link = select(2, C_Item.GetItemInfo(e.id))
    W.OpenMenu(ColoredName(e.id), {
        { text = "Move up", disabled = idx == 1, func = function()
            list[idx], list[idx - 1] = list[idx - 1], list[idx]; R.Refresh() end },
        { text = "Move down", disabled = idx == #list, func = function()
            list[idx], list[idx + 1] = list[idx + 1], list[idx]; R.Refresh() end },
        { text = "Link in chat", disabled = not link, func = function() ChatEdit_InsertLink(link) end },
        { text = "|cffff6060Remove|r", func = function() table.remove(list, idx); R.Refresh() end },
    })
end

local function QtyButton(parent, label, delta)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    W.Skin(b, 0.6, 0.15, 0.03, 0.025, 0.02)
    b.t = W.Text(b, 12, 0.8)
    b.t:SetPoint("CENTER", 0, 1)
    b.t:SetJustifyH("CENTER")
    b.t:SetText(label)
    b:SetScript("OnEnter", function(self) local r, g, bl = W.Accent(); W.SetBorder(self, r, g, bl, 0.9) end)
    b:SetScript("OnLeave", function(self) W.SetBorder(self, 1, 1, 1, 0.15) end)
    b:SetScript("OnClick", function(self)
        local row = self:GetParent()
        if not row.e then return end
        local step = IsShiftKeyDown() and 5 or 1
        SetQty(row.e, (row.e.n or 0) + delta * step)
    end)
    return b
end

local function NewRow()
    local row = CreateFrame("Button", nil, content)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetPoint("TOPLEFT")
    row.bar:SetPoint("BOTTOMLEFT")
    row.bar:SetWidth(3)
    row.total = W.Text(row, 11, 1)
    row.total:SetPoint("RIGHT", -6, 0)
    row.total:SetWidth(COLS[5].w)
    row.total:SetJustifyH("RIGHT")
    row.each = W.Text(row, 11, 0.8)
    row.each:SetPoint("RIGHT", row.total, "LEFT", -6, 0)
    row.each:SetWidth(COLS[4].w)
    row.acct = W.Text(row, 11, 1)
    row.acct:SetPoint("RIGHT", row.each, "LEFT", -6, 0)
    row.acct:SetWidth(COLS[3].w)
    row.acct:SetJustifyH("CENTER")
    row.each:SetJustifyH("RIGHT")
    row.bags = W.Text(row, 11, 1)
    row.bags:SetPoint("RIGHT", row.acct, "LEFT", -6, 0)
    row.bags:SetWidth(COLS[2].w)
    row.bags:SetJustifyH("CENTER")

    -- amount first (far left): - [n] +
    row.minus = QtyButton(row, "-", -1)
    row.minus:SetPoint("LEFT", 8, 0)
    local box = CreateFrame("EditBox", nil, row)
    box:SetSize(32, 18)
    box:SetPoint("LEFT", row.minus, "RIGHT", 2, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetFont(W.FontPath(), 11, "")
    box:SetJustifyH("CENTER")
    box:SetTextColor(1, 1, 1, 1)
    W.Skin(box, 0.5, 0.1, 0, 0, 0)
    local function Commit(self)
        local row2 = self:GetParent()
        if row2.e and tonumber(self:GetText()) ~= row2.e.n then SetQty(row2.e, self:GetText()) end
    end
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        local row2 = self:GetParent()
        self:SetText(tostring(row2.e and row2.e.n or 0))
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", Commit)
    row.qty = box
    row.plus = QtyButton(row, "+", 1)
    row.plus:SetPoint("LEFT", box, "RIGHT", 2, 0)
    -- covered rows (item counted in another category): a label instead of - n +
    row.cov = W.Text(row, 10, 0.55)
    row.cov:SetPoint("LEFT", 10, 0)
    row.cov:SetWidth(70)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", row.plus, "RIGHT", 8, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    row.name = W.Text(row, 11, 1)
    row.hint = W.Text(row, 9, 0.5)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.bags, "LEFT", -8, 0)

    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(self.cat.color[1], self.cat.color[2], self.cat.color[3], 0.22)
        RowTooltip(self)
    end)
    row:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(self.cat.color[1], self.cat.color[2], self.cat.color[3], self.tint or 0.08)
        GameTooltip:Hide()
    end)
    row:SetScript("OnClick", function(self, button)
        if not self.e or W.JustClosed(button) then return end
        if button == "RightButton" then return RowMenu(self) end
        if IsModifiedClick("CHATLINK") then
            local link = select(2, C_Item.GetItemInfo(self.e.id))
            if link then ChatEdit_InsertLink(link) end
        end
    end)
    return row
end

local function NewHead()
    local h = CreateFrame("Frame", nil, content)
    h:SetHeight(HEAD_H)
    h.bg = h:CreateTexture(nil, "BACKGROUND")
    h.bg:SetAllPoints()
    h.bar = h:CreateTexture(nil, "ARTWORK")
    h.bar:SetPoint("TOPLEFT")
    h.bar:SetPoint("BOTTOMLEFT")
    h.bar:SetWidth(3)
    h.title = W.Text(h, 12, 1)
    h.title:SetPoint("LEFT", 10, 0)
    h.note = W.Text(h, 10, 0.45)
    h.note:SetPoint("LEFT", h.title, "RIGHT", 8, -1)
    h.add = W.Button(h, "+ Add", 58, 18, function(self) OpenPicker(self:GetParent().cat, self) end,
        "Pick items for this category. More than one is fine - e.g. a cheaper fallback.")
    h.add:SetPoint("RIGHT", -4, 0)
    h.sub = W.Text(h, 11, 1)
    h.sub:SetPoint("RIGHT", h.add, "LEFT", -10, 0)
    h.sub:SetJustifyH("RIGHT")
    h.empty = W.Text(h, 10, 0.35)
    h.empty:SetPoint("RIGHT", h.sub, "LEFT", -8, 0)
    return h
end

local function ColumnHead(i)
    local f = colHeads[i]
    if f then return f end
    f = CreateFrame("Frame", nil, content)
    f:SetHeight(18)
    f.qty = W.Text(f, 10, W.SECTION_A)
    f.qty:SetPoint("LEFT", 8, 0)
    f.qty:SetWidth(74)
    f.qty:SetJustifyH("CENTER")
    f.qty:SetText("QTY")
    f.item = W.Text(f, 10, W.SECTION_A)
    f.item:SetPoint("LEFT", 92, 0)
    f.item:SetText(i == 1 and "BUFFS" or "COMBAT")
    local x = -6
    f.cols = {}
    for k = #COLS, 2, -1 do       -- COLS[1] (Qty) sits on the left
        local c = COLS[k]
        local t = W.Text(f, 10, W.SECTION_A)
        t:SetPoint("RIGHT", f, "RIGHT", x, 0)
        t:SetWidth(c.w)
        t:SetJustifyH((c.key == "qty" or c.key == "bags" or c.key == "acct") and "CENTER" or "RIGHT")
        t:SetText(c.title:upper())
        x = x - c.w - 6
    end
    colHeads[i] = f
    return f
end

local function BagsText(e)
    local n = e.n or 0
    local have = Have(e.id)
    local mats = db().countMats and TurnIns(e.id) or 0
    if n == 0 then
        return have > 0 and ("|cff888888" .. have .. "|r") or "|cff555555-|r", 0.04
    end
    if have >= n then return ("|cff50e050%d/%d|r"):format(have, n), 0.08 end
    -- Blasted Lands: turn-ins your mats are good for, in grey behind
    local extra = mats > 0 and (" |cff888888+%d|r"):format(mats) or ""
    if have + mats >= n then return ("|cffffd200%d/%d|r"):format(have, n) .. extra, 0.08 end
    return ("|cffff6060%d/%d|r"):format(have, n) .. extra, 0.08
end

-- One row. `from` set = covered row: the item is counted in category `from`.
local function PaintRow(row, cat, e, from)
    row.cat, row.e, row.from = cat, e, from
    local cr, cg, cb = cat.color[1], cat.color[2], cat.color[3]
    local bagsTxt, tint = BagsText(e)
    if from then tint = 0.03 end
    row.tint = tint
    row.bg:SetColorTexture(cr, cg, cb, tint)
    row.bar:SetColorTexture(cr, cg, cb, from and 0.25 or 0.6)
    local _, _, _, _, icon = Info(e.id)
    row.icon:SetTexture(icon or 134400)
    -- covered rows: grey icon, and the name may use the empty columns
    row.icon:SetDesaturated(from and true or false)
    row.icon:SetAlpha(from and 0.6 or 1)
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", from and row.total or row.bags, "LEFT", -8, 0)
    row.minus:SetShown(not from)
    row.plus:SetShown(not from)
    row.qty:SetShown(not from)
    row.cov:SetShown(from and true or false)
    local acct = ns.AccountCount and ns.AccountCount(e.id)
    local n = e.n or 0
    if from then
        row.cov:SetText(("covered (%d)"):format(n))
        row.name:SetText(ColoredName(e.id) .. " |cff777777- counted in " .. from.name .. "|r")
        row.name:SetAlpha(0.6); row.hint:Hide()
        row.bags:SetText("")
        row.acct:SetText("")
        row.each:SetText("")
        row.total:SetText("|cff777777-|r")
        row:Show()
        return
    end
    row.name:SetText(ColoredName(e.id))
    PlaceHint(row.name, row.hint, MatsHint(e.id))
    row.name:SetAlpha(n > 0 and 1 or 0.45)
    if not row.qty:HasFocus() then row.qty:SetText(tostring(n)) end
    row.bags:SetText(bagsTxt)
    if acct == nil then
        row.acct:SetText("|cff555555?|r")
    elseif acct == 0 then
        row.acct:SetText("|cff5555550|r")
    else
        row.acct:SetText((n > 0 and acct >= n) and ("|cff50e050" .. acct .. "|r") or tostring(acct))
    end
    local each, how, missing = Price(e.id)
    if how == "free" then
        row.each:SetText("|cff9d9d9dfree|r")
        row.total:SetText("|cff9d9d9d-|r")
    elseif each then
        local mark = how == "mats" and ((missing or 0) > 0 and " |cffff9933*|r" or " |cff888888*|r") or ""
        row.each:SetText(ns.Money(each) .. mark)
        row.total:SetText(n > 0 and ns.Money(each * n, false, ns.RED) or "|cff555555-|r")
    else
        row.each:SetText("|cff777777no price|r")
        row.total:SetText("|cff555555-|r")
    end
    row:Show()
end

local function Paint()
    if not (page and page:IsVisible()) then return end
    local width = content:GetWidth() or 0
    if width < 200 then R.QueuePaint() return end
    Recalc()
    DetectCrit()
    local colW = math.floor((width - COL_GAP - 8) / 2)
    local y = { -2, -2 }
    local hi, ri = 0, 0
    -- nothing picked anywhere: show every category, else there is nothing to add to
    local hideEmpty = db().hideEmpty and totals.lines > 0
    local crits = CritSources()

    for c = 1, 2 do
        local f = ColumnHead(c)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", content, "TOPLEFT", (c - 1) * (colW + COL_GAP), y[c])
        f:SetWidth(colW)
        f:Show()
        y[c] = y[c] - 20
    end

    for _, cat in ipairs(D.CATS) do
        local list = CatList(cat.key)
        local covered = CoveredIn(cat.key)
        if not (hideEmpty and #list == 0 and #covered == 0) then
            local c = cat.col
            local x = (c - 1) * (colW + COL_GAP)
            hi = hi + 1
            local h = heads[hi] or NewHead()
            heads[hi] = h
            h.cat = cat
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", content, "TOPLEFT", x, y[c])
            h:SetWidth(colW)
            local cr, cg, cb = cat.color[1], cat.color[2], cat.color[3]
            h.bg:SetColorTexture(cr, cg, cb, 0.16)
            h.bar:SetColorTexture(cr, cg, cb, 1)
            h.title:SetText(cat.name)
            h.title:SetTextColor(cr, cg, cb, 1)
            local note = cat.note or ""
            if cat.key == "crit" and #crits > 1 then
                note = ("|cffff6060! %d crit sources - only 2%% count|r"):format(#crits)
            end
            h.note:SetText(note)
            local sub = totals.cat[cat.key] or 0
            h.sub:SetText(sub > 0 and ns.Money(sub) or "")
            h.empty:SetText((#list == 0 and #covered == 0) and "nothing picked" or "")
            h:Show()
            y[c] = y[c] - HEAD_H - 1

            for _, e in ipairs(list) do
                ri = ri + 1
                local row = rows[ri] or NewRow()
                rows[ri] = row
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", content, "TOPLEFT", x, y[c])
                row:SetWidth(colW)
                PaintRow(row, cat, e)
                y[c] = y[c] - ROW_H - 1
            end
            -- items of other categories that fill this one too (counted there)
            for _, cv in ipairs(covered) do
                ri = ri + 1
                local row = rows[ri] or NewRow()
                rows[ri] = row
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", content, "TOPLEFT", x, y[c])
                row:SetWidth(colW)
                PaintRow(row, cat, cv.e, cv.from)
                y[c] = y[c] - ROW_H - 1
            end
            y[c] = y[c] - GAP
        end
    end
    for i = hi + 1, #heads do heads[i]:Hide() end
    for i = ri + 1, #rows do rows[i]:Hide() end
    area:SetContentHeight(-math.min(y[1], y[2]) + 4)

    -- Top bar
    local active = ActiveName()
    local isDefault = active == db().default
    presetBtn.text:SetText("Preset: |cffffffff" .. active .. "|r" .. (isDefault and " |cff777777(default)|r" or "") .. "  |cff888888v|r")
    if totals.lines == 0 then
        status:SetText("|cff888888Nothing planned yet - pick items with |r|cffffffff+ Add|r|cff888888 in a category and set how many you use per raid night.|r")
    else
        local col = totals.packed == totals.lines and "50e050" or "ffd200"
        local t = ("|cff%sPacked %d of %d|r |cff888888items (bags only)|r"):format(col, totals.packed, totals.lines)
        if #crits > 1 then
            local names = {}
            for _, id in ipairs(crits) do names[#names + 1] = ColoredName(id) end
            t = t .. "   |cffff6060Crit doesn't stack:|r " .. table.concat(names, ", ")
        end
        status:SetText(t)
    end

    -- Footer
    footer.cost:SetText(ns.Money(totals.cost, false, ns.RED))
    if totals.lines == 0 then
        footer.buy:SetText("|cff777777-|r")
    else
        footer.buy:SetText(totals.buy > 0 and ns.Money(totals.buy, false, ns.RED) or "|cff50e050nothing - all packed|r")
    end
    local warn = {}
    if totals.unpriced > 0 then
        warn[#warn + 1] = ("|cffff9933%d item%s without AH price (not counted)|r"):format(totals.unpriced, totals.unpriced == 1 and "" or "s")
    end
    if totals.partial > 0 then
        warn[#warn + 1] = "|cffff9933* some hand-in mats have no price|r"
    end
    footer.warn:SetText(table.concat(warn, "   "))
    footer.scan:SetText(ns.ScanBadge and ns.ScanBadge() or "")
end

-------------------------------------------------------------------------------
-- Sidebar (settings)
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
    Head("Show")
    Place(W.Check(side, "Hide empty categories", function() return db().hideEmpty end,
        function(v) db().hideEmpty = v; Paint() end,
        "Only show categories you picked items for. Turn it off to add items to the other categories."), W.CHECK_ROW)
    Head("Packing")
    Place(W.Check(side, "Count hand-in mats as packed", function() return db().countMats end,
        function(v) db().countMats = v; Paint() end,
        "Blasted Lands buffs and Jujus: mats (E'ko) in your bags count as packed (yellow, +N = how many your mats are good for) - you still have to hand them in."), W.CHECK_ROW)

    Head("Note")
    local help = W.Text(side, 11, 0.7)
    help:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    help:SetPoint("RIGHT", side, "RIGHT", -10, 0)
    help:SetJustifyH("LEFT")
    help:SetWordWrap(true)
    help:SetText("Prices are Naowh's AH market price per item. Blasted Lands buffs have no price of their own: "
        .. "they cost the mats you hand in (marked *).\n\n"
        .. "In bags counts only your bags - fetch the rest from the bank before the raid.\n\n"
        .. "Presets are account-wide. Each character uses its own pick, or the default.")
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
local function BuildList(list)
    topBar = CreateFrame("Frame", nil, list)
    topBar:SetPoint("TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", 0, 0)
    topBar:SetHeight(24)
    presetBtn = W.Button(topBar, "Preset", 300, 22, function() PresetMenu() end,
        "Switch, create, copy, rename or delete presets. Account-wide; each character remembers its own pick.")
    presetBtn:SetPoint("LEFT", 0, 0)
    presetBtn.text:ClearAllPoints()
    presetBtn.text:SetPoint("LEFT", 10, 0)
    presetBtn.text:SetPoint("RIGHT", -10, 0)
    presetBtn.text:SetJustifyH("LEFT")
    local mini = W.Button(topBar, "Mini view", 84, 22, function() if R.Mini then R.Mini.Toggle(true) end end,
        "A small list of this preset to keep open in the game: what is packed, what is still missing. Closes this window.")
    mini:SetPoint("RIGHT", 0, 0)
    status = W.Text(topBar, 11, 1)
    status:SetPoint("LEFT", presetBtn, "RIGHT", 14, 0)
    status:SetPoint("RIGHT", mini, "LEFT", -10, 0)

    local holder = CreateFrame("Frame", nil, list)
    holder:SetPoint("TOPLEFT", 0, -32)
    holder:SetPoint("BOTTOMRIGHT", 0, FOOT_H + 6)
    area = W.ScrollArea(holder)
    content = area.content
    holder:SetScript("OnSizeChanged", function() if page and page:IsShown() then R.QueuePaint() end end)

    footer = CreateFrame("Frame", nil, list)
    footer:SetPoint("BOTTOMLEFT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", 0, 0)
    footer:SetHeight(FOOT_H)
    W.Skin(footer, 0.35, 0.1, 0, 0, 0)
    local l1 = W.Section(footer, "Raid night")
    l1:SetPoint("TOPLEFT", 14, -9)
    footer.cost = W.Text(footer, 22, 1)
    footer.cost:SetPoint("TOPLEFT", 14, -24)
    local l2 = W.Section(footer, "Still to buy")
    l2:SetPoint("TOPLEFT", 260, -9)
    footer.buy = W.Text(footer, 15, 1)
    footer.buy:SetPoint("TOPLEFT", 260, -28)
    footer.scan = W.Text(footer, 11, 1)
    footer.scan:SetPoint("TOPRIGHT", -14, -12)
    footer.scan:SetJustifyH("RIGHT")
    footer.warn = W.Text(footer, 11, 1)
    footer.warn:SetPoint("TOPRIGHT", -14, -32)
    footer.warn:SetJustifyH("RIGHT")
    local costTip = CreateFrame("Frame", nil, footer)
    costTip:SetPoint("TOPLEFT", 8, -4)
    costTip:SetSize(240, 50)
    costTip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Raid night", 1, 1, 1)
        GameTooltip:AddLine("What one raid night costs: every planned item x its amount x Naowh's market price - whether you have it already or not.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    costTip:SetScript("OnLeave", GameTooltip_Hide)
    local buyTip = CreateFrame("Frame", nil, footer)
    buyTip:SetPoint("TOPLEFT", 252, -4)
    buyTip:SetSize(220, 50)
    buyTip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Still to buy", 1, 1, 1)
        GameTooltip:AddLine("Only what is missing in your bags, at Naowh's market price.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    buyTip:SetScript("OnLeave", GameTooltip_Hide)
end

-- Events only while the tab shows: bags change, item data arrives
local ev = CreateFrame("Frame")
local queued = false
function R.QueuePaint()
    if queued then return end
    queued = true
    C_Timer.After(0.25, function() queued = false; Paint(); PaintPicker() end)
end
ev:SetScript("OnEvent", function() R.QueuePaint() end)

function R.Refresh()
    if R.Mini then R.Mini.Sync() end
    if not page then return end
    Paint()
    if picker and picker:IsShown() then PaintPicker() end
end

function ns.BuildRaidPage(parent, height)
    page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    local side = CreateFrame("Frame", nil, page)
    side:SetWidth(236)
    W.Skin(side, 0.25, 0.06, 0, 0, 0)
    BuildSidebar(side)
    local list = CreateFrame("Frame", nil, page)
    BuildList(list)
    ns.SideStrip(page, side, list)
    page:SetScript("OnShow", function()
        for _, e in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED" }) do pcall(ev.RegisterEvent, ev, e) end
        W.UpdateAll(widgets)
    end)
    page:SetScript("OnHide", function()
        ev:UnregisterAllEvents()
        if picker then picker:Hide() end
    end)
    return page
end
