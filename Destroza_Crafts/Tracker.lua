-- Destroza Crafts - Skill-Up Tracker: a small window for while you
-- craft. It lists the steps of the Skill-Up route in order - icon, name, how
-- many crafts, the skill range - with an arrow at the step you are on and a
-- bar for how far you are in it. Steps you lack materials for are greyed out,
-- finished steps struck through (or hidden). Hover a step: its materials.
-- Click a step: a menu (queue, materials, alternatives, where to learn).
-- Trainer steps: click for a waypoint. Works without the main window.
local _, ns = ...
local W = ns.W

local T = {}
ns.SUTracker = T

local WIDTH = 330
local ROW_H = 22
local CUR_H = 38           -- the current step: one more line and a bar
local MAX_ROWS = 14        -- rows shown at once; the mouse wheel scrolls
local frame
local offset, userScrolled = 0, false
local rows = {}

local function db() return ns.db.su end
local function SU() return ns.SU end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
local function SavePosition()
    local point, _, rel, x, y = frame:GetPoint(1)
    db().tracker = { point = point, rel = rel, x = x, y = y }
end

local function RowTooltip(self)
    local e = self.e
    if not e then return end
    local su = SU()
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if e.kind == "train" and e.step.book then
        GameTooltip:SetItemByID(e.step.book)
        GameTooltip:AddLine("Expert comes from this book, not from the trainer.", 1, 0.82, 0, true)
        if e.cost and e.cost > 0 then GameTooltip:AddDoubleLine("Cost", ns.Money(e.cost), 0.8, 0.8, 0.8, 1, 1, 1) end
        if not e.done then GameTooltip:AddLine("Click: put it on the Shopping List", 0.6, 0.8, 1) end
        GameTooltip:Show()
        return
    end
    if e.kind == "train" then
        GameTooltip:AddLine("Train " .. (e.train.name or "next rank"), 1, 0.82, 0)
        if e.step.artisanQuest then GameTooltip:AddLine("Needs a quest first.", 1, 0.6, 0.2) end
        if e.train.cap then GameTooltip:AddLine(("Raises your cap to %d."):format(e.train.cap), 0.85, 0.85, 0.85) end
        if e.cost then GameTooltip:AddDoubleLine("Cost", ns.Money(e.cost), 0.8, 0.8, 0.8, 1, 1, 1) end
        local txt = e.row and ns.SourceText(e.row)
        if txt and txt ~= "" then GameTooltip:AddLine(txt, 1, 1, 1, true) end
        if not e.done then GameTooltip:AddLine("Click: waypoint to the nearest trainer", 0.6, 0.8, 1) end
        GameTooltip:Show()
        return
    end
    if e.kind == "done" then
        GameTooltip:AddLine(e.name, 0.6, 0.6, 0.6)
        GameTooltip:AddLine(("Finished: %d -> %d"):format(e.from, e.to), 0.25, 1, 0.25)
        GameTooltip:Show()
        return
    end
    local c, s = e.step.c, e.step
    GameTooltip:AddLine(e.name, 1, 1, 1)
    GameTooltip:AddDoubleLine("Skill", ("%d -> %d"):format(s.from, s.to), 0.8, 0.8, 0.8, 1, 1, 1)
    if e.done then
        GameTooltip:AddLine("Finished.", 0.25, 1, 0.25)
        GameTooltip:Show()
        return
    end
    GameTooltip:AddDoubleLine(e.current and "Crafts left" or "Crafts", e.crafts, 0.8, 0.8, 0.8, 1, 1, 1)
    if s.toolFor then GameTooltip:AddLine("Made once: a tool the next crafts need.", 0.6, 0.8, 1, true) end
    if s.rodFor then GameTooltip:AddLine("Made once: the rod the next enchants need.", 0.6, 0.8, 1, true) end
    -- materials for the crafts (left)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("Materials for %d crafts"):format(e.crafts), 1, 0.82, 0)
    for _, p in ipairs(c.parts) do
        local have, need = su.Count(p.id), p.need * e.crafts
        GameTooltip:AddDoubleLine(("|T%d:14:14:0:0:64:64:5:59:5:59|t %s"):format(C_Item.GetItemIconByID(p.id) or 134400,
            C_Item.GetItemNameByID(p.id) or ("item " .. p.id)),
            ("%s%d|r / %d"):format(have >= need and "|cff50e050" or "|cffff6060", have, need), 1, 1, 1, 1, 1, 1)
    end
    if e.state == "vendor" then
        GameTooltip:AddLine("Only merchant items missing.", 1, 0.82, 0, true)
    elseif e.state == "missing" then
        GameTooltip:AddLine("Materials missing (bags + bank).", 1, 0.4, 0.4, true)
    end
    if not c.known then
        local txt = ns.SourceText(su.SourceRow(c))
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffff8040Learn first:|r " .. (txt ~= "" and txt or "?"), 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: menu (queue, materials, alternatives)", 0.6, 0.8, 1)
    GameTooltip:Show()
