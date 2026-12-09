-- Destroza Crafts - Raid Prep mini view: a small window with the active
-- preset's packing list to keep open in the game. Every planned item with
-- "in bags / planned" (green packed, yellow = hand-in mats, red missing) and
-- "+N" = how many more your account holds (other characters, banks, mail).
-- A switch hides what is packed; "Shopping List" puts the rest on Naowh's list.
-- Opening it closes the big window; [ ] goes back to the Raid Prep tab.
local _, ns = ...
local W = ns.W
local R = ns.Raid

local M = {}
R.Mini = M

local WIDTH = 300
local ROW_H = 20
local MAX_ROWS = 18        -- rows shown at once; the mouse wheel scrolls
local TOP_H = 84           -- title + character + switch row
local FOOT_H = 26

local frame
local rows = {}
local offset = 0
local hideCheck

local function db() return R.DB() end

-------------------------------------------------------------------------------
-- Which character the list is for: this one, or a twink you mail consumables
-- to. Kept per character (ns.cdb.raidMiniTarget = { key, first, label }).
-------------------------------------------------------------------------------
local function Target()
    local t = ns.cdb and ns.cdb.raidMiniTarget
    if type(t) ~= "table" or not t.key then return nil end
    return t
end

-------------------------------------------------------------------------------
-- Mail you send to your characters counts for them at once, until they open
-- their mailbox. Syndicator does that itself; with EllesmereUI or Naowh as the
-- source we keep it: db().sent[first name] = { t = time, items = { [id] = n } }.
-------------------------------------------------------------------------------
local SENT_DAYS = 30
local pending
local function FirstOf(name)
    local f = name and tostring(name):match("^[^%s%-]+")
    return f and f:lower() or nil
end
local function Sent() db().sent = db().sent or {}; return db().sent end

function R.SentTo(first, id)
    if ns.AccountFromSyndicator and ns.AccountFromSyndicator() then return 0 end
    local e = first and Sent()[FirstOf(first)]
    if not e or (time() - (e.t or 0)) > SENT_DAYS * 86400 then return 0 end
    return e.items and e.items[id] or 0
end

local mailEv = CreateFrame("Frame")
mailEv:RegisterEvent("MAIL_INBOX_UPDATE")
mailEv:SetScript("OnEvent", function(self, event)
    if event == "MAIL_INBOX_UPDATE" then
        -- this character looked at its mailbox: its mail data is current now
        local me = FirstOf(UnitName("player"))
        if me and db().sent and db().sent[me] then db().sent[me] = nil end
        return
    end
    self:UnregisterEvent("MAIL_SEND_SUCCESS")
    self:UnregisterEvent("MAIL_FAILED")
    if event == "MAIL_SEND_SUCCESS" and pending then
        local e = Sent()[pending.to] or { items = {} }
        for id, n in pairs(pending.items) do e.items[id] = (e.items[id] or 0) + n end
        e.t = time()
        Sent()[pending.to] = e
        if M.Sync then C_Timer.After(2.2, M.Sync) end
    end
    pending = nil
end)
hooksecurefunc("SendMail", function(recipient)
    local to = FirstOf(recipient)
    if not to then return end
    local items, any = {}, false
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local link = GetSendMailItemLink(i)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id then
            local _, _, _, count = GetSendMailItem(i)
            items[id] = (items[id] or 0) + (count or 1)
            any = true
        end
    end
    if not any then return end
    pending = { to = to, items = items }
    mailEv:RegisterEvent("MAIL_SEND_SUCCESS")
    mailEv:RegisterEvent("MAIL_FAILED")
end)

local function SavePosition()
    local point, _, rel, x, y = frame:GetPoint(1)
    db().mini = { point = point, rel = rel, x = x, y = y }
end

local function TitleText(target)
    local r, g, b = W.Accent()
    local preset = target and R.PresetFor(target.first) or R.ActiveName()
    return ("|cff%02x%02x%02xRaid Prep|r - %s"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255), preset or "?")
end

local function ForText(target)
    return "For: " .. (target and (target.colored or target.label) or "|cffffffffThis character|r") .. "  |cff888888v|r"
end

local function SetTarget(c)
    if not ns.cdb then return end
    ns.cdb.raidMiniTarget = c and { key = c.key, first = c.first, label = c.label, colored = c.colored } or nil
    offset = 0
    M.Paint()
end

