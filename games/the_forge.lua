-- ค่าเฉพาะแผนที่ The Forge: PlaceId, รายชื่อ remote/path ที่ยืนยันแล้ว, schema และตัวตรวจสุขภาพ
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ISLAND_1 = 76558904092080
local ISLAND_2 = 129009554587176
local ISLAND_3 = 131884594917121
local ISLAND_4 = 74414241680540
local RAID_PLACE = 84980181568016
local GUILD_PLACE = 77021753415709

-- แบ่ง 4 กลุ่มตามมาตรฐาน: target, tuning, flags, compat
local CONFIG = table.freeze({
    target = table.freeze({
        gameKey = "TheForge",
        placeIds = table.freeze({ ISLAND_1, ISLAND_2, ISLAND_3, ISLAND_4, RAID_PLACE, GUILD_PLACE }),
        islandPlaces = table.freeze({
            [ISLAND_1] = 1,
            [ISLAND_2] = 2,
            [ISLAND_3] = 3,
            [ISLAND_4] = 4,
        }),
        raidPlaceId = RAID_PLACE,
        guildPlaceId = GUILD_PLACE,
        mineArg = "Pickaxe",
        weaponArg = "Weapon",
        weaponToolName = "Weapon",
        portalArg = "PortalTool",
    }),
    tuning = table.freeze({
        healthCheckTimeout = 4,
        regenTriggerPct = 30,
        regenTargetPct = 90,
        regenHeightY = 80,
        mineReach = 12,
        tweenStallSec = 5,
        breakerWindowSec = 60,
        breakerMaxErrors = 5,
        breakerOpenSec = 30,
        bossGateReach = 8,
        bossGateHeight = 3,
        bossStepInterval = 0.2,
        bossRemoteTimeout = 5,
        bossCooldownMinutes = 10,
        guildBossCooldownHours = 6,
        guildConfirmDelay = 0.5,
        guildPendingSec = 180,
        guildLeaveRetrySec = 3,
    }),
    flags = table.freeze({
        dryRunDefault = false,
        debugDefault = false,
    }),
    compat = table.freeze({
        requires = table.freeze({}),
    }),
})

-- รายชื่อ remote ที่ยืนยันจากไฟล์เดิม (รวมไว้จุดเดียว เกมเปลี่ยนชื่อแก้ที่นี่จบ)
local REMOTES = table.freeze({
    toolActivated = table.freeze({ service = "ToolService", name = "ToolActivated", feature = "mine" }),
    getServers = table.freeze({ service = "ServerBrowserService", name = "GetServers", feature = "teleport" }),
    teleportIsland = table.freeze({ service = "PortalService", name = "TeleportToIsland", feature = "teleport" }),
    waypointTeleport = table.freeze({ service = "WaypointService", name = "RequestTeleport", feature = "teleport" }),
    sellAnywhere = table.freeze({ service = "InventoryService", name = "SellAnywhere", feature = "sell" }),
    sellFallback = table.freeze({ service = "InventoryService", name = "Sell", feature = "sell" }),
    sellMisc = table.freeze({ service = "InventoryService", name = "SellMisc", feature = "sell" }),
    partyCreate = table.freeze({ service = "PartyService", name = "CreateParty", feature = "boss" }),
    partyTier = table.freeze({ service = "PartyService", name = "SetTier", feature = "boss" }),
    partyActivate = table.freeze({ service = "PartyService", name = "Activate", feature = "boss" }),
    guildTravel = table.freeze({ service = "GuildService", name = "TravelToIsland", feature = "guildBoss" }),
    guildLeave = table.freeze({ service = "GuildService", name = "LeaveIsland", feature = "guildBoss" }),
    guildSummon = table.freeze({ service = "GuildService", name = "SummonBoss", feature = "guildBoss" }),
    proximityFunctional = table.freeze({ service = "ProximityService", name = "Functionals", feature = "guildBoss" }),

    -- ชื่อด้านล่างมาจากสคริปต์เก่า ยังไม่ยืนยันในเกม ถ้าเกมเปลี่ยนชื่อแก้ที่หน้านี้จุดเดียว
    toolStartBlock = table.freeze({ service = "ToolService", name = "StartBlock", feature = "parry" }),
    toolStopBlock = table.freeze({ service = "ToolService", name = "StopBlock", feature = "parry" }),
    forgeStart = table.freeze({ service = "ForgeService", name = "StartForge", feature = "forge" }),
    forgeSequence = table.freeze({ service = "ForgeService", name = "ChangeSequence", feature = "forge" }),
    forgeProximity = table.freeze({ service = "ProximityService", name = "Forge", feature = "forge" }),
    dungeonChooseTier = table.freeze({ service = "DungeonService", name = "ChooseTier", feature = "dungeon" }),
    dungeonEnter = table.freeze({ service = "DungeonService", name = "Enter", feature = "dungeon" }),
    matchSearch = table.freeze({ service = "MatchmakingService", name = "Search", feature = "matchmaking" }),
    matchRespond = table.freeze({ service = "MatchmakingService", name = "Respond", feature = "matchmaking" }),
    matchGetState = table.freeze({ service = "MatchmakingService", name = "GetState", feature = "matchmaking" }),
    raidVote = table.freeze({ service = "RaidService", name = "Vote", feature = "dungeon" }),
    raidRevive = table.freeze({ service = "RaidService", name = "Revive", feature = "dungeon" }),
    raidGetVotes = table.freeze({ service = "RaidService", name = "GetVotes", feature = "dungeon" }),
    raidSkipCutscene = table.freeze({ service = "RaidService", name = "SkipCutscene", feature = "dungeon" }),
    raidLeave = table.freeze({ service = "RaidService", name = "GoToIsland", feature = "dungeon" }),
    abyssEnter = table.freeze({ service = "AbyssService", name = "Enter", feature = "raid" }),
    abyssLeave = table.freeze({ service = "AbyssService", name = "Leave", feature = "raid" }),
    abyssPickCard = table.freeze({ service = "AbyssService", name = "PickCard", feature = "raid" }),
    abyssReroll = table.freeze({ service = "AbyssService", name = "RerollCards", feature = "raid" }),
    abyssGetInfo = table.freeze({ service = "AbyssService", name = "GetInfo", feature = "raid" }),
})

