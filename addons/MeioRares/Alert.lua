-- The alert: a line in the middle of the screen (name, where, seen before), a sound, and a
-- secure Target button. The button is protected: it can only be set up, shown or hidden
-- out of combat, so a rare met in combat gets its button when combat ends.
local _, ns = ...

local HOLD, FADE = 8, 2 -- seconds the line stays, then fades
local BUTTON_TIME = 30 -- seconds the Target button stays out of combat
local LATE = 60 -- a rare met in combat still gets its button if combat ends within this
local DEFAULT_Y = 210
-- plain icons: the minimap's rare atlas (objecticonsatlas) is not installed on Forever
local ICON = { rare = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
    rareelite = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
    treasure = "Interface\\Icons\\INV_Box_02" }
ns.ICON = ICON

local alert = CreateFrame("Frame", "MeioRaresAlert", UIParent)
alert:SetSize(520, 64)
alert:SetFrameStrata("HIGH")
alert:SetClampedToScreen(true)
alert:Hide()

local band = alert:CreateTexture(nil, "BACKGROUND")
band:SetAllPoints()
band:SetColorTexture(0, 0, 0, 0.55)
local top = alert:CreateTexture(nil, "BORDER")
top:SetPoint("TOPLEFT")
top:SetPoint("TOPRIGHT")
top:SetHeight(1)
local bottom = alert:CreateTexture(nil, "BORDER")
bottom:SetPoint("BOTTOMLEFT")
bottom:SetPoint("BOTTOMRIGHT")
bottom:SetHeight(1)

local title = alert:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
title:SetPoint("TOP", 12, -7)
local icon = alert:CreateTexture(nil, "OVERLAY")
icon:SetSize(26, 26)
icon:SetPoint("RIGHT", title, "LEFT", -6, 0)
local sub = alert:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
sub:SetPoint("TOP", title, "BOTTOM", -12, -3)
local seen = alert:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
seen:SetPoint("TOP", sub, "BOTTOM", 0, -2)
alert.title, alert.sub, alert.seen, alert.icon = title, sub, seen, icon

local button = CreateFrame("Button", "MeioRaresTargetButton", UIParent,
    "SecureActionButtonTemplate,UIPanelButtonTemplate")
button:SetSize(200, 24)
button:SetFrameStrata("HIGH")
button:RegisterForClicks("AnyUp", "AnyDown")
button:SetAttribute("type1", "macro")
button:Hide()
ns.targetButton = button

local shownAt, buttonAt, pending

local function Place()
    local p = ns.db and ns.db.point
    local x, y = p and p.x or 0, p and p.y or DEFAULT_Y
    alert:ClearAllPoints()
    alert:SetPoint("CENTER", UIParent, "CENTER", x, y)
    if InCombatLockdown() then return end
    button:ClearAllPoints()
    button:SetPoint("TOP", UIParent, "CENTER", x, y - 36)
end

local function HideButton()
    if InCombatLockdown() then
        pending = pending or { hide = true }
        return
    end
    button:Hide()
    buttonAt = nil
end

local function ShowButton(name)
    if InCombatLockdown() then
        pending = { name = name, at = GetTime() }
        return false
    end
    pending = nil
    Place()
    button:SetAttribute("macrotext1", "/targetexact " .. name)
    button:SetText("Target " .. name)
    button.name = name
    button:Show()
    buttonAt = GetTime()
    return true
end

function ns.Dismiss()
    alert:Hide()
    shownAt = nil
    HideButton()
end

button:HookScript("OnClick", function(_, which, down)
    if which == "RightButton" and not down then ns.Dismiss() end
end)
button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Target " .. (self.name or ""))
    GameTooltip:AddLine("Works when it is close enough to target.", 1, 1, 1, true)
    GameTooltip:AddLine("|cff999999Right-click: dismiss|r")
    GameTooltip:Show()
end)
button:SetScript("OnLeave", GameTooltip_Hide)

button:SetScript("OnUpdate", function(self)
    if buttonAt and GetTime() - buttonAt > BUTTON_TIME and not self:IsMouseOver() then
        HideButton()
    end
end)

alert:SetScript("OnUpdate", function(self)
    local now = GetTime()
    if not shownAt then return end
    if self:IsMouseOver() or button:IsMouseOver() then shownAt = now end
    local age = now - shownAt
    if age > HOLD + FADE then
        self:Hide()
        shownAt = nil
    else
        self:SetAlpha(age > HOLD and 1 - (age - HOLD) / FADE or 1)
    end
end)

alert:EnableMouse(true)
alert:SetMovable(true)
alert:RegisterForDrag("LeftButton")
alert:SetScript("OnDragStart", function(self)
    if not InCombatLockdown() then self:StartMoving() end
end)
alert:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local cx, cy = self:GetCenter()
    local ux, uy = UIParent:GetCenter()
    local scale = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
    ns.db.point = { x = math.floor(cx * scale - ux + 0.5), y = math.floor(cy * scale - uy + 0.5) }
    Place()
end)
alert:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("MeioRares")
    GameTooltip:AddLine("Drag to move the alert. /rares: every rare you have seen.", 1, 1, 1,
        true)
    GameTooltip:AddLine("|cff999999Right-click: dismiss|r")
    GameTooltip:Show()
end)
alert:SetScript("OnMouseUp", function(_, which)
    if which == "RightButton" then
        GameTooltip_Hide()
        ns.Dismiss()
    end
end)
alert:SetScript("OnLeave", GameTooltip_Hide)

local function SetIcon(kind)
    icon:SetTexture(ICON[kind] or ICON.rare)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

-- rec: the record (name, kind, level, count, first); s: this sighting
function ns.Alert(rec, s)
    local k = ns.KIND[rec.kind] or ns.KIND.rare
    local r, g, b = tonumber(k.color:sub(1, 2), 16) / 255, tonumber(k.color:sub(3, 4), 16) / 255,
        tonumber(k.color:sub(5, 6), 16) / 255
    top:SetColorTexture(r, g, b, 0.8)
    bottom:SetColorTexture(r, g, b, 0.8)
    SetIcon(rec.kind)
    title:SetText(ns.Colored(rec))

    local what = k.label
    if rec.level then what = what .. ", level " .. rec.level end
    local place = ns.Place(s)
    sub:SetText(place ~= "" and (what .. " - " .. place) or what)

    local history = (rec.count or 1) > 1
        and ("Seen " .. ns.Times(rec.count) .. ", first " .. ns.Ago(rec.first))
        or "First time you have seen it"
    if rec.kind ~= "treasure" then
        if not ShowButton(rec.name) then history = history .. " - target button after combat" end
    end
    seen:SetText(history)

    Place()
    alert:SetAlpha(1)
    alert:Show()
    shownAt = GetTime()

    if ns.db.sound then PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master") end
    if ns.db.flash and FlashClientIcon then FlashClientIcon() end
end

function ns.TestAlert()
    local level = UnitLevel("player") or 1
    local rec = { name = "Test Rare", kind = "rareelite", level = level + 2, count = 3,
        first = time() - 3 * 86400 }
    ns.Alert(rec, ns.Where())
end

function ns.ResetPosition()
    ns.db.point = nil
    Place()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        Place()
        return
    end
    local p = pending
    pending = nil
    if p and p.name and GetTime() - p.at <= LATE then
        ShowButton(p.name)
    elseif p and p.hide then
        HideButton()
    end
end)
