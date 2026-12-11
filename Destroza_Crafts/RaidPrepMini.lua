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

local WIDTH = 410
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
-- to. Account-wide (db().miniTarget = { key, first, label }): it stays on
-- every character you log onto - you gather for that twink from your bank
-- characters - until you close the mini view with x. On the twink itself the
-- mini view shows its own list.
-------------------------------------------------------------------------------
local function Target()
    local t = R.DB().miniTarget
    if type(t) ~= "table" or not t.key then return nil end
    local me = UnitName("player")
    if me and t.first and me:lower() == tostring(t.first):lower() then return nil end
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
-- mailbox and bank open or not - kept always, so the mini view knows it even
-- when it is opened later (switching to the Send Mail tab fires no event)
for _, e in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED" }) do mailEv:RegisterEvent(e) end
mailEv:SetScript("OnEvent", function(self, event)
    if event == "MAIL_SHOW" or event == "MAIL_CLOSED" then
        M.mailOpen = event == "MAIL_SHOW"
        if M.Sync then M.Sync() end
        return
    elseif event == "BANKFRAME_OPENED" or event == "BANKFRAME_CLOSED" then
        M.bankOpen = event == "BANKFRAME_OPENED"
        if M.Sync then M.Sync() end
        return
    end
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

-- this character as the account data knows it ("First Last", class colour);
-- without account data just the name in the class colour
local function MeChar()
    local list = ns.AccountChars and ns.AccountChars() or {}
    for _, c in ipairs(list) do
        if c.me then return c end
    end
    -- not flagged by the source: match the first name
    local me = (UnitName("player") or ""):lower()
    for _, c in ipairs(list) do
        if c.first and tostring(c.first):lower() == me then return c end
    end
end
local function MyName()
    local c = MeChar()
    if c then return c.colored end
    local name = UnitName("player") or "?"
    local col = RAID_CLASS_COLORS and RAID_CLASS_COLORS[select(2, UnitClass("player")) or ""]
    return col and ("|c" .. (col.colorStr or "ffffffff") .. name .. "|r") or name
end

local function ForText(target)
    return "For: " .. (target and (target.colored or target.label) or MyName()) .. "  |cff888888v|r"
end

local function SetTarget(c)
    R.DB().miniTarget = c and { key = c.key, first = c.first, label = c.label, colored = c.colored } or nil
    offset = 0
    M.Paint()
end

local function ForMenu()
    local list = ns.AccountChars and ns.AccountChars()
    local cur = Target()
    local items = { { text = (cur and "   " or "|cff50e050>|r ") .. MyName() .. " |cff888888(this character)|r", func = function() SetTarget(nil) end } }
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
    if (l.send or 0) > 0 then
        GameTooltip:AddLine(("You carry %d it still needs - mail them over."):format(l.send), 0.31, 0.88, 0.31, true)
    end
    if (l.bank or 0) > 0 then
        GameTooltip:AddLine((t and "%d more it needs are on your bank - Withdraw at the bank."
            or "%d more you need are on your bank - Withdraw at the bank."):format(l.bank), 1, 0.82, 0, true)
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
        Add("Add missing (%d) to Shopping List", l.short, "Puts what is still missing for this list on Naowh's Shopping List.")
        local buy = math.max(0, l.short - elsewhere)
        if elsewhere > 0 and buy > 0 and buy < l.short then
            Add("Add missing minus account (%d)", buy, "Leaves out what your other characters, banks or mail hold - fetch that instead.")
        end
    end
    Add("Add planned amount (%d)", l.n, "The full amount of this list, whatever you have already.")
    W.OpenMenu("Shopping List: " .. R.ColoredName(l.id), items)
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
    -- for a twink: how many you carry that it still needs (mail icon + number)
    row.send = W.Text(row, 10, 1)
    row.send:SetPoint("RIGHT", row.acct, "LEFT", -2, 0)
    row.send:SetWidth(62)
    row.send:SetJustifyH("RIGHT")
    row.name = W.Text(row, 11, 1)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.send, "LEFT", -4, 0)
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
    local parts = ""
    if (l.send or 0) > 0 then parts = ("|TInterface\\Minimap\\Tracking\\Mailbox:12:12|t|cff50e050%d|r"):format(l.send) end
    if (l.bank or 0) > 0 then parts = parts .. (" |TInterface\\Minimap\\Tracking\\Banker:12:12|t|cffffd200%d|r"):format(l.bank) end
    row.send:SetText(parts)
    row:Show()