-- remote ของระบบรับรางวัล (auto claim) แยกไว้ให้อ่านง่าย
local CLAIM_REMOTES = table.freeze({
    codex = table.freeze({ service = "CodexService", name = "ClaimAll" }),
    mailList = table.freeze({ service = "MailService", name = "GetMailbox" }),
    mailClaim = table.freeze({ service = "MailService", name = "Claim" }),
    level = table.freeze({ service = "LevelRewardsService", name = "ClaimAll" }),
    medalCheck = table.freeze({ service = "MedalQuestService", name = "Check" }),
    medalClaim = table.freeze({ service = "MedalQuestService", name = "Claim" }),
    questClaim = table.freeze({ service = "QuestBoardService", name = "ClaimQuest" }),
    chestClaim = table.freeze({ service = "QuestBoardService", name = "ClaimChest" }),
    daily = table.freeze({ service = "DailyLoginService", name = "Claim" }),
    altarOffer = table.freeze({ service = "TwilightAltarService", name = "Offer" }),
    altarClaim = table.freeze({ service = "TwilightAltarService", name = "ClaimDaily" }),
    groupCheck = table.freeze({ service = "GroupRewardService", name = "Check" }),
    groupClaim = table.freeze({ service = "GroupRewardService", name = "Claim" }),
    returningQuest = table.freeze({ service = "ReturningEventService", name = "ClaimQuest" }),
    returningTier = table.freeze({ service = "ReturningEventService", name = "ClaimTier" }),
})

