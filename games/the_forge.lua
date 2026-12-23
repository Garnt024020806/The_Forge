-- ค่าเฉพาะแผนที่ The Forge: PlaceId, รายชื่อ remote/path ที่ยืนยันแล้ว, schema และตัวตรวจสุขภาพ
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ISLAND_1 = 76558904092080
local ISLAND_2 = 129009554587176
local ISLAND_3 = 131884594917121
local ISLAND_4 = 74414241680540
local RAID_PLACE = 84980181568016

-- แบ่ง 4 กลุ่มตามมาตรฐาน: target, tuning, flags, compat
local CONFIG = table.freeze({
    target = table.freeze({
        gameKey = "TheForge",
        placeIds = table.freeze({ ISLAND_1, ISLAND_2, ISLAND_3, ISLAND_4, RAID_PLACE }),
        islandPlaces = table.freeze({
            [ISLAND_1] = 1,
            [ISLAND_2] = 2,
            [ISLAND_3] = 3,
            [ISLAND_4] = 4,
        }),
        raidPlaceId = RAID_PLACE,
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
})

-- โครงค่าตั้งทั้งหมดของ Store (ทุกฟีเจอร์อ่าน/เขียนผ่าน Store อย่างเดียว)
local SCHEMA = {
    fields = {
        lang = { type = "string", enum = { "EN", "TH" }, default = "EN" },
        uiTheme = { type = "string", enum = { "Dark Red", "Dark Slate" }, default = "Dark Red" },
        dryRun = { type = "boolean", default = false },
        debugLog = { type = "boolean", default = false },

        mining = { type = "boolean", default = false },
        mode = { type = "string", enum = { "mine", "mob" }, default = "mine" },
        noclip = { type = "boolean", default = false },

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

    -- ตรวจ remote หลัก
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

    local pid = game.PlaceId
    if CONFIG.target.islandPlaces[pid] then
        if not findWorkspacePath("Rocks", waitSec) then
            recordMissing("Workspace.Rocks", "mine")
        end
        if not findWorkspacePath("Living", waitSec) then
            recordMissing("Workspace.Living", "monster")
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

return {
    name = "The Forge",
    gameKey = CONFIG.target.gameKey,
    placeIds = CONFIG.target.placeIds,
    config = CONFIG,
    schema = SCHEMA,
    remotes = REMOTES,
    paths = PATHS,
    isSupportedPlace = isSupportedPlace,
    findRemote = findRemote,
    invokeWithTimeout = invokeWithTimeout,
    healthCheck = healthCheck,
    scanAllRemotes = scanAllRemotes,
}
