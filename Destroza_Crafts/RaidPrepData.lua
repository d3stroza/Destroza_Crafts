-- Destroza Crafts - Raid Prep data: the buff categories of the Raid Prep tab,
-- their colours and the items that belong to each.
--
-- Sources: Wowhead Forever's Protection Warrior consumables guide (tank list),
-- Engineering explosives, and Naowh Forever's consumables list, which is read at
-- runtime (nf.Professions.ConsumableItems) and sorts every item listed below into
-- a category by its stat tags. Item names, icons and levels come from the game.
local _, ns = ...

local D = {}
ns.RaidData = D

-- col = which column of the page (1 = buffs, 2 = combat), color = r, g, b
-- note = small text beside the title (how many can be active)
-- tags = Naowh stat tags whose items join this category (only for the kinds in `kinds`)
D.CATS = {
    -- Buffs --------------------------------------------------------------------
    { key = "flask",   col = 1, name = "Flask",            note = "1 active",            color = { 0.86, 0.42, 0.95 },
      items = { 274275, 274273, 274274, 274276, 13510, 13513, 13511, 13512 }, kinds = { flask = true } },
    { key = "str",     col = 1, name = "Strength",         note = "1 active",            color = { 1.00, 0.82, 0.20 },
      items = { 12451, 250351, 9206, 250350, 250349, 13453, 3391, 6662, 2454 }, tags = { str = true } },
    { key = "agi",     col = 1, name = "Agility",          note = "1 active",            color = { 0.36, 0.86, 0.36 },
      items = { 13452, 250328, 9187, 250350, 8949, 3390, 2457 }, tags = { agi = true } },
    { key = "crit",    col = 1, name = "Critical Strike",  note = "max 2% total",        color = { 1.00, 0.30, 0.34 },
      items = { 250351, 13452, 250337 } },
    { key = "ap",      col = 1, name = "Attack Power",     note = "1 active",            color = { 1.00, 0.42, 0.22 },
      items = { 12460, 246948, 12820 }, tags = { ap = true } },
    { key = "hp",      col = 1, name = "Health",           note = "1 active",            color = { 1.00, 0.62, 0.18 },
      items = { 250329, 250335, 250334, 3825, 2458 } },
    { key = "armor",   col = 1, name = "Armor",            note = "1 active",            color = { 0.66, 0.70, 0.76 },
      items = { 250329, 13445, 8951, 3389, 5997 } },
    { key = "phys",    col = 1, name = "Physical Damage",  note = "1 active",            color = { 0.80, 0.56, 0.34 },
      items = { 247755, 5206 } },
    { key = "regen",   col = 1, name = "Health Regen",     note = "1 active",            color = { 0.95, 0.45, 0.55 },
      items = { 20004, 3826, 3388, 3382 } },
    { key = "resist",  col = 1, name = "Resistance",       note = "1 per school",        color = { 0.58, 0.42, 0.80 },
      items = { 9088, 12455, 12457 } },
    { key = "int",     col = 1, name = "Intellect",        note = "1 active",            color = { 0.36, 0.60, 1.00 },
      items = { 250328, 13447, 9179, 3383 }, tags = { int = true } },
    { key = "spi",     col = 1, name = "Spirit",           note = "1 active",            color = { 0.76, 0.90, 1.00 },
      items = { 13447 }, tags = { spi = true } },
    { key = "spell",   col = 1, name = "Spell Power",      note = "school elixirs stack", color = { 0.52, 0.50, 1.00 },
      items = { 13454, 9264, 21546, 17708, 9155, 6373 }, tags = { spell = true } },
    { key = "heal",    col = 1, name = "Healing",          note = "1 active",            color = { 1.00, 0.95, 0.62 },
      items = {}, tags = { heal = true } },
    { key = "mana",    col = 1, name = "Mana Regen",       note = "1 active",            color = { 0.25, 0.85, 0.95 },
      items = { 20007 }, tags = { mana = true } },
    { key = "food",    col = 1, name = "Food",             note = "1 Well Fed",          color = { 0.74, 0.53, 0.32 },
      items = { 250081, 250068, 16766, 17222, 250070, 250071, 250065, 13810, 13813, 20452, 13931, 13934, 13935, 18254, 21023, 13928 },
      kinds = { food = true } },
    { key = "drink",   col = 1, name = "Drinks",           note = "1 active",            color = { 0.88, 0.72, 0.46 },
      items = { 21151, 227286, 18269, 21114, 18284 } },
    { key = "weapon",  col = 1, name = "Weapon Buffs",     note = "1 per weapon",        color = { 0.82, 0.84, 0.88 },
      items = { 12643, 12404, 3829, 3824, 20749, 20748, 18262, 23122, 23123 }, kinds = { weapon = true } },
    { key = "blasted", col = 1, name = "Blasted Lands",    note = "1 active, priced by mats", color = { 0.84, 0.36, 0.20 },
      items = { 8410, 8411, 8412, 8423, 8424 } },
    { key = "chili",   col = 1, name = "Chili",            note = "own effect",          color = { 0.98, 0.40, 0.12 },
      items = { 12217 } },
    { key = "immo",    col = 1, name = "Immolation",       note = "own effect",          color = { 1.00, 0.62, 0.40 },
      items = { 8956 } },
    { key = "special", col = 1, name = "Other",            note = "own effects",         color = { 0.96, 0.52, 0.76 },
      items = { 20079, 20080, 20081, 12450, 12458, 12459 } },
    { key = "scroll",  col = 1, name = "Scrolls",          note = "1 per stat",          color = { 0.86, 0.79, 0.60 },
      items = {}, kinds = { scroll = true } },

    -- Combat -------------------------------------------------------------------
    { key = "potion",  col = 2, name = "Combat Potions",   note = "shared 2 min cooldown", color = { 0.42, 0.72, 1.00 },
      items = { 13455, 13442, 5633, 250943, 250951, 250950, 250953, 250954 } },
    { key = "slaying", col = 2, name = "Monster Slaying",  note = "1 active",            color = { 0.78, 0.68, 0.30 },
      items = { 9224, 250955 } },
    { key = "healpot", col = 2, name = "Healing & Mana Potions", note = "shared 2 min cooldown", color = { 0.92, 0.28, 0.28 },
      items = { 13446, 241650, 13444, 18253, 9144, 20002, 12190, 18839, 18841, 3928, 6149 } },
    { key = "prot",    col = 2, name = "Protection Potions", note = "shared 2 min cooldown", color = { 0.30, 0.82, 0.70 },
      items = { 13457, 13456, 13458, 13459, 13461, 13460, 9036 } },
    { key = "utility", col = 2, name = "Utility Potions",  note = "shared 2 min cooldown", color = { 0.62, 0.82, 0.40 },
      items = { 3387, 5634, 20008, 2459, 13462, 9172, 3823 } },
    { key = "recover", col = 2, name = "Resource Recovery", note = "own 2 min cooldown",  color = { 0.66, 0.40, 0.90 },
      items = { 9421, 15723, 11951, 20520, 12662, 7676 } },
    { key = "engi",    col = 2, name = "Engineering",      note = "explosives: 1 min cooldown", color = { 0.88, 0.56, 0.30 },
      items = { 10646, 18641, 260814, 15993, 260816, 16005, 16040, 260818, 10562, 10514, 4390, 4384, 16023, 4392, 22261, 18232 },
      kinds = { explosive = true } },
    { key = "bandage", col = 2, name = "Bandages",         note = "",                    color = { 0.92, 0.92, 0.86 },
      items = { 14530, 14529, 8545, 8544 }, kinds = { bandage = true } },
    -- carried, not used up: raid keys and the charm E'ko need
    { key = "keys",    col = 2, name = "Keys & Charms",    note = "carry 1, not used up", color = { 0.95, 0.80, 0.45 },
      items = { 16309, 277136, 12384 } },  -- Drakefire Amulet (Onyxia's Lair), Brooch of the Wardens (Vord'anaar Prison, Barrow Deeps), Cache of Mau'ari (joins by itself with a Juju)
}

