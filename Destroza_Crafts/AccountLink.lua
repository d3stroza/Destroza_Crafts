-- Destroza Crafts - Account link: profession cooldowns across WoW accounts.
-- Addon data is saved per account and can't be read from another one. So two
-- linked accounts tell each other by addon whisper while both are online
-- about all their characters, on every server and ruleset. What is saved is the moment a cooldown ends, so
-- it keeps counting down here while the other account is offline.
--
-- Messages (fields split by ";"), only between linked accounts:
--   R;nonce;name         please link (the other side gets a popup)
--   A;nonce;key          accepted, key = the shared secret of this link
--   H;key                I just logged in: send me your data
--   P;key                I'm here too: send me yours
--   D;key;guid;first;full;class;faction;skills;cooldowns;shaker    one character
--   K;key;guid;part;ids  the cooldown recipes it knows
--   U;key                unlinked
local _, ns = ...
local W = ns.W

local PREFIX = "DestrozaCD"
local TAG = "|cffffd200Destroza Crafts:|r "
local BURST, MAX_QUEUE, MAX_CHARS = 8, 160, 100
local NOT_FOUND_WINDOW = 10
local REQUEST_WAIT = 120
local MAX_AHEAD = 10 * 86400
local PROFS = { 171, 197, 165 }
local GROUPS = { "transmute", "mooncloth", "salt" }

local L = {}
ns.Link = L

local function db() return ns.db.link end
local function tm() return ns.db.tm end

local function Secret(v) return issecretvalue and issecretvalue(v) and true or false end

local function Token(n)
    local t = {}
    for i = 1, n do t[i] = ("%x"):format(math.random(0, 15)) end
    return table.concat(t)
end

-- Text from outside: no colour codes, links or separators.
local function Clean(s, max)
    s = tostring(s or ""):gsub("[|;%c]", "")
    return s:sub(1, max or 48)
end

local function Key(name)
    return (Ambiguate and Ambiguate(name, "none") or name):lower()
end

-- Forever: UnitFullName gives first name and surname; a whisper needs both.
local function FullName(unit)
    local name, surname = UnitFullName(unit)
    if not name or Secret(name) or Secret(surname) then return end
    return surname and surname ~= "" and (name .. " " .. surname) or name
end

-------------------------------------------------------------------------------
-- Sending: a small queue within the game's limits (a burst, then one a second)
-------------------------------------------------------------------------------
local queue, tokens, refillAt, draining = {}, BURST, 0, false
local whispered = {}      -- [name] = when, to hide "no player named ..." for our own whispers

local function Locked()
    return C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() and true or false
end

local function Drain()
    draining = false
    local now = GetTime()
    tokens = math.min(BURST, tokens + (now - refillAt))
    refillAt = now
    while #queue > 0 and tokens >= 1 and not Locked() do
        local job = queue[1]
        whispered[Key(job.to)] = now
        local res = C_ChatInfo.SendAddonMessage(PREFIX, job.msg, "WHISPER", job.to)
        tokens = tokens - 1
        job.tries = (job.tries or 0) + 1
        local fine = res == nil or res == true or res == 0
        if fine or job.tries >= 4 then
            table.remove(queue, 1)
        else
            tokens = 0     -- throttled: wait
        end
    end
    if #queue > 0 then
        draining = true
        C_Timer.After(Locked() and 5 or 1.1, Drain)
    end
end

