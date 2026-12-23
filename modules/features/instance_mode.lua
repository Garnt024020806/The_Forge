-- โหมด raid (Tower of Hell รวม abyss เดิม) และ dungeon (Eclipse Temple)
-- ใช้ชื่อ remote/path ชุดเดียวกับสคริปต์เก่า ยังต้องยืนยันในเกมอีกครั้ง
local Arena = {}

local function partOf(model)
    local root = model:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then return root end
    local lt = model:FindFirstChild("LowerTorso")
    if lt and lt:IsA("BasePart") then return lt end
    for _, d in ipairs(model:GetChildren()) do
        if d:IsA("BasePart") then return d end
    end
    return nil
end

local function aliveModel(model)
    if not model or not model.Parent or model:FindFirstChildOfClass("Player") then return false end
    local hum = model:FindFirstChildOfClass("Humanoid")
    return hum ~= nil and hum.Health > 0
end

function Arena.create(kind, data)
    local activeCtx = nil
    local statusFn = nil
    local arenaCache = { at = 0, list = nil }
    local connectedEvents = {}
    local cleanupLeave = nil

    local function setStatus(ctx, suffix)
        local key = kind .. "Status" .. suffix
        local txt = ctx.lang.T(key)
        if statusFn then pcall(statusFn, txt) end
        ctx.setStatus(txt)
    end

    local function enable(ctx)
        activeCtx = ctx
        arenaCache = { at = 0, list = nil }
        connectedEvents = {}

        local cfg = ctx.gameDef.paths.arenas[kind]
        local exitArena

        local function activeNow()
            return activeCtx ~= nil and ctx.isAlive() and ctx.store:get("mining") == true
                and ctx.store:get("mode") == kind
        end

        local function markersOf(model)
            local info = {
                model = model,
                name = model.Name,
                kind = kind,
                playerSpawns = {},
                bossSpawns = {},
                goals = {},
                healOrbs = {},
                min = Vector3.new(math.huge, math.huge, math.huge),
                max = Vector3.new(-math.huge, -math.huge, -math.huge),
            }
            local function addPart(part, bucket)
                if not (part and part:IsA("BasePart")) then return end
                if bucket then bucket[#bucket + 1] = part end
                local p = part.Position
                info.min = Vector3.new(math.min(info.min.X, p.X), math.min(info.min.Y, p.Y), math.min(info.min.Z, p.Z))
                info.max = Vector3.new(math.max(info.max.X, p.X), math.max(info.max.Y, p.Y), math.max(info.max.Z, p.Z))
            end
            local function addIfNamed(obj, names, bucket)
                if obj:IsA("BasePart") and names[obj.Name] then addPart(obj, bucket) end
            end
            local spawnNames = { MobSpawn = true, BossSpawn = true, BossSpawnLocation = true }
            local mobSpawnsFolder = model:FindFirstChild("MobSpawns") or model:FindFirstChild("AbyssSpawns")
            if mobSpawnsFolder then
                for _, ch in ipairs(mobSpawnsFolder:GetChildren()) do
                    if ch:IsA("BasePart") and (ch.Name == "MobSpawn" or ch.Name == "HealOrb") then
                        if ch.Name == "HealOrb" then addPart(ch, info.healOrbs) else addPart(ch, info.bossSpawns) end
                    end
                end
            end
            for _, d in ipairs(model:GetDescendants()) do
                if d:IsA("BasePart") then
                    local n = d.Name
                    if n == "PlayerSpawn" then
                        addPart(d, info.playerSpawns)
                    elseif n == "Goal" or n:sub(1, 5) == "Goal_" then
                        addPart(d, info.goals)
                    elseif spawnNames[n] then
                        addPart(d, n == "BossSpawnLocation" and info.bossSpawns or nil)
                    end
                end
            end
            if info.min.X > info.max.X then
                info.center = model:GetPivot().Position
                info.min = info.center - Vector3.new(40, 40, 40)
                info.max = info.center + Vector3.new(40, 40, 40)
            else
                info.center = (info.min + info.max) * 0.5
            end
            table.sort(info.goals, function(a, b)
                local ref = info.playerSpawns[1] and info.playerSpawns[1].Position or info.center
                return (a.Position - ref).Magnitude < (b.Position - ref).Magnitude
            end)
            return info
        end

        local function scanArenas(force)
            local now = os.clock()
            if not force and arenaCache.list and (now - arenaCache.at) < 5 then return arenaCache.list end
            local list = {}
            local root = workspace:FindFirstChild(cfg.folder)
            if not root and cfg.fallbackFolder then root = workspace:FindFirstChild(cfg.fallbackFolder) end
            if root then
                for _, ch in ipairs(root:GetChildren()) do
                    if ch:IsA("Model") or ch:IsA("Folder") then
                        local ok, info = pcall(markersOf, ch)
                        if ok and info then list[#list + 1] = info end
                    end
                end
            end
            arenaCache = { at = now, list = list }
            return list
        end

        local function arenaAt(pos)
            for _, a in ipairs(scanArenas(false)) do
                local inside = pos.X >= a.min.X - 30 and pos.X <= a.max.X + 30
                    and pos.Y >= a.min.Y - 30 and pos.Y <= a.max.Y + 30
                    and pos.Z >= a.min.Z - 30 and pos.Z <= a.max.Z + 30
                if inside then return a end
                for _, sp in ipairs(a.playerSpawns) do
                    if (pos - sp.Position).Magnitude <= 60 then return a end
                end
            end
            return nil
        end

        local function firePrompt(prompt)
            if not prompt then return false end
            if ctx.compat.api.fireproximityprompt then
                return pcall(ctx.compat.api.fireproximityprompt, prompt)
            end
            return pcall(function()
                prompt.HoldDuration = 0
                prompt:InputHoldBegin()
                task.wait(0.05)
                prompt:InputHoldEnd()
            end)
        end

        local function findEntrancePrompt()
            local prox = workspace:FindFirstChild("Proximity")
            if not prox then return nil end
            for _, want in ipairs(cfg.entrance or {}) do
                local ch = prox:FindFirstChild(want)
                if ch then
                    local prompt = ch:IsA("ProximityPrompt") and ch or ch:FindFirstChildOfClass("ProximityPrompt")
                    if prompt then return prompt end
                end
            end
            for _, ch in ipairs(prox:GetChildren()) do
                local n = tostring(ch.Name):lower()
                local match = n:find(kind, 1, true) ~= nil or (kind == "dungeon" and n:find("raid", 1, true) ~= nil)
                if match and not n:find("shop", 1, true) then
                    local prompt = ch:FindFirstChildOfClass("ProximityPrompt")
                    if prompt then return prompt end
                end
            end
            return nil
        end

        local function invokeDef(def, ...)
            local rf = ctx.gameDef.findRemote(def.service, def.name, 0)
            if not rf then return false, nil end
            return ctx.gameDef.invokeWithTimeout(rf, 8, function() return activeCtx ~= nil end, ...)
        end

        local function chooseVote()
            local ok, res = invokeDef(ctx.gameDef.remotes.raidGetVotes)
            if not ok or type(res) ~= "table" then return 1 end
            local nums = {}
            for k, v in pairs(res) do
                local n = tonumber(k)
                if n and type(v) ~= "boolean" then nums[#nums + 1] = n end
            end
            table.sort(nums)
            return nums[1] or 1
        end

        local function pickCard()
            if not activeNow() or ctx.store:get("dryRun") then return end
            local ok = invokeDef(ctx.gameDef.remotes.abyssPickCard, 1)
            if not ok then
                ctx.log:warn("raid", "pick_card_failed", {})
            end
        end

        local function hookEvents()
            local defs = {}
            if kind == "raid" then
                defs[#defs + 1] = { service = "AbyssService", name = "CardOffer", run = function()
                    if not ctx.store:get("raidAutoPickCard") then return end
                    ctx.Spawn(function(gen)
                        task.wait(0.8)
                        if ctx.isCurrent(gen) then pickCard() end
                    end)
                end }
            else
                defs[#defs + 1] = { service = "RaidService", name = "ReviveOffer", run = function()
                    if not ctx.store:get("dungeonAutoRevive") then return end
                    ctx.Spawn(function(gen)
                        task.wait(1)
                        if ctx.isCurrent(gen) then invokeDef(ctx.gameDef.remotes.raidRevive) end
                    end)
                end }
                defs[#defs + 1] = { service = "RaidService", name = "VoteUpdated", run = function()
                    if not ctx.store:get("dungeonAutoVote") then return end
                    ctx.Spawn(function(gen)
                        task.wait(0.5)
                        if ctx.isCurrent(gen) then invokeDef(ctx.gameDef.remotes.raidVote, chooseVote()) end
                    end)
                end }
                defs[#defs + 1] = { service = "RaidService", name = "RaidEnded", run = function()
                    ctx.Spawn(function(gen)
                        task.wait(2)
                        if ctx.isCurrent(gen) and activeNow() then
                            local root = ctx.movement.hrp()
                            if root and arenaAt(root.Position) then exitArena() end
                        end
                    end)
                end }
                defs[#defs + 1] = { service = "RaidService", name = "RaidRestarted", run = function()
                    if not ctx.store:get("dungeonSkipCutscene") then return end
                    ctx.Spawn(function(gen)
                        task.wait(0.5)
                        if ctx.isCurrent(gen) then invokeDef(ctx.gameDef.remotes.raidSkipCutscene) end
                    end)
                end }
            end
            for i = 1, #defs do
                local d = defs[i]
                local key = d.service .. "." .. d.name
                if not connectedEvents[key] then
                    local ev = ctx.gameDef.findRemote(d.service, d.name, 0)
                    if ev and ev:IsA("RemoteEvent") then
                        connectedEvents[key] = true
                        ctx.Connect(ev.OnClientEvent, function()
                            if not activeNow() then return end
                            pcall(d.run)
                        end)
                    end
                end
            end
        end

        local function findTarget(arena, pos)
            local best, bestPart, bestScore
            local living = workspace:FindFirstChild("Living")
            if not living then return nil, nil end
            for _, m in ipairs(living:GetChildren()) do
                if m:IsA("Model") and aliveModel(m) then
                    local p = partOf(m)
                    if p then
                        local pp = p.Position
                        local inside = pp.X >= arena.min.X - 30 and pp.X <= arena.max.X + 30
                            and pp.Y >= arena.min.Y - 30 and pp.Y <= arena.max.Y + 30
                            and pp.Z >= arena.min.Z - 30 and pp.Z <= arena.max.Z + 30
                        if inside then
                            local d = (pp - pos).Magnitude
                            local score = d * (m.Name:lower():find("boss", 1, true) and 0.7 or 1)
                            if not bestScore or score < bestScore then
                                best, bestPart, bestScore = m, p, score
                            end
                        end
                    end
                end
            end
            return best, bestPart
        end

        local function waitGoal(arena, pos)
            for _, g in ipairs(arena.goals) do
                if (g.Position - pos).Magnitude > 15 then return g.Position end
            end
            local ref
            for _, b in ipairs(arena.bossSpawns) do ref = ref or b; break end
            ref = ref or arena.playerSpawns[1] or arena.center
            return ref.Position or arena.center
        end

        local function nearestHeal(arena, pos)
            local best, bestD
            for _, h in ipairs(arena.healOrbs) do
                local d = (h.Position - pos).Magnitude
                if not bestD or d < bestD then best, bestD = h, d end
            end
            return best and best.Position or nil
        end

        local function fightInArena(arena)
            local maxSec = ctx.store:get(kind == "raid" and "raidMaxSec" or "dungeonMaxSec") or 240
            local t0 = os.clock()
            local statusEvery = 0
            while activeNow() and (os.clock() - t0) < maxSec do
                local root = ctx.movement.hrp()
                if not root then task.wait(0.2) else
                    if not arenaAt(root.Position) then break end
                    local hum = ctx.movement.getHumanoid()
                    if hum and hum.Health <= 0 then
                        task.wait(0.5)
                    else
                        local pct = ctx.movement.hpPercent()
                        if #arena.healOrbs > 0 and pct < 50 then
                            local hp = nearestHeal(arena, root.Position)
                            if hp then
                                ctx.movement.moveTo(hp, activeNow, false)
                                while activeNow() and ctx.movement.hpPercent() < 70 do
                                    task.wait(0.2)
                                    if (os.clock() - t0) > maxSec then break end
                                end
                            end
                        end
                        local target, part = findTarget(arena, root.Position)
                        if target and part then
                            if (os.clock() - statusEvery) > 5 then
                                statusEvery = os.clock()
                                ctx.log:info(kind, "fight_target", { name = target.Name })
                            end
                            ctx.movement.ensureModeTool("mob")
                            if (part.Position - root.Position).Magnitude > 10 then
                                ctx.movement.moveTo(part.Position, activeNow, false)
                            end
                            if activeNow() then
                                ctx.movement.faceTo(part.Position, 0.5)
                                local rem = ctx.store:get("dryRun")
                                if rem then
                                    ctx.log:logDecision(kind, "attack", "dryRun", "จะตี " .. tostring(target.Name))
                                    task.wait(0.5)
                                else
                                    local tool = ctx.movement.ensureModeTool("mob")
                                    if tool then pcall(function() tool:Activate() end) end
                                    ctx.movement.combatAttack(function()
                                        return partOf(target)
                                    end, {
                                        isAlive = function() return activeNow() and aliveModel(target) end,
                                        shouldContinue = activeNow,
                                        timeout = 20,
                                        keepHover = true,
                                    })
                                end
                            end
                        else
                            local goal = waitGoal(arena, root.Position)
                            if (goal - root.Position).Magnitude > 25 then
                                ctx.movement.moveTo(goal, activeNow, false)
                            else
                                task.wait(0.3)
                            end
                        end
                    end
                end
                task.wait(0.15)
            end
        end

        local function attemptEnter()
            local root = ctx.movement.hrp()
            if not root then return end
            if arenaAt(root.Position) then return end
            setStatus(ctx, "Enter")
            if ctx.store:get("dryRun") then
                ctx.log:logDecision(kind, "enter", "dryRun", "จะค้นห้องและเข้า " .. tostring(cfg.searchName))
                setStatus(ctx, "DryRun")
                return
            end
            local tier = ctx.store:get(kind == "raid" and "raidTier" or "dungeonTier") or 1
            local size = ctx.store:get(kind == "raid" and "raidSize" or "dungeonSize") or 1
            local searchRF = ctx.gameDef.findRemote(ctx.gameDef.remotes.matchSearch.service, ctx.gameDef.remotes.matchSearch.name, 0)
            local accepted = false
            if searchRF then
                local ok, res = ctx.gameDef.invokeWithTimeout(searchRF, 8, activeNow, cfg.searchName, tier, size, 0)
                accepted = ok and res ~= false and res ~= nil
            end
            if not accepted then
                local prompt = findEntrancePrompt()
                if prompt then
                    firePrompt(prompt)
                elseif kind == "raid" then
                    invokeDef(ctx.gameDef.remotes.abyssEnter)
                else
                    invokeDef(ctx.gameDef.remotes.waypointTeleport, "Raids")
                end
            end
            local t0 = os.clock()
            local skipped = false
            while activeNow() and (os.clock() - t0) < 20 do
                local r = ctx.movement.hrp()
                if r and arenaAt(r.Position) then
                    ctx.movement.markProgress()
                    return
                end
                if kind == "dungeon" and not skipped and ctx.store:get("dungeonSkipCutscene") and (os.clock() - t0) > 0.6 then
                    skipped = true
                    invokeDef(ctx.gameDef.remotes.raidSkipCutscene)
                end
                task.wait(0.3)
            end
            ctx.log:warn(kind, "enter_timeout", { name = cfg.searchName })
        end

        exitArena = function()
            if not activeCtx then return end
            setStatus(ctx, "Exit")
            if ctx.store:get("dryRun") then return end
            if kind == "raid" then
                local prox = workspace:FindFirstChild("Proximity")
                local ret = prox and prox:FindFirstChild(cfg.exitPrompt or "AbyssReturn")
                local prompt = ret and (ret:IsA("ProximityPrompt") and ret or ret:FindFirstChildOfClass("ProximityPrompt"))
                if prompt then
                    firePrompt(prompt)
                else
                    invokeDef(ctx.gameDef.remotes.abyssLeave)
                end
            else
                invokeDef(ctx.gameDef.remotes.raidLeave)
            end
        end

        cleanupLeave = function()
            local root = ctx.movement.hrp()
            if root and arenaAt(root.Position) and not ctx.store:get("dryRun") then
                setStatus(ctx, "Exit")
                if kind == "raid" then
                    local prox = workspace:FindFirstChild("Proximity")
                    local ret = prox and prox:FindFirstChild(cfg.exitPrompt or "AbyssReturn")
                    local prompt = ret and (ret:IsA("ProximityPrompt") and ret or ret:FindFirstChildOfClass("ProximityPrompt"))
                    if prompt then
                        firePrompt(prompt)
                    else
                        invokeDef(ctx.gameDef.remotes.abyssLeave)
                    end
                else
                    invokeDef(ctx.gameDef.remotes.raidLeave)
                end
            end
        end

        ctx.Spawn(function(gen)
            local lastAttempt = 0
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    if not activeNow() then
                        task.wait(0.25)
                        return true
                    end
                    hookEvents()
                    local root = ctx.movement.hrp()
                    if not root then task.wait(0.2); return true end
                    local arena = arenaAt(root.Position)
                    if arena then
                        setStatus(ctx, "Fight")
                        fightInArena(arena)
                        if activeNow() then exitArena() end
                        task.wait(1)
                    else
                        local delaySec = ctx.store:get(kind == "raid" and "raidDelay" or "dungeonDelay") or 10
                        if (os.clock() - lastAttempt) >= delaySec then
                            lastAttempt = os.clock()
                            attemptEnter()
                        end
                        task.wait(0.5)
                    end
                    return true
                end)
                task.wait(0.5)
            end
        end)

        ctx.log:info(kind, "enabled", {})
    end

    local function disable()
        if activeCtx and cleanupLeave then
            pcall(cleanupLeave)
        end
        cleanupLeave = nil
        activeCtx = nil
    end

    return {
        id = kind,
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
    }
end

return Arena
