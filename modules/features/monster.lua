-- ฟีเจอร์ตีมอนสเตอร์ใน workspace.Living: รวมชื่อมอนที่มีเลขท้าย กรองโซน และตีด้วย combatAttack
local Players = game:GetService("Players")

local Monster = {}

function Monster.create(shared)
    local skipped = setmetatable({}, { __mode = "k" })
    local mobCache = {}
    local lastScan = 0
    local zonePts = {}
    local zonePtsAt = -math.huge
    local zoneSig = nil
    local activeCtx = nil

    -- ตัดเลขท้ายชื่อ (เช่น Zombie1, Zombie2 -> Zombie)
    local function mobBaseName(name)
        local base = tostring(name):gsub("[%s_%-]*%d+$", "")
        return base ~= "" and base or tostring(name)
    end

    -- ชื่อตัวโจมตีที่ฆ่าไม่ตาย (Dummy / DPS_Dummy และชื่อที่ต่างแค่ตัวพิมพ์หรือช่องว่าง)
    local IGNORED_MOB_KEYS = {
        dummy = true,
        dpsdummy = true,
    }

    local function mobKey(name)
        local key = tostring(mobBaseName(name)):lower()
        return (key:gsub("[%s_%-]", ""))
    end

    local function listToLookup(list)
        local map = {}
        if type(list) == "table" then
            for i = 1, #list do map[list[i]] = true end
        end
        return map
    end

    local function monsterPart(m)
        if not m then return nil end
        if m:IsA("BasePart") then return m end
        local root = m:FindFirstChild("HumanoidRootPart")
        if root and root:IsA("BasePart") then return root end
        if m:IsA("Model") and m.PrimaryPart then return m.PrimaryPart end
        return m:FindFirstChildWhichIsA("BasePart", true)
    end

    local function monsterAlive(m)
        if not m or not m:IsDescendantOf(workspace) then return false end
        local hum = m:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health <= 0 then return false end
        return monsterPart(m) ~= nil
    end

    local function playerNameSet()
        local set = {}
        for _, p in ipairs(Players:GetPlayers()) do
            set[p.Name] = true
        end
        return set
    end

    local function isMonster(m, playerNames)
        return (m:IsA("Model") or m:IsA("BasePart"))
            and not IGNORED_MOB_KEYS[mobKey(m.Name)]
            and not (playerNames and playerNames[m.Name])
            and Players:GetPlayerFromCharacter(m) == nil
            and monsterAlive(m)
    end

    local function getZonePoints(selectedAreas)
        local keys = {}
        for k in pairs(selectedAreas) do keys[#keys + 1] = k end
        table.sort(keys)
        local sig = table.concat(keys, "|")
        if sig == zoneSig and (os.clock() - zonePtsAt) < 10 then
            return zonePts
        end
        zoneSig = sig
        zonePtsAt = os.clock()
        zonePts = {}
        local rocksRoot = workspace:FindFirstChild("Rocks")
        if not rocksRoot then return zonePts end
        for _, area in ipairs(rocksRoot:GetChildren()) do
            if selectedAreas[area.Name] then
                for _, spawnLoc in ipairs(area:GetChildren()) do
                    for _, rock in ipairs(spawnLoc:GetChildren()) do
                        local p = rock:IsA("BasePart") and rock or rock:FindFirstChildWhichIsA("BasePart", true)
                        if p then zonePts[#zonePts + 1] = p.Position end
                    end
                end
            end
        end
        return zonePts
    end

    local function inMobZone(part, store)
        local selectedAreas = listToLookup(store:get("mobAreas"))
        if next(selectedAreas) == nil then return true end
        local range = store:get("mobZoneRange") or 80
        local pts = getZonePoints(selectedAreas)
        local pos = part.Position
        for i = 1, #pts do
            if (pts[i] - pos).Magnitude <= range then return true end
        end
        return false
    end

    local function scanMonsters(store, force)
        local interval = store:get("monsterScanInterval") or 1
        if not force and (os.clock() - lastScan) < interval then return end
        lastScan = os.clock()
        mobCache = {}
        local living = workspace:FindFirstChild("Living")
        if not living then return end
        local pNames = playerNameSet()
        for _, m in ipairs(living:GetChildren()) do
            if isMonster(m, pNames) then
                local key = mobBaseName(m.Name)
                local bucket = mobCache[key]
                if not bucket then
                    bucket = {}
                    mobCache[key] = bucket
                end
                bucket[#bucket + 1] = m
            end
        end
    end

    local function findTarget(store, movement)
        local root = movement.hrp()
        if not root then return nil end
        local allowed = listToLookup(store:get("monsters"))
        local hasFilter = next(allowed) ~= nil
        local best, bestDist = nil, math.huge
        local now = os.clock()
        for name, list in pairs(mobCache) do
            if not hasFilter or allowed[name] then
                for i = 1, #list do
                    local m = list[i]
                    if monsterAlive(m) and (skipped[m] or 0) < now then
                        local part = monsterPart(m)
                        if part and inMobZone(part, store) then
                            local d = (part.Position - root.Position).Magnitude
                            if d < bestDist then
                                best, bestDist = m, d
                            end
                        end
                    end
                end
            end
        end
        return best
    end

    local function findNearby(store, movement)
        if not store:get("monsterInterrupt") then return nil end
        local root = movement.hrp()
        if not root then return nil end
        local living = workspace:FindFirstChild("Living")
        if not living then return nil end
        local pNames = playerNameSet()
        local best, bestDist = nil, store:get("monsterRange") or 30
        local now = os.clock()
        for _, m in ipairs(living:GetChildren()) do
            if isMonster(m, pNames) and (skipped[m] or 0) < now then
                local part = monsterPart(m)
                if part then
                    local d = (part.Position - root.Position).Magnitude
                    if d < bestDist then
                        best, bestDist = m, d
                    end
                end
            end
        end
        return best
    end

    local function attackSingle(ctx, m, shouldContinueFn)
        local movement = ctx.movement
        if ctx.isDryRun() then
            ctx.log:logDecision("monster", m.Name, "dry_run", "would attack monster")
            ctx.setStatus(ctx.lang.T("statusDryRun") .. m.Name)
            task.wait(0.8)
            return true
        end
        ctx.setStatus(ctx.lang.T("statusAttacking") .. m.Name)
        local killed, timedOut = movement.combatAttack(function()
            return monsterPart(m)
        end, {
            isAlive = function() return monsterAlive(m) end,
            shouldContinue = shouldContinueFn or function() return ctx.isAlive() end,
            keepHover = true,
            timeout = ctx.store:get("monsterTimeout") or 30,
        })
        if timedOut and monsterAlive(m) then
            skipped[m] = os.clock() + 30
            ctx.log:logDecision("monster", m.Name, "skip", "attack timeout")
        end
        return killed
    end

    local function collectMobNames(data)
        local seen, out = {}, {}
        local function add(n)
            if type(n) == "string" and n ~= "" and not seen[n] then
                seen[n] = true
                out[#out + 1] = n
            end
        end
        local living = workspace:FindFirstChild("Living")
        if living then
            local pNames = playerNameSet()
            for _, m in ipairs(living:GetChildren()) do
                if isMonster(m, pNames) then add(mobBaseName(m.Name)) end
            end
        end
        if data and data.WIKI_MOBS then
            for i = 1, #data.WIKI_MOBS do add(data.WIKI_MOBS[i]) end
        end
        table.sort(out)
        return out
    end

    local function enable(ctx)
        activeCtx = ctx
        local state = "FIND"
        local currentMob = nil

        ctx.Spawn(function(gen)
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    local mv = ctx.movement
                    if mv.isExternalBusy() then
                        mv.markProgress()
                        task.wait(0.2)
                        return true
                    end

                    local tool = mv.ensureModeTool("mob")
                    if not tool then
                        ctx.setStatus(ctx.lang.T("statusNoWeapon"))
                        mv.markProgress()
                        task.wait(1)
                        return false, true
                    end

                    if state == "FIND" then
                        scanMonsters(ctx.store, false)
                        currentMob = findTarget(ctx.store, mv)
                        if not currentMob then
                            ctx.setStatus(ctx.lang.T("statusNoMob"))
                            mv.markProgress()
                            lastScan = 0
                            task.wait(0.8)
                        else
                            state = "FIGHT"
                        end
                    elseif state == "FIGHT" then
                        if currentMob and monsterAlive(currentMob) then
                            attackSingle(ctx, currentMob, function()
                                return ctx.isCurrent(gen)
                            end)
                        end
                        currentMob = nil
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
            activeCtx.movement.releaseHover()
        end
        activeCtx = nil
    end

    return {
        id = "monster",
        requires = {},
        enable = enable,
        disable = disable,
        findNearby = findNearby,
        attackSingle = attackSingle,
        collectMobNames = collectMobNames,
        skipMonster = function(m, sec) skipped[m] = os.clock() + (sec or 30) end,
    }
end

return Monster