local function ForMenu()
    local list = ns.AccountChars and ns.AccountChars()
    local cur = Target()
    local items = { { text = (cur and "   " or "|cff50e050>|r ") .. "|cffffffffThis character|r", func = function() SetTarget(nil) end } }
    if not list then
        items[#items + 1] = { text = "|cff888888No data on your other characters - needs Baganator, EllesmereUI Bags or Naowh's Alt Item Counts|r",
            disabled = true, func = function() end }
    else
        items[#items + 1] = { text = "|cff777777----------------|r", disabled = true, func = function() end }
        for _, c in ipairs(list) do
            if not c.me then
                items[#items + 1] = { text = ((cur and cur.key == c.key) and "|cff50e050>|r " or "   ") .. c.colored,
                    tip = "Its own Raid Prep preset: " .. (R.PresetFor(c.first) or "?"),
                    func = function() SetTarget(c) end }
            end
        end
    end
    W.OpenMenu("Packing list for", items)
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local function RowTooltip(row)
    local l = row.l
    if not l then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetItemByID(l.id)
    GameTooltip:AddLine(" ")
    local c = l.cat.color
    GameTooltip:AddDoubleLine("Raid Prep", l.cat.name, 1, 0.82, 0, c[1], c[2], c[3])
    local t = Target()
    GameTooltip:AddDoubleLine(t and (t.label .. ": bags, mail, sent") or "In your bags", ("%d / %d"):format(l.have, l.n), 1, 1, 1, 1, 1, 1)
    if l.mats > 0 then
        GameTooltip:AddLine(("Your hand-in mats are good for %d more."):format(l.mats), 1, 0.82, 0, true)
    end
    if ns.AccountTooltip then
        ns.AccountTooltip(GameTooltip, l.id, true)
    end
    if l.short > 0 and l.each then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(("Missing %d"):format(l.short), ns.Money(l.each * l.short), 1, 0.4, 0.4, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: Shopping List  ·  Shift-click: link", 0.55, 0.55, 0.55)
    GameTooltip:Show()
end

-- Right-click on a row: put this item on Naowh's Shopping List.
function M.RowMenu(l)
    local acct = ns.AccountCount and ns.AccountCount(l.id)
    local elsewhere = acct and math.max(0, acct - l.have) or 0
    local items = {}
    local function Add(text, n, tip)
        items[#items + 1] = { text = text:format(n), tip = tip, func = function() R.ShopItem(l.id, n) end }
    end
    if l.short > 0 then
        Add("Missing: %d", l.short, "What is still missing for this list.")
        local buy = math.max(0, l.short - elsewhere)
        if elsewhere > 0 and buy > 0 and buy < l.short then
            Add("Missing, minus your account: %d", buy, "Leaves out what your other characters, banks or mail hold - fetch that.")
        end
    end
    Add("Planned amount: %d", l.n, "The full amount of this list, whatever you have.")
    W.OpenMenu(R.ColoredName(l.id), items)
end

local function NewRow(i)
    local row = CreateFrame("Button", nil, frame.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", frame.list, "RIGHT", 0, 0)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetPoint("TOPLEFT", 0, -2)
    row.bar:SetPoint("BOTTOMLEFT", 0, 2)
    row.bar:SetWidth(2)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.bags = W.Text(row, 11, 1)
    row.bags:SetPoint("RIGHT", -4, 0)
    row.bags:SetWidth(52)
    row.bags:SetJustifyH("RIGHT")
    row.acct = W.Text(row, 10, 1)
    row.acct:SetPoint("RIGHT", row.bags, "LEFT", -2, 0)
    row.acct:SetWidth(34)
    row.acct:SetJustifyH("RIGHT")
    row.name = W.Text(row, 11, 1)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.acct, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0.08)
        RowTooltip(self)
    end)
    row:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(self.r or 0, self.g or 0, self.b or 0, self.tint or 0)
        GameTooltip:Hide()
    end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" and self.l then
            GameTooltip:Hide()
            M.RowMenu(self.l)
            return
        end
        if IsShiftKeyDown() and self.l then
            local link = select(2, C_Item.GetItemInfo(self.l.id))
            if link then ChatEdit_InsertLink(link) end
        end
    end)
    rows[i] = row
    return row
end

local function PaintRow(row, l)
    row.l = l
    local cr, cg, cb = l.cat.color[1], l.cat.color[2], l.cat.color[3]
    row.r, row.g, row.b = cr, cg, cb
    local packed = l.have >= l.n
    row.tint = packed and 0.03 or 0.08
    row.bg:SetColorTexture(cr, cg, cb, row.tint)
    row.bar:SetColorTexture(cr, cg, cb, packed and 0.3 or 0.8)
    local _, _, _, _, icon = R.Info(l.id)
    row.icon:SetTexture(icon or 134400)
    row.icon:SetDesaturated(packed)
    row.icon:SetAlpha(packed and 0.6 or 1)
    row.name:SetText(R.ColoredName(l.id))
    row.name:SetAlpha(packed and 0.55 or 1)
    -- bags: green packed, yellow = hand-in mats cover it, red missing
    if packed then
        row.bags:SetText(("|cff50e050%d/%d|r"):format(l.have, l.n))
    elseif l.have + l.mats >= l.n then
        row.bags:SetText(("|cffffd200%d/%d|r"):format(l.have, l.n))
    else
        row.bags:SetText(("|cffff6060%d/%d|r"):format(l.have, l.n))
    end
    -- account: what your other characters, banks and mail hold on top
    local acct = ns.AccountCount and ns.AccountCount(l.id)
    local extra = acct and math.max(0, acct - l.have) or 0
    if extra > 0 then
        local enough = not packed and l.have + extra >= l.n
        row.acct:SetText((enough and "|cff66bbff+%d|r" or "|cff888888+%d|r"):format(extra))
    else
        row.acct:SetText("")
    end
    row:Show()
end

-------------------------------------------------------------------------------
-- Paint
-------------------------------------------------------------------------------
local function Paint()
    if not (frame and frame:IsShown()) then return end
    local target = Target()
    frame.title:SetText(TitleText(target))
    frame.forBtn.text:SetText(ForText(target))
    if hideCheck then hideCheck:Update() end
    local all = R.Lines(target)
    local t
    if target then
        -- totals for the twink: packed lines and what is still to buy
        t = { lines = #all, packed = 0, buy = 0 }
        for _, l in ipairs(all) do
            if l.short == 0 then t.packed = t.packed + 1
            elseif l.each and l.how ~= "free" then t.buy = t.buy + l.each * l.short end
        end
    else
        t = R.Totals()
    end
    local list = {}
    local hide = db().miniHidePacked
    for _, l in ipairs(all) do
        if not (hide and l.short == 0) then list[#list + 1] = l end
    end
    local shown = math.min(MAX_ROWS, #list)
    offset = math.max(0, math.min(offset, #list - shown))
    for i = 1, shown do PaintRow(rows[i] or NewRow(i), list[i + offset]) end
    for i = shown + 1, #rows do rows[i]:Hide(); rows[i].l = nil end

    if #all == 0 then
        frame.empty:SetText("Nothing planned in this preset - open Raid Prep ([ ]) and add items.")
    elseif #list == 0 then
        frame.empty:SetText("|cff50e050All packed.|r")
    else
        frame.empty:SetText("")
    end
    frame.empty:SetShown(#list == 0)
    local listH = shown > 0 and shown * ROW_H or 34
    frame.list:SetHeight(listH)
    frame.more:SetText(#list > shown and ("%d-%d of %d (mouse wheel)"):format(offset + 1, offset + shown, #list) or "")

    local packed = t.packed or 0
    local col = (t.lines > 0 and packed >= t.lines) and "|cff50e050" or "|cffffffff"
    frame.packed:SetText(("Packed %s%d/%d|r"):format(col, packed, t.lines or 0))
    frame.buy:SetText((t.buy or 0) > 0 and ("To buy " .. ns.Money(t.buy, false, ns.RED)) or "|cff50e050Nothing to buy|r")
    frame:SetHeight(TOP_H + listH + (#list > shown and 14 or 0) + FOOT_H + 8)
end
M.Paint = Paint

local queued = false
local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0.25, function() queued = false; Paint() end)
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
local function HeadButton(label, size, tipTitle, tipText, onClick)
    local b = CreateFrame("Button", nil, frame)
    b:SetSize(20, 20)
    b.text = W.Text(b, size, 0.6)
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1, 1, 1, 1)
        if tipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(tipTitle, 1, 1, 1)
            GameTooltip:AddLine(tipText, 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self) self.text:SetTextColor(1, 1, 1, 0.6); GameTooltip:Hide() end)
    b:SetScript("OnClick", onClick)
    return b
end

local function Build()
    frame = CreateFrame("Frame", "Destroza_RaidPrepMini", UIParent)
    -- a new frame starts shown: hide it, so Toggle's Show runs OnShow (that
    -- registers the bag events - without it the list never updated)
    frame:Hide()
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
    local p = db().mini
    if p and p.point then
        frame:SetPoint(p.point, UIParent, p.rel or p.point, p.x or 0, p.y or 0)
    else
        frame:SetPoint("RIGHT", UIParent, "RIGHT", -260, 40)
    end

    local close = HeadButton("x", 14, nil, nil, function() M.Toggle(false) end)
    close:SetPoint("TOPRIGHT", -4, -4)
    -- maximize: back to the big window on the Raid Prep tab, the mini view closes
    local max = HeadButton("[ ]", 12, "Maximize", "Opens Destroza Crafts on the Raid Prep tab and closes the mini view.",
        function()
            M.Toggle(false)
            local big = _G.Destroza_VendorCraftsFrame
            if not (big and big:IsShown() and ns.db.page == "raid") then ns.OpenPage("raid") end
        end)
    max:SetPoint("RIGHT", close, "LEFT", -2, 0)

    frame.title = W.Text(frame, 12, 1)
    frame.title:SetPoint("TOPLEFT", 10, -8)
    frame.title:SetPoint("RIGHT", max, "LEFT", -6, 0)
    frame.title:SetJustifyH("LEFT")
    frame.title:SetWordWrap(false)

    -- switch row: hide packed | Shopping List
    local shop = W.Button(frame, "Shopping List", 96, 20, function() R.Shop(Target()) end,
        "Puts what is still missing on Naowh's Shopping List. What your other characters, banks or mail hold is not "
        .. "bought again - fetch it. Blasted Lands buffs and Jujus: their hand-in mats go on the list.")
    frame.forBtn = W.Button(frame, "For: This character", 100, 20, ForMenu,
        "Whose packing list: this character, or a twink you mail consumables to. For a twink it counts its bags, "
        .. "its mailbox and what you mail it now, with the preset picked on that character.")
    frame.forBtn:SetPoint("TOPLEFT", 8, -30)
    frame.forBtn:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    shop:SetPoint("TOPRIGHT", -8, -56)
    hideCheck = W.Check(frame, "Hide packed", function() return db().miniHidePacked end,
        function(v) db().miniHidePacked = v and true or false; offset = 0; Paint() end,
        "Only show what is still missing in your bags.")
    hideCheck:SetPoint("TOPLEFT", 10, -56)
    hideCheck:SetPoint("RIGHT", shop, "LEFT", -40, 0)

    frame.list = CreateFrame("Frame", nil, frame)
    frame.list:SetPoint("TOPLEFT", 6, -TOP_H)
    frame.list:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
    frame.list:SetHeight(10)
    frame.list:EnableMouseWheel(true)
    frame.list:SetScript("OnMouseWheel", function(_, d) offset = offset - d; Paint() end)
    frame.empty = W.Text(frame.list, 11, 0.8)
    frame.empty:SetPoint("TOPLEFT", 6, -4)
    frame.empty:SetPoint("RIGHT", frame.list, "RIGHT", -6, 0)
    frame.empty:SetJustifyH("LEFT")
    frame.empty:SetWordWrap(true)
    frame.more = W.Text(frame, 10, 0.5)
    frame.more:SetPoint("TOPRIGHT", frame.list, "BOTTOMRIGHT", -4, -2)

    frame.packed = W.Text(frame, 11, 1)
    frame.packed:SetPoint("BOTTOMLEFT", 10, 9)
    frame.buy = W.Text(frame, 11, 1)
    frame.buy:SetPoint("BOTTOMRIGHT", -10, 9)
    frame.buy:SetJustifyH("RIGHT")

    -- events only while it shows
    frame:SetScript("OnEvent", Queue)
    frame:SetScript("OnShow", function(self)
        for _, e in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "MAIL_SEND_SUCCESS" }) do pcall(self.RegisterEvent, self, e) end
        Paint()
    end)
    frame:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
end

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
function M.Sync()
    if frame and frame:IsShown() then Queue() end
end

function M.Toggle(show)
    if not frame then Build() end
    if show == nil then show = not frame:IsShown() end
    db().miniShown = show and true or false
    frame:SetShown(show)
    if show then
        Paint()
        -- the mini view replaces the big window
        local big = _G.Destroza_VendorCraftsFrame
        if big and big:IsShown() then big:Hide() end
    end
end

function M.Init()
    if db().miniShown then
        -- give Naowh and the bag data a moment after login
        C_Timer.After(3, function() if db().miniShown then M.Toggle(true) end end)
    end
end

function DestrozaCrafts_RaidMini() M.Toggle() end
