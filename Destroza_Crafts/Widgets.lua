-- Destroza Crafts - Widgets in the EllesmereUI look:
-- dark warm panel, 1px faint white borders, accent colour from EllesmereUI,
-- EllesmereUI's font, flat checkboxes and sliders.
local _, ns = ...

local W = {}
ns.W = W

local WHITE8 = "Interface\\Buttons\\WHITE8X8"

-- Colours (EllesmereUI's values; its live ones are used when it is loaded)
W.BG = { 0.069, 0.058, 0.047 }
W.BORDER_A = 0.08
W.DIM_A = 0.53
W.SECTION_A = 0.41

function W.Accent()
    local g = _G.EllesmereUI and _G.EllesmereUI.ELLESMERE_GREEN
    if g and g.r then return g.r, g.g, g.b end
    return 12 / 255, 210 / 255, 157 / 255
end

function W.FontPath()
    local eui = _G.EllesmereUI
    if eui and eui.GetFontPath then
        local ok, path = pcall(eui.GetFontPath)
        if ok and path then return path end
    end
    return STANDARD_TEXT_FONT
end

function W.SetFont(fs, size)
    if not fs:SetFont(W.FontPath(), size, "") then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.6)
end

function W.Text(parent, size, alpha, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    W.SetFont(fs, size or 12)
    fs:SetTextColor(1, 1, 1, alpha or 1)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- Background fill plus a 1px border. Returns the border textures.
function W.Skin(frame, bgA, borderA, r, g, b)
    if bgA and bgA > 0 then
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(r or W.BG[1], g or W.BG[2], b or W.BG[3], bgA)
        frame._bg = bg
    end
    local edges = {}
    local function Edge(p1, p2, horiz)
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetColorTexture(1, 1, 1, borderA or W.BORDER_A)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if horiz then t:SetHeight(1) else t:SetWidth(1) end
        edges[#edges + 1] = t
    end
    Edge("TOPLEFT", "TOPRIGHT", true)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    Edge("TOPLEFT", "BOTTOMLEFT", false)
    Edge("TOPRIGHT", "BOTTOMRIGHT", false)
    frame._edges = edges
    return edges
end

function W.SetBorder(frame, r, g, b, a)
    for _, t in ipairs(frame._edges or {}) do t:SetColorTexture(r, g, b, a) end
end

function W.Section(parent, text)
    local fs = W.Text(parent, 10, W.SECTION_A)
    fs:SetText(text:upper())
    return fs
end

-- Hover tooltip. `holder` (optional) is the widget whose inactive reason is shown.
local function Tip(owner, title, text, holder)
    holder = holder or owner
    owner:HookScript("OnEnter", function(self)
        local reason = holder.inactive and holder.inactiveReason
        if not text and not reason then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 1, 1)
        if text then GameTooltip:AddLine(text, 0.85, 0.85, 0.85, true) end
        if reason then GameTooltip:AddLine(reason, 1, 0.6, 0.2, true) end
        GameTooltip:Show()
    end)
    owner:HookScript("OnLeave", GameTooltip_Hide)
end
W.Tip = Tip

-------------------------------------------------------------------------------
-- Inactive options: w:SetActiveWhen(fn, reason). While fn() is false the
-- option is greyed out, ignores clicks and its tooltip says why.
-- w:Update() re-checks it; W.UpdateAll(list) repaints a whole page.
-------------------------------------------------------------------------------
W.INACTIVE_A = 0.35
local function ApplyActive(w)
    local on = true
    if w.activeFn then on = w.activeFn() and true or false end
    w.inactive = not on
    w:SetAlpha(on and 1 or W.INACTIVE_A)
    if w.OnActiveChanged then w:OnActiveChanged(on) end
end
W.ApplyActive = ApplyActive
local function SetActiveWhen(w, fn, reason)
    w.activeFn, w.inactiveReason = fn, reason
    ApplyActive(w)
    return w
end
function W.UpdateAll(list)
    for _, w in ipairs(list) do if w.Update then w:Update() end end
end

-- W.Debounce(delay, fn) -> call(): fn runs once, `delay` seconds after the
-- last call (for the mouse wheel on sliders).
function W.Debounce(delay, fn)
    local token = 0
    return function()
        token = token + 1
        local mine = token
        C_Timer.After(delay, function() if mine == token then fn() end end)
    end
end

-- Popups that open at the mouse and close on a click anywhere else.
function W.AtCursor(frame)
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 6, y / scale + 6)
end

-- A left-click anywhere else closes the popup - and only closes it: the
-- row or button under that click ignores it (W.JustClosed).
local closedAt = 0
function W.JustClosed(button)
    return button ~= "RightButton" and GetTime() - closedAt < 0.4
end

function W.CloseOnOutsideClick(frame)
    local watcher = CreateFrame("Frame", nil, frame)
    watcher:SetScript("OnEvent", function(_, _, button)
        if frame:IsShown() and not frame:IsMouseOver() then
            if button ~= "RightButton" then closedAt = GetTime() end
            frame:Hide()
        end
    end)
    frame:HookScript("OnShow", function() pcall(watcher.RegisterEvent, watcher, "GLOBAL_MOUSE_DOWN") end)
    frame:HookScript("OnHide", function() watcher:UnregisterAllEvents() end)
end