-- เส้นทางสำคัญในแผนที่แต่ละเกาะ (สำหรับตัวตรวจสุขภาพตอนเปิด)
local PATHS = table.freeze({
    waypointsByPlace = table.freeze({
        [ISLAND_2] = table.freeze({ "Village", "RuinedCave", "Goblin King" }),
        [ISLAND_3] = table.freeze({ "Ferry", "Village", "Spider Cave", "The Peak" }),
        [ISLAND_4] = table.freeze({ "Holy Tree", "Raids", "Bamboo Cave", "Asura's Temple", "Town Hall", "Shogun's Island" }),
    }),
    bossGatesByPlace = table.freeze({
        [ISLAND_2] = table.freeze({ base = "Proximity.CreatePartySkeleton" }),
        [ISLAND_3] = table.freeze({ base = "Proximity.CreateParty", child = "Golem" }),
        [ISLAND_4] = table.freeze({ base = "Proximity.CreateParty", child = "Asura's Incarnate" }),
    }),
    guildBossGate = table.freeze({ base = "Proximity.GuildBossGate", prompt = "ProximityPrompt" }),
    -- เส้นทางของโหมด dungeon (Eclipse Temple) และ raid (Tower of Hell) จากสคริปต์เก่า
    arenas = table.freeze({
        raid = table.freeze({ folder = "AbyssArenas", searchName = "Tower Of Hell", entrance = table.freeze({ "AbyssCreateParty", "AbyssEnter" }), exitPrompt = "AbyssReturn" }),
        dungeon = table.freeze({ folder = "RaidLevels", fallbackFolder = "OldRaidLevel", searchName = "Eclipse Temple", entrance = table.freeze({ "RaidCreateParty" }), exitPrompt = nil }),
    }),
    -- เส้นทางของ Frostbound Workshop (โหมด event) จากสคริปต์เก่า
    event = table.freeze({
        searchName = "Frostbound Workshop",
        objectives = "Main.Screen.Tracker.Body.Focus.Objectives",
        mapStage1 = "RaidLevels.1.Map.Stage 1",
        sleigh = "RaidLevels.1.Map.Stage 1.Sleigh, Path.Sleigh.Cube.022",
        tree = "RaidLevels.1.Map.Stage 1.Environment.Trees.Christmas Tree",
        bossArea = "RaidLevels.1.Map.Stage 1.Terrain.Meshes.Stone.199",
        caveDoor = "RaidLevels.1.Map.Stage 1.Terrain.Meshes.Stone.2.Folder.Door",
    }),
})

