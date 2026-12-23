-- จุดเริ่มต้นของสคริปต์: ตัวโหลดไฟล์, เวอร์ชัน, กันรันซ้อน, ตรวจแผนที่ และผูกระบบทั้งหมด
local USER = "Garnt024020806"
local REPO = "The_Forge"
local BRANCH = "beta"
local BASE = string.format("https://raw.githubusercontent.com/%s/%s/%s/", USER, REPO, BRANCH)
local VERSION = "1.1.2"

-- กันรันซ้อน: เจอตัวเก่ารันอยู่ให้เก็บกวาดครบก่อนเริ่มใหม่
local GLOBAL_KEY = "_g_forge_hub_rt"
local genv = (type(getgenv) == "function" and getgenv()) or _G
if type(genv[GLOBAL_KEY]) == "table" and type(genv[GLOBAL_KEY].stop) == "function" then
    pcall(genv[GLOBAL_KEY].stop)
end

-- รอเกมโหลดครบก่อน
if not game:IsLoaded() then
    game.Loaded:Wait()
end

-- หน้าโหลดแบบ Dark Red พร้อมตัวอักษร G และเปอร์เซ็นต์จริง
local function createBootUi()
    local gui = Instance.new("ScreenGui")
    gui.Name = "GarntForgeBoot"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 10000

    local parent = nil
    if type(gethui) == "function" then
        local ok, p = pcall(gethui)
        if ok and p then parent = p end
    end
    if not parent then
        local ok, core = pcall(game.GetService, game, "CoreGui")
        if ok and core then parent = core end
    end
    if not parent then
        local lp = game:GetService("Players").LocalPlayer
        parent = lp and lp:FindFirstChildOfClass("PlayerGui")
    end
    gui.Parent = parent

    local card = Instance.new("Frame")
    card.Size = UDim2.new(0.65, 0, 0, 156)
    card.Position = UDim2.fromScale(0.5, 0.5)
    card.AnchorPoint = Vector2.new(0.5, 0.5)
    card.BackgroundColor3 = Color3.fromRGB(18, 7, 9)
    card.BorderSizePixel = 0
    card.Parent = gui

    local sz = Instance.new("UISizeConstraint")
    sz.MinSize = Vector2.new(230, 156)
    sz.MaxSize = Vector2.new(400, 156)
    sz.Parent = card

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 14)
    corner.Parent = card

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(68, 28, 34)
    stroke.Parent = card

    local gLbl = Instance.new("TextLabel")
    gLbl.Size = UDim2.fromOffset(48, 48)
    gLbl.Position = UDim2.new(0.5, 0, 0, 10)
    gLbl.AnchorPoint = Vector2.new(0.5, 0)
    gLbl.BackgroundTransparency = 1
    gLbl.Font = Enum.Font.GothamBold
    gLbl.Text = "G"
    gLbl.TextSize = 42
    gLbl.TextColor3 = Color3.fromRGB(214, 48, 64)
    gLbl.Parent = card

    local msgLbl = Instance.new("TextLabel")
    msgLbl.Size = UDim2.new(1, -24, 0, 26)
    msgLbl.Position = UDim2.fromOffset(12, 64)
    msgLbl.BackgroundTransparency = 1
    msgLbl.Font = Enum.Font.GothamMedium
    msgLbl.Text = "Loading..."
    msgLbl.TextSize = 14
    msgLbl.TextColor3 = Color3.fromRGB(246, 236, 238)
    msgLbl.Parent = card

    local pctLbl = Instance.new("TextLabel")
    pctLbl.Size = UDim2.new(1, -24, 0, 24)
    pctLbl.Position = UDim2.fromOffset(12, 92)
    pctLbl.BackgroundTransparency = 1
    pctLbl.Font = Enum.Font.GothamBold
    pctLbl.Text = "0%"
    pctLbl.TextSize = 18
    pctLbl.TextColor3 = Color3.fromRGB(246, 236, 238)
    pctLbl.Parent = card

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -40, 0, 8)
    track.Position = UDim2.fromOffset(20, 128)
    track.BackgroundColor3 = Color3.fromRGB(38, 19, 23)
    track.BorderSizePixel = 0
    track.Parent = card
    local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(0, 4); tc.Parent = track

    local fill = Instance.new("Frame")
    fill.Size = UDim2.fromScale(0, 1)
    fill.BackgroundColor3 = Color3.fromRGB(214, 48, 64)
    fill.BorderSizePixel = 0
    fill.Parent = track
    local fc = Instance.new("UICorner"); fc.CornerRadius = UDim.new(0, 4); fc.Parent = fill

    return {
        set = function(pct, msg)
            pct = math.clamp(math.floor(pct), 0, 100)
            pctLbl.Text = tostring(pct) .. "%"
            fill.Size = UDim2.fromScale(pct / 100, 1)
            if msg then msgLbl.Text = tostring(msg) end
            task.wait()
        end,
        destroy = function()
            if gui and gui.Parent then gui:Destroy() end
        end,
    }
