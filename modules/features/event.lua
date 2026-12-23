-- โหมด event: Frostbound Workshop (เข้าเกมผ่าน matchmaking แล้วเล่นตามเป้าหมายใน tracker)
local Event = {}

local RAID_PLACE_ID = 84980181568016

local function splitPath(path)
    local parts = {}
    for seg in tostring(path):gmatch("[^%.]+") do parts[#parts + 1] = seg end
    return parts
end

local function resolvePath(root, path)
    local parts = splitPath(path)
    local cur = root
    local i = 1
    while i <= #parts and cur do
        local found = nil
        local usedTo = i
        for j = #parts, i, -1 do
            local name = table.concat(parts, ".", i, j)
            local ch = cur:FindFirstChild(name)
            if ch then found, usedTo = ch, j; break end
            if name:match("^%d+$") then
                local ok, list = pcall(function() return cur:GetChildren() end)
                if ok and list and list[tonumber(name)] then
                    found, usedTo = list[tonumber(name)], j; break
                end
            end
        end
        if not found then return nil end
        cur = found
        i = usedTo + 1
    end
    return cur
end

local function partOf(obj)
    if not obj then return nil end
    if obj:IsA("BasePart") then return obj end
    if obj.PrimaryPart then return obj.PrimaryPart end
    local root = obj:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then return root end
    for _, d in ipairs(obj:GetChildren()) do
        if d:IsA("BasePart") then return d end
    end
    return nil
end

local function posOf(obj, fallback)
    local p = partOf(obj)
    if p then return p.Position end
    if obj and obj:IsA("Model") then
        local ok, cf = pcall(function() return obj:GetPivot() end)
        if ok and cf then return cf.Position end
    end
    return fallback
end

local function aliveModel(model)
    if not model or not model.Parent or model:FindFirstChildOfClass("Player") then return false end
    local st = model:FindFirstChild("Status")
    local dead = st and st:FindFirstChild("Dead")
    if dead and dead:IsA("BoolValue") and dead.Value then return false end
    local hum = model:FindFirstChildOfClass("Humanoid")
    return hum ~= nil and hum.Health > 0
end

function Event.create(data)
    local activeCtx = nil
    local statusFn = nil

    local function setStatus(ctx, key)
        local txt = ctx.lang.T(key)
        if statusFn then pcall(statusFn, txt) end
        ctx.setStatus(txt)
    end

    local function enable(ctx)
        activeCtx = ctx
        local paths = ctx.gameDef.paths.event

        local function activeNow()
            return activeCtx ~= nil and ctx.isAlive() and ctx.store:get("mining") == true
                and ctx.store:get("mode") == "event"
        end

        local function invokeDef(def, ...)
            local rf = ctx.gameDef.findRemote(def.service, def.name, 0)
            if not rf then return false, nil end
            return ctx.gameDef.invokeWithTimeout(rf, 8, activeNow, ...)
        end

        local function eventMap()
            return resolvePath(workspace, paths.mapStage1)
        end

        local function trackerText()
            local lp = game:GetService("Players").LocalPlayer
            local pg = lp:FindFirstChildOfClass("PlayerGui")
            local obj = resolvePath(pg, paths.objectives)
            if not obj then return "" end
            local chunks = {}
            for _, d in ipairs(obj:GetDescendants()) do
                if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
                    if type(d.Text) == "string" and d.Text ~= "" then chunks[#chunks + 1] = d.Text:lower() end
                elseif d:IsA("ValueBase") then
                    chunks[#chunks + 1] = tostring(d.Value):lower()
                end
            end
            return table.concat(chunks, " ")
        end

        local function detectStage(text)
            if text == "" then return 1 end
            if text:find("workshop save", 1, true) or text:find("workshop has been saved", 1, true)
                or text:find("workshop is saved", 1, true) then return 5 end
            if text:find("go through the frozen cave", 1, true) then return 4 end
            if text:find("hold out", 1, true) then return 3 end
            if text:find("get close to the sleigh", 1, true) or text:find("close to the sleigh", 1, true)
                or text:find("enemies are blocking", 1, true) or text:find("blocking the sleigh", 1, true) then return 2 end
            if text:find("go through the big door", 1, true) then return 3 end
            return nil
        end

        local function nearestMob(rootPos, radius, nearPos)
            local living = workspace:FindFirstChild("Living")
            if not living then return nil, nil end
            local best, bestPart, bestScore
            local center = nearPos or rootPos
            for _, m in ipairs(living:GetChildren()) do
                if m:IsA("Model") and aliveModel(m) then
                    local p = partOf(m)
                    if p then
                        local dRoot = (p.Position - rootPos).Magnitude
                        local dNear = (p.Position - center).Magnitude
                        if dRoot <= radius and dNear <= radius then
                            local score = dRoot + dNear
                            if not bestScore or score < bestScore then
                                best, bestPart, bestScore = m, p, score
                            end
                        end
                    end
                end
            end
            return best, bestPart
        end

        local function findBoss()
            local living = workspace:FindFirstChild("Living")
            if not living then return nil, nil end
            for _, m in ipairs(living:GetChildren()) do
                if m:IsA("Model") and aliveModel(m) then
                    local name = tostring(m.Name):lower()
                    local disp = ""
                    pcall(function() disp = tostring(m:GetAttribute("DisplayName") or "") end)
                    local dn = (name .. " " .. disp:lower()):gsub("%s+", " ")
                    local isBoss = name:match("^lava golem%s*%d*$") ~= nil or name:match("^lavagolem%s*%d*$") ~= nil
                        or dn:find("lava golem", 1, true) ~= nil
                    if isBoss then return m, partOf(m) end
                end
            end
            return nil, nil
        end

        local function moveNear(pos, dist, shouldContinue)
            if not pos then return false end
            local root = ctx.movement.hrp()
            if not root then return false end
            if (root.Position - pos).Magnitude <= dist then return true end
            return ctx.movement.moveTo(pos, shouldContinue or activeNow, false)
        end

        local function engage(target, part, timeout)
            if not (target and part) or not activeNow() then return false end
            ctx.movement.ensureModeTool("mob")
            local root = ctx.movement.hrp()
            if root and (part.Position - root.Position).Magnitude > 8 then
                moveNear(part.Position, 5, activeNow)
            end
            if not activeNow() or not aliveModel(target) then return false end
            ctx.movement.faceTo(part.Position, 0.4)
            local tool = ctx.movement.ensureModeTool("mob")
            if tool then pcall(function() tool:Activate() end) end
            ctx.movement.combatAttack(function()
                return partOf(target)
            end, {
                isAlive = function() return activeNow() and aliveModel(target) end,
                shouldContinue = activeNow,
                timeout = timeout or 15,
                keepHover = true,
            })
            return not aliveModel(target)
        end

        local function queueResume()
            local url = tostring(ctx.store:get("loaderUrl") or "")
            url = url:gsub("^%s+", ""):gsub("%s+$", "")
            if url == "" then return false end
            return ctx.compat.queueOnTeleport(ctx.compat.buildLoaderCode(url))
        end

        local function attemptEnter()
            setStatus(ctx, "eventEntering")
            if ctx.store:get("dryRun") then
                ctx.log:logDecision("event", "enter", "dryRun", "จะเข้า Frostbound Workshop")
                setStatus(ctx, "eventDryRun")
                return
            end
            if not ctx.compat.api.queueTeleport then
                setStatus(ctx, "eventNeedSetup")
                ctx.log:warn("event", "no_queue_api", {})
                return
            end
            if not queueResume() then
                setStatus(ctx, "eventNeedSetup")
                ctx.log:warn("event", "no_loader_url", {})
                return
            end
            local diff = ctx.store:get("eventDifficulty") or 2
            local size = ctx.store:get("eventSize") or 1
            invokeDef(ctx.gameDef.remotes.dungeonChooseTier, diff)
            task.wait(0.3)
            if not activeNow() then return end
            local okSearch, res = invokeDef(ctx.gameDef.remotes.matchSearch, paths.searchName, diff, size, 0)
            task.wait(0.3)
            if okSearch and res ~= false then
                invokeDef(ctx.gameDef.remotes.matchRespond, true)
                task.wait(0.3)
                invokeDef(ctx.gameDef.remotes.dungeonEnter, 1)
            end
            local t0 = os.clock()
            while activeNow() and (os.clock() - t0) < 30 do
                if game.PlaceId == RAID_PLACE_ID then return end
                task.wait(0.3)
            end
            ctx.log:warn("event", "enter_timeout", {})
        end

        local function retryStage()
            if not ctx.store:get("eventAutoRetry") then
                setStatus(ctx, "eventDone")
                return false
            end
            setStatus(ctx, "eventRetry")
            ctx.movement.cancelCombat()
            local t0 = os.clock()
            while activeNow() and (os.clock() - t0) < 7 do task.wait(0.2) end
            if not activeNow() then return false end
            local ok = invokeDef(ctx.gameDef.remotes.raidVote, "Retry")
            if not ok then
                task.wait(1.5)
                invokeDef(ctx.gameDef.remotes.raidVote, "Retry")
            end
            local t1 = os.clock()
            while activeNow() and (os.clock() - t1) < 10 do
                local text = trackerText()
                if not text:find("workshop save", 1, true) and not text:find("workshop has been saved", 1, true) then
                    break
                end
                task.wait(0.3)
            end
            task.wait(1.5)
            return true
        end

        local function playStage(stage, text)
            local root = ctx.movement.hrp()
            if not root then return end
            if stage == 2 then
                setStatus(ctx, "eventStage2")
                local sleighObj = resolvePath(workspace, paths.sleigh)
                local sleighPos = posOf(sleighObj, root.Position)
                local mob, mobPart = nearestMob(root.Position, 60, sleighPos)
                if mob and mobPart then
                    engage(mob, mobPart, 15)
                else
                    moveNear(sleighPos, 3, activeNow)
                    task.wait(0.3)
                end
            elseif stage == 3 then
                setStatus(ctx, "eventStage3")
                if text:find("go through the big door", 1, true) then
                    local doorObj = resolvePath(workspace, paths.caveDoor)
                    if doorObj then moveNear(posOf(doorObj, root.Position), 8, activeNow) end
                    task.wait(0.3)
                    return
                end
                local treeObj = resolvePath(workspace, paths.tree)
                local treePos = posOf(treeObj, root.Position)
                local mob, mobPart = nearestMob(root.Position, 400, treePos)
                if mob and mobPart and (mobPart.Position - root.Position).Magnitude < 400 then
                    engage(mob, mobPart, 15)
                else
                    moveNear(treePos, 10, activeNow)
                    task.wait(0.5)
                end
            elseif stage == 4 then
                setStatus(ctx, "eventStage4")
                local caveObj = resolvePath(workspace, paths.caveDoor)
                if caveObj then moveNear(posOf(caveObj, root.Position), 8, activeNow) end
                local areaObj = resolvePath(workspace, paths.bossArea)
                local areaPos = posOf(areaObj, root.Position)
                moveNear(areaPos, 8, activeNow)
                local t0 = os.clock()
                while activeNow() and (os.clock() - t0) < 45 do
                    local boss, bossPart = findBoss()
                    if boss and bossPart then
                        engage(boss, bossPart, 20)
                    else
                        local nowText = trackerText()
                        local nowStage = detectStage(nowText)
                        if nowStage == 5 or nowStage == nil then break end
                        task.wait(0.4)
                    end
                    local nowText2 = trackerText()
                    if detectStage(nowText2) == 5 then break end
                end
            end
        end

        ctx.Spawn(function(gen)
            local lastEnter = 0
            local lastStage, lastStageAt = nil, 0
            local warnedMap = false
            local warnedDry = false
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    if not activeNow() then
                        lastStage = nil
                        task.wait(0.25)
                        return true
                    end
                    if ctx.store:get("dryRun") then
                        setStatus(ctx, "eventDryRun")
                        if not warnedDry then
                            warnedDry = true
                            ctx.log:logDecision("event", "run", "dryRun", "โหมด Frostbound Workshop (โหมดทดลอง)")
                        end
                        task.wait(1)
                        return true
                    end
                    if game.PlaceId ~= RAID_PLACE_ID then
                        local retrySec = ctx.store:get("eventRetrySec") or 5
                        if (os.clock() - lastEnter) >= retrySec then
                            lastEnter = os.clock()
                            attemptEnter()
                        end
                        task.wait(0.5)
                        return true
                    end
                    if not ctx.movement.hrp() then
                        setStatus(ctx, "eventNeedChar")
                        task.wait(0.5)
                        return true
                    end
                    if not eventMap() then
                        if not warnedMap then
                            warnedMap = true
                            setStatus(ctx, "eventWaitMap")
                            ctx.log:info("event", "wait_map", {})
                        end
                        task.wait(0.5)
                        return true
                    end
                    warnedMap = false
                    local text = trackerText()
                    local stage = detectStage(text) or lastStage or 1
                    if stage ~= lastStage then
                        lastStage, lastStageAt = stage, os.clock()
                        ctx.log:info("event", "stage", { stage = stage })
                    end
                    local maxSec = ctx.store:get("eventMaxSec") or 600
                    if (os.clock() - lastStageAt) > maxSec then
                        lastStageAt = os.clock()
                        ctx.log:warn("event", "stage_timeout", { stage = stage })
                    end
                    if stage == 5 then
                        if not retryStage() then
                            task.wait(1)
                        end
                    elseif stage == 1 then
                        setStatus(ctx, "eventStage1")
                        local sleighObj = resolvePath(workspace, paths.sleigh)
                        if sleighObj then moveNear(posOf(sleighObj, ctx.movement.hrp().Position), 4, activeNow) end
                        task.wait(0.4)
                    else
                        playStage(stage, text)
                    end
                    return true
                end)
                task.wait(0.4)
            end
        end)

        ctx.log:info("event", "enabled", {})
    end

    local function disable()
        activeCtx = nil
    end

    return {
        id = "event",
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
    }
end

return Event