end

-- "Recipe on the Shopping List": for a recipe you can buy (not from a trainer)
local function RecipeEntry(su, c)
    local id, ah, have = su.RecipeItem and su.RecipeItem(c)
    local tip
    if not id then
        tip = c.known and "You have learned it already." or "Taught by a trainer - nothing to buy."
    elseif have then
        tip = "It is in your bags - use it."
    elseif ah then
        tip = "Auction House: " .. ns.Money(ah) .. " (Naowh's last scan). Naowh's Shopping List buys it there."
    else
        tip = "Not in Naowh's last scan of the Auction House - on the list it waits for a listing."
    end
    return { text = "Recipe on the Shopping List" .. (ah and not have and ("  |cffbbbbbb" .. ns.Money(ah) .. "|r") or ""),
        disabled = not id or have, func = function() su.AddRecipe(c) end, tip = tip }
end

local function RowClick(self, button)
    if ns.W.JustClosed(button) then return end
    local e = self.e
    if not e or e.done or e.kind == "done" then return end
    local su = SU()
    GameTooltip:Hide()
    if e.kind == "train" and e.step.book then
        su.AddBook(e.step.book)
        return
    end
    if e.kind == "train" then
        if e.row then ns.WaypointNearest(e.row) end
        return
    end
    local c, s = e.step.c, e.step
    local srow = su.SourceRow(c)
    local qstep = { c = c, count = e.crafts, from = math.max(s.from, e.live or s.from), to = s.to }
    W.OpenMenu(e.name, {
        { text = ("Queue %d crafts"):format(e.crafts), disabled = not c.known or e.crafts < 1,
          func = function() su.QueueStep(qstep) end,
          tip = c.known and "Into Naowh's Craft Queue (it adds the missing materials to the Shopping List)."
              or "This character hasn't learned the recipe yet." },
        { text = "Materials on the Shopping List", disabled = not ns.SUMaterials,
          func = function() ns.SUMaterials.AddStep(qstep) end, tip = "Only what is missing in your bags." },
        { text = "Alternatives for this step", disabled = not su.ShowAlternatives,
          func = function() su.ShowAlternatives(s, self) end },
        { text = "Waypoint: where to learn it", disabled = c.known or not srow,
          func = function() ns.WaypointNearest(srow) end },
        RecipeEntry(su, c),
    })
end

local function MakeRow(i)
    local r = CreateFrame("Button", nil, frame.list)
    r:SetHeight(ROW_H)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.arrow = W.Text(r, 14, 1)
    r.arrow:SetPoint("TOPLEFT", 2, -3)
    r.arrow:SetText(">")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(18, 18)
    r.icon:SetPoint("TOPLEFT", 16, -2)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.range = W.Text(r, 10, 0.7)
    r.range:SetPoint("TOPRIGHT", -4, -6)
    r.range:SetJustifyH("RIGHT")
    r.name = W.Text(r, 11, 1)
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -3)
    r.name:SetPoint("RIGHT", r.range, "LEFT", -6, 0)
    r.name:SetWordWrap(false)
    r.strike = r:CreateTexture(nil, "OVERLAY")
    r.strike:SetHeight(1)
    r.strike:SetColorTexture(1, 1, 1, 0.55)
    r.strike:SetPoint("LEFT", r.name, "LEFT", 0, 0)
    -- current step: second line and a progress bar
    r.sub = W.Text(r, 10, 0.85)
    r.sub:SetPoint("TOPLEFT", r.icon, "BOTTOMRIGHT", 6, 0)
    r.sub:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.bar = CreateFrame("Frame", nil, r)
    r.bar:SetPoint("BOTTOMLEFT", 16, 3)
    r.bar:SetPoint("BOTTOMRIGHT", -4, 3)
    r.bar:SetHeight(3)
    W.Skin(r.bar, 0.5, 0, 0, 0, 0)
    r.bar.fill = r.bar:CreateTexture(nil, "ARTWORK")
    r.bar.fill:SetPoint("TOPLEFT")
    r.bar.fill:SetPoint("BOTTOMLEFT")
    r:SetScript("OnEnter", RowTooltip)
    r:SetScript("OnLeave", GameTooltip_Hide)
    r:SetScript("OnClick", RowClick)
    rows[i] = r
    return r