-------------------------------------------------------------------------------
-- Button: flat, accent border on hover
-------------------------------------------------------------------------------
function W.Button(parent, text, w, h, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 22)
    W.Skin(b, 0.6, 0.15, 0.03, 0.025, 0.02)
    b.text = W.Text(b, 11, 0.9)
    b.text:SetPoint("CENTER")
    b.text:SetJustifyH("CENTER")
    b.text:SetText(text)
    b:SetScript("OnEnter", function(self)
        local r, g, bl = W.Accent()
        W.SetBorder(self, r, g, bl, 0.9)
        self.text:SetTextColor(1, 1, 1, 1)
    end)
    b:SetScript("OnLeave", function(self)
        W.SetBorder(self, 1, 1, 1, 0.15)
        self.text:SetTextColor(1, 1, 1, 0.9)
    end)
    b:SetScript("OnClick", onClick)
    Tip(b, text, tip)
    return b
end

-------------------------------------------------------------------------------
-- Main action button: the same flat button, filled with the accent colour,
-- accent border and brighter text, so the one thing to click stands out.
-- Hover makes the fill stronger.
-------------------------------------------------------------------------------
function W.PrimaryButton(parent, text, w, h, onClick, tip)
    local b = W.Button(parent, text, w, h, onClick, tip)
    W.SetFont(b.text, 13)
    b.fill = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.fill:SetAllPoints()
    local function Paint(self, hot)
        local r, g, bl = W.Accent()
        self.fill:SetColorTexture(r, g, bl, hot and 0.42 or 0.26)
        W.SetBorder(self, r, g, bl, hot and 1 or 0.85)
        self.text:SetTextColor(1, 1, 1, 1)
    end
    -- SetScript drops W.Button's handlers and tooltip hooks: both again here
    b:SetScript("OnEnter", function(self)
        Paint(self, true)
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(text, 1, 1, 1)
            GameTooltip:AddLine(tip, 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self) Paint(self, false); GameTooltip:Hide() end)
    b:HookScript("OnDisable", function(self) self:SetAlpha(0.4) end)
    b:HookScript("OnEnable", function(self) self:SetAlpha(1) end)
    Paint(b, false)
    return b
end

-------------------------------------------------------------------------------
-- Square on/off button with an icon. On: icon in full colour, accent border
-- and a light accent tint. Off: icon greyed out and dim.
-- W.IconToggle(parent, size, icon, get, set, title, tip) -> b with b:Update().
-------------------------------------------------------------------------------
function W.IconToggle(parent, size, icon, get, set, title, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    W.Skin(b, 0.6, 0.15, 0.03, 0.025, 0.02)
    b.tint = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.tint:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 3, -3)
    b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    b.icon:SetTexture(icon)
    function b:Update()
        local on = get() and true or false
        local r, g, bl = W.Accent()
        self.icon:SetDesaturated(not on)
        self.icon:SetAlpha(on and 1 or 0.35)
        self.tint:SetColorTexture(r, g, bl, on and 0.14 or 0)
        if self:IsMouseOver() then
            W.SetBorder(self, r, g, bl, 0.9)
        elseif on then
            W.SetBorder(self, r, g, bl, 0.6)
        else
            W.SetBorder(self, 1, 1, 1, 0.15)
        end
    end
    b:SetScript("OnClick", function(self)
        set(not get())
        self:Update()
    end)
    b:SetScript("OnEnter", function(self)
        local r, g, bl = W.Accent()
        W.SetBorder(self, r, g, bl, 0.9)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddDoubleLine(title, get() and "|cff50e050ON|r" or "|cff999999OFF|r", 1, 1, 1)
        if tip then GameTooltip:AddLine(tip, 0.85, 0.85, 0.85, true) end
        GameTooltip:AddLine("Click: on / off", 0.6, 0.8, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) GameTooltip:Hide(); self:Update() end)
    b:Update()
    return b
end

-- The three "sell the results" toggles side by side (Vendor, Disenchant,
-- Auction House). store() returns the table holding sellVendor / sellDE /
-- sellAH; changed() runs after a click. Returns a frame with :Update().
local SELL_ICONS = "Interface\\AddOns\\" .. (...) .. "\\media\\"
function W.SellToggles(parent, size, store, changed, tips)
    local f = CreateFrame("Frame", nil, parent)
    local gap = 4
    f:SetSize(size * 3 + gap * 2, size)
    f.buttons = {}
    local list = {
        { "sellVendor", "Vendor", "Sell results to a vendor" },
        { "sellDE", "Disenchant", "Disenchant results" },
        { "sellAH", "Auction", "Sell results on the AH" },
    }
    for i, t in ipairs(list) do
        local key = t[1]
        local b = W.IconToggle(f, size, SELL_ICONS .. t[2],
            function() return store()[key] end,
            function(v) store()[key] = v; if changed then changed(key, v) end end,
            t[3], tips and tips[key])
        b:SetPoint("LEFT", f, "LEFT", (i - 1) * (size + gap), 0)
        f.buttons[i] = b
    end
    function f:Update() for _, b in ipairs(self.buttons) do b:Update() end end
    return f
end

-------------------------------------------------------------------------------
-- Switch in the EllesmereUI style: label on the left, a pill on the right.
-- On: accent-coloured track, knob right. Off: dark grey track, dim knob left.
-- Same look and colours as EllesmereUI's toggles (track #444 at 65% off,
-- accent at 75% on, knob white 50% / 100%, 75 ms slide); our own textures,
-- so it looks the same without EllesmereUI. Keeps the W.Check API:
-- W.Check(parent, label, get, set, tip) -> row with row:Update().
-------------------------------------------------------------------------------
local MEDIA = "Interface\\AddOns\\" .. (...) .. "\\media\\"
W.CHECK_ROW = 24                 -- spacing of switch rows in the sidebars
local TG = {
    W = 40, H = 20, PAD = 2,
    OFF = { 0.267, 0.267, 0.267, 0.65 },   -- track off
    ON_A = 0.75,                           -- track on (colour = accent)
    KNOB_OFF_A = 0.5, KNOB_ON_A = 1,
    ANIM = 0.075,
}
local function lerp(a, b, t) return a + (b - a) * t end

