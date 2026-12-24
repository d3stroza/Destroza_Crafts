-- Destroza Crafts - Core: saved settings, professions, money text.
local ADDON, ns = ...

ns.NAME = "Destroza Crafts"

-- Profession skill lines as Naowh's RecipeData keys them (Fishing has no crafts).
ns.PROFESSIONS = {
    { id = 171, name = "Alchemy",        short = "Alch" },
    { id = 164, name = "Blacksmithing",  short = "BS" },
    { id = 185, name = "Cooking",        short = "Cook" },
    { id = 333, name = "Enchanting",     short = "Ench" },
    { id = 202, name = "Engineering",    short = "Engi" },
    { id = 129, name = "First Aid",      short = "FA" },
    { id = 165, name = "Leatherworking", short = "LW" },
    { id = 186, name = "Mining",         short = "Mine" },
    { id = 197, name = "Tailoring",      short = "Tail" },
}
ns.PROF_BY_ID = {}
for _, p in ipairs(ns.PROFESSIONS) do ns.PROF_BY_ID[p.id] = p end

local DEFAULTS = {
    showAllProfs = false,    -- all professions, whatever is ticked below
    showCrafter = true,      -- the Crafter column
    countAlts = false,       -- learned/skill filters: any of my characters
    learnedOnly = false,     -- only recipes this character knows
    favoritesFirst = false,  -- favorites on top of the list, whatever you sort by
    favoritesOnly = false,   -- only recipes starred as favorite in Naowh's profession window
    skillOnly = false,       -- only recipes your current skill allows
    vendorOnly = false,      -- only crafts whose reagents all come from a merchant
    hideLoss = true,         -- hide crafts that lose money
    hideUnpriced = true,     -- hide crafts with a reagent that has no price
    useAH = true,            -- reagents may come from the auction house
    sellVendor = true,       -- Profit Crafts: results may go to a vendor
    sellDE = false,          -- Profit Crafts: results may be disenchanted (dust/essences at AH prices)
    sellDummy = true,        -- Profit Crafts: Target Dummies count with their average loot (Fused Wiring, ...)
    sellAH = false,          -- results may be sold on the auction house (after the 5% cut) when that pays more
    sellMinListed = 1,       -- the result's AH price counts only with this many listings
    minProfit = 0,           -- copper
    minROI = 0,              -- percent
    minListed = 5,           -- auction listings a reagent needs
    scanWarnHours = 24,
    planMinutes = 60,        -- the "In X min" column: crafting time you plan for
    legacyAuto = true,       -- Legacy talents: this character's ranks (Legacy.lua); false = the slider values
    cookExtra = 0,
    ovenBuffer = 10,         -- Queue Iron Oven 15 min: crafts kept back so you have time to start
    ahTop3On = false,        -- Top 3 crafts panel at the auction house (account-wide, off by default)
    ahMode = "time",         -- the panel ranks by "time" (planned crafting time) or "full" (bags full)
    dummies = {},            -- [dummy item] = { n, looted, items = { [id] = amount } }: your own dummies, counted
    ignoredRecipes = {},     -- Profit Crafts: [spell] = true, hidden (right-click > Ignore)
    showIgnoredRecipes = false,
    stirringRod = false,     -- Cookie's Stirring Rod (wand: cooking 25% faster), only for wand classes
    vendorDiscount = 10,
    factionDiscount = 0,     -- % off merchant prices from reputation (Honored = 10%)     -- % off merchant prices (Legacy talent Bartering, 2/2 = 10%)           -- % chance of an extra cooking result (Legacy talent Master Chef)
    craftsPerClick = 1,
    bagSpaceLimit = true,
    addToQueue = true,       -- clicks go to Naowh's Craft Queue (it fills the Shopping List itself)    -- Shopping List: never add more than fits in free bag slots
    sortKey = "profit",
    sortDesc = true,
    debug = false,           -- print why the list recalculated (Shift + right-click on the minimap button)
    minimap = { hide = false, minimapPos = 160 },
    chars = {},              -- guid -> what each of my characters can craft
    page = "vendor",         -- which tab the window shows
    writs = {                -- the Writs tab
        goal = "rep",        -- "rep" or "favor"
        pick = 1,            -- the plan card picked
        useBags = true,
        craftOwn = false,
        countPouch = true,
        autoMark = true,     -- marker on the next step when one is done
        diplomat = 0,        -- Diplomat legacy talent ranks (+2% rep each)
        frequentFlier = 0,   -- Frequent Flier legacy talent (flights 20% faster, half price)
        countFlights = true,
        flightCost = 8000,   -- copper per stop, before Frequent Flier
        stopMinutes = 5,
        stopValue = 5000,    -- Optimized: copper a saved stop is worth
        learned = {},        -- [writID] = { quest, npc, map, x, y, count, rep } from your hand-ins
        pouch = {},          -- [tier] = { sum, n } coin pouches seen
        chars = {},          -- [guid] = { done = { [writID] = time } }
        crateFavor = {},     -- [crateID] = Favor seen
        questIDs = {},       -- [key] = quest ID of "You're Hired!" / "Special Deliveries", learned in game
        clerk = {},          -- [faction] = where you handed crates in
        win = {},
        winShown = false,
    },
    tm = {                   -- the Transmutes tab
        profs = { [171] = true, [197] = true, [165] = true },
        learnedOnly = false, -- only crafts one of my characters knows
        showAll = false,     -- also professions none of my characters has
        hideLoss = false,
        ignore = {},         -- [spell] = true: hidden (right-click > Ignore)
        showIgnored = false,
        vendorIfBetter = true,
        minListed = 5,       -- the AH price counts only with this many listings of the result
        chars = {},          -- [guid] = { cd = { [group] = expiry }, shaker = true }
        cdLength = {},       -- [group] = seconds, as seen in game
        alertLinked = true,  -- icon when a cooldown of a linked account is ready
        alertOwn = false,    -- ... and of this account's characters (Naowh can do that too)
    },
    link = {                 -- linked WoW accounts (AccountLink.lua; not part of the settings profiles)
        peers = {},          -- [key] = { with = name, chars = { [guid] = { name, full, addr, class, faction, skills, known, cd, shaker } } }
        dismissed = {},      -- ["guid:group"] = true until that cooldown runs again
        muted = {},          -- [guid] = name: no ready icons
    },
    portfolio = {            -- the Portfolio tab (account-wide)
        fav = {},            -- [itemID] = true
        servers = {},        -- ["6945-Horde"] = { snaps, lastPrice, firstSeen, session, lastScan, nk, rule }: one per server and faction
        exclude = {},        -- [guid] = true: character not counted
        ignore = {},         -- [itemID] = true: left out everywhere
        showIgnored = false,
        showGear = false,    -- weapons and armor count (only unbound BoE can be sold)
        cat = "all", view = "all",
        sortKey = "gain", sortDesc = true, favFirst = true,
        topBy = "pct", topMin = 10000,
        realRange = "30d",
        showNoBasis = true, showNoPrice = false, showJunk = false,
        sellPct = 15, rebuyPct = 0,
        changeDays = 7,      -- the price change column looks back this many days (1-13)
        chatAlarm = false, alarmSound = false, alarmPct = 10,  -- favorite alarm: opt-in
        liquidGold = true,   -- the gold on the counted characters counts into the value
        countMail = true,    -- items in the mailboxes count as owned (Syndicator)
    },
    raid = {                 -- the Raid Prep tab (account-wide data, not part of the settings profiles)
        presets = {},        -- [name] = { cats = { [category] = { { id = itemID, n = per raid night }, ... } } }
        char = {},           -- ["Name - Realm"] = preset this character uses
        hideEmpty = false,   -- only categories with picked items
        countMats = true,    -- Blasted Lands: mats in the bags count as packed
        miniShown = false,   -- the mini view is open (reopens after login)
        miniHidePacked = false, -- mini view: hide what is packed
    },
    su = {                   -- the Skill-Up Crafts tab
        target = 300,
        bagLimit = false,    -- Add all: stop where your bags would be full
        sellVendor = false, sellDE = false, sellAH = false,  -- none ticked: plain cost
        minListed = 5,       -- AH counts only when the result has this many listings
        ahShare = 20,        -- at most this % of the current listings counts as sold on the AH
        recipeCost = true,   -- add what learning each recipe costs
        allowSpec = false,   -- recipes for a specialization (Tribal, Armorsmith, ...)
        allowStation = false,-- recipes that need a Tanning Rack / Spinning Wheel
        ahRecipes = false,   -- recipes you would have to buy on the AH (drops, quests)
        overtime = 0,        -- Legacy talent Working Overtime, rank 0-5
        minChance = 10,      -- skip crafts below this skill-up chance (%)
        cdMax = 0,
        margin = 0,          -- Margin of success: extra crafts where a skill-up isn't sure (%)
        craftOwn = false,    -- make reagents like bolts or vials yourself when that is cheaper
        subtractOwned = true,-- materials you already have don't go on the Shopping List
        showMats = false,    -- the Materials drawer is open
        trackerShown = false,-- old: the Tracker was open (now per character, ns.cdb.trackerShown)
        trackerDone = true,  -- the Tracker lists finished steps (struck through)
        tracker = {},        -- where the Tracker sits
        done = {},           -- [profID] = finished steps of the route (shown greyed out)           -- crafts allowed per cooldown recipe (transmutes, Mooncloth, ...); 0 = never
        overrides = {},      -- [profID] = { { from, to, spell }, ... } your chosen alternatives
    },
}
ns.DEFAULTS = DEFAULTS

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = type(dst[k]) == "table" and dst[k] or {}
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-------------------------------------------------------------------------------
-- The character's professions and skill
-------------------------------------------------------------------------------
local NAME_TO_ID = {}
for _, p in ipairs(ns.PROFESSIONS) do NAME_TO_ID[p.name] = p.id end

