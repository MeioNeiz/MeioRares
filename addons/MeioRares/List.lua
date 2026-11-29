-- The list (/rares): every rare and treasure seen on this character (or on all, with the
-- "All characters" box), newest first, with where it was last and how often. Hover a row
-- for each sighting; Shift adds the NPC ID.
local _, ns = ...

local WIDTH, HEIGHT, ROW_H = 400, 440, 36
local LOOT_LINES = 5 -- items in the tooltip without Shift
local EMPTY = "No rares seen yet on this character. One is added when it shows on a "
    .. "nameplate, as your target or mouseover, or on the minimap."
local EMPTY_ALL = "No rares seen yet on any character. A character's rares show here once "
    .. "it has logged in with MeioRares."
local window, scroll, content
local rows = {}

local function SightingLine(s)
    local line = date("%d %b %H:%M", s.t) .. "  " .. ns.Place(s)
    if s.who and not ns.IsMe(s.who) then line = line .. "  " .. ns.WhoName(s.who) end
    return line
end

-- "Main, Alt" when someone other than this character saw it
local function SeenBy(rec)
    if not rec.who or (#rec.who == 1 and ns.IsMe(rec.who[1])) then return nil end
    local names = {}
    for i, key in ipairs(rec.who) do names[i] = ns.WhoName(key) end
    return table.concat(names, ", ")
end

local function RowTooltip(self)
    local rec = self.rec
    if not rec then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.Colored(rec))
    local nf = NORMAL_FONT_COLOR
    local k = ns.KIND[rec.kind] or ns.KIND.rare
    GameTooltip:AddDoubleLine(k.label, rec.level and ("level " .. rec.level) or "", 1, 1, 1,
        1, 1, 1)
    GameTooltip:AddDoubleLine("Seen", ns.Times(rec.count), nf.r, nf.g, nf.b, 1, 1, 1)
    GameTooltip:AddDoubleLine("First seen", ns.Ago(rec.first), nf.r, nf.g, nf.b, 1, 1, 1)
    local by = SeenBy(rec)
    if by then GameTooltip:AddDoubleLine("Seen by", by, nf.r, nf.g, nf.b, 1, 1, 1) end
    if rec.lastDead then
        GameTooltip:AddDoubleLine("Seen dead", ns.Ago(rec.lastDead), nf.r, nf.g, nf.b, 1, 1, 1)
    end
    local shift = IsShiftKeyDown()
    local n = #rec.sightings
    GameTooltip:AddLine(" ")
    for i = n, math.max(1, shift and 1 or n - 4), -1 do
        GameTooltip:AddLine(SightingLine(rec.sightings[i]), 1, 1, 1)
    end
    local loot = ns.LootList(rec)
    if (rec.looted or 0) > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Looted " .. ns.Times(rec.looted) .. ":", nf.r, nf.g, nf.b)
        if #loot == 0 then GameTooltip:AddLine("|cff999999nothing|r") end
        for i = 1, shift and #loot or math.min(#loot, LOOT_LINES) do
            local item = loot[i]
            GameTooltip:AddDoubleLine(item.link or ("item " .. item.id), item.n .. " of "
                .. rec.looted, 1, 1, 1, 1, 1, 1)
        end
    end
    if ns.IsIgnored(rec.name) then
        GameTooltip:AddLine("Ignored: no alerts, still remembered", 1, 0.5, 0.5)
    end
    GameTooltip:AddLine("|cff999999Right-click: " .. (ns.IsIgnored(rec.name) and "alert again"
        or "ignore (no alerts)") .. "|r")
    if shift then
        if rec.npcID then
            GameTooltip:AddDoubleLine("NPC ID", tostring(rec.npcID), nf.r, nf.g, nf.b, 1, 1, 1)
        end
    elseif n > 5 or rec.npcID or #loot > LOOT_LINES then
        if not GameTooltip.meioShiftHint then
            GameTooltip.meioShiftHint = true
            GameTooltip:AddLine("|cff999999Shift: more|r")
        end
    end
    GameTooltip:Show()
end

GameTooltip:HookScript("OnTooltipCleared", function(t) t.meioShiftHint = nil end)

local function Row(i)
    local r = CreateFrame("Frame", nil, content)
    r:SetSize(WIDTH - 52, ROW_H)
    r:SetPoint("TOPLEFT", 4, -(i - 1) * ROW_H)
    r:EnableMouse(true)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.06)
    r.name = r:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", 4, -3)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.when = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    r.when:SetPoint("TOPRIGHT", -4, -4)
    r.when:SetJustifyH("RIGHT")
    r.name:SetPoint("RIGHT", r.when, "LEFT", -6, 0)
    r.where = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    r.where:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
    r.where:SetPoint("RIGHT", -4, 0)
    r.where:SetJustifyH("LEFT")
    r.where:SetWordWrap(false)
    r.where:SetTextColor(0.75, 0.75, 0.75)
    r:SetScript("OnMouseUp", function(self, button)
        if button ~= "RightButton" or not self.rec then return end
        local on = not ns.IsIgnored(self.rec.name)
        ns.SetIgnored(self.rec.name, on)
        ns.Say(on and ("no more alerts for " .. self.rec.name) or ("alerts for "
            .. self.rec.name .. " again"))
        if GameTooltip:IsOwned(self) then RowTooltip(self) end
    end)
    r:SetScript("OnEnter", RowTooltip)
    r:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = r
    return r
