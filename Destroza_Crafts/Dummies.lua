-- Destroza Crafts - Dummies: Target Dummies as a way to earn gold.
-- A dummy you place breaks after 15 seconds and can be looted: engineering
-- parts and, with some luck, Fused Wiring. What that is worth on average is one
-- more way to "sell" a crafted dummy (next to vendor, disenchant and AH).
--
-- Drop chances: Wowhead has no usable Forever numbers (one looted Advanced
-- dummy, no Fused Wiring row for the basic one), so the chances below are only
-- a start value (gamemaps.net, source unknown). Your own dummies are counted,
-- and after NEED of a kind your real loot - all of it - is used instead.
local _, ns = ...

local WIRING = 7191
local NEED = 50              -- own dummies of a kind before your own numbers count
local COOLDOWN = 120         -- seconds, shared by all three
local SETTLE = 600           -- a dummy not looted by then counts as empty
local ENGINEERING = 202

-- [item] = NPC you loot, the item's Use spell, start chance for Fused Wiring
local DUMMIES = {
    [4366]  = { npc = 2673,  spell = 4071,  start = 0.15 },   -- Target Dummy
    [4392]  = { npc = 2674,  spell = 4072,  start = 0.25 },   -- Advanced Target Dummy
    [16023] = { npc = 12426, spell = 19805, start = 0.35 },   -- Masterwork Target Dummy
}
ns.DUMMY_WIRING, ns.DUMMY_NEED, ns.DUMMY_CD = WIRING, NEED, COOLDOWN

local BY_SPELL, BY_NPC = {}, {}
for item, d in pairs(DUMMIES) do BY_SPELL[d.spell], BY_NPC[d.npc] = item, item end

function ns.IsDummy(itemID) return DUMMIES[itemID] ~= nil end

-- What you counted for a dummy: { n = dummies, looted = with loot, items = { [id] = amount } }
function ns.DummyStats(itemID)
    return ns.db and ns.db.dummies and ns.db.dummies[itemID]
end
function ns.ResetDummyStats(itemID)
    if ns.db and ns.db.dummies then ns.db.dummies[itemID] = nil end
end

-- The average loot of one dummy. worth(itemID) = copper one piece brings, or nil.
-- Returns nil when Fused Wiring has no price, else
-- { value, rate = Fused Wiring per dummy, wiring = copper each, other = copper
--   from the rest of the loot, own = your numbers are used, n = dummies counted }
function ns.DummyLoot(itemID, worth)
    local d = DUMMIES[itemID]
    if not d then return nil end
    local wiring = worth(WIRING)
    if not wiring then return nil end
    local st = ns.DummyStats(itemID)
    local out = { wiring = wiring, rate = d.start, other = 0, n = st and st.n or 0 }
    if st and st.n >= NEED then
        out.own = true
        out.rate = (st.items[WIRING] or 0) / st.n
        for id, qty in pairs(st.items) do
            if id ~= WIRING then out.other = out.other + (worth(id) or 0) * qty / st.n end
        end
    end
    out.value = out.rate * wiring + out.other
    return out
end

-------------------------------------------------------------------------------
-- Counting your own dummies. Only engineers listen for the Use spell, and the
-- loot events are on only while one of your dummies is waiting to be looted.
-------------------------------------------------------------------------------
local waiting = {}           -- dummies placed and not counted yet: { item = id }
local counted = {}           -- corpse GUIDs already counted (a corpse can be opened twice)
local watch, loot = CreateFrame("Frame"), CreateFrame("Frame")
local LOOT_EVENTS = { "LOOT_READY", "LOOT_OPENED" }

local function Plain(v)
    return v ~= nil and not (issecretvalue and issecretvalue(v))
end

local function Settle(w, items)
    for i, x in ipairs(waiting) do
        if x == w then
            table.remove(waiting, i)
            local all = ns.db.dummies
            local st = all[w.item]
            if not st then st = { n = 0, looted = 0, items = {} }; all[w.item] = st end
            st.n = st.n + 1
            if items then
                st.looted = st.looted + 1
                for id, qty in pairs(items) do st.items[id] = (st.items[id] or 0) + qty end
            end
            break
        end
    end
    if #waiting == 0 then loot:UnregisterAllEvents() end
end

watch:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event ~= "UNIT_SPELLCAST_SUCCEEDED" then
        -- Engineering known (or just learned): listen for placed dummies
        if ns.db and ns.ReadSkills()[ENGINEERING] then
            watch:UnregisterAllEvents()
            watch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        end
        return
    end
    local item = Plain(spellID) and BY_SPELL[spellID]
    if not item then return end
    local w = { item = item }
    waiting[#waiting + 1] = w
    for _, e in ipairs(LOOT_EVENTS) do loot:RegisterEvent(e) end
    C_Timer.After(SETTLE, function() Settle(w) end)      -- no effect once it was looted
end)
watch:RegisterEvent("PLAYER_LOGIN")
watch:RegisterEvent("PLAYER_ENTERING_WORLD")
watch:RegisterEvent("SKILL_LINES_CHANGED")

-- The loot window: every item with the corpses it comes from (area loot can
-- mix several). LOOT_READY comes first; a slot whose link isn't there yet is
-- left for LOOT_OPENED.
loot:SetScript("OnEvent", function()
    if not GetLootSourceInfo then return end
    local byCorpse, unready = {}, {}
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        local id = Plain(link) and tonumber(link:match("item:(%d+)"))
        local src = { GetLootSourceInfo(slot) }
        for i = 1, #src, 2 do
            local guid, qty = src[i], src[i + 1]
            if Plain(guid) and type(guid) == "string" and not counted[guid] then
                local npc = tonumber((select(6, strsplit("-", guid))))
                local item = npc and BY_NPC[npc]
                if item then
                    local c = byCorpse[guid] or { item = item, items = {} }
                    byCorpse[guid] = c
                    if id then c.items[id] = (c.items[id] or 0) + (Plain(qty) and qty or 1)
                    elseif GetLootSlotType == nil or GetLootSlotType(slot) == 1 then unready[guid] = true end
                end
            end
        end
    end
    for guid, c in pairs(byCorpse) do
        if not unready[guid] then
            for _, w in ipairs(waiting) do
                if w.item == c.item then
                    counted[guid] = true
                    Settle(w, c.items)
                    break
                end
            end
        end
    end
end)
