-- ฟีเจอร์ตีบอสกิลด์: ไปเกาะ Guild -> บินไปประตู -> สร้างห้อง -> ยืนยันเรียกบอส -> รอและตีบอส -> กลับจากเกาะ
local Players = game:GetService("Players")

local GuildBoss = {}

local function isOkReply(res)
    if res == true then return true end
    if type(res) ~= "table" then return false end
    if res.Ok == true or res[1] == true then return true end
    local first = res[1]
    return type(first) == "table" and first.Ok == true
end

function GuildBoss.create(data, utils)
    local baseName = utils.baseName
    local isCharAlive = utils.isCharAlive
    local findWorkspacePath = utils.findWorkspacePath
    local partOf = utils.partOf
    local bossHitPart = utils.bossHitPart
    local bossAlive = utils.bossAlive

    local activeCtx = nil
    local activeCleanup = nil
    local statusFn = nil

    local function emitStatus(ctx, key, ...)
        local text = ctx.lang.T(key, ...)
        if statusFn then pcall(statusFn, text) end
        ctx.setStatus(text)
    end

    local function enable(ctx)
        activeCtx = ctx
        local lp = Players.LocalPlayer
        local mv = ctx.movement
        local store = ctx.store
        local config = ctx.config
        local tuning = ctx.gameDef.config.tuning
        local targetCfg = ctx.gameDef.config.target
        local gatePath = ctx.gameDef.paths.guildBossGate
        local bossBase = (data and data.GUILD_BOSS and data.GUILD_BOSS.baseName) or "Fallen Guardian"

        if not ctx.gameDef.isGuildBossAvailable(game.PlaceId) then
            emitStatus(ctx, "guildUnsupported")
            return
        end

        local state = "WAIT_CHAR"
        local retryAt = 0
        local stepDeadline = 0
        local spawnDeadline = 0
        local fightDeadline = 0
        local nextBossScanAt = 0
        local summonAt = 0
        local nextLeaveAt = 0
        local roundChar = nil
        local fightChar = nil
        local targetBoss = nil
        local targetPart = nil
        local targetHumanoid = nil
        local gateNode = nil
        local gatePart = nil
        local gateGoal = nil
        local livingRef = nil
        local spawnedSnapshot = nil
        local needSetupLogged = false
        local leaveErrorLogged = false
        local leaveQueued = false

        -- ลิงก์สคริปต์สำหรับเปิดต่อหลังย้ายเกาะ: ถ้าผู้ใช้ไม่กรอก ใช้ลิงก์ GitHub ของสคริปต์นี้
        local function scriptUrl()
            local url = (tostring(store:get("loaderUrl") or ""):gsub("^%s+", ""):gsub("%s+$", ""))
            if url == "" then url = tostring(ctx.defaultLoaderUrl or "") end
            return url
        end

        local function retrySec()
            return math.max(1, math.floor(tonumber(store:get("bossRetryInterval")) or 60))
        end

        -- บอสกิลด์พัก 6 ชั่วโมงต่อรอบหลังกลับจากเกาะ
        local function guildCooldownSec()
            return math.max(1, math.floor(tonumber(tuning.guildBossCooldownHours) or 6)) * 3600
        end

        local function minutesLeft(sec)
            return math.max(1, math.ceil(sec / 60))
        end

        local function releaseAll()
            if not mv then return end
            mv.cancelCombat()
            mv.setCritFn(nil)
            mv.releaseHover()
        end

        local function clearPending(save)
            store:set("guildBossResumeAt", 0, true)
            if save and config and config.saveNow then
                pcall(config.saveNow)
            end
        end

        local function resetRound()
            targetBoss = nil
            targetPart = nil
            targetHumanoid = nil
            spawnedSnapshot = nil
            roundChar = nil
            fightChar = nil
            stepDeadline = 0
            spawnDeadline = 0
            fightDeadline = 0
            nextBossScanAt = 0
            summonAt = 0
            nextLeaveAt = 0
            needSetupLogged = false
            leaveErrorLogged = false
            leaveQueued = false
        end

        local function enterCooldown(event, reason, statusKey, ...)
            releaseAll()
            resetRound()
            retryAt = os.clock() + retrySec()
            state = "COOLDOWN"
            ctx.log:warn("guildBoss", event, { reason = tostring(reason) })
            emitStatus(ctx, statusKey, ...)
        end

        -- สคริปต์ที่เพิ่งโหลดกลับมาหลังกลับจากเกาะให้รอคูลดาวน์ต่อจากรอบก่อน
        local savedUntil = tonumber(store:get("guildBossCooldownUntil")) or 0
        local nowEpoch = os.time()
        if savedUntil > nowEpoch then
            local left = savedUntil - nowEpoch
            retryAt = os.clock() + left
            state = "COOLDOWN"
            emitStatus(ctx, "guildStatusDone", minutesLeft(left))
        elseif savedUntil > 0 then
            store:set("guildBossCooldownUntil", 0, true)
        end

        activeCleanup = function()
            if state == "TRAVEL" or state == "WAIT_TRAVEL" then
                clearPending(true)
            end
        end

        -- มาถึงเกาะ Guild แล้วไม่ต้องจำสถานะข้ามแผนที่อีก กันค้างจากรอบก่อน
        if ctx.gameDef.isGuildPlace(game.PlaceId) and (tonumber(store:get("guildBossResumeAt")) or 0) > 0 then
            clearPending(true)
        end

        local function ensureGate()
            if gateNode and gateNode:IsDescendantOf(workspace)
                and gatePart and gatePart:IsDescendantOf(workspace) and gateGoal then
                return gateNode, gatePart
            end
            gateNode, gatePart, gateGoal = nil, nil, nil
            local node = findWorkspacePath(gatePath.base)
            if not node then return nil, nil end
            if gatePath.prompt and not node:FindFirstChild(gatePath.prompt) then return nil, nil end
            local p = partOf(node)
            if not p then return nil, nil end
            gateNode, gatePart = node, p
            gateGoal = p.Position + Vector3.new(0, tuning.bossGateHeight or 3, 0)
            return gateNode, gatePart
        end

        local function atGate()
            local r = mv.hrp()
            if not r or not gateGoal then return false end
            return (r.Position - gateGoal).Magnitude <= (tuning.bossGateReach or 8)
        end

        local function getLiving()
            if livingRef and livingRef:IsDescendantOf(workspace) then return livingRef end
            livingRef = workspace:FindFirstChild("Living")
            return livingRef
        end

        local function snapshotLiving()
            local snap = {}
            local living = getLiving()
            if living then
                local ok, kids = pcall(function() return living:GetChildren() end)
                if ok then
                    for i = 1, #kids do
                        snap[kids[i]] = true
                    end
                end
            end
            return snap
        end

        local function isPlayerCharacter(m)
            if lp.Character == m then return true end
            local ok, plr = pcall(Players.GetPlayerFromCharacter, Players, m)
            return ok and plr ~= nil
        end

        local function isBossCandidate(m)
            if not m or not m:IsDescendantOf(workspace) then return false end
            if not (m:IsA("Model") or m:IsA("BasePart")) then return false end
            if isPlayerCharacter(m) then return false end
            local hum = m:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health <= 0 then return false end
            local nameOk = baseName(m.Name) == bossBase
            if not hum and not nameOk then return false end
            return bossAlive(m)
        end

        -- บอสชื่อสุ่มได้: เอาตัวที่เพิ่งโผล่ใน Living หลังสั่งเรียกก่อน แล้วค่อยดูชื่อหลักที่ยืนยันว่า Fallen Guardian
        local function findSpawnedBoss()
            local living = getLiving()
            if not living then return nil end
            local snap = spawnedSnapshot or {}
            local list = living:GetChildren()
            for i = 1, #list do
                local m = list[i]
                if not snap[m] and isBossCandidate(m) then return m end
            end
            for i = 1, #list do
                local m = list[i]
                if baseName(m.Name) == bossBase and isBossCandidate(m) then return m end
            end
            return nil
        end

        local function step(gen)
            if not ctx.isCurrent(gen) then return end
            if not store:get("mining") or store:get("mode") ~= "guildBoss" then
                releaseAll()
                task.wait(0.2)
                return
            end

            if state == "COOLDOWN" then
                if os.clock() >= retryAt then
                    if (tonumber(store:get("guildBossCooldownUntil")) or 0) > 0 then
                        store:set("guildBossCooldownUntil", 0, true)
                        if config and config.saveNow then pcall(config.saveNow) end
                    end
                    resetRound()
                    state = "WAIT_CHAR"
                end
                return
            end

            if state == "DONE" then return end

            if mv.isExternalBusy() then
                mv.markProgress()
                task.wait(0.2)
                return
            end

            -- โหมดทดลอง: อธิบายสิ่งที่จะทำอย่างเดียว ไม่วาร์ป ไม่บิน ไม่ส่งคำสั่ง ไม่ตี
            if ctx.isDryRun() then
                if state == "TRAVEL" or state == "WAIT_TRAVEL" then
                    clearPending(false)
                end
                releaseAll()
                resetRound()
                state = "WAIT_CHAR"
                ctx.log:logDecision("guildBoss", "guild_boss", "dry_run", "จะไปเกาะ Guild บินไปประตู สร้างห้อง เรียกบอส ตีบอส แล้วกลับ")
                emitStatus(ctx, "guildStatusDryRun")
                task.wait(0.8)
                return
            end

            if state == "WAIT_CHAR" then
                resetRound()
                if not isCharAlive(lp, nil) then
                    emitStatus(ctx, "guildStatusWaitChar")
                    return
                end
                roundChar = lp.Character
                if ctx.gameDef.isGuildPlace(game.PlaceId) then
                    mv.setAbort(false)
                    state = "FLY_GATE"
                    stepDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                elseif ctx.gameDef.isIslandPlace(game.PlaceId) then
                    state = "TRAVEL"
                else
                    emitStatus(ctx, "guildUnsupported")
                    store:set("mining", false)
                    return
                end
                return
            end

            if state == "WAIT_BOSS" or state == "LEAVE" then
                if state == "WAIT_BOSS" and not isCharAlive(lp, nil) then
                    if os.clock() > spawnDeadline then
                        enterCooldown("spawn_timeout", "character not ready", "guildStatusSpawnTimeout", retrySec())
                    else
                        emitStatus(ctx, "guildStatusWaitChar")
                    end
                    return
                end
                if state == "WAIT_BOSS" then
                    roundChar = lp.Character
                    mv.setAbort(false)
                elseif not isCharAlive(lp, nil) then
                    emitStatus(ctx, "guildStatusWaitChar")
                    return
                end
            elseif not isCharAlive(lp, roundChar) then
                releaseAll()
                resetRound()
                state = "WAIT_CHAR"
                return
            end

            if state == "TRAVEL" then
                if ctx.gameDef.isGuildPlace(game.PlaceId) then
                    state = "FLY_GATE"
                    stepDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                    return
                end
                local url = scriptUrl()
                local canQueue = ctx.compat.api and type(ctx.compat.api.queueTeleport) == "function"
                if url == "" or not ctx.compat.canSave or not canQueue then
                    if not needSetupLogged then
                        needSetupLogged = true
                        ctx.log:warn("guildBoss", "need_setup", {
                            hasUrl = url ~= "",
                            canSave = ctx.compat.canSave == true,
                            canQueue = canQueue == true,
                        })
                    end
                    emitStatus(ctx, "guildStatusNeedSetup")
                    task.wait(0.5)
                    return
                end
                needSetupLogged = false
                local rDef = ctx.gameDef.remotes.guildTravel
                local remote = ctx.gameDef.findRemote(rDef.service, rDef.name)
                if not remote then
                    enterCooldown("travel_remote_missing", "TravelToIsland not found", "guildStatusTravelFail", retrySec())
                    return
                end
                if not isCharAlive(lp, roundChar) then
                    releaseAll()
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                local pendingAt = os.time() + (tuning.guildPendingSec or 180)
                store:set("guildBossResumeAt", pendingAt, true)
                if config and config.saveNow then
                    local okSave = config.saveNow()
                    if okSave == false then
                        clearPending(false)
                        emitStatus(ctx, "guildStatusNeedSetup")
                        ctx.log:warn("guildBoss", "pending_save_failed", {})
                        return
                    end
                end
                local queued = ctx.compat.queueOnTeleport(ctx.compat.buildLoaderCode(url))
                if not queued then
                    clearPending(true)
                    emitStatus(ctx, "guildStatusNeedSetup")
                    ctx.log:warn("guildBoss", "queue_failed", {})
                    return
                end
                emitStatus(ctx, "guildStatusTravel")
                ctx.log:logDecision("guildBoss", "guild_boss", "travel", "จะไปเกาะ Guild")
                local ok, res = ctx.gameDef.invokeWithTimeout(
                    remote,
                    tuning.bossRemoteTimeout or 5,
                    function() return ctx.isCurrent(gen) and isCharAlive(lp, roundChar) end
                )
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll()
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                if not (ok and isOkReply(res)) then
                    clearPending(true)
                    enterCooldown("travel_rejected", "res=" .. tostring(res), "guildStatusTravelFail", retrySec())
                    return
                end
                ctx.log:info("guildBoss", "travel_accepted", { queued = queued })
                state = "WAIT_TRAVEL"
                stepDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                return
            end

            if state == "WAIT_TRAVEL" then
                if ctx.gameDef.isGuildPlace(game.PlaceId) then
                    if (tonumber(store:get("guildBossResumeAt")) or 0) > 0 then
                        clearPending(true)
                    end
                    state = "FLY_GATE"
                    stepDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                    return
                end
                if os.clock() > stepDeadline then
                    clearPending(true)
                    enterCooldown("travel_timeout", "place did not change", "guildStatusTravelTimeout", retrySec())
                    return
                end
                emitStatus(ctx, "guildStatusTraveling")
                return
            end

            if state == "FLY_GATE" then
                if not ctx.gameDef.isGuildPlace(game.PlaceId) then
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                mv.setAbort(false)
                local node, part = ensureGate()
                if not node or not part then
                    enterCooldown("gate_missing", "GuildBossGate not found", "guildStatusGateMissing", retrySec())
                    return
                end
                if stepDeadline == 0 then
                    stepDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                end
                if os.clock() > stepDeadline then
                    enterCooldown("travel_timeout", "could not reach guild gate in time", "guildStatusTravelTimeout", retrySec())
                    return
                end
                emitStatus(ctx, "guildStatusFly")
                local reached = mv.moveTo(gateGoal, function()
                    return ctx.isCurrent(gen)
                        and not ctx.isDryRun()
                        and isCharAlive(lp, roundChar)
                        and gatePart ~= nil and gatePart.Parent ~= nil
                        and os.clock() <= stepDeadline
                end)
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll()
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                if os.clock() > stepDeadline then
                    enterCooldown("travel_timeout", "could not reach guild gate in time", "guildStatusTravelTimeout", retrySec())
                    return
                end
                if mv.isExternalBusy() then
                    mv.markProgress()
                    task.wait(0.2)
                    return
                end
                if not reached then
                    if not gatePart or not gatePart.Parent then gateGoal = nil end
                    return
                end
                if not atGate() then return end
                state = "PROMPT"
                return
            end

            if state == "PROMPT" then
                if not ctx.gameDef.isGuildPlace(game.PlaceId) then
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                local node, part = ensureGate()
                if not node or not part then
                    enterCooldown("gate_missing", "GuildBossGate not found", "guildStatusGateMissing", retrySec())
                    return
                end
                if not atGate() then
                    state = "FLY_GATE"
                    stepDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                    return
                end
                local rDef = ctx.gameDef.remotes.proximityFunctional
                local remote = ctx.gameDef.findRemote(rDef.service, rDef.name)
                if not remote then
                    enterCooldown("prompt_remote_missing", "ProximityService Functionals not found", "guildStatusCreateFail", retrySec())
                    return
                end
                emitStatus(ctx, "guildStatusCreate")
                ctx.log:logDecision("guildBoss", "guild_boss", "create_room", "จะกดสร้างห้องบอสที่ประตู")
                local ok, res = ctx.gameDef.invokeWithTimeout(
                    remote,
                    tuning.bossRemoteTimeout or 5,
                    function() return ctx.isCurrent(gen) and isCharAlive(lp, roundChar) end,
                    node
                )
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll()
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                if not ok then
                    enterCooldown("create_rejected", "err=" .. tostring(res), "guildStatusCreateFail", retrySec())
                    return
                end
                ctx.log:info("guildBoss", "room_created", {})
                summonAt = os.clock() + (tuning.guildConfirmDelay or 0.5)
                state = "SUMMON"
                return
            end

            if state == "SUMMON" then
                if os.clock() < summonAt then return end
                if not atGate() then
                    state = "FLY_GATE"
                    stepDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                    return
                end
                local rDef = ctx.gameDef.remotes.guildSummon
                local remote = ctx.gameDef.findRemote(rDef.service, rDef.name)
                if not remote then
                    enterCooldown("summon_remote_missing", "SummonBoss not found", "guildStatusSummonFail", retrySec())
                    return
                end
                if not getLiving() then
                    enterCooldown("living_missing", "Workspace.Living not found", "guildStatusSummonFail", retrySec())
                    return
                end
                emitStatus(ctx, "guildStatusSummon")
                spawnedSnapshot = snapshotLiving()
                ctx.log:logDecision("guildBoss", "guild_boss", "summon", "จะยืนยันเรียกบอสกิลด์")
                local ok, res = ctx.gameDef.invokeWithTimeout(
                    remote,
                    tuning.bossRemoteTimeout or 5,
                    function() return ctx.isCurrent(gen) and isCharAlive(lp, roundChar) end
                )
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll()
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                if not (ok and isOkReply(res)) then
                    enterCooldown("summon_rejected", "res=" .. tostring(res), "guildStatusSummonFail", retrySec())
                    return
                end
                ctx.log:info("guildBoss", "summon_accepted", {})
                targetBoss, targetPart, targetHumanoid = nil, nil, nil
                nextBossScanAt = 0
                spawnDeadline = os.clock() + (store:get("bossSpawnTimeout") or 20)
                state = "WAIT_BOSS"
                return
            end

            if state == "WAIT_BOSS" then
                local now = os.clock()
                if targetBoss == nil and now >= nextBossScanAt then
                    nextBossScanAt = now + (tuning.bossStepInterval or 0.2)
                    local found = findSpawnedBoss()
                    if found then
                        local part = bossHitPart(found)
                        if part then
                            targetBoss = found
                            targetPart = part
                            targetHumanoid = found:FindFirstChildOfClass("Humanoid")
                            fightChar = lp.Character
                            fightDeadline = os.clock() + (store:get("bossFightTimeout") or 120)
                            state = "FIGHT"
                            return
                        end
                    end
                end
                if os.clock() > spawnDeadline then
                    enterCooldown("spawn_timeout", "guild boss did not appear", "guildStatusSpawnTimeout", retrySec())
                    return
                end
                emitStatus(ctx, "guildStatusWaitBoss")
                return
            end

            if state == "FIGHT" then
                if not targetBoss then
                    state = "WAIT_BOSS"
                    return
                end
                local gone = not targetBoss:IsDescendantOf(workspace)
                local dead = targetHumanoid ~= nil and targetHumanoid.Health <= 0
                if gone or dead then
                    releaseAll()
                    targetBoss, targetPart, targetHumanoid = nil, nil, nil
                    state = "LEAVE"
                    nextLeaveAt = 0
                    ctx.log:info("guildBoss", gone and "boss_gone" or "boss_dead", {})
                    emitStatus(ctx, gone and "guildStatusBossGone" or "guildStatusBossDead")
                    return
                end
                local now = os.clock()
                if now >= fightDeadline then
                    enterCooldown("fight_timeout", "fight time limit reached", "guildStatusFightTimeout", retrySec())
                    return
                end
                local remaining = fightDeadline - now
                if not mv.ensureModeTool("mob") then
                    emitStatus(ctx, "statusNoWeapon")
                    ctx.log:logDecision("guildBoss", "guild_boss", "no_weapon", "ไม่เจออาวุธที่ต้องใช้ในกระเป๋า")
                    task.wait(0.5)
                    return
                end
                emitStatus(ctx, "guildStatusAttack")
                if not targetPart or not targetPart:IsDescendantOf(targetBoss) then
                    targetPart = bossHitPart(targetBoss)
                end
                if not targetPart then
                    targetBoss, targetHumanoid = nil, nil
                    state = "WAIT_BOSS"
                    return
                end
                local function bossPartFn()
                    if not targetBoss or not targetBoss:IsDescendantOf(workspace)
                        or not targetPart or not targetPart:IsDescendantOf(targetBoss) then return nil end
                    return targetPart
                end
                local function bossIsAlive()
                    if not targetBoss or not targetBoss:IsDescendantOf(workspace) then return false end
                    if targetHumanoid and targetHumanoid.Health <= 0 then return false end
                    return bossPartFn() ~= nil
                end
                local function bossShouldContinue()
                    return ctx.isCurrent(gen) and store:get("mining") == true
                        and store:get("mode") == "guildBoss" and not ctx.isDryRun()
                        and isCharAlive(lp, fightChar) and os.clock() < fightDeadline
                end
                mv.combatAttack(bossPartFn, {
                    toolArg = targetCfg.weaponArg,
                    isAlive = bossIsAlive,
                    shouldContinue = bossShouldContinue,
                    keepHover = true,
                    timeout = remaining,
                })
                return
            end

            if state == "LEAVE" then
                if not isCharAlive(lp, nil) then
                    emitStatus(ctx, "guildStatusWaitChar")
                    return
                end
                roundChar = lp.Character
                if os.clock() < nextLeaveAt then return end
                local rDef = ctx.gameDef.remotes.guildLeave
                local remote = ctx.gameDef.findRemote(rDef.service, rDef.name)
                if not remote then
                    emitStatus(ctx, "guildStatusLeaveMissing")
                    if not leaveErrorLogged then
                        leaveErrorLogged = true
                        ctx.log:error("guildBoss", "leave_remote_missing", {})
                    end
                    nextLeaveAt = os.clock() + (tuning.guildLeaveRetrySec or 3)
                    return
                end
                emitStatus(ctx, "guildStatusLeave")
                ctx.log:logDecision("guildBoss", "guild_boss", "leave", "จะกลับจากเกาะ Guild")
                if not leaveQueued then
                    leaveQueued = true
                    local url = scriptUrl()
                    local canQueue = ctx.compat.api and type(ctx.compat.api.queueTeleport) == "function"
                    if url ~= "" and canQueue then
                        ctx.compat.queueOnTeleport(ctx.compat.buildLoaderCode(url))
                    end
                end
                local ok, res = ctx.gameDef.invokeWithTimeout(
                    remote,
                    tuning.bossRemoteTimeout or 5,
                    function() return ctx.isCurrent(gen) and isCharAlive(lp, roundChar) end
                )
                if not ctx.isCurrent(gen) then return end
                if ok and isOkReply(res) then
                    ctx.log:info("guildBoss", "leave_accepted", {})
                    local cooldown = guildCooldownSec()
                    store:set("guildBossCooldownUntil", os.time() + cooldown, true)
                    if config and config.saveNow then pcall(config.saveNow) end
                    retryAt = os.clock() + cooldown
                    state = "COOLDOWN"
                    emitStatus(ctx, "guildStatusDone", minutesLeft(cooldown))
                    return
                end
                emitStatus(ctx, "guildStatusLeaveFail")
                ctx.log:warn("guildBoss", "leave_failed", { res = tostring(res) })
                nextLeaveAt = os.clock() + (tuning.guildLeaveRetrySec or 3)
                return
            end
        end

        local function safeStep(gen)
            local ok, err = pcall(step, gen)
            if not ok then
                if ctx.isCurrent(gen) then
                    releaseAll()
                    resetRound()
                    retryAt = os.clock() + retrySec()
                    state = "COOLDOWN"
                    emitStatus(ctx, "guildStatusRetry", retrySec())
                end
                error(err, 0)
            end
        end

        local function onRespawn()
            releaseAll()
            if state == "WAIT_BOSS" then
                roundChar = nil
                fightChar = nil
                targetBoss = nil
                targetPart = nil
                targetHumanoid = nil
            elseif state == "LEAVE" then
                roundChar = nil
            elseif state == "COOLDOWN" then
                roundChar = nil
            else
                resetRound()
                state = "WAIT_CHAR"
            end
        end
        if ctx.Connect then
            ctx.Connect(lp.CharacterAdded, onRespawn)
        end

        ctx.Spawn(function(gen)
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    safeStep(gen)
                    return true
                end)
                if not ctx.isCurrent(gen) then break end
                task.wait(tuning.bossStepInterval)
            end
        end)
    end

    local function disable()
        local ctx = activeCtx
        activeCtx = nil
        if ctx and ctx.movement then
            local mv = ctx.movement
            mv.cancelCombat()
            mv.releaseHover()
            mv.setAbort(true)
        end
        local fn = activeCleanup
        activeCleanup = nil
        if fn then pcall(fn) end
    end

    return {
        id = "guildBoss",
        requires = {},
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
    }
end

return GuildBoss
