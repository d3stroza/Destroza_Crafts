-- Destroza Vendor Crafts - Skill-Up Tracker: a small window for while you
-- craft. It shows the step of the Skill-Up route you are on, how many crafts
-- are left, your materials for them and what comes next. It works on its own:
-- the main window can stay closed.
local _, ns = ...
local W = ns.W

local T = {}
ns.SUTracker = T

local WIDTH = 300
local MAX_MATS = 6
local frame

local function db() return ns.db.su end
local function SU() return ns.SU end

local function MoneyShort(copper) return ns.Money(copper or 0) end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
local function SavePosition()
    local point, _, rel, x, y = frame:GetPoint(1)
    db().tracker = { point = point, rel = rel, x = x, y = y }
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

    -- The current step
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetSize(32, 32)
    frame.icon:SetPoint("TOPLEFT", 10, -58)
    frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.step = W.Text(frame, 13, 1)
    frame.step:SetPoint("TOPLEFT", frame.icon, "TOPRIGHT", 8, -1)
    frame.step:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    frame.step:SetWordWrap(false)
    frame.info = W.Text(frame, 11, 0.85)
    frame.info:SetPoint("TOPLEFT", frame.step, "BOTTOMLEFT", 0, -4)
    frame.info:SetPoint("RIGHT", frame, "RIGHT", -10, 0)

    -- "Learn first" / "Train" line with a waypoint button
    frame.learn = W.Text(frame, 11, 1)
    frame.learn:SetPoint("TOPLEFT", 10, -98)
    frame.learn:SetPoint("RIGHT", frame, "RIGHT", -86, 0)
    frame.way = W.Button(frame, "Waypoint", 70, 18, function(self)
        if self.row then ns.WaypointNearest(self.row) end
    end, "Waypoint to the nearest place to learn it.")
    frame.way:SetPoint("TOPRIGHT", -10, -96)

    -- Materials
    frame.matsHead = W.Text(frame, 10, W.SECTION_A)
    frame.mats = {}
    for i = 1, MAX_MATS do
        local m = CreateFrame("Frame", nil, frame)
        m:SetHeight(17)
        m:SetPoint("LEFT", 10, 0)
        m:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
        m.icon = m:CreateTexture(nil, "ARTWORK")
        m.icon:SetSize(14, 14)
        m.icon:SetPoint("LEFT")
        m.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        m.name = W.Text(m, 11, 0.9)
        m.name:SetPoint("LEFT", m.icon, "RIGHT", 6, 0)
        m.name:SetPoint("RIGHT", m, "RIGHT", -70, 0)
        m.name:SetWordWrap(false)
        m.count = W.Text(m, 11, 1)
        m.count:SetPoint("RIGHT")
        m.count:SetJustifyH("RIGHT")
        frame.mats[i] = m
    end
    frame.matsNote = W.Text(frame, 10, 0.8)
    frame.matsNote:SetPoint("RIGHT", frame, "RIGHT", -10, 0)

    frame.next = W.Text(frame, 11, 0.75)
    frame.next:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    frame.next:SetWordWrap(false)
    frame.warn = W.Text(frame, 10, 1)
    frame.warn:SetPoint("RIGHT", frame, "RIGHT", -10, 0)

    frame.queue = W.Button(frame, "Queue", 80, 20, function(self)
        if self.step then SU().QueueStep(self.step) end
    end, "Put the crafts left in this step into Naowh's Craft Queue (it adds the missing materials to the Shopping List).")
    frame.open = W.Button(frame, "Open route", 90, 20, function()
        ns.db.page = "skill"
        if not (ns.frame and ns.frame:IsShown()) then ns.Toggle() end
        if ns.frame and ns.frame.PaintTabs then ns.frame.PaintTabs() end
        ns.ShowPage()
    end, "The whole route in the main window.")
    frame.refresh = W.Button(frame, "Refresh", 70, 20, function() T.Sync(true) end)

    frame:SetScript("OnShow", function() T.Sync(true) end)
    frame:Hide()
end

-------------------------------------------------------------------------------
-- Paint
-------------------------------------------------------------------------------
local function Chance(c, skill)
    local ch = SU().Chance(skill, c)
    local band = SU().BandOf(c, skill)
    return ("%s%d%%|r"):format(SU().BAND_COLORS[band], math.floor(ch * 100 + 0.5))
end