-- skill line ID -> current rank, for this character
function ns.ReadSkills()
    local out = {}
    -- Forever has the modern profession API (Naowh reads it the same way):
    -- GetProfessionInfo returns the rank 3rd and the skill line ID 7th.
    if GetProfessions and GetProfessionInfo then
        for _, index in pairs({ GetProfessions() }) do
            local ok, _, _, rank, max, _, _, line = pcall(GetProfessionInfo, index)
            if ok and line and ns.PROF_BY_ID[line] then
                out[line] = rank or 0
                ns.skillMax = ns.skillMax or {}
                ns.skillMax[line] = max
            end
        end
    end
    -- Older clients: the skill list, by name.
    if next(out) == nil and GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() do
            local ok, name, isHeader, _, rank = pcall(GetSkillLineInfo, i)
            if ok and name and not isHeader and NAME_TO_ID[name] then
                out[NAME_TO_ID[name]] = rank or 0
            end
        end
    end
    ns.skills = out
    return out
end

function ns.Skill(profID)
    return ns.skills and ns.skills[profID]
end

-------------------------------------------------------------------------------
-- Money text: 12g 34s 56c with coloured letters, short enough for a column.
-------------------------------------------------------------------------------
local G, S = "|cffffd700g|r", "|cffc7c7cfs|r"
local C = "|cffeda55fc|r"

