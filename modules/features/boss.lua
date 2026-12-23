-- ฟีเจอร์ตีบอสเกาะ 2, 3, 4: วาร์ปไปจุดที่กำหนด -> บินไปประตูสร้างห้อง -> สร้างห้อง เลือกระดับ เปิดห้อง -> รอและตีบอส
local Players = game:GetService("Players")

local Boss = {}

-- ตัดเลขท้ายชื่อ เช่น "Skeleton King62" -> "Skeleton King"
local function baseName(name)
    local base = tostring(name):gsub("[%s_%-]*%d+$", "")
    return base ~= "" and base or tostring(name)
end

local characterRefs = {}
local function isCharAlive(lp, expectedChar)
    local c = lp.Character
    if not c or (expectedChar ~= nil and c ~= expectedChar) then return false end
    if characterRefs.character ~= c or not characterRefs.humanoid or not characterRefs.humanoid.Parent
        or not characterRefs.root or not characterRefs.root.Parent then
        characterRefs.character = c
        characterRefs.humanoid = c:FindFirstChildOfClass("Humanoid")
        characterRefs.root = c:FindFirstChild("HumanoidRootPart")
    end
    return characterRefs.humanoid ~= nil and characterRefs.humanoid.Health > 0 and characterRefs.root ~= nil
end

-- หา instance ตาม path คั่นด้วยจุด โดยไม่รอ (path มาจาก games/the_forge.lua)
local function findWorkspacePath(dotPath)
    local node = workspace
    for part in string.gmatch(tostring(dotPath or ""), "[^%.]+") do
        if not node then return nil end
        node = node:FindFirstChild(part)
    end
    return node
end

local function partOf(node)
    if not node then return nil end
    if node:IsA("BasePart") then return node end
    if node:IsA("Model") then
        if node.PrimaryPart then return node.PrimaryPart end
        return node:FindFirstChildWhichIsA("BasePart", true)
    end
    -- จุดสร้างห้องของเกาะ 3 และ 4 เป็น Attachment อยู่ในชิ้นส่วนหลัก ให้ใช้ชิ้นส่วนแม่แทน
    local cur = node.Parent
    for _ = 1, 6 do
        if not cur then break end
        if cur:IsA("BasePart") then return cur end
        if cur:IsA("Model") then
            if cur.PrimaryPart then return cur.PrimaryPart end
            return cur:FindFirstChildWhichIsA("BasePart", true)
        end
        cur = cur.Parent
    end
    return node:FindFirstChildWhichIsA("BasePart", true)
end

-- จุดที่ใช้ตีบอส: หา Hitbox ก่อน แล้วค่อย LowerTorso -> HumanoidRootPart -> PrimaryPart -> BasePart แรก
local function bossHitPart(m)
    if not m or not m.Parent then return nil end
    local hit = m:FindFirstChild("Hitbox", true)
    if hit and hit:IsA("BasePart") then return hit end
    local lower = m:FindFirstChild("LowerTorso", true)
    if lower and lower:IsA("BasePart") then return lower end
    local root = m:FindFirstChild("HumanoidRootPart", true)
    if root and root:IsA("BasePart") then return root end
    return partOf(m)
end

local function bossAlive(m)
    if not m or not m:IsDescendantOf(workspace) then return false end
    local hum = m:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health <= 0 then return false end
    return bossHitPart(m) ~= nil
end