local function Paint()
    if not (frame and frame:IsShown()) then return end
    local su = SU()
    local y = -98   -- where the variable part starts
    local function Below(widget, h, x)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", frame, "TOPLEFT", x or 10, y)
        widget:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
        y = y - h
    end

    local prof = su.profID and ns.PROF_BY_ID[su.profID]
    local live = su.profID and ns.Skill(su.profID)
    local step, nextStep, at = su.CurrentStep()
    frame.learn:Hide(); frame.way:Hide()
    frame.matsHead:Hide(); frame.matsNote:Hide()
    for _, m in ipairs(frame.mats) do m:Hide() end
    frame.queue:Hide()

    if not prof or not su.route then
        frame.prof:SetText("")
        frame.bar.fill:SetWidth(1)
        frame.icon:SetTexture(134400)
        frame.step:SetText(ns.NaowhReady() and "No route" or "Naowh Forever is not loaded")
        frame.info:SetText("|cffbbbbbbOpen the route to pick a profession.|r")
    else
        local to = su.to or 300
        frame.prof:SetText(("|cffffffff%s|r  %s / %d%s"):format(prof.name,
            live and ("|cffffffff" .. live .. "|r") or "|cffbbbbbbnot learned|r", to,
            su.live and "" or "  |cffbbbbbb(route starts at " .. su.from .. ")|r"))
        local frac = math.max(0, math.min(1, (live or su.from or 0) / to))
        frame.bar.fill:SetWidth(math.max(1, (frame.bar:GetWidth() or (WIDTH - 20)) * frac))

        if not step then
            frame.icon:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
            frame.step:SetText(su.route.reach >= to and "|cff40ff40Target reached|r" or "|cffff5050Route stops here|r")
            frame.info:SetText(su.route.reach >= to and "" or ("|cffbbbbbbno craft or trainer found after %d|r"):format(su.route.reach))
        elseif step.train then
            frame.icon:SetTexture(C_Spell.GetSpellTexture(step.train.spell or 0) or 136246)
            frame.step:SetText("|cffffd200Train " .. (step.train.name or "next rank") .. "|r")
            frame.info:SetText(("Raises your cap to %d   %s"):format(step.train.cap, MoneyShort(step.cost)))
            local row = su.TrainRow(step.train)
            local txt = ns.SourceText(row)
            frame.learn:SetText(txt ~= "" and txt or "Trainer")
            frame.learn:Show()
            frame.way.row = row
            frame.way:Show()
            y = y - 22
        else
            local c = step.c
            local left = su.Remaining(step, at)
            local name = su.RecipeName(c)
            if c.made > 1 then name = name .. (" |cffbbbbbb(x%d)|r"):format(c.made) end
            frame.icon:SetTexture(su.RecipeIcon(c))
            frame.step:SetText(name)
            frame.info:SetText(("|cffffffff%d|r crafts left   chance %s   -> %d"):format(left, Chance(c, at), step.to))
            if not c.known then
                local row = su.SourceRow(c)
                local txt = ns.SourceText(row)
                frame.learn:SetText("|cffff8040Learn first:|r " .. (txt ~= "" and txt or "?"))
                frame.learn:Show()
                frame.way.row = row
                frame.way:Show()
                y = y - 22
            end

            -- Materials for the crafts left
            y = y - 4
            frame.matsHead:SetText(("MATERIALS FOR %d CRAFTS"):format(left))
            Below(frame.matsHead, 16)
            frame.matsHead:Show()
            for i, p in ipairs(c.parts) do
                local m = frame.mats[i]
                if not m then break end
                local have, need = su.Count(p.id), p.need * left
                m.icon:SetTexture(C_Item.GetItemIconByID(p.id) or 134400)
                m.name:SetText(C_Item.GetItemNameByID(p.id) or ("item " .. p.id))
                m.count:SetText(("%s%d|r / %d"):format(have >= need and "|cff50e050" or "|cffff6060", have, need))
                Below(m, 17)
                m:Show()
            end
            local _, state = su.Missing(step, left)
            if state ~= "ok" then
                frame.matsNote:SetText(state == "vendor" and "|cffffd200Only merchant items missing.|r"
                    or "|cffff6060Missing materials - see the tooltip in the route.|r")
                Below(frame.matsNote, 15)
                frame.matsNote:Show()
            end
            if c.known then
                frame.queue.step = { c = c, count = left, from = at, to = step.to }
                frame.queue:Show()
            end
        end
    end

    -- What comes next
    y = y - 6
    if nextStep then
        local txt = nextStep.train and ("|cffffd200Train " .. (nextStep.train.name or "next rank") .. "|r at " .. nextStep.from)
            or (("%s  |cffbbbbbb%d -> %d|r"):format(su.RecipeName(nextStep.c), nextStep.from, nextStep.to))
        frame.next:SetText("|cffbbbbbbNext:|r " .. txt)
        Below(frame.next, 16)
        frame.next:Show()
    else
        frame.next:Hide()
    end
    local warn = ns.ScanWarning()
    if warn then
        frame.warn:SetText("|cffff5050" .. warn .. "|r")
        Below(frame.warn, 15)
        frame.warn:Show()
    else
        frame.warn:Hide()
    end

    -- Buttons
    y = y - 6
    frame.refresh:ClearAllPoints()
    frame.refresh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, y)
    frame.open:ClearAllPoints()
    frame.open:SetPoint("RIGHT", frame.refresh, "LEFT", -6, 0)
    frame.queue:ClearAllPoints()
    frame.queue:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, y)
    frame:SetHeight(-y + 30)
end

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
-- recompute = true: work out the route again (skill changed, window closed).
function T.Sync(recompute)
    if not (frame and frame:IsShown()) then return end
    if recompute or not SU().route then SU().Recalc() end
    Paint()
end

function T.Toggle(show)
    if not frame then Build() end
    if show == nil then show = not frame:IsShown() end
    db().trackerShown = show and true or false
    frame:SetShown(show)
end

function T.Init()
    if db().trackerShown then
        -- Give Naowh a moment to load its data after login.
        C_Timer.After(3, function() if db().trackerShown then T.Toggle(true) end end)
    end
end
