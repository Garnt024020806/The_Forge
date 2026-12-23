-- เก็บของขวัญซานต้า (SantaGifts) อัตโนมัติ เก็บโดยการบินไปแตะ ไม่ต้องส่งคำสั่ง
local Presents = {}

function Presents.create()
    local activeCtx = nil
    local busy = false
    local statusFn = nil

    local function setStatus(ctx, key)
        local txt = ctx.lang.T(key)
        if statusFn then pcall(statusFn, txt) end
        ctx.setStatus(txt)
    end

    local function partOf(model)
        if model:IsA("BasePart") then return model end
        local box = model:FindFirstChild("Box")
        if box and box:IsA("BasePart") then return box end
        if model.PrimaryPart then return model.PrimaryPart end
        for _, d in ipairs(model:GetChildren()) do
            if d:IsA("BasePart") then return d end
        end
        return nil
    end

    local function findGifts()
        local list = {}
        local debris = workspace:FindFirstChild("Debris")
        local folder = debris and debris:FindFirstChild("SantaGifts")
        if not folder then return list end
        for _, g in ipairs(folder:GetChildren()) do
            if (g:IsA("Model") or g:IsA("BasePart")) and not g.Name:find("Collected", 1, true) then
                local part = partOf(g)
                if part then list[#list + 1] = { obj = g, part = part } end
            end
        end
        return list
    end

    local function enable(ctx)
        activeCtx = ctx
        busy = false

        local function activeNow()
            if activeCtx == nil or not ctx.isAlive() then return false end
            if ctx.store:get("mining") ~= true then return false end
            local mode = ctx.store:get("mode")
            return mode == "mine" or mode == "mob"
        end

        ctx.Spawn(function(gen)
            local ignored = {}
            local shownWait = false
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    if not activeNow() then
                        busy = false
                        shownWait = false
                        task.wait(0.25)
                        return true
                    end
                    if busy then
                        task.wait(0.1)
                        return true
                    end
                    if ctx.movement.isExternalBusy() then
                        task.wait(0.2)
                        return true
                    end
                    local root = ctx.movement.hrp()
                    if not root then task.wait(0.2); return true end

                    local list = findGifts()
                    if #list == 0 then
                        if not shownWait then
                            shownWait = true
                            setStatus(ctx, "presentsWait")
                            ctx.log:info("presents", "wait", {})
                        end
                        task.wait(0.4)
                        return true
                    end
                    local now = os.clock()
                    local best, bestDist
                    for i = 1, #list do
                        local item = list[i]
                        local untilAt = ignored[item.obj]
                        if not untilAt or now >= untilAt then
                            local d = (item.part.Position - root.Position).Magnitude
                            if not bestDist or d < bestDist then
                                best, bestDist = item, d
                            end
                        end
                    end
                    if not best then
                        task.wait(0.3)
                        return true
                    end
                    if ctx.store:get("dryRun") then
                        ctx.log:logDecision("presents", "collect", "dryRun", "พบของขวัญ จะบินไปเก็บ")
                        setStatus(ctx, "presentsFound")
                        task.wait(1)
                        return true
                    end

                    shownWait = false
                    busy = true
                    setStatus(ctx, "presentsFound")
                    local timeout = ctx.store:get("presentsTimeout") or 15
                    local t0 = os.clock()
                    local ok = ctx.movement.moveTo(best.part.Position, function()
                        if not activeNow() then return false end
                        if not best.part.Parent then return false end
                        if ctx.movement.isExternalBusy() then t0 = os.clock() end
                        return (os.clock() - t0) < timeout
                    end, true)
                    local gone = not best.part.Parent or (best.obj.Parent == nil)
                    if gone then
                        setStatus(ctx, "presentsDone")
                    elseif ok then
                        task.wait((ctx.store:get("presentsDelay") or 150) / 1000)
                    else
                        ignored[best.obj] = os.clock() + 10
                        ctx.log:warn("presents", "timeout", { name = best.obj.Name })
                    end
                    busy = false
                    task.wait(0.1)
                    return true
                end)
                task.wait(0.1)
            end
        end)

        ctx.log:info("presents", "enabled", {})
    end

    local function disable()
        busy = false
        activeCtx = nil
    end

    return {
        id = "presents",
        flag = "autoPresents",
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
        busyCheck = function() return busy end,
    }
end

return Presents