-- โครงค่าตั้งทั้งหมดของ Store (ทุกฟีเจอร์อ่าน/เขียนผ่าน Store อย่างเดียว)
local SCHEMA = {
    fields = {
        lang = { type = "string", enum = { "EN", "TH" }, default = "EN" },
        uiTheme = { type = "string", enum = { "Dark Red", "Dark Slate" }, default = "Dark Red" },
        dryRun = { type = "boolean", default = false },
        debugLog = { type = "boolean", default = false },

        mining = { type = "boolean", default = false },
        mode = { type = "string", enum = { "mine", "mob", "boss", "guildBoss", "raid", "dungeon", "event", "forge" }, default = "mine" },
        noclip = { type = "boolean", default = false },
        guildBossResumeAt = { type = "number", min = 0, max = 1000000000000, default = 0 },
        guildBossCooldownUntil = { type = "number", min = 0, max = 1000000000000, default = 0 },

        bossTier = { type = "number", min = 1, max = 4, default = 1 },
        bossTravelTimeout = { type = "number", min = 5, max = 180, default = 30 },
        bossSpawnTimeout = { type = "number", min = 5, max = 120, default = 20 },
        bossFightTimeout = { type = "number", min = 10, max = 600, default = 120 },
        bossRetryInterval = { type = "number", min = 10, max = 600, default = 60 },

        tweenSpeed = { type = "number", min = 10, max = 150, default = 55 },
        attackSide = { type = "string", enum = { "top", "side", "bottom" }, default = "top" },
        attackOffsetX = { type = "number", min = -50, max = 50, default = 0 },
        attackOffsetY = { type = "number", min = -50, max = 50, default = 5 },
        attackOffsetZ = { type = "number", min = -50, max = 50, default = 0 },
        hitDelay = { type = "number", min = 0.01, max = 2, default = 0.05 },
        hitTimeout = { type = "number", min = 1, max = 15, default = 3 },

        hitCrit = { type = "boolean", default = true },
        critDistance = { type = "number", min = 1, max = 12, default = 3 },
        critHeight = { type = "number", min = -10, max = 10, default = 0 },
        rockTimeout = { type = "number", min = 5, max = 120, default = 20 },
        stuckSeconds = { type = "number", min = 2, max = 30, default = 6 },
        watchdogSeconds = { type = "number", min = 8, max = 120, default = 25 },
        skipHPAbove = { type = "number", min = 0, max = 100000000, default = 0 },
        oreSkipSeconds = { type = "number", min = 10, max = 900, default = 300 },
        scanInterval = { type = "number", min = 1, max = 30, default = 5 },
        areas = { type = "table", default = {} },
        ores = { type = "table", default = {} },
        skipRocks = { type = "table", default = {} },

        monsterInterrupt = { type = "boolean", default = true },
        monsterRange = { type = "number", min = 5, max = 120, default = 30 },
        monsterTimeout = { type = "number", min = 5, max = 120, default = 30 },
        monsterScanInterval = { type = "number", min = 0.5, max = 10, default = 1 },
        mobZoneRange = { type = "number", min = 10, max = 300, default = 80 },
        monsters = { type = "table", default = {} },
        mobAreas = { type = "table", default = {} },

        autoSell = { type = "boolean", default = false },
        sellInterval = { type = "number", min = 10, max = 600, default = 60 },
        sellTimeout = { type = "number", min = 1, max = 15, default = 3 },
        keepOre = { type = "number", min = 0, max = 9999, default = 0 },
        sellRarities = { type = "table", default = {} },
        sellEssence = { type = "boolean", default = false },
        sellRune = { type = "boolean", default = false },
        sellQuest = { type = "boolean", default = false },
        sellConsumables = { type = "boolean", default = false },

        waypointTimeout = { type = "number", min = 2, max = 20, default = 8 },
        loaderUrl = { type = "string", default = "" },

        -- parry
        autoParry = { type = "boolean", default = false },
        parryRange = { type = "number", min = 3, max = 80, default = 16 },
        parryDelayMs = { type = "number", min = 0, max = 2000, default = 120 },
        parryWindowMs = { type = "number", min = 100, max = 3000, default = 900 },
        parryFacingOnly = { type = "boolean", default = false },
        parryEquipWeapon = { type = "boolean", default = false },

        -- comet
        autoComet = { type = "boolean", default = false },
        cometTimeout = { type = "number", min = 5, max = 120, default = 25 },
        cometHitDelay = { type = "number", min = 80, max = 2000, default = 250 },
        cometStandoff = { type = "number", min = 1, max = 30, default = 5 },

        -- forge
        forgeItemType = { type = "string", enum = { "Weapon", "Armor", "Golem" }, default = "Weapon" },
        forgeOresPerForge = { type = "number", min = 3, max = 10, default = 4 },
        forgePerfect = { type = "boolean", default = true },
        forgeDoMelt = { type = "boolean", default = true },
        forgeDoPour = { type = "boolean", default = true },
        forgeDoMold = { type = "boolean", default = true },
        forgeDoHammer = { type = "boolean", default = true },
        forgeDoAccept = { type = "boolean", default = true },

        -- raid (Tower of Hell / รวมโหมด abyss เดิม)
        raidTier = { type = "number", min = 1, max = 15, default = 1 },
        raidSize = { type = "number", min = 1, max = 4, default = 1 },
        raidDelay = { type = "number", min = 3, max = 120, default = 10 },
        raidMaxSec = { type = "number", min = 30, max = 1800, default = 240 },
        raidAutoPickCard = { type = "boolean", default = true },

        -- dungeon (Eclipse Temple)
        dungeonTier = { type = "number", min = 1, max = 5, default = 1 },
        dungeonSize = { type = "number", min = 1, max = 4, default = 1 },
        dungeonDelay = { type = "number", min = 3, max = 120, default = 10 },
        dungeonMaxSec = { type = "number", min = 30, max = 1800, default = 300 },
        dungeonAutoRevive = { type = "boolean", default = true },
        dungeonAutoVote = { type = "boolean", default = true },
        dungeonSkipCutscene = { type = "boolean", default = true },

        -- event (Frostbound Workshop)
        eventDifficulty = { type = "number", min = 1, max = 2, default = 2 },
        eventSize = { type = "number", min = 1, max = 4, default = 1 },
        eventMaxSec = { type = "number", min = 60, max = 1800, default = 600 },
        eventRetrySec = { type = "number", min = 1, max = 30, default = 5 },
        eventAutoRetry = { type = "boolean", default = true },

        -- rewards / presents
        autoClaim = { type = "boolean", default = false },
        claimInterval = { type = "number", min = 5, max = 600, default = 30 },
        autoPresents = { type = "boolean", default = false },
        presentsTimeout = { type = "number", min = 5, max = 120, default = 15 },
        presentsDelay = { type = "number", min = 50, max = 2000, default = 150 },
    },
}

local remoteCache = {}