end

function ns.RefreshList()
    if not window or not window:IsShown() then return end
    local list, nChars = ns.Records()
    window.all:SetChecked(ns.db.all)
    local rares, treasures = 0, 0
    for i, rec in ipairs(list) do
        if rec.kind == "treasure" then treasures = treasures + 1 else rares = rares + 1 end
        local r = rows[i] or Row(i)
        r.rec = rec
        local k = ns.KIND[rec.kind] or ns.KIND.rare
        local label = rec.kind == "rare" and "" or ("  |cff999999" .. k.label:lower() .. "|r")
        if rec.kind == "rareelite" then label = "  |cff999999elite|r" end
        if rec.lastDead and rec.lastDead == rec.last then
            label = label .. "  |cffff8080dead|r"
        end
        if ns.IsIgnored(rec.name) then label = label .. "  |cff999999ignored|r" end
        r.name:SetText(ns.Colored(rec) .. (rec.level and ("  |cffffffff" .. rec.level .. "|r")
            or "") .. label)
        r.when:SetText(ns.Ago(rec.last))
        local where = ns.Place(rec.sightings[#rec.sightings])
        if rec.count > 1 then where = where .. "  |cff999999x" .. rec.count .. "|r" end
        local s = rec.sightings[#rec.sightings]
        if s and s.who and not ns.IsMe(s.who) then where = where .. "  " .. ns.WhoName(s.who) end
        r.where:SetText(where)
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, #list * ROW_H))
    window.empty:SetShown(#list == 0)
    local parts = { rares == 1 and "1 rare" or (rares .. " rares") }
    if treasures > 0 then
        parts[2] = treasures == 1 and "1 treasure" or (treasures .. " treasures")
    end
    local on = not ns.db.all and "this character"
        or (nChars == 1 and "1 character" or (nChars .. " characters"))
    window.count:SetText(table.concat(parts, ", ") .. " seen on " .. on)
    window.empty:SetText(ns.db.all and EMPTY_ALL or EMPTY)
end

local function Create()
    window = CreateFrame("Frame", "MeioRaresList", UIParent, "ButtonFrameTemplate")
    ButtonFrameTemplate_HidePortrait(window)
    if window.SetTitle then window:SetTitle("MeioRares: rares you have seen") end
    window:SetSize(WIDTH, HEIGHT)
    local p = ns.db.listPoint ---@type [FramePoint, FramePoint, number, number]?
    if p then
        window:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        window:SetPoint("CENTER")
    end
    window:SetFrameStrata("DIALOG")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self) self:StartMoving() end)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        ns.db.listPoint = { point, relPoint, x, y }
    end)
    tinsert(UISpecialFrames, window:GetName())

    window.Inset:ClearAllPoints()
    window.Inset:SetPoint("TOPLEFT", 8, -30)
    window.Inset:SetPoint("BOTTOMRIGHT", -8, 30)

    scroll = CreateFrame("ScrollFrame", "MeioRaresListScroll", window.Inset,
        "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 2, -4)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 48, 1)
    scroll:SetScrollChild(content)

    window.empty = window.Inset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    window.empty:SetPoint("TOPLEFT", 20, -40)
    window.empty:SetPoint("RIGHT", -20, 0)

    window.count = window:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    window.count:SetPoint("BOTTOMLEFT", 14, 10)

    local all = CreateFrame("CheckButton", "MeioRaresListAll", window, "UICheckButtonTemplate")
    all:SetSize(24, 24)
    all:SetPoint("BOTTOMRIGHT", -100, 3)
    local label = all.Text or _G[all:GetName() .. "Text"]
    label:SetFontObject("GameFontHighlightSmall")
    label:SetText("All characters")
    all:SetHitRectInsets(0, -label:GetStringWidth() - 4, 0, 0)
    all:SetScript("OnClick", function(self)
        ns.db.all = self:GetChecked() and true or false
        ns.Changed()
    end)
    all:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("All characters")
        GameTooltip:AddLine("Rares your other characters saw too, here and on the map. A "
            .. "character's rares show once it has logged in with MeioRares. /rares all "
            .. "on||off", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    all:SetScript("OnLeave", GameTooltip_Hide)
    window.all = all
    window.count:SetWidth(WIDTH - 140)
    window.count:SetJustifyH("LEFT")
    window.count:SetWordWrap(false)

    window:SetScript("OnShow", ns.RefreshList)
    window:Hide()
end

function ns.ToggleList()
    if not window then Create() end
    window:SetShown(not window:IsShown())
end

function ns.ResetListPosition()
    ns.db.listPoint = nil
    if window then
        window:ClearAllPoints()
        window:SetPoint("CENTER")
    end
end
