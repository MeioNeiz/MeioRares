-- MeioRares: alert (sound, a line in the middle of the screen, a target button) when a rare
-- or rare elite shows on a nameplate, as target or mouseover, or as a rare/treasure marker
-- on the minimap; and remember where and when each was seen, per character (other
-- characters' records are mirrored account-wide for the "all characters" view).
--
-- No shipped database: the client holds no rare data, so the list is only what you saw.
-- In instances Forever can hand out secret values (GUIDs, names): anything secret is
-- treated as unknown instead of compared.
local ADDON, ns = ...

local ALERT_AGAIN = 300 -- seconds before the same rare alerts again
local SIGHTING_GAP = 120 -- seen again within this, same map: the same sighting
local KEEP_SIGHTINGS = 20

local DEFAULTS = { enabled = true, sound = true, chat = true, treasures = true, flash = true,
    pins = true, spawns = false, all = false, range = false }
-- Forever's classic world has no vignettes: rares show only through enemy nameplates, as
-- far as nameplateMaxDistance (41 by default). RareScanner's author says Forever takes 80;
-- the client clamps a bigger value, so we read it back.
local FAR = 80

local db, char
local me -- "Name-Realm"
local alerted = {} -- key -> GetTime() of the last alert (session only)

local function Say(msg) print("|cffb090ffMeioRares:|r " .. msg) end
ns.Say = Say

-- a secret value (Forever, instances and some combat) is unknown to us
local function Plain(v)
    if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
    return v
end
ns.Plain = Plain

-- records or ignores changed: the list and the pins redraw
function ns.Changed()
    if ns.RefreshList then ns.RefreshList() end
    if ns.RefreshPins then ns.RefreshPins() end
end

local function Call(fn, ...)
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    return Plain(a), Plain(b), Plain(c)
end

------------------------------------------------------------------------------- words

ns.KIND = {
    rare = { label = "Rare", color = "c7c7cf" },
    rareelite = { label = "Rare elite", color = "ffcc33" },
    treasure = { label = "Treasure", color = "e6a35c" },
}

function ns.Colored(rec)
    local k = ns.KIND[rec.kind] or ns.KIND.rare
    return "|cff" .. k.color .. rec.name .. "|r"
end

function ns.Coords(x, y)
    if not x or not y then return nil end
    return ("%.1f, %.1f"):format(x * 100, y * 100)
end

-- "Thandol Span, Arathi Highlands 34.5, 56.2" (no coords in instances)
function ns.Place(s)
    if not s then return "" end
    local zone = s.zone or ""
    if s.subZone and s.subZone ~= "" and s.subZone ~= zone then
        zone = s.subZone .. ", " .. zone
    end
    local c = ns.Coords(s.x, s.y)
    return c and (zone .. " " .. c) or zone
end

function ns.Ago(t)
    local d = time() - (t or 0)
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. " min ago" end
    if d < 86400 then return math.floor(d / 3600) .. " h ago" end
    local days = math.floor(d / 86400)
    return days == 1 and "yesterday" or (days .. " days ago")
end

function ns.Times(n) return n == 1 and "once" or (n .. " times") end

------------------------------------------------------------------------------- where

-- player's map, position and zone names; position nil in instances
function ns.Where()
    local mapID = Call(C_Map.GetBestMapForUnit, "player")
    local x, y
    if mapID and C_Map.GetPlayerMapPosition then
        local pos = Call(C_Map.GetPlayerMapPosition, mapID, "player")
        if pos and pos.GetXY then x, y = Call(pos.GetXY, pos) end
        if x == 0 and y == 0 then x, y = nil, nil end
    end
    local info = mapID and Call(C_Map.GetMapInfo, mapID)
    local zone = info and info.name or Call(GetRealZoneText) or ""
    return { mapID = mapID, x = x, y = y, zone = zone, subZone = Call(GetSubZoneText) }
end

-- "Creature-0-server-instance-zone-npcID-spawn": npcID (also Vehicle); nil for others
local function NpcID(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

------------------------------------------------------------------------------- records

-- r: name, kind, npcID, level, dead, x/y (vignette position), source
function ns.Seen(r)
    if not char or not r.name then return end
    local key = r.key or (r.npcID and ("npc:" .. r.npcID)) or ("name:" .. r.name)
    local now = time()
    local where = ns.Where()
    if r.x and r.y then where.x, where.y = r.x, r.y end

    local rec = char.seen[key]
    if not rec then
        rec = { first = now, count = 0, sightings = {} }
        char.seen[key] = rec
    end
    rec.name, rec.kind, rec.npcID = r.name, r.kind, r.npcID or rec.npcID
    rec.level = r.level or rec.level

    local last = rec.sightings[#rec.sightings]
    local again = last and now - last.t <= SIGHTING_GAP and last.mapID == where.mapID
    if again then
        if not last.x and where.x then last.x, last.y = where.x, where.y end
    else
        rec.count = rec.count + 1
        table.insert(rec.sightings, { t = now, mapID = where.mapID, zone = where.zone,
            subZone = where.subZone, x = where.x, y = where.y })
        while #rec.sightings > KEEP_SIGHTINGS do table.remove(rec.sightings, 1) end
    end
    rec.last = now
    if r.dead then rec.lastDead = now end
    ns.Changed()

    if r.dead or not db.enabled or ns.IsIgnored(rec.name) then return end
    if r.kind == "treasure" and not db.treasures then return end
    local t = GetTime()
    if alerted[key] and t - alerted[key] < ALERT_AGAIN then return end
    alerted[key] = t
    ns.Alert(rec, rec.sightings[#rec.sightings])
    ns.RangeHint()
    if db.chat then
        local s = ns.Colored(rec) .. " (" .. ns.KIND[rec.kind].label:lower()
            .. (rec.level and rec.level > 0 and (", " .. rec.level) or "") .. ") - "
            .. ns.Place(rec.sightings[#rec.sightings])
        if rec.count > 1 then s = s .. " - seen " .. ns.Times(rec.count) end
        Say(s)
    end
end

------------------------------------------------------------------------------- range

function ns.Reach() return tonumber(Call(GetCVar, "nameplateMaxDistance")) end
local function PlatesOn() return Call(GetCVar, "nameplateShowEnemies") == "1" end

local rangePending
-- CVars change only out of combat; what they were before is kept so off puts them back
function ns.ApplyRange()
    if InCombatLockdown() then rangePending = true return end
    rangePending = nil
    if db.range then
        db.rangeWas = db.rangeWas or { show = Call(GetCVar, "nameplateShowEnemies"),
            dist = Call(GetCVar, "nameplateMaxDistance") }
        pcall(SetCVar, "nameplateShowEnemies", "1")
        if (ns.Reach() or 0) < FAR then pcall(SetCVar, "nameplateMaxDistance", tostring(FAR)) end
    elseif db.rangeWas then
        if db.rangeWas.show then pcall(SetCVar, "nameplateShowEnemies", db.rangeWas.show) end
        if db.rangeWas.dist then pcall(SetCVar, "nameplateMaxDistance", db.rangeWas.dist) end
        db.rangeWas = nil
    end
end

function ns.RangeWords()
    if not PlatesOn() then return "enemy nameplates off: only what you target or mouse over" end
    return "up to " .. (ns.Reach() or "?") .. " yards"
end

-- once ever, with the first alert: say how to see rares from further away
function ns.RangeHint()
    if db.range or db.rangeHint then return end
    db.rangeHint = true
    if PlatesOn() and (ns.Reach() or 0) >= FAR then return end
    Say("rares show through enemy nameplates, now " .. ns.RangeWords() .. ". "
        .. "|cffffd100/rares range on|r to see them from up to " .. FAR .. " yards")
end

------------------------------------------------------------------------------- ignore

-- account-wide, by name: a rare you never want is the same on every character, and in
-- instances (secret GUIDs) the name is all we have
function ns.IsIgnored(name)
    return name and db.ignored[name:lower()] ~= nil
end

-- lower() folds ASCII only: a name typed in lowercase Cyrillic would miss the unit's own
local function SameName(a, b)
    if strcmputf8i then return strcmputf8i(a, b) == 0 end
    return a:lower() == b:lower()
end

-- name as typed or from a record; stored with its own spelling for the list
function ns.SetIgnored(name, on)
    if not name or name == "" then return end
    local known
    for _, ignored in pairs(db.ignored) do
        if SameName(ignored, name) then known = ignored break end
    end
    if not known then
        for _, rec in pairs(char.seen) do
            if rec.name and SameName(rec.name, name) then known = rec.name break end
        end
    end
    name = known or name
    db.ignored[name:lower()] = on and name or nil
    ns.Changed()
    return name
end

function ns.IgnoredNames()
    local t = {}
    for _, name in pairs(db.ignored) do t[#t + 1] = name end
    table.sort(t)
    return t
end

------------------------------------------------------------------------------- characters

-- this character's records, readable from the others: refreshed at login and logout (the
-- per-character table can be replaced, e.g. by a fresh SavedVariables file)
local function Mirror()
    if not me then
        local name, realm = Plain(UnitName("player")), Plain(GetRealmName())
        if name and realm then me = name .. "-" .. realm end
    end
    if not (db and char and me) then return end
    local _, class = UnitClass("player")
    local mine = db.chars[me] or {}
    db.chars[me] = mine
    mine.name, mine.realm = UnitName("player"), GetRealmName()
    mine.class = Plain(class) or mine.class
    mine.seen, mine.last = char.seen, time()
end

-- "Name" in class colour; "Name-Realm" when not this realm
function ns.WhoName(key)
    local c = db.chars[key]
    local text = c and c.name or (key or "?"):match("^[^-]+") or "?"
    if c and c.realm and c.realm ~= GetRealmName() then text = text .. "-" .. c.realm end
    local color = c and c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
    return color and color.colorStr and ("|c" .. color.colorStr .. text .. "|r") or text
end

function ns.IsMe(key) return key == me end

-- one record per rare over every character: counts added, first/last widest, sightings of
-- all in time order with who saw each; stored records are not touched
local function Merged()
    local by, chars = {}, {}
    local function Add(who, seen)
        for key, rec in pairs(seen or {}) do
            local m = by[key]
            if not m then
                m = { key = key, count = 0, sightings = {}, who = {} }
                by[key] = m
            end
            if not m.last or (rec.last or 0) >= m.last then
                m.name, m.kind, m.level = rec.name, rec.kind, rec.level or m.level
            end
            m.npcID = m.npcID or rec.npcID
            m.first = math.min(m.first or rec.first or 0, rec.first or m.first or 0)
            m.last = math.max(m.last or 0, rec.last or 0)
            if rec.lastDead then m.lastDead = math.max(m.lastDead or 0, rec.lastDead) end
            m.count = m.count + (rec.count or 0)
            m.looted = (m.looted or 0) + (rec.looted or 0)
            for id, item in pairs(rec.loot or {}) do
                m.loot = m.loot or {}
                local have = m.loot[id]
                if have then
                    have.n = have.n + item.n
                else
                    m.loot[id] = { n = item.n, link = item.link, q = item.q }
                end
            end
            m.who[#m.who + 1] = who
            for _, s in ipairs(rec.sightings or {}) do
                m.sightings[#m.sightings + 1] = { t = s.t, mapID = s.mapID, zone = s.zone,
                    subZone = s.subZone, x = s.x, y = s.y, who = who }
            end
            chars[who] = true
        end
    end
    Add(me, char.seen)
    for key, c in pairs(db.chars) do
        if key ~= me then Add(key, c.seen) end
    end
    local list, n = {}, 0
    for _, m in pairs(by) do
        if m.name then
            table.sort(m.sightings, function(a, b) return (a.t or 0) < (b.t or 0) end)
            list[#list + 1] = m
        end
    end
    for _ in pairs(chars) do n = n + 1 end
    return list, n
end

-- every rare seen on this character (or on all of them with db.all), newest first; second
-- value: how many characters that covers
function ns.Records()
    local list, nChars = {}, 1
    if db and db.all then
        list, nChars = Merged()
    else
        for key, rec in pairs(char and char.seen or {}) do
            rec.key = key
            list[#list + 1] = rec
        end
    end
    table.sort(list, function(a, b)
        if (a.last or 0) ~= (b.last or 0) then return (a.last or 0) > (b.last or 0) end
        return a.name < b.name
    end)
    return list, nChars
end

------------------------------------------------------------------------------- sources

local RARE = { rare = true, rareelite = true }

function ns.CheckUnit(unit)
    if not Call(UnitExists, unit) then return end
    local class = Call(UnitClassification, unit)
    if not RARE[class] then return end
    if Call(UnitIsPlayer, unit) or Call(UnitPlayerControlled, unit) then return end
    local name = Call(UnitName, unit)
    if not name then return end
    local level = Call(UnitLevel, unit)
    ns.Seen({ name = name, kind = class, npcID = NpcID(Call(UnitGUID, unit)),
        level = level and level > 0 and level or nil, dead = Call(UnitIsDead, unit),
        source = unit:match("^nameplate") and "nameplate" or unit })
end

-- minimap markers: VignetteKill / VignetteKillElite for rares, *Loot* / treasure for chests
local function VignetteKind(atlas)
    atlas = (atlas or ""):lower()
    if atlas:find("vignettekillboss") then return nil end
    if atlas:find("vignettekillelite") then return "rareelite" end
    if atlas:find("vignettekill") then return "rare" end
    if atlas:find("loot") or atlas:find("treasure") or atlas:find("chest") then
        return "treasure"
    end
end
ns.VignetteKind = VignetteKind

function ns.ScanVignettes()
    local V = C_VignetteInfo
    if not (V and V.GetVignettes and V.GetVignetteInfo) then return end
    local mapID = Call(C_Map.GetBestMapForUnit, "player")
    for _, guid in ipairs(Call(V.GetVignettes) or {}) do
        local info = Call(V.GetVignetteInfo, guid)
        local kind = info and VignetteKind(Plain(info.atlasName))
        local name = info and Plain(info.name)
        if kind and name and not Plain(info.isDead) and Plain(info.onMinimap) ~= false then
            local x, y
            if mapID and V.GetVignettePosition then
                local pos = Call(V.GetVignettePosition, guid, mapID)
                if pos and pos.GetXY then x, y = Call(pos.GetXY, pos) end
            end
            local npcID = NpcID(Plain(info.objectGUID))
            local key = kind == "treasure" and ("treasure:" .. name .. ":" .. (mapID or 0))
            ns.Seen({ key = key, name = name, kind = kind, npcID = npcID, x = x, y = y,
                source = "minimap" })
        end
    end
end

------------------------------------------------------------------------------- setup

local function Init()
    MeioRaresDB = MeioRaresDB or {}
    db = MeioRaresDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    db.ignored = db.ignored or {}
    db.chars = db.chars or {}
    MeioRaresCharDB = MeioRaresCharDB or {}
    char = MeioRaresCharDB
    char.seen = char.seen or {}
    ns.db, ns.char = db, char
    local name, realm = UnitName("player"), GetRealmName()
    if Plain(name) and Plain(realm) then me = name .. "-" .. realm end
end

function ns.Clear()
    wipe(char.seen)
    wipe(alerted)
    ns.Changed()
end

------------------------------------------------------------------------------- commands

local function OnOff(v) return v and "|cff80ff80on|r" or "|cffff8080off|r" end
local function Cmd(text) return "|cffffd100" .. text .. "|r" end

ns.TOGGLES = {
    enabled = "Alert when a rare shows up",
    sound = "Play a sound with the alert",
    chat = "Say in chat where it was",
    treasures = "Alert for treasure on the minimap too",
    flash = "Flash the game in the taskbar",
    pins = "Pin where you saw them on the world map and minimap",
    spawns = "Pin where rares you have not seen yet spawn (from QuestieDB), faded",
    all = "Show rares your other characters saw too, in the list and on the map",
    range = "Turn on enemy nameplates as far as they reach, so rares show from further away",
}
local TOGGLE_ORDER = { "enabled", "sound", "chat", "treasures", "flash", "range", "pins",
    "spawns", "all" }
local WORD = { enabled = "alerts" } -- /rares alerts on|off

local function Help()
    Say("alert when a rare shows up, and remember where you saw each one")
    local function Line(cmd, text) print("  " .. Cmd(cmd) .. " - " .. text) end
    Line("/rares", "the rares you have seen and where")
    for _, key in ipairs(TOGGLE_ORDER) do
        Line("/rares " .. (WORD[key] or key) .. " on||off",
            ns.TOGGLES[key]:lower() .. " (now " .. OnOff(db[key])
            .. (key == "range" and ("; " .. ns.RangeWords()) or "")
            .. (key == "spawns" and not ns.HaveQuestieDB() and "; needs QuestieDB" or "") .. ")")
    end
    Line("/rares ignore <name>", "no more alerts for that rare; still remembered "
        .. "(right-click it in the list)")
    Line("/rares unignore <name>", "alert for it again")
    Line("/rares ignored", "list the rares you ignore")
    Line("/rares test", "show a test alert (drag it to move it)")
    Line("/rares reset", "put the alert and the list back where they start")
    Line("/rares clear", "forget every rare seen on this character")
    print("  Settings: Esc > Options > AddOns > MeioRares (" .. Cmd("/rares settings") .. ")")
end

local function ToggleFor(word)
    for _, key in ipairs(TOGGLE_ORDER) do
        if word == (WORD[key] or key) then return key end
    end
end

SLASH_MEIORARES1 = "/rares"
SLASH_MEIORARES2 = "/meiorares"
SlashCmdList.MEIORARES = function(msg)
    local cmd, raw = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    local arg = raw:lower()
    local key = ToggleFor(cmd)
    if cmd == "" then
        ns.ToggleList()
    elseif cmd == "ignore" or cmd == "unignore" then
        if raw == "" then
            Say(Cmd("/rares " .. cmd .. " <name>") .. " needs the rare's name")
            return
        end
        local name = ns.SetIgnored(raw, cmd == "ignore")
        Say(cmd == "ignore" and ("no more alerts for " .. name .. " (" .. Cmd("/rares unignore "
            .. name) .. " to undo)") or ("alerts for " .. name .. " again"))
    elseif cmd == "ignored" then
        local names = ns.IgnoredNames()
        Say(#names == 0 and "you ignore no rares" or ("ignored: " .. table.concat(names, ", ")))
    elseif key and (arg == "on" or arg == "off") then
        db[key] = arg == "on"
        if key == "range" then ns.ApplyRange() end
        Say(ns.TOGGLES[key]:lower() .. " " .. OnOff(db[key])
            .. (key == "range" and (" (" .. (rangePending and "after this fight"
            or ns.RangeWords()) .. ")") or ""))
        if key == "spawns" then ns.ScanSpawns() end
        if key == "pins" or key == "all" or key == "spawns" then ns.Changed() end
    elseif cmd == "test" then
        ns.TestAlert()
    elseif cmd == "reset" then
        ns.ResetPosition()
        ns.ResetListPosition()
        Say("the alert and the list are back where they start")
    elseif cmd == "clear" then
        ns.Clear()
        Say("forgot every rare seen on this character")
    elseif cmd == "settings" or cmd == "options" then
        if not ns.OpenSettings() then Help() end
    elseif cmd == "help" or cmd == "?" then
        Help()
    elseif key then
        Say(('"%s" needs on or off'):format(cmd))
        Help()
    else
        Say(('unknown command "%s"'):format(cmd))
        Help()
    end
end

function MeioRares_OnAddonCompartmentClick() ns.ToggleList() end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("NAME_PLATE_UNIT_ADDED")
f:RegisterEvent("PLAYER_TARGET_CHANGED")
f:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
-- vignette events are in the client's API list; unproven on Forever's classic world
pcall(f.RegisterEvent, f, "VIGNETTES_UPDATED")
pcall(f.RegisterEvent, f, "VIGNETTE_MINIMAP_UPDATED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then Init() end
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" or event == "PLAYER_LOGOUT" then
        Mirror()
        -- nameplateMaxDistance is saved per character: an alt starts at 41 again
        if event == "PLAYER_LOGIN" and db.range then ns.ApplyRange() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if rangePending then ns.ApplyRange() end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        ns.CheckUnit(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        ns.CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        ns.CheckUnit("mouseover")
    else
        ns.ScanVignettes()
    end
end)