end

local bootUi = createBootUi()

-- บาง executor เช่น Aether ให้ game:HttpGet คืนเป็น Instance ไม่ใช่ข้อความ
-- ฟังก์ชันนี้ดึงข้อความจาก URL ให้ได้ไม่ว่า executor จะคืนเป็นแบบไหน
local function pickFn(...)
    for i = 1, select("#", ...) do
        local fn = select(i, ...)
        if type(fn) == "function" then return fn end
    end
    return nil
end

local function readInstanceText(v)
    if type(typeof) ~= "function" or typeof(v) ~= "Instance" then return nil end
    local okVal, val = pcall(function() return v.Value end)
    if okVal and type(val) == "string" then return val end
    local okTxt, txt = pcall(function() return v.Text end)
    if okTxt and type(txt) == "string" then return txt end
    return nil
end

local function fetchText(url)
    -- 1) game:HttpGet (คืน string หรือ Instance)
    if type(game.HttpGet) == "function" then
        local ok, res = pcall(function() return game:HttpGet(url) end)
        if ok then
            if type(res) == "string" then return res end
            local txt = readInstanceText(res)
            if txt then return txt end
        end
    end
    -- 2) game:HttpGetAsync
    if type(game.HttpGetAsync) == "function" then
        local ok, res = pcall(function() return game:HttpGetAsync(url) end)
        if ok and type(res) == "string" then return res end
    end
    -- 3) request / http_request / http.request
    local httpTbl = genv.http or _G.http
    local reqFn = pickFn(
        genv.request or _G.request,
        genv.http_request or _G.http_request,
        type(httpTbl) == "table" and httpTbl.request or nil
    )
    if reqFn then
        local ok, res = pcall(reqFn, { Url = url, Method = "GET" })
        if ok then
            if type(res) == "string" then return res end
            if type(res) == "table" then
                local body = res.Body or res.body
                if type(body) == "string" then return body end
            end
        end
    end
    return nil
end

-- ตัวโหลดโมดูลพร้อมแคชต่อ path ไม่ดึงซ้ำ
local moduleCache = {}
local function loadModule(path)
    if moduleCache[path] ~= nil then
        return moduleCache[path]
    end
    local src = fetchText(BASE .. path)
    if type(src) ~= "string" or src == "" then
        error("Could not download module: " .. tostring(path), 0)
    end
    local chunk, compileErr = loadstring(src)
    if not chunk then
        error("Module syntax error (" .. tostring(path) .. "): " .. tostring(compileErr), 0)
    end
    local okRun, mod = pcall(chunk)
    if not okRun then
        error("Module runtime error (" .. tostring(path) .. "): " .. tostring(mod), 0)
    end
    moduleCache[path] = mod
    return mod
end

