-- Options panel: Esc > Options > AddOns > MeioRares, or /rares settings.
local _, ns = ...

local category, layout

-- short: longer names are cut off in the panel; the tooltip has the full words
local LABEL = { enabled = "Alert for rares", sound = "Sound", chat = "Chat line",
    treasures = "Treasure too", flash = "Flash taskbar", pins = "Map pins",
    all = "All characters", range = "Far nameplates",
    spawns = "Spawn points" }

local function Checkbox(key, tip)
    local setting = Settings.RegisterAddOnSetting(category, "MEIORARES_" .. key:upper(), key,
        ns.db, Settings.VarType.Boolean, LABEL[key], ns.db[key])
    Settings.CreateCheckbox(category, setting, tip)
    if setting.SetValueChangedCallback then
        setting:SetValueChangedCallback(function()
            if key == "range" then ns.ApplyRange() end
            if key == "spawns" then ns.ScanSpawns() end
            ns.Changed()
        end)
    end
end

local function Register()
    if category or not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
    category, layout = Settings.RegisterVerticalLayoutCategory("MeioRares")
    Checkbox("enabled", "A line in the middle of the screen and a Target button when a rare "
        .. "or rare elite shows on a nameplate, as your target or mouseover, or on the "
        .. "minimap. Rares are still remembered when this is off. /rares alerts on||off")
    if CreateSettingsListSectionHeaderInitializer then
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Alert",
            "The same rare alerts again after 5 minutes at most."))
    end
    Checkbox("sound", "The raid warning sound with each alert. /rares sound on||off")
    Checkbox("chat", "One chat line with the rare's name, level and where it was. "
        .. "/rares chat on||off")
    Checkbox("treasures", "Also alert for treasure chests marked on the minimap. "
        .. "/rares treasures on||off")
    Checkbox("flash", "Flash the game's taskbar icon when a rare shows up while you are in "
        .. "another window. /rares flash on||off")
    Checkbox("range", "Rares show only through enemy nameplates, as far as they reach (41 "
        .. "yards by default). On: enemy nameplates on, out to 80 yards; off puts back what "
        .. "you had. /rares range on||off")
    if CreateSettingsListSectionHeaderInitializer then
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("List and map"))
    end
    Checkbox("pins", "A pin on the world map and the minimap at each place you saw a rare; "
        .. "hover it for when. Ignored rares get none. /rares pins on||off")
    Checkbox("spawns", "Smaller faded pins where rares you have not seen yet spawn, from "
        .. "QuestieDB (comes with Questie). Shown while Map pins is on. /rares spawns on||off")
    Checkbox("all", "The list and the map pins show rares your other characters saw too. A "
        .. "character's rares show once it has logged in with MeioRares. /rares all on||off")
    if CreateSettingsButtonInitializer then
        layout:AddInitializer(CreateSettingsButtonInitializer("Test alert", "Test",
            function() ns.TestAlert() end, "Show a test alert; drag it to move it "
            .. "(/rares test).", true))
        layout:AddInitializer(CreateSettingsButtonInitializer("Positions",
            "Reset", function()
                ns.ResetPosition()
                ns.ResetListPosition()
            end, "Put the alert back in the middle and the list back in the centre "
            .. "(/rares reset).", true))
        layout:AddInitializer(CreateSettingsButtonInitializer("Rares seen", "Open",
            function() ns.ToggleList() end, "Every rare you have seen and where "
            .. "(/rares).", true))
    end
    Settings.RegisterAddOnCategory(category)
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    local ok, err = pcall(Register)
    if not ok then geterrorhandler()(err) end
end)

function ns.OpenSettings()
    if not category then return false end
    Settings.OpenToCategory(category:GetID())
    return true
end
