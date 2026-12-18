-- Where rares you have never met spawn, from QuestieDB's public API (LibQuestieDB): never
-- Questie's code or data copied in. Rank 2 (rare elite) and 4 (rare) NPCs with an outdoor
-- spawn, scanned once in the background and kept per QuestieDB version and locale (a scan
-- reads every NPC). Without QuestieDB there are none and the rest works as before.
local _, ns = ...

local CONTRACT = 4
local RANK = { [2] = "rareelite", [4] = "rare" }
local PER_FRAME = 300
local MERGE = 0.04 -- spawn points of one rare closer than this (map units) make one pin

local spawns -- { npcID, name, kind, minLevel, maxLevel, spots = { { mapID, x, y } } }
local spotsByMap -- mapID -> persistent spot tables for the pins
local scanning

local function QDB()
    local lib = rawget(_G, "LibQuestieDB")
    if type(lib) ~= "table" or type(lib.RequireContract) ~= "function" then return nil end
    local ok, fits = pcall(lib.RequireContract, CONTRACT)
    return ok and fits and lib or nil
end

function ns.HaveQuestieDB() return QDB() ~= nil end

-- stored as "return { ... }" source, decoded on first use (as MeioQuests' Data.lua)
local function Decode(value)
    if type(value) == "table" then return value end
    if type(value) ~= "string" then return nil end
    local chunk = loadstring(value)
    local ok, t = pcall(chunk or error)
    return ok and type(t) == "table" and t or nil
end

local function AreaToMap(lib)
    local get = type(lib.Support) == "table" and lib.Support.Get
    local ok, zone = pcall(get or error, "ZoneDB")
    local private = ok and type(zone) == "table" and zone.private
    if type(private) ~= "table" then return nil end
    local t = {}
    for k, v in pairs(Decode(private.areaIdToUiMapId) or {}) do t[k] = v end
    for k, v in pairs(Decode(private.areaIdToUiMapIdOverride) or {}) do t[k] = v end
    return t
end

local function CacheKey()
    local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local ok, version = pcall(get, "QuestieDB", "Version")
    return (ok and version or "?") .. ":" .. (GetLocale and GetLocale() or "?")
end

local function Mine(side)
    if not side or side == "" then return false end
    local faction = UnitFactionGroup("player")
    return side == "AH" or (side == "A" and faction == "Alliance")
        or (side == "H" and faction == "Horde")
end

local function Read(entity, id, key)
    local ok, v = pcall(entity.Get, id, key)
    return ok and v or nil
end

-- one rare's spawns as { mapID, x 0-1, y 0-1 }; dungeon (-1) spots skipped
local function Spots(raw, areaToMap)
    local out = {}
    for areaID, list in pairs(type(raw) == "table" and raw or {}) do
        local mapID = areaToMap[areaID]
        for _, s in ipairs(mapID and type(list) == "table" and list or {}) do
            local x, y = tonumber(s[1]), tonumber(s[2])
            if x and y and x >= 0 and y >= 0 then
                local near
                for _, o in ipairs(out) do
                    if o[1] == mapID and math.abs(o[2] - x / 100) < MERGE
                        and math.abs(o[3] - y / 100) < MERGE then
                        near = true
                        break
                    end
                end
                if not near then out[#out + 1] = { mapID, x / 100, y / 100 } end
            end
        end
    end
    return out
end

local function Index()
    spotsByMap = {}
    for _, r in ipairs(spawns or {}) do
        local rec = { name = r.name, kind = r.kind, npcID = r.npcID, minLevel = r.minLevel,
            maxLevel = r.maxLevel, spawn = true }
        for _, s in ipairs(r.spots) do
            local list = spotsByMap[s[1]] or {}
            spotsByMap[s[1]] = list
            list[#list + 1] = { rec = rec, mapID = s[1], x = s[2], y = s[3], times = {},
                who = {}, spawn = true }
        end
    end
end

local function Finish(list)
    spawns = list
    ns.db.spawnCache = { key = CacheKey(), list = list }
    Index()
    ns.Changed()
end

-- the whole pass, yielding every PER_FRAME NPCs
local function Scan(lib)
    local Npc = lib.Npc
    local areaToMap = AreaToMap(lib)
    if not (Npc and Npc.GetAllIds and Npc.Get and areaToMap) then return Finish({}) end
    local ok, ids = pcall(Npc.GetAllIds)
    if not ok or type(ids) ~= "table" then return Finish({}) end
    local list = {}
    for i = 1, #ids do
        local id = ids[i]
        local kind = RANK[Read(Npc, id, "rank")]
        if kind and not Mine(Read(Npc, id, "friendlyToFaction")) then
            local name = Read(Npc, id, "name")
            local spots = name and Spots(Read(Npc, id, "spawns"), areaToMap) or {}
            if #spots > 0 then
                list[#list + 1] = { npcID = id, name = name, kind = kind, spots = spots,
                    minLevel = Read(Npc, id, "minLevel"), maxLevel = Read(Npc, id, "maxLevel") }
            end
        end
        if i % PER_FRAME == 0 then coroutine.yield() end
    end
    Finish(list)
end

local runner = CreateFrame("Frame")
function ns.ScanSpawns(now)
    if spawns or scanning or not ns.db.spawns then return end
    local lib = QDB()
    if not lib then return end
    local cache = ns.db.spawnCache
    if cache and cache.key == CacheKey() and type(cache.list) == "table" then
        spawns = cache.list
        Index()
        return ns.Changed()
    end
    local co = coroutine.create(Scan)
    scanning = co
    local function Step()
        local ok, err = coroutine.resume(co, lib)
        if not ok then
            runner:SetScript("OnUpdate", nil)
            scanning = nil
            spawns = {}
            Index()
            return geterrorhandler()(err)
        end
        if coroutine.status(co) == "dead" then
            runner:SetScript("OnUpdate", nil)
            scanning = nil
        end
    end
    if now then
        while scanning do Step() end
    else
        runner:SetScript("OnUpdate", Step)
    end
end

-- pins for rares not seen (on this character, or any with "all") and not ignored, on one
-- map, or every map when mapID is nil
function ns.SpawnSpots(mapID)
    if not (ns.db.spawns and spotsByMap) then return {} end
    local seen = {}
    for _, rec in ipairs(ns.Records()) do
        if rec.npcID then seen[rec.npcID] = true end
        if rec.name then seen[rec.name] = true end
    end
    local out = {}
    local function Add(list)
        for _, spot in ipairs(list) do
            local rec = spot.rec
            if not (seen[rec.npcID] or seen[rec.name] or ns.IsIgnored(rec.name)) then
                out[#out + 1] = spot
            end
        end
    end
    if mapID then
        Add(spotsByMap[mapID] or {})
    else
        for _, list in pairs(spotsByMap) do Add(list) end
    end
    return out
end

-- how many rares QuestieDB knows (nil while not scanned or without it)
function ns.SpawnCount() return spawns and #spawns or nil end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    -- after login's own work; the scan spreads over frames anyway
    C_Timer.After(5, function() ns.ScanSpawns() end)
end)