end

local function Build()
    frame = CreateFrame("Frame", "Destroza_VendorCraftsTracker", UIParent)
    frame:SetSize(WIDTH, 200)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    W.Skin(frame, 0.92, 0.12)
    local p = db().tracker
    if p and p.point then
        frame:SetPoint(p.point, UIParent, p.rel or p.point, p.x or 0, p.y or 0)
    else
        frame:SetPoint("RIGHT", UIParent, "RIGHT", -260, 80)
    end

    local r, g, b = W.Accent()
    frame.title = W.Text(frame, 12, 1)
    frame.title:SetPoint("TOPLEFT", 10, -8)
    frame.title:SetText(("|cff%02x%02x%02xSkill-Up|r Tracker"):format(r * 255, g * 255, b * 255))

    local close = CreateFrame("Button", nil, frame)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -4)
    close.text = W.Text(close, 14, 0.6)
    close.text:SetPoint("CENTER")
    close.text:SetText("x")
    close:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1, 1) end)
    close:SetScript("OnLeave", function(self) self.text:SetTextColor(1, 1, 1, 0.6) end)
    close:SetScript("OnClick", function() T.Toggle(false) end)

    -- maximize: back to the big window on the Skill-Up tab, the tracker closes
    local max = CreateFrame("Button", nil, frame)
    max:SetSize(20, 20)
    max:SetPoint("RIGHT", close, "LEFT", -2, 0)
    max.text = W.Text(max, 12, 0.6)
    max.text:SetPoint("CENTER")
    max.text:SetText("[ ]")
    max:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1, 1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Maximize", 1, 1, 1)
        GameTooltip:AddLine("Opens Destroza Crafts on the Skill-Up tab and closes the tracker.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    max:SetScript("OnLeave", function(self) self.text:SetTextColor(1, 1, 1, 0.6); GameTooltip:Hide() end)
    max:SetScript("OnClick", function()
        T.Toggle(false)
        local big = _G.Destroza_VendorCraftsFrame
        if not (big and big:IsShown() and ns.db.page == "skill") then ns.OpenPage("skill") end
    end)

    -- Profession, skill and a bar towards the target
    frame.prof = W.Text(frame, 11, 0.9)
    frame.prof:SetPoint("TOPLEFT", 10, -28)
    frame.prof:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT", 10, -44)
    bar:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    bar:SetHeight(6)
    W.Skin(bar, 0.5, 0.1, 0, 0, 0)
    bar.fill = bar:CreateTexture(nil, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT")
    bar.fill:SetPoint("BOTTOMLEFT")
    bar.fill:SetColorTexture(r, g, b, 0.9)
    frame.bar = bar

    -- the step list
    frame.list = CreateFrame("Frame", nil, frame)
    frame.list:SetPoint("TOPLEFT", 6, -58)
    frame.list:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
    frame.list:SetHeight(10)
    frame.list:EnableMouseWheel(true)
    frame.list:SetScript("OnMouseWheel", function(_, d)
        offset = offset - d
        userScrolled = true
        T.Paint()
    end)
    frame.empty = W.Text(frame.list, 11, 0.7)
    frame.empty:SetPoint("TOPLEFT", 6, -4)
    frame.empty:SetPoint("RIGHT", frame.list, "RIGHT", -6, 0)
    frame.empty:SetWordWrap(true)
    frame.more = W.Text(frame, 10, 0.5)
    frame.more:SetJustifyH("CENTER")

    frame.warn = W.Text(frame, 10, 1)
    frame.warn:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    frame.warn:SetWordWrap(true)

    frame.showDone = W.Check(frame, "Show finished steps", function() return db().trackerDone ~= false end,
        function(v) db().trackerDone = v and true or false; userScrolled = false; T.Paint() end,
        "Finished steps stay in the list, struck through. Off: the list starts at the step you are on.")
    frame.open = W.Button(frame, "Open route", 86, 22, function()
        ns.db.page = "skill"
        if not (ns.frame and ns.frame:IsShown()) then ns.Toggle() end
        if ns.frame and ns.frame.PaintTabs then ns.frame.PaintTabs() end
        ns.ShowPage()
    end, "The whole route in the main window.")
    frame.refresh = W.Button(frame, "Refresh", 66, 22, function() T.Sync(true) end, "Plan the route again.")

    frame:SetScript("OnShow", function() userScrolled = false; T.Sync(true) end)
    frame:Hide()
end

-------------------------------------------------------------------------------
-- Entries: finished steps, then the route
-------------------------------------------------------------------------------
local function Entries()
    local su = SU()
    local out, curIndex = {}, nil
    local route = su.route
    if not route then return out end
    local live = ns.Skill(su.profID) or su.from
    local showDone = db().trackerDone ~= false
    if showDone and su.live then
        for _, d in ipairs(su.DoneList(su.profID)) do
            if d.to <= (su.from or 0) then
                local name = d.train and ("Train " .. d.train)
                    or C_Spell.GetSpellName(d.spell or 0) or (d.item and C_Item.GetItemNameByID(d.item)) or "?"
                out[#out + 1] = { kind = "done", done = true, name = name, from = d.from, to = d.to,
                    icon = d.train and (C_Spell.GetSpellTexture(d.spell or 0) or 136246)
                        or (d.item and C_Item.GetItemIconByID(d.item)) or C_Spell.GetSpellTexture(d.spell or 0) or 134400 }
            end
        end
    end
    local cur = su.CurrentStep()
    local reached = false
    for _, s in ipairs(route.steps) do
        local isCur = s == cur
        if isCur then reached = true end
        local done = not reached
        if not done or showDone then
            local e = { step = s, done = done, current = isCur, live = live }
            if s.train then
                e.kind, e.train, e.cost = "train", s.train, s.cost
                e.name = "Train " .. (s.train.name or "next rank")
                e.icon = C_Spell.GetSpellTexture(s.train.spell or 0) or 136246
                if s.book then
                    e.name = "Book: " .. su.BookName(s.book)
                    e.icon = C_Item.GetItemIconByID(s.book) or e.icon
                end
                e.row = su.TrainRow(s.train)
            else
                e.kind = "craft"
                e.name = su.RecipeName(s.c)
                e.icon = su.RecipeIcon(s.c)
                e.crafts = isCur and su.Remaining(s, live) or (s.count or 0)
                if not done then
                    local _, state = su.Missing(s, e.crafts)
                    e.state = state
                end
            end
            out[#out + 1] = e
            if isCur then curIndex = #out end
        end
    end
    return out, curIndex
end

-------------------------------------------------------------------------------
-- Paint
-------------------------------------------------------------------------------
function T.Paint()
    if not (frame and frame:IsShown()) then return end
    local su = SU()
    local prof = su.profID and ns.PROF_BY_ID[su.profID]
    local live = su.profID and ns.Skill(su.profID)
    local r, g, b = W.Accent()

    if not prof or not su.route then
        frame.prof:SetText("")
        frame.bar.fill:SetWidth(1)
    else
        local to = su.to or 300
        frame.prof:SetText(("|cffffffff%s|r  %s / %d%s"):format(prof.name,
            live and ("|cffffffff" .. live .. "|r") or "|cffbbbbbbnot learned|r", to,
            su.live and "" or "  |cffbbbbbb(route starts at " .. su.from .. ")|r"))
        local frac = math.max(0, math.min(1, (live or su.from or 0) / to))
        frame.bar.fill:SetWidth(math.max(1, (frame.bar:GetWidth() or (WIDTH - 20)) * frac))
    end

    local list, curIndex = Entries()
    -- keep the current step near the top unless you scrolled yourself
    local maxOff = math.max(0, #list - MAX_ROWS)
    if not userScrolled then offset = math.max(0, (curIndex or 1) - 3) end
    offset = math.max(0, math.min(offset, maxOff))

    local y = 0
    for _, row in ipairs(rows) do row:Hide() end
    local shown = 0
    for i = offset + 1, math.min(#list, offset + MAX_ROWS) do
        shown = shown + 1
        local e = list[i]
        local row = rows[shown] or MakeRow(shown)
        row.e = e
        local h = e.current and e.kind == "craft" and CUR_H or ROW_H
        row:SetHeight(h)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame.list, "TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", frame.list, "RIGHT", 0, 0)
        y = y + h
        row.icon:SetTexture(e.icon or 134400)
        -- name: "12x Name"
        local name = e.name or "?"
        if e.kind == "craft" and e.step.c.made > 1 then name = name .. (" |cffbbbbbb(x%d)|r"):format(e.step.c.made) end
        if e.kind == "craft" and not e.done then name = ("|cffffffff%dx|r  "):format(e.crafts) .. name end
        if e.kind == "train" then name = "|cffffd200" .. name .. "|r" end
        if e.kind == "craft" and not e.done and not e.step.c.known then name = name .. " |cffff8040(learn)|r" end
        row.name:SetText(name)
        local from, to = e.from or (e.step and e.step.from), e.to or (e.step and e.step.to)
        row.range:SetText(e.kind == "train" and ("at %d"):format(from or 0) or (from and to and ("%d-%d"):format(from, to) or ""))
        -- arrow at the step you are on
        row.arrow:SetShown(e.current and true or false)
        row.arrow:SetTextColor(r, g, b, 1)
        row.bg:SetColorTexture(r, g, b, e.current and 0.12 or 0)
        -- finished: struck through and dim; materials missing: greyed out
        if e.done then
            row.name:SetTextColor(0.6, 0.6, 0.6, 1)
            row.icon:SetDesaturated(true)
            row:SetAlpha(0.55)
            row.strike:SetWidth(math.min(row.name:GetStringWidth(), row.name:GetWidth() > 0 and row.name:GetWidth() or 999))
            row.strike:Show()
        else
            row.name:SetTextColor(1, 1, 1, 1)
            row.strike:Hide()
            local lacking = e.kind == "craft" and e.state and e.state ~= "ok"
            row.icon:SetDesaturated(lacking and true or false)
            row:SetAlpha(lacking and 0.5 or 1)
        end
        -- current step: crafts left, chance and how far you are in it
        if e.current and e.kind == "craft" then
            local s = e.step
            local ch = su.Chance(live or s.from, s.c)
            local band = su.BandOf(s.c, live or s.from)
            row.sub:SetText(("%d crafts left   chance %s%d%%|r   %d / %d"):format(e.crafts,
                su.BAND_COLORS[band], math.floor(ch * 100 + 0.5), live or s.from, s.to))
            row.sub:Show()
            local span = math.max(1, s.to - s.from)
            local frac = math.max(0, math.min(1, ((live or s.from) - s.from) / span))
            row.bar.fill:SetColorTexture(r, g, b, 0.9)
            row.bar.fill:SetWidth(math.max(1, (row.bar:GetWidth() > 0 and row.bar:GetWidth() or (WIDTH - 30)) * frac))
            row.bar:Show()
        else
            row.sub:Hide()
            row.bar:Hide()
        end
        row:Show()
    end
    if #list == 0 then
        frame.empty:SetText(ns.NaowhReady() and "No route yet - open the route and pick a profession."
            or "Naowh Forever is not loaded.")
        frame.empty:Show()
        y = 34
    else
        frame.empty:Hide()
    end
    frame.list:SetHeight(math.max(y, 10))

    local by = -58 - y - 4
    if #list > MAX_ROWS then
        frame.more:ClearAllPoints()
        frame.more:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, by)
        frame.more:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
        frame.more:SetText(("%d-%d of %d  -  mouse wheel scrolls"):format(offset + 1, offset + shown, #list))
        frame.more:Show()
        by = by - 14
    else
        frame.more:Hide()
    end
    local warn = ns.ScanWarning()
    if warn then
        frame.warn:ClearAllPoints()
        frame.warn:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, by)
        frame.warn:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
        frame.warn:SetText("|cffff5050" .. warn .. "|r")
        frame.warn:Show()
        by = by - (frame.warn:GetStringHeight() or 12) - 4
    else
        frame.warn:Hide()
    end
    by = by - 4
    frame.showDone:ClearAllPoints()
    frame.showDone:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, by)
    frame.showDone:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    frame.showDone:Update()
    by = by - 26
    frame.refresh:ClearAllPoints()
    frame.refresh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, by)
    frame.open:ClearAllPoints()
    frame.open:SetPoint("RIGHT", frame.refresh, "LEFT", -6, 0)
    frame:SetHeight(-by + 30)
end
local Paint = T.Paint

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
-- recompute = true: work out the route again (skill changed, window closed).
function T.Sync(recompute)
    if not (frame and frame:IsShown()) then return end
    if recompute or not SU().route then SU().Recalc() end
    Paint()
end

-- Open or not is kept per character (1.48.2) - account-wide it popped up on
-- every twink, with a route for a profession the twink doesn't have.
local function Shown()
    local c = ns.cdb
    if not c then return false end
    if c.trackerShown == nil then
        -- from older versions: only where the planned profession is learned
        c.trackerShown = (db().trackerShown and ns.Skill(SU().Profession())) and true or false
    end
    return c.trackerShown
end

function T.Toggle(show)
    if not frame then Build() end
    if show == nil then show = not frame:IsShown() end
    if ns.cdb then ns.cdb.trackerShown = show and true or false end
    frame:SetShown(show)
    -- the mini view replaces the big window
    if show then
        local big = _G.Destroza_VendorCraftsFrame
        if big and big:IsShown() then big:Hide() end
    end
end

function T.Init()
    if Shown() then
        -- Give Naowh a moment to load its data after login.
        C_Timer.After(3, function() if Shown() then T.Toggle(true) end end)
    end
end