local function Send(to, ...)
    if not to or to == "" or #queue >= MAX_QUEUE then return end
    local msg = table.concat({ ... }, ";")
    if #msg > 250 then return end
    for _, job in ipairs(queue) do if job.to == to and job.msg == msg then return end end
    queue[#queue + 1] = { to = to, msg = msg }
    if not draining then
        draining = true
        C_Timer.After(0, Drain)
    end
end

local function DropFor(name)
    for i = #queue, 1, -1 do if Key(queue[i].to) == name then table.remove(queue, i) end end
end

-------------------------------------------------------------------------------
-- My characters on this server, as messages
-------------------------------------------------------------------------------
local function FullOf(guid, c)
    local nf = ns.Naowh()
    local acc = nf and nf.AccountSettings and nf.AccountSettings()
    local rec = acc and type(acc.marketCharacters) == "table" and acc.marketCharacters[guid]
    return c.full or (type(rec) == "table" and rec.full) or c.name
end

local function HasCooldownProf(c)
    for _, id in ipairs(PROFS) do if c.skills and c.skills[id] then return true end end
    return false
end

local function SendChar(to, key, guid, recipes)
    local c = ns.db.chars[guid]
    if not (c and c.name) then return end
    local skills, cds = {}, {}
    for i, id in ipairs(PROFS) do skills[i] = c.skills and c.skills[id] or "" end
    local t = tm().chars[guid]
    for i, g in ipairs(GROUPS) do
        local v = t and t.cd and t.cd[g]
        cds[i] = v and ("%d"):format(v) or ""
    end
    Send(to, "D", key, guid, Clean(c.name), Clean(FullOf(guid, c)), c.class or "", c.faction or "",
        table.concat(skills, ","), table.concat(cds, ","), t and t.shaker and "1" or "0")
    if not recipes then return end
    local ids, part, len = {}, 1, 0
    local function Flush()
        Send(to, "K", key, guid, part, table.concat(ids, ","))
        ids, len, part = {}, 0, part + 1
    end
    for _, spell in ipairs(ns.Transmutes.Spells()) do
        if c.known and c.known[spell] then
            ids[#ids + 1] = spell
            len = len + #tostring(spell) + 1
            if len > 150 then Flush() end
        end
    end
    if #ids > 0 or part == 1 then Flush() end
end

local function SendAll(to, key)
    for guid, c in pairs(ns.db.chars) do
        -- every character on every server: also those without a cooldown
        -- profession, so the other account knows whom to whisper at login
        SendChar(to, key, guid, HasCooldownProf(c))
    end
end

-------------------------------------------------------------------------------
-- Linked accounts
-------------------------------------------------------------------------------
local online = {}         -- [key] = the character of that account that is online now (session only)

-- Characters on servers with another ID can be whispered as well (seen in
-- game), so all of them are asked: known addresses first, then whole names. A
-- first name alone could be a stranger and is left out.
local function Hello()
    local faction = UnitFactionGroup("player")
    for pass = 1, 2 do
        for key, peer in pairs(db().peers) do
            for _, c in pairs(peer.chars) do
                if c.faction == faction then
                    if pass == 1 and c.addr then Send(c.addr, "H", key)
                    elseif pass == 2 and not c.addr and (c.full or ""):find(" ", 1, true) then Send(c.full, "H", key) end
                end
            end
        end
    end
end

-- This character's cooldowns changed: tell whoever is online.
function L.Changed()
    for key, to in pairs(online) do
        if db().peers[key] then SendChar(to, key, UnitGUID("player"), false) end
    end
    L.CheckAlerts()
end

-- The other accounts' characters, on all servers.
function L.Characters()
    local out = {}
    if not ns.db then return out end
    for _, peer in pairs(db().peers) do
        for guid, c in pairs(peer.chars) do
            if not ns.db.chars[guid] then
                out[#out + 1] = { guid = guid, name = c.name, class = c.class, skills = c.skills or {},
                    known = c.known or {}, tdata = c, linked = true }
            end
        end
    end
    return out
end

local function AddPeer(key, sender)
    db().peers[key] = { with = Clean(sender), chars = {} }
    online[key] = sender
    print(TAG .. "linked with " .. Clean(sender) .. ". Profession cooldowns are shared whenever both accounts are online.")
    SendAll(sender, key)
    ns.Transmutes.QueueRefresh()
end

local function RemovePeer(key)
    db().peers[key] = nil
    online[key] = nil
    L.CheckAlerts()
    ns.Transmutes.QueueRefresh()
end

local asked            -- my open request: { nonce, at, to }
function L.Request(full)
    asked = { nonce = Token(12), at = GetTime(), to = full }
    Send(full, "R", asked.nonce, Clean(FullName("player") or "?"))
    print(TAG .. "asked " .. full .. " to link. Accept the popup on the other account (it needs this addon version too).")
end

local popupAt = 0
local function AskMe(sender, nonce)
    if GetTime() - popupAt < 5 then return end
    popupAt = GetTime()
    if not StaticPopupDialogs.DESTROZA_CRAFTS_LINK then
        StaticPopupDialogs.DESTROZA_CRAFTS_LINK = {
            text = "Destroza Crafts\n\n%s wants to link accounts and share profession cooldowns (Transmutes, Mooncloth, Salt Shaker). "
                .. "Your characters are shown there.\n\nOnly accept your own account.",
            button1 = ACCEPT or "Accept", button2 = DECLINE or "Decline",
            OnAccept = function(_, data)
                local key = Token(16)
                Send(data.sender, "A", data.nonce, key)
                AddPeer(key, data.sender)
            end,
            timeout = 60, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
    end
    StaticPopup_Show("DESTROZA_CRAFTS_LINK", Clean(sender), nil, { sender = sender, nonce = nonce })
end

-------------------------------------------------------------------------------
-- Receiving
-------------------------------------------------------------------------------
local function Numbers(text, names, limit)
    local out, i = {}, 0
    for part in ((text or "") .. ","):gmatch("([^,]*),") do
        i = i + 1
        local n = tonumber(part)
        if names[i] and n and n >= 0 and n <= limit then out[names[i]] = n end
    end
    return out
end

local function OnMessage(msg, sender)
    local f = { strsplit(";", msg) }
    local kind, key = f[1], f[2]
    if kind == "R" then
        if key and #key == 12 then AskMe(sender, key) end
        return
    elseif kind == "A" then
        if asked and key == asked.nonce and GetTime() - asked.at < REQUEST_WAIT and f[3] and #f[3] == 16 then
            asked = nil
            AddPeer(f[3], sender)
        end
        return
    end
    local peer = key and db().peers[key]
    if not peer then return end
    if kind == "U" then
        print(TAG .. Clean(sender) .. " removed the account link.")
        RemovePeer(key)
        return
    end
    online[key] = sender
    if kind == "H" then
        Send(sender, "P", key)
        SendAll(sender, key)
    elseif kind == "P" then
        SendAll(sender, key)
    elseif kind == "D" then
        local guid = f[3]
        if not (guid and ns.ServerID(guid) and #f >= 10) then return end
        local c = peer.chars[guid]
        if not c then
            local n = 0
            for _ in pairs(peer.chars) do n = n + 1 end
            if n >= MAX_CHARS then return end
            c = {}
            peer.chars[guid] = c
        end
        c.name, c.full = Clean(f[4]), Clean(f[5])
        c.class = RAID_CLASS_COLORS and RAID_CLASS_COLORS[f[6]] and f[6] or nil
        c.faction = f[7] == "Alliance" and "Alliance" or "Horde"
        c.skills = Numbers(f[8], PROFS, 1000)
        c.cd = Numbers(f[9], GROUPS, GetServerTime() + MAX_AHEAD)
        c.shaker = f[10] == "1"
        -- the sender string always works as a whisper target: keep it for the character it came from
        if Key(sender) == Key(c.full) or Key(sender) == Key(c.name) then c.addr = sender end
        L.CheckAlerts()
        ns.Transmutes.QueueRefresh()
    elseif kind == "K" then
        local c = peer.chars[f[3] or ""]
        if not c then return end
        if f[4] == "1" or not c.known then c.known = {} end
        for id in (f[5] or ""):gmatch("%d+") do c.known[tonumber(id)] = true end
        ns.Transmutes.QueueRefresh()
    end
end

-- "No player named X is currently playing": only for our own whispers.
local notFound
local function SystemFilter(_, _, msg)
    if Secret(msg) or type(msg) ~= "string" then return false end
    if not notFound then
        local fmt = (ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing.")
            :gsub("%%%d?%$?s", "\1"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
        notFound = "^" .. fmt:gsub("\1", "(.+)") .. "$"
    end
    local name = msg:match(notFound)
    if not name then return false end
    name = Key(name)
    local at = whispered[name]
    if not at or GetTime() - at > NOT_FOUND_WINDOW then return false end
    DropFor(name)
    for key, who in pairs(online) do if Key(who) == name then online[key] = nil end end
    if asked and Key(asked.to) == name then
        print(TAG .. asked.to .. " is not online.")
        asked = nil
    end
    return true
end

-------------------------------------------------------------------------------
-- "Ready" icons: the cooldown's icon with the character's name below. They stay
-- until clicked away or used; hidden in combat.
-------------------------------------------------------------------------------
local ALERTS = {
    { group = "transmute", name = "Transmute", item = 9149 },   -- Philosopher's Stone
    { group = "mooncloth", name = "Mooncloth", item = 14342 },
}
local SIZE, GAP = 44, 34
local bar, icons, timer = nil, {}, nil
local list = {}
local TEST_SECONDS = 20
local testTimer           -- running while the test icons show

local function PlaceBar()
    bar:ClearAllPoints()
    local p = db().pos
    if p then bar:SetPoint(p.point, UIParent, p.rel, p.x, p.y)
    else bar:SetPoint("TOP", UIParent, "TOP", 0, -190) end
end

local function Dismiss(a)
    if a.test then return L.Test(false) end
    db().dismissed[a.id] = true
    L.CheckAlerts()
end

local function IconMenu(a)
    GameTooltip:Hide()
    if a.test then
        return W.OpenMenu("Test: " .. a.what, {
            { text = "End test", func = function() L.Test(false) end },
            { text = "Reset position", func = function() db().pos = nil; PlaceBar() end },
        })
    end
    W.OpenMenu(a.what .. ": " .. a.name, {
        { text = "Dismiss", func = function() Dismiss(a) end,
          tip = "Gone until the next time this cooldown is ready." },
        { text = "Never show " .. a.name, func = function() db().muted[a.guid] = a.name; L.CheckAlerts() end,
          tip = "Bring it back on the Transmutes tab: Other account > Linked accounts." },
        { text = "Reset position", func = function() db().pos = nil; PlaceBar() end },
    })
end

local function Icon(i)
    if icons[i] then return icons[i] end
    local b = CreateFrame("Button", nil, bar)
    b:SetSize(SIZE, SIZE)
    W.Skin(b, 0.6, 0.5, 0, 0, 0)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", 1, -1)
    b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.text = W.Text(b, 12, 1)
    b.text:SetPoint("TOP", b, "BOTTOM", 0, -4)
    b.text:SetWidth(SIZE + GAP - 4)
    b.text:SetWordWrap(false)
    b.text:SetJustifyH("CENTER")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() bar:StartMoving() end)
    b:SetScript("OnDragStop", function()
        bar:StopMovingOrSizing()
        local point, _, rel, x, y = bar:GetPoint()
        db().pos = { point = point, rel = rel, x = x, y = y }
    end)
    b:SetScript("OnClick", function(self, button)
        if W.JustClosed(button) then return end
        if button == "RightButton" then return IconMenu(self.a) end
        GameTooltip:Hide()
        Dismiss(self.a)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM", 0, -20)
        GameTooltip:AddLine(self.a.what .. " ready" .. (self.a.test and " (test)" or ""), 1, 1, 1)
        GameTooltip:AddLine(ns.ClassColored(self.a.name, self.a.class) .. (self.a.linked and "  |cff88ccffother account|r" or "")
            .. (self.a.away and "  |cffbbbbbbother server|r" or ""))
        GameTooltip:AddLine("Click: dismiss   Right-click: menu   Drag: move", 0.6, 0.8, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    icons[i] = b
    return b
end

local function PaintAlerts()
    if #list == 0 or InCombatLockdown() then
        if bar then bar:Hide() end
        return
    end
    if not bar then
        bar = CreateFrame("Frame", "DestrozaCraftsReadyBar", UIParent)
        bar:SetFrameStrata("MEDIUM")
        bar:SetClampedToScreen(true)
        bar:SetMovable(true)
        PlaceBar()
    end
    bar:SetSize(#list * (SIZE + GAP) - GAP, SIZE)
    for i, a in ipairs(list) do
        local b = Icon(i)
        b.a = a
        b:ClearAllPoints()
        b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (SIZE + GAP), 0)
        b.tex:SetTexture(C_Item.GetItemIconByID(a.item) or 134400)
        b.text:SetText(ns.ClassColored(a.name, a.class))
        b:Show()
    end
    for i = #list + 1, #icons do icons[i]:Hide() end
    bar:Show()
end

-- Collects what is ready and sets one timer for the next cooldown to end.
function L.CheckAlerts()
    if not ns.db then return end
    if timer then timer:Cancel(); timer = nil end
    wipe(list)
    local now, nextAt = GetServerTime(), nil
    local function Look(guid, name, class, cd, linked)
        for _, a in ipairs(ALERTS) do
            local at = cd and cd[a.group]
            if at then
                local id = guid .. ":" .. a.group
                if at > now then
                    db().dismissed[id] = nil
                    if not nextAt or at < nextAt then nextAt = at end
                elseif not db().dismissed[id] and not db().muted[guid] then
                    list[#list + 1] = { id = id, guid = guid, name = name or "?", class = class,
                        what = a.name, item = a.item, linked = linked,
                        away = ns.ServerID(guid) ~= ns.ServerID(UnitGUID("player")) }
                end
            end
        end
    end
    if tm().alertLinked then
        for _, ch in ipairs(L.Characters()) do Look(ch.guid, ch.name, ch.class, ch.tdata.cd, true) end
        if tm().alertMine then
            for guid, c in pairs(ns.db.chars) do
                local t = tm().chars[guid]
                if t then Look(guid, c.name, c.class, t.cd, false) end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.what < b.what
    end)
    if testTimer then
        for i, a in ipairs(ALERTS) do
            table.insert(list, i, { id = "test:" .. a.group, test = true, name = UnitName("player"),
                class = select(2, UnitClass("player")), what = a.name, item = a.item })
        end
    end
    if nextAt then timer = C_Timer.NewTimer(math.max(1, nextAt - now + 1), function() timer = nil; L.CheckAlerts(); ns.Transmutes.QueueRefresh() end) end
    PaintAlerts()
end

-- Example icons with this character's name: to see and place them. They go
-- away by themselves, on a click or with the button.
function L.Test(on)
    if testTimer then testTimer:Cancel(); testTimer = nil end
    if on then
        if InCombatLockdown() then print(TAG .. "the ready icons are hidden in combat - test again afterwards.") return end
        testTimer = C_Timer.NewTimer(TEST_SECONDS, function() L.Test(false) end)
    end
    L.CheckAlerts()
end
function L.Testing() return testTimer ~= nil end

-------------------------------------------------------------------------------
-- The menu on the Transmutes tab
-------------------------------------------------------------------------------
function L.Count()
    local n = 0
    for _ in pairs(db().peers) do n = n + 1 end
    return n
end

function L.OpenMenu()
    local items, seen = {}, {}
    local function Offer(unit)
        if not UnitExists(unit) or not UnitIsPlayer(unit) or UnitIsUnit(unit, "player") then return end
        local full = FullName(unit)
        if not full or seen[full] then return end
        seen[full] = true
        items[#items + 1] = { text = "Link with " .. full, func = function() L.Request(full) end,
            tip = "Your other account gets a popup to accept. Needed only once." }
    end
    Offer("target")
    for i = 1, 4 do Offer("party" .. i) end
    if #items == 0 then
        items[1] = { text = "|cff888888Target your other character (or group up)|r", disabled = true, func = function() end,
            tip = "Both accounts online and of the same faction. Then open this menu again." }
    end
    for key, peer in pairs(db().peers) do
        items[#items + 1] = { text = "Unlink " .. (peer.with or "?") .. (online[key] and "  |cff50e050online|r" or ""),
            func = function()
                if online[key] then Send(online[key], "U", key) end
                RemovePeer(key)
            end, tip = "Forgets this account's characters and stops sharing. Unlink on the other account too if it is offline now." }
    end
    for guid, name in pairs(db().muted) do
        items[#items + 1] = { text = "Show ready icons of " .. name .. " again",
            func = function() db().muted[guid] = nil; L.CheckAlerts() end }
    end
    W.OpenMenu("Linked accounts", items)
end

-------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, prefix, msg, channel, sender)
    if event == "CHAT_MSG_ADDON" then
        if Secret(prefix) or prefix ~= PREFIX then return end
        if Secret(msg) or Secret(channel) or Secret(sender) or channel ~= "WHISPER" then return end
        if type(msg) == "string" and type(sender) == "string" and sender ~= "" then OnMessage(msg, sender) end
    elseif event == "PLAYER_LOGIN" then
        if not (ns.db and C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        ev:RegisterEvent("CHAT_MSG_ADDON")
        ev:RegisterEvent("PLAYER_REGEN_DISABLED")
        ev:RegisterEvent("PLAYER_REGEN_ENABLED")
        local add = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
        if add then add("CHAT_MSG_SYSTEM", SystemFilter) end
        -- after the login scan of this character's cooldowns (Transmutes.lua, 6 s)
        C_Timer.After(9, function() Hello(); L.CheckAlerts() end)
    elseif ns.db then
        if event == "PLAYER_REGEN_DISABLED" then
            if bar then bar:Hide() end
        else
            PaintAlerts()
        end
    end
end)
