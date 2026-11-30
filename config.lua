-- =========================================================================
-- NOPIXEL 5.0 (NOPIXEL V) INVENTORY - CORE CONFIGURATION
-- =========================================================================
-- Modular configuration files located in 'config/' directory:
--  - config/configCraft.lua    : Crafting bench recipes and weapon attachment recipes
--  - config/configVending.lua  : Vending machines, dumpsters/trash bins, and item lists
--  - config/configBackpack.lua : Portable backpack/container (Inception) models & restrictions
--  - config/configDecay.lua    : Item spoilage/decay timers and transform settings
--  - config/configClothing.lua : Live ped clothing and accessories synchronization
--  - config/configVehicles.lua : Vehicle class trunk/glovebox capacities and ammo limits
-- =========================================================================

Config = Config or {}

-- -------------------------------------------------------------------------
-- 0. LOCALE / LANGUAGE SELECTION
-- -------------------------------------------------------------------------
-- 'en' : English (locales/en.lua)
-- 'tr' : Turkish (locales/tr.lua)
-- Server locale can be set here or via server.cfg ('setr qb_locale "en"')
Config.Locale = 'en'

-- -------------------------------------------------------------------------
-- 1. BASIC PLAYER INVENTORY LIMITS
-- -------------------------------------------------------------------------
Config.MaxInventoryWeight = 250000 -- Maximum weight player can carry in grams (250000 = 250 kg)
Config.MaxInventorySlots = 40      -- Total inventory slots (1-20 Pockets, 21-40 Backpack)

-- -------------------------------------------------------------------------
-- 2. KEYBINDS & CONTROLS
-- -------------------------------------------------------------------------
Config.OpenKey = 'F2'              -- Default inventory keybind (Can be changed in GTA Key Mapping settings)
Config.HotbarKey = 'Z'             -- Quick slot (1-5) HUD toggle keybind

-- -------------------------------------------------------------------------
-- 3. NOPIXEL 5.0 VISUAL & UI SETTINGS
-- -------------------------------------------------------------------------
Config.DefaultViewMode = 'auto'    -- 'auto' (Full Stash if secondary inventory exists, else Quick Stash), 'full' or 'quick'
Config.EnableSoundFX = true        -- Web Audio API procedural sound engine (Zipper, cloth, click, metal, paper)
Config.EnableScreenBlur = true     -- Background screen blur effect while inventory is open
Config.EnableDurabilityBars = true -- Colored durability and freshness bars on slots (Green > Yellow > Red)
Config.DefaultScale = '1.0'        -- Default UI scale ('0.9' = 90%, '1.0' = 100%, '1.1' = 110%)

-- -------------------------------------------------------------------------
-- 4. DROPPED ITEMS & MARKERS (DROPS & GROUND)
-- -------------------------------------------------------------------------
Config.CleanupDropTime = 15 * 60   -- Deletion timer for untouched ground drops (Seconds, 15 minutes)
Config.MaxDropViewDistance = 12.5  -- Maximum distance to render ground drop markers
Config.UseItemDrop = false         -- If true, spawns a 3D world prop model instead of a marker
Config.ItemDropObject = `prop_nigel_bag_pickup` -- 3D world model when UseItemDrop is enabled

-- Ground Marker Appearance
Config.DropMarker = {
    type = 2,                      -- Marker type (2 = Upside-down arrow)
    color = { r = 241, g = 196, b = 15, a = 180 }, -- NoPixel 5.0 gold accent color
    bobUpAndDown = true,           -- Bob up and down floating animation
    rotate = true                  -- Rotate animation
}

-- -------------------------------------------------------------------------
-- 5. DEFAULT STASH CAPACITY
-- -------------------------------------------------------------------------
Config.DefaultStash = {
    maxweight = 1000000,           -- Standard stash weight capacity (1000 kg)
    slots = 50                     -- Standard stash slot count
}

-- -------------------------------------------------------------------------
-- 6. PLAYER SEARCH / ROBBERY SETTINGS
-- -------------------------------------------------------------------------
Config.Steal = {
    MaxDistance = 2.5,             -- Maximum distance required to search/rob a player
    RequireHandsUp = true          -- Requires target player to have hands up, be cuffed, or incapacitated
}

-- -------------------------------------------------------------------------
-- 7. DISCORD LOG SYSTEM & WEBHOOK CONFIGURATION
-- -------------------------------------------------------------------------
Config.Logs = {
    Enabled = true,                -- Logging system active / inactive
    ConsoleLogs = false,           -- Print logs to server console?
    BotName = "NoPixel 5.0 Inventory Logs",
    BotAvatar = "https://i.imgur.com/4A2nKsp.png",
    
    -- Enter your Discord Webhook URLs for each corresponding category
    Webhooks = {
        ['default']   = "",        -- General / fallback webhook channel
        ['drop']      = "",        -- Drop item to ground / pickup operations
        ['stash']     = "",        -- Custom stash operations
        ['trunk']     = "",        -- Vehicle trunk operations
        ['glovebox']  = "",        -- Vehicle glovebox operations
        ['give']      = "",        -- Player-to-player item transfers
        ['rob']       = "",        -- Player search / robbery logs
        ['shop']      = "",        -- Shop and vendor purchases
        ['craft']     = "",        -- Item and weapon attachment crafting
        ['weapons']   = "",        -- Weapon drawing / ammo actions
        ['exploit']   = "",        -- Cheat, dupe, invalid amount, and exploit alarms
    },
    
    -- Discord Embed Colors (Decimal codes)
    Colors = {
        ['default']  = 16777215,   -- White
        ['drop']     = 15158332,   -- Orange
        ['stash']    = 3447003,    -- Blue
        ['trunk']    = 15844367,   -- Gold
        ['glovebox'] = 10181046,   -- Purple
        ['give']     = 3066993,    -- Green
        ['rob']      = 12390624,   -- Dark Red
        ['shop']     = 5763719,    -- Emerald Green
        ['craft']    = 15105570,   -- Dark Orange
        ['weapons']  = 2067276,    -- Navy Blue
        ['exploit']  = 16711680,   -- Bright Red (Alert)
    }
}

-- -------------------------------------------------------------------------
-- 8. ITEM RARITY & CONTRABAND TIERS (NOPIXEL 5.0)
-- -------------------------------------------------------------------------
Config.EnableRarity = true
Config.RarityTiers = {
    contraband = {
        "weed_brick", "weed_baggy", "coke_brick", "coke_baggy", "meth", "oxy",
        "markedbills", "thermite", "trojan_usb", "security_card_01", "security_card_02",
        "weapon_microsmg", "weapon_smg", "weapon_assaultrifle", "weapon_heavysniper",
        "heavyarmor"
    },
    legendary = {
        "goldbar", "diamond", "rolex", "diamond_ring", "weapon_heavypistol"
    },
    rare = {
        "armor", "drill", "electronickit", "lockpick", "advancedlockpick",
        "weapon_combatpistol", "weapon_pistol50", "radio"
    }
}

-- -------------------------------------------------------------------------
-- 9. PROTECTED SEARCH & PAT-DOWN RESTRICTIONS (FRISK & SEARCH)
-- -------------------------------------------------------------------------
Config.Robbery = {
    requireRestrained = true,     -- Target must be restrained (cuffed, dead, or hands up) to be searched
    enableFrisk = true,           -- Enables quick pat-down /frisk command and interaction
    friskDistance = 2.0,          -- Maximum distance for frisk
    friskDuration = 3000          -- Frisk duration (Milliseconds)
}
