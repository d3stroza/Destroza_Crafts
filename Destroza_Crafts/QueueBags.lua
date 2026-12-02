-- Destroza Crafts - "Queue bags full" in Naowh's profession window: a button
-- under Naowh's "Add to Queue" that empties the Craft Queue and Shopping List
-- and queues exactly as many of the shown recipe as fit in your bags.
local _, ns = ...
local W = ns.W

local LABEL = "Add to Queue"
local addBtn, myBtn, ovenBtn, nameIndex
local lastName, current, fits
local ovenN, ovenWanted            -- Iron Oven: crafts queued / crafts the time allows
local OVEN_SECONDS = 15 * 60       -- an Iron Oven stands for 15 minutes
local COOKING = 185

-- Text on a button, whatever way it was made.
local function ButtonText(b)
    local t = b.GetText and b:GetText()
    if t and t ~= "" then return t end
    for _, k in ipairs({ "label", "text", "Text" }) do
        local fs = b[k]
        if type(fs) == "table" and fs.GetText then
            t = fs:GetText()
            if t and t ~= "" then return t end
        end
    end
    for _, region in ipairs({ b:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "FontString" then
            t = region:GetText()
            if t and t ~= "" then return t end
        end
    end
end

-- Naowh's "Add to Queue" button (visible one), found by its text.
local function FindAddButton()
    local f = EnumerateFrames()
    local function Is(fr)
        return fr ~= myBtn and fr:IsObjectType("Button") and fr:IsVisible() and ButtonText(fr) == LABEL
    end
    while f do
        local ok, yes = pcall(Is, f)
        if ok and yes then return f end
        f = EnumerateFrames(f)
    end
end

-- Recipe name (spell or result item, lower case) -> { prof, r }
local function BuildIndex()
    local nf = ns.Naowh()
    if not (nf and nf.RecipeData) then return nil end
    local idx = {}
    for _, prof in ipairs(ns.PROFESSIONS) do
        local data = nf.RecipeData[prof.id]
        for _, r in ipairs(data and data.recipes or {}) do
            if r.spell and r.item then
                local sn = C_Spell.GetSpellName(r.spell)
                local inm = C_Item.GetItemNameByID(r.item)
                if sn then idx[sn:lower()] = idx[sn:lower()] or { prof = prof, r = r } end
                if inm then idx[inm:lower()] = idx[inm:lower()] or { prof = prof, r = r } end
            end
        end
    end
    return idx
end

-- The recipe Naowh shows: the biggest text near the button that is a recipe name.
local function ShownRecipe()
    if not addBtn then return nil end
    local root = addBtn:GetParent()
    for _ = 1, 2 do
        local up = root and root:GetParent()
        if up and up ~= UIParent then root = up end
    end
    if not root then return nil end
    local best, bestSize, bestName
    local function Scan(frame, depth)
        for _, region in ipairs({ frame:GetRegions() }) do
            if region.GetObjectType and region:GetObjectType() == "FontString" and region:IsVisible() then
                local t = region:GetText()
                if t and t ~= "" and #t < 60 then
                    t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                    local hit = nameIndex and nameIndex[t:lower()]
                    if hit then
                        local _, size = region:GetFont()
                        size = size or 0
                        if not best or size > bestSize then best, bestSize, bestName = hit, size, t end
                    end
                end
            end
        end
        if depth < 5 then
            for _, child in ipairs({ frame:GetChildren() }) do
                if child:IsVisible() then Scan(child, depth + 1) end
            end
        end
    end
    Scan(root, 0)
    return best, bestName
end

local function Paint()
    if not myBtn then return end
    local hit, name = ShownRecipe()
    if not hit and name == nil and nameIndex then
        nameIndex = BuildIndex()          -- item names may have loaded since
        hit, name = ShownRecipe()
    end
    lastName = name
    current = hit and ns.BuildRow(hit.prof, hit.r) or nil
    fits = nil
    if current then
        fits = ns.RoundToStacks(current, (ns.CraftsThatFit(current, ns.MAX_CRAFTS)))
    end
    local ok = current and fits and fits > 0 and ns.Known(current.spell)
    myBtn.text:SetText(fits and ("Bags full: %d crafts"):format(fits) or "Queue bags full")
    myBtn:SetAlpha(ok and 1 or 0.45)
    -- Iron Oven: cooking only - as many crafts as fit in 15 minutes, minus the buffer
    ovenN, ovenWanted = nil, nil
    local cooking = current and current.prof and current.prof.id == COOKING
    if ovenBtn then
        ovenBtn:SetShown(cooking and addBtn and addBtn:IsVisible() or false)
        if cooking and current.cast then
            local byTime = math.floor(OVEN_SECONDS / current.cast) - (ns.db.ovenBuffer or 10)
            ovenWanted = math.max(0, math.min(byTime, ns.MAX_CRAFTS))
            ovenN = ovenWanted > 0 and (ns.CraftsThatFit(current, ovenWanted)) or 0
        end
        local okOven = ovenN and ovenN > 0 and ns.Known(current.spell)
        ovenBtn.text:SetText(ovenN and ("Iron Oven 15 min: %d crafts"):format(ovenN) or "Queue Iron Oven 15 min")
        ovenBtn:SetAlpha(okOven and 1 or 0.45)
    end
    -- both buttons as wide as the longer label needs (never narrower than Add to Queue)
    local w = math.max(150, addBtn and addBtn:GetWidth() or 0, myBtn.text:GetStringWidth() + 20,
        ovenBtn and ovenBtn:IsShown() and (ovenBtn.text:GetStringWidth() + 20) or 0)
    myBtn:SetWidth(w)
    if ovenBtn then ovenBtn:SetWidth(w) end
end

local function OvenClick()
    Paint()
    local tag = "|cffffd200" .. ns.NAME .. ":|r "
    if not current then
        print(tag .. "could not tell which recipe is shown.")
    elseif not ns.Known(current.spell) then
        print(tag .. ("you don't know %s yet."):format(current.name or "this recipe"))
    elseif not current.cast then
        print(tag .. "no cast time known for this recipe.")
    elseif not ovenN or ovenN < 1 then
        print(tag .. "no room in your bags for even one craft.")
    else
        ns.QueueOnly(current, ovenN)
        if ovenWanted and ovenN < ovenWanted then
            print(tag .. ("only %d of %d crafts fit in your bags - the oven will outlast them."):format(ovenN, ovenWanted))
        end
    end
end

local function Attach(b)
    if addBtn ~= b then
        b:HookScript("OnShow", function() if addBtn == b and myBtn then myBtn:Show(); Paint() end end)
        b:HookScript("OnHide", function() if addBtn == b and ovenBtn then ovenBtn:Hide() end end)
    end
    addBtn = b
    if not myBtn then
        myBtn = W.Button(b:GetParent(), "Queue bags full", 150, 22, function()
            Paint()
            local tag = "|cffffd200" .. ns.NAME .. ":|r "
            if not current then
                print(tag .. "could not tell which recipe is shown.")
            elseif not ns.Known(current.spell) then
                print(tag .. ("you don't know %s yet."):format(current.name or "this recipe"))
            elseif not fits or fits < 1 then
                print(tag .. "no room in your bags for even one craft.")
            else
                ns.QueueOnly(current, fits)
            end
        end)
        myBtn:HookScript("OnEnter", function(self)
            Paint()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Queue bags full", 1, 1, 1)
            GameTooltip:AddLine("Empties Naowh's Craft Queue and Shopping List, then queues as many of this recipe as fit in your free bag slots (reagents and results, 1 slot kept free), rounded down so the reagents come in full stacks.", 0.85, 0.85, 0.85, true)
            if current then
                GameTooltip:AddLine(("%s: %d crafts fit right now."):format(current.name or lastName or "?", fits or 0), 0.6, 0.8, 1, true)
                if not ns.Known(current.spell) then GameTooltip:AddLine("You don't know this recipe yet.", 1, 0.4, 0.4, true) end
            else
                GameTooltip:AddLine("No recipe recognised in Naowh's window.", 1, 0.6, 0.2, true)
            end
            GameTooltip:Show()
        end)
        myBtn:HookScript("OnLeave", GameTooltip_Hide)
        ovenBtn = W.Button(b:GetParent(), "Queue Iron Oven 15 min", 150, 22, OvenClick)
        ovenBtn:HookScript("OnEnter", function(self)
            Paint()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Queue Iron Oven 15 min", 1, 1, 1)
            GameTooltip:AddLine(("Empties Naowh's Craft Queue and Shopping List, then queues as many of this cooking recipe as you can cook in the 15 minutes an Iron Oven stands, minus %d crafts as a safety net so you have time to start. Never more than fit in your bags. The buffer is under Profit Crafts > Advanced."):format(ns.db.ovenBuffer or 10), 0.85, 0.85, 0.85, true)
            if current and current.cast then
                GameTooltip:AddLine(("%.1f sec per craft: %d crafts in 15 min, %d after the buffer."):format(
                    current.cast, math.floor(OVEN_SECONDS / current.cast), ovenWanted or 0), 0.6, 0.8, 1, true)
                if ovenN and ovenWanted and ovenN < ovenWanted then
                    GameTooltip:AddLine(("Only %d fit in your bags."):format(ovenN), 1, 0.6, 0.2, true)
                end
                if current.rod then GameTooltip:AddLine("Counted with Cookie's Stirring Rod (25% faster).", 0.6, 0.8, 1, true) end
            end
            GameTooltip:Show()
        end)
        ovenBtn:HookScript("OnLeave", GameTooltip_Hide)
        -- follow the shown recipe while the window is open
        local acc = 0
        myBtn:SetScript("OnUpdate", function(_, e)
            acc = acc + e
            if acc < 0.5 then return end
            acc = 0
            if not addBtn:IsVisible() then myBtn:Hide(); ovenBtn:Hide() return end
            local _, name = ShownRecipe()
            if name ~= lastName then Paint() end
        end)
    end
    myBtn:SetParent(b:GetParent())
    myBtn:ClearAllPoints()
    myBtn:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -4)
    myBtn:SetHeight(b:GetHeight() > 0 and b:GetHeight() or 22)
    myBtn:SetFrameLevel(b:GetFrameLevel() + 1)
    myBtn:Show()
    ovenBtn:SetParent(b:GetParent())
    ovenBtn:ClearAllPoints()
    ovenBtn:SetPoint("TOPRIGHT", myBtn, "BOTTOMRIGHT", 0, -4)
    ovenBtn:SetHeight(myBtn:GetHeight())
    ovenBtn:SetFrameLevel(b:GetFrameLevel() + 1)
    Paint()
end

-- Look for Naowh's button when a profession window opens (a few tries while
-- it builds itself).
local tries = 0
local ticker
local function Look()
    if addBtn and addBtn:IsVisible() then Attach(addBtn) return true end
    if not ns.NaowhReady or not ns.NaowhReady() then return false end
    nameIndex = nameIndex or BuildIndex()
    local b = FindAddButton()
    if b then Attach(b) return true end
    return false
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "BAG_UPDATE_DELAYED" }) do pcall(ev.RegisterEvent, ev, e) end
local bagQueued = false
ev:SetScript("OnEvent", function(_, e)
    if e == "BAG_UPDATE_DELAYED" then
        -- at most once a second while crafting (every craft changes the bags)
        if bagQueued or not (myBtn and myBtn:IsVisible()) then return end
        bagQueued = true
        C_Timer.After(1, function()
            bagQueued = false
            if myBtn and myBtn:IsVisible() then Paint() end
        end)
        return
    end
    if ticker then ticker:Cancel() end
    tries = 0
    ticker = C_Timer.NewTicker(0.3, function(self)
        tries = tries + 1
        if Look() or tries >= 10 then self:Cancel(); ticker = nil end
    end)
end)

-- /dcq: look again by hand (e.g. if Naowh's window opened without the event)
SLASH_DESTROZAQUEUEBAGS1 = "/dcq"
SlashCmdList.DESTROZAQUEUEBAGS = function()
    if Look() then
        print(("|cffffd200%s:|r Queue bags full attached%s."):format(ns.NAME,
            lastName and (" - recipe: " .. lastName) or " - no recipe recognised yet"))
    else
        print(("|cffffd200%s:|r Naowh's \"%s\" button not found - open the profession window first."):format(ns.NAME, LABEL))
    end
end
