-- Destroza Vendor Crafts - Minimap button
-- Left-click: open the list. Right-click: recalculate. Drag: move it.
-- Uses LibDBIcon when another addon (Naowh Forever) has loaded it, so the
-- EllesmereUI Minimap can collect it like other addon buttons; otherwise a
-- small button of our own.
local _, ns = ...

local NAME = "Destroza_Crafts"
local ICON = "Interface\\AddOns\\Destroza_Crafts\\media\\icon"

local function OnClick(_, button)
    if button == "RightButton" and IsShiftKeyDown() then
        ns.db.debug = not ns.db.debug
        print("|cffffd200Destroza Vendor Crafts:|r debug log " .. (ns.db.debug and "on" or "off"))
    elseif button == "LeftButton" and IsAltKeyDown() then
        if ns.WritRoute then ns.WritRoute.Toggle() end
    elseif button == "LeftButton" and IsControlKeyDown() then
        if ns.SUTracker then ns.SUTracker.Toggle() end
    elseif button == "RightButton" and ns.frame and ns.frame:IsShown() then
        ns.Refresh("minimap")
    else
        ns.Toggle()
    end
end

local function OnTooltip(tt)
    tt:AddLine("Destroza Vendor Crafts", 1, 1, 1)
    tt:AddLine("Profitable crafts to sell to a vendor", 0.8, 0.8, 0.8)
    tt:AddLine(" ")
    tt:AddLine("|cffffd200Left-click:|r Open / close", 0.9, 0.9, 0.9)
    tt:AddLine("|cffffd200Ctrl + left-click:|r Skill-Up Tracker", 0.9, 0.9, 0.9)
    tt:AddLine("|cffffd200Alt + left-click:|r Writ Route", 0.9, 0.9, 0.9)
    tt:AddLine("|cffffd200Right-click:|r Recalculate", 0.9, 0.9, 0.9)
    tt:AddLine("|cffffd200Shift + right-click:|r Debug log on/off", 0.9, 0.9, 0.9)
    tt:AddLine("|cffffd200Drag:|r Move", 0.9, 0.9, 0.9)
end

-------------------------------------------------------------------------------
-- LibDBIcon
-------------------------------------------------------------------------------
local ldbIcon

local function TryLibDBIcon()
    local LibStub = _G.LibStub
    if not LibStub then return false end
    local LDB = LibStub("LibDataBroker-1.1", true)
    local DBI = LibStub("LibDBIcon-1.0", true)
    if not (LDB and DBI) then return false end
    local obj = LDB:NewDataObject(NAME, {
        type = "launcher",
        text = "Destroza Vendor Crafts",
        icon = ICON,
        OnClick = OnClick,
        OnTooltipShow = OnTooltip,
    })
    DBI:Register(NAME, obj, ns.db.minimap)
    ldbIcon = DBI
    return true
end

-------------------------------------------------------------------------------
-- Own button (no LibDBIcon around)
-------------------------------------------------------------------------------
local own

local function Place(btn)
    local angle = math.rad(ns.db.minimap.minimapPos or 220)
    local r = (Minimap:GetWidth() / 2) + 10
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function MakeOwnButton()
    local b = CreateFrame("Button", "LibDBIcon10_" .. NAME, Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(ICON)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    b:SetScript("OnClick", OnClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        OnTooltip(GameTooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            ns.db.minimap.minimapPos = math.deg(math.atan2(cy - my, cx - mx)) % 360
            Place(self)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    Place(b)
    return b
end

-------------------------------------------------------------------------------
function ns.UpdateMinimapButton()
    local hide = ns.db.minimap.hide
    if ldbIcon then
        if hide then ldbIcon:Hide(NAME) else ldbIcon:Show(NAME) end
    elseif own then
        own:SetShown(not hide)
    end
end

function ns.InitMinimap()
    if not TryLibDBIcon() then own = MakeOwnButton() end
    ns.UpdateMinimapButton()
end

-- Chat shortcut: /dcrafts opens the window (like a left-click on the minimap
-- button); /dcrafts tracker = Skill-Up mini tracker, /dcrafts writs = writ route.
SLASH_DESTROZACRAFTS1 = "/dcrafts"
SlashCmdList.DESTROZACRAFTS = function(msg)
    msg = strtrim((msg or ""):lower())
    if msg == "tracker" then
        if ns.SUTracker then ns.SUTracker.Toggle() end
    elseif msg == "writs" then
        if ns.WritRoute then ns.WritRoute.Toggle() end
    else
        ns.Toggle()
    end
end