function ns.Money(copper, signed, tint)
    if copper == nil then return "|cff777777-|r" end
    local neg = copper < 0
    copper = math.floor(math.abs(copper) + 0.5)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    local function N(n) return tint and ("|cff" .. tint .. n .. "|r") or tostring(n) end
    local t
    if g > 0 then
        t = N(g) .. G .. (s > 0 and (" " .. N(s) .. S) or "")
    elseif s > 0 then
        t = N(s) .. S .. (c > 0 and (" " .. N(c) .. C) or "")
    else
        t = N(c) .. C
    end
    if neg then return "|cffff5050-|r" .. t end
    if signed then return "|cff40ff40+|r" .. t end
    return t
end

-- Money as a cost (red, with a minus) or a gain (green, with a plus):
-- the digits take the colour, the g/s/c letters keep theirs.
ns.RED, ns.GREEN = "ff6060", "50e050"
function ns.MoneyTone(copper, kind)
    if copper == nil then return "|cff777777-|r" end
    if copper == 0 then return "|cff7777770|r" end
    local hex = kind == "gain" and ns.GREEN or ns.RED
    local sign = kind == "gain" and "+" or "-"
    return "|cff" .. hex .. sign .. "|r" .. ns.Money(math.abs(copper), false, hex)
end

-- Net: positive = it costs you (red), negative = you make money (green).
function ns.MoneyNet(net)
    if net == nil then return "|cff777777-|r" end
    if net > 0 then return ns.MoneyTone(net, "cost") end
    if net < 0 then return ns.MoneyTone(-net, "gain") end
    return "|cffbbbbbb0|r"