function W.Check(parent, label, get, set, tip, icon)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(20)
    row.SetActiveWhen = SetActiveWhen

    local sw = CreateFrame("Frame", nil, row)
    sw:SetSize(TG.W, TG.H)
    sw:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    local track = sw:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetTexture(MEDIA .. "toggle-pill")
    local knobD = TG.H - 2 * TG.PAD
    local knob = sw:CreateTexture(nil, "ARTWORK")
    knob:SetSize(knobD, knobD)
    knob:SetTexture(MEDIA .. "toggle-knob")
    local travel = TG.W - 2 * TG.PAD - knobD
    row.switch = sw

    local text = W.Text(row, 11, 0.9)
    if icon then
        local tex = row:CreateTexture(nil, "ARTWORK")
        tex:SetSize(16, 16)
        tex:SetPoint("LEFT", row, "LEFT", 0, 0)
        tex:SetTexture(icon)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icon = tex
        text:SetPoint("LEFT", tex, "RIGHT", 6, 0)
    else
        text:SetPoint("LEFT", row, "LEFT", 0, 0)
    end
    text:SetPoint("RIGHT", sw, "LEFT", -6, 0)
    text:SetText(label)
    row.label = text

    local p = get() and 1 or 0          -- 0 = off, 1 = on (animated in between)
    local target = p
    local function Paint(t)
        local r, g, b = W.Accent()
        knob:ClearAllPoints()
        knob:SetPoint("LEFT", sw, "LEFT", TG.PAD + math.floor(travel * t + 0.5), 0)
        track:SetVertexColor(lerp(TG.OFF[1], r, t), lerp(TG.OFF[2], g, t), lerp(TG.OFF[3], b, t),
            lerp(TG.OFF[4], TG.ON_A, t))
        knob:SetVertexColor(1, 1, 1, lerp(TG.KNOB_OFF_A, TG.KNOB_ON_A, t))
    end
    local function Animate(self, elapsed)
        local dir = target == 1 and 1 or -1
        p = p + dir * elapsed / TG.ANIM
        if (dir == 1 and p >= 1) or (dir == -1 and p <= 0) then
            p = target
            self:SetScript("OnUpdate", nil)
        end
        Paint(p)
    end

    -- Update(): show the stored value; slides when visible, snaps otherwise.
    function row:Update()
        ApplyActive(self)
        target = get() and 1 or 0
        if target == p then
            sw:SetScript("OnUpdate", nil)
            Paint(p)
        elseif sw:IsVisible() then
            sw:SetScript("OnUpdate", Animate)
        else
            p = target
            sw:SetScript("OnUpdate", nil)
            Paint(p)
        end
    end
    row:SetScript("OnClick", function(self)
        if self.inactive then return end
        set(not get())
        self:Update()
    end)
    row:SetScript("OnEnter", function(self) if not self.inactive then text:SetTextColor(1, 1, 1, 1) end end)
    row:SetScript("OnLeave", function() text:SetTextColor(1, 1, 1, 0.9) end)
    Tip(row, label, tip)
    Paint(p)
    return row
end

-------------------------------------------------------------------------------
-- Lock switch: the standard switch with a lock symbol on its left.
-- Closed lock while on, open (dimmed) while off. Uses EllesmereUI's lock
-- (Damage Meter media) when that is installed, else Blizzard's.
-------------------------------------------------------------------------------
local EUI_LOCK = "Interface\\AddOns\\EllesmereUIDamageMeters\\Media\\"
local euiLock
local function HasEUILock()
    if euiLock == nil then
        local get = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
        local ok, name = false, nil
        if get then ok, name = pcall(get, "EllesmereUIDamageMeters") end
        euiLock = ok and type(name) == "string" or false
    end
    return euiLock
end
function W.LockIcon(locked)
    if HasEUILock() then return EUI_LOCK .. (locked and "dm_locked.png" or "dm_unlocked.png") end
    return locked and "Interface\\Buttons\\LockButton-Locked-Up" or "Interface\\Buttons\\LockButton-Unlocked-Up"
end
function W.LockCheck(parent, label, get, set, tip)
    local row = W.Check(parent, label, get, set, tip, W.LockIcon(false))
    row.icon:SetTexCoord(0, 1, 0, 1)
    row.icon:SetSize(14, 14)
    local function PaintIcon()
        local on = get() and true or false
        row.icon:SetTexture(W.LockIcon(on))
        row.icon:SetVertexColor(1, 1, 1, on and 1 or 0.6)
    end
    local update = row.Update
    function row:Update() update(self); PaintIcon() end
    PaintIcon()
    return row
end