local runtime = { alive = true, cleanups = {} }
local function addCleanup(fn)
    runtime.cleanups[#runtime.cleanups + 1] = fn
end

function runtime.stop()
    if not runtime.alive then return end
    runtime.alive = false
    for i = #runtime.cleanups, 1, -1 do
        pcall(runtime.cleanups[i])
    end
    table.clear(runtime.cleanups)
    if genv[GLOBAL_KEY] == runtime then
        genv[GLOBAL_KEY] = nil
    end
end

genv[GLOBAL_KEY] = runtime
addCleanup(function() bootUi.destroy() end)

local okBoot, errBoot = pcall(function()
    bootUi.set(10, "Loading core modules...")
    local Compat = loadModule("modules/compat.lua")
    local StoreMod = loadModule("modules/store.lua")
    local ConfigMod = loadModule("modules/config.lua")
    local LogMod = loadModule("modules/log.lua")
    local BreakerMod = loadModule("modules/breaker.lua")
    local HooksMod = loadModule("modules/hooks.lua")
    local LangMod = loadModule("modules/lang.lua")
    local FeatureMod = loadModule("modules/feature.lua")
    local ProbeMod = loadModule("modules/probe.lua")
    local CollisionMod = loadModule("modules/collision.lua")
    local GameUiMod = loadModule("modules/game_ui.lua")
    local MovementMod = loadModule("modules/movement.lua")
    local BinderMod = loadModule("modules/ui_binder.lua")
    local UiMod = loadModule("modules/ui.lua")

    bootUi.set(35, "Loading game & language data...")
    local enPack = loadModule("lang/en.lua")
    local thPack = loadModule("lang/th.lua")
    local theForge = loadModule("games/the_forge.lua")
    local forgeData = loadModule("data/the_forge_data.lua")

    local supported = theForge.isSupportedPlace(game.PlaceId)

    bootUi.set(50, "Checking executor capabilities...")
    local compat = Compat.detect()
    local log = LogMod.new({ minLevel = "info", cap = 120 })
    local hooks = HooksMod.new(compat, log)
    addCleanup(function() hooks:restoreAll() end)

    local store = StoreMod.new(theForge.schema)
    local config = ConfigMod.new({
        store = store,
        compat = compat,
        log = log,
        gameKey = theForge.gameKey,
        debounceSec = 0.8,
    })

    -- โหลด config ให้เสร็จก่อนผูก UI และฟีเจอร์
    config.load()
    -- จำสถานะข้ามแผนที่: มาถึงเกาะ Guild ตามเวลาที่รอไว้ให้เริ่มตีบอสต่อทันที ถ้าเลยเวลาหรืออยู่ที่อื่นให้ล้างทิ้ง
    local pendingGuildAt = tonumber(store:get("guildBossResumeAt")) or 0
    if pendingGuildAt > 0 then
        if theForge.isGuildPlace(game.PlaceId) and os.time() <= pendingGuildAt then
            store:set("mode", "guildBoss", true)
            store:set("mining", true, true)
        else
            store:set("guildBossResumeAt", 0, true)
            config.saveNow()
        end
    end
    -- หลังตีบอสกิลด์จบแล้วกลับเกาะ ตัวรันที่โหลดใหม่จะรอคูลดาวน์ 6 ชม. ต่อเองโดยไม่ต้องกดเริ่มใหม่
    local guildCooldownUntil = tonumber(store:get("guildBossCooldownUntil")) or 0
    if guildCooldownUntil > 0 then
        if guildCooldownUntil > os.time() and theForge.isIslandPlace(game.PlaceId) then
            store:set("mode", "guildBoss", true)
            store:set("mining", true, true)
        elseif guildCooldownUntil <= os.time() then
            store:set("guildBossCooldownUntil", 0, true)
            config.saveNow()
        end
    end
    if theForge.isGuildPlace(game.PlaceId) and store:get("mode") ~= "guildBoss" then
        store:set("mode", "guildBoss", true)
    end
    log:setDebug(store:get("debugLog") == true)
    config.startAutoSave()
    addCleanup(function() config.stop() end)
    addCleanup(function() store:clearListeners() end)

    local lang = LangMod.new({ EN = enPack, TH = thPack }, store)
    addCleanup(function() lang.destroy() end)

    local collision = CollisionMod.new()
    addCleanup(function() collision.stop() end)

    local gameUi = GameUiMod.new(compat)

    local statusBox = nil
    local function setStatus(text)
        if statusBox then
            pcall(statusBox.setText, text)
        end
    end

    local ctx = {
        store = store,
        lang = lang,
        log = log,
        compat = compat,
        config = config,
        gameDef = theForge,
        data = forgeData,
        defaultLoaderUrl = BASE .. "main.lua",
        hooks = hooks,
        hookPass = HooksMod.PASS,
        collision = collision,
        gameUi = gameUi,
        probe = ProbeMod,
        Breaker = BreakerMod,
        setStatus = setStatus,
        isAlive = function() return runtime.alive end,
        isDryRun = function() return store:get("dryRun") == true end,
    }

    local movement = MovementMod.new(ctx)
    ctx.movement = movement
    addCleanup(function() movement.destroy() end)

    -- ผูก debugLog และ noclip กับ Store (เส้นทางเดียว)
    local unsubDbg = store:subscribe("debugLog", function(v) log:setDebug(v == true) end)
    local unsubNoclip = store:subscribe("noclip", function(v) collision.setEnabled("user", v == true) end)
    collision.setEnabled("user", store:get("noclip") == true)
    addCleanup(unsubDbg)
    addCleanup(unsubNoclip)

    bootUi.set(70, "Registering features...")
    local featMgr = FeatureMod.new(ctx)
    addCleanup(function() featMgr.stopAll() end)

    local MonsterMod = loadModule("modules/features/monster.lua")
    local MineMod = loadModule("modules/features/mine.lua")
    local BossMod = loadModule("modules/features/boss.lua")
    local GuildBossMod = loadModule("modules/features/guild_boss.lua")
    local SellMod = loadModule("modules/features/sell.lua")
    local TeleportMod = loadModule("modules/features/teleport.lua")
    local ParryMod = loadModule("modules/features/parry.lua")
    local CometMod = loadModule("modules/features/comet.lua")
    local PresentsMod = loadModule("modules/features/presents.lua")
    local ClaimsMod = loadModule("modules/features/claims.lua")
    local ForgeMod = loadModule("modules/features/forge.lua")
    local InstanceMod = loadModule("modules/features/instance_mode.lua")
    local EventMod = loadModule("modules/features/event.lua")

    local monsterApi = MonsterMod.create(ctx)
    local mineApi = MineMod.create(monsterApi, forgeData)
    local bossApi = BossMod.create(forgeData)
    local guildApi = GuildBossMod.create(forgeData, BossMod.utils)
    local sellApi = SellMod.create(mineApi, forgeData)
    local tpApi = TeleportMod.create(ctx, forgeData)
    local parryApi = ParryMod.create(forgeData)
    local cometApi = CometMod.create(forgeData)
    local presentsApi = PresentsMod.create(forgeData)
    local claimApi = ClaimsMod.create(forgeData)
    local forgeApi = ForgeMod.create(forgeData)
    local raidApi = InstanceMod.create("raid", forgeData)
    local dungeonApi = InstanceMod.create("dungeon", forgeData)
    local eventApi = EventMod.create(forgeData)

    movement.registerBusyCheck(sellApi.isBusy)
    movement.registerBusyCheck(cometApi.busyCheck)
    movement.registerBusyCheck(presentsApi.busyCheck)
    movement.registerBusyCheck(forgeApi.busyCheck)

    local recMine = featMgr.register(mineApi)
    local recMob = featMgr.register(monsterApi)
    local recBoss = featMgr.register(bossApi)
    local recGuild = featMgr.register(guildApi)
    local recSell = featMgr.register(sellApi)
    local recParry = featMgr.register(parryApi)
    local recComet = featMgr.register(cometApi)
    local recPresents = featMgr.register(presentsApi)
    local recClaims = featMgr.register(claimApi)
    local recForge = featMgr.register(forgeApi)
    local recRaid = featMgr.register(raidApi)
    local recDungeon = featMgr.register(dungeonApi)
    local recEvent = featMgr.register(eventApi)

    -- ฟีเจอร์ที่มีสวิตช์เปิด/ปิดใน config: ถ้าเคยเปิดไว้ให้เริ่มทันที
    local function startIfSaved(rec, flag)
        if store:get(flag) == true then rec.start() end
    end
    startIfSaved(recSell, "autoSell")
    startIfSaved(recParry, "autoParry")
    startIfSaved(recComet, "autoComet")
    startIfSaved(recPresents, "autoPresents")
    startIfSaved(recClaims, "autoClaim")

    -- คุมเปิด/ปิดทุกโหมดฟาร์มตาม mining + mode ให้มีลูปเดียวทำงาน
    local function syncFarmMode()
        local allRecords = { recMine, recMob, recBoss, recGuild, recForge, recRaid, recDungeon, recEvent }
        local function stopAllExcept(keep)
            for i = 1, #allRecords do
                if allRecords[i] ~= keep then allRecords[i].stop() end
            end
        end
        if not store:get("mining") then
            stopAllExcept(nil)
            setStatus(lang.T("statusIdle"))
            return
        end
        local mode = store:get("mode")
        if mode == "guildBoss" then
            stopAllExcept(recGuild)
            if not theForge.isGuildBossAvailable(game.PlaceId) then
                recGuild.stop()
                setStatus(lang.T("guildUnsupported"))
                return
            end
            movement.setAbort(false)
            local okStart = recGuild.start()
            if not okStart then
                setStatus(lang.T("guildPaused"))
            end
        elseif mode == "boss" then
            stopAllExcept(recBoss)
            if not (forgeData.BOSSES and forgeData.BOSSES[game.PlaceId]) then
                recBoss.stop()
                setStatus(lang.T("bossUnsupported"))
                return
            end
            movement.setAbort(false)
            local okStart = recBoss.start()
            if not okStart then
                setStatus(lang.T("bossPaused"))
            end
        elseif mode == "mob" then
            stopAllExcept(recMob)
            movement.setAbort(false)
            recMob.start()
        elseif mode == "forge" then
            stopAllExcept(recForge)
            movement.setAbort(false)
            recForge.start()
        elseif mode == "raid" then
            stopAllExcept(recRaid)
            movement.setAbort(false)
            recRaid.start()
        elseif mode == "dungeon" then
            stopAllExcept(recDungeon)
            movement.setAbort(false)
            recDungeon.start()
        elseif mode == "event" then
            stopAllExcept(recEvent)
            movement.setAbort(false)
            recEvent.start()
        else
            stopAllExcept(recMine)
            movement.setAbort(false)
            recMine.start()
        end
    end

    -- รอตรวจสุขภาพเสร็จก่อนค่อยเริ่มฟาร์มครั้งแรก
    local healthReady = false
    local function onFarmChange()
        if healthReady then syncFarmMode() end
    end
    addCleanup(store:subscribe("mining", onFarmChange))
    addCleanup(store:subscribe("mode", onFarmChange))

    bootUi.set(85, "Building UI...")
    local ui = UiMod.new({
        store = store,
        lang = lang,
        binder = BinderMod,
        compat = compat,
        data = forgeData,
        onClose = runtime.stop,
    })
    addCleanup(function() ui.destroy() end)

    -- แท็บ 1: หน้าหลัก
    local tHome = ui.createTab("home", "tabHome")
    if not supported then
        tHome.label("unsupportedMap")
    end
    if not compat.canSave then
        tHome.label("memoryOnlyWarn")
    end
    local updateBanner = tHome.infoBox("v" .. VERSION .. " | " .. compat.executorName)
    statusBox = tHome.infoBox(lang.T("statusIdle"))

    tHome.toggle("btnStart", "mining")
    local isRaidPlace = game.PlaceId == theForge.config.target.raidPlaceId
    local modeChoices = {
        { value = "mine", labelKey = "modeMine" },
        { value = "mob", labelKey = "modeMob" },
        { value = "boss", labelKey = "modeBoss" },
    }
    if theForge.isGuildBossAvailable(game.PlaceId) then
        if theForge.isGuildPlace(game.PlaceId) then
            modeChoices = {
                { value = "guildBoss", labelKey = "modeGuildBoss" },
            }
        else
            modeChoices = {
                { value = "mine", labelKey = "modeMine" },
                { value = "mob", labelKey = "modeMob" },
                { value = "boss", labelKey = "modeBoss" },
                { value = "guildBoss", labelKey = "modeGuildBoss" },
            }
            if theForge.isIslandPlace(game.PlaceId) or isRaidPlace then
                modeChoices[#modeChoices + 1] = { value = "raid", labelKey = "modeRaid" }
                modeChoices[#modeChoices + 1] = { value = "dungeon", labelKey = "modeDungeon" }
                modeChoices[#modeChoices + 1] = { value = "event", labelKey = "modeEvent" }
            end
            if theForge.isIslandPlace(game.PlaceId) then
                modeChoices[#modeChoices + 1] = { value = "forge", labelKey = "modeForge" }
            end
        end
    end
    if isRaidPlace then
        modeChoices = {
            { value = "raid", labelKey = "modeRaid" },
            { value = "dungeon", labelKey = "modeDungeon" },
            { value = "event", labelKey = "modeEvent" },
            { value = "mine", labelKey = "modeMine" },
            { value = "mob", labelKey = "modeMob" },
        }
    end
    tHome.choice("lblMode", "mode", modeChoices)
    tHome.choice("lblLanguage", "lang", {
        { value = "EN", label = "English" },
        { value = "TH", label = "ไทย" },
    })
    tHome.toggle("lblDryRun", "dryRun")
    tHome.label("lblDryRunDesc")

    -- แท็บเฉพาะเกาะ 1-4 (ไม่แสดงบนเกาะ Guild)
    if theForge.isIslandPlace(game.PlaceId) then
        local tMine = ui.createTab("mine", "tabMine")
        local zonePick = tMine.multiSelect("lblZones", "areas", mineApi.collectZones)
        local orePick = tMine.multiSelect("lblOres", "ores", mineApi.collectOres)
        local rockPick = tMine.multiSelect("lblSkipRocks", "skipRocks", mineApi.collectRocks)
        tMine.toggle("lblHitCrit", "hitCrit")
        tMine.numberInput("lblRockTimeout", "rockTimeout", 5, 120)
        tMine.numberInput("lblStuckSec", "stuckSeconds", 2, 30)
        tMine.numberInput("lblOreSkipSec", "oreSkipSeconds", 10, 900)
        tMine.numberInput("lblSkipHpAbove", "skipHPAbove", 0, 100000000)
        tMine.button("btnClearSkips", mineApi.clearSkips)
        tMine.button("btnRefreshLists", function()
            zonePick.refresh()
            orePick.refresh()
            rockPick.refresh()
        end)

        -- แท็บ 3: ตีมอน
        local tMob = ui.createTab("mob", "tabMonster")
        tMob.multiSelect("lblMobZones", "mobAreas", mineApi.collectZones)
        tMob.multiSelect("lblMobs", "monsters", function()
            return monsterApi.collectMobNames(forgeData)
        end)
        tMob.toggle("lblMobInterrupt", "monsterInterrupt")
        tMob.numberInput("lblMobRange", "monsterRange", 5, 120)
        tMob.numberInput("lblMobTimeout", "monsterTimeout", 5, 120)

        -- แท็บ 4: ตีบอส (แสดงเฉพาะเกาะ 2, 3, 4 ที่มีข้อมูลบอส)
        local bossDef = forgeData.BOSSES and forgeData.BOSSES[game.PlaceId]
        if bossDef then
            local tBoss = ui.createTab("boss", "tabBoss")
            local bossStatusBox = tBoss.infoBox(
                lang.T("bossInfoTitle", bossDef.name) .. "\n" .. lang.T("bossInfoFlow") .. "\n" .. lang.T("bossInfoStart")
            )
            bossApi.setStatusCallback(bossStatusBox.setText)
            tBoss.choice("lblBossTier", "bossTier", {
                { value = 1, labelKey = "bossTier1" },
                { value = 2, labelKey = "bossTier2" },
                { value = 3, labelKey = "bossTier3" },
                { value = 4, labelKey = "bossTier4" },
            })
            tBoss.numberInput("lblBossTravelTimeout", "bossTravelTimeout", 5, 180)
            tBoss.numberInput("lblBossSpawnTimeout", "bossSpawnTimeout", 5, 120)
            tBoss.numberInput("lblBossFightTimeout", "bossFightTimeout", 10, 600)
            tBoss.numberInput("lblBossRetryInterval", "bossRetryInterval", 10, 600)
        end

        -- แท็บ 5: ขายของ
        local tSell = ui.createTab("sell", "tabSell")
        local sellStatusBox = tSell.infoBox(lang.T("sellIdle"))
        sellApi.setStatusCallback(sellStatusBox.setText)
        tSell.toggle("lblAutoSell", "autoSell")
        tSell.button("btnSellNow", function() sellApi.sellNow(ctx) end, true)
        tSell.multiSelect("lblSellRarities", "sellRarities", function()
            return forgeData.SELL_RARITIES
        end)
        tSell.numberInput("lblSellInterval", "sellInterval", 10, 600)
        tSell.numberInput("lblKeepOre", "keepOre", 0, 9999)

        -- แท็บ 5: วาร์ป
        local tTp = ui.createTab("tp", "tabTeleport")
        local tpStatusBox = tTp.infoBox(lang.T("tpIdle"))
        tpApi.setStatusCallback(tpStatusBox.setText)
        tTp.textInput("lblLoaderUrl", "loaderUrl")
        tTp.label("lblIslands")
        for i = 1, #forgeData.ISLANDS do
            local isl = forgeData.ISLANDS[i]
            tTp.button(isl.labelKey, function() tpApi.travelIsland(isl.num) end)
        end
        tTp.label("lblWaypoints")
        for i = 1, #forgeData.WAYPOINTS do
            local wp = forgeData.WAYPOINTS[i]
            tTp.button(wp.key, function() tpApi.teleportWaypoint(wp.dest) end)
        end
    end

    -- แท็บตัวช่วยเพิ่ม (parry / comet / claim / presents) แสดงบนเกาะและแผนที่ Raid
    if not theForge.isGuildPlace(game.PlaceId) and (theForge.isIslandPlace(game.PlaceId) or isRaidPlace) then
        local tAdd = ui.createTab("addons", "tabAddons")
        tAdd.label("addonInfo")

        tAdd.label("parryInfo")
        tAdd.toggle("lblAutoParry", "autoParry")
        tAdd.numberInput("lblParryRange", "parryRange", 3, 80)
        tAdd.numberInput("lblParryDelay", "parryDelayMs", 0, 2000)
        tAdd.numberInput("lblParryWindow", "parryWindowMs", 100, 3000)
        tAdd.toggle("lblParryFacingOnly", "parryFacingOnly")
        tAdd.toggle("lblParryEquipWeapon", "parryEquipWeapon")

        local cometStatusBox = tAdd.infoBox(lang.T("cometInfo"))
        cometApi.setStatusCallback(cometStatusBox.setText)
        tAdd.toggle("lblAutoComet", "autoComet")
        tAdd.numberInput("lblCometTimeout", "cometTimeout", 5, 120)
        tAdd.numberInput("lblCometHitDelay", "cometHitDelay", 80, 2000)
        tAdd.numberInput("lblCometStandoff", "cometStandoff", 1, 30)

        local claimStatusBox = tAdd.infoBox(lang.T("claimInfo"))
        claimApi.setStatusCallback(claimStatusBox.setText)
        tAdd.toggle("lblAutoClaim", "autoClaim")
        tAdd.numberInput("lblClaimInterval", "claimInterval", 5, 600)

        local presentsStatusBox = tAdd.infoBox(lang.T("presentsInfo"))
        presentsApi.setStatusCallback(presentsStatusBox.setText)
        tAdd.toggle("lblAutoPresents", "autoPresents")
        tAdd.numberInput("lblPresentsTimeout", "presentsTimeout", 5, 120)
        tAdd.numberInput("lblPresentsDelay", "presentsDelay", 50, 2000)

        local tRaid = ui.createTab("raid", "tabRaid")
        local raidStatusBox = tRaid.infoBox(lang.T("raidInfo"))
        raidApi.setStatusCallback(raidStatusBox.setText)
        tRaid.numberInput("lblRaidTier", "raidTier", 1, 15)
        tRaid.numberInput("lblRaidSize", "raidSize", 1, 4)
        tRaid.numberInput("lblRaidDelay", "raidDelay", 3, 120)
        tRaid.numberInput("lblRaidMaxSec", "raidMaxSec", 30, 1800)
        tRaid.toggle("lblRaidAutoPickCard", "raidAutoPickCard")

        local tDungeon = ui.createTab("dungeon", "tabDungeon")
        local dungeonStatusBox = tDungeon.infoBox(lang.T("dungeonInfo"))
        dungeonApi.setStatusCallback(dungeonStatusBox.setText)
        tDungeon.numberInput("lblDungeonTier", "dungeonTier", 1, 5)
        tDungeon.numberInput("lblDungeonSize", "dungeonSize", 1, 4)
        tDungeon.numberInput("lblDungeonDelay", "dungeonDelay", 3, 120)
        tDungeon.numberInput("lblDungeonMaxSec", "dungeonMaxSec", 30, 1800)
        tDungeon.toggle("lblDungeonAutoRevive", "dungeonAutoRevive")
        tDungeon.toggle("lblDungeonAutoVote", "dungeonAutoVote")
        tDungeon.toggle("lblDungeonSkipCutscene", "dungeonSkipCutscene")

        local tEvent = ui.createTab("event", "tabEvent")
        local eventStatusBox = tEvent.infoBox(lang.T("eventInfo"))
        eventApi.setStatusCallback(eventStatusBox.setText)
        tEvent.choice("lblEventDifficulty", "eventDifficulty", {
            { value = 1, labelKey = "eventDiffNormal" },
            { value = 2, labelKey = "eventDiffHard" },
        })
        tEvent.numberInput("lblEventSize", "eventSize", 1, 4)
        tEvent.numberInput("lblEventMaxSec", "eventMaxSec", 60, 1800)
        tEvent.numberInput("lblEventRetrySec", "eventRetrySec", 1, 30)
        tEvent.toggle("lblEventAutoRetry", "eventAutoRetry")
    end

    -- แท็บตีเหล็ก (เกาะ 1-4)
    if theForge.isIslandPlace(game.PlaceId) then
        local tForge = ui.createTab("forge", "tabForge")
        local forgeStatusBox = tForge.infoBox(lang.T("forgeInfo"))
        forgeApi.setStatusCallback(forgeStatusBox.setText)
        tForge.choice("lblForgeItemType", "forgeItemType", {
            { value = "Weapon", labelKey = "forgeTypeWeapon" },
            { value = "Armor", labelKey = "forgeTypeArmor" },
            { value = "Golem", labelKey = "forgeTypeGolem" },
        })
        tForge.numberInput("lblForgeOresPerForge", "forgeOresPerForge", 3, 10)
        tForge.toggle("lblForgePerfect", "forgePerfect")
        tForge.toggle("lblForgeDoMelt", "forgeDoMelt")
        tForge.toggle("lblForgeDoPour", "forgeDoPour")
        tForge.toggle("lblForgeDoMold", "forgeDoMold")
        tForge.toggle("lblForgeDoHammer", "forgeDoHammer")
        tForge.toggle("lblForgeDoAccept", "forgeDoAccept")
    end

    -- แท็บตีบอสกิลด์ (แสดงทั้งเกาะ 1-4 และเกาะ Guild)
    if theForge.isGuildBossAvailable(game.PlaceId) then
        local tGuild = ui.createTab("guildBoss", "tabGuildBoss")
        local guildStatusBox = tGuild.infoBox(
            lang.T("guildInfoTitle", forgeData.GUILD_BOSS.baseName) .. "\n"
            .. lang.T("guildInfoFlow") .. "\n"
            .. lang.T("guildInfoStart")
        )
        guildApi.setStatusCallback(guildStatusBox.setText)
        tGuild.numberInput("lblBossTravelTimeout", "bossTravelTimeout", 5, 180)
        tGuild.numberInput("lblBossSpawnTimeout", "bossSpawnTimeout", 5, 120)
        tGuild.numberInput("lblBossFightTimeout", "bossFightTimeout", 10, 600)
        tGuild.numberInput("lblBossRetryInterval", "bossRetryInterval", 10, 600)
    end

    -- แท็บ 6: ตั้งค่า
    local tSet = ui.createTab("settings", "tabSettings")
    tSet.choice("lblTheme", "uiTheme", {
        { value = "Dark Red", label = "Dark Red" },
        { value = "Dark Slate", label = "Dark Slate" },
    })
    tSet.toggle("lblNoclip", "noclip")
    tSet.toggle("lblDebugLog", "debugLog")
    tSet.numberInput("lblTweenSpeed", "tweenSpeed", 10, 150)
    tSet.choice("lblAttackSide", "attackSide", {
        { value = "top", labelKey = "sideTop" },
        { value = "side", labelKey = "sideSide" },
        { value = "bottom", labelKey = "sideBottom" },
    })
    tSet.numberInput("lblOffsetX", "attackOffsetX", -50, 50)
    tSet.numberInput("lblOffsetY", "attackOffsetY", -50, 50)
    tSet.numberInput("lblOffsetZ", "attackOffsetZ", -50, 50)
    tSet.numberInput("lblHitDelay", "hitDelay", 0.01, 2)

    -- แท็บ 7: ตรวจสุขภาพ + สแกน Remote + คัดลอกรายงานบั๊ก
    local tHealth = ui.createTab("health", "tabHealth")
    local healthBox = tHealth.infoBox("")
    local remoteScanResult = {}

    local function buildDoctorMeta()
        return {
            version = VERSION,
            executor = compat.executorName,
            mode = compat.modeSummary(),
            missingApi = compat.missing,
            activeFeatures = featMgr.getActiveNames(),
            pausedFeatures = featMgr.getPausedNames(),
        }
    end

    local function runDoctorUi()
        healthBox.setText(log:doctor(buildDoctorMeta()))
    end

    tHealth.button("btnDoctor", runDoctorUi, true)
    tHealth.button("btnCopyReport", function()
        local report = log:buildBugReport(buildDoctorMeta())
        local ok = compat.copyText(report)
        setStatus(lang.T(ok and "copiedOk" or "copiedNoApi"))
    end)
    tHealth.button("btnScanRemotes", function()
        remoteScanResult = tpApi.scanRemotes()
        local header = lang.T("scanDone", #remoteScanResult)
        local preview = { header }
        for i = 1, math.min(#remoteScanResult, 25) do
            preview[#preview + 1] = remoteScanResult[i]
        end
        healthBox.setText(table.concat(preview, "\n"))
    end)
    tHealth.button("btnCopyRemotes", function()
        if #remoteScanResult == 0 then
            remoteScanResult = tpApi.scanRemotes()
        end
        local ok = compat.copyText(table.concat(remoteScanResult, "\n"))
        setStatus(lang.T(ok and "copiedOk" or "copiedNoApi"))
    end)

    -- ตรวจของสำคัญในแผนที่แบบไม่บล็อกการเปิด UI
    if supported then
        task.spawn(function()
            local res = theForge.healthCheck()
            if not runtime.alive then return end
            if res.ok then
                healthBox.setText(lang.T("healthAllOk") .. "\n\n" .. log:doctor(buildDoctorMeta()))
            else
                local lines = { lang.T("healthMissingTitle") }
                for i = 1, #res.missing do
                    local m = res.missing[i]
                    lines[#lines + 1] = "- " .. m.name .. (m.feature and (" (" .. m.feature .. ")") or "")
                end
                for featId in pairs(res.disabledFeatures) do
                    featMgr.disableByHealth(featId)
                end
                healthBox.setText(table.concat(lines, "\n"))
            end
            healthReady = true
            syncFarmMode()
        end)
    else
        runDoctorUi()
        healthReady = true
        syncFarmMode()
    end

    -- เช็คเวอร์ชันล่าสุดจาก GitHub แบบไม่บล็อกการเปิดสคริปต์
    task.spawn(function()
        if USER == "YOUR_USER" or REPO == "YOUR_REPO" then return end
        local body = fetchText(BASE .. "main.lua")
        if type(body) ~= "string" then return end
        local remoteVer = body:match('local%s+VERSION%s*=%s*"([^"]+)"')
        if remoteVer and remoteVer ~= VERSION and runtime.alive then
            updateBanner.setText(lang.T("updateAvailable", remoteVer, VERSION))
        end
    end)

    bootUi.set(100, "Ready")
    task.wait(0.15)
    bootUi.destroy()
end)

if not okBoot then
    bootUi.set(100, "Error: " .. tostring(errBoot))
    warn("[GarntForgeHub] Boot failed:", errBoot)
    task.delay(4, function()
        runtime.stop()
    end)
end
