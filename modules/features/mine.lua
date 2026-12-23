-- ฟีเจอร์ขุดหินแบบแยกขั้น (หาหิน -> บินเข้า -> ขุด/จุดคริ -> ตรวจแร่/ข้าม) พร้อม watchdog กันค้าง
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Mine = {}

function Mine.create(monsterApi, data)
    local skipped = setmetatable({}, { __mode = "k" })
    local skipHP = setmetatable({}, { __mode = "k" })
    local rockOresCache = setmetatable({}, { __mode = "k" })
    local rockCache = {}
    local lastScan = 0
    local seenOres = {}
    local seenRocks = {}
    local oreRarity = {}
    local rarityLearned = false
    local activeCtx = nil

    local ignoreOres = (data and data.IGNORE_ORE_NAMES) or {}
    local ignoreAttrs = (data and data.IGNORE_ORE_ATTRS) or {}
    local rarityRank = (data and data.RARITY_RANK) or {}
    local sellRarities = (data and data.SELL_RARITIES) or {}

    local function cleanName(n)
        return (tostring(n or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    end

    local function oreKey(n)
        return (cleanName(n):lower():gsub("%s+", ""))
    end

    local function listToLookup(list, transform)
        local map = {}
        if type(list) == "table" then
            for i = 1, #list do
                local v = list[i]
                map[transform and transform(v) or v] = true
            end
        end
        return map
    end

    local function readRockHP(rock)
        local info = rock:FindFirstChild("infoFrame")
        local frame = info and info:FindFirstChild("Frame")
        local obj = frame and frame:FindFirstChild("rockHP")
        if not obj then return nil end
        if obj:IsA("ValueBase") then return tonumber(obj.Value) end
        local ok, text = pcall(function() return obj.Text end)
        if not ok or type(text) ~= "string" then return nil end
        return tonumber((text:gsub(",", "")):match("%d+%.?%d*"))
    end

    local function markSkip(rock, sec)
        skipped[rock] = os.clock() + sec
        skipHP[rock] = readRockHP(rock)
    end

    -- หมดเวลาพัก หรือ HP หินเปลี่ยน (หินรีเลือด/มีคนขุดต่อ) = กลับมาลองขุดใหม่ได้ทันที
    local function skipExpired(rock)
        local untilT = skipped[rock]
        if not untilT then return true end
        if untilT < os.clock() then
            skipped[rock] = nil
            skipHP[rock] = nil
            return true
        end
        local hp0, hp = skipHP[rock], readRockHP(rock)
        if hp0 ~= nil and hp ~= nil and hp ~= hp0 then
            skipped[rock] = nil
            skipHP[rock] = nil
            return true
        end
        return false
    end

    local function clearSkips()
        table.clear(skipped)
        table.clear(skipHP)
    end

    local function rockPart(r)
        if not r then return nil end
        if r:IsA("BasePart") then return r end
        return r:FindFirstChildWhichIsA("BasePart", true)
    end

    local function rockCenterPos(r)
        if not r then return nil end
        if r:IsA("Model") then
            local ok, piv = pcall(function() return r:GetPivot() end)
            if ok and piv then return piv.Position end
        elseif r:IsA("BasePart") then
            return r.Position
        end
        local p = rockPart(r)
        return p and p.Position or nil
    end

    local function readCritPos(rock)
        local obj = rock:FindFirstChild("RockCritical") or rock:FindFirstChild("RockCritical", true)
        if not obj then return nil end
        if obj:IsA("BasePart") then return obj.Position end
        if obj:IsA("Attachment") then return obj.WorldPosition end
        if obj:IsA("Model") then
            local ok, piv = pcall(function() return obj:GetPivot() end)
            return (ok and piv) and piv.Position or nil
        end
        local part = obj:FindFirstChildWhichIsA("BasePart", true)
        if part then return part.Position end
        local att = obj:FindFirstChildWhichIsA("Attachment", true)
        return att and att.WorldPosition or nil
    end

    local function learnOreRarities(force)
        if rarityLearned and not force then return end
        local function matchRarity(v)
            if type(v) ~= "string" then return nil end
            local low = v:lower()
            for i = 1, #sellRarities do
                if sellRarities[i]:lower() == low then return sellRarities[i] end
            end
            return nil
        end
        local function scanTbl(t, depth)
            if type(t) ~= "table" or depth > 3 then return nil end
            for k, v in pairs(t) do
                if type(k) == "string" and k:lower():find("rarity", 1, true) then
                    local r = matchRarity(v)
                    if r then return r end
                end
            end
            for _, v in pairs(t) do
                if type(v) == "table" then
                    local r = scanTbl(v, depth + 1)
                    if r then return r end
                end
            end
            return nil
        end
        local shared = ReplicatedStorage:FindFirstChild("Shared")
        local dataFolder = (shared and shared:FindFirstChild("Data")) or ReplicatedStorage:FindFirstChild("Data")
        local dataOre = dataFolder and dataFolder:FindFirstChild("Ore")
        if not dataOre then return end
        for _, d in ipairs(dataOre:GetDescendants()) do
            if d:IsA("ModuleScript") then
                local ok, mod = pcall(require, d)
                if ok and type(mod) == "table" then
                    local okS, r = pcall(scanTbl, mod, 0)
                    if okS and r then
                        local nm = cleanName(d.Name)
                        oreRarity[nm] = r
                        seenOres[nm] = true
                    end
                end
            end
        end
        rarityLearned = true
    end

    local function readRockOres(rock)
        local names, any = {}, false
        local function add(n)
            if type(n) ~= "string" then return end
            local c = cleanName(n)
            if c ~= "" and not ignoreOres[c] then
                names[c] = true
                any = true
                seenOres[c] = true
            end
        end

        local attr = rock:GetAttribute("Ore") or rock:GetAttribute("OreName")
        if type(attr) == "string" then add(attr) end

        local oreObjs = {}
        for _, d in ipairs(rock:GetDescendants()) do
            if d.Name == "Ore" then oreObjs[#oreObjs + 1] = d end
        end
        for i = 1, #oreObjs do
            add(oreObjs[i]:GetAttribute("Ore"))
        end
        if any then return names end

        for i = 1, #oreObjs do
            local obj = oreObjs[i]
            for k, v in pairs(obj:GetAttributes()) do
                if type(v) == "string" and not ignoreAttrs[k] then add(v) end
            end
            for _, c in ipairs(obj:GetChildren()) do
                if c:IsA("StringValue") then
                    add(c.Value)
                elseif c:IsA("ObjectValue") and c.Value then
                    add(c.Value.Name)
                elseif (c:IsA("TextLabel") or c:IsA("TextButton")) and c.Text ~= "" then
                    add(c.Text)
                elseif not c:IsA("BasePart") and not c:IsA("JointInstance") and not c:IsA("ValueBase") then
                    add(c.Name)
                end
            end
        end

        return any and names or nil
    end

    local function rockOresCached(rock)
        local now = os.clock()
        local entry = rockOresCache[rock]
        if entry and (now - entry.at) < 1.5 then return entry.data end
        local ores = readRockOres(rock)
        rockOresCache[rock] = { at = now, data = ores }
        return ores
    end

    -- คืนผลตัดสินใจพร้อมเหตุผลภาษาคน สำหรับ logDecision
    local function oreDecision(rock, store)
        local ores = readRockOres(rock)
        local list = {}
        if ores then
            for n in pairs(ores) do list[#list + 1] = n end
            table.sort(list)
        end
        local text = table.concat(list, ", ")

        local skipMap = listToLookup(store:get("skipRocks"), function(s) return cleanName(s):lower() end)
        if next(skipMap) ~= nil and not skipMap[cleanName(rock.Name):lower()] then
            return "keep", "หินก้อนนี้ไม่ได้อยู่ในรายการที่ต้องเช็คแร่", text
        end
        if not ores then
            return "unknown", "ยังไม่เห็นแร่ข้างในหิน", ""
        end
        local wantMap = listToLookup(store:get("ores"), oreKey)
        if next(wantMap) == nil then
            return "keep", "ไม่ได้จำกัดชนิดแร่ ขุดได้ทุกก้อน", text
        end
        for i = 1, #list do
            if wantMap[oreKey(list[i])] then
                return "keep", "เจอแร่ที่ต้องการ: " .. list[i], text
            end
        end
        return "skip", "แร่ในหิน (" .. text .. ") ไม่อยู่ในรายการที่เลือก", text
    end

    local function scanRocks(store, force)
        local interval = store:get("scanInterval") or 5
        if not force and (os.clock() - lastScan) < interval then return end
        lastScan = os.clock()
        rockCache = {}
        local areaMap = listToLookup(store:get("areas"))
        local hasAreaFilter = next(areaMap) ~= nil

        local rocksRoot = workspace:FindFirstChild("Rocks")
        if not rocksRoot then return end
        for _, area in ipairs(rocksRoot:GetChildren()) do
            if not hasAreaFilter or areaMap[area.Name] then
                for _, spawnLoc in ipairs(area:GetChildren()) do
                    for _, rock in ipairs(spawnLoc:GetChildren()) do
                        if rock:IsA("Model") or rock:IsA("BasePart") then
                            rockCache[#rockCache + 1] = rock
                            seenRocks[rock.Name] = true
                        end
                    end
                end
            end
        end
    end

    local function findRock(store, movement)
        local root = movement.hrp()
        if not root then return nil end
        local wantMap = listToLookup(store:get("ores"), oreKey)
        local hasWant = next(wantMap) ~= nil
        local best, bestDist = nil, math.huge

        for i = 1, #rockCache do
            local r = rockCache[i]
            if r:IsDescendantOf(workspace) and skipExpired(r) then
                local hp = readRockHP(r)
                if hp ~= nil and hp <= 0 then
                    markSkip(r, 30)
                else
                    local p = rockPart(r)
                    if p then
                        local d = (p.Position - root.Position).Magnitude
                        if hasWant then
                            local ores = rockOresCached(r)
                            if ores then
                                for n in pairs(ores) do
                                    if wantMap[oreKey(n)] then
                                        d = d - 1000000
                                        break
                                    end
                                end
                            end
                        end
                        if d < bestDist then
                            best, bestDist = r, d
                        end
                    end
                end
            end
        end
        return best
    end

    local function mineOneRock(ctx, rock, gen)
        local mv = ctx.movement
        local store = ctx.store
        local tuning = ctx.gameDef.config.tuning
        local mineArg = ctx.gameDef.config.target.mineArg

        mv.setAbort(false)
        mv.markProgress()

        local hp0 = readRockHP(rock)
        if hp0 and hp0 <= 0 then
            markSkip(rock, 30)
            return true
        end
        local skipAbove = store:get("skipHPAbove") or 0
        if hp0 and skipAbove > 0 and hp0 > skipAbove then
            ctx.log:logDecision("mine", rock.Name, "skip", "เลือดหินเกินค่าที่ตั้งไว้")
            markSkip(rock, 60)
            return false
        end

        local decision, reason, oreText = oreDecision(rock, store)
        ctx.log:logDecision("mine", rock.Name, decision, reason)
        if decision == "skip" then
            markSkip(rock, store:get("oreSkipSeconds") or 300)
            return false
        end

        if ctx.isDryRun() then
            ctx.setStatus(ctx.lang.T("statusDryRun") .. rock.Name)
            task.wait(0.8)
            return false
        end

        local function rockGoal()
            local c = rockCenterPos(rock)
            if not c then return nil, nil end
            return mv.attackStandPoint(c, mv.getHoverPos()), c
        end

        local function rockAimFn()
            return function()
                local goal, c = rockGoal()
                if not goal then return nil end
                return goal, c, "aim"
            end
        end

        local useCrit = false
        local arrived = false
        local arriveDeadline = os.clock() + 20

        local function enableCrit()
            useCrit, arrived = true, false
            mv.startHover()
            local goal0 = rockGoal()
            arriveDeadline = os.clock() + mv.tweenTimeout(mv.getHoverPos(), goal0, 10)
            mv.setCritFn(rockAimFn())
        end

        if store:get("hitCrit") and readCritPos(rock) then
            enableCrit()
        else
            local goal = rockGoal()
            if not mv.moveTo(goal, function() return ctx.isCurrent(gen) end) then
                mv.setCritFn(nil)
                return false
            end
            mv.setCritFn(rockAimFn())
        end

        local t0 = os.clock()
        local bestHP, lastDrop = nil, os.clock()
        local hpNilCount = 0
        local finished = false
        local lastMobCheck = 0
        local lastToolCheck = 0
        local reach = tuning.mineReach or 12

        while ctx.isCurrent(gen) and rock:IsDescendantOf(workspace) and not mv.isAborted()
            and ((useCrit and not arrived) or (os.clock() - t0) < (store:get("rockTimeout") or 20)) do

            if mv.isExternalBusy() then
                if useCrit then arrived = false end
                t0, lastDrop = os.clock(), os.clock()
                RunService.Heartbeat:Wait()
                continue
            end

            if not mv.hasHover() then
                if not mv.hrp() then
                    RunService.Heartbeat:Wait()
                    continue
                end
                if store:get("hitCrit") and readCritPos(rock) then
                    enableCrit()
                else
                    useCrit = false
                    mv.setCritFn(nil)
                    local goal = rockGoal()
                    if not mv.moveTo(goal, function() return ctx.isCurrent(gen) end) then
                        t0, lastDrop = os.clock(), os.clock()
                        RunService.Heartbeat:Wait()
                        continue
                    end
                    mv.setCritFn(rockAimFn())
                end
                t0, lastDrop = os.clock(), os.clock()
                RunService.Heartbeat:Wait()
                continue
            end

            if (os.clock() - lastToolCheck) >= 1 then
                lastToolCheck = os.clock()
                local hum = mv.getHumanoid()
                if hum and hum.Health > 0 and not mv.heldToolMatches(true) then
                    mv.equipPickaxe()
                end
            end

            if monsterApi and (os.clock() - lastMobCheck) >= 0.5 then
                lastMobCheck = os.clock()
                local mob = monsterApi.findNearby(store, mv)
                if mob then
                    if mv.equipWeapon() then
                        mv.setCritFn(nil)
                        monsterApi.attackSingle(ctx, mob, function() return ctx.isCurrent(gen) end)
                        mv.equipPickaxe()
                        if rock:IsDescendantOf(workspace) then
                            if useCrit then
                                enableCrit()
                            else
                                mv.moveTo(rockGoal(), function() return ctx.isCurrent(gen) end)
                                mv.setCritFn(rockAimFn())
                            end
                        end
                        t0, lastDrop = os.clock(), os.clock()
                    else
                        monsterApi.skipMonster(mob, 30)
                    end
                end
            end

            if store:get("hitCrit") and not useCrit and readCritPos(rock) then
                enableCrit()
            end

            local ready = true
            if useCrit and not arrived then
                local goal = rockGoal()
                local curPos = mv.getHoverPos()
                if goal and curPos and (curPos - goal).Magnitude < 2 then
                    arrived = true
                    t0, lastDrop = os.clock(), os.clock()
                elseif not goal then
                    useCrit = false
                    mv.setCritFn(nil)
                    break
                elseif os.clock() > arriveDeadline then
                    arrived = true
                    t0, lastDrop = os.clock(), os.clock()
                else
                    ready = false
                end
            end

            if not ready then
                RunService.Heartbeat:Wait()
            else
                local curPos = mv.getHoverPos()
                local goal = rockGoal()
                if curPos and goal and (curPos - goal).Magnitude > reach then
                    if useCrit then
                        arrived = false
                    else
                        if not mv.moveTo(goal, function() return ctx.isCurrent(gen) end) then
                            mv.setCritFn(nil)
                            return false
                        end
                        mv.setCritFn(rockAimFn())
                    end
                    RunService.Heartbeat:Wait()
                    continue
                end

                if decision == "unknown" then
                    decision, reason, oreText = oreDecision(rock, store)
                    ctx.log:logDecision("mine", rock.Name, decision, reason)
                    if decision == "skip" then
                        markSkip(rock, store:get("oreSkipSeconds") or 300)
                        mv.setCritFn(nil)
                        return false
                    end
                end

                local hp = readRockHP(rock)
                if hp ~= nil then
                    hpNilCount = 0
                elseif bestHP ~= nil then
                    hpNilCount = hpNilCount + 1
                end
                local gone = (not rock:IsDescendantOf(workspace)) or (rockPart(rock) == nil)
                if (hp and hp <= 0) or (hp == nil and bestHP ~= nil and (gone or hpNilCount >= 5)) then
                    finished = true
                    break
                end

                local label = ctx.lang.T("statusMining") .. rock.Name
                if oreText ~= "" then label = label .. " | " .. oreText end
                if hp then
                    label = label .. " | HP " .. tostring(hp)
                    if bestHP == nil or hp < bestHP then
                        bestHP, lastDrop = hp, os.clock()
                        mv.markProgress()
                    elseif (os.clock() - lastDrop) > (store:get("stuckSeconds") or 6) then
                        break
                    end
                else
                    mv.markProgress()
                end
                ctx.setStatus(label)

                mv.doToolHit(mineArg)
                task.wait(store:get("hitDelay") or 0.05)
            end
        end

        mv.setCritFn(nil)
        if finished then
            markSkip(rock, 30)
            return true
        end
        if rock:IsDescendantOf(workspace) then
            markSkip(rock, 30)
        end
        return not rock:IsDescendantOf(workspace)
    end

    local function collectZones()
        local seen, out = {}, {}
        local rocksRoot = workspace:FindFirstChild("Rocks")
        if rocksRoot then
            for _, area in ipairs(rocksRoot:GetChildren()) do
                if not seen[area.Name] then
                    seen[area.Name] = true
                    out[#out + 1] = area.Name
                end
            end
        end
        if #out == 0 and data and data.ISLAND_ZONES then
            for _, zs in pairs(data.ISLAND_ZONES) do
                for i = 1, #zs do
                    if not seen[zs[i]] then
                        seen[zs[i]] = true
                        out[#out + 1] = zs[i]
                    end
                end
            end
        end
        table.sort(out)
        return out
    end

    local function collectOres()
        learnOreRarities(false)
        local seen, out = {}, {}
        local function add(n)
            local c = cleanName(n)
            if c ~= "" and not ignoreOres[c] and not seen[c] then
                seen[c] = true
                out[#out + 1] = c
            end
        end
        for n in pairs(seenOres) do add(n) end
        if data and data.WIKI_ORES then
            for i = 1, #data.WIKI_ORES do add(data.WIKI_ORES[i]) end
        end
        table.sort(out, function(a, b)
            local ra = rarityRank[(oreRarity[a] or ""):lower()] or 1000
            local rb = rarityRank[(oreRarity[b] or ""):lower()] or 1000
            if ra ~= rb then return ra < rb end
            return a < b
        end)
        return out
    end

    local function collectRocks()
        local seen, out = {}, {}
        local function add(n)
            local c = cleanName(n)
            if c ~= "" and not seen[c] then
                seen[c] = true
                out[#out + 1] = c
            end
        end
        for n in pairs(seenRocks) do add(n) end
        local rocksRoot = workspace:FindFirstChild("Rocks")
        if rocksRoot then
            for _, area in ipairs(rocksRoot:GetChildren()) do
                for _, loc in ipairs(area:GetChildren()) do
                    for _, r in ipairs(loc:GetChildren()) do add(r.Name) end
                end
            end
        end
        if data and data.WIKI_ROCKS then
            for _, list in pairs(data.WIKI_ROCKS) do
                for i = 1, #list do add(list[i]) end
            end
        end
        table.sort(out)
        return out
    end

    local function enable(ctx)
        activeCtx = ctx
        learnOreRarities(false)
        ctx.movement.markProgress()

        -- Watchdog กันยืนนิ่งค้างเกินเวลาที่ตั้งไว้
        ctx.Spawn(function(gen)
            while ctx.isCurrent(gen) do
                task.wait(1)
                local limit = ctx.store:get("watchdogSeconds") or 25
                if ctx.movement.getIdleTime() > limit then
                    ctx.log:warn("mine", "watchdog_abort", { idleSec = math.floor(ctx.movement.getIdleTime()) })
                    ctx.setStatus(ctx.lang.T("statusUnstuck"))
                    ctx.movement.setAbort(true)
                    ctx.movement.setCritFn(nil)
                    ctx.movement.markProgress()
                end
            end
        end)

        -- ลูปหลักแบบ state ชัดเจน
        ctx.Spawn(function(gen)
            local state = "FIND"
            local currentRock = nil
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    local mv = ctx.movement
                    if mv.isExternalBusy() then
                        mv.markProgress()
                        task.wait(0.2)
                        return true
                    end

                    local tool = mv.ensureModeTool("mine")
                    if not tool then
                        ctx.setStatus(ctx.lang.T("statusNoTool"))
                        mv.markProgress()
                        task.wait(1)
                        return false, true
                    end

                    if state == "FIND" then
                        scanRocks(ctx.store, false)
                        currentRock = findRock(ctx.store, mv)
                        if not currentRock then
                            local anySkipped = false
                            local now = os.clock()
                            for _, untilT in pairs(skipped) do
                                if untilT > now then anySkipped = true; break end
                            end
                            ctx.setStatus(ctx.lang.T(anySkipped and "statusNoRockSkipped" or "statusNoRock"))
                            mv.markProgress()
                            local interval = ctx.store:get("scanInterval") or 5
                            lastScan = math.min(lastScan, os.clock() - math.max(0, interval - 1.5))
                            task.wait(0.35)
                        else
                            state = "MINE"
                        end
                    elseif state == "MINE" then
                        if currentRock and currentRock:IsDescendantOf(workspace) then
                            local done = mineOneRock(ctx, currentRock, gen)
                            if done then lastScan = 0 end
                        end
                        currentRock = nil
                        state = "FIND"
                    end
                    return true
                end)
                task.wait(0.05)
            end
        end)
    end

    local function disable()
        if activeCtx and activeCtx.movement then
            activeCtx.movement.setCritFn(nil)
            activeCtx.movement.releaseHover()
        end
        activeCtx = nil
    end

    return {
        id = "mine",
        requires = {},
        enable = enable,
        disable = disable,
        clearSkips = clearSkips,
        collectZones = collectZones,
        collectOres = collectOres,
        collectRocks = collectRocks,
        getOreRarityMap = function()
            learnOreRarities(false)
            return oreRarity
        end,
    }
end

return Mine