-------------------------------------------------------------------------------
-- Segmented control: one of several choices, side by side. The active one in
-- the accent colour. items = { { text, get = fn -> bool, set = fn, tip }, ... }
-- Width comes from the anchors (or SetWidth); seg:Update() repaints.
-------------------------------------------------------------------------------
function W.Segment(parent, items, h)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetHeight(h or 22)
    W.Skin(seg, 0.6, 0.15, 0.03, 0.025, 0.02)
    seg.buttons = {}
    for i, it in ipairs(items) do
        local b = CreateFrame("Button", nil, seg)
        b.fill = b:CreateTexture(nil, "BACKGROUND", nil, 2)
        b.fill:SetPoint("TOPLEFT", 1, -1)
        b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        b.text = W.Text(b, 11, 0.53)
        b.text:SetPoint("LEFT", 4, 0)
        b.text:SetPoint("RIGHT", -4, 0)
        b.text:SetJustifyH("CENTER")
        b.text:SetText(it.text)
        if i > 1 then
            b.div = b:CreateTexture(nil, "BORDER")
            b.div:SetColorTexture(1, 1, 1, 0.12)
            b.div:SetWidth(1)
            b.div:SetPoint("TOPLEFT", 0, -1)
            b.div:SetPoint("BOTTOMLEFT", 0, 1)
        end
        b:SetScript("OnClick", function()
            it.set()
            seg:Update()
        end)
        b:SetScript("OnEnter", function(self)
            self.hover = true
            seg:Update()
            if it.tip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(it.text, 1, 1, 1)
                GameTooltip:AddLine(it.tip, 0.85, 0.85, 0.85, true)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function(self)
            self.hover = nil
            seg:Update()
            GameTooltip:Hide()
        end)
        seg.buttons[i] = b
    end
    local function Layout()
        local w, hh = seg:GetWidth(), seg:GetHeight()
        local n = #seg.buttons
        if w <= 0 or n == 0 then return end
        for i, b in ipairs(seg.buttons) do
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", seg, "TOPLEFT", (i - 1) * w / n, 0)
            b:SetSize(w / n, hh)
        end
    end
    seg:SetScript("OnSizeChanged", Layout)
    function seg:Update()
        local r, g, bl = W.Accent()
        for i, b in ipairs(self.buttons) do
            local on = items[i].get() and true or false
            b.fill:SetColorTexture(r, g, bl, on and 0.6 or (b.hover and 0.08 or 0))
            b.text:SetTextColor(1, 1, 1, (on or b.hover) and 1 or 0.53)
        end
    end
    Layout()
    seg:Update()
    return seg
end

-------------------------------------------------------------------------------
-- Slider: label + value on top, flat track with accent fill below
-------------------------------------------------------------------------------
-- How a slider's number is typed in (default: the stored value as a plain number).
-- Ranks: type the rank, stored as rank x per.
function W.EditRank(per)
    return {
        toText = function(v) return tostring(math.floor(v / per + 0.5)) end,
        parse = function(t) local n = tonumber(t); return n and n * per end,
        hint = "Type the rank.",
    }
end

