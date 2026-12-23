-- Destroza Crafts - Legacy: the ranks of the Legacy talents the addon counts
-- with, read from the character you are on.
-- The three Legacy trees are ordinary trait trees, so they can be read without
-- opening the Legacy window. Every character has its own points, so the ranks
-- change with the character and after a respec. "Set by hand" (the button above
-- the sliders) uses the account-wide slider values instead.
local _, ns = ...
local L = {}
ns.Legacy = L

local C = Constants and Constants.LegacyConsts or {}
local TREES = {
    C.LEGACY_TREE_PROFESSIONS_ID or 1187,
    C.LEGACY_TREE_ADVENTURE_ID or 1188,
    C.LEGACY_TREE_PROGRESSION_ID or 1189,
}
-- setting = the talent's spell, value per rank, highest value
local TALENTS = {
    cookExtra      = { spell = 1225457, per = 10, max = 50 },   -- Master Chef, %
    vendorDiscount = { spell = 1225459, per = 5,  max = 10 },   -- Bartering, %
    overtime       = { spell = 1225451, per = 1,  max = 5 },    -- Working Overtime, ranks
    diplomat       = { spell = 1225485, per = 1,  max = 5 },    -- Diplomat, ranks
    frequentFlier  = { spell = 1225490, per = 1,  max = 1 },    -- Frequent Flier, learned or not
}
local BY_SPELL = {}
for key, t in pairs(TALENTS) do BY_SPELL[t.spell] = key end

local nodes            -- { { tree, node, key }, ... }: where the talents sit, found once per session
local read = {}        -- [key] = value on this character; nil = could not be read

local function Num(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return type(v) == "number" and v or nil
end

local function FindNodes()
    local out, trees = {}, 0
    for _, tree in ipairs(TREES) do
        local config = C_Traits.GetConfigIDByTreeID(tree)
        if config then
            trees = trees + 1
            for _, node in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
                local info = C_Traits.GetNodeInfo(config, node)
                for _, entry in ipairs(info and info.entryIDs or {}) do
                    local e = C_Traits.GetEntryInfo(config, entry)
                    local def = e and e.definitionID and C_Traits.GetDefinitionInfo(e.definitionID)
                    local key = def and BY_SPELL[def.spellID or 0]
                    if key then out[#out + 1] = { tree = tree, node = node, key = key } end
                end
            end
        end
    end
    -- only kept once all three trees answered
    if trees == #TREES and #out > 0 then nodes = out end
    return out
end

local function ReadAll()
    if not (C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetTreeNodes) then return {} end
    local now = {}
    for _, n in ipairs(nodes or FindNodes()) do
        local config = C_Traits.GetConfigIDByTreeID(n.tree)
        local info = config and C_Traits.GetNodeInfo(config, n.node)
        local rank = info and (Num(info.activeRank) or Num(info.currentRank))
        if rank then
            local t = TALENTS[n.key]
            now[n.key] = math.max(now[n.key] or 0, math.min(t.max, rank * t.per))
        end
    end
    return now
end

-- Is this one taken from the character (else the slider counts)?
function L.IsRead(key)
    return ns.db ~= nil and ns.db.legacyAuto ~= false and read[key] ~= nil
end
local function Store(key)
    if key == "overtime" then return ns.db.su end
    if key == "diplomat" or key == "frequentFlier" then return ns.db.writs end
    return ns.db
end
-- The value that counts: this character's rank, or the slider's.
function L.Get(key)
    if L.IsRead(key) then return read[key] end
    return Store(key)[key] or 0
end
function L.Set(key, v)
    if L.IsRead(key) then return end
    Store(key)[key] = v
end

-------------------------------------------------------------------------------
-- The button and the sliders of all tabs
-------------------------------------------------------------------------------
local widgets = {}
local function Changed()
    for _, w in ipairs(widgets) do w:Update() end
    if ns.Writs then
        if ns.Writs.Invalidate then ns.Writs.Invalidate() end
        if ns.Writs.Refresh then ns.Writs.Refresh() end
    end
    if ns.SU and ns.SU.QueueRefresh then ns.SU.QueueRefresh() end
end

-- A slider that shows the character's rank, greyed out, while that is read.
function L.Bind(slider, key)
    slider:SetActiveWhen(function() return not L.IsRead(key) end,
        "Read from this character. To set it yourself, click the Legacy talents button above.")
    widgets[#widgets + 1] = slider
    return slider
end

function L.Button(parent, w)
    local b
    b = ns.W.Button(parent, "Legacy talents", w, 22, function()
        ns.db.legacyAuto = ns.db.legacyAuto == false
        Changed()
        if ns.QueueRefresh then ns.QueueRefresh("legacy talents") end
    end, "Automatic: the ranks of the character you are on, also after a respec or a character switch. "
        .. "By hand: your slider values count, on all characters. Click to switch - the slider values are kept.")
    function b:Update()
        if ns.db.legacyAuto == false then self.text:SetText("|cffffd200Set by hand|r")
        elseif next(read) == nil then self.text:SetText("|cffff9933Not readable - sliders count|r")
        else self.text:SetText("|cff40ff40Automatic|r: this character") end
    end
    b:Update()
    widgets[#widgets + 1] = b
    return b
end

-------------------------------------------------------------------------------
-- Read at login and when talents change (one read per burst of events)
-------------------------------------------------------------------------------
local function Read()
    local ok, now = pcall(ReadAll)
    if not ok then return false end
    local diff = false
    for key in pairs(TALENTS) do if read[key] ~= now[key] then diff = true end end
    -- an answer that is missing now (loading) doesn't throw away a known one
    if next(now) == nil then return false end
    read = now
    if diff and ns.db then
        Changed()
        if ns.db.legacyAuto ~= false and ns.AutoRefresh then ns.AutoRefresh("legacy talents") end
    end
    return true
end

-- For the Refresh button: another set of ranks means the list is outdated.
function L.Sig()
    return "L" .. L.Get("cookExtra") .. ":" .. L.Get("vendorDiscount")
end

local queued = false
local function Later(delay, tries)
    if queued then return end
    queued = true
    C_Timer.After(delay, function()
        queued = false
        if not Read() and (tries or 0) > 0 then Later(5, tries - 1) end
    end)
end
local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED" }) do
    pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then Later(2, 4) else Later(0.5, 1) end
end)