end

-------------------------------------------------------------------------------
-- Naowh access
-------------------------------------------------------------------------------
function ns.Naowh()
    return _G.NaowhForever
end

function ns.NaowhReady()
    local nf = ns.Naowh()
    return nf and nf.RecipeData and nf.Professions and nf.Professions.RecipeReagents
        and nf.AuctionPrice and true or false
end

-------------------------------------------------------------------------------
-- My characters: each one saves its professions, skill and learned recipes
-- when it logs in (and when it skills up or learns a recipe).
-------------------------------------------------------------------------------
local function MyRealm() return GetRealmName() end
-- Forever gives addons an empty realm name, so the server is told apart by its
-- number in the character's GUID ("Player-6945-...").
function ns.ServerID(guid)
    return type(guid) == "string" and guid:match("^Player%-(%d+)%-") or nil
end
local function SameServer(guid, me, c, realm)
    local a, b = ns.ServerID(guid), ns.ServerID(me)
    if a and b and a == b then return true end
    return realm and realm ~= "" and c.realm == realm or false
end
local function MyFaction() return UnitFactionGroup("player") end

-- Cookie's Stirring Rod is a wand: only Mages, Priests and Warlocks can equip it.
ns.STIRRING_ROD = 5198
ns.ROD_SPEED = 1.25          -- "Increases your Cooking speed by 25%": cast time / 1.25
local WAND_CLASSES = { MAGE = true, PRIEST = true, WARLOCK = true }
function ns.HasWandUser()
    if WAND_CLASSES[select(2, UnitClass("player"))] then return true end
    for _, c in pairs(ns.db and ns.db.chars or {}) do
        if c.class and WAND_CLASSES[c.class] then return true end
    end
    return false
end

function ns.SaveMe(skillsOnly)
    local guid = UnitGUID("player")
    if not (guid and ns.db) then return end
    local nf = ns.Naowh()
    local me = ns.db.chars[guid] or {}
    ns.db.chars[guid] = me
    me.name = UnitName("player")
    local first, surname = UnitFullName("player")
    me.full = first and surname and surname ~= "" and (first .. " " .. surname) or first or me.name
    me.class = select(2, UnitClass("player"))
    me.realm, me.faction = MyRealm(), MyFaction()
    me.skills = {}
    for id, rank in pairs(ns.skills or {}) do me.skills[id] = rank end
    -- a skill-up doesn't change which recipes you know: keep the list
    if skillsOnly and me.known then return end
    me.known = {}
    if nf and nf.RecipeData and ns.Known then
        for id in pairs(me.skills) do
            local data = nf.RecipeData[id]
            for _, r in ipairs(data and data.recipes or {}) do
                if r.spell and ns.Known(r.spell) then me.known[r.spell] = true end
            end
        end
    end