-- Items that fill more than one category: counted once (where you added them),
-- the other categories show them as "covered". Elixirs whose effect text names
-- +2% crit are found in game and join "crit" too (Elixir of Sages, of the Whale).
D.COVERS = {
    [250351] = { "str", "crit" },     -- Elixir of the Grizzly
    [13452]  = { "agi", "crit" },     -- Elixir of the Mongoose
    [250337] = { "int", "crit" },     -- Elixir of the Owl
    [250329] = { "hp", "armor" },     -- Elixir of the Phalanx
    [250350] = { "str", "agi" },      -- Elixir of Ferocity
    [250328] = { "agi", "int" },      -- Elixir of Cunning
    [13447]  = { "int", "spi" },      -- Elixir of the Sages
}
-- Entries the tab moved to another category (saved presets follow once)
D.MOVED = { [9224] = "slaying", [250955] = "slaying", [12217] = "chili", [8956] = "immo",
    [9088] = "resist", [12455] = "resist", [12457] = "resist" }

-- Jujus need the Cache of Mau'ari along: it joins "Keys & Charms" by itself
D.JUJU_CHARM = 12384
D.JUJU = { [12450] = true, [12451] = true, [12455] = true, [12457] = true,  -- Flurry, Power, Ember, Chill
           [12458] = true, [12459] = true, [12460] = true }                 -- Guile, Escape, Might

