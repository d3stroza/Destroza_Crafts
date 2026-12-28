-- Destroza Crafts - Skill-Up Crafts tab: the cheapest route from your
-- skill to a target, step by step, with what you spend and what you get back.
--
-- For every skill point the route takes the craft with the lowest
-- (net cost / skill-up chance), keeps the current craft unless another is
-- clearly cheaper (no flip-flopping), trains the next rank as soon as the
-- trainer allows (at a step boundary, before the cap), and afterwards drops bought recipes that don't pay for themselves.
--   net cost = reagents - what the result returns (best of the ticked ways
--              to sell it; nothing ticked = plain cost)
local _, ns = ...
local W = ns.W

local INF = math.huge
local STICKY = 0.1             -- keep the current craft unless another is >10% cheaper
local APPRENTICE_CAP = 75
local OVERTIME_PER_RANK = 0.04 -- Working Overtime: rank 5 = chance x1.2
local AH_CUT = 0.05
local ROW_H = 26
local SIDEBAR_W = 236
local NPC_PRICE = 7

local SU = {}
ns.SU = SU

-- Alchemy: the Philosopher's Stone is needed for transmutes (Arcanite), so a
-- route that passes its skill always makes one if you don't have it.
local PS_SPELL, PS_ITEM = 11459, 9149
-- Tools a recipe can need in your bags (name in the game's requirements -> item).
local TOOL_ITEMS = {
    ["Blacksmith Hammer"] = 5956,
    ["Arclight Spanner"] = 6219,
    ["Gyromatic Micro-Adjustor"] = 10498,
    ["Philosopher's Stone"] = 9149,
}
SU.TOOL_ITEMS = TOOL_ITEMS
SU.qtyPrice = {}        -- [itemID] = price per unit for the amount the route needs (AH listings)

local function db() return ns.db.su end
-- Per character (1.48.2): the profession you plan and a manual start skill.
-- Older versions kept them account-wide - a twink then planned the main's
-- profession from skill 0.
local function cdb()
    local c = ns.cdb or {}
    if not c.suInit and ns.cdb and ns.skills and next(ns.skills) then
        c.suInit = true
        local s = ns.db.su
        if s.prof and ns.Skill(s.prof) then c.suProf = s.prof end
        if s.current and s.currentProf and ns.Skill(s.currentProf) then c.suCurrent, c.suCurrentProf = s.current, s.currentProf end
    end
    return c
end

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------
local function Data(profID)
    local nf = ns.Naowh()
    return nf and nf.RecipeData and nf.RecipeData[profID]
end

local function Reagents(spell)
    local nf = ns.Naowh()
    return nf and nf.Professions and nf.Professions.RecipeReagents[spell]
end

local function RF()
    local nf = ns.Naowh()
    return nf and nf.RecipeFinder
end

local function Chance(skill, c)
    if skill < c.skill then return 0 end
    local base
    if skill >= c.grey then
        base = 0
    elseif skill < c.yellow then
        base = 1
    else
        base = (c.grey - skill) / (c.grey - c.yellow)
    end
    return math.min(1, base * (1 + OVERTIME_PER_RANK * ns.Legacy.Get("overtime")))
end

local pending = 0
local function SellPrice(itemID)
    local sell = select(11, C_Item.GetItemInfo(itemID))
    if sell == nil then
        pending = pending + 1
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    end
    return sell
end

-- What one craft's result is worth: the best of the ticked ways to sell it.
local function ReturnValue(itemID, made, profID)
    local s = db()
    if profID == 185 then made = made + ns.Legacy.Get("cookExtra") / 100 end
    local unit = { yield = made, fb = 0, fbHow = nil }
    if not itemID or not (s.sellVendor or s.sellDE or s.sellAH) then return 0, nil, unit end
    -- Per single result: the fallback (vendor / disenchant) and the AH value.
    if s.sellVendor then
        local v = SellPrice(itemID) or 0
        if v > unit.fb then unit.fb, unit.fbHow = v, "vendor" end
    end
    if s.sellDE then
        local v = ns.DisenchantValue(itemID, 1) or 0
        if v > unit.fb then unit.fb, unit.fbHow = v, "disenchant" end
    end
    if s.sellAH then
        local nf = ns.Naowh()
        local each = nf.AuctionPrice and nf.AuctionPrice(itemID)
        local listed = nf.AuctionListed and nf.AuctionListed(itemID)
        if each and listed and listed >= s.minListed then
            local v = math.floor(each * (1 - AH_CUT))
            if v > unit.fb then
                unit.ah, unit.listed = v, listed
                unit.ahLimit = math.floor(listed * s.ahShare / 100)
            end
        end
    end
    -- Per craft, assuming the AH takes everything (used to pick crafts);
    -- the route's totals apply the AH limit.
    local best = math.max(unit.fb, unit.ah or 0) * made
    local how = (unit.ah and unit.ah > unit.fb) and "AH" or unit.fbHow
    return best, how, unit
end

-- Enchanting's starting recipes in WoW Forever: every enchanter knows them from
-- skill 1 on. Naowh's data has them without a source and with the skill where
-- they turn yellow in place of the one they are learned at.
local STARTERS = {
    [7421] = true,      -- Runed Copper Rod
    [1245320] = true,   -- Mote of Magic
    [1245321] = true,   -- Novice's Practice Wand
    [7418] = true,      -- the first bracer enchant
}
-- Mote of Magic: sold by Enchanting Supplies vendors for a few copper. Used
-- only when neither Naowh's vendor data nor the last scan has a price.
local MOTE, MOTE_PRICE = 247786, 10

-- Price to learn a recipe you don't know yet, or nil if you can't get it.
local function LearnCost(r)
    -- Skill-1 recipes without a recorded source come with the profession itself
    -- (e.g. Runed Copper Rod for Enchanting).
    if STARTERS[r.spell] or (r.source == "unknown" and (r.skill or 0) <= 1) then return 0 end
    if r.source == "trainer" or r.source == "teacher" then
        local rf = RF()
        return (rf and rf.Cost and rf.Cost(r)) or r.cost or 0
    end
    if r.source == "vendor" then
        local probe = ns.Source({ r = r, prof = { id = 0 }, known = false })
        if probe and probe.price and not probe.otherFaction then return probe.price end
    end
    if db().ahRecipes and r.recipe then
        local nf = ns.Naowh()
        return nf.AuctionPrice and nf.AuctionPrice(r.recipe)
    end
    return nil
end

-- Craft your reagents: what an item costs if you make it yourself in this
-- profession (a recipe you know, or a trainer recipe your skill allows).
local producers, ownMemo = {}, {}

local function IndexProducers(data)
    wipe(producers)
    for _, r in ipairs(data.recipes or {}) do
        if r.item then
            producers[r.item] = producers[r.item] or {}
            table.insert(producers[r.item], r)
        end
    end
end

local function Usable(r, startSkill)
    if ns.Known(r.spell) then return true end
    if (r.source == "trainer" or r.source == "teacher") and (r.skill or 0) <= startSkill then return true end
    return false
end

local function PartPrice(id, startSkill, depth)
    local buy, from = ns.BuyPrice(id)
    if not buy and id == MOTE then buy, from = MOTE_PRICE, "vendor" end
    if from == "ah" and SU.qtyPrice[id] then buy = SU.qtyPrice[id] end
    if not db().craftOwn or depth > 2 then return buy, from end
    local memo = ownMemo[id]
    if memo == nil then
        memo = false
        for _, r in ipairs(producers[id] or {}) do
            local reagents = Reagents(r.spell)
            if reagents and Usable(r, startSkill) then
                local made, cost, sub, ok = reagents.made or 1, 0, {}, true
                for i = 1, #reagents, 2 do
                    local rid, need = reagents[i], reagents[i + 1] or 1
                    local each, f, inner = PartPrice(rid, startSkill, depth + 1)
                    if not each then ok = false break end
                    cost = cost + each * need
                    sub[#sub + 1] = { id = rid, need = need, each = each, from = f, sub = inner }
                end
                if ok and (not memo or cost / made < memo.each) then
                    memo = { each = cost / made, made = made, parts = sub, spell = r.spell }
                end
            end
        end
        ownMemo[id] = memo
    end
    if memo and (not buy or memo.each < buy) then return memo.each, "craft", memo end
    return buy, from
end

-------------------------------------------------------------------------------
-- Enchanting rods: most enchants need a Runed Rod in the bags. A higher rod
-- also does for the lower ones. What each enchant needs is read in game from
-- the profession window (kept account-wide); until then it is guessed from the
-- enchant's skill (Copper < 100, Silver < 150, Golden < 200, Truesilver after).
-------------------------------------------------------------------------------
local ENCHANTING = 333
local RODS = {
    { item = 6218,  spell = 7421,  name = "Runed Copper Rod" },
    { item = 6339,  spell = 7795,  name = "Runed Silver Rod" },
    { item = 11130, spell = 13628, name = "Runed Golden Rod" },
    { item = 11145, spell = 13702, name = "Runed Truesilver Rod" },
    { item = 16207, spell = 20051, name = "Runed Arcanite Rod" },
}
local ROD_BY_SPELL, ROD_BY_NAME = {}, {}
for i, r in ipairs(RODS) do ROD_BY_SPELL[r.spell] = i; ROD_BY_NAME[r.name] = i end
SU.RODS = RODS

local function RodTier(spell, skill)
    local learned = ns.db.rodReq and ns.db.rodReq[spell]
    if learned ~= nil then return learned > 0 and learned or nil end
    local name = C_Spell.GetSpellName(spell)
    if not (name and name:find("^Enchant ")) then return nil end
    skill = skill or 1
    if skill < 100 then return 1 elseif skill < 150 then return 2 elseif skill < 200 then return 3 end
    return 4
end

-- The best rod this character has (bags + bank), 0 for none.
function SU.RodOwned()
    local best = 0
    for i, r in ipairs(RODS) do
        if (C_Item.GetItemCount(r.item, true) or 0) > 0 then best = i end
    end
    return best
end

-- Learn the rods from the open profession window (needs the game's recipe requirements).
local function LearnRods()
    local api = C_TradeSkillUI
    if not (api and api.GetAllRecipeIDs and api.GetRecipeRequirements) then return end
    ns.db.rodReq = ns.db.rodReq or {}
    local changed = false
    for _, id in ipairs(api.GetAllRecipeIDs() or {}) do
        local ok, reqs = pcall(api.GetRecipeRequirements, id)
        if ok and type(reqs) == "table" then
            local tier = 0
            for _, r in ipairs(reqs) do
                local t = r and r.name and ROD_BY_NAME[r.name]
                if t and t > tier then tier = t end
            end
            -- "No rod" only counts for recipes you know (unlearned ones may list nothing).
            if tier == 0 then
                local info = api.GetRecipeInfo and api.GetRecipeInfo(id)
                if not (info and info.learned) then tier = nil end
            end
            if tier and ns.db.rodReq[id] ~= tier then ns.db.rodReq[id] = tier; changed = true end
            -- tools and camp stations, as the game lists them
            local names = {}
            for _, r in ipairs(reqs) do
                if r and r.name and not ROD_BY_NAME[r.name] then names[#names + 1] = r.name end
            end
            local info = api.GetRecipeInfo and api.GetRecipeInfo(id)
            if #names > 0 or (info and info.learned) then
                ns.db.toolReq = ns.db.toolReq or {}
                local old = ns.db.toolReq[id]
                local key = table.concat(names, "|")
                if not old or table.concat(old, "|") ~= key then ns.db.toolReq[id] = names; changed = true end
            end
        end
    end
    if changed and SU.Refresh then SU.Refresh() end
end
-- Read once per opened profession window (and after learning a recipe), not
-- on every list update - the list updates after every single craft.
local rodEv = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }) do pcall(rodEv.RegisterEvent, rodEv, e) end
local rodQueued, rodRead = false, false
rodEv:SetScript("OnEvent", function(_, event)
    if not ns.db then return end
    if event == "TRADE_SKILL_SHOW" or event == "NEW_RECIPE_LEARNED" then rodRead = false end
    if rodRead or rodQueued then return end
    if event == "TRADE_SKILL_LIST_UPDATE" then rodRead = true end
    rodQueued = true
    C_Timer.After(1, function() rodQueued = false; pcall(LearnRods) end)
end)

-- Forever camp stations: some recipes can only be made next to one. Tanning
-- Rack (Leatherworking 125, blueprint from Shadowfang Keep) and Spinning
-- Wheel only with the option ticked; Sewing Machine and Loom need 300.
local TANNING_RACK = {}
for _, n in ipairs({
    "Brawler's Leather Legguards", "Prowler's Leather Belt", "Skulker's Leather Belt", "Prowler's Leather Gloves",
    "Skulker's Leather Gloves", "Prowler's Leather Shoes", "Skulker's Leather Shoes", "Defender's Leather Kilt",
    "Warden's Leather Belt", "Warden's Leather Gloves", "Warden's Leather Shoes", "Trapper's Leather Legguards",
    "Stalker's Leather Belt", "Stalker's Leather Gloves", "Stalker's Mail Boots", "Stalker's Mail Shoulders",
    "Stalker's Mail Bracers", "Totemic Leather Leggings", "Skirmisher's Leather Belt", "Skirmisher's Leather Gloves",
    "Skirmisher's Mail Boots", "Skirmisher's Mail Shoulders", "Skirmisher's Mail Bracers", "Stormrider's Leather Kilt",
    "Skycaller's Leather Belt", "Skycaller's Leather Gloves", "Skycaller's Leather Shoes", "Skycaller's Mail Boots",
    "Skycaller's Mail Shoulders", "Skycaller's Mail Bracers", "Wisdom's Leather Leggings", "Mender's Leather Belt",
    "Mender's Leather Gloves", "Mender's Leather Shoes", "Mender's Mail Boots", "Mender's Mail Shoulders",
    "Mender's Mail Bracers", "Barbaric Bracers", "Gem-studded Leather Belt", "Shadowskin Gloves",
    "Dragonscale Gauntlets", "Wolfshead Helm", "Gauntlets of the Sea", "Cured Rugged Hide",
    "Feathered Breastplate", "Helm of Fire", "Dragonscale Breastplate", "Green Dragonscale Breastplate",
}) do TANNING_RACK[n:lower()] = true end
local STATIONS = { "Tanning Rack", "Sewing Machine", "Spinning Wheel", "Loom" }
SU.HIGH_STATION = { ["Sewing Machine"] = true, ["Loom"] = true }
local stationMemo = {}

-- The camp station a recipe needs, or nil.
function SU.StationOf(spell, item)
    local memo = stationMemo[spell]
    if memo ~= nil then return memo or nil end
    local found
    local known = ns.db.toolReq and ns.db.toolReq[spell]
    if known then
        for _, n in ipairs(known) do
            for _, st in ipairs(STATIONS) do if n == st then found = st end end
        end
        stationMemo[spell] = found or false
        return found
    end
    local name = (C_Spell.GetSpellName and C_Spell.GetSpellName(spell))
        or (item and C_Item.GetItemNameByID(item))
    if name and TANNING_RACK[name:lower()] then found = "Tanning Rack" end
    -- the recipe's tooltip names the station ("Requires Sewing Machine")
    local data = not found and C_TooltipInfo and C_TooltipInfo.GetSpellByID and C_TooltipInfo.GetSpellByID(spell)
    -- In some moments (combat, protected UI) the game hands tooltip text out
    -- as "secret" values that addons may not read: skip those and don't
    -- remember the answer, so it is looked up again later.
    local secret = false
    if data and data.lines then
        for _, line in ipairs(data.lines) do
            local t = line.leftText
            if t ~= nil and issecretvalue and issecretvalue(t) then
                secret, t = true, nil
            end
            if type(t) == "string" and (t:find("^Requires") or t:find("^Tools")) then
                for _, st in ipairs(STATIONS) do
                    if t:find(st, 1, true) then found = st; break end
                end
            end
            if found then break end
        end
    end
    if found or (data and name and not secret) then stationMemo[spell] = found or false end
    return found
end

-- Tool items a recipe needs: what the game listed (profession window opened
-- once), else the usual ones: Blacksmith Hammer for Blacksmithing, Arclight
-- Spanner for Engineering from skill 50.
local function ToolsOf(r, profID)
    local out = {}
    local known = ns.db.toolReq and ns.db.toolReq[r.spell]
    if known then
        for _, n in ipairs(known) do
            local id = TOOL_ITEMS[n]
            if id and id ~= r.item then out[#out + 1] = id end
        end
    elseif profID == 164 then
        out[1] = TOOL_ITEMS["Blacksmith Hammer"]
    elseif profID == 202 and (r.skill or 0) >= 50 and r.item ~= TOOL_ITEMS["Arclight Spanner"] then
        out[1] = TOOL_ITEMS["Arclight Spanner"]
    end
    return out
end

local function Candidates(profID)
    local data = Data(profID)
    local out = {}
    if not data then return out end
    local s = db()
    IndexProducers(data)
    wipe(ownMemo)
    local startSkill = SU.from or 1
    for _, r in ipairs(data.recipes or {}) do
        local reagents = Reagents(r.spell)
        local station = reagents and SU.StationOf(r.spell, r.item)
        local stationOK = not station or (not SU.HIGH_STATION[station] and s.allowStation)
        if reagents and stationOK and r.yellow and r.grey and r.grey > (r.skill or 0) and not (r.spec and not s.allowSpec) then
            local known = ns.Known(r.spell)
            local learn = known and 0 or LearnCost(r)
            if learn then
                local made = reagents.made or 1
                local cost, parts, missing = 0, {}, false
                for i = 1, #reagents, 2 do
                    local id, need = reagents[i], reagents[i + 1] or 1
                    local each, from, sub = PartPrice(id, startSkill, 1)
                    parts[#parts + 1] = { id = id, need = need, each = each, from = from, sub = sub }
                    if each then cost = cost + each * need else missing = true end
                end
                if not missing then
                    local ret, how, unit = ReturnValue(r.item, made, profID)
                    local nf = ns.Naowh()
                    local cds = nf.Professions and nf.Professions.CooldownRecipes
                    out[#out + 1] = {
                        cooldown = cds and cds[r.spell] or false,
                        r = r, spell = r.spell, item = r.item,
                        -- what you know you can craft, whatever skill the data says
                        skill = (known or STARTERS[r.spell]) and 1 or r.skill or 1,
                        yellow = r.yellow, grey = r.grey, made = made, parts = parts,
                        cost = cost, ret = ret, how = how, net = cost - ret, unit = unit,
                        known = known, learn = s.recipeCost and learn or 0, rawLearn = learn,
                        gated = not known and ns.Gated and ns.Gated(r) or nil,
                        isRod = profID == ENCHANTING and ROD_BY_SPELL[r.spell] or nil,
                        tools = ToolsOf(r, profID),
                        rodTier = profID == ENCHANTING and RodTier(r.spell, r.skill) or nil,
                    }
                end
            end
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- Route
-------------------------------------------------------------------------------
-- Locked route (per character): the route keeps its start and its crafts, your
-- skill only moves you along it.
function SU.Plan(profID)
    local all = ns.cdb and ns.cdb.suPlan
    return all and all[profID or SU.profID]
end

-- Returns the spell for this skill and whether you picked it yourself
-- (Alternatives) rather than it only being kept by a locked route.
local function Override(profID, skill)
    local mine
    for _, o in ipairs(db().overrides[profID] or {}) do
        if skill >= o[1] and skill < o[2] then mine = o[3] break end
    end
    local plan = SU.Plan(profID)
    for _, o in ipairs(plan and plan.spells or {}) do
        if skill >= o[1] and skill < o[2] then return o[3], o[3] == mine end
    end
    if mine then return mine, true end
end

local function Score(c, chance)
    return c.net / chance
end

-- A cooldown recipe (transmute, Mooncloth...) only as often as allowed.
local function Spent(c, used)
    return c.cooldown and (used[c] or 0) >= db().cdMax
end

-- What the rods a candidate still needs cost, spread over the points it can
-- give; nil when they can't be made yet (skill too low, rod recipe left out).
local function RodExtra(c, skill, rods)
    if not (rods and c.rodTier and c.rodTier > rods.have) then return 0 end
    local cost = 0
    for t = rods.have + 1, c.rodTier do
        local rc = rods.cands[t]
        if not rc or rods.excluded[rc] or (rc.skill or 1) > skill then return nil end
        cost = cost + rc.cost + (rc.known and 0 or rc.learn)
    end
    local covered = math.max(1, math.min(c.grey, rods.to) - skill)
    return cost / covered
end

-- What a candidate's missing tools cost, spread like the rods; nil when one
-- can't be had yet. tools = { have = {[id]=true}, to = target, craft = {[id]=cand} }
-- A tool you can make with this profession at this skill is crafted in the
-- route (unless buying it is less than half the price); otherwise bought.
local function ToolPrice(id, skill, tools)
    local buy = ns.BuyPrice(id)
    local cc = tools.craft[id]
    if cc and (cc.skill or 1) <= skill then
        local craft = cc.cost + (cc.known and 0 or (cc.learn or 0))
        if not buy or craft <= buy * 2 then return craft, cc end
    end
    if buy then return buy, nil end
end

local function ToolExtra(c, skill, tools)
    if not (tools and c.tools and #c.tools > 0) then return 0 end
    local cost = 0
    for _, id in ipairs(c.tools) do
        if not tools.have[id] then
            local price = ToolPrice(id, skill, tools)
            if not price then return nil end
            cost = cost + price
        end
    end
    if cost == 0 then return 0 end
    return cost / math.max(1, math.min(c.grey, tools.to) - skill)
end

local function Pick(cands, skill, excluded, current, profID, used, rods, tools)
    local minChance = db().minChance / 100
    local forced, mine = Override(profID, skill)
    if forced then
        for _, c in ipairs(cands) do
            -- a gated recipe (reputation, dungeon vendor) only when you picked it
            if c.spell == forced and (mine or not c.gated) and Chance(skill, c) > 0 and not Spent(c, used) and RodExtra(c, skill, rods)
                and ToolExtra(c, skill, tools) then
                return c, Chance(skill, c)
            end
        end
    end
    if current and Spent(current, used) then current = nil end
    local best, bestScore, bestChance
    for _, c in ipairs(cands) do
        local extra = not c.isRod and RodExtra(c, skill, rods)
        local tex = extra and ToolExtra(c, skill, tools)
        if not excluded[c] and not c.gated and not Spent(c, used) and extra and tex then
            local ch = Chance(skill, c)
            if ch > 0 and ch >= minChance then
                local sc = Score(c, ch) + extra + tex
                if not best or sc < bestScore or (sc == bestScore and c.spell < best.spell) then
                    best, bestScore, bestChance = c, sc, ch
                end
            end
        end
    end
    if current and current ~= best and not excluded[current] and not current.gated and ToolExtra(current, skill, tools) then
        local ch = Chance(skill, current)
        if ch > 0 and ch >= minChance and not best then return current, ch end
        if ch > 0 and ch >= minChance and best then
            local sc = Score(current, ch)
            if sc - bestScore <= math.abs(bestScore) * STICKY then return current, ch end
        end
    end
    return best, bestChance
end

-- Character level a rank needs: Naowh's value, else the classic rule
-- (Journeyman 10, Expert 20, Artisan 35).
local RANK_LEVEL = { [150] = 10, [225] = 20, [300] = 35 }

-- Secondary professions: Expert (cap 225) comes from a book, not the trainer
-- (sold by a few vendors, and on the Auction House). Artisan (cap 300) needs
-- a quest first.
local EXPERT_BOOKS = {
    [185] = 16072,      -- Cooking: Expert Cookbook
    [129] = 16084,      -- First Aid: Expert First Aid - Under Wraps
    [356] = 16083,      -- Fishing: Expert Fishing - The Bass and You
}
SU.EXPERT_BOOKS = EXPERT_BOOKS
local function BookFor(profID, rank)
    return rank and rank.cap == 225 and EXPERT_BOOKS[profID] or nil
end
local function ArtisanQuest(profID, rank)
    return rank and rank.cap == 300 and EXPERT_BOOKS[profID] ~= nil
end
SU.BookFor, SU.ArtisanQuest = BookFor, ArtisanQuest
-- The book's name ("Expert Cookbook"), also before its item data is loaded
local BOOK_NAMES = { [16072] = "Expert Cookbook", [16084] = "Expert First Aid - Under Wraps",
    [16083] = "Expert Fishing - The Bass and You" }
function SU.BookName(id)
    return C_Item.GetItemNameByID(id) or BOOK_NAMES[id] or ("item " .. id)
end
local function RankLevel(rank)
    return rank.level or RANK_LEVEL[rank.cap] or 1
end
SU.RankLevel = RankLevel

local function NextRank(data, cap, skill)
    for _, rank in ipairs(data.ranks or {}) do
        if rank.cap > cap and (rank.skill or 0) <= skill then return rank end
    end
end

-- The highest skill this character can reach at its level.
function SU.MaxForLevel(profID)
    local data = Data(profID)
    local level = UnitLevel("player") or 60
    local best = APPRENTICE_CAP
    for _, rank in ipairs(data and data.ranks or {}) do
        if RankLevel(rank) <= level and rank.cap > best then best = rank.cap end
    end
    return best
end

local function Run(profID, cands, from, to, cap, excluded)
    local data = Data(profID)
    local run = { steps = {}, reach = from, spent = 0, returned = 0, learnSpent = 0, crafts = 0, bought = {} }
    local step
    local used = {}
    local rods = { have = SU.rodOwned or 99, cands = {}, excluded = excluded, to = to }
    for _, c in ipairs(cands) do if c.isRod then rods.cands[c.isRod] = c end end
    local tools = { have = {}, to = to, craft = {} }
    for _, id in pairs(TOOL_ITEMS) do if SU.Count(id) > 0 then tools.have[id] = true end end
    for _, c in ipairs(cands) do
        for _, id in pairs(TOOL_ITEMS) do if c.item == id then tools.craft[id] = c end end
    end
    run.tools, run.toolSpent = {}, 0
    local level = UnitLevel("player") or 60
    -- Philosopher's Stone: once, when the route gets to it and you have none
    local ps
    if profID == 171 and SU.Count(PS_ITEM) == 0 then
        for _, c in ipairs(cands) do if c.spell == PS_SPELL then ps = c end end
    end
    for skill = from, to - 1 do
        if skill >= cap then
            local rank = NextRank(data, cap, skill)
            if not rank then break end
            -- the trainer won't teach it below its character level
            if RankLevel(rank) > level then
                run.levelStop = { rank = rank, level = RankLevel(rank), skill = skill }
                break
            end
            local st = { train = rank, from = skill, to = skill, cost = rank.cost or 0 }
            local book = BookFor(profID, rank)
            if book then
                -- costs the book (nothing if it is in the bags already)
                st.book = book
                st.cost = SU.Count(book) > 0 and 0 or (ns.BuyPrice(book) or 0)
            end
            st.artisanQuest = ArtisanQuest(profID, rank)
            run.steps[#run.steps + 1] = st
            run.learnSpent = run.learnSpent + st.cost
            cap = rank.cap
            step = nil
        end
        local psGave = false
        if ps and skill >= (ps.skill or 1) and Chance(skill, ps) > 0 then
            local st = { c = ps, from = skill, to = skill, expected = 1, must = true }
            if Chance(skill, ps) >= 0.999 then st.to = skill + 1; psGave = true; run.reach = skill + 1 end
            run.steps[#run.steps + 1] = st
            ps, step = nil, nil
        end
        local c, ch
        if not psGave then
            c, ch = Pick(cands, skill, excluded, step and step.c, profID, used, rods, tools)
            if not c then break end
        end
        -- tools the pick still needs: buy them, or craft one first
        for _, id in ipairs(c and c.tools or {}) do
            if not tools.have[id] then
                local price, cc = ToolPrice(id, skill, tools)
                tools.have[id] = true
                if cc then
                    run.steps[#run.steps + 1] = { c = cc, from = skill, to = skill, expected = 1, toolFor = c }
                    step = nil
                else
                    local _, src = ns.BuyPrice(id)
                    run.tools[#run.tools + 1] = { id = id, need = 1, each = price, from = src or "vendor" }
                    run.toolSpent = run.toolSpent + (price or 0)
                end
            end
        end
        -- Rods first: one of each missing rod. Crafting one usually gives this point.
        local gave = psGave
        if c and c.rodTier and c.rodTier > rods.have then
            for t = rods.have + 1, c.rodTier do
                local rc = rods.cands[t]
                if rc then
                    local st = { c = rc, from = skill, to = skill, expected = 1, rodFor = c }
                    if not gave and Chance(skill, rc) >= 0.999 then st.to = skill + 1; gave = true end
                    run.steps[#run.steps + 1] = st
                end
            end
            rods.have = c.rodTier
            step = nil
        end
        if gave then
            run.reach = skill + 1
        else
            if not step or step.c ~= c then
                step = { c = c, from = skill, expected = 0 }
                run.steps[#run.steps + 1] = step
            end
            -- Margin of success: extra crafts where a point isn't guaranteed.
            step.expected = step.expected + 1 / ch + (db().margin / 100) * (1 / ch - 1)
            used[c] = (used[c] or 0) + 1 / ch
            step.to = skill + 1
            run.reach = skill + 1
        end
    end
    -- Train as early as the trainer allows: a rank step found at the cap moves
    -- back in front of the crafts that start at or above the skill it needs,
    -- so a craft isn't split around it ("10 Blood Sausage, train, 60 more").
    local list = run.steps
    for i = 1, #list do
        local t = list[i]
        if t.train then
            local need = t.train.skill or 0
            local j = i
            while j > 1 and list[j - 1].c and not list[j - 1].train and list[j - 1].from >= need do
                j = j - 1
            end
            if j < i then
                table.remove(list, i)
                table.insert(list, j, t)
                t.from, t.to = list[j + 1].from, list[j + 1].from
            end
        end
    end
    -- the same craft on both sides of where the training was: one step again
    local plain = function(st) return st and st.c and not (st.must or st.rodFor or st.toolFor) end
    local k = 2
    while k <= #list do
        local a, b = list[k - 1], list[k]
        if plain(a) and plain(b) and a.c == b.c and a.to == b.from then
            a.to = b.to
            a.expected = a.expected + b.expected
            table.remove(list, k)
        else
            k = k + 1
        end
    end

    local ahLeft = {}
    for _, s in ipairs(run.steps) do
        if s.c then
            s.count = math.ceil(s.expected - 1e-9)
            s.spent = s.c.cost * s.count
            local u = s.c.unit
            local produced = s.count * u.yield
            if u.ah then
                -- Only part of the market can take your results; the rest goes the fallback way.
                if ahLeft[s.c] == nil then ahLeft[s.c] = u.ahLimit end
                local onAH = math.min(produced, ahLeft[s.c])
                ahLeft[s.c] = ahLeft[s.c] - onAH
                s.onAH, s.produced = math.floor(onAH), produced
                s.returned = math.floor(onAH * u.ah + (produced - onAH) * u.fb)
            else
                s.returned = math.floor(produced * u.fb)
            end
            run.spent = run.spent + s.spent
            run.returned = run.returned + s.returned
            run.crafts = run.crafts + s.count
            if not s.c.known and s.c.learn > 0 and not run.bought[s.c] then
                run.bought[s.c] = true
                run.learnSpent = run.learnSpent + s.c.learn
                s.learnHere = s.c.learn
            end
        end
    end
    run.spent = run.spent + run.toolSpent
    run.net = run.spent + run.learnSpent - run.returned
    return run
end

local function Better(a, b)
    if a.reach ~= b.reach then return a.reach > b.reach end
    return a.net < b.net
end

-- Drop bought recipes that cost more than they save (a few passes, so the
-- window never freezes).
local function Optimise(profID, cands, from, to, cap)
    local excluded = {}
    local best = Run(profID, cands, from, to, cap, excluded)
    for _ = 1, 3 do
        local changed = false
        local tries = {}
        for c in pairs(best.bought) do tries[#tries + 1] = c end
        table.sort(tries, function(a, b) return a.learn > b.learn end)
        for _, c in ipairs(tries) do
            excluded[c] = true
            local without = Run(profID, cands, from, to, cap, excluded)
            if Better(without, best) then
                best, changed = without, true
            else
                excluded[c] = nil
            end
        end
        if not changed then break end
    end
    best.excluded = excluded
    return best
end

-- AH-aware choice. Crafts are picked as if the AH took every result, but the
-- route's totals only sell "max share of listings" there and the rest the
-- fallback way - so a route built on the AH value could end up dearer than
-- one without the AH. Try again with what each AH craft really brought in
-- (twice), and once with the fallback value only, then keep the cheapest
-- route. With the AH on, the result is never worse than with it off.
local function OptimiseAH(profID, cands, from, to, cap)
    local best = Optimise(profID, cands, from, to, cap)
    local ahC = {}
    for _, c in ipairs(cands) do if c.unit and c.unit.ah then ahC[#ahC + 1] = c end end
    if #ahC == 0 then return best end
    local saved = {}
    for _, c in ipairs(ahC) do saved[c] = { c.ret, c.net } end
    local function Try(valueOf)
        for _, c in ipairs(ahC) do
            c.ret = valueOf(c)
            c.net = c.cost - c.ret
        end
        local r = Optimise(profID, cands, from, to, cap)
        for _, c in ipairs(ahC) do c.ret, c.net = saved[c][1], saved[c][2] end
        return r
    end
    local real = {}
    local function Learn(route)
        local got, n = {}, {}
        for _, st in ipairs(route.steps) do
            if st.c and saved[st.c] and (st.count or 0) > 0 then
                got[st.c] = (got[st.c] or 0) + (st.returned or 0)
                n[st.c] = (n[st.c] or 0) + st.count
            end
        end
        for c, v in pairs(got) do
            local each = v / n[c]
            if not real[c] or each < real[c] then real[c] = each end
        end
    end
    local last = best
    for _ = 1, 2 do
        Learn(last)
        last = Try(function(c) return real[c] or saved[c][1] end)
        if Better(last, best) then best = last end
    end
    local plain = Try(function(c) return (c.unit.fb or 0) * (c.unit.yield or 1) end)
    if Better(plain, best) then best = plain end
    return best
end

function SU.Profession()
    local c = cdb()
    if c.suProf and ns.PROF_BY_ID[c.suProf] then return c.suProf end
    for id in pairs(ns.skills or {}) do
        if id ~= 186 and id ~= 129 then return id end
    end
    return 171
end

function SU.StartSkill(profID)
    local plan = SU.Plan(profID)
    if plan then return plan.from end
    local c = cdb()
    if c.suCurrent and c.suCurrentProf == profID then return c.suCurrent end
    return math.max(1, ns.Skill(profID) or 1)
end

function SU.StartCap(profID, from)
    local cap = ns.skillMax and ns.skillMax[profID]
    if cap and cap > 0 and ns.Skill(profID) then return cap end
    -- Not learned (or planning ahead): ranks you'd have by now.
    cap = APPRENTICE_CAP
    local data = Data(profID)
    for _, rank in ipairs(data and data.ranks or {}) do
        if rank.cap > cap and (rank.skill or 0) <= from and from >= cap then cap = rank.cap end
    end
    return cap
end

-- Finished steps: when the route follows your skill, what you have crafted
-- past stays in the list, greyed out.
function SU.DoneList(profID)
    local all = db().done
    if type(all) ~= "table" then all = {}; db().done = all end
    all[profID] = all[profID] or {}
    return all[profID]
end

local function Remember(prev, profID, newFrom)
    if not (prev and prev.route and prev.profID == profID) then return end
    local list = SU.DoneList(profID)
    -- Skill went down (profession dropped and relearned): forget what lies above it.
    for i = #list, 1, -1 do
        if list[i].from >= newFrom and not (list[i].train and list[i].from == newFrom) then
            table.remove(list, i)
        elseif list[i].to > newFrom then
            list[i].to = newFrom
        end
    end
    if newFrom <= prev.from then return end
    for _, s in ipairs(prev.route.steps) do
        if s.from < newFrom and not (s.train and SU.TrainPending(s, newFrom)) then
            local e
            if s.train then
                e = { train = s.train.name or "next rank", spell = s.train.spell, from = s.from, to = s.from }
            else
                e = { spell = s.c.spell, item = s.c.item, from = s.from, to = math.min(s.to, newFrom) }
            end
            local last = list[#list]
            if last and not e.train and not last.train and last.spell == e.spell and last.to >= e.from then
                last.to = math.max(last.to, e.to)
            elseif not (last and e.train and last.train == e.train) then
                list[#list + 1] = e
            end
        end
    end
    while #list > 30 do table.remove(list, 1) end
end

function SU.ClearDone(profID)
    wipe(SU.DoneList(profID))
end

-------------------------------------------------------------------------------
-- AH amounts: the scan knows only the cheapest listing. Check AH reads every
-- listing of the route's AH reagents; the route then prices what it needs.
-------------------------------------------------------------------------------
local LADDER_FRESH = 6 * 3600
SU.ahInfo = {}          -- [itemID] = { need, avail, avg, short, checked }

-- AH items the route buys, with the amounts still missing (bags + bank count).
function SU.AHNeeds(route)
    local need = {}
    for _, s in ipairs(route and route.steps or {}) do
        if s.c then
            for _, p in ipairs(s.c.parts) do
                if p.from == "ah" then need[p.id] = (need[p.id] or 0) + p.need * (s.count or 0) end
            end
        end
    end
    for _, t in ipairs(route and route.tools or {}) do
        if t.from == "ah" then need[t.id] = (need[t.id] or 0) + 1 end
    end
    for id, n in pairs(need) do need[id] = math.max(0, n - SU.Count(id)) end
    return need
end

local function FreshLadder(id)
    local l = ns.db.ahLadders and ns.db.ahLadders[id]
    if l and time() - (l.t or 0) < LADDER_FRESH then return l.l end
end

-- Sets SU.qtyPrice from the stored listings. Returns true when a price changed.
function SU.ApplyLadders(route, final)
    local changed = false
    local info = {}
    for id, n in pairs(SU.AHNeeds(route)) do
        local ladder = FreshLadder(id)
        local e = { need = n, checked = ladder ~= nil }
        if ladder and n > 0 then
            local left, cost, avail, last = n, 0, 0, nil
            for _, l in ipairs(ladder) do
                avail = avail + l[2]
                if left > 0 then
                    local take = math.min(left, l[2])
                    cost, left = cost + take * l[1], left - take
                end
                last = l[1]
            end
            e.avail = avail
            if left > 0 then
                -- not enough listed: the rest has to wait for new auctions
                e.short = left
                cost = cost + left * (last or 0) * 1.5
            end
            e.avg = math.ceil(cost / n)
            if not final and SU.qtyPrice[id] ~= e.avg then SU.qtyPrice[id] = e.avg; changed = true end
        end
        info[id] = e
    end
    SU.ahInfo = info
    return changed
end

-- At the open auction house: read the listings of every AH item the route buys.
function SU.CheckAH(onDone)
    if not (ns.AHOpen and ns.AHOpen()) then return false, "Open the auction house first." end
    if ns.AHBusy and ns.AHBusy() then return false, "The auction house check is busy - try again in a moment." end
    local ids = {}
    for id in pairs(SU.AHNeeds(SU.route)) do ids[#ids + 1] = id end
    if #ids == 0 then return false, "The route buys nothing at the AH." end
    ns.db.ahLadders = ns.db.ahLadders or {}
    local i = 0
    local function Next()
        i = i + 1
        if i > #ids then
            if onDone then onDone(#ids) end
            return
        end
        ns.FetchLadder(ids[i], function(ladder)
            if ladder then
                local l = {}
                for k = 1, math.min(#ladder, 60) do l[k] = { math.floor(ladder[k].price + 0.5), ladder[k].qty } end
                ns.db.ahLadders[ids[i]] = { t = time(), l = l }
            end
            Next()
        end)
    end
    Next()
    return true, #ids
end

-- Keep the route as it is now: same start, same crafts, whatever prices or
-- your skill do. Being a point or two ahead just moves you along it.
function SU.LockRoute()
    local route = SU.route
    if not (route and ns.cdb and SU.profID and SU.to and SU.from and SU.to > SU.from) then return false end
    local spells = {}
    for _, s in ipairs(route.steps) do
        if s.c and s.to > s.from and not s.rodFor and not s.toolFor and not s.must then
            spells[#spells + 1] = { s.from, s.to, s.c.spell }
        end
    end
    ns.cdb.suPlan = ns.cdb.suPlan or {}
    ns.cdb.suPlan[SU.profID] = { from = SU.from, to = SU.to, spells = spells, t = time() }
    return true
end

function SU.UnlockRoute()
    if ns.cdb and ns.cdb.suPlan then ns.cdb.suPlan[SU.profID] = nil end
end

function SU.Compute()
    pending = 0
    local profID = SU.Profession()
    -- A locked route whose start lies above your skill (profession dropped
    -- and relearned) or that you have finished is released.
    local plan = SU.Plan(profID)
    local mine = ns.Skill(profID)
    if plan and ((mine and mine < plan.from) or (mine and mine >= plan.to)) then
        ns.cdb.suPlan[profID] = nil
        plan = nil
    end
    local from = SU.StartSkill(profID)
    -- Target at or below the start: nothing to do (an empty route).
    local to = plan and plan.to or math.max(from, db().target)
    local prev = SU.route and { route = SU.route, profID = SU.profID, from = SU.from, live = SU.live }
    SU.live = not plan and not (cdb().suCurrent and cdb().suCurrentProf == profID)
    if SU.live and prev and prev.live then Remember(prev, profID, from) end
    SU.profID, SU.from, SU.to = profID, from, to
    SU.rodOwned = profID == ENCHANTING and SU.RodOwned() or 99
    -- First with the cheapest listing, then once more with what the needed
    -- amounts really cost on the AH (listings read with Check AH).
    wipe(SU.qtyPrice)
    local cands = Candidates(profID)
    SU.cands = cands
    SU.route = OptimiseAH(profID, cands, from, to, SU.StartCap(profID, from))
    if SU.ApplyLadders(SU.route) then
        cands = Candidates(profID)
        SU.cands = cands
        SU.route = OptimiseAH(profID, cands, from, to, SU.StartCap(profID, from))
        SU.ApplyLadders(SU.route, true)
    end
    SU.pending = pending
    return SU.route
end

-- Crafts still to do in a step when your skill is already inside it.
function SU.Remaining(step, live)
    if not step.c then return 0 end
    if step.to <= step.from then return step.count or 1 end   -- a rod: made once
    local start = math.max(step.from, live or step.from)
    if start >= step.to then return 0 end
    if start == step.from then return step.count end
    local e = 0
    for skill = start, step.to - 1 do
        local ch = Chance(skill, step.c)
        if ch <= 0 then break end
        e = e + 1 / ch + (db().margin / 100) * (1 / ch - 1)
    end
    return math.ceil(e - 1e-9)
end

-- What you are short of for a number of crafts (bags + bank). Reagents you
-- craft yourself are broken down into their materials when you lack them.
local function Count(id) return C_Item.GetItemCount(id, true) or 0 end
SU.Count = Count

local function Short(p, qty, list, byID, used)
    local have = math.max(0, Count(p.id) - (used[p.id] or 0))
    local take = math.min(have, qty)
    used[p.id] = (used[p.id] or 0) + take
    local short = qty - take
    if short <= 0 then return end
    if p.from == "craft" and p.sub then
        local crafts = math.ceil(short / p.sub.made)
        for _, sp in ipairs(p.sub.parts) do Short(sp, sp.need * crafts, list, byID, used) end
        return
    end
    local m = byID[p.id]
    if not m then
        m = { id = p.id, short = 0, from = p.from }
        byID[p.id] = m
        list[#list + 1] = m
    end
    m.short = m.short + short
end

-- Returns the missing list and a state: "ok", "vendor" (only merchant items
-- missing) or "missing".
function SU.Missing(step, crafts)
    local list, byID, used = {}, {}, {}
    if not step.c or (crafts or 0) <= 0 then return list, "ok" end
    for _, p in ipairs(step.c.parts) do Short(p, p.need * crafts, list, byID, used) end
    local state = "ok"
    for _, m in ipairs(list) do
        if m.from == "vendor" then
            if state == "ok" then state = "vendor" end
        else
            state = "missing"
        end
    end
    return list, state
end

-- The step you are on right now (and the one after it).
-- A rank step (trainer or Expert book) is still to do while your max skill is
-- below the cap it gives - whatever your skill is. Your skill alone can't tell:
-- 130/150 is past a step at 127 but Expert isn't learned yet.
function SU.TrainPending(s, live)
    local max = ns.skillMax and ns.skillMax[SU.profID]
    if max and max > 0 and ns.Skill(SU.profID) then return max < s.train.cap end
    return s.from >= (live or ns.Skill(SU.profID) or 0)
end

function SU.CurrentStep()
    local route = SU.route
    if not route then return end
    local live = ns.Skill(SU.profID) or SU.from
    for i, s in ipairs(route.steps) do
        if (s.train and SU.TrainPending(s, live)) or (s.c and (live < s.to or (s.to == s.from and s.from >= live))) then
            return s, route.steps[i + 1], live
        end
    end
end

SU.Chance = Chance

-- Alternatives for one step: every craft usable over its range, priced over that range.
function SU.Alternatives(step)
    local out = {}
    for _, c in ipairs(SU.cands or {}) do
        local expected, ok = 0, true
        for skill = step.from, step.to - 1 do
            local ch = Chance(skill, c)
            if ch <= 0 then ok = false break end
            expected = expected + 1 / ch
        end
        if ok then
            local count = math.ceil(expected - 1e-9)
            local learn = (not c.known) and c.learn or 0
            out[#out + 1] = { c = c, count = count, net = c.net * count + learn, learn = learn }
        end
    end
    table.sort(out, function(a, b)
        if a.net ~= b.net then return a.net < b.net end
        return a.c.spell < b.c.spell
    end)
    return out
end

function SU.SetOverride(step, spell)
    -- a locked route takes the new pick for that step
    local plan = SU.Plan(SU.profID)
    if plan and spell then
        for _, o in ipairs(plan.spells) do
            if o[1] < step.to and o[2] > step.from then o[3] = spell end
        end
    end
    local list = db().overrides[SU.profID] or {}
    db().overrides[SU.profID] = list
    for i = #list, 1, -1 do
        local o = list[i]
        if o[1] < step.to and o[2] > step.from then table.remove(list, i) end
    end
    if spell then list[#list + 1] = { step.from, step.to, spell } end
end

function SU.ResetOverrides()
    db().overrides[SU.profID] = nil
end

-- One step into Naowh's Craft Queue (current character, recipe learned).
function SU.QueueStep(step)
    local nf = ns.Naowh()
    local P = nf and nf.Professions
    local queue = P and P.CraftQueue
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    if not (queue and queue.AddWithShopping) then
        print(tag .. "Naowh's Craft Queue is not available.")
        return
    end
    if P.Settings and P.Settings.Get and not (P.Settings.Get("shoppingList") and P.Settings.Get("craftQueue")) then
        print(tag .. "turn on Shopping List and Crafting Queue in Naowh's Professions settings first.")
        return
    end
    local c = step.c
    local need = {}
    for _, p in ipairs(c.parts) do need[p.id] = p.need end
    local name = C_Spell.GetSpellName(c.spell) or ("Recipe " .. c.spell)
    queue.AddWithShopping({ recipeID = c.spell, name = name,
        icon = (c.item and C_Item.GetItemIconByID(c.item)) or C_Spell.GetSpellTexture(c.spell),
        need = need, output = c.item, made = c.made, prof = SU.profID }, step.count)
    print(tag .. ("queued %d x %s (skill %d -> %d)."):format(step.count, name, step.from, step.to))
end

-------------------------------------------------------------------------------
-- UI
-------------------------------------------------------------------------------
local page, rows, status, foot, emptyText, altPop
local widgets = {}
local offset = 0
local display = {}

local PaintSell, SellTooltip
local COLS = {
    { key = "count",  head = "#",       w = 44,  align = "RIGHT" },
    { key = "recipe", head = "Recipe",  w = 290, align = "LEFT" },
    { key = "source", head = "Learn",   w = 110, align = "LEFT" },
    { key = "spent",  head = "Cost",    w = 96,  align = "RIGHT" },
    { key = "ret",    head = "Back",    w = 96,  align = "RIGHT" },
    { key = "sell",   head = "Sell",    w = 36,  align = "CENTER" },
    { key = "range",  head = "Skill",   w = 90,  align = "CENTER" },
    { key = "band",   head = "Chance",  w = 110, align = "LEFT" },
    { key = "net",    head = "Net",     w = 130, align = "LEFT" },
    { key = "queue",  head = "",        w = 60,  align = "CENTER" },
    { key = "mats",   head = "",        w = 52,  align = "CENTER" },
}

-- The Net cell: a small card, red when the step costs you, green when it pays.
local function TintCard(card, net)
    if net and net > 0 then
        card.tint:SetColorTexture(1, 0.25, 0.25, 0.14)
        W.SetBorder(card, 1, 0.4, 0.4, 0.45)
    elseif net and net < 0 then
        card.tint:SetColorTexture(0.3, 1, 0.3, 0.14)
        W.SetBorder(card, 0.4, 1, 0.4, 0.45)
    else
        card.tint:SetColorTexture(0, 0, 0, 0)
        W.SetBorder(card, 1, 1, 1, 0.1)
    end
end

local BAND_COLORS = {
    orange = "|cffff8040", yellow = "|cffffff00", green = "|cff40c040", grey = "|cff808080",
}

local function BandOf(c, skill)
    if skill < c.yellow then return "orange" end
    if skill >= c.grey then return "grey" end
    if skill < math.floor((c.yellow + c.grey) / 2) then return "yellow" end
    return "green"
end

local function RecipeName(c)
    local name = C_Spell.GetSpellName(c.spell)
    if not name and c.item then name = C_Item.GetItemNameByID(c.item) end
    return name or ("Recipe " .. c.spell)
end

local function RecipeIcon(c)
    return (c.item and C_Item.GetItemIconByID(c.item)) or C_Spell.GetSpellTexture(c.spell) or 134400
end

-- A row-shaped object the Sources popup understands.
local function SourceRow(c)
    return { r = c.r, prof = ns.PROF_BY_ID[SU.profID], known = c.known, name = RecipeName(c), icon = RecipeIcon(c) }
end

-- A recipe you can buy (an item, not taught by a trainer): its item ID, its
-- Auction House price in Naowh's scan (or nil) and whether it is in the bags.
function SU.RecipeItem(c)
    local r = c and c.r
    if not (r and r.recipe) or c.known or r.source == "trainer" or r.source == "teacher" then return nil end
    local nf = ns.Naowh()
    local ah = nf and nf.AuctionPrice and nf.AuctionPrice(r.recipe)
    return r.recipe, (ah and ah > 0) and ah or nil, SU.Count(r.recipe) > 0
end

-- The recipe on Naowh's Shopping List, e.g. to buy it at the Auction House
function SU.AddRecipe(c)
    local id, _, have = SU.RecipeItem(c)
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    if not id then return end
    if not (shop and shop.AddItem) then print(tag .. "Naowh's Shopping List is not available.") return end
    local name = C_Item.GetItemNameByID(id) or ("Recipe " .. id)
    if have then print(tag .. name .. " is in your bags already - use it.") return end
    shop.AddItem(id, 1)
    print(tag .. name .. " added to the Shopping List.")
end

-- The Expert book on Naowh's Shopping List (unless it is in the bags)
function SU.AddBook(id)
    local nf = ns.Naowh()
    local shop = nf and nf.Professions and nf.Professions.Shopping
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    if not (shop and shop.AddItem) then print(tag .. "Naowh's Shopping List is not available.") return end
    if SU.Count(id) > 0 then print(tag .. SU.BookName(id) .. " is in your bags already - use it.") return end
    shop.AddItem(id, 1)
    print(tag .. SU.BookName(id) .. " added to the Shopping List.")
end

local function TrainRow(rank)
    return { r = { source = "trainer", t = rank.t, cost = rank.cost }, prof = ns.PROF_BY_ID[SU.profID],
        known = false, name = rank.name, icon = C_Spell.GetSpellTexture(rank.spell or 0) or 136246 }
end
SU.RecipeName, SU.RecipeIcon, SU.SourceRow, SU.TrainRow, SU.BandOf = RecipeName, RecipeIcon, SourceRow, TrainRow, BandOf
SU.BAND_COLORS = BAND_COLORS

local MATS_ICON = {
    ok = "Interface\\RaidFrame\\ReadyCheck-Ready",
    vendor = "Interface\\RaidFrame\\ReadyCheck-Waiting",
    missing = "Interface\\RaidFrame\\ReadyCheck-NotReady",
}
SU.MATS_ICON = MATS_ICON
local DONE_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t"

-- Crafts a row stands for: what is left of the current step, the full count otherwise.
local function RowCrafts(s, live)
    if live and s.from <= live and live < s.to then return SU.Remaining(s, live) end
    return s.count
end

local function StatusText()
    local route = SU.route
    local prof = ns.PROF_BY_ID[SU.profID]
    local parts = { ("|cffffffff%s|r  %d -> %d"):format(prof and prof.name or "?", SU.from or 0, SU.to or 0) }
    local live = ns.Skill(SU.profID)
    local plan = SU.Plan(SU.profID)
    if plan then
        local r, g, b = W.Accent()
        parts[#parts + 1] = ("|cff%02x%02x%02xroute locked|r |cffbbbbbb(your skill %s)|r"):format(r * 255, g * 255, b * 255, live or "?")
    elseif live then
        parts[#parts + 1] = cdb().suCurrent and ("|cffbbbbbbyour skill %d (route starts at your setting)|r"):format(live)
            or ("|cffbbbbbbfollows your skill (%d)|r"):format(live)
    end
    local s = db()
    local ways = {}
    if s.sellVendor then ways[#ways + 1] = "Vendor" end
    if s.sellDE then ways[#ways + 1] = "Disenchant" end
    if s.sellAH then ways[#ways + 1] = "AH" end
    parts[#parts + 1] = #ways > 0 and ("|cffbbbbbbsell: best of " .. table.concat(ways, ", ") .. "|r")
        or "|cffbbbbbbplain cost (nothing sold)|r"
    if (SU.pending or 0) > 0 then parts[#parts + 1] = ("|cffbbbbbbloading %d items...|r"):format(SU.pending) end
    return table.concat(parts, "    ")
end

-------------------------------------------------------------------------------
-- Warnings: one strip above the totals, one chip per thing to look at.
-- level: "bad" (red), "warn" (orange), "info" (grey). Hover: details.
-------------------------------------------------------------------------------
local function ItemName(id) return C_Item.GetItemNameByID(id) or ("item " .. id) end

local function Warnings()
    local out = {}
    local route = SU.route
    local function Add(level, text, title, lines, onClick)
        out[#out + 1] = { level = level, text = text, title = title, lines = lines, onClick = onClick }
    end
    local scan = ns.ScanWarning()
    if scan then Add("bad", "AH scan old", "Naowh AH scan", { scan, "Prices may be wrong until you scan again." }) end
    if not route then return out end
    if route.levelStop then
        local ls = route.levelStop
        Add("warn", ("Stops at %d: level %d"):format(ls.skill, ls.level), "Character level too low",
            { ("%s needs character level %d."):format(ls.rank.name or "The next rank", ls.level),
              "The route ends where the current rank's cap is. Level up, then it goes on." })
    elseif route.reach < (SU.to or 0) then
        Add("bad", ("Stops at %d"):format(route.reach), "No way further",
            { "After this skill no craft or trainer was found with the current options.",
              "Try Recipes from the AH, Allow specialization recipes or a lower Min skill-up chance (Advanced)." })
    end
    local short, unchecked = {}, {}
    for id, e in pairs(SU.ahInfo or {}) do
        if e.short then short[#short + 1] = ("%s: need %d, %d listed"):format(ItemName(id), e.need, e.avail or 0) end
        if e.need > 0 and not e.checked then unchecked[#unchecked + 1] = ItemName(id) end
    end
    local function OpenMats()
        db().showMats = true
        if ns.SUMaterials then ns.SUMaterials.Toggle(true) end
        if ns.SUMatsButton then ns.SUMatsButton:Paint() end
    end
    if #short > 0 then
        table.insert(short, "Counted at 1.5x the dearest listing for the missing part. Click: Materials.")
        Add("bad", ("%d short on the AH"):format(#short - 1), "Not enough on the auction house", short, OpenMats)
    end
    if #unchecked > 0 then
        local lines = { "Every unit is priced at the cheapest listing - big amounts usually cost more.",
            "At the auction house: Materials > Check AH.", " " }
        for i = 1, math.min(#unchecked, 8) do lines[#lines + 1] = unchecked[i] end
        if #unchecked > 8 then lines[#lines + 1] = ("... and %d more"):format(#unchecked - 8) end
        Add("info", ("AH unchecked (%d)"):format(#unchecked), "AH amounts not checked", lines, OpenMats)
    end
    if #(route.tools or {}) > 0 then
        local lines = { "These crafts need a tool in your bags. It is on the Materials list." }
        for _, t in ipairs(route.tools) do lines[#lines + 1] = ItemName(t.id) .. "  " .. ns.Money(t.each or 0) end
        Add("warn", (#route.tools == 1 and ("Buy " .. ItemName(route.tools[1].id)) or ("Buy %d tools"):format(#route.tools)),
            "Tools needed", lines, OpenMats)
    end
    local stations = {}
    for _, s in ipairs(route.steps) do
        local st = s.c and SU.StationOf(s.c.spell, s.c.item)
        if st then stations[st] = (stations[st] or 0) + 1 end
    end
    for st, n in pairs(stations) do
        Add("warn", st .. " needed", "Camp station needed",
            { ("%d step%s can only be crafted next to a %s."):format(n, n == 1 and "" or "s", st),
              "Turn off Tanning Rack / Spinning Wheel under Advanced if you have none." })
    end
    if SU.Plan(SU.profID) then
        Add("info", "Route locked", "Route locked", { "The route stays as it is until you finish it or switch off Lock route." })
    end
    return out
end

local WARN_COLOR = { bad = { 1, 0.35, 0.35 }, warn = { 1, 0.6, 0.2 }, info = { 0.75, 0.75, 0.75 } }
local warnBar, warnChips = nil, {}

local function PaintWarnings()
    if not warnBar then return end
    local list = Warnings()
    local x = 0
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
            chip:SetScript("OnClick", function(self) if self.data and self.data.onClick then self.data.onClick() end end)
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
        chip:SetWidth(chip.text:GetStringWidth() + 26)
        chip:ClearAllPoints()
        chip:SetPoint("LEFT", warnBar, "LEFT", x, 0)
        x = x + chip:GetWidth() + 6
        chip:Show()
    end
    for i = #list + 1, #warnChips do warnChips[i]:Hide() end
    warnBar.none:SetShown(#list == 0)
end

-------------------------------------------------------------------------------
-- Sell column: which way the step's results go (the one the Back value uses)
-------------------------------------------------------------------------------
local SELL_MEDIA = "Interface\\AddOns\\Destroza_Crafts\\media\\"
local SELL_WAYS = {
    vendor = { icon = SELL_MEDIA .. "Vendor", name = "Vendor", text = "Sell the results to a vendor." },
    disenchant = { icon = SELL_MEDIA .. "Disenchant", name = "Disenchant",
        text = "Disenchant the results and sell the dust/essences on the AH (needs an enchanter)." },
    AH = { icon = SELL_MEDIA .. "Auction", name = "Auction House", text = "Sell the results on the AH (after the 5% cut)." },
}
-- Ways for a step, best first: { { key, n, each }, ... }
local function SellWays(s)
    local u = s and s.c and s.c.unit
    if not u or (s.returned or 0) <= 0 then return nil end
    local out = {}
    local produced = s.produced or (s.count or 0) * (u.yield or 1)
    if u.ah and (s.onAH or 0) > 0 then
        out[#out + 1] = { key = "AH", n = s.onAH, each = u.ah }
        local rest = math.floor(produced - s.onAH + 0.5)
        if rest > 0 and u.fbHow and u.fb > 0 then out[#out + 1] = { key = u.fbHow, n = rest, each = u.fb } end
    elseif u.fbHow and u.fb > 0 then
        out[#out + 1] = { key = u.fbHow, n = math.floor(produced + 0.5), each = u.fb }
    end
    return #out > 0 and out or nil
end

PaintSell = function(btn, s)
    if not btn then return end
    local ways = s and SellWays(s)
    btn.ways = ways
    for k, t in ipairs(btn.icons) do
        local w = ways and ways[k]
        if w then
            t:SetTexture(SELL_WAYS[w.key] and SELL_WAYS[w.key].icon or 134400)
            t:ClearAllPoints()
            if #ways == 1 then t:SetPoint("CENTER", btn, "CENTER", 0, 0)
            else t:SetPoint("CENTER", btn, "CENTER", k == 1 and -8 or 8, 0) end
            t:Show()
        else
            t:Hide()
        end
    end
    btn:SetShown(ways ~= nil)
end

SellTooltip = function(self)
    local ways = self.ways
    if not ways then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("What to do with the results", 1, 1, 1)
    for _, w in ipairs(ways) do
        local info = SELL_WAYS[w.key] or { name = w.key, text = "" }
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(("|T%s:16:16|t %s"):format(info.icon or 134400, info.name),
            ("%dx  %s each"):format(w.n, ns.Money(w.each)), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddLine(info.text, 0.85, 0.85, 0.85, true)
    end
    if #ways > 1 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("The AH can't take all of them (your AH share of the listings); the rest goes the other way.",
            0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Only the ways ticked under Sell the results count; the best one is picked.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
end

local PaintRows
local function Paint()
    if not page or not page:IsShown() then return end
    local route = SU.route
    wipe(display)
    if route and SU.live then
        for _, d in ipairs(SU.DoneList(SU.profID)) do
            if d.to <= SU.from then display[#display + 1] = { done = d } end
        end
    end
    for _, s in ipairs(route and route.steps or {}) do display[#display + 1] = s end
    PaintRows()
    status:SetText(StatusText())
    PaintWarnings()
    if route then
        foot.spent:SetValue(ns.MoneyTone(route.spent, "cost"))
        foot.learn:SetValue(ns.MoneyTone(route.learnSpent, "cost"))
        foot.back:SetValue(route.returned > 0 and ns.MoneyTone(route.returned, "gain") or "|cff7777770|r")
        foot.net:SetValue(ns.MoneyNet(route.net))
        foot.net:Tint(route.net > 0 and "cost" or route.net < 0 and "gain" or nil)
        foot.net.label:SetText(route.net > 0 and "NET COST" or route.net < 0 and "NET PROFIT" or "NET")
        foot.crafts:SetValue(("|cffffffff%d|r"):format(route.crafts))
    end
    emptyText:SetShown(#display == 0)
end

-- Only the visible rows: what a scroll step needs (the list, the status,
-- the warnings and the footer stay as they are).
function PaintRows()
    if not page or not page:IsShown() then return end
    local maxOff = math.max(0, #display - #rows)
    offset = math.max(0, math.min(offset, maxOff))
    local myLive = ns.Skill(SU.profID)
    for i, line in ipairs(rows) do
        local s = display[i + offset]
        line.step = s
        if not s then
            line:Hide()
        else
            line:Show()
            local c = line.cells
            local current = not s.done and myLive and s.from <= myLive and myLive < s.to
            line.mark:SetShown(current and true or false)
            -- Steps you are past (route started below your skill) look like finished ones.
            local passed = myLive and not s.done and not SU.live
                and ((s.train and not SU.TrainPending(s, myLive)) or (s.c and s.to <= myLive))
            line:SetAlpha((s.done or passed) and 0.45 or 1)
            line.mats:Hide()
            if s.done then
                local d = s.done
                if d.train then
                    line.icon:SetTexture(C_Spell.GetSpellTexture(d.spell or 0) or 136246)
                    c.recipe:SetText("Train " .. d.train)
                    c.range:SetText(("at %d"):format(d.from))
                else
                    line.icon:SetTexture((d.item and C_Item.GetItemIconByID(d.item)) or C_Spell.GetSpellTexture(d.spell) or 134400)
                    c.recipe:SetText(C_Spell.GetSpellName(d.spell) or (d.item and C_Item.GetItemNameByID(d.item)) or ("Recipe " .. d.spell))
                    c.range:SetText(("%d -> %d"):format(d.from, d.to))
                end
                c.count:SetText(DONE_ICON)
                c.source:SetText("|cff40ff40done|r")
                line.srcBtn:Hide()
                line.queueBtn:Hide()
                line.matsBtn:Hide()
                c.spent:SetText("")
                c.ret:SetText("")
                PaintSell(line.sellBtn, nil)
                c.net:SetText("")
                TintCard(line.netCard, nil)
                c.band:SetText("")
            elseif s.book then
                -- Expert of a secondary profession: a book instead of the trainer
                line.icon:SetTexture(C_Item.GetItemIconByID(s.book) or 133741)
                c.count:SetText("")
                local have = SU.Count(s.book) > 0
                c.recipe:SetText("|cffffd200Book: " .. SU.BookName(s.book) .. "|r"
                    .. (have and "  |cff40ff40(in bags - use it)|r" or ""))
                line.queueBtn:Hide()
                line.matsBtn.step = s
                line.matsBtn:SetShown(not have)
                local _, from = ns.BuyPrice(s.book)
                c.source:SetText(have and "|cff40ff40in bags|r" or from == "ah" and "Auction House"
                    or from == "vendor" and "Vendor" or "|cffff8040not on the AH|r")
                line.srcBtn:Hide()
                c.spent:SetText(ns.MoneyTone(s.cost, "cost"))
                c.ret:SetText("")
                PaintSell(line.sellBtn, nil)
                c.net:SetText(ns.MoneyNet(s.cost))
                TintCard(line.netCard, s.cost)
                c.range:SetText(("at %d"):format(s.from))
                c.band:SetText("")
            elseif s.train then
                line.icon:SetTexture(C_Spell.GetSpellTexture(s.train.spell or 0) or 136246)
                c.count:SetText("")
                c.recipe:SetText("|cffffd200Train " .. (s.train.name or "next rank") .. "|r"
                    .. (s.artisanQuest and "  |cffbbbbbb(needs a quest first)|r" or ""))
                line.queueBtn:Hide()
                line.matsBtn:Hide()
                local trow = TrainRow(s.train)
                local ttxt, tclick = ns.SourceText(trow)
                c.source:SetText(ttxt ~= "" and ttxt or "Trainer")
                line.srcBtn.row = trow
                line.srcBtn:SetShown(tclick)
                c.spent:SetText(ns.MoneyTone(s.cost, "cost"))
                c.ret:SetText("")
                PaintSell(line.sellBtn, nil)
                c.net:SetText(ns.MoneyNet(s.cost))
                TintCard(line.netCard, s.cost)
                c.range:SetText(("at %d"):format(s.from))
                c.band:SetText("")
            else
                local cc = s.c
                line.icon:SetTexture(RecipeIcon(cc))
                local crafts = RowCrafts(s, myLive)
                c.count:SetText(crafts .. "x")
                if not passed then
                    local _, state = SU.Missing(s, crafts)
                    line.mats:SetTexture(MATS_ICON[state])
                    line.mats:Show()
                end
                local name = RecipeName(cc)
                if cc.made > 1 then name = name .. (" |cffbbbbbb(x%d)|r"):format(cc.made) end
                if s.forced then name = name .. " |cffffd200(your pick)|r" end
                if cc.cooldown then name = name .. " |cffbbbbbb(cooldown each)|r" end
                if s.rodFor then name = name .. " |cffbbbbbb(rod for the next enchants)|r" end
                if s.toolFor then name = name .. " |cffbbbbbb(tool - you have none)|r" end
                c.recipe:SetText(name)
                local srow = SourceRow(cc)
                local txt, clickable = ns.SourceText(srow)
                if cc.known then txt = "|cff40ff40learned|r" end
                c.source:SetText(txt)
                line.srcBtn.row = srow
                line.srcBtn:SetShown(clickable and not cc.known)
                c.spent:SetText(ns.MoneyTone(s.spent + (s.learnHere or 0), "cost"))
                c.ret:SetText(s.returned > 0 and ns.MoneyTone(s.returned, "gain") or "|cff777777-|r")
                PaintSell(line.sellBtn, s)
                line.queueBtn.step = s
                line.queueBtn:SetShown(cc.known and true or false)
                line.matsBtn.step = s
                line.matsBtn:Show()
                local stepNet = s.spent + (s.learnHere or 0) - s.returned
                c.net:SetText(ns.MoneyNet(stepNet))
                TintCard(line.netCard, stepNet)
                c.range:SetText(s.to > s.from and ("%d -> %d"):format(s.from, s.to) or ("at %d"):format(s.from))
                local b1, b2 = BandOf(cc, s.from), BandOf(cc, math.max(s.from, s.to - 1))
                local txtBand = BAND_COLORS[b1] .. b1 .. "|r"
                if b2 ~= b1 then txtBand = txtBand .. " > " .. BAND_COLORS[b2] .. b2 .. "|r" end
                c.band:SetText(txtBand)
            end
        end
    end
end

-- The route is planned only on "Plan Route" (and after deliberate route
-- actions: picking an alternative, locking, Check AH, ...). Opening the tab,
-- changing a setting or a skill point only repaint what is there - planning
-- every recipe of a profession took seconds.
local dirty = false
local planBtn
local function PaintPlanButton()
    if not planBtn then return end
    local r, g, b = W.Accent()
    if dirty or not SU.route then
        planBtn.text:SetTextColor(r, g, b, 1)
    else
        planBtn.text:SetTextColor(1, 1, 1, 1)
    end
end

local function Refresh(force)
    if not page or not page:IsShown() then return end
    for _, w in ipairs(widgets) do if w.Update then w:Update() end end
    if not ns.NaowhReady() then
        SU.route = nil
        emptyText:SetText("Naowh Forever: Professions is not loaded.")
        Paint()
        return
    end
    local prof = SU.Profession()
    if force ~= true then
        -- no planning here: keep the route of this profession, if there is one
        if SU.route and SU.profID ~= prof then SU.route = nil end
        if not SU.route then
            SU.profID = prof
            SU.from = SU.StartSkill(prof)
            SU.to = math.max(SU.from, db().target)
            emptyText:SetText("Press |cffffd200Plan Route|r (top right) to work out the cheapest route.")
        end
        Paint()
        PaintPlanButton()
        if ns.SUMaterials then ns.SUMaterials.Update() end
        return
    end
    dirty = false
    local before = SU.live and #SU.DoneList(SU.Profession()) or 0
    local fromBefore = SU.from
    SU.Recalc()
    -- Skill went up: scroll so the step you are on sits near the top.
    if SU.live and (SU.from ~= fromBefore or #SU.DoneList(SU.profID) ~= before) then
        offset = math.max(0, #SU.DoneList(SU.profID) - 2)
    end
    if SU.to and SU.from and SU.to <= SU.from then
        emptyText:SetText(("Target reached - you are at %d already.\nRaise the target to plan further."):format(SU.from))
    else
        emptyText:SetText("No route found - try other options.")
    end
    Paint()
    PaintPlanButton()
    if ns.SUMaterials then ns.SUMaterials.Update() end
    if ns.SUTracker then ns.SUTracker.Sync(false) end
end
-- deliberate route actions plan right away
local function Replan() SU.replans = 0; Refresh(true) end
SU.Refresh = Refresh
function SU.QueueRefresh() if page and page:IsShown() then return SU.SettingChanged() end end
SU.Replan = Replan

-- Compute the route without the window (the Tracker uses this too).
function SU.Recalc()
    if not ns.NaowhReady() then SU.route = nil return end
    ns.ReadSkills()
    SU.Compute()
    for _, s in ipairs(SU.route.steps) do
        local spell, mine = Override(SU.profID, s.from)
        if s.c and mine and spell == s.c.spell then s.forced = true end
    end
end

function SU.PageShown()
    return page and page:IsShown() and true or false
end

-- Bags changed: the material checks only need a repaint.
local bagWait = CreateFrame("Frame")
bagWait:RegisterEvent("BAG_UPDATE_DELAYED")
local bagQueued = false
bagWait:SetScript("OnEvent", function()
    if bagQueued then return end
    bagQueued = true
    C_Timer.After(0.5, function()
        bagQueued = false
        if page and page:IsShown() then Paint() end
        if ns.SUTracker then ns.SUTracker.Sync(false) end
    end)
end)

local queued = false
local function QueueRefresh()
    dirty = true      -- a setting changed: the route waits for Plan Route
    if queued then return end
    queued = true
    C_Timer.After(0.15, function() queued = false; Refresh() end)
end
SU.SettingChanged = QueueRefresh

-- Item data arriving (vendor prices of results): plan again with it, at most
-- every 2 s and three times per Plan Route. Not after a setting changed: then
-- the route waits for Plan Route.
local MAX_REPLANS = 3
local itemWait = CreateFrame("Frame")
itemWait:RegisterEvent("GET_ITEM_INFO_RECEIVED")
local itemQueued = false
itemWait:SetScript("OnEvent", function()
    if itemQueued or not (page and page:IsShown()) or (SU.pending or 0) == 0 then return end
    itemQueued = true
    C_Timer.After(2, function()
        itemQueued = false
        local again = SU.route and not dirty and (SU.replans or 0) < MAX_REPLANS
        if again then SU.replans = (SU.replans or 0) + 1 end
        Refresh(again and true or nil)
    end)
end)

-------------------------------------------------------------------------------
-- Alternatives popup
-------------------------------------------------------------------------------
local MAX_ALT = 14

local function ShowAlternatives(step, anchor)
    if not altPop then
        altPop = CreateFrame("Frame", "Destroza_VendorCraftsAlternatives", UIParent)
        altPop:SetSize(470, 100)
        altPop:SetFrameStrata("DIALOG")
        altPop:SetClampedToScreen(true)
        altPop:EnableMouse(true)
        W.Skin(altPop, 0.97, 0.12)
        tinsert(UISpecialFrames, altPop:GetName())
        W.CloseOnOutsideClick(altPop)
        altPop.title = W.Text(altPop, 13, 1)
        altPop.title:SetPoint("TOPLEFT", 10, -10)
        local close = CreateFrame("Button", nil, altPop)
        close:SetSize(20, 20)
        close:SetPoint("TOPRIGHT", -4, -4)
        close.text = W.Text(close, 14, 0.6)
        close.text:SetPoint("CENTER")
        close.text:SetText("x")
        close:SetScript("OnClick", function() altPop:Hide() end)
        altPop.reset = W.Button(altPop, "Back to automatic", 140, 22, function()
            SU.SetOverride(altPop.step, nil)
            altPop:Hide()
            Replan()
        end)
        altPop.reset:SetPoint("TOPRIGHT", -30, -6)
        altPop.lines = {}
        for i = 1, MAX_ALT do
            local b = CreateFrame("Button", nil, altPop)
            b:SetHeight(20)
            b:SetPoint("TOPLEFT", 8, -34 - (i - 1) * 21)
            b:SetPoint("RIGHT", altPop, "RIGHT", -8, 0)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            local r, g, bl = W.Accent()
            hl:SetColorTexture(r, g, bl, 0.12)
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetSize(16, 16)
            b.icon:SetPoint("LEFT", 2, 0)
            b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            b.name = W.Text(b, 11, 1)
            b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
            b.name:SetWidth(220)
            b.info = W.Text(b, 10, W.DIM_A)
            b.info:SetPoint("LEFT", b.name, "RIGHT", 6, 0)
            b.info:SetWidth(90)
            b.cost = W.Text(b, 11, 1)
            b.cost:SetPoint("RIGHT", -4, 0)
            b.cost:SetJustifyH("RIGHT")
            b:SetScript("OnClick", function(self)
                if not self.alt then return end
                SU.SetOverride(altPop.step, self.alt.c.spell)
                altPop:Hide()
                Replan()
            end)
            altPop.lines[i] = b
        end
    end
    altPop.step = step
    altPop.title:SetText(("Skill %d -> %d: alternatives"):format(step.from, step.to))
    local alts = SU.Alternatives(step)
    local currentNet
    for _, a in ipairs(alts) do if a.c == step.c then currentNet = a.net end end
    local n = 0
    for _, a in ipairs(alts) do
        n = n + 1
        if n > MAX_ALT then break end
        local b = altPop.lines[n]
        b.alt = a
        b.icon:SetTexture(RecipeIcon(a.c))
        local name = RecipeName(a.c)
        if a.c == step.c then name = "|cffffd200> |r" .. name end
        if a.c.cooldown then name = name .. " |cffbbbbbb(cooldown)|r" end
        if a.c.gated then name = name .. " |cffff9933(" .. a.c.gated .. ")|r" end
        b.name:SetText(name)
        local src = a.c.known and "|cff40ff40learned|r" or (select(1, ns.SourceText(SourceRow(a.c))))
        b.info:SetText(("%dx  %s"):format(a.count, src or ""))
        local diff = currentNet and (a.net - currentNet) or 0
        local diffTxt = (a.c == step.c) and "" or (diff >= 0 and (" |cffff5050+" .. ns.Money(diff) .. "|r")
            or (" |cff40ff40" .. ns.Money(diff) .. "|r"))
        b.cost:SetText(ns.Money(a.net) .. diffTxt)
        b:Show()
    end
    for i = n + 1, MAX_ALT do altPop.lines[i]:Hide() end
    altPop:SetHeight(40 + math.min(n, MAX_ALT) * 21 + 8)
    W.AtCursor(altPop)
    altPop:Show()
end
SU.ShowAlternatives = function(step, anchor) return ShowAlternatives(step, anchor) end

-------------------------------------------------------------------------------
-- Row tooltip
-------------------------------------------------------------------------------
local function RowTooltip(line)
    local s = line.step
    if not s then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if s.done then
        GameTooltip:AddLine("Finished", 0.25, 1, 0.25)
        GameTooltip:AddLine("You crafted past this step already.", 0.85, 0.85, 0.85, true)
        GameTooltip:AddLine("Right-click: menu (clear the finished steps)", 0.6, 0.8, 1)
        GameTooltip:Show()
        return
    end
    if s.book then
        GameTooltip:SetItemByID(s.book)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("Expert comes from this book, not from the trainer: use it to raise your cap to %d.")
            :format(s.train.cap), 1, 0.82, 0, true)
        if SU.Count(s.book) > 0 then
            GameTooltip:AddLine("You have it in your bags.", 0.25, 1, 0.25)
        else
            local price, from = ns.BuyPrice(s.book)
            if price then
                GameTooltip:AddDoubleLine(from == "vendor" and "Vendor" or "Auction House", ns.Money(price), 0.8, 0.8, 0.8, 1, 1, 1)
            else
                GameTooltip:AddLine("Not in Naowh's last scan - a few vendors sell it too.", 1, 0.5, 0.25, true)
            end
            GameTooltip:AddLine("Mats: put the book on Naowh's Shopping List.", 0.6, 0.8, 1)
        end
        GameTooltip:Show()
        return
    end
    if s.train then
        GameTooltip:AddLine("Train " .. (s.train.name or "next rank"), 1, 1, 1)
        GameTooltip:AddLine(("Raises your cap to %d. Costs %s."):format(s.train.cap, ns.Money(s.cost)), 0.85, 0.85, 0.85, true)
        if s.artisanQuest then
            GameTooltip:AddLine("Artisan of this profession needs a quest first - the trainer only teaches it after that.",
                1, 0.6, 0.2, true)
        end
        GameTooltip:AddLine("Click Trainer for the nearest trainers.", 0.6, 0.8, 1)
        GameTooltip:Show()
        return
    end
    local c = s.c
    if c.item then GameTooltip:SetItemByID(c.item) else GameTooltip:SetSpellByID(c.spell) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("%dx for skill %d -> %d"):format(s.count, s.from, s.to), 1, 0.82, 0)
    local station = SU.StationOf(c.spell, c.item)
    if station then GameTooltip:AddLine("Needs a " .. station .. " nearby", 1, 0.5, 0.25) end
    for _, id in ipairs(c.tools or {}) do
        local have = SU.Count(id) > 0
        GameTooltip:AddLine(("Tool: %s%s"):format(C_Item.GetItemNameByID(id) or ("item " .. id),
            have and "  |cff50e050(you have it)|r" or "  |cffff9040(in the Materials list)|r"), 1, 1, 1)
    end
    if s.must then GameTooltip:AddLine("Made once: you need it for transmutes (Arcanite).", 0.6, 0.8, 1, true) end
    if s.toolFor then GameTooltip:AddLine("Made once: a tool the next crafts need.", 0.6, 0.8, 1, true) end
    GameTooltip:AddLine("Reagents per craft", 1, 0.82, 0)
    for _, p in ipairs(c.parts) do
        local pname = C_Item.GetItemNameByID(p.id) or ("item " .. p.id)
        GameTooltip:AddDoubleLine(("%dx %s  |cffbbbbbb%s|r"):format(p.need, pname,
            p.from == "vendor" and "merchant" or p.from == "craft" and "you craft it" or "AH"),
            ns.Money(p.each * p.need), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Cost per craft", ns.Money(c.cost), 1, 1, 1, 1, 1, 1)
    if c.ret > 0 then
        GameTooltip:AddDoubleLine("Back per craft (" .. (c.how or "?") .. ")", ns.Money(c.ret), 1, 1, 1, 1, 1, 1)
    end
    if c.unit and c.unit.ah and s.produced then
        GameTooltip:AddLine(("AH: %d of %d results (%d%% of %d listings), the rest %s")
            :format(s.onAH, math.floor(s.produced), db().ahShare, c.unit.listed,
                c.unit.fbHow and ("to " .. c.unit.fbHow) or "unsold"), 0.8, 0.8, 0.8, true)
    end
    if s.learnHere and s.learnHere > 0 then
        GameTooltip:AddDoubleLine("Learning the recipe", ns.Money(s.learnHere), 1, 1, 1, 1, 1, 1)
    end
    local crafts = RowCrafts(s, ns.Skill(SU.profID))
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("Your materials for %d crafts (bags + bank)"):format(crafts), 1, 0.82, 0)
    for _, p in ipairs(c.parts) do
        local pname = C_Item.GetItemNameByID(p.id) or ("item " .. p.id)
        local have, need = Count(p.id), p.need * crafts
        local ok = have >= need
        GameTooltip:AddDoubleLine(pname, ("%d / %d"):format(have, need), 1, 1, 1,
            ok and 0.3 or 1, ok and 1 or 0.35, ok and 0.3 or 0.35)
    end
    local missing, state = SU.Missing(s, crafts)
    if state == "vendor" then
        GameTooltip:AddLine("Only merchant items missing - buy them at a vendor.", 1, 0.82, 0, true)
    elseif state == "missing" then
        local names = {}
        for _, m in ipairs(missing) do
            names[#names + 1] = ("%dx %s"):format(m.short, C_Item.GetItemNameByID(m.id) or ("item " .. m.id))
        end
        GameTooltip:AddLine("Missing: " .. table.concat(names, ", "), 1, 0.35, 0.35, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: alternatives for this step   Right-click: menu", 0.6, 0.8, 1)
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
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
        Place(W.Check(side, label, function() return db()[key] end,
            function(v)
                db()[key] = v
                for _, w in ipairs(widgets) do if w.Update then w:Update() end end   -- the toggles in the top row
                QueueRefresh()
            end, tip), 19)
    end
    local function Legacy(label, key, minV, maxV, step, fmt, tip, icon, edit)
        y = y - 2
        Place(ns.Legacy.Bind(W.Slider(side, label, minV, maxV, step, function() return ns.Legacy.Get(key) end,
            function(v) ns.Legacy.Set(key, v); QueueRefresh() end, fmt, tip, icon, edit), key), 34)
    end
    local function Slider(label, key, minV, maxV, step, fmt, tip, icon, shared, edit)
        local store = shared and function() return ns.db end or db
        y = y - 2
        Place(W.Slider(side, label, minV, maxV, step, function() return store()[key] end,
            function(v) store()[key] = v; QueueRefresh() end, fmt, tip, icon, edit), 34)
    end
    local function SpellIcon(spellID, fallback)
        local tex = spellID and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
        return tex or fallback
    end

    Head("Professions")
    for _, p in ipairs(ns.PROFESSIONS) do
        local row = W.Check(side, p.name, function() return SU.Profession() == p.id end, function()
            if SU.Profession() == p.id then return end
            cdb().suProf = p.id
            cdb().suCurrent = nil
            offset = 0
            for _, w in ipairs(widgets) do if w.Update then w:Update() end end
            QueueRefresh()
        end, "Plan the route for this profession (one at a time). Not learned yet: planned from skill 1.",
            ns.PROF_ICONS and ns.PROF_ICONS[p.id])
        -- your skill next to the name; professions you don't have in grey
        local update = row.Update
        function row:Update()
            update(self)
            local skill = ns.Skill(p.id)
            local cap = ns.skillMax and ns.skillMax[p.id]
            if skill then
                self.label:SetText(p.name .. ("  |cff8c8c8c%d%s|r"):format(skill, cap and cap > 0 and ("/" .. cap) or ""))
            else
                self.label:SetText("|cff7a7a7a" .. p.name .. "|r")
            end
            if self.icon then self.icon:SetDesaturated(not skill) end
        end
        row:Update()
        Place(row, W.CHECK_ROW)
    end

    Head("Skill")
    y = y - 2
    Place(W.RangeSlider(side, "Route", 1, 300,
        function()
            local prof = SU.Profession()
            local plan = SU.Plan(prof)
            local from = SU.StartSkill(prof)
            local to = plan and plan.to or db().target
            return from, math.max(from + 1, to)
        end,
        function(from, to)
            local prof = SU.Profession()
            local mine = math.max(1, ns.Skill(prof) or 1)
            -- back at your own skill: follow it again
            if from == mine then cdb().suCurrent = nil else cdb().suCurrent, cdb().suCurrentProf = from, prof end
            db().target = to
            QueueRefresh()
        end,
        "Where the route starts and where it ends. The start follows your skill until you move it.",
        { marker = function() return ns.Skill(SU.Profession()) end, markerTip = "Yellow tick: your skill (%d)" })
        :SetActiveWhen(function() return not SU.Plan(SU.Profession()) end,
            "Route locked: unlock it to change start or target."), 42)
    local half = math.floor((SIDEBAR_W - 20 - 6) / 2)
    local mine = W.Button(side, "Start: my skill", half, 18, function()
        cdb().suCurrent = nil
        for _, w in ipairs(widgets) do if w.Update then w:Update() end end
        QueueRefresh()
    end, "The route starts at your current skill and follows it while you craft.")
    mine:SetPoint("TOPLEFT", side, "TOPLEFT", 10, y)
    y = y - 22
    local maxBtn = W.Button(side, "Target: max", half, 18, function()
        local prof = SU.Profession()
        local cap = SU.MaxForLevel(prof)
        db().target = math.max(2, cap)
        for _, w in ipairs(widgets) do if w.Update then w:Update() end end
        QueueRefresh()
        local now = ns.Skill(prof)
        if now and now >= cap then
            print(("|cffffd200%s:|r level %d: %s can't go past %d yet (next rank needs a higher level)."):format(
                ns.NAME, UnitLevel("player"), ns.PROF_BY_ID[prof] and ns.PROF_BY_ID[prof].name or "this profession", cap))
        end
    end, "Sets the target to the highest rank this character can train at its level (Journeyman 10, Expert 20, Artisan 35).")
    maxBtn:SetPoint("LEFT", mine, "RIGHT", 6, 0)

    Head("Sell the results")
    Check("Vendor", "sellVendor", "Results go to a vendor.")
    Check("Disenchant", "sellDE", "Results get disenchanted and the dust/essences sold on the AH (needs an enchanter).")
    Check("Auction House", "sellAH", "Results get sold on the AH (after the 5% cut) - only when they are listed often enough.")

    ---------------------------------------------------------------------------
    -- Advanced: everything you set once (or rarely), folded away by default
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

    Slider("AH: min listings of a result", "minListed", 0, 500, 5, nil,
        "With Auction House ticked, a result counts as sellable only with at least this many listings.")
    Slider("AH: max share of listings", "ahShare", 0, 100, 5, function(v) return v .. "%" end,
        "How much the market takes: at most this share of the current listings counts as sold on the AH (e.g. 20% of 50 listings = 10 results). The rest counts at the vendor or disenchant value if ticked, otherwise as unsold.")
    Check("Include recipe cost", "recipeCost", "Add what learning each recipe costs (trainer or vendor).")
    Check("Allow specialization recipes", "allowSpec", "Also recipes for a specialization, e.g. Tribal Leatherworking or Armorsmith.")
    Check("Tanning Rack / Spinning Wheel", "allowStation",
        "Also recipes that need a camp station next to you: Tanning Rack (Leatherworking 125, blueprint from Razorclaw the Butcher in Shadowfang Keep) or Spinning Wheel. Sewing Machine and Loom recipes (skill 300) are never used.")
    Check("Recipes from the AH", "ahRecipes", "Also drop or quest recipes, priced at their AH price.")
    Check("Craft your reagents", "craftOwn",
        "Make reagents like bolts, cured leather or vials yourself in this profession when that is cheaper than buying them.")
    Slider("Margin of success", "margin", 0, 100, 10, function(v) return v == 0 and "off" or (v .. "%") end,
        "Extra crafts where a skill-up isn't guaranteed: 100% doubles the expected misses, so you rarely end a step short.")
    Slider("Cooldown crafts", "cdMax", 0, 10, 1, function(v) return v == 0 and "never" or (v .. "x") end,
        "How often the route may use a recipe with a cooldown (transmutes, Arcanite, Mooncloth). 0 = never.")
    Slider("Min skill-up chance", "minChance", 0, 100, 5, function(v) return v .. "%" end,
        "Skip a craft once its chance of a skill point falls below this.")
    AdvHead("Legacy talents")
    Place(ns.Legacy.Button(side, SIDEBAR_W - 20), 30)
    Legacy("Working Overtime", "overtime", 0, 5, 1, function(v) return ("Rank %d/5"):format(v) end,
        "Legacy talent: +4% skill-up chance per rank (rank 5 = x1.2, up to 100%).",
        SpellIcon(1225451, "Interface\\Icons\\INV_Misc_PocketWatch_01"), W.EditRank(1))
    Legacy("Bartering", "vendorDiscount", 0, 10, 5, function(v) return ("Rank %d/2  (%d%%)"):format(v / 5, v) end,
        "Legacy talent: merchant reagents cost less. Same setting as on the Profit Crafts tab.",
        SpellIcon(1225459, "Interface\\Icons\\INV_Misc_Coin_02"), W.EditRank(5))
    Legacy("Master Chef", "cookExtra", 0, 50, 10, function(v) return ("Rank %d/5  (%d%%)"):format(v / 10, v) end,
        "Legacy talent: extra cooking results, so cooked food returns more when sold. Same setting as on the Profit Crafts tab.",
        SpellIcon(1225457, "Interface\\Icons\\INV_Misc_Food_15"), W.EditRank(10))
    for i = advStart, #widgets do adv[#adv + 1] = widgets[i] end
    local yFull = y

    -- the folded-away settings that differ from the defaults, for the button's label
    local function Changed()
        local s, n = db(), 0
        for k, v in pairs({ recipeCost = true, allowSpec = false, allowStation = false, ahRecipes = false,
            craftOwn = false, margin = 0, cdMax = 0, minChance = 10 }) do
            if s[k] ~= nil and s[k] ~= v then n = n + 1 end
        end
        return n
    end
    local function PaintAdv()
        local open = db().advanced and true or false
        for _, w in ipairs(adv) do w:SetShown(open) end
        local r, g, b = W.Accent()
        local n = Changed()
        advBtn.text:SetText("ADVANCED" .. (n > 0 and ("  |cff%02x%02x%02x%d changed|r"):format(r * 255, g * 255, b * 255, n) or ""))
        advBtn.arrow:SetText(open and "-" or "+")
        advBtn.arrow:SetTextColor(r, g, b, 1)
        -- the sidebar scrolls when Advanced doesn't fit the window
        if area then area:SetContentHeight((open and -yFull or -yFold) + 8) end
    end
    advBtn:SetScript("OnClick", function() db().advanced = not db().advanced; PaintAdv() end)
    advBtn:SetScript("OnEnter", function(self)
        local r, g, b = W.Accent(); W.SetBorder(self, r, g, b, 0.8)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Advanced settings", 1, 1, 1)
        GameTooltip:AddLine("Start skill, AH limits, recipe options, margin, cooldowns, skill-up chance and your Legacy talents. Usually set once.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    advBtn:SetScript("OnLeave", function(self) W.SetBorder(self, 1, 1, 1, 0.12); GameTooltip:Hide() end)
    widgets[#widgets + 1] = { Update = PaintAdv }
    PaintAdv()
end

local function BuildList(list)
    status = W.Text(list, 11, 1)
    status:SetPoint("TOPLEFT", 4, -6)
    status:SetPoint("RIGHT", list, "RIGHT", -558, 0)
    local refresh = W.Button(list, "Plan Route", 86, 22, function() Replan() end,
        "Works out the cheapest route with the current settings, prices and skill. Opening the tab, changing a setting or gaining a skill point does not plan by itself (that took seconds); the button glows in your accent colour when the route is out of date.")
    planBtn = refresh
    refresh:HookScript("OnLeave", function() PaintPlanButton() end)
    refresh:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -2)
    local reset = W.Button(list, "Reset my picks", 110, 22, function()
        SU.ResetOverrides()
        Replan()
    end, "Forget the alternatives you picked for this profession.")
    reset:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
    local lockBtn = W.LockCheck(list, "Lock route", function() return SU.Plan(SU.profID) and true or false end,
        function(v)
            if v then SU.LockRoute() else SU.UnlockRoute() end
            Replan()
        end, "Keeps this route from start to end: same crafts, even when prices change or you are a point or two ahead. Your skill only moves you along it; if you fall short, the step shows the extra crafts. Adding everything to the Shopping List locks the route too. Switch off to unlock.")
    lockBtn:SetSize(128, 20)
    lockBtn:SetPoint("RIGHT", reset, "LEFT", -10, 0)
    widgets[#widgets + 1] = lockBtn
    local trackBtn = W.Button(list, "Tracker", 76, 22, function()
        if ns.SUTracker then ns.SUTracker.Toggle() end
    end, "A small window for crafting: the step you are on, crafts left and your materials. Stays open without this window (also Ctrl + left-click on the minimap button).")
    trackBtn:SetPoint("RIGHT", lockBtn, "LEFT", -10, 0)
    local sell = W.SellToggles(list, 22, db, function()
        for _, w in ipairs(widgets) do if w.Update then w:Update() end end
        QueueRefresh()
    end, {
        sellVendor = "Results go to a vendor.",
        sellDE = "Results get disenchanted and the dust/essences sold on the AH (needs an enchanter).",
        sellAH = "Results get sold on the AH (after the 5% cut) - only when they are listed often enough.",
    })
    sell:SetPoint("RIGHT", trackBtn, "LEFT", -10, 0)
    widgets[#widgets + 1] = sell

    local headBar = CreateFrame("Frame", nil, list)
    headBar:SetPoint("TOPLEFT", 0, -30)
    headBar:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    headBar:SetHeight(20)
    W.Skin(headBar, 0.25, 0, 0, 0, 0)
    local x = 6
    for _, col in ipairs(COLS) do
        local h = W.Text(headBar, 10, W.DIM_A)
        h:SetPoint("LEFT", headBar, "LEFT", x, 0)
        h:SetWidth(col.w)
        h:SetJustifyH(col.align)
        h:SetText(col.head)
        x = x + col.w + 6
    end

    local body = CreateFrame("Frame", nil, list)
    body:SetPoint("TOPLEFT", 0, -52)
    body:SetPoint("BOTTOMRIGHT", 0, 84)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d) offset = offset - d * 3; PaintRows() end)

    local count = math.floor((list.fixedHeight - 52 - 86) / ROW_H)

    -- Warnings strip, just above the totals
    warnBar = CreateFrame("Frame", nil, list)
    warnBar:SetPoint("BOTTOMLEFT", 0, 58)
    warnBar:SetPoint("BOTTOMRIGHT", 0, 58)
    warnBar:SetHeight(22)
    warnBar.none = W.Text(warnBar, 11, 0.45)
    warnBar.none:SetPoint("LEFT", 4, 0)
    warnBar.none:SetText("|cff50e050OK|r  No warnings for this route.")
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
        line.mark:SetColorTexture(r, g, b, 1)
        line.cells = {}
        local cx = 6
        for _, col in ipairs(COLS) do
            local fs = W.Text(line, 11, 1)
            if col.key == "queue" then
                local qb = W.Button(line, "Queue", col.w - 4, ROW_H - 6, function(self)
                    if self.step then SU.QueueStep(self.step) end
                end, "Put this step into Naowh's Craft Queue (it adds the missing materials to the Shopping List).")
                qb:SetPoint("LEFT", line, "LEFT", cx + 2, 0)
                qb:SetFrameLevel(line:GetFrameLevel() + 2)
                line.queueBtn = qb
                fs:SetPoint("LEFT", line, "LEFT", cx, 0)
                fs:SetWidth(col.w)
            elseif col.key == "mats" then
                local mb = W.Button(line, "Mats", col.w - 4, ROW_H - 6, function(self)
                    if self.step and self.step.book then SU.AddBook(self.step.book) return end
                    if self.step and ns.SUMaterials then ns.SUMaterials.AddStep(self.step) end
                end, "Put only this step's materials on Naowh's Shopping List - just what is missing in your bags. Doesn't touch the Craft Queue.")
                mb:SetPoint("LEFT", line, "LEFT", cx + 2, 0)
                mb:SetFrameLevel(line:GetFrameLevel() + 2)
                line.matsBtn = mb
                fs:SetPoint("LEFT", line, "LEFT", cx, 0)
                fs:SetWidth(col.w)
            elseif col.key == "net" then
                local card = CreateFrame("Frame", nil, line)
                card:SetPoint("LEFT", line, "LEFT", cx, 0)
                card:SetSize(col.w, ROW_H - 4)
                W.Skin(card, 0, 0.1)
                card.tint = card:CreateTexture(nil, "BACKGROUND")
                card.tint:SetAllPoints()
                line.netCard = card
                fs:SetParent(card)
                fs:SetPoint("LEFT", card, "LEFT", 8, 0)
                fs:SetWidth(col.w - 12)
                W.SetFont(fs, 13)
            elseif col.key == "sell" then
                -- what to do with the results: vendor / disenchant / AH (icons as in Destroza_QoL)
                local sb = CreateFrame("Button", nil, line)
                sb:SetPoint("LEFT", line, "LEFT", cx, 0)
                sb:SetSize(col.w, ROW_H)
                sb:SetFrameLevel(line:GetFrameLevel() + 2)
                sb.icons = {}
                for k = 1, 2 do
                    local t = sb:CreateTexture(nil, "ARTWORK")
                    t:SetSize(16, 16)
                    sb.icons[k] = t
                end
                sb:SetScript("OnEnter", SellTooltip)
                sb:SetScript("OnLeave", GameTooltip_Hide)
                sb:Hide()
                line.sellBtn = sb
                fs:SetPoint("LEFT", line, "LEFT", cx, 0)
                fs:SetWidth(col.w)
            elseif col.key == "recipe" then
                line.icon = line:CreateTexture(nil, "ARTWORK")
                line.icon:SetSize(18, 18)
                line.icon:SetPoint("LEFT", line, "LEFT", cx, 0)
                line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                fs:SetPoint("LEFT", line, "LEFT", cx + 24, 0)
                fs:SetWidth(col.w - 46)
                line.mats = line:CreateTexture(nil, "OVERLAY")
                line.mats:SetSize(16, 16)
                line.mats:SetPoint("LEFT", line, "LEFT", cx + col.w - 18, 0)
            else
                fs:SetPoint("LEFT", line, "LEFT", cx, 0)
                fs:SetWidth(col.w)
            end
            fs:SetJustifyH(col.align)
            line.cells[col.key] = fs
            if col.key == "source" then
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
                    GameTooltip:AddLine(ns.SourceTooltipLine(self.row) or "Where to learn it", 1, 1, 1, true)
                    GameTooltip:AddLine("Click: every seller/trainer with waypoints", 0.6, 0.8, 1)
                    GameTooltip:AddLine("Shift-click: waypoint to the nearest", 0.6, 0.8, 1)
                    GameTooltip:Show()
                end)
                btn:SetScript("OnLeave", GameTooltip_Hide)
                line.srcBtn = btn
            end
            cx = cx + col.w + 6
        end
        line:SetScript("OnEnter", RowTooltip)
        line:SetScript("OnLeave", GameTooltip_Hide)
        line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        line:SetScript("OnClick", function(self, button)
            if W.JustClosed(button) then return end
            local step = self.step
            if button == "RightButton" then
                if not step then return end
                GameTooltip:Hide()
                if step.done then
                    W.OpenMenu("Finished step", {
                        { text = "Clear the finished steps", func = function() SU.ClearDone(SU.profID); Paint() end },
                    })
                    return
                end
                local cc = step.c
                if not cc then
                    local srow = self.srcBtn and self.srcBtn.row
                    W.OpenMenu("Training", {
                        { text = "Where to train", disabled = not srow, func = function() ns.ShowSources(srow, self) end },
                        { text = "Waypoint to the nearest trainer", disabled = not srow, func = function() ns.WaypointNearest(srow) end },
                    })
                    return
                end
                local srow = SourceRow(cc)
                local link = cc.item and select(2, C_Item.GetItemInfo(cc.item))
                W.OpenMenu(RecipeName(cc), {
                    { text = "Alternatives for this step", func = function() ShowAlternatives(step, self) end,
                      tip = "Same as a left-click on the row." },
                    { text = "Queue this step", disabled = not cc.known, func = function() SU.QueueStep(step) end,
                      tip = cc.known and "Same as the Queue button." or "This character hasn't learned the recipe yet." },
                    { text = "Materials of this step on the Shopping List", disabled = not ns.SUMaterials,
                      func = function() ns.SUMaterials.AddStep(step) end, tip = "Same as the Mats button: only what is missing in your bags." },
                    { text = "Where to learn it", disabled = cc.known or not srow, func = function() ns.ShowSources(srow, self) end },
                    { text = "Link in chat", disabled = not link, func = function() ChatEdit_InsertLink(link) end },
                })
                return
            end
            if step and step.c then ShowAlternatives(step, self) end
        end)
        rows[i] = line
    end

    emptyText = W.Text(body, 13, W.DIM_A)
    emptyText:SetPoint("CENTER")
    emptyText:SetJustifyH("CENTER")

    -- Summary: one card per total, costs red, gains green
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
    Card("spent", "REAGENTS", 0, 200)
    Card("learn", "RECIPES & TRAINING", 206, 200)
    Card("back", "BACK FROM SELLING", 412, 200)
    Card("net", "NET", 618, 230)
    Card("crafts", "CRAFTS", 854, 110)

    -- Materials: a card-sized button at the end of the row; the arrow shows
    -- the drawer that opens on the right.
    local mb = CreateFrame("Button", nil, footBar)
    mb:SetPoint("TOPLEFT", 970, 0)
    mb:SetPoint("BOTTOMRIGHT", 0, 0)
    W.Skin(mb, 0.35, 0.1, 0, 0, 0)
    mb.tint = mb:CreateTexture(nil, "BACKGROUND", nil, 1)
    mb.tint:SetAllPoints()
    mb.label = W.Text(mb, 10, W.SECTION_A)
    mb.label:SetPoint("TOPLEFT", 10, -7)
    mb.label:SetText("MATERIALS")
    mb.value = W.Text(mb, 17, 1)
    mb.value:SetPoint("BOTTOMLEFT", 10, 7)
    mb.value:SetPoint("RIGHT", -40, 0)
    mb.arrow = W.Text(mb, 24, 1)
    mb.arrow:SetPoint("RIGHT", -12, 0)
    mb.arrow:SetJustifyH("RIGHT")
    function mb:Paint()
        local open = db().showMats
        local r, g, b = W.Accent()
        local hover = self:IsMouseOver()
        self.tint:SetColorTexture(r, g, b, open and 0.16 or (hover and 0.10 or 0.05))
        W.SetBorder(self, r, g, b, (open or hover) and 0.8 or 0.35)
        self.arrow:SetTextColor(r, g, b, 1)
        -- points right while closed, left while open (click closes it again)
        self.arrow:SetText(open and "<" or ">")
        local sum = ns.SUMatsSummary
        if open and sum then
            self.value:SetText(sum.count > 0 and (("|cffffffff%d to buy|r  %s"):format(sum.count, ns.MoneyTone(sum.cost, "cost")))
                or "|cff50e050all there|r")
        else
            self.value:SetText(open and "|cffffffffHide|r" or "|cffffffffShow list|r")
        end
    end
    mb:SetScript("OnClick", function(self)
        db().showMats = not db().showMats
        if ns.SUMaterials then ns.SUMaterials.Toggle(db().showMats) end
        self:Paint()
    end)
    mb:SetScript("OnEnter", function(self)
        self:Paint()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Materials", 1, 1, 1)
        GameTooltip:AddLine("Everything the route needs, what you still have to buy, and a button for Naowh's Shopping List. Opens on the right.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    mb:SetScript("OnLeave", function(self) GameTooltip:Hide(); self:Paint() end)
    mb:SetScript("OnShow", function(self) self:Paint() end)
    foot.mats = mb
    ns.SUMatsButton = mb
end

-- Called by UI.lua once: the tab's content inside the main window.
function ns.BuildSkillPage(parent, height)
    page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    local side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPLEFT", 8, -8)
    side:SetPoint("BOTTOMLEFT", 8, 8)
    side:SetWidth(SIDEBAR_W)
    W.Skin(side, 0.25, 0.06, 0, 0, 0)
    local area = W.ScrollArea(side)
    area.content:SetWidth(SIDEBAR_W)
    BuildSidebar(area.content, area)
    local list = CreateFrame("Frame", nil, page)
    list:SetPoint("TOPLEFT", side, "TOPRIGHT", 8, 0)
    list:SetPoint("BOTTOMRIGHT", -8, 8)
    list.fixedHeight = height - 16
    BuildList(list)
    ns.SideStrip(page, side, list)
    if ns.SUMaterials then ns.SUMaterials.Build(page, parent:GetParent(), height) end
    page:SetScript("OnHide", function() if altPop then altPop:Hide() end end)
    return page
end