local function findRemote(serviceName, remoteName, waitSec)
    local key = tostring(serviceName) .. "|" .. tostring(remoteName)
    local cached = remoteCache[key]
    if cached and cached.Parent then
        return cached
    end

    local deadline = os.clock() + (waitSec or 0)
    repeat
        local roots = { ReplicatedStorage }
        local pkg = ReplicatedStorage:FindFirstChild("Packages")
        local shared = ReplicatedStorage:FindFirstChild("Shared")
        if pkg then roots[#roots + 1] = pkg end
        if shared then
            roots[#roots + 1] = shared
            local spkg = shared:FindFirstChild("Packages")
            if spkg then roots[#roots + 1] = spkg end
        end

        for i = 1, #roots do
            local root = roots[i]
            local okSvc, svc = pcall(function()
                return root:FindFirstChild(serviceName) or root:FindFirstChild(serviceName, true)
            end)
            if okSvc and svc then
                local rf = svc:FindFirstChild("RF")
                local found = (rf and rf:FindFirstChild(remoteName)) or svc:FindFirstChild(remoteName, true)
                if found then
                    remoteCache[key] = found
                    return found
                end
            end
        end

        if os.clock() >= deadline then break end
        task.wait(0.25)
    until false

    return nil
end

local function invokeWithTimeout(remote, timeout, isAliveFn, ...)
    if not remote or not remote.Parent then
        return false, "remote_missing"
    end
    local args = table.pack(...)
    if remote:IsA("RemoteEvent") then
        local ok, err = pcall(function()
            remote:FireServer(table.unpack(args, 1, args.n))
        end)
        return ok, ok and true or tostring(err)
    end

    local done, ok, res = false, false, nil
    local thread = task.spawn(function()
        ok, res = pcall(function()
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        end)
        done = true
    end)

    local t0 = os.clock()
    local limit = timeout or 5
    while not done and (not isAliveFn or isAliveFn()) and (os.clock() - t0) < limit do
        RunService.Heartbeat:Wait()
    end

    if not done then
        pcall(task.cancel, thread)
        return false, "timeout"
    end
    return ok, res
end

local function findWorkspacePath(dotPath, waitSec)
    local node = workspace
    for part in string.gmatch(dotPath, "[^%.]+") do
        if not node then return nil end
        node = (waitSec and waitSec > 0) and node:WaitForChild(part, waitSec) or node:FindFirstChild(part)
    end
    return node
end

-- ตรวจของสำคัญในแผนที่ตอนเปิดสคริปต์ พร้อมเวลาจำกัดกันแจ้งพลาดตอนแมพยังโหลดไม่เสร็จ
local function healthCheck(timeoutSec)
    local waitSec = timeoutSec or CONFIG.tuning.healthCheckTimeout
    local missing = {}
    local disabledFeatures = {}

    local function recordMissing(name, featureId)
        missing[#missing + 1] = { name = name, feature = featureId }
        if featureId then
            disabledFeatures[featureId] = true
        end
    end

    local pid = game.PlaceId
    local isGuildPlace = (pid == CONFIG.target.guildPlaceId)
    local isIslandPlace = CONFIG.target.islandPlaces[pid] ~= nil

    if isGuildPlace then
        -- เกาะ Guild ตรวจเฉพาะของที่โหมดตีบอสกิลด์ใช้ ไม่ไปปิด auto sell หรือแท็บเกาะผิดที่
        if not findWorkspacePath("Living", waitSec) then
            recordMissing("Workspace.Living", "guildBoss")
        end
        local gatePath = PATHS.guildBossGate
        local gateNode = findWorkspacePath(gatePath.base, waitSec)
        if not gateNode then
            recordMissing("Workspace." .. gatePath.base, "guildBoss")
        elseif gatePath.prompt and not gateNode:WaitForChild(gatePath.prompt, waitSec) then
            recordMissing("Workspace." .. gatePath.base .. "." .. gatePath.prompt, "guildBoss")
        end
        local hitDef = REMOTES.toolActivated
        if not findRemote(hitDef.service, hitDef.name, waitSec) then
            recordMissing(hitDef.service .. ".RF." .. hitDef.name, "guildBoss")
        end
    else
        -- ตรวจ remote หลักของเกาะ
        local coreRemotes = {
            REMOTES.toolActivated,
            REMOTES.waypointTeleport,
            REMOTES.teleportIsland,
            REMOTES.sellAnywhere,
        }
        for i = 1, #coreRemotes do
            local def = coreRemotes[i]
            local found = findRemote(def.service, def.name, waitSec)
            if not found then
                -- sellAnywhere ขาดยังใช้ Sell / SellMisc สำรองได้ ไม่ปิด sell ทันที
                local affect = (def == REMOTES.sellAnywhere) and nil or def.feature
                recordMissing(def.service .. ".RF." .. def.name, affect)
            end
        end

        if isIslandPlace then
            if not findWorkspacePath("Rocks", waitSec) then
                recordMissing("Workspace.Rocks", "mine")
            end
            if not findWorkspacePath("Living", waitSec) then
                recordMissing("Workspace.Living", "monster")
            end

            -- บอสมีเฉพาะเกาะ 2, 3, 4: ตรวจช่องสร้างห้องกับประตูสร้างห้อง ถ้าหายปิดแค่ฟีเจอร์ boss
            local gateDef = PATHS.bossGatesByPlace[pid]
            if gateDef then
                local partyRemotes = { REMOTES.partyCreate, REMOTES.partyTier, REMOTES.partyActivate }
                for i = 1, #partyRemotes do
                    local d = partyRemotes[i]
                    if not findRemote(d.service, d.name, waitSec) then
                        recordMissing(d.service .. ".RF." .. d.name, "boss")
                    end
                end
                local gateNode = findWorkspacePath(gateDef.base, waitSec)
                if not gateNode then
                    recordMissing("Workspace." .. gateDef.base, "boss")
                elseif gateDef.child and not gateNode:WaitForChild(gateDef.child, waitSec) then
                    recordMissing("Workspace." .. gateDef.base .. "." .. gateDef.child, "boss")
                end
            end
        end

        local pads = PATHS.waypointsByPlace[pid]
        if pads then
            local wp = findWorkspacePath("Waypoints", 1)
            if not wp then
                recordMissing("Workspace.Waypoints", nil)
            else
                for i = 1, #pads do
                    if not wp:FindFirstChild(pads[i]) then
                        recordMissing("Workspace.Waypoints." .. pads[i], nil)
                    end
                end
            end
        end
    end

    -- remote ของบอสกิลด์มีให้ใช้ทุกแผนที่ที่รองรับ ถ้าหายให้ปิดแค่ฟีเจอร์ guildBoss
    if isIslandPlace or isGuildPlace then
        local guildRemotes = {
            REMOTES.guildTravel,
            REMOTES.guildLeave,
            REMOTES.guildSummon,
            REMOTES.proximityFunctional,
        }
        for i = 1, #guildRemotes do
            local def = guildRemotes[i]
            if not findRemote(def.service, def.name, waitSec) then
                recordMissing(def.service .. ".RF." .. def.name, "guildBoss")
            end
        end
    end

    return {
        placeId = pid,
        ok = (#missing == 0),
        missing = missing,
        disabledFeatures = disabledFeatures,
    }
end

-- สแกนดูรายชื่อ remote ทั้งหมดในแผนที่ (อ่านอย่างเดียว ไม่ส่งคำสั่งหาเกม)
local function scanAllRemotes()
    local out = {}
    for _, inst in ipairs(ReplicatedStorage:GetDescendants()) do
        if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent") then
            out[#out + 1] = inst.ClassName .. " | " .. inst:GetFullName()
        end
    end
    table.sort(out)
    return out
end

local function isSupportedPlace(pid)
    pid = pid or game.PlaceId
    for i = 1, #CONFIG.target.placeIds do
        if CONFIG.target.placeIds[i] == pid then return true end
    end
    return false
end

local function isIslandPlace(pid)
    pid = pid or game.PlaceId
    return CONFIG.target.islandPlaces[pid] ~= nil
end

local function isGuildPlace(pid)
    pid = pid or game.PlaceId
    return pid == CONFIG.target.guildPlaceId
end

local function isGuildBossAvailable(pid)
    pid = pid or game.PlaceId
    return isIslandPlace(pid) or isGuildPlace(pid)
end

return {
    name = "The Forge",
    gameKey = CONFIG.target.gameKey,
    placeIds = CONFIG.target.placeIds,
    config = CONFIG,
    schema = SCHEMA,
    remotes = REMOTES,
    claimRemotes = CLAIM_REMOTES,
    paths = PATHS,
    isSupportedPlace = isSupportedPlace,
    isIslandPlace = isIslandPlace,
    isGuildPlace = isGuildPlace,
    isGuildBossAvailable = isGuildBossAvailable,
    findRemote = findRemote,
    invokeWithTimeout = invokeWithTimeout,
    healthCheck = healthCheck,
    scanAllRemotes = scanAllRemotes,
}