-- Money: "1g 20s", "50s", "75c" or a plain number (silver).
W.EditMoney = {
    toText = function(v)
        local g, si, c = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
        local parts = {}
        if g > 0 then parts[#parts + 1] = g .. "g" end
        if si > 0 then parts[#parts + 1] = si .. "s" end
        if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
        return table.concat(parts, " ")
    end,
    parse = function(t)
        t = t:lower():gsub(",", ".")
        local plain = tonumber(t)
        if plain then return math.floor(plain * 100 + 0.5) end
        local total, found = 0, false
        for n, unit in t:gmatch("([%d%.]+)%s*([gsc])") do
            local x = tonumber(n)
            if x then
                found = true
                total = total + x * (unit == "g" and 10000 or unit == "s" and 100 or 1)
            end
        end
        return found and math.floor(total + 0.5) or nil
    end,
    hint = "Type e.g. 1g 50s, 75s or 20c (a plain number counts as silver).",
}

function W.Slider(parent, label, minV, maxV, step, get, set, fmt, tip, icon, edit)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(32)
    holder.SetActiveWhen = SetActiveWhen
    local name = W.Text(holder, 11, 0.9)
    if icon then
        local tex = holder:CreateTexture(nil, "ARTWORK")
        tex:SetSize(14, 14)
        tex:SetPoint("TOPLEFT", 0, 1)
        tex:SetTexture(icon)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        name:SetPoint("TOPLEFT", tex, "TOPRIGHT", 5, -1)
    else
        name:SetPoint("TOPLEFT", 0, 0)
    end
    name:SetText(label)
    local value = W.Text(holder, 11, 1)
    value:SetPoint("TOPRIGHT", 0, 0)
    value:SetJustifyH("RIGHT")

    local s = CreateFrame("Slider", nil, holder)
    s:SetPoint("BOTTOMLEFT", 0, 4)
    s:SetPoint("BOTTOMRIGHT", 0, 4)
    s:SetHeight(10)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    s:EnableMouseWheel(false)   -- the wheel scrolls the sidebar, never changes a value

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(1, 1, 1, 0.16)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    local fillTex = s:CreateTexture(nil, "ARTWORK")
    fillTex:SetPoint("LEFT", track, "LEFT")
    fillTex:SetHeight(4)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 1, 1, 1)
    thumb:SetSize(8, 12)
    s:SetThumbTexture(thumb)

    local function Paint(v)
        local r, g, b = W.Accent()
        fillTex:SetColorTexture(r, g, b, 0.75)
        local w = s:GetWidth()
        local pct = (maxV > minV) and (v - minV) / (maxV - minV) or 0
        fillTex:SetWidth(math.max(1, w * pct))
        value:SetText(fmt and fmt(v) or tostring(v))
    end
    -- The value is only applied (and recalculated) once you let go of the
    -- slider; the mouse wheel applies after a short pause. While dragging
    -- only the number and the bar move.
    local busy, down, pending = false, false, nil
    local function Commit()
        if pending == nil then return end
        local v = pending
        pending = nil
        set(v)
    end
    local wheelCommit = W.Debounce(0.35, function() if not down then Commit() end end)
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        Paint(v)
        if busy then return end
        pending = v
        if not down then wheelCommit() end
    end)
    s:SetScript("OnMouseDown", function() down = true end)
    s:SetScript("OnMouseUp", function() down = false; Commit() end)
    s:SetScript("OnHide", function() down = false; Commit() end)
    s:SetScript("OnMouseWheel", function(self, d)
        self:SetValue(math.max(minV, math.min(maxV, self:GetValue() + d * step)))
    end)
    s:SetScript("OnSizeChanged", function() Paint(s:GetValue()) end)

    -- Click the number to type a value: Enter applies, Escape cancels.
    edit = edit or {}
    local toText = edit.toText or function(v) return tostring(v) end
    local parse = edit.parse or function(t) return tonumber((t:gsub(",", "."))) end
    local box = CreateFrame("EditBox", nil, holder)
    box:SetSize(90, 16)
    box:SetPoint("TOPRIGHT", 2, 2)
    box:SetAutoFocus(false)
    box:SetJustifyH("RIGHT")
    box:SetFont(W.FontPath(), 11, "")
    box:SetTextColor(1, 1, 1, 1)
    box:SetTextInsets(4, 4, 0, 0)
    box:SetMaxLetters(16)
    local boxBg = box:CreateTexture(nil, "BACKGROUND")
    boxBg:SetAllPoints()
    boxBg:SetColorTexture(0, 0, 0, 0.6)
    boxBg:Hide()
    local function Show(editing)
        boxBg:SetShown(editing)
        value:SetShown(not editing)
        if not editing then box:SetText("") end
    end
    box:SetScript("OnEditFocusGained", function(self)
        Show(true)
        self:SetText(toText(get()))
        self:HighlightText()
    end)
    box:SetScript("OnEditFocusLost", function() Show(false) end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self)
        local v = parse(self:GetText() or "")
        if v then
            v = math.max(minV, math.min(maxV, math.floor(v + 0.5)))
            pending = nil
            set(v)
            busy = true
            s:SetValue(v)
            busy = false
            Paint(v)
        end
        self:ClearFocus()
    end)
    box:SetScript("OnEnter", function(self)
        if self:HasFocus() then return end
        value:SetTextColor(W.Accent())
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(label, 1, 1, 1)
        GameTooltip:AddLine("Click to type a value, Enter to apply.", 0.85, 0.85, 0.85, true)
        if edit.hint then GameTooltip:AddLine(edit.hint, 0.85, 0.85, 0.85, true) end
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function()
        value:SetTextColor(1, 1, 1, 1)
        GameTooltip_Hide()
    end)
    name:SetPoint("RIGHT", box, "LEFT", -6, 0)

    -- inactive: the slider and the number ignore the mouse, the holder shows why
    function holder:OnActiveChanged(on)
        s:EnableMouse(on)
        s:EnableMouseWheel(false)
        box:EnableMouse(on)
        if not on and box:HasFocus() then box:ClearFocus() end
        self:EnableMouse(not on)
    end
    Tip(holder, label, tip)
    function holder:Update()
        ApplyActive(self)
        busy = true
        s:SetValue(get())
        busy = false
        Paint(get())
    end
    Tip(s, label, tip, holder)
    holder:Update()
    return holder
end


