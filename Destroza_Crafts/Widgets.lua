-- Destroza Vendor Crafts - Widgets in the EllesmereUI look:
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

local function Tip(owner, title, text)
    if not text then return end
    owner:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 1, 1)
        GameTooltip:AddLine(text, 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    owner:HookScript("OnLeave", GameTooltip_Hide)
end

-- Popups that open at the mouse and close on a click anywhere else.
function W.AtCursor(frame)
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 6, y / scale + 6)
end

function W.CloseOnOutsideClick(frame)
    local watcher = CreateFrame("Frame", nil, frame)
    watcher:SetScript("OnEvent", function()
        if frame:IsShown() and not frame:IsMouseOver() then frame:Hide() end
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
-- Checkbox: square with accent fill, label clickable too
-------------------------------------------------------------------------------
function W.Check(parent, label, get, set, tip)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(18)
    local box = CreateFrame("Frame", nil, row)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", 0, 0)
    W.Skin(box, 0.35, 0.25, 0, 0, 0)
    local fill = box:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 3, -3)
    fill:SetPoint("BOTTOMRIGHT", -3, 3)
    fill:SetTexture(WHITE8)
    local text = W.Text(row, 11, 0.9)
    text:SetPoint("LEFT", box, "RIGHT", 7, 0)
    text:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    text:SetText(label)

    function row:Update()
        local on = get()
        local r, g, b = W.Accent()
        fill:SetVertexColor(r, g, b, 1)
        fill:SetShown(on and true or false)
        W.SetBorder(box, on and r or 1, on and g or 1, on and b or 1, on and 0.8 or 0.25)
    end
    row:SetScript("OnClick", function(self)
        set(not get())
        self:Update()
    end)
    row:SetScript("OnEnter", function() text:SetTextColor(1, 1, 1, 1) end)
    row:SetScript("OnLeave", function() text:SetTextColor(1, 1, 1, 0.9) end)
    Tip(row, label, tip)
    row:Update()
    return row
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
    s:EnableMouseWheel(true)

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
    local busy = false
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        Paint(v)
        if not busy then set(v) end
    end)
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

    function holder:Update()
        busy = true
        s:SetValue(get())
        busy = false
        Paint(get())
    end
    Tip(s, label, tip)
    holder:Update()
    return holder
end
