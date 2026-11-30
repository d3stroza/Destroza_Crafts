-- Destroza Vendor Crafts - Sources: where to learn a recipe you don't have,
-- and waypoints to its vendors or trainers (Naowh's recipe data).
local _, ns = ...
local W = ns.W

local NPC_NAME, NPC_FACTION, NPC_MAP, NPC_X, NPC_Y, NPC_PRICE = 2, 3, 4, 5, 6, 7
local SELLER_NAME, SELLER_FACTION, SELLER_AREA, SELLER_PRICE = 1, 2, 3, 4
local MAX_LINES = 12

local function RF()
    local nf = ns.Naowh()
    return nf and nf.RecipeFinder
end

local function MyLetter()
    return UnitFactionGroup("player") == "Horde" and "H" or "A"
end

local function ForMe(fac)
    return fac == nil or fac == "-" or fac:find(MyLetter(), 1, true) ~= nil
end

local function Zone(map)
    local info = map and map > 0 and C_Map.GetMapInfo(map)
    return info and info.name or "?"
end

local function Continent(map)
    local ok, cont = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(0.5, 0.5))
    if ok then return cont end
end

local function PlayerContinent()
    local map = C_Map.GetBestMapForUnit("player")
    return map and Continent(map)
end

-- Faction-filtered NPCs, nearest first (Naowh's own sort when it is there).
local function Nearest(npcs)
    local out = {}
    local rf = RF()
    if rf and rf.Nearest then
        local ok, sorted = pcall(rf.Nearest, npcs)
        if ok and sorted then return sorted end
    end
    for _, npc in ipairs(npcs or {}) do
        if ForMe(npc[NPC_FACTION]) then out[#out + 1] = npc end
    end
    return out
end

-- What a row's recipe needs to be learned.
-- { kind = "vendor"|"trainer"|"drop"|"quest"|"unknown", price, npcs = {...},
--   unplaced = {...}, otherFaction = bool, rep = "..." }
function ns.Source(row)
    if row.known then return nil end
    if row.srcCache then return row.srcCache end
    local r = row.r
    local src = { kind = r.source or "unknown", rep = r.rep, recipe = r.recipe }
    if src.kind == "teacher" then src.kind = "trainer" end
    if r.source == "vendor" then
        src.npcs = Nearest(r.vendors or {})
        src.unplaced = {}
        for _, s in ipairs(r.sellers or {}) do
            if ForMe(s[SELLER_FACTION]) then src.unplaced[#src.unplaced + 1] = s end
        end
        local first = src.npcs[1]
        src.price = first and first[NPC_PRICE] or (src.unplaced[1] and src.unplaced[1][SELLER_PRICE])
        src.otherFaction = #src.npcs == 0 and #src.unplaced == 0
    elseif r.source == "trainer" then
        local rf, data = RF(), ns.Naowh().RecipeData[row.prof.id]
        local list = data and data.trainers or {}
        if r.t and rf and rf.Rows then
            local ok, rows = pcall(rf.Rows, r.t, data)
            if ok and rows then list = rows end
        end
        src.npcs = Nearest(list)
        src.price = (rf and rf.Cost and rf.Cost(r)) or r.cost
    end
    row.srcCache = src
    return src
end

-- Recipes you can't simply walk up and buy while levelling: a reputation
-- requirement, or vendors that only stand inside a dungeon. The skill-up
-- route never picks these on its own; they stay in the alternatives.
-- Returns a short reason or nil.
local DUNGEON_VENDORS = { ["Lokhtos Darkbargainer"] = true, ["Plugger Spazzring"] = true }

local function DungeonMap(map)
    local info = map and map > 0 and C_Map.GetMapInfo(map)
    return info and Enum.UIMapType and info.mapType == Enum.UIMapType.Dungeon
end

function ns.Gated(r)
    if r.rep then return "reputation" end
    if r.source ~= "vendor" then return nil end
    local open, hidden = 0, 0
    for _, npc in ipairs(r.vendors or {}) do
        if ForMe(npc[NPC_FACTION]) then
            if DUNGEON_VENDORS[npc[NPC_NAME]] or DungeonMap(npc[NPC_MAP]) then
                hidden = hidden + 1
            else
                open = open + 1
            end
        end
    end
    for _, sl in ipairs(r.sellers or {}) do
        -- sellers without a map position: inside an instance
        if ForMe(sl[SELLER_FACTION]) then hidden = hidden + 1 end
    end
    if open == 0 and hidden > 0 then return "dungeon vendor" end
end

local LABEL = { vendor = "Vendor", trainer = "Trainer", drop = "Drop", quest = "Quest", unknown = "?" }

-- Text for the Recipe column; clickable = has waypoints.
function ns.SourceText(row)
    local src = ns.Source(row)
    if not src then return "", false end
    local clickable = src.npcs and #src.npcs > 0
    local txt = LABEL[src.kind] or "?"
    if src.kind == "vendor" and src.otherFaction then
        return "|cff777777Vendor (other faction)|r", false
    end
    if src.price and src.price > 0 then txt = txt .. " " .. ns.Money(src.price) end
    if clickable then
        local r, g, b = W.Accent()
        return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, txt), true
    end
    return "|cff999999" .. txt .. "|r", false
end

function ns.SourceTooltipLine(row)
    local src = ns.Source(row)
    if not src then return nil end
    if src.kind == "vendor" then
        if src.otherFaction then return "Recipe: only the other faction's vendors sell it - try the AH." end
        local n = #src.npcs + #src.unplaced
        local near = src.npcs[1]
        if near then
            return ("Recipe: %d vendor%s, nearest %s (%s)"):format(n, n == 1 and "" or "s",
                near[NPC_NAME], Zone(near[NPC_MAP]))
        end
        return ("Recipe: %d vendor%s"):format(n, n == 1 and "" or "s")
    elseif src.kind == "trainer" then
        local near = src.npcs and src.npcs[1]
        return near and ("Recipe: trainer, nearest %s (%s)"):format(near[NPC_NAME], Zone(near[NPC_MAP]))
            or "Recipe: taught by a trainer"
    elseif src.kind == "drop" then
        return "Recipe: a drop - check the AH"
    elseif src.kind == "quest" then
        return "Recipe: a quest reward"
    end
end

-------------------------------------------------------------------------------
-- Waypoints
-------------------------------------------------------------------------------
function ns.Waypoint(npc)
    local name, map, x, y = npc[NPC_NAME], npc[NPC_MAP], npc[NPC_X], npc[NPC_Y]
    local nf = ns.Naowh()
    local ok = false
    if nf and nf.PlaceWaypoint then
        ok = pcall(nf.PlaceWaypoint, name, map, x, y)
    end
    if not ok and C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(map) then
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
        ok = true
    end
    print(("|cffffd200%s:|r %s %s - %s %.1f, %.1f"):format(ns.NAME,
        ok and "waypoint to" or "could not set a waypoint to", name, Zone(map), x, y))
end

function ns.WaypointNearest(row)
    local src = ns.Source(row)
    local near = src and src.npcs and src.npcs[1]
    if near then ns.Waypoint(near) end
end

-------------------------------------------------------------------------------
-- The popup listing every vendor (or trainer) of a recipe
-------------------------------------------------------------------------------
local pop

local function LineEnter(self)
    if not self.npc then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.npc[NPC_NAME], 1, 1, 1)
    GameTooltip:AddLine(("%s  %.1f, %.1f"):format(Zone(self.npc[NPC_MAP]), self.npc[NPC_X], self.npc[NPC_Y]), 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Click to set a waypoint.", W.Accent())
    GameTooltip:Show()
end

local function BuildPopup()
    pop = CreateFrame("Frame", "Destroza_VendorCraftsSources", UIParent)
    pop:SetSize(400, 120)
    pop:SetFrameStrata("DIALOG")
    pop:SetClampedToScreen(true)
    pop:EnableMouse(true)
    W.Skin(pop, 0.97, 0.12)
    tinsert(UISpecialFrames, pop:GetName())
    W.CloseOnOutsideClick(pop)

    pop.icon = pop:CreateTexture(nil, "ARTWORK")
    pop.icon:SetSize(28, 28)
    pop.icon:SetPoint("TOPLEFT", 10, -10)
    pop.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pop.title = W.Text(pop, 13, 1)
    pop.title:SetPoint("TOPLEFT", pop.icon, "TOPRIGHT", 8, 0)
    pop.title:SetPoint("RIGHT", pop, "RIGHT", -30, 0)
    pop.sub = W.Text(pop, 11, W.DIM_A)
    pop.sub:SetPoint("TOPLEFT", pop.title, "BOTTOMLEFT", 0, -3)
    pop.sub:SetPoint("RIGHT", pop, "RIGHT", -10, 0)

    local close = CreateFrame("Button", nil, pop)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -4)
    close.text = W.Text(close, 14, 0.6)
    close.text:SetPoint("CENTER")
    close.text:SetText("x")
    close:SetScript("OnClick", function() pop:Hide() end)

    pop.nearest = W.Button(pop, "Waypoint to nearest", 150, 20, function()
        if pop.list and pop.list[1] then ns.Waypoint(pop.list[1]); pop:Hide() end
    end)
    pop.nearest:SetPoint("TOPLEFT", 10, -48)

    pop.lines = {}
    for i = 1, MAX_LINES do
        local b = CreateFrame("Button", nil, pop)
        b:SetHeight(18)
        b:SetPoint("TOPLEFT", 10, -76 - (i - 1) * 19)
        b:SetPoint("RIGHT", pop, "RIGHT", -10, 0)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        local r, g, bl = W.Accent()
        hl:SetColorTexture(r, g, bl, 0.12)
        b.left = W.Text(b, 11, 1)
        b.left:SetPoint("LEFT", 4, 0)
        b.left:SetPoint("RIGHT", b, "RIGHT", -70, 0)
        b.right = W.Text(b, 10, W.DIM_A)
        b.right:SetPoint("RIGHT", -4, 0)
        b.right:SetJustifyH("RIGHT")
        b:SetScript("OnClick", function(self) if self.npc then ns.Waypoint(self.npc); pop:Hide() end end)
        b:SetScript("OnEnter", LineEnter)
        b:SetScript("OnLeave", GameTooltip_Hide)
        pop.lines[i] = b
    end
    pop:Hide()
end

function ns.ShowSources(row, anchor)
    local src = ns.Source(row)
    if not src then return end
    if not pop then BuildPopup() end
    local name, _, _, _, _, _, _, _, _, icon = C_Item.GetItemInfo(src.recipe or 0)
    pop.icon:SetTexture(icon or row.icon or 134939)
    pop.title:SetText(name or ((src.kind == "trainer" and "Trainer: " or "Recipe: ") .. (row.name or "?")))
    local sub = src.price and src.price > 0 and ns.Money(src.price) or ""
    if src.rep then sub = sub .. (sub ~= "" and "   " or "") .. "|cffffd200needs " .. src.rep .. "|r" end
    if sub == "" then sub = src.kind == "trainer" and "Learn it from a trainer" or "Learn it from a vendor" end
    pop.sub:SetText(sub)

    local here = PlayerContinent()
    pop.list = src.npcs or {}
    local n = 0
    for _, npc in ipairs(pop.list) do
        n = n + 1
        if n > MAX_LINES then break end
        local b = pop.lines[n]
        b.npc = npc
        local far = here and Continent(npc[NPC_MAP]) ~= here
        b.left:SetText(("%s  |cffbbbbbb%s %.0f, %.0f|r"):format(npc[NPC_NAME], Zone(npc[NPC_MAP]), npc[NPC_X], npc[NPC_Y]))
        b.left:SetAlpha(far and 0.55 or 1)
        local r, g, bl = W.Accent()
        b.right:SetText(n == 1 and not far and ("|cff%02x%02x%02xnearest|r"):format(r * 255, g * 255, bl * 255)
            or far and "other continent" or "")
        b:Show()
    end
    for _, s in ipairs(src.unplaced or {}) do
        n = n + 1
        if n > MAX_LINES then break end
        local b = pop.lines[n]
        b.npc = nil
        b.left:SetText(("|cff999999%s  %s|r"):format(s[SELLER_NAME], C_Map.GetAreaInfo(s[SELLER_AREA]) or "?"))
        b.left:SetAlpha(1)
        b.right:SetText("no map spot")
        b:Show()
    end
    for i = n + 1, MAX_LINES do pop.lines[i]:Hide() end
    pop.nearest:SetShown(#pop.list > 0)
    pop:SetHeight(76 + math.min(n, MAX_LINES) * 19 + 10)
    W.AtCursor(pop)
    pop:Show()
end

function ns.HideSources()
    if pop then pop:Hide() end
end
