-- What each rare dropped: when you loot a corpse whose NPC is a rare you have seen, its items
-- go on that rare's record (rec.looted corpses, rec.loot[itemID] = { link, q, n corpses }).
-- Each corpse counts once, however often its loot window opens.
local _, ns = ...

local KEEP_ITEMS = 40

local looted = {} -- corpse GUID -> true (session only)

local function NpcID(guid)
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

local function ItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- the rare's record on this character; a secret corpse GUID (instances) is skipped
local function RecordFor(guid)
    local seen = ns.char and ns.char.seen
    if not seen then return nil end
    local npcID = guid and NpcID(guid)
    if npcID and seen["npc:" .. npcID] then return seen["npc:" .. npcID] end
end

local function Add(rec, items)
    rec.loot = rec.loot or {}
    rec.looted = (rec.looted or 0) + 1
    for id, item in pairs(items) do
        local have = rec.loot[id]
        if have then
            have.n, have.link, have.q = have.n + 1, item.link, item.q or have.q
        else
            rec.loot[id] = { n = 1, link = item.link, q = item.q }
        end
    end
    local n, rarest, rarestID = 0, nil, nil
    for id, item in pairs(rec.loot) do
        n = n + 1
        if not rarest or item.n < rarest.n then rarest, rarestID = item, id end
    end
    if n > KEEP_ITEMS then rec.loot[rarestID] = nil end
end

function ns.ReadLoot()
    if not (GetNumLootItems and GetLootSourceInfo) then return end
    local corpses = {}
    for slot = 1, GetNumLootItems() do
        local link = ns.Plain(GetLootSlotLink(slot))
        local id = ItemID(link)
        local q = GetLootSlotInfo and select(5, GetLootSlotInfo(slot))
        local src = { GetLootSourceInfo(slot) }
        for i = 1, #src, 2 do
            local guid = ns.Plain(src[i])
            if type(guid) == "string" and not looted[guid] then
                corpses[guid] = corpses[guid] or {}
                if id then corpses[guid][id] = { link = link, q = ns.Plain(q) } end
            end
        end
    end
    local changed
    for guid, items in pairs(corpses) do
        looted[guid] = true
        local rec = RecordFor(guid)
        if rec then
            Add(rec, items)
            changed = true
        end
    end
    if changed then ns.Changed() end
end

-- items of a record (own or merged), most often first: { link, q, n }
function ns.LootList(rec)
    local list = {}
    for id, item in pairs(rec.loot or {}) do
        list[#list + 1] = { id = id, link = item.link, q = item.q or 1, n = item.n }
    end
    table.sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        if a.q ~= b.q then return a.q > b.q end
        return a.id < b.id
    end)
    return list
end

local f = CreateFrame("Frame")
pcall(f.RegisterEvent, f, "LOOT_READY")
f:RegisterEvent("LOOT_OPENED")
f:SetScript("OnEvent", function()
    if not ns.db then return end
    local ok, err = pcall(ns.ReadLoot)
    if not ok then geterrorhandler()(err) end
end)