end

-------------------------------------------------------------------------------
-- Pick up from: the characters you still have to log onto for what is
-- missing after your bags, your own bank (Withdraw) and, for a twink, what you
-- carry (Attach). Fewest logins: first the character that covers the most of
-- what is left, then the next one for the rest; a character that adds nothing
-- new is left out. The twink you pack for is never listed.
-------------------------------------------------------------------------------
local PICK_ROWS, PICK_H = 6, 16
local pickRows = {}

function M.PickUps(all, target)
    if not (ns.AccountPer and ns.AccountChars and ns.AccountChars()) then return {} end
    local me = MeChar()
    local skipMe, skipTarget = me and me.key, target and target.key
    local need, hold, names = {}, {}, {}
    for _, l in ipairs(all) do
        local rest = (l.short or 0) - (l.send or 0) - (l.bank or 0)
        if rest > 0 then
            for _, p in ipairs(ns.AccountPer(l.id) or {}) do
                if p.key ~= skipMe and p.key ~= skipTarget and p.n > 0 then
                    need[l.id] = rest
                    hold[p.key] = hold[p.key] or {}
                    hold[p.key][l.id] = p.n
                    names[p.key] = p.name
                end
            end
        end
    end
    local out = {}
    while true do
        local best, bestUnits, bestLines
        for key, h in pairs(hold) do
            local units, lines = 0, 0
            for id, n in pairs(h) do
                local take = math.min(need[id] or 0, n)
                if take > 0 then units, lines = units + take, lines + 1 end
            end
            if units > 0 and (not best or lines > bestLines or (lines == bestLines and units > bestUnits)) then
                best, bestUnits, bestLines = key, units, lines
            end
        end
        if not best then break end
        local e = { key = best, name = names[best], units = bestUnits, lines = bestLines, items = {} }
        for id, n in pairs(hold[best]) do
            local take = math.min(need[id] or 0, n)
            if take > 0 then
                e.items[#e.items + 1] = { id = id, n = take }
                need[id] = need[id] - take
            end
        end
        table.sort(e.items, function(a, b) return a.n > b.n end)
        hold[best] = nil
        out[#out + 1] = e
    end
    return out
end

local function PickTooltip(row)
    local e = row.e
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:AddLine(e.name or "?")
    GameTooltip:AddLine("Log on and take these from its bags, bank or mail:", 0.85, 0.85, 0.85, true)
    for _, it in ipairs(e.items) do
        local _, _, _, _, icon = R.Info(it.id)
        GameTooltip:AddDoubleLine(("|T%s:14:14:0:0:64:64:5:59:5:59|t %s"):format(icon or 134400, R.ColoredName(it.id)),
            "x" .. it.n, 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:Show()
end

local function PickRow(i)
    local row = CreateFrame("Button", nil, frame.pick)
    row:SetHeight(PICK_H)
    row:SetPoint("TOPLEFT", 0, -14 - (i - 1) * PICK_H)
    row:SetPoint("RIGHT", frame.pick, "RIGHT", 0, 0)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, 0)
    row.count = W.Text(row, 10, 0.6)
    row.count:SetPoint("RIGHT", -4, 0)
    row.count:SetJustifyH("RIGHT")
    row.name = W.Text(row, 11, 1)
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", function(self) self.bg:SetColorTexture(1, 1, 1, 0.08); PickTooltip(self) end)
    row:SetScript("OnLeave", function(self) self.bg:SetColorTexture(1, 1, 1, 0); GameTooltip:Hide() end)
    pickRows[i] = row
    return row
end

-- returns the height it takes (0 when there is nothing to pick up)
function M.PaintPicks(picks, gap)
    if not frame.pick then
        frame.pick = CreateFrame("Frame", nil, frame)
        frame.pick:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
        frame.pick.head = W.Text(frame.pick, 10, 0.55)
        frame.pick.head:SetPoint("TOPLEFT", 4, 0)
        frame.pick.head:SetText("Pick up from (log on in this order)")
        frame.pick.more = W.Text(frame.pick, 10, 0.5)
        frame.pick.more:SetJustifyH("LEFT")
    end
    local p = frame.pick
    if #picks == 0 then
        p:Hide()
        for _, r in ipairs(pickRows) do r:Hide(); r.e = nil end
        return 0
    end
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", frame.list, "BOTTOMLEFT", 0, -(gap + 8))
    p:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
    local shown = math.min(PICK_ROWS, #picks)
    for i = 1, shown do
        local row, e = pickRows[i] or PickRow(i), picks[i]
        row.e = e
        row.name:SetText(("|cff888888%d.|r %s"):format(i, e.name or "?"))
        row.count:SetText(e.lines == 1 and "1 item" or (e.lines .. " items"))
        row:Show()
    end
    for i = shown + 1, #pickRows do pickRows[i]:Hide(); pickRows[i].e = nil end
    local h = 14 + shown * PICK_H
    if #picks > shown then
        p.more:ClearAllPoints()
        p.more:SetPoint("TOPLEFT", 4, -h - 1)
        p.more:SetText(("+%d more characters"):format(#picks - shown))
        p.more:Show()
        h = h + 13
    else
        p.more:Hide()
    end
    p:SetHeight(h)
    p:Show()
    return h + 8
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
    local sendLines, sendItems = 0, 0
    -- what you could mail: stacks in your bags that are not soulbound
    local free = {}
    if target then
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            for s = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, s)
                if info and info.itemID and not info.isBound then
                    free[info.itemID] = (free[info.itemID] or 0) + (info.stackCount or 1)
                end
            end
        end
    end
    local bankLines = 0
    for _, l in ipairs(all) do
        l.send, l.bank = nil, nil
        if l.short > 0 then
            -- for a twink: what you carry goes by mail first
            local mine = target and free[l.id] or 0
            if mine > 0 then
                l.send = math.min(l.short, mine)
                sendLines, sendItems = sendLines + 1, sendItems + l.send
            end
            -- the rest: what your own bank holds (for you or for the twink)
            local rest = l.short - (l.send or 0)
            if rest > 0 then
                local onBank = M.MyBank(l.id)
                if onBank > 0 then l.bank = math.min(rest, onBank); bankLines = bankLines + 1 end
            end
        end
    end
    M.sendable = all
    local picks = M.PickUps(all, target)
    if frame.withdraw then
        frame.withdraw:SetShown(M.bankOpen and bankLines > 0 and true or false)
        frame.withdraw.text:SetText(("Withdraw (%d)"):format(bankLines))
    end
    if frame.attach then
        local open = target and M.mailOpen
        frame.attach:SetShown(open and sendLines > 0 and true or false)
        frame.attach.text:SetText(("Attach (%d)"):format(sendLines))
    end
    -- both at once (bank and mailbox open): Withdraw goes left of Attach
    if frame.withdraw and frame.attach then
        frame.withdraw:ClearAllPoints()
        frame.withdraw:SetPoint("RIGHT", frame.attach:IsShown() and frame.attach or frame.shop, "LEFT", -4, 0)
    end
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
    local pickH = M.PaintPicks(picks, #list > shown and 14 or 0)
    frame:SetHeight(TOP_H + listH + (#list > shown and 14 or 0) + pickH + FOOT_H + 8)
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

    -- x closes it and forgets the twink; next time it starts on this character
    local close = HeadButton("x", 14, nil, nil, function() R.DB().miniTarget = nil; M.Toggle(false) end)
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
        .. "its mailbox and what you mail it now, with the preset picked on that character. The pick stays on every character until you close this window with x.")
    frame.forBtn:SetPoint("TOPLEFT", 8, -30)
    frame.forBtn:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    shop:SetPoint("TOPRIGHT", -8, -56)
    frame.attach = W.Button(frame, "Attach", 74, 20, function() M.Attach() end,
        "Puts what this twink still needs from your bags into the mail you are writing (stacks are split to the "
        .. "right amount) and fills in its name. Sending is up to you.")
    frame.shop = shop
    frame.attach:SetPoint("RIGHT", shop, "LEFT", -4, 0)
    frame.attach:Hide()
    frame.withdraw = W.Button(frame, "Withdraw", 92, 20, function() M.Withdraw() end,
        "Takes what is still missing from your bank into your bags (stacks are split to the right amount). "
        .. "For a twink picked under For: mail it afterwards with Attach at the mailbox.")
    frame.withdraw:SetPoint("RIGHT", shop, "LEFT", -4, 0)
    frame.withdraw:Hide()
    hideCheck = W.Check(frame, "Hide packed", function() return db().miniHidePacked end,
        function(v) db().miniHidePacked = v and true or false; offset = 0; Paint() end,
        "Only show what is still missing in your bags.")
    hideCheck:SetPoint("TOPLEFT", 10, -56)
    hideCheck:SetWidth(124)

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
        if M.bankOpen == nil then
            M.bankOpen = (_G.BankFrame and _G.BankFrame:IsShown()) or (_G.EUI_BankFrame and _G.EUI_BankFrame:IsShown()) or false
        end
        if M.mailOpen == nil then M.mailOpen = (_G.MailFrame and _G.MailFrame:IsShown()) or false end
        for _, e in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "MAIL_SEND_SUCCESS", "MAIL_SHOW", "MAIL_CLOSED",
            "MAIL_SEND_INFO_UPDATE", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED" }) do pcall(self.RegisterEvent, self, e) end
        Paint()
    end)
    frame:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
end

-------------------------------------------------------------------------------
-- Attach: the missing amounts into the open Send Mail, one step at a time
-- (pick up or split a stack, drop it into a free attachment slot).
-------------------------------------------------------------------------------
local attaching
-- an empty slot in a normal bag (not a herb, ore or soul bag)
local function FreeBagSlot()
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        if free and free > 0 and (family or 0) == 0 then
            for s = 1, C_Container.GetContainerNumSlots(bag) do
                if not C_Container.GetContainerItemInfo(bag, s) then return bag, s end
            end
        end
    end
end
local function FreeSlot()
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        if not GetSendMailItemLink(i) then return i end
    end
end
local function Attached(id)
    local n = 0
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local link = GetSendMailItemLink(i)
        if link and tonumber(link:match("item:(%d+)")) == id then
            local _, _, _, count = GetSendMailItem(i)
            n = n + (count or 1)
        end
    end
    return n
end

function M.Attach()
    if attaching or InCombatLockdown() then return end
    local target = Target()
    if not (target and M.mailOpen) then
        print("|cffffd200Destroza Raid Prep:|r open a mailbox first.")
        return
    end
    -- on the Inbox tab: switch to Send Mail, then start
    if SendMailFrame and not SendMailFrame:IsVisible() and MailFrameTab_OnClick then
        pcall(MailFrameTab_OnClick, nil, 2)
        return C_Timer.After(0.15, function() if SendMailFrame:IsVisible() then M.Attach() end end)
    end
    -- the mail is for this twink: its whole name (first name and surname) into To
    if SendMailNameEditBox then
        SendMailNameEditBox:SetText(target.label or target.first or "")
        SendMailNameEditBox:SetCursorPosition(0)
    end
    local queue = {}
    for _, l in ipairs(M.sendable or {}) do
        if (l.send or 0) > 0 then queue[#queue + 1] = { id = l.id, n = l.send } end
    end
    attaching = true
    local function Step()
        if not M.mailOpen or CursorHasItem() then attaching = false; return end
        local job = queue[1]
        if not job then attaching = false; M.Sync(); return end
        local want = job.n - Attached(job.id)
        if want <= 0 then table.remove(queue, 1); return C_Timer.After(0, Step) end
        local slot = FreeSlot()
        if not slot then
            attaching = false
            print("|cffffd200Destroza Raid Prep:|r all attachment slots are used - send this mail, then press Attach again.")
            return
        end
        -- a stack of exactly what is needed (or less) goes in whole; a bigger
        -- one is first split into a free bag slot - the mail takes a split
        -- stack straight from the cursor as the whole stack
        -- pick: a stack of exactly the amount, else the biggest one that fits,
        -- else split a bigger one
        local locked, big, fit, fitN = false, nil, nil, 0
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            for s = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, s)
                if info and info.itemID == job.id and info.isLocked then locked = true end
                if info and info.itemID == job.id and not info.isLocked and not info.isBound then
                    local count = info.stackCount or 1
                    if count == want then fit, fitN = { bag = bag, slot = s }, math.huge
                    elseif count < want and count > fitN then fit, fitN = { bag = bag, slot = s }, count
                    elseif count > want then big = big or { bag = bag, slot = s } end
                end
            end
        end
        -- a stack bigger than needed is split first, unless one fits exactly
        if fit and (fitN == math.huge or not big) then
            C_Container.PickupContainerItem(fit.bag, fit.slot)
            ClickSendMailItemButton(slot)
            if CursorHasItem() then
                -- the mail took it not (bound or not mailable): put it back, next item
                ClearCursor()
                table.remove(queue, 1)
            end
            return C_Timer.After(0.2, Step)
        end
        if big and not locked then
            local eb, es = FreeBagSlot()
            if not eb then
                attaching = false
                print("|cffffd200Destroza Raid Prep:|r no free bag slot to split the stack - make one free and press Attach again.")
                return
            end
            C_Container.SplitContainerItem(big.bag, big.slot, want)
            C_Container.PickupContainerItem(eb, es)
            return C_Timer.After(0.35, Step)
        end
        -- only locked stacks (a split still settling): try again shortly, a few times
        job.tries = (job.tries or 0) + 1
        if locked and job.tries < 15 then return C_Timer.After(0.2, Step) end
        table.remove(queue, 1)
        C_Timer.After(0.1, Step)
    end
    Step()
end

-------------------------------------------------------------------------------
-- Your bank: how many you hold there, and Withdraw (bank -> bags).
-------------------------------------------------------------------------------
local function BankBags()
    local list = {}
    local B = Enum and Enum.BagIndex
    if B and B.CharacterBankTab_1 then
        for i = B.CharacterBankTab_1, (B.CharacterBankTab_9 or B.CharacterBankTab_1 + 8) do list[#list + 1] = i end
    else
        list[1] = BANK_CONTAINER or -1
        local first = (NUM_BAG_SLOTS or 4) + 1
        for i = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do list[#list + 1] = i end
    end
    return list
end

-- Not soulbound, from the live bank while it is open; otherwise from the
-- account data (Syndicator / EllesmereUI / Naowh - as last seen).
function M.MyBank(id)
    if M.bankOpen then
        local n = 0
        for _, bag in ipairs(BankBags()) do
            for s = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local info = C_Container.GetContainerItemInfo(bag, s)
                if info and info.itemID == id and not info.isBound then n = n + (info.stackCount or 1) end
            end
        end
        return n
    end
    M.meKey = M.meKey or (function()
        for _, c in ipairs(ns.AccountChars and ns.AccountChars() or {}) do if c.me then return c.key end end
    end)()
    if not M.meKey then return 0 end
    for _, p in ipairs(ns.AccountPer and ns.AccountPer(id) or {}) do
        if p.key == M.meKey then return p.bank end
    end
    return 0
end

local function EmptyBagSlot()
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        if free and free > 0 and (family or 0) == 0 then
            for s = 1, C_Container.GetContainerNumSlots(bag) do
                if not C_Container.GetContainerItemInfo(bag, s) then return bag, s end
            end
        end
    end
end

local withdrawing
function M.Withdraw()
    if withdrawing or InCombatLockdown() or not M.bankOpen then return end
    local queue = {}
    for _, l in ipairs(M.sendable or {}) do
        if (l.bank or 0) > 0 then queue[#queue + 1] = { id = l.id, n = l.bank } end
    end
    withdrawing = true
    local function Step()
        if not M.bankOpen or CursorHasItem() then withdrawing = false; return end
        local job = queue[1]
        if not job then withdrawing = false; M.Sync(); return end
        if job.n <= 0 then table.remove(queue, 1); return C_Timer.After(0, Step) end
        local locked = false
        for _, bag in ipairs(BankBags()) do
            for s = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local info = C_Container.GetContainerItemInfo(bag, s)
                if info and info.itemID == job.id and info.isLocked then locked = true end
                if info and info.itemID == job.id and not info.isLocked and not info.isBound then
                    local count = info.stackCount or 1
                    if count <= job.n then
                        C_Container.UseContainerItem(bag, s)   -- whole stack into your bags
                        job.n = job.n - count
                    else
                        local db_, ds = EmptyBagSlot()
                        if not db_ then
                            withdrawing = false
                            print("|cffffd200Destroza Raid Prep:|r your bags are full.")
                            return
                        end
                        C_Container.SplitContainerItem(bag, s, job.n)
                        C_Container.PickupContainerItem(db_, ds)
                        job.n = 0
                    end
                    return C_Timer.After(0.25, Step)
                end
            end
        end
        job.tries = (job.tries or 0) + 1
        if locked and job.tries < 15 then return C_Timer.After(0.2, Step) end
        table.remove(queue, 1)
        C_Timer.After(0.1, Step)
    end
    Step()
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
