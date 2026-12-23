-- ตารางข้อมูลยาวของเกม The Forge แยกจากโค้ดตรรกะ โหลดเมื่อใช้งาน
return {
    ISLANDS = {
        { num = 1, name = "Stonewake's Cross", labelKey = "islandBtn1" },
        { num = 2, name = "Forgotten Kingdom", labelKey = "islandBtn2" },
        { num = 3, name = "Frostspire Expanse", labelKey = "islandBtn3" },
        { num = 4, name = "Crimson Sakura Isles", labelKey = "islandBtn4" },
    },

    ISLAND_ZONES = {
        [1] = { "Island1CaveStart", "Island1CaveMid", "Island1CaveDeep", "Roof" },
        [2] = {
            "Island2CaveStart", "Island2CaveMid", "Island2CaveDanger1", "Island2CaveDanger2",
            "Island2CaveDanger3", "Island2CaveDanger4", "Island2CaveDeep", "Island2CaveDangerClosed",
            "Island2CaveLavaClosed", "Island2VolcanicDepths", "Island2GoblinCave",
        },
        [3] = {
            "Island3SpiderCaveStart", "Island3SpiderCaveMid", "Island3SpiderCaveMid0", "Island3SpiderCaveMid2",
            "Island3SpiderCaveMid3", "Island3SpiderCaveStart0", "Island3SpiderCaveStart2", "Island3SpiderCaveStart9",
            "Island3CavePeakStart", "Island3CavePeakStart01", "Island3CavePeakLeft", "Island3CavePeakRight",
            "Island3CavePeakEnd", "Island3CavePeakBarrier", "Island3RedCave", "Island3CorruptionCave",
            "Island3MazeStart", "Island3MazeEnd", "Iceberg",
        },
        [4] = {
            "I4_Bamboo_Outside_01", "Island4_Cave1_002", "I4_Bamboo_Inside_01", "I4_Bamboo_Inside_Secret",
            "I4_Bamboo_Inside_02", "I4_Bamboo_Inside_03", "I4_SpiritCave", "I4_HolyCave_01",
            "I4_HolyCave_02", "I4_HolyCave_03_1", "I4_HolyCave_03_2", "I4_HolyCave_Secret",
        },
    },

    SELL_RARITIES = {
        "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Relic", "Exotix", "Divine",
    },

    RARITY_RANK = {
        common = 1, uncommon = 2, rare = 3, epic = 4, legendary = 5,
        mythic = 6, relic = 7, exotic = 8, exotix = 8, divine = 9,
    },

    IGNORE_ORE_NAMES = {
        Ore = true, Name = true, Value = true, Type = true, Rarity = true,
        Amount = true, Count = true, Plastic = true, Attachment = true, TrailElectricityBlur = true,
    },

    IGNORE_ORE_ATTRS = {
        Type = true, Rarity = true,
    },

    WAYPOINTS = {
        { dest = "Village", key = "wpVillage" },
        { dest = "RuinedCave", key = "wpRuinedCave" },
        { dest = "Goblin King", key = "wpGoblinKing" },
        { dest = "Ferry", key = "wpFerry" },
        { dest = "Spider Cave", key = "wpSpiderCave" },
        { dest = "The Peak", key = "wpThePeak" },
        { dest = "Holy Tree", key = "wpHolyTree" },
        { dest = "Bamboo Cave", key = "wpBambooCave" },
        { dest = "Asura's Temple", key = "wpAsura" },
        { dest = "Town Hall", key = "wpTownHall" },
        { dest = "Shogun's Island", key = "wpShogun" },
        { dest = "Raids", key = "wpRaids" },
    },

    BOSSES = {
        [129009554587176] = {
            name = "Skeleton King",
            waypoint = "RuinedCave",
            arenaPath = "Assets.BossArenas.GoblinBossArena",
            usesShield = true,
        },
        [131884594917121] = {
            name = "Golem",
            waypoint = "The Peak",
            arenaPath = "Assets.BossArenas.Island3BossArena",
            usesShield = false,
        },
        [74414241680540] = {
            name = "Asura's Incarnate",
            waypoint = "Asura's Temple",
            arenaPath = "Assets.BossArenas.Island4BossArena",
            usesShield = false,
        },
    },

    GUILD_BOSS = {
        baseName = "Fallen Guardian",
    },

    WIKI_ORES = {
        "Aether Lotus", "Aetherit", "Aidaite", "Aite", "Amethyst", "Ancienite", "Anti Matter", "Aqujade",
        "Arcane Crystal", "Aurelia-no-Ki", "Azuryxite", "Bamboo", "Bananite", "Bismuth", "Bizzarite", "Blue Crystal",
        "Blue Gem Quill", "Boneite", "Candy Ore", "Cardboardite", "Ceyite", "Cobalt", "Coinite", "Copper",
        "Crimson Crystal", "Crimsonite", "Cryptex", "Cuprite", "Cursed Orb", "Cyanite Jade", "Dark Boneite", "Darkryte",
        "Demonite", "Desert Lapis", "Diamond", "Dorabell", "Dunewhirl Fossil", "Duquack", "Duranite", "Dustshard",
        "Earthite", "Echotite", "Emerald", "Etherealite", "Evil Eye", "Ewalkerite", "Eye Ore", "Fichillium",
        "Fichilliumorite", "Fierce Jade", "Fireatacckite", "Fireite", "Frogite", "Frost Core", "Frost Fossil",
        "Frost Star", "Fruite", "Galaxite", "Galestor", "Gargantuan", "Gold", "Golem Heart", "Graphite", "Grass",
        "Green Crystal", "Gulabite", "Heart Of The Island", "Heat Steel", "Heavenite", "Heavenly Orb", "Holy Iris",
        "Iceite", "Immortalite", "Invertite", "Iron", "Kitsunite", "Kokorite", "Kyomutite", "Kyubite", "Lapis Lazuli",
        "Larimar", "Lgarite", "Lightite", "Lucky Cat", "Magenta Crystal", "Magit", "Magmaite", "Malachite", "Marblite",
        "Matter", "Melonite", "Merfarukite", "Meteorite", "Mistvein", "Moltenfrost", "Moon Stone", "Mosasaursit",
        "Mushroomite", "Mythril", "Neurotite", "North Star", "Obsidian", "Oni Mask", "Onite", "Onyx", "Orange Crystal",
        "Platinum", "Poopite", "Prismatic Heart", "Pumice", "Pumpkinite", "Quartz", "Rainbow Crystal", "Rivalite",
        "Rock Seed", "Roosite", "Root Spire", "Royal Boneite", "Ruby", "Ruined Mask", "Ryuseki", "Sakuranite",
        "Sakurite", "Sanctis", "Sand Stone", "Sapphire", "Scheelite", "Sealed Curse", "Seedheart", "Sentira",
        "Shikanite", "Silver", "Singularity", "Slimite", "Snowite", "Star Dust", "Starite", "Stolen Heart", "Stone",
        "Sulfur", "Sun Stone", "Supermassive Black Hole", "Suryafal", "Takenokoishi", "Takiseki", "Tetrinite",
        "Tide Carve", "Tiger's Eye", "Tin", "Titanium", "Topaz", "Tungsten", "Umutite", "Uranium", "Vanegos", "Velchire",
        "Verdantite", "Viridite", "Voidfractal", "Voidstar", "Volcanic Rock", "Volcanic Rock Ore", "Vooite",
        "Water Stone", "Wolfarite", "Wraith", "Yang", "Yeti Heart", "Yin", "Yin-Yang", "Zenstone", "Zephyte",
    },

    WIKI_ROCKS = {
        [1] = { "Pebble", "Rock", "Boulder", "Lucky Block" },
        [2] = {
            "Basalt Rock", "Basalt Core", "Basalt Vein", "Volcanic Rock", "Earth Crystal",
            "Cyan Crystal", "Crimson Crystal", "Violet Crystal", "Light Crystal",
        },
        [3] = {
            "Icy Pebble", "Icy Rock", "Icy Boulder", "Small Ice Crystal", "Medium Ice Crystal",
            "Large Ice Crystal", "Iceberg", "Floating Crystal", "Small Red Crystal",
            "Medium Red Crystal", "Large Red Crystal", "Heart Of The Island Crystal",
        },
        [4] = {
            "Bamboo Pebble", "Bamboo Rock", "Bamboo Boulder", "Hana Pebble", "Glowy Rock",
            "Blossom Boulder", "Spirit Rock", "Soul Boulder", "Sakura Crystal",
            "Thunder Core", "Corruption Crystal",
        },
    },

    WIKI_MOBS = {
        "Zombie", "Delver Zombie", "Elite Zombie", "Brute Zombie", "Bomber", "Skeleton Rogue", "Axe Skeleton",
        "Deathaxe Skeleton", "Elite Rogue Skeleton", "Elite Deathaxe Skeleton", "Blight Pyromancer", "Reaper", "Slime",
        "Blazing Slime", "Crystal Spider", "Diamond Spider", "Prismarine Spider", "Common Orc", "Elite Orc", "Yeti",
        "Crystal Golem", "Golem", "Mini Demonic Spider", "Demonic Spider", "Demonic Queen Spider", "Skeleton Pirate",
        "Cthulhu", "Mountain Ape", "Savage Ape", "Samurai Ape", "Monk Panda", "Brute Oni", "Frostburn Oni",
        "Warlord Oni", "Hellflame Oni", "Asura's Incarnate", "Pale Oni", "Spirit Golem", "HellBringer",
    },

    THEMES = {
        ["Dark Red"] = {
            bg = Color3.fromRGB(16, 8, 10),
            sidebar = Color3.fromRGB(22, 11, 14),
            card = Color3.fromRGB(28, 14, 17),
            input = Color3.fromRGB(38, 19, 23),
            stroke = Color3.fromRGB(68, 28, 34),
            accent = Color3.fromRGB(214, 48, 64),
            accentSoft = Color3.fromRGB(120, 26, 36),
            text = Color3.fromRGB(246, 236, 238),
            muted = Color3.fromRGB(178, 152, 156),
            ok = Color3.fromRGB(72, 196, 128),
            warn = Color3.fromRGB(238, 178, 64),
        },
        ["Dark Slate"] = {
            bg = Color3.fromRGB(18, 20, 24),
            sidebar = Color3.fromRGB(24, 27, 33),
            card = Color3.fromRGB(30, 34, 42),
            input = Color3.fromRGB(40, 45, 56),
            stroke = Color3.fromRGB(62, 68, 82),
            accent = Color3.fromRGB(88, 148, 242),
            accentSoft = Color3.fromRGB(42, 72, 124),
            text = Color3.fromRGB(240, 244, 248),
            muted = Color3.fromRGB(162, 170, 184),
            ok = Color3.fromRGB(72, 196, 128),
            warn = Color3.fromRGB(238, 178, 64),
        },
    },
}