-------------------------------------------------------------------------------
-- Range slider: one track, two handles (from / to).
-- W.RangeSlider(parent, label, minV, maxV, get, set, tip, opts)
--   get() -> from, to        set(from, to)
--   opts.minGap (default 1): smallest distance between the handles
--   opts.marker() -> value or nil: a small tick on the track (e.g. your skill)
--   opts.markerTip: tooltip line for the tick
-- Drag a handle (or click the track: the nearer handle jumps there), mouse
-- wheel moves the target, click a number to type it. holder:Update() repaints.
-------------------------------------------------------------------------------
function W.RangeSlider(parent, label, minV, maxV, get, set, tip, opts)
    opts = opts or {}
    local gap = opts.minGap or 1
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(40)
    holder.SetActiveWhen = SetActiveWhen

    local name = W.Text(holder, 11, 0.9)
    name:SetPoint("TOPLEFT", 0, 0)
    name:SetText(label)

    -- "from -> to", each number an edit box
    local function NumBox(anchorFn)
        local box = CreateFrame("EditBox", nil, holder)
        box:SetSize(34, 16)
        box:SetAutoFocus(false)
        box:SetJustifyH("CENTER")
        box:SetFont(W.FontPath(), 11, "")
        box:SetTextColor(1, 1, 1, 1)
        box:SetMaxLetters(3)
        box:SetNumeric(true)
        local bg = box:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.6)
        bg:Hide()
        box.bg = bg
        anchorFn(box)
        return box
    end
    local toBox = NumBox(function(b) b:SetPoint("TOPRIGHT", 4, 2) end)
    local arrow = W.Text(holder, 11, 0.6)
    arrow:SetPoint("RIGHT", toBox, "LEFT", 0, 0)
    arrow:SetText("->")
    local fromBox = NumBox(function(b) b:SetPoint("RIGHT", arrow, "LEFT", 0, 0) end)
    name:SetPoint("RIGHT", fromBox, "LEFT", -6, 0)

    local track = CreateFrame("Frame", nil, holder)
    track:SetPoint("BOTTOMLEFT", 4, 6)
    track:SetPoint("BOTTOMRIGHT", -4, 6)
    track:SetHeight(14)
    track:EnableMouse(true)
    track:EnableMouseWheel(false)  -- the wheel scrolls the sidebar
    local bar = track:CreateTexture(nil, "BACKGROUND")
    bar:SetColorTexture(1, 1, 1, 0.16)
    bar:SetPoint("LEFT")
    bar:SetPoint("RIGHT")
    bar:SetHeight(4)
    local fill = track:CreateTexture(nil, "ARTWORK")
    fill:SetHeight(4)
    local mark = track:CreateTexture(nil, "ARTWORK", nil, 2)
    mark:SetSize(2, 12)
    mark:SetColorTexture(1, 0.82, 0, 0.9)
    local thumbs = {}
    for i = 1, 2 do
        local t = track:CreateTexture(nil, "OVERLAY")
        t:SetSize(8, 14)
        t:SetColorTexture(1, 1, 1, 1)
        thumbs[i] = t
    end

    local from, to = get()
    local Commit
    local function X(v)
        local w = track:GetWidth()
        return (maxV > minV) and w * (v - minV) / (maxV - minV) or 0
    end
    local function Paint()
        local r, g, b = W.Accent()
        fill:SetColorTexture(r, g, b, 0.75)
        local x1, x2 = X(from), X(to)
        fill:ClearAllPoints()
        fill:SetPoint("LEFT", track, "LEFT", x1, 0)
        fill:SetWidth(math.max(1, x2 - x1))
        thumbs[1]:ClearAllPoints()
        thumbs[1]:SetPoint("CENTER", track, "LEFT", x1, 0)
        thumbs[2]:ClearAllPoints()
        thumbs[2]:SetPoint("CENTER", track, "LEFT", x2, 0)
        if not fromBox:HasFocus() then fromBox:SetText(tostring(from)) end
        if not toBox:HasFocus() then toBox:SetText(tostring(to)) end
        local m = opts.marker and opts.marker()
        if m and m >= minV and m <= maxV then
            mark:ClearAllPoints()
            mark:SetPoint("CENTER", track, "LEFT", X(m), 0)
            mark:Show()
        else
            mark:Hide()
        end
    end

    local function Clamp(v) return math.max(minV, math.min(maxV, math.floor(v + 0.5))) end
    -- Dragging and the mouse wheel only move the handles; the route is
    -- recalculated once you let go (wheel: after a short pause).
    local dirty, live = false, false
    Commit = function()
        if not dirty then return end
        dirty = false
        set(from, to)
    end
    local wheelCommit = W.Debounce(0.35, function() Commit() end)
    local function Apply(which, v)
        v = Clamp(v)
        local f, t = from, to
        if which == 1 then
            f = math.min(v, maxV - gap)
            if t < f + gap then t = f + gap end
        else
            t = math.max(v, minV + gap)
            if f > t - gap then f = t - gap end
        end
        if f == from and t == to then return end
        from, to = f, t
        Paint()
        dirty = true
        if not live then Commit() end
    end

    local function CursorValue()
        local x = GetCursorPosition() / track:GetEffectiveScale()
        local left, w = track:GetLeft() or 0, math.max(1, track:GetWidth())
        return minV + (x - left) / w * (maxV - minV)
    end
    local dragging
    track:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or holder.inactive then return end
        local v = CursorValue()
        -- the nearer handle; on a tie the one that can move that way
        local d1, d2 = math.abs(v - from), math.abs(v - to)
        dragging = (d1 < d2 or (d1 == d2 and v < from)) and 1 or 2
        live = true
        Apply(dragging, v)
        self:SetScript("OnUpdate", function() if dragging then Apply(dragging, CursorValue()) end end)
    end)
    track:SetScript("OnMouseUp", function(self)
        dragging, live = nil, false
        self:SetScript("OnUpdate", nil)
        Commit()
    end)
    track:SetScript("OnHide", function(self)
        dragging, live = nil, false
        self:SetScript("OnUpdate", nil)
        Commit()
    end)
    track:SetScript("OnMouseWheel", function(_, d)
        if holder.inactive then return end
        live = true
        if IsShiftKeyDown() then Apply(1, from + d) else Apply(2, to + d) end
        live = false
        if dirty then wheelCommit() end
    end)
    track:SetScript("OnSizeChanged", Paint)
    track:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(label, 1, 1, 1)
        if tip then GameTooltip:AddLine(tip, 0.85, 0.85, 0.85, true) end
        GameTooltip:AddLine("Drag a handle or click the bar. Mouse wheel: target (Shift: start).", 0.85, 0.85, 0.85, true)
        local m = opts.marker and opts.marker()
        if m and opts.markerTip then GameTooltip:AddLine(opts.markerTip:format(m), 1, 0.82, 0, true) end
        if holder.inactive and holder.inactiveReason then
            GameTooltip:AddLine(holder.inactiveReason, 1, 0.6, 0.2, true)
        end
        GameTooltip:Show()
    end)
    track:SetScript("OnLeave", GameTooltip_Hide)

    for i, box in ipairs({ fromBox, toBox }) do
        box:SetScript("OnEditFocusGained", function(self) self.bg:Show(); self:HighlightText() end)
        box:SetScript("OnEditFocusLost", function(self) self.bg:Hide(); Paint() end)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        box:SetScript("OnEnterPressed", function(self)
            local v = tonumber(self:GetText() or "")
            self:ClearFocus()
            if v then Apply(i, v) end
            Paint()
        end)
        box:SetScript("OnEnter", function(self)
            if self:HasFocus() then return end
            self:SetTextColor(W.Accent())
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(i == 1 and "Start" or "Target", 1, 1, 1)
            GameTooltip:AddLine("Click to type a value, Enter to apply.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end)
        box:SetScript("OnLeave", function(self)
            self:SetTextColor(1, 1, 1, 1)
            GameTooltip_Hide()
        end)
    end

    Tip(holder, label, tip)
    function holder:OnActiveChanged(on)
        self:EnableMouse(not on)
        track:EnableMouse(on)
        track:EnableMouseWheel(false)
        fromBox:EnableMouse(on)
        toBox:EnableMouse(on)
        if not on then fromBox:ClearFocus(); toBox:ClearFocus() end
    end
    function holder:Update()
        ApplyActive(self)
        if dirty then return Paint() end   -- a change not applied yet: keep it
        from, to = get()
        Paint()
    end
    holder:Update()
    return holder
end

-------------------------------------------------------------------------------
-- Right-click menu at the mouse: W.OpenMenu(title, items)
-- items = { { text, func, disabled = bool, tip = "..." }, ... }
-- Closes on a click anywhere else, on ESC and after a choice.
-------------------------------------------------------------------------------
local menu
function W.OpenMenu(title, items)
    if W.JustClosed() then return end
    if not menu then
        menu = CreateFrame("Frame", "DestrozaCraftsMenu", UIParent)
        menu:SetFrameStrata("TOOLTIP")
        menu:SetWidth(220)
        W.Skin(menu, 0.97, 0.15)
        menu:EnableMouse(true)
        menu:Hide()
        W.CloseOnOutsideClick(menu)
        tinsert(UISpecialFrames, "DestrozaCraftsMenu")
        menu.title = W.Text(menu, 11, 1)
        menu.title:SetPoint("TOPLEFT", 10, -8)
        menu.title:SetPoint("RIGHT", menu, "RIGHT", -10, 0)
        menu.lines = {}
    end
    local r, g, b = W.Accent()
    menu.title:SetText(title or "")
    for i, it in ipairs(items) do
        local l = menu.lines[i]
        if not l then
            l = CreateFrame("Button", nil, menu)
            l:SetHeight(20)
            l:SetPoint("TOPLEFT", 4, -26 - (i - 1) * 20)
            l:SetPoint("RIGHT", menu, "RIGHT", -4, 0)
            l.hl = l:CreateTexture(nil, "BACKGROUND")
            l.hl:SetAllPoints()
            l.text = W.Text(l, 11, 0.9)
            l.text:SetPoint("LEFT", 8, 0)
            l.text:SetPoint("RIGHT", -8, 0)
            l:SetScript("OnEnter", function(self)
                local ar, ag, ab = W.Accent()
                if not self.it.disabled then self.hl:SetColorTexture(ar, ag, ab, 0.25) end
                if self.it.tip then
                    -- beside the menu, not over it (both sit in the TOOLTIP strata)
                    GameTooltip:SetOwner(menu, "ANCHOR_NONE")
                    GameTooltip:ClearAllPoints()
                    GameTooltip:SetPoint("TOPLEFT", menu, "TOPRIGHT", 4, 0)
                    GameTooltip:AddLine(self.it.text, 1, 1, 1)
                    GameTooltip:AddLine(self.it.tip, 0.85, 0.85, 0.85, true)
                    GameTooltip:Show()
                    GameTooltip:SetFrameLevel(menu:GetFrameLevel() + 20)
                end
            end)
            l:SetScript("OnLeave", function(self) self.hl:SetColorTexture(0, 0, 0, 0); GameTooltip:Hide() end)
            l:SetScript("OnClick", function(self)
                if self.it.disabled then return end
                menu:Hide()
                GameTooltip:Hide()
                self.it.func()
            end)
            menu.lines[i] = l
        end
        l.it = it
        l.text:SetText(it.text)
        l.text:SetTextColor(1, 1, 1, it.disabled and 0.35 or 0.9)
        l.hl:SetColorTexture(0, 0, 0, 0)
        l:Show()
    end
    for i = #items + 1, #menu.lines do menu.lines[i]:Hide() end
    menu:SetHeight(26 + #items * 20 + 6)
    W.AtCursor(menu)
    menu:Show()
end

-------------------------------------------------------------------------------
-- Scroll area for a sidebar: content scrolls with the mouse wheel, a thin
-- EllesmereUI-style bar (4 px, white thumb) shows only when it doesn't fit.
-- area.content is the parent for the widgets; set its height with
-- area:SetContentHeight(h).
-------------------------------------------------------------------------------
function W.ScrollArea(holder)
    local area = { contentH = 0 }
    local sf = CreateFrame("ScrollFrame", nil, holder)
    sf:SetPoint("TOPLEFT", 0, 0)
    sf:SetPoint("BOTTOMRIGHT", 0, 0)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(math.max(1, holder:GetWidth() or 1), 1)
    sf:SetScrollChild(content)
    area.content, area.scroll = content, sf

    local track = CreateFrame("Frame", nil, holder)
    track:SetWidth(4)
    track:SetPoint("TOPRIGHT", -2, -4)
    track:SetPoint("BOTTOMRIGHT", -2, 4)
    track:SetFrameLevel(sf:GetFrameLevel() + 20)
    local tbg = track:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints(); tbg:SetColorTexture(1, 1, 1, 0.02)
    local thumb = track:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(4); thumb:SetColorTexture(1, 1, 1, 0.27)
    track:Hide()

    local function Range() return math.max(0, area.contentH - (sf:GetHeight() or 0)) end
    local function Paint()
        local max = Range()
        if max <= 0.5 then track:Hide(); sf:SetVerticalScroll(0); return end
        track:Show()
        local trackH, visH = track:GetHeight(), sf:GetHeight()
        local th = math.max(20, trackH * visH / (visH + max))
        thumb:SetHeight(th)
        local cur = math.min(sf:GetVerticalScroll() or 0, max)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -(cur / max) * (trackH - th))
    end
    local function ScrollTo(v) sf:SetVerticalScroll(math.max(0, math.min(Range(), v))); Paint() end
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(_, d) ScrollTo((sf:GetVerticalScroll() or 0) - d * 40) end)
    sf:SetScript("OnSizeChanged", function(_, w) content:SetWidth(math.max(1, w)); Paint() end)

    function area:SetContentHeight(h)
        self.contentH = h or 0
        content:SetHeight(math.max(1, self.contentH))
        Paint()
    end
    return area
end

-------------------------------------------------------------------------------
-- Smart search (shared by every search box): every word you type must be in
-- the text - in any order, as the start of a word ("rapid lib" finds "Libram
-- of Rapidity") or, from 3 letters, anywhere in it. Case, colour codes and
-- punctuation don't matter.
--   local words = W.SearchWords(typed)        -- once per keystroke
--   W.SearchMatch(words, W.SearchPrep(text))   -- nil = no match, else a score
-- (higher = better: word starts count more than hits inside a word).
-------------------------------------------------------------------------------
function W.SearchPrep(text)
    text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
    text = text:lower():gsub("[^%w]+", " ")
    return " " .. text
end

function W.SearchWords(typed)
    local words = {}
    for w in W.SearchPrep(typed):gmatch("%S+") do words[#words + 1] = w end
    return words
end

function W.SearchMatch(words, hay)
    if not words or #words == 0 then return 0 end
    local score = 0
    for _, w in ipairs(words) do
        if hay:find(" " .. w, 1, true) then
            score = score + 2
        elseif #w >= 3 and hay:find(w, 1, true) then
            score = score + 1
        else
            return nil
        end
    end
    return score
end

-- Windows-style title buttons, drawn from lines (no font glyphs):
--   "close"   = X  (hover: red background, like Windows)
--   "max"     = one square: open the big window (from a mini view)
--   "restore" = two overlapping squares: make it smaller (big window -> mini view)
function W.WinButton(parent, kind, size, tipTitle, tipText, onClick)
    size = size or 20
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(1, 1, 1, 0)
    b.parts = {}
    local function Line(x1, y1, x2, y2)
        -- horizontal or vertical 1px line, from the centre; y up
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetColorTexture(1, 1, 1, 1)
        if y1 == y2 then
            t:SetSize(math.abs(x2 - x1), 1)
            t:SetPoint("CENTER", b, "CENTER", (x1 + x2) / 2, y1)
        else
            t:SetSize(1, math.abs(y2 - y1))
            t:SetPoint("CENTER", b, "CENTER", x1, (y1 + y2) / 2)
        end
        b.parts[#b.parts + 1] = t
        return t
    end
    local s = math.floor(size * 0.24 + 0.5)        -- half the square's side
    if kind == "max" then
        Line(-s, s, s, s); Line(-s, -s, s, -s)
        Line(-s, -s, -s, s); Line(s, -s, s, s)
        Line(-s, s - 1, s, s - 1)                   -- the title bar of the window
    elseif kind == "restore" then
        local o = math.max(2, math.floor(s * 0.45))
        -- front window, bottom left
        Line(-s, s - o, s - o, s - o); Line(-s, -s, s - o, -s)
        Line(-s, -s, -s, s - o); Line(s - o, -s, s - o, s - o)
        -- back window, top right: only the edges you see
        Line(-s + o, s, s, s); Line(s, s, s, -s + o)
        Line(-s + o, s, -s + o, s - o); Line(s - o, -s + o, s, -s + o)
    else -- close: two diagonal lines
        for _, rot in ipairs({ math.pi / 4, -math.pi / 4 }) do
            local t = b:CreateTexture(nil, "ARTWORK")
            t:SetColorTexture(1, 1, 1, 1)
            t:SetSize(math.floor(size * 0.62), 1.2)
            t:SetPoint("CENTER")
            t:SetRotation(rot)
            b.parts[#b.parts + 1] = t
        end
    end
    local function Tint(a) for _, t in ipairs(b.parts) do t:SetVertexColor(1, 1, 1, a) end end
    Tint(0.6)
    b:SetScript("OnEnter", function(self)
        Tint(1)
        if kind == "close" then self.bg:SetColorTexture(0.78, 0.16, 0.16, 0.9)
        else self.bg:SetColorTexture(1, 1, 1, 0.12) end
        if tipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(tipTitle, 1, 1, 1)
            if tipText then GameTooltip:AddLine(tipText, 0.85, 0.85, 0.85, true) end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        Tint(0.6)
        self.bg:SetColorTexture(1, 1, 1, 0)
        GameTooltip:Hide()
    end)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end