D.BY_KEY = {}
for _, c in ipairs(D.CATS) do D.BY_KEY[c.key] = c end

-- Items that have no AH price of their own: priced by what you hand in for them.
-- Blasted Lands (Bloodmage Drazial / Lynnore, repeatable): one item per turn-in.
local JOWL, LUNG, PINCER, BRAIN, GIZZARD = 8391, 8392, 8393, 8394, 8396
D.MADE_FROM = {
    [8410] = { { JOWL, 3 }, { LUNG, 2 }, { PINCER, 1 } },      -- R.O.I.D.S. (+25 Strength)
    [8411] = { { LUNG, 3 }, { PINCER, 2 }, { BRAIN, 1 } },     -- Lung Juice Cocktail (+25 Stamina)
    [8412] = { { PINCER, 3 }, { GIZZARD, 2 }, { LUNG, 1 } },   -- Ground Scorpok Assay (+25 Agility)
    [8423] = { { BRAIN, 10 }, { GIZZARD, 2 } },                -- Cerebral Cortex Compound (+25 Intellect)
    [8424] = { { GIZZARD, 10 }, { JOWL, 2 } },                 -- Gizzard Gum (+25 Spirit)
}

-- Jujus (Witch Doctor Mau'ari, Everlook, repeatable): 3 E'ko of the right kind
-- give 3 Juju - so one Juju costs one E'ko. The Juju itself is soulbound.
local function Juju(eko) return { { eko, 3 }, yield = 3 } end
D.MADE_FROM[12451] = Juju(12431)   -- Juju Power   <- Winterfall E'ko
D.MADE_FROM[12460] = Juju(12436)   -- Juju Might   <- Frostmaul E'ko
D.MADE_FROM[12450] = Juju(12430)   -- Juju Flurry  <- Frostsaber E'ko
D.MADE_FROM[12455] = Juju(12432)   -- Juju Ember   <- Shardtooth E'ko
D.MADE_FROM[12458] = Juju(12433)   -- Juju Guile   <- Wildkin E'ko
D.MADE_FROM[12457] = Juju(12434)   -- Juju Chill   <- Chillwind E'ko
D.MADE_FROM[12459] = Juju(12435)   -- Juju Escape  <- Ice Thistle E'ko

-- Made by a class for free (no price, nothing to buy).
D.FREE = {
    [9421] = "Made by a Warlock",   -- Major Healthstone
}

-- Naowh kinds whose items land in a category by their stat tag; untagged ones of
-- these kinds go to the fallback category named here.
D.TAG_KINDS = { elixir = "special", other = "special" }
