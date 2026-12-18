-- Where you saw each rare, as pins on the world map (our own data provider, zone maps the
-- sighting was on) and on the minimap (world yards around the player; placement maths after
-- HereBeDragons-Pins-2.0 by Nevcairiel, BSD, as MeioQuests does). Nothing of WorldMapFrame's
-- or Minimap's is written. Ignored rares and sightings without coordinates (instances) get
-- no pin.
local _, ns = ...

local TEMPLATE = "MeioRaresPinTemplate"
-- sightings of one rare on one map closer than this (map units) make one pin
local MERGE = 0.02
local SIZE_MAP, SIZE_MINIMAP = 20, 14
-- spawn points of rares not seen yet: smaller and faded, so seen ones stand out
local SPAWN_SCALE, SPAWN_ALPHA = 0.7, 0.7
-- spots farther than this from the player are skipped until the next near pass
local NEAR_YD = 600
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local MUTED = "|cff999999"

local function On() return ns.db and ns.db.pins end

------------------------------------------------------------------------------- spots

local function Merge(list, rec, s)
    for _, spot in ipairs(list) do
        if spot.rec == rec and spot.mapID == s.mapID and math.abs(spot.x - s.x) < MERGE
            and math.abs(spot.y - s.y) < MERGE then
            spot.times[#spot.times + 1] = s.t
            if s.who then spot.who[s.who] = true end
            return
        end
    end
    local spot = { rec = rec, mapID = s.mapID, x = s.x, y = s.y, times = { s.t }, who = {} }
    if s.who then spot.who[s.who] = true end
    list[#list + 1] = spot
end

-- { rec, mapID, x, y, times } per place a rare was seen; mapID nil = every map
function ns.Spots(mapID)
    local list = {}
    for _, rec in ipairs(ns.Records()) do
        if not ns.IsIgnored(rec.name) then
            for _, s in ipairs(rec.sightings or {}) do
                if s.x and s.y and s.mapID and (not mapID or s.mapID == mapID) then
                    Merge(list, rec, s)
                end
            end
        end
    end
    for _, spot in ipairs(list) do table.sort(spot.times, function(a, b) return a > b end) end
    for _, spot in ipairs(ns.SpawnSpots(mapID)) do list[#list + 1] = spot end
    return list
end

------------------------------------------------------------------------------- look

function ns.PinSize(spot, size)
    return spot.spawn and math.floor(size * SPAWN_SCALE + 0.5) or size
end

function ns.PaintPin(f, spot, size)
    size = ns.PinSize(spot, size)
    if not f.Icon then
        f.Ring = f:CreateTexture(nil, "BACKGROUND")
        f.Ring:SetPoint("CENTER")
        f.Ring:SetTexture(MASK)
        f.Icon = f:CreateTexture(nil, "ARTWORK")
        f.Icon:SetPoint("CENTER")
        f.Mask = f:CreateMaskTexture()
        f.Mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        f.Mask:SetAllPoints(f.Icon)
        f.Icon:AddMaskTexture(f.Mask)
    end
    local kind = ns.KIND[spot.rec.kind] or ns.KIND.rare
    local hex = kind.color
    f.Ring:SetSize(size, size)
    f.Ring:SetVertexColor(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255,
        tonumber(hex:sub(5, 6), 16) / 255)
    f.Icon:SetSize(size - 2, size - 2)
    f.Icon:SetTexture(ns.ICON[spot.rec.kind] or ns.ICON.rare)
    f.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f:SetAlpha(spot.spawn and SPAWN_ALPHA or 1)
end

local function Levels(rec)
    local lo, hi = tonumber(rec.minLevel), tonumber(rec.maxLevel)
    if not lo or lo <= 0 then return "" end
    return (hi and hi > lo) and (", level " .. lo .. "-" .. hi) or (", level " .. lo)
end

local function SpawnLines(rec, shift)
    local kind = ns.KIND[rec.kind] or ns.KIND.rare
    GameTooltip:AddLine(kind.label .. Levels(rec), 1, 1, 1)
    GameTooltip:AddLine("Spawns here; not seen yet", 1, 1, 1)
    if shift then
        GameTooltip:AddLine(MUTED .. "Spawn points from QuestieDB|r")
        GameTooltip:AddLine(MUTED .. "NPC " .. rec.npcID .. "|r")
    end
end

local function SeenLines(spot, shift)
    local rec = spot.rec
    local kind = ns.KIND[rec.kind] or ns.KIND.rare
    GameTooltip:AddLine(kind.label .. (rec.level and rec.level > 0
        and (", level " .. rec.level) or ""), 1, 1, 1)
    GameTooltip:AddLine("Seen here " .. ns.Times(#spot.times) .. ", last "
        .. ns.Ago(spot.times[1]), 1, 1, 1)
    local others
    for key in pairs(spot.who) do
        if not ns.IsMe(key) then others = true break end
    end
    if others then
        local names = {}
        for key in pairs(spot.who) do names[#names + 1] = ns.WhoName(key) end
        table.sort(names)
        GameTooltip:AddLine(MUTED .. "Seen by|r " .. table.concat(names, ", "), 1, 1, 1)
    end
    if rec.lastDead and rec.lastDead >= (rec.last or 0) then
        GameTooltip:AddLine(MUTED .. "Last seen dead|r")
    end
    if shift then
        for j = 2, #spot.times do
            GameTooltip:AddLine(MUTED .. ns.Ago(spot.times[j]) .. "|r")
        end
        if rec.npcID then GameTooltip:AddLine(MUTED .. "NPC " .. rec.npcID .. "|r") end
    end
end

-- spots: one or more pins under the mouse
function ns.PinTooltip(owner, anchor, spots)
    GameTooltip:SetOwner(owner, anchor)
    local shift = IsShiftKeyDown()
    for i, spot in ipairs(spots) do
        local rec = spot.rec
        if i > 1 then GameTooltip:AddLine(" ") end
        GameTooltip:AddLine(ns.Colored(rec))
        if spot.spawn then SpawnLines(rec, shift) else SeenLines(spot, shift) end
    end
    if not shift and not GameTooltip.meioShiftHint then
        GameTooltip.meioShiftHint = true
        GameTooltip:AddLine(MUTED .. "Shift: more|r")
    end
    GameTooltip:Show()
end

------------------------------------------------------------------------------- world map

local provider, map

local Pin = {}

function Pin:OnLoad()
    self:SetScalingLimits(1, 1.0, 1.2)
end

function Pin:OnAcquired(spot)
    self.spot = spot
    self:UseFrameLevelType("PIN_FRAME_LEVEL_VIGNETTE")
    local size = ns.PinSize(spot, SIZE_MAP)
    self:SetSize(size, size)
    ns.PaintPin(self, spot, SIZE_MAP)
    self:SetPosition(spot.x, spot.y)
end

function Pin:OnReleased()
    self.spot = nil
end

-- the map sets right-click passthrough on every pin it acquires, which is protected in a
-- fight: ours take the right-click themselves and zoom out
function Pin:SetPassThroughButtons() end

function Pin:OnMouseEnter()
    if self.spot then ns.PinTooltip(self, "ANCHOR_RIGHT", { self.spot }) end
end

function Pin:OnMouseLeave()
    GameTooltip_Hide()
end

function Pin:OnClick(button)
    if button == "RightButton" then self:GetMap():NavigateToParentMap() end
end

local function SetupWorldMap()
    local m = WorldMapFrame
    if provider or not (m and m.AddDataProvider and MapCanvasDataProviderMixin
        and MapCanvasPinMixin) then
        return
    end
    map = m
    MeioRaresPinMixin = CreateFromMixins(MapCanvasPinMixin, Pin)
    provider = CreateFromMixins(MapCanvasDataProviderMixin)
    function provider:RemoveAllData()
        self:GetMap():RemoveAllPinsByTemplate(TEMPLATE)
    end
    function provider:RefreshAllData()
        self:RemoveAllData()
        local mapID = self:GetMap():GetMapID()
        if not (On() and mapID) then return end
        local ok, spots = pcall(ns.Spots, mapID)
        if not ok then return geterrorhandler()(spots) end
        for _, spot in ipairs(spots) do self:GetMap():AcquirePin(TEMPLATE, spot) end
    end
    map:AddDataProvider(provider)
end

------------------------------------------------------------------------------- minimap

-- yards across the minimap's radius by zoom, for clients without C_Minimap.GetViewRadius
local RADIUS = {
    indoor = { [0] = 150, 120, 90, 60, 40, 25 },
    outdoor = { [0] = 233 + 1 / 3, 200, 166 + 2 / 3, 133 + 1 / 6, 100, 66 + 2 / 3 },
}
-- round quadrants per GetMinimapShape(): { upper-left, lower-left, upper-right, lower-right }
local SHAPES = {
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { true, false, false, false },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { false, false, false, true },
    ["SIDE-LEFT"] = { true, true, false, false },
    ["SIDE-RIGHT"] = { false, false, true, true },
    ["SIDE-TOP"] = { true, false, true, false },
    ["SIDE-BOTTOM"] = { false, true, false, true },
    ["TRICORNER-TOPLEFT"] = { true, true, true, false },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { false, true, true, true },
}

local worldSpots -- every spot with world yards a (west), b (north), place; nil = rebuild
local near = {}
---@class MeioRaresMinimapPin: Frame
---@field spot table?

---@type MeioRaresMinimapPin[]
local frames, used = {}, 0
local driver = CreateFrame("Frame")
local ticker
local last = {}

local function Secret(v) return v ~= nil and issecretvalue and issecretvalue(v) end

local function PlayerWorld()
    local north, west, _, instance = UnitPosition("player")
    if north and west and not Secret(north) and not Secret(west) then
        return west, north, instance
    end
end

local function BuildWorld()
    local out = {}
    if not C_Map.GetWorldPosFromMapPos then return out end
    for _, spot in ipairs(ns.Spots()) do
        -- spawn spots are kept between rebuilds: their world position is worked out once
        if not (spot.spawn and spot.a) then
            local ok, instance, pos = pcall(C_Map.GetWorldPosFromMapPos, spot.mapID,
                CreateVector2D(spot.x, spot.y))
            if ok and pos then
                local north, west = pos:GetXY()
                spot.a, spot.b, spot.place = west, north, instance
            end
        end
        if spot.a then out[#out + 1] = spot end
    end
    return out
end

local function OnEnter(self)
    local spots = {}
    local x, y = self:GetCenter()
    for i = 1, used do
        local f = frames[i]
        local fx, fy = f:GetCenter()
        if f:IsShown() and fx and math.abs(fx - x) < 6 and math.abs(fy - y) < 6 then
            spots[#spots + 1] = f.spot
        end
    end
    ns.PinTooltip(self, "ANCHOR_LEFT", spots)
end

local function Frame(i)
    local f = frames[i]
    if f then return f end
    f = CreateFrame("Frame", "MeioRaresMinimapPin" .. i, Minimap) --[[@as MeioRaresMinimapPin]]
    -- hover only: clicks fall through to the minimap's ping
    if f.EnableMouseMotion then f:EnableMouseMotion(true) else f:EnableMouse(true) end
    f:SetScript("OnEnter", OnEnter)
    f:SetScript("OnLeave", GameTooltip_Hide)
    frames[i] = f
    return f
end

local function HideFrom(n)
    for i = n + 1, used do
        frames[i]:Hide()
        frames[i].spot = nil
    end
    used = n
end

local function Radius()
    if C_Minimap and C_Minimap.GetViewRadius then return C_Minimap.GetViewRadius() end
    local zoom = Minimap.GetZoom and Minimap:GetZoom() or 0
    local inside = IsIndoors and IsIndoors() and "indoor" or "outdoor"
    return RADIUS[inside][zoom] or RADIUS.outdoor[0]
end

local function Facing()
    if GetCVar("rotateMinimap") ~= "1" then return 0 end
    local facing = GetPlayerFacing and GetPlayerFacing()
    if Secret(facing) then return nil end
    return facing
end

-- place every near pin; skipped when nothing moved since the last frame
local function Place(force)
    local px, py, instance = PlayerWorld()
    local facing = Facing()
    if not (px and facing) then return HideFrom(0) end
    local radius = Radius()
    local w, h = Minimap:GetWidth() / 2, Minimap:GetHeight() / 2
    if not force and px == last.x and py == last.y and facing == last.facing
        and radius == last.radius and w == last.w then
        return
    end
    last.x, last.y, last.facing, last.radius, last.w = px, py, facing, radius, w
    local shape = GetMinimapShape and SHAPES[GetMinimapShape() or "ROUND"]
    local sin, cos = math.sin(facing), math.cos(facing)
    local n = 0
    for _, spot in ipairs(near) do
        if spot.place == instance then
            local dx, dy = px - spot.a, py - spot.b
            if facing ~= 0 then dx, dy = dx * cos - dy * sin, dx * sin + dy * cos end
            local fx, fy = dx / radius, dy / radius
            local round = true
            if shape and dx ~= 0 and dy ~= 0 then
                local q = dx < 0 and 1 or 3
                round = shape[dy < 0 and q or q + 1]
            end
            local dist = round and (fx * fx + fy * fy) or math.max(fx * fx, fy * fy)
            -- 0.9: keep the icon off the minimap's border
            if dist <= 0.81 then
                n = n + 1
                local f = Frame(n)
                if f.spot ~= spot then
                    f.spot = spot
                    local size = ns.PinSize(spot, SIZE_MINIMAP)
                    f:SetSize(size, size)
                    ns.PaintPin(f, spot, SIZE_MINIMAP)
                    f:SetFrameLevel(Minimap:GetFrameLevel() + 5)
                end
                f:ClearAllPoints()
                f:SetPoint("CENTER", Minimap, "CENTER", fx * w, -fy * h)
                f:Show()
            end
        end
    end
    HideFrom(n)
end

local function OnUpdate() Place() end

-- which spots are near enough to place each frame; drives the per-frame update
local function NearPass()
    near = {}
    local px, py, instance = PlayerWorld()
    if On() and px and Minimap:IsVisible() then
        if not worldSpots then
            local ok, built = pcall(BuildWorld)
            if not ok then geterrorhandler()(built) end
            worldSpots = ok and built or {}
        end
        local reach = math.max(NEAR_YD, Radius() * 2)
        for _, spot in ipairs(worldSpots) do
            if spot.place == instance and math.abs(px - spot.a) + math.abs(py - spot.b) < reach
            then
                near[#near + 1] = spot
            end
        end
    end
    driver:SetScript("OnUpdate", #near > 0 and OnUpdate or nil)
    Place(true)
end
ns.MinimapNearPass = NearPass

------------------------------------------------------------------------------- setup

-- a sighting, an ignore or the toggle changed what is pinned
function ns.RefreshPins()
    worldSpots = nil
    if ticker then NearPass() end
    if provider and map and map:IsShown() then provider:RefreshAllData() end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
-- the world map can load on demand, after us
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= "Blizzard_WorldMap" then return end
    local ok, err = pcall(SetupWorldMap)
    if not ok then geterrorhandler()(err) end
    if event == "PLAYER_LOGIN" and Minimap and not ticker then
        ticker = C_Timer.NewTicker(1, NearPass)
        NearPass()
    end
end)