end

-- Skill events also fire for weapon skill, defense and the like. Only a
-- profession rank change or a newly learned recipe saves and recalculates.
local saveQueued, recipeLearned, firstSave = false, false, true
local savedSkills = {}   -- the ranks at the last save

local function SameSkills(a, b)
    for id, rank in pairs(a) do if b[id] ~= rank then return false end end
    for id in pairs(b) do if a[id] == nil then return false end end
    return true
end

function ns.QueueSaveMe(learned)
    if learned then recipeLearned = true end
    if saveQueued then return end
    saveQueued = true
    C_Timer.After(2, function()
        saveQueued = false
        local now = ns.ReadSkills()
        if not (firstSave or recipeLearned or not SameSkills(savedSkills, now)) then return end
        local skillsOnly = not (firstSave or recipeLearned)
        firstSave, recipeLearned = false, false
        savedSkills = {}
        for id, rank in pairs(now) do savedSkills[id] = rank end
        ns.SaveMe(skillsOnly)
        if ns.AutoRefresh then ns.AutoRefresh("profession skill or recipe changed") end
        -- Skill-Up tab: the route follows your skill live.
        if ns.SU and ns.SU.Refresh then ns.SU.Refresh() end
        -- The Tracker only moves on along the route it has: a skill point
        -- doesn't need the whole route planned again (that is what lagged
        -- while crafting). A newly learned recipe does.
        if ns.SUTracker then ns.SUTracker.Sync(not skillsOnly and not (ns.SU and ns.SU.PageShown())) end
    end)
end

-- Everyone on this realm and faction: { guid, name, class, skills, known, self, naowhOnly }
-- The logged-in character uses live data. Characters that never logged in with
-- this addon come from Naowh's saved profession links: profession known, skill not.
local roster = {}
function ns.Roster()
    wipe(roster)
    local me, realm, faction = UnitGUID("player"), MyRealm(), MyFaction()
    local seen = {}
    for guid, c in pairs(ns.db.chars) do
        if SameServer(guid, me, c, realm) and c.faction == faction then
            roster[#roster + 1] = {
                guid = guid, name = c.name, class = c.class,
                skills = guid == me and (ns.skills or {}) or (c.skills or {}),
                known = c.known or {}, self = guid == me,
            }
            seen[guid] = true
        end
    end
    if me and not seen[me] then
        roster[#roster + 1] = { guid = me, name = UnitName("player"), class = select(2, UnitClass("player")),
            skills = ns.skills or {}, known = {}, self = true }
        seen[me] = true
    end
    local nf = ns.Naowh()
    local all = nf and nf.AccountSettings and nf.AccountSettings().profLinks
    local nRealm = nf and nf.RealmName and nf.RealmName()
    if type(all) == "table" then
        for guid, alt in pairs(all) do
            if not seen[guid] and type(alt) == "table" and alt.links and alt.faction == faction
                and (alt.realm == nRealm or SameServer(guid, me, alt, realm)) then
                local profs = {}
                for _, saved in pairs(alt.links) do
                    local id = saved.name and NAME_TO_ID[saved.name]
                    if id then profs[id] = true end
                end
                if next(profs) then
                    roster[#roster + 1] = { guid = guid, name = alt.name, class = alt.class,
                        profs = profs, skills = {}, known = {}, naowhOnly = true }
                end
            end
        end
    end
    return roster
end

function ns.ClassColored(name, class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name or "?") end
    return name or "?"
end