-- ---------- ส่วนอ่านเลือดและสถานะเสาโล่ (จากของเดิมที่ยืนยันแล้ว) ----------
local function readHpValue(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then
        return tonumber((v:gsub(",", "")):match("%-?%d+%.?%d*"))
    end
    return nil
end

local function healthFromObject(obj, take)
    if not obj then return end
    local keys = { "Health", "HP", "CurrentHealth", "health", "hp" }
    for i = 1, #keys do
        local ok, v = pcall(function() return obj:GetAttribute(keys[i]) end)
        if ok then take(readHpValue(v)) end
    end
    if obj:IsA("Humanoid") then take(obj.Health) end
    if obj:IsA("ValueBase") then
        local n = obj.Name
        if n == "Health" or n == "HP" or n == "CurrentHealth" or n == "rockHP" then
            take(readHpValue(obj.Value))
        end
    end
    if obj:IsA("TextLabel") or obj:IsA("TextBox") then
        local n = obj.Name
        if n == "rockHP" or n == "HP" or n == "Health" then
            local ok, t = pcall(function() return obj.Text end)
            if ok then take(readHpValue(t)) end
        end
    end
end

local function shieldFolder()
    local rocks = workspace:FindFirstChild("Rocks")
    return rocks and rocks:FindFirstChild("BossShields")
end

local function readShieldHealth(part, folder)
    local best = nil
    local function take(v)
        v = tonumber(v)
        if v and (best == nil or v < best) then best = v end
    end
    local root = part
    local depth = 0
    while root and root.Parent and root.Parent ~= folder and root.Parent ~= workspace and depth < 4 do
        root = root.Parent
        depth = depth + 1
    end
    healthFromObject(part, take)
    if root and root ~= part then healthFromObject(root, take) end
    local seen = {}
    local roots = { part, root }
    for i = 1, 2 do
        local anc = roots[i]
        if anc and not seen[anc] then
            seen[anc] = true
            for _, d in ipairs(anc:GetDescendants()) do
                healthFromObject(d, take)
            end
        end
    end
    return best
end

local function looksBroken(part, folder)
    if not part or not part.Parent then return true end
    if part.Transparency >= 0.9 then return true end
    local okB, isB = pcall(function() return part:GetAttribute("Broken") end)
    local okD, isD = pcall(function() return part:GetAttribute("Dead") end)
    if (okB and isB == true) or (okD and isD == true) then return true end
    local h = readShieldHealth(part, folder or shieldFolder())
    if type(h) == "number" and h <= 0 then return true end
    for _, d in ipairs(part:GetDescendants()) do
        if d:IsA("Humanoid") and d.Health <= 0 then return true end
        if d:IsA("BoolValue") and (d.Name == "Broken" or d.Name == "Dead") and d.Value then return true end
    end
    return false
end

local function isShieldPart(part, folder)
    local n = part.Name:lower()
    if n:find("shield", 1, true) then return true end
    local anc = part.Parent
    local depth = 0
    while anc and anc ~= folder and depth < 4 do
        if anc.Name:lower():find("shield", 1, true) then return true end
        anc = anc.Parent
        depth = depth + 1
    end
    return false
end

local function findShieldParts()
    local folder = shieldFolder()
    if not folder or not folder:IsDescendantOf(workspace) then return {} end
    local named = {}
    local anyNamed = false
    for _, d in ipairs(folder:GetDescendants()) do
        if d:IsA("BasePart") and isShieldPart(d, folder) then
            anyNamed = true
            if not looksBroken(d, folder) then named[#named + 1] = d end
        end
    end
    if anyNamed then return named end
    local list = {}
    for _, d in ipairs(folder:GetDescendants()) do
        if d:IsA("BasePart") and not looksBroken(d, folder)
            and d.Name:lower() ~= "spawnlocation" then
            list[#list + 1] = d
        end
    end
    return list
end

local function nearestShield(pos, list)
    local best, bestD = nil, math.huge
    for i = 1, #list do
        local p = list[i]
        if p and p.Parent then
            local d = (p.Position - pos).Magnitude
            if d < bestD then
                best, bestD = p, d
            end
        end
    end
    return best
end

function Boss.create(data)
    local activeCtx = nil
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
        local tuning = ctx.gameDef.config.tuning
        local targetCfg = ctx.gameDef.config.target
        local def = data and data.BOSSES and data.BOSSES[game.PlaceId]
        if not def then
            emitStatus(ctx, "bossUnsupported")
            return
        end

        local state = "WAIT_CHAR"
        local retryAt = 0
        local roundDeadline = 0
        local spawnDeadline = 0
        local fightDeadline = 0
        local roundChar = nil
        local fightChar = nil
        local lockedTier = 1
        local targetBoss = nil
        local targetPart, targetHumanoid = nil, nil
        local gatePart = nil
        local gateGoal = nil
        local gateNextState = "CREATE"
        local arenaRef, arenaFrame, arenaSize = nil, nil, nil
        local nextBossScanAt = 0
        local arenaLogged = false
        local shieldScanAt = -math.huge
        local shieldList = {}

        local function retrySec()
            return math.max(1, math.floor(tonumber(store:get("bossRetryInterval")) or 60))
        end

        -- บอสเกาะ 2-4 รีคูลดาวน์ทุก 10 นาทีตามนาฬิกา เช่น ตีตอน 17:05 จะได้ตีใหม่ตอน 17:10
        local function clockCooldownSec()
            local minutes = math.max(1, math.floor(tonumber(tuning.bossCooldownMinutes) or 10))
            local period = minutes * 60
            -- บวก 1 วิ กันส่งคำสั่งก่อนเวลาเซิร์ฟเวอร์รีเซ็ตเล็กน้อย
            return period - (os.time() % period) + 1
        end

        local function releaseAll()
            if not mv then return end
            mv.cancelCombat()
            mv.setCritFn(nil)
            mv.releaseHover()
        end

        local function resetRound()
            lockedTier = 1
            targetBoss = nil
            targetPart, targetHumanoid = nil, nil
            gatePart = nil
            gateGoal = nil
            gateNextState = "CREATE"
            arenaRef, arenaFrame, arenaSize = nil, nil, nil
            roundChar = nil
            fightChar = nil
            roundDeadline = 0
            spawnDeadline = 0
            fightDeadline = 0
            nextBossScanAt = 0
            arenaLogged = false
            shieldScanAt = -math.huge
            shieldList = {}
        end

        local function enterCooldown(event, reason, statusKey, ...)
            releaseAll()
            resetRound()
            retryAt = os.clock() + retrySec()
            state = "COOLDOWN"
            ctx.log:warn("boss", event, { boss = def.name, reason = tostring(reason) })
            emitStatus(ctx, statusKey, ...)
        end

        -- รอคูลดาวน์บอสตามรอบนาฬิกา ใช้ตอนสร้างห้องไม่ผ่านเพราะเพิ่งตีบอสไปแล้ว
        local function enterClockCooldown(event, reason, statusKey)
            releaseAll()
            resetRound()
            local sec = clockCooldownSec()
            retryAt = os.clock() + sec
            state = "COOLDOWN"
            ctx.log:warn("boss", event, { boss = def.name, reason = tostring(reason), waitSec = sec })
            emitStatus(ctx, statusKey, sec)
        end

        -- สแกนเสาโล่แบบจำกัดความถี่ (กัน GetDescendants ในเส้นทางที่ถูกเรียกถี่)
        local function scanShields(force)
            local now = os.clock()
            if not force and (now - shieldScanAt) < 0.4 then return shieldList end
            shieldScanAt = now
            shieldList = findShieldParts()
            return shieldList
        end

        local function atGate()
            local r = mv.hrp()
            if not r or not gateGoal then return false end
            return (r.Position - gateGoal).Magnitude <= (tuning.bossGateReach or 8)
        end

        local function insideArena(position)
            if not arenaRef or not arenaRef.Parent then
                arenaRef = findWorkspacePath(def.arenaPath)
                arenaFrame, arenaSize = nil, nil
                if arenaRef and arenaRef:IsA("Model") then
                    arenaFrame, arenaSize = arenaRef:GetBoundingBox()
                elseif arenaRef and arenaRef:IsA("BasePart") then
                    arenaFrame, arenaSize = arenaRef.CFrame, arenaRef.Size
                end
            end
            if not arenaFrame or not arenaSize then return false end
            local point = arenaFrame:PointToObjectSpace(position)
            local padding = tuning.bossGateReach
            return math.abs(point.X) <= arenaSize.X * 0.5 + padding
                and math.abs(point.Y) <= arenaSize.Y * 0.5 + padding
                and math.abs(point.Z) <= arenaSize.Z * 0.5 + padding
        end

        local function returnToGate(nextState)
            gateNextState = nextState
            state = "FLY_GATE"
        end

        local function callRemote(gen, remote, ...)
            local ok, res = ctx.gameDef.invokeWithTimeout(
                remote,
                tuning.bossRemoteTimeout or 5,
                function() return ctx.isCurrent(gen) and isCharAlive(lp, roundChar) end,
                ...
            )
            return ok and res == true
        end

        local function step(gen)
            if not ctx.isCurrent(gen) then return end
            if not store:get("mining") or store:get("mode") ~= "boss" then
                releaseAll()
                task.wait(0.2)
                return
            end

            if state == "COOLDOWN" then
                if os.clock() >= retryAt then
                    resetRound()
                    state = "WAIT_CHAR"
                end
                return
            end

            if mv.isExternalBusy() then
                mv.markProgress()
                task.wait(0.2)
                return
            end

            -- โหมดทดลอง: อธิบายสิ่งที่จะทำอย่างเดียว ไม่บิน ไม่วาร์ป ไม่ส่งคำสั่ง ไม่ตี
            if ctx.isDryRun() then
                releaseAll()
                resetRound()
                state = "WAIT_CHAR"
                local tier = math.clamp(math.floor(tonumber(store:get("bossTier")) or 1), 1, 4)
                ctx.log:logDecision("boss", def.name, "dry_run", "จะวาร์ปไป " .. def.waypoint .. " เลือกระดับ " .. tier .. " แล้วตีบอส")
                emitStatus(ctx, "bossStatusDryRun", def.waypoint, def.name, tier)
                task.wait(0.8)
                return
            end

            if state == "WAIT_CHAR" then
                resetRound()
                if not isCharAlive(lp, nil) then
                    emitStatus(ctx, "bossStatusWaitChar")
                    return
                end
                roundChar = lp.Character
                state = "WAYPOINT"
                return
            end

            if state == "WAIT_BOSS" then
                if not isCharAlive(lp, nil) then
                    if os.clock() > spawnDeadline then
                        enterCooldown("spawn_timeout", "character not ready in arena", "bossStatusSpawnTimeout", def.name, retrySec())
                    else
                        emitStatus(ctx, "bossStatusWaitChar")
                    end
                    return
                end
                roundChar = lp.Character
                mv.setAbort(false)
            elseif not isCharAlive(lp, roundChar) then
                releaseAll()
                resetRound()
                state = "WAIT_CHAR"
                return
            end

            if state == "WAYPOINT" then
                lockedTier = math.clamp(math.floor(tonumber(store:get("bossTier")) or 1), 1, 4)
                mv.setAbort(false)
                mv.cancelCombat()
                mv.releaseHover()
                local wpDef = ctx.gameDef.remotes.waypointTeleport
                local remote = ctx.gameDef.findRemote(wpDef.service, wpDef.name)
                emitStatus(ctx, "bossStatusWaypoint", def.waypoint)
                ctx.log:logDecision("boss", def.name, "waypoint", "วาร์ปไปจุด " .. def.waypoint)
                if not remote then
                    enterCooldown("waypoint_remote_missing", "remote waypoint not found", "bossStatusWaypointFail", def.waypoint, retrySec())
                    return
                end
                local ok, res = ctx.gameDef.invokeWithTimeout(
                    remote,
                    tuning.bossRemoteTimeout or 5,
                    function() return ctx.isCurrent(gen) and isCharAlive(lp, roundChar) end,
                    def.waypoint
                )
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll()
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                if not (ok and res == true) then
                    enterCooldown("waypoint_failed", "res=" .. tostring(res), "bossStatusWaypointFail", def.waypoint, retrySec())
                    return
                end
                roundChar = lp.Character
                gatePart = nil
                gateGoal = nil
                targetBoss = nil
                roundDeadline = os.clock() + (store:get("bossTravelTimeout") or 30)
                state = "FLY_GATE"
                return
            end

            if state == "FLY_GATE" then
                if not gatePart or not gatePart:IsDescendantOf(workspace) or not gateGoal then
                    gatePart = nil
                    gateGoal = nil
                    local gateDef = ctx.gameDef.paths.bossGatesByPlace[game.PlaceId]
                    local node = nil
                    if gateDef then
                        node = findWorkspacePath(gateDef.base)
                        if node and gateDef.child then node = node:FindFirstChild(gateDef.child) end
                    end
                    local p = partOf(node)
                    if p then
                        gatePart = p
                        local anchorPos = p.Position
                        if node and node:IsA("Attachment") then
                            local okW, wp = pcall(function() return node.WorldPosition end)
                            if okW and typeof(wp) == "Vector3" then anchorPos = wp end
                        end
                        gateGoal = anchorPos + Vector3.new(0, tuning.bossGateHeight or 3, 0)
                    end
                end
                if not gatePart or not gateGoal then
                    enterCooldown("gate_missing", "boss gate not found", "bossStatusGateMissing", retrySec())
                    return
                end
                if os.clock() > roundDeadline then
                    enterCooldown("travel_timeout", "could not reach gate in time", "bossStatusTravelTimeout", retrySec())
                    return
                end
                emitStatus(ctx, "bossStatusFly")
                local reached = mv.moveTo(gateGoal, function()
                    return ctx.isCurrent(gen)
                        and not ctx.isDryRun()
                        and isCharAlive(lp, roundChar)
                        and gatePart ~= nil and gatePart.Parent ~= nil
                        and os.clock() <= roundDeadline
                end)
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll()
                    resetRound()
                    state = "WAIT_CHAR"
                    return
                end
                if os.clock() > roundDeadline then
                    enterCooldown("travel_timeout", "could not reach gate in time", "bossStatusTravelTimeout", retrySec())
                    return
                end
                -- โดนงานอื่นแทรกกลางทาง: พักแล้วบินต่อจากจุดเดิม ไม่ต้องวาร์ปใหม่
                if mv.isExternalBusy() then
                    mv.markProgress()
                    task.wait(0.2)
                    return
                end
                if not reached then
                    if not gatePart or not gatePart.Parent then gateGoal = nil end
                    return
                end
                -- เช็คระยะถึงประตูจริงก่อนส่งคำสั่งสร้างห้อง
                if not atGate() then return end
                state = gateNextState
                return
            end

            if state == "CREATE" then
                if not atGate() then returnToGate("CREATE"); return end
                local rDef = ctx.gameDef.remotes.partyCreate
                local remote = ctx.gameDef.findRemote(rDef.service, rDef.name)
                emitStatus(ctx, "bossStatusCreate", def.name)
                if not remote then
                    enterCooldown("party_create_missing", "remote CreateParty not found", "bossStatusCreateFail", retrySec())
                    return
                end
                if not atGate() then returnToGate("CREATE"); return end
                local accepted = callRemote(gen, remote, def.name)
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll(); resetRound(); state = "WAIT_CHAR"; return
                end
                if not accepted then
                    enterClockCooldown("create_party_failed", "CreateParty did not return true", "bossStatusCreateFail")
                    return
                end
                ctx.log:info("boss", "party_created", { boss = def.name })
                state = "TIER"
                return
            end

            if state == "TIER" then
                if not atGate() then returnToGate("TIER"); return end
                local rDef = ctx.gameDef.remotes.partyTier
                local remote = ctx.gameDef.findRemote(rDef.service, rDef.name)
                emitStatus(ctx, "bossStatusTier", lockedTier)
                if not remote then
                    enterCooldown("party_tier_missing", "remote SetTier not found", "bossStatusTierFail", lockedTier, retrySec())
                    return
                end
                if not atGate() then returnToGate("TIER"); return end
                local accepted = callRemote(gen, remote, lockedTier)
                if not ctx.isCurrent(gen) then return end
                if not isCharAlive(lp, roundChar) then
                    releaseAll(); resetRound(); state = "WAIT_CHAR"; return
                end
                if not accepted then
                    enterCooldown("set_tier_failed", "SetTier did not return true", "bossStatusTierFail", lockedTier, retrySec())
                    return
                end
                ctx.log:info("boss", "tier_set", { tier = lockedTier })
                state = "ACTIVATE"
                return
            end

            if state == "ACTIVATE" then
                if not atGate() then returnToGate("ACTIVATE"); return end
                local rDef = ctx.gameDef.remotes.partyActivate
                local remote = ctx.gameDef.findRemote(rDef.service, rDef.name)
                emitStatus(ctx, "bossStatusActivate")
                if not remote then
                    enterCooldown("party_activate_missing", "remote Activate not found", "bossStatusActivateFail", retrySec())
                    return
                end
                if not atGate() then returnToGate("ACTIVATE"); return end
                local accepted = callRemote(gen, remote)
                if not ctx.isCurrent(gen) then return end
                if not accepted then
                    enterCooldown("activate_failed", "Activate did not return true", "bossStatusActivateFail", retrySec())
                    return
                end
                ctx.log:info("boss", "room_activated", { boss = def.name, tier = lockedTier })
                -- ปล่อยตัวให้เกมย้ายเข้า arena และรอตัวละครใหม่โดยไม่วาร์ปกลับ
                releaseAll()
                roundChar = nil
                targetBoss = nil
                nextBossScanAt = 0
                arenaLogged = false
                spawnDeadline = os.clock() + (store:get("bossSpawnTimeout") or 20)
                state = "WAIT_BOSS"
                return
            end

            if state == "WAIT_BOSS" then
                local now = os.clock()
                if targetBoss == nil and now >= nextBossScanAt then
                    nextBossScanAt = now + (tuning.bossStepInterval or 0.2)
                    local root = mv.hrp()
                    local living = workspace:FindFirstChild("Living")
                    if root and living and insideArena(root.Position) then
                        for _, m in ipairs(living:GetDescendants()) do
                            if (m:IsA("Model") or m:IsA("BasePart"))
                                and baseName(m.Name) == def.name and bossAlive(m) then
                                local part = bossHitPart(m)
                                if part and insideArena(part.Position) then
                                    targetBoss = m
                                    targetPart = part
                                    targetHumanoid = m:FindFirstChildOfClass("Humanoid")
                                    break
                                end
                            end
                        end
                    end
                end
                if targetBoss then
                    fightChar = lp.Character
                    fightDeadline = os.clock() + (store:get("bossFightTimeout") or 120)
                    shieldScanAt = -math.huge
                    shieldList = {}
                    state = "FIGHT"
                    return
                end
                if not arenaLogged then
                    local arena = findWorkspacePath(def.arenaPath)
                    if arena then
                        arenaLogged = true
                        ctx.log:info("boss", "arena_found", { path = def.arenaPath })
                    end
                end
                if os.clock() > spawnDeadline then
                    enterCooldown("spawn_timeout", "boss did not appear", "bossStatusSpawnTimeout", def.name, retrySec())
                    return
                end
                emitStatus(ctx, "bossStatusWait", def.name)
                return
            end

            if state == "FIGHT" then
                if not targetBoss then
                    state = "WAIT_BOSS"
                    return
                end
                local humBoss = targetHumanoid
                if humBoss and humBoss.Health <= 0 then
                    ctx.log:info("boss", "boss_dead", { boss = def.name })
                    local sec = clockCooldownSec()
                    releaseAll()
                    resetRound()
                    retryAt = os.clock() + sec
                    state = "COOLDOWN"
                    emitStatus(ctx, "bossStatusDead", def.name, sec)
                    return
                end
                if not targetBoss:IsDescendantOf(workspace) then
                    ctx.log:warn("boss", "boss_despawned", { boss = def.name })
                    local sec = clockCooldownSec()
                    releaseAll()
                    resetRound()
                    retryAt = os.clock() + sec
                    state = "COOLDOWN"
                    emitStatus(ctx, "bossStatusGone", def.name, sec)
                    return
                end
                local now = os.clock()
                if now >= fightDeadline then
                    enterCooldown("fight_timeout", "fight time limit reached", "bossStatusFightTimeout", retrySec())
                    return
                end
                local remaining = fightDeadline - now

                if def.usesShield then
                    local list = scanShields(false)
                    local rootPos = mv.hrp() and mv.hrp().Position
                    local shield = rootPos and nearestShield(rootPos, list) or list[1]
                    if shield then
                        emitStatus(ctx, "bossStatusShield", def.name)
                        if not mv.ensureModeTool("mine") then
                            emitStatus(ctx, "statusNoTool")
                            task.wait(1)
                            return
                        end
                        local aliveAt, aliveVal = -math.huge, true
                        local function shieldStillAlive()
                            local t = os.clock()
                            if (t - aliveAt) < 0.1 then return aliveVal end
                            aliveAt = t
                            aliveVal = shield ~= nil and shield:IsDescendantOf(workspace) and not looksBroken(shield)
                            return aliveVal
                        end
                        mv.combatAttack(function()
                            if shieldStillAlive() then return shield end
                            return nil
                        end, {
                            toolArg = targetCfg.mineArg,
                            skills = false,
                            isAlive = shieldStillAlive,
                            shouldContinue = function()
                                return ctx.isCurrent(gen) and store:get("mining") == true
                                    and store:get("mode") == "boss" and not ctx.isDryRun()
                                    and isCharAlive(lp, fightChar) and os.clock() < fightDeadline
                            end,
                            keepHover = true,
                            timeout = remaining,
                        })
                        shieldScanAt = -math.huge
                        return
                    end
                end

                if not mv.ensureModeTool("mob") then
                    emitStatus(ctx, "statusNoWeapon")
                    ctx.log:logDecision("boss", def.name, "no_weapon", "ไม่เจออาวุธที่ต้องใช้ในกระเป๋า")
                    task.wait(1)
                    return
                end
                emitStatus(ctx, "bossStatusAttack", def.name)
                if not targetPart or not targetPart:IsDescendantOf(targetBoss) then
                    targetPart = bossHitPart(targetBoss)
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
                    if not (ctx.isCurrent(gen) and store:get("mining") == true
                        and store:get("mode") == "boss" and not ctx.isDryRun()
                        and isCharAlive(lp, fightChar) and os.clock() < fightDeadline) then
                        return false
                    end
                    -- ถ้าเสาโล่โผล่มาระหว่างตีบอส ให้หยุดตีบอสแล้วไปตีเสาโล่ก่อน
                    if def.usesShield and #scanShields(false) > 0 then return false end
                    return true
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
        end

        -- ห่อ step ไว้กันพังกลางทาง: ถ้ามี error ให้เก็บกวาดและพักก่อนเริ่มรอบใหม่ แล้วส่ง error ต่อให้ RunStep บันทึก
        local function safeStep(gen)
            local ok, err = pcall(step, gen)
            if not ok then
                if ctx.isCurrent(gen) then
                    releaseAll()
                    resetRound()
                    retryAt = os.clock() + retrySec()
                    state = "COOLDOWN"
                    emitStatus(ctx, "bossStatusRetry", retrySec())
                end
                error(err, 0)
            end
        end

        local function onRespawn()
            releaseAll()
            if state == "ACTIVATE" or state == "WAIT_BOSS" then
                roundChar = nil
                fightChar = nil
                targetBoss = nil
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
    end

    return {
        id = "boss",
        requires = {},
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
    }
end

Boss.utils = {
    baseName = baseName,
    isCharAlive = isCharAlive,
    findWorkspacePath = findWorkspacePath,
    partOf = partOf,
    bossHitPart = bossHitPart,
    bossAlive = bossAlive,
}

return Boss