-------------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("SKILL_LINES_CHANGED")
-- CHAT_MSG_SKILL: "Your skill in Enchanting has increased" - Forever doesn't always send SKILL_LINES_CHANGED.
for _, e in ipairs({ "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_TAB", "CHAT_MSG_SKILL" }) do pcall(f.RegisterEvent, f, e) end
f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        Destroza_VendorCraftsDB = Destroza_VendorCraftsDB or {}
        -- account-wide settings profiles; recipes, writs, broker lots, characters etc. stay account data
        DestrozaProfiles.Init({
            id = "vendorcrafts", title = "Destroza Crafts", addon = ADDON,
            keys = { "showAllProfs", "showCrafter", "countAlts", "learnedOnly", "favoritesOnly", "favoritesFirst", "skillOnly", "vendorOnly",
                "hideLoss", "hideUnpriced", "useAH", "sellVendor", "sellDE", "sellDummy", "sellAH", "sellMinListed", "minProfit", "minROI", "minListed", "scanWarnHours",
                "planMinutes", "legacyAuto", "cookExtra", "stirringRod", "ovenBuffer", "vendorDiscount", "factionDiscount", "craftsPerClick",
                "bagSpaceLimit", "addToQueue", "sortKey", "sortDesc", "minimap", "writs", "tm", "portfolio", "su" },
            exclude = { "writs.learned", "writs.pouch", "writs.chars", "writs.crateFavor", "writs.clerk",
                "tm.chars", "tm.cdLength", "tm.ignore",
                "portfolio.fav", "portfolio.ignore", "portfolio.servers", "portfolio.exclude",
                "su.done", "su.overrides" },
        }, Destroza_VendorCraftsDB)
        CopyDefaults(DEFAULTS, Destroza_VendorCraftsDB)
        -- 1.18.0: the Broker tab is gone (Portfolio reads Naowh's Ledger instead)
        Destroza_VendorCraftsDB.broker = nil
        ns.db = Destroza_VendorCraftsDB
        -- 1.62.1: the favorite alarm is off by default (new keys chatAlarm / alarmSound), drop the old ones
        ns.db.portfolio.alarm, ns.db.portfolio.sound = nil, nil
        -- Master Chef comes in 5 ranks of 10%: snap older saved values onto a rank.
        ns.db.cookExtra = math.min(50, math.floor((ns.db.cookExtra or 0) / 10 + 0.5) * 10)
        -- Iron Oven safety net: the default went from 5 to 10 crafts (1.17.1);
        -- move a still-untouched old default over once.
        if not ns.db.ovenBuffer10 then
            if ns.db.ovenBuffer == 5 then ns.db.ovenBuffer = 10 end
            ns.db.ovenBuffer10 = true
        end
        -- Bartering: 2 ranks of 5%.
        ns.db.vendorDiscount = math.min(10, math.floor((ns.db.vendorDiscount or 0) / 5 + 0.5) * 5)
        ns.db.factionDiscount = (ns.db.factionDiscount or 0) >= 5 and 10 or 0
        -- columns that moved into the row tooltip (1.2.7): sort by gold per hour instead
        local gone = { cost = true, sale = true, roi = true, cast = true, times = true, total = true }
        if gone[ns.db.sortKey] then ns.db.sortKey, ns.db.sortDesc = "gph", true end
        Destroza_VendorCraftsCharDB = Destroza_VendorCraftsCharDB or {}
        ns.cdb = Destroza_VendorCraftsCharDB
    elseif event == "PLAYER_LOGIN" then
        local skills = ns.ReadSkills()
        -- First login with the addon: pre-select this character's own professions.
        if not ns.cdb.profs then
            ns.cdb.profs = {}
            local any = false
            for id in pairs(skills) do ns.cdb.profs[id] = true; any = true end
            if not any then
                for _, p in ipairs(ns.PROFESSIONS) do ns.cdb.profs[p.id] = true end
            end
        end
        ns.InitMinimap()
        if ns.SUTracker then ns.SUTracker.Init() end
        if ns.Raid and ns.Raid.Mini then ns.Raid.Mini.Init() end
        ns.QueueSaveMe()
    elseif event ~= "ADDON_LOADED" then
        ns.QueueSaveMe(event ~= "SKILL_LINES_CHANGED" and event ~= "CHAT_MSG_SKILL")
    end
end)
